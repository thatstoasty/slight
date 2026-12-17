"""The SQLite session extension: record changes to a database and replay them elsewhere.

A `Session` records the inserts, updates, and deletes made to the tables of a connection. It can
package them as a `ChangeSet` (or a smaller `Patchset`-style changeset), which can be inspected
with `ChangeSet.iter()`, inverted, combined with others in a `ChangeGroup`, and applied to another
database with `Connection.apply()`.

```mojo
from slight import Connection
from slight.error import SlightError
from slight.session import ConflictAction, ConflictType, ChangeSetItem

def on_conflict(kind: ConflictType, item: ChangeSetItem) raises SlightError -> ConflictAction:
    return ConflictAction.omit

def main() raises:
    var source = Connection.open_in_memory()
    source.execute_batch("CREATE TABLE t(id INTEGER PRIMARY KEY, name TEXT)")
    var session = source.session()
    session.attach()
    _ = source.execute("INSERT INTO t VALUES (1, 'alice')")
    var changeset = session.changeset()
    _ = session^

    var replica = Connection.open_in_memory()
    replica.execute_batch("CREATE TABLE t(id INTEGER PRIMARY KEY, name TEXT)")
    replica.apply(changeset, on_conflict)
```

Only tables with a declared PRIMARY KEY are recorded, unless `Session.set_rowid_tables(True)`
is used. The session extension must be compiled into the loaded libsqlite3
(`SQLITE_ENABLE_SESSION` and `SQLITE_ENABLE_PREUPDATE_HOOK`); otherwise these APIs raise
`FunctionUnavailableError`.

See: https://www.sqlite.org/sessionintro.html
"""

from slight.connection import Connection
from slight.error import SlightError, SqliteError
from slight.hooks import UpdateOperation
from slight.result import SqliteResult
from slight.row import BorrowedIterator, FallibleIterator, OwnedIterator
from slight.sqlite3.memory import sqlite3_free, sqlite3_malloc64
from slight.sqlite3.session import (
    SQLITE_CHANGESET_ABORT,
    SQLITE_CHANGESET_CONFLICT,
    SQLITE_CHANGESET_CONSTRAINT,
    SQLITE_CHANGESET_DATA,
    SQLITE_CHANGESET_FOREIGN_KEY,
    SQLITE_CHANGESET_NOTFOUND,
    SQLITE_CHANGESET_OMIT,
    SQLITE_CHANGESET_REPLACE,
    SQLITE_CHANGESETAPPLY_FKNOACTION,
    SQLITE_CHANGESETAPPLY_IGNORENOOP,
    SQLITE_CHANGESETAPPLY_INVERT,
    SQLITE_CHANGESETAPPLY_NOSAVEPOINT,
    SQLITE_CHANGESETSTART_INVERT,
    SQLITE_SESSION_OBJCONFIG_ROWID,
    SQLITE_SESSION_OBJCONFIG_SIZE,
    ChangeSetConflictCallbackFn,
    SessionTableFilterCallbackFn,
    sqlite3_changegroup,
    sqlite3_changeset_iter,
    sqlite3_session,
    sqlite3changegroup_add,
    sqlite3changegroup_delete,
    sqlite3changegroup_new,
    sqlite3changegroup_output,
    sqlite3changeset_concat,
    sqlite3changeset_conflict,
    sqlite3changeset_finalize,
    sqlite3changeset_fk_conflicts,
    sqlite3changeset_invert,
    sqlite3changeset_new,
    sqlite3changeset_next,
    sqlite3changeset_old,
    sqlite3changeset_op,
    sqlite3changeset_pk,
    sqlite3changeset_start_v2,
    sqlite3session_attach,
    sqlite3session_changeset,
    sqlite3session_changeset_size,
    sqlite3session_create,
    sqlite3session_delete,
    sqlite3session_diff,
    sqlite3session_enable,
    sqlite3session_indirect,
    sqlite3session_isempty,
    sqlite3session_memory_used,
    sqlite3session_object_config,
    sqlite3session_patchset,
    sqlite3session_table_filter,
)
from slight.sqlite3.types import _NULL_PTR, FunctionUnavailableError, ImmExternalPointer, MutExternalPointer
from slight.sqlite3.value import sqlite3_value
from slight.sqlite_buffer import SqliteMallocBuffer
from slight.statement import InvalidColumnIndexError
from slight.types.value import Value
from slight.types.value_ref import ValueRef
from std.ffi import CStringSpan, c_char, c_int, c_uchar
from std.os import abort


# ── Callback types ──────────────────────────────────────────────────────


comptime TableFilterFn = def(String) thin -> Bool
"""Decides whether a table takes part in a session or an apply.

Receives the table name; returns `True` to include the table.
"""

comptime ConflictHandlerFn = def(ConflictType, ChangeSetItem) thin raises SlightError -> ConflictAction
"""Decides how `Connection.apply()` resolves a conflicting change.

Receives the kind of conflict and the conflicting change. Raising an error aborts the apply,
rolls back its changes, and re-raises the error from `Connection.apply()`.
"""


# ── Enums and flags ─────────────────────────────────────────────────────


__enum ConflictType(Equatable, ImplicitlyCopyable, Writable):
    """Why a change could not be applied cleanly; passed to a `ConflictHandlerFn`."""

    case data
    """An update or delete found its row, but the row's current values differ from the change's old values."""
    case not_found
    """An update or delete found no row with the change's primary key."""
    case conflict
    """An insert found an existing row with the same primary key."""
    case constraint
    """Applying the change violated a constraint other than the primary key (UNIQUE, CHECK, NOT NULL)."""
    case foreign_key
    """Applying the changeset left foreign key violations; see `ChangeSetItem.fk_conflicts()`."""

    def __init__(out self, code: c_int):
        """Converts a raw `SQLITE_CHANGESET_*` conflict code.

        Args:
            code: The raw conflict code.

        Notes:
            SQLite only passes the five codes above, so any other value aborts.
        """
        if code == SQLITE_CHANGESET_DATA:
            self = Self.data
        elif code == SQLITE_CHANGESET_NOTFOUND:
            self = Self.not_found
        elif code == SQLITE_CHANGESET_CONFLICT:
            self = Self.conflict
        elif code == SQLITE_CHANGESET_CONSTRAINT:
            self = Self.constraint
        elif code == SQLITE_CHANGESET_FOREIGN_KEY:
            self = Self.foreign_key
        else:
            abort(t"[UNREACHABLE] invalid changeset conflict code: {code}")

    def code(self) -> c_int:
        """Returns the raw `SQLITE_CHANGESET_*` conflict code.

        Returns:
            The integer code SQLite uses for this conflict type.
        """
        match self:
            case .data:
                return SQLITE_CHANGESET_DATA
            case .not_found:
                return SQLITE_CHANGESET_NOTFOUND
            case .conflict:
                return SQLITE_CHANGESET_CONFLICT
            case .constraint:
                return SQLITE_CHANGESET_CONSTRAINT
            case .foreign_key:
                return SQLITE_CHANGESET_FOREIGN_KEY

    def write_to(self, mut writer: Some[Writer]):
        """Writes the conflict type's name.

        Args:
            writer: The writer to write to.
        """
        match self:
            case .data:
                writer.write("SQLITE_CHANGESET_DATA")
            case .not_found:
                writer.write("SQLITE_CHANGESET_NOTFOUND")
            case .conflict:
                writer.write("SQLITE_CHANGESET_CONFLICT")
            case .constraint:
                writer.write("SQLITE_CHANGESET_CONSTRAINT")
            case .foreign_key:
                writer.write("SQLITE_CHANGESET_FOREIGN_KEY")


__enum ConflictAction(Equatable, ImplicitlyCopyable, Writable):
    """How `Connection.apply()` should resolve a conflict; returned by a `ConflictHandlerFn`."""

    case omit
    """Skip the conflicting change and keep going."""
    case replace
    """Overwrite the existing row with the change. Only valid for `data` and `conflict` conflicts."""
    case abort
    """Stop applying, roll back every change made so far, and fail with `SQLITE_ABORT`."""

    def code(self) -> c_int:
        """Returns the raw `SQLITE_CHANGESET_*` resolution code.

        Returns:
            The integer code SQLite uses for this action.
        """
        match self:
            case .omit:
                return SQLITE_CHANGESET_OMIT
            case .replace:
                return SQLITE_CHANGESET_REPLACE
            case .abort:
                return SQLITE_CHANGESET_ABORT

    def write_to(self, mut writer: Some[Writer]):
        """Writes the action's name.

        Args:
            writer: The writer to write to.
        """
        match self:
            case .omit:
                writer.write("SQLITE_CHANGESET_OMIT")
            case .replace:
                writer.write("SQLITE_CHANGESET_REPLACE")
            case .abort:
                writer.write("SQLITE_CHANGESET_ABORT")


@fieldwise_init
struct ApplyFlags(TrivialRegisterPassable, Writable):
    """Flags for `Connection.apply()`. Combine them with `|`."""

    var value: c_int
    """The integer value of the flags."""

    comptime NONE = Self(0)
    """No flags."""
    comptime NO_SAVEPOINT = Self(SQLITE_CHANGESETAPPLY_NOSAVEPOINT)
    """Don't wrap the apply in a savepoint, so a failure partway leaves earlier changes in place."""
    comptime INVERT = Self(SQLITE_CHANGESETAPPLY_INVERT)
    """Apply the inverse of the changeset, undoing it."""
    comptime IGNORE_NO_OP = Self(SQLITE_CHANGESETAPPLY_IGNORENOOP)
    """Skip changes that would have no effect instead of reporting them as conflicts."""
    comptime FK_NO_ACTION = Self(SQLITE_CHANGESETAPPLY_FKNOACTION)
    """Treat every foreign key action as NO ACTION while applying."""

    def __init__(out self):
        """Creates an empty set of flags."""
        self.value = 0

    def __or__(self, other: Self) -> Self:
        """Combines two sets of flags.

        Args:
            other: The flags to add.

        Returns:
            The union of both sets of flags.
        """
        return Self(self.value | other.value)


# ── Buffer helpers ──────────────────────────────────────────────────────


def _take_changeset(size: c_int, buf: Optional[MutExternalPointer[NoneType]]) -> ChangeSet:
    """Takes ownership of a buffer a session function returned, as a `ChangeSet`.

    SQLite only allocates the buffer once it writes to it, so a call that returns `SQLITE_OK`
    with nothing to output (e.g. inverting an empty changeset) leaves it NULL with size 0.
    That's an empty changeset, not an error.

    Args:
        size: The buffer's size in bytes.
        buf: The buffer, or `None` when there's no output.

    Returns:
        The changeset, which frees the buffer with `sqlite3_free`.
    """
    guard case .some(ptr) = buf else:
        return ChangeSet(data=SqliteMallocBuffer[c_uchar](buf=Span[c_uchar, MutUntrackedOrigin]()))
    return ChangeSet(data=SqliteMallocBuffer[c_uchar](ptr.unsafe_bitcast[c_uchar](), size))


def _check(rc: SqliteResult, what: StaticString) raises SqliteError:
    """Raises a `SqliteError` naming the failed call if `rc` is not `SQLITE_OK`.

    Args:
        rc: The result code.
        what: The C function that returned it.

    Raises:
        SqliteError: If `rc` is not `SQLITE_OK`.
    """
    if rc != SqliteResult.OK:
        raise SqliteError(rc, String(what, " failed: ", rc))


# ── ChangeSet ───────────────────────────────────────────────────────────


@fieldwise_init
struct ChangeSet(Iterable, Movable, Sized):
    """A set of changes to a database, in SQLite's changeset (or patchset) binary format.

    Produced by `Session.changeset()`, `Session.patchset()`, `ChangeGroup.output()`, `invert()`,
    and `concat()`, or built from bytes received elsewhere with `ChangeSet(bytes)`.

    Loop over it to get each change as a `ChangeSetChange`:

    ```mojo
    for change in changeset:
        print(change.code, change.table_name, len(change.new_values))
    ```

    A `for` loop can't raise, so a corrupt changeset just ends the loop early. To check for that,
    loop over a named `changeset.iter()` and call its `raise_if_error()` afterwards.
    """

    comptime IteratorType[iterable_mut: Bool, //, iterable_origin: Origin[mut=iterable_mut]]: Iterator = OwnedIterator[
        ChangeSetIter[ImmOrigin(iterable_origin)]
    ]
    """The `for`-loop iterator, which copies out each change.

    Parameters:
        iterable_mut: Whether the changeset is borrowed mutably.
        iterable_origin: The origin of the borrowed changeset.
    """

    var data: SqliteMallocBuffer[c_uchar]
    """The changeset's bytes, allocated by SQLite; an empty span for an empty changeset."""

    def __init__(out self, data: Span[Byte, _]) raises SlightError:
        """Copies changeset bytes, e.g. read from a file or received over the network.

        Args:
            data: The changeset in SQLite's binary format.

        Raises:
            SqliteError: `SQLITE_NOMEM` if the copy can't be allocated.
        """
        if len(data) == 0:
            self.data = SqliteMallocBuffer[c_uchar](buf=Span[c_uchar, MutUntrackedOrigin]())
            return

        var mem = sqlite3_malloc64(UInt64(len(data)))
        guard case .some(ptr) = mem else:
            raise SqliteError(SqliteResult.NO_MEM, String("could not allocate a ", len(data), "-byte changeset"))
        var dst = ptr.unsafe_bitcast[c_uchar]()
        for i in range(len(data)):
            dst[unsafe_offset=i] = data[i]
        self.data = SqliteMallocBuffer[c_uchar](dst, c_int(len(data)))

    def __len__(self) -> Int:
        """Returns the size of the changeset in bytes.

        Returns:
            The number of bytes.
        """
        return len(self.data)

    def as_bytes[origin: Origin, //](ref[origin] self) -> Span[c_uchar, origin]:
        """Returns the changeset's bytes, e.g. to save or send it.

        Returns:
            A view of the bytes; empty for an empty changeset.
        """
        return self.data.as_bytes()

    def invert(self) raises SlightError -> ChangeSet:
        """Returns a changeset that undoes this one.

        Inserts become deletes, deletes become inserts, and updates swap their old and new values.
        Patchsets cannot be inverted.

        Returns:
            The inverted changeset.

        Raises:
            SqliteError: If the changeset is corrupt or is a patchset.
            FunctionUnavailableError: If the session extension is not available.
        """
        var size: c_int = 0
        var buf_in: Optional[MutExternalPointer[NoneType]] = None
        var result = sqlite3changeset_invert(
            c_int(len(self)),
            self.as_bytes().unsafe_ptr().unsafe_bitcast[NoneType](),
            Pointer(to=size),
            Pointer(to=buf_in),
        )
        _check(result, "sqlite3changeset_invert")
        return _take_changeset(size, buf_in)

    def concat(self, other: ChangeSet) raises SlightError -> ChangeSet:
        """Combines two changesets into one that has the effect of applying `a` then `b`.

        Args:
            other: The second changeset.

        Returns:
            The combined changeset.

        Raises:
            SqliteError: If either changeset is corrupt, or they mix changesets and patchsets.
            FunctionUnavailableError: If the session extension is not available.
        """
        var size: c_int = 0
        var buf_in: Optional[MutExternalPointer[NoneType]] = None
        # `sqlite3changeset_concat` declares its inputs as `void *`, not `const void *`, but SQLite only
        # reads them: it adds both to a changegroup, which parses them with a changeset iterator and
        # never writes to the input buffer. (`sqlite3changeset_invert` takes the same kind of buffer as
        # `const void *`.) So `concat` borrows both changesets immutably and casts to a mutable pointer
        # only here. Taking them `mut` would add nothing and would reject `concat(x, x)` or
        # concatenating while an iterator borrows the changeset.
        var result = sqlite3changeset_concat(
            c_int(len(self)),
            self.as_bytes().unsafe_ptr().unsafe_bitcast[NoneType]().unsafe_mut_cast[True](),
            c_int(len(other)),
            other.as_bytes().unsafe_ptr().unsafe_bitcast[NoneType]().unsafe_mut_cast[True](),
            Pointer(to=size),
            Pointer(to=buf_in),
        )
        _check(result, "sqlite3changeset_concat")
        return _take_changeset(size, buf_in)

    def __iter__(ref self) -> Self.IteratorType[origin_of(self)]:
        """Loops over the changes, copying each one out as a `ChangeSetChange`.

        Returns:
            A `for`-loop iterator. An error ends the loop early; see `iter()` to check for one.
        """
        return OwnedIterator(ChangeSetIter[ImmOrigin(origin_of(self))](_lazy=self))

    def iter(self, *, invert: Bool = False) raises SlightError -> ChangeSetIter[origin_of(self)]:
        """Returns an iterator over the changes in this changeset.

        ```mojo
        var it = changeset.iter()
        while it.next():
            var op = it.item().operation()
            print(op.table_name, op.code)
        ```

        Args:
            invert: Iterate the changeset as if it had been inverted.

        Returns:
            An iterator positioned before the first change.

        Raises:
            SqliteError: If the iterator cannot be created.
            FunctionUnavailableError: If the session extension is not available.
        """
        return ChangeSetIter(self, invert=invert)


# ── Iteration ───────────────────────────────────────────────────────────


@fieldwise_init
struct ChangeSetOperation(Copyable, Writable):
    """The table and kind of a change, from `ChangeSetItem.operation()`."""

    var table_name: String
    """The table the change applies to."""
    var column_count: Int
    """The number of columns in the table."""
    var code: UpdateOperation
    """Whether the change is an insert, update, or delete."""
    var indirect: Bool
    """Whether the change was made indirectly, e.g. by a trigger or while the session was marked indirect."""


def _owned_value(value: ValueRef) -> Value:
    """Copies a borrowed SQL value into an owned one.

    Args:
        value: The borrowed value.

    Returns:
        The owned copy.
    """
    match value:
        case .integer(v):
            return Value.integer(v)
        case .real(v):
            return Value.real(v)
        case .text(v):
            return Value.text(String(v))
        case .blob(v):
            return Value.blob(List[Byte](v))
        case _:
            return Value()


@fieldwise_init
struct ChangeSetChange(Copyable, Writable):
    """One change in a changeset, copied out so it stays valid after iteration moves on.

    Produced by `for change in changeset` (and `for change in changeset.iter()`), or
    `ChangeSetItem.to_owned()`.
    """

    var table_name: String
    """The table the change applies to."""
    var code: UpdateOperation
    """Whether the change is an insert, update, or delete."""
    var indirect: Bool
    """Whether the change was made indirectly, e.g. by a trigger or while the session was marked indirect."""
    var primary_key: List[Bool]
    """For each column, whether it is part of the table's primary key."""
    var old_values: List[Optional[Value]]
    """Each column's value before the change. Empty for an INSERT. `None` for a column the change
    doesn't record, e.g. an unchanged column of an UPDATE, or a non-key column in a patchset."""
    var new_values: List[Optional[Value]]
    """Each column's value after the change. Empty for a DELETE. `None` for a column the change
    doesn't record, e.g. an unchanged column of an UPDATE."""

    def column_count(self) -> Int:
        """Returns the number of columns in the table.

        Returns:
            The column count.
        """
        return len(self.primary_key)

    def write_to(self, mut writer: Some[Writer]):
        """Writes the operation and table, e.g. `SQLITE_UPDATE users`.

        Args:
            writer: The writer to write to.
        """
        writer.write(self.code, " ", self.table_name)


__enum _ChangeValueKind(ImplicitlyCopyable):
    """Which of a change's values `ChangeSetItem._value` reads."""

    case old
    """The value before the change (`sqlite3changeset_old`)."""
    case new
    """The value after the change (`sqlite3changeset_new`)."""
    case conflict
    """The conflicting row's value (`sqlite3changeset_conflict`)."""


struct ChangeSetItem[origin: ImmOrigin = ImmUntrackedOrigin](Movable):
    """The change a changeset iterator is positioned on.

    Obtained from `ChangeSetIter.item()`, or passed to a `ConflictHandlerFn`. Values read from it
    are only valid until the iterator advances; copy them (e.g. with `String(value)`) to keep them.

    Parameters:
        origin: The iterator the item borrows from, so the iterator (which finalizes SQLite's
            iterator when destroyed) outlives the item. Untracked for the item passed to a
            `ConflictHandlerFn`, which SQLite owns for the duration of the callback.
    """

    var it: MutExternalPointer[sqlite3_changeset_iter]
    """The iterator, positioned on the change. Not owned."""

    def __init__(out self, it: MutExternalPointer[sqlite3_changeset_iter]):
        """Wraps an iterator positioned on a change.

        Args:
            it: The iterator. The item does not take ownership.
        """
        self.it = it

    def operation(self) raises SlightError -> ChangeSetOperation:
        """Returns the change's table, column count, operation, and indirect flag.

        Returns:
            The change's operation.

        Raises:
            SqliteError: `SQLITE_MISUSE` if the iterator is not on a change, e.g. `next()` hasn't
                been called yet.
            FunctionUnavailableError: If the session extension is not available.
        """
        var table: Optional[MutExternalPointer[c_char]] = None
        var n_col: c_int = 0
        var op: c_int = 0
        var indirect: c_int = 0
        _check(
            sqlite3changeset_op(self.it, Pointer(to=table), Pointer(to=n_col), Pointer(to=op), Pointer(to=indirect)),
            "sqlite3changeset_op",
        )
        # `sqlite3changeset_op` always returns SQLITE_OK; the table name is only NULL when the iterator
        # isn't on a change (before `next()`, or for an empty changeset).
        guard case .some(name) = table else:
            raise SqliteError(SqliteResult.MISUSE, "sqlite3changeset_op: the iterator is not on a change")

        return ChangeSetOperation(
            String(CStringSpan(unsafe_from_ptr=name)), Int(n_col), UpdateOperation(Int32(op)), indirect != 0
        )

    def primary_key(self) raises SlightError -> List[Bool]:
        """Returns, for each column of the change's table, whether it is part of the primary key.

        Returns:
            One flag per column.

        Raises:
            SqliteError: If the iterator is not positioned on a change.
            FunctionUnavailableError: If the session extension is not available.
        """
        var maybe_flags: Optional[MutExternalPointer[c_uchar]] = None
        var n_col: c_int = 0
        _check(sqlite3changeset_pk(self.it, Pointer(to=maybe_flags), Pointer(to=n_col)), "sqlite3changeset_pk")
        guard case .some(flags) = maybe_flags else:
            return []

        return [flags[unsafe_offset=i] != 0 for i in range(Int(n_col))]

    def old_value(self, col: Int) raises SlightError -> Optional[ValueRef[origin_of(self)]]:
        """Returns a column's value before the change.

        Available for updates and deletes. For an update, only primary key columns and columns
        the update changed have an old value (in a patchset, only primary key columns).

        Args:
            col: The column index (0-based).

        Returns:
            The value, or `None` if the change does not record one for this column.

        Raises:
            SqliteError: If the change is an insert.
            InvalidColumnIndexError: If `col` is out of range.
            FunctionUnavailableError: If the session extension is not available.
        """
        return self._value[_ChangeValueKind.old](col)

    def new_value(self, col: Int) raises SlightError -> Optional[ValueRef[origin_of(self)]]:
        """Returns a column's value after the change.

        Available for inserts and updates. For an update, only columns the update changed have
        a new value.

        Args:
            col: The column index (0-based).

        Returns:
            The value, or `None` if the change does not record one for this column.

        Raises:
            SqliteError: If the change is a delete.
            InvalidColumnIndexError: If `col` is out of range.
            FunctionUnavailableError: If the session extension is not available.
        """
        return self._value[_ChangeValueKind.new](col)

    def conflict_value(self, col: Int) raises SlightError -> Optional[ValueRef[origin_of(self)]]:
        """Returns a column's value in the conflicting row already in the database.

        Only available inside a `ConflictHandlerFn`, for `data` and `conflict` conflicts.

        Args:
            col: The column index (0-based).

        Returns:
            The value, or `None` if SQLite does not provide one.

        Raises:
            SqliteError: If called outside a conflict handler or for another conflict type.
            InvalidColumnIndexError: If `col` is out of range.
            FunctionUnavailableError: If the session extension is not available.
        """
        return self._value[_ChangeValueKind.conflict](col)

    def _value[which: _ChangeValueKind](self, col: Int) raises SlightError -> Optional[ValueRef[origin_of(self)]]:
        """Shared implementation of `old_value`, `new_value`, and `conflict_value`.

        Parameters:
            which: Which of the change's values to read.

        Args:
            col: The column index (0-based).

        Returns:
            The value, or `None`.

        Raises:
            SqliteError: If SQLite rejects the call.
            InvalidColumnIndexError: If `col` is out of range.
        """
        var count = self.operation().column_count
        if col < 0 or col >= count:
            raise InvalidColumnIndexError(col, count)
        var value: Optional[MutExternalPointer[sqlite3_value]] = None

        comptime match which:
            case .old:
                _check(sqlite3changeset_old(self.it, c_int(col), Pointer(to=value)), "sqlite3changeset_old")
            case .new:
                _check(sqlite3changeset_new(self.it, c_int(col), Pointer(to=value)), "sqlite3changeset_new")
            case .conflict:
                _check(
                    sqlite3changeset_conflict(self.it, c_int(col), Pointer(to=value)),
                    "sqlite3changeset_conflict",
                )

        guard case .some(v) = value else:
            return None
        return ValueRef[origin_of(self)](v)

    def to_owned(self) raises SlightError -> ChangeSetChange:
        """Copies the change, so it stays valid after the iterator moves on.

        Returns:
            The change's table, operation, primary key, and old and new values.

        Raises:
            SqliteError: If the iterator is not positioned on a change.
            FunctionUnavailableError: If the session extension is not available.
        """
        var op = self.operation()
        var old_values = List[Optional[Value]]()
        var new_values = List[Optional[Value]]()
        # sqlite3changeset_old is only allowed for an UPDATE or DELETE, and _new for an INSERT or UPDATE.
        var has_old = True
        var has_new = True
        match op.code:
            case .insert:
                has_old = False
            case .delete:
                has_new = False
            case _:
                pass
        if has_old:
            for i in range(op.column_count):
                var v = self.old_value(i)
                old_values.append(Optional(_owned_value(v.value())) if v else None)
        if has_new:
            for i in range(op.column_count):
                var v = self.new_value(i)
                new_values.append(Optional(_owned_value(v.value())) if v else None)

        return ChangeSetChange(
            table_name=op.table_name.copy(),
            code=op.code,
            indirect=op.indirect,
            primary_key=self.primary_key(),
            old_values=old_values^,
            new_values=new_values^,
        )

    def fk_conflicts(self) raises SlightError -> Int:
        """Returns the number of foreign key violations left by the apply.

        Only available inside a `ConflictHandlerFn` for a `foreign_key` conflict.

        Returns:
            The number of violations.

        Raises:
            SqliteError: If called in any other situation.
            FunctionUnavailableError: If the session extension is not available.
        """
        var n: c_int = 0
        _check(sqlite3changeset_fk_conflicts(self.it, Pointer(to=n)), "sqlite3changeset_fk_conflicts")
        return Int(n)


struct ChangeSetIter[origin: ImmOrigin](FallibleIterator, Movable):
    """An iterator over the changes in a `ChangeSet`, from `ChangeSet.iter()`.

    Call `next()` to advance to each change and `item()` to read it in place, or loop with `for`
    to get each change copied out as a `ChangeSetChange`. A `for` loop can't raise, so an error
    (e.g. a corrupt changeset) ends it early; loop over a named iterator and call
    `raise_if_error()` afterwards to check:

    ```mojo
    var it = changeset.iter()
    for change in it:
        print(change)
    it.raise_if_error()
    ```

    Parameters:
        origin: The origin of the changeset being iterated, which must outlive the iterator.
    """

    comptime Element = ChangeSetChange
    """The type a `for` loop produces."""

    var changeset: Pointer[ChangeSet, Self.origin]
    """The changeset being iterated."""
    var it: Optional[MutExternalPointer[sqlite3_changeset_iter]]
    """The SQLite iterator, or `None` until it has been started."""
    var invert: Bool
    """Whether to iterate the changeset as if it had been inverted."""
    var error: Optional[SlightError]
    """The error that ended a `for` loop, if any."""

    def __init__(out self, ref[Self.origin] changeset: ChangeSet, *, invert: Bool = False) raises SlightError:
        """Creates an iterator positioned before the first change.

        Args:
            changeset: The changeset to iterate.
            invert: Iterate the changeset as if it had been inverted.

        Raises:
            SqliteError: If the iterator cannot be created.
            FunctionUnavailableError: If the session extension is not available.
        """
        self = Self(_lazy=changeset, invert=invert)
        self._start()

    def __init__(out self, *, ref[Self.origin] _lazy: ChangeSet, invert: Bool = False):
        """Creates an iterator that starts SQLite's iterator on the first `next()`.

        Used by `ChangeSet.__iter__`, which can't raise.

        Args:
            _lazy: The changeset to iterate.
            invert: Iterate the changeset as if it had been inverted.
        """
        self.changeset = Pointer(to=_lazy)
        self.it = None
        self.invert = invert
        self.error = None

    def _start(mut self) raises SlightError:
        """Starts SQLite's iterator, if it hasn't been started yet.

        Raises:
            SqliteError: If the iterator cannot be created.
            FunctionUnavailableError: If the session extension is not available.
        """
        if self.it:
            return

        var maybe_it: Optional[MutExternalPointer[sqlite3_changeset_iter]] = None
        var flags = SQLITE_CHANGESETSTART_INVERT if self.invert else c_int(0)
        var bytes = self.changeset[].as_bytes()

        # `sqlite3changeset_start_v2` takes `void *`, but the iterator only reads the buffer (see the
        # comment in `ChangeSet.concat`), so the changeset stays immutably borrowed.
        _check(
            sqlite3changeset_start_v2(
                Pointer(to=maybe_it),
                c_int(len(bytes)),
                bytes.unsafe_ptr().unsafe_bitcast[NoneType]().unsafe_mut_cast[True](),
                flags,
            ),
            "sqlite3changeset_start_v2",
        )
        guard case .some(it) = maybe_it else:
            raise SqliteError(SqliteResult.NO_MEM, String("sqlite3changeset_start_v2 returned no iterator"))
        self.it = it

    def __deinit__(deinit self):
        """Finalizes the iterator, ignoring any error. Call `finalize()` to see errors."""
        if self.it:
            try:
                _ = sqlite3changeset_finalize(self.it.value())
            except:
                pass

    def finalize(deinit self) raises SlightError:
        """Finalizes the iterator.

        Raises:
            SqliteError: If iteration stopped because the changeset is corrupt.
            FunctionUnavailableError: If the session extension is not available.
        """
        if self.it:
            _check(sqlite3changeset_finalize(self.it.value()), "sqlite3changeset_finalize")

    def next(mut self) raises SlightError -> Bool:
        """Advances to the next change.

        Returns:
            `True` if the iterator is on a change, `False` once every change has been visited.

        Raises:
            SqliteError: If the changeset is corrupt.
            FunctionUnavailableError: If the session extension is not available.
        """
        self._start()
        var rc = sqlite3changeset_next(self.it.value())
        if rc == SqliteResult.ROW:
            return True
        if rc == SqliteResult.DONE:
            return False
        raise SqliteError(rc, String("sqlite3changeset_next failed: ", rc))

    def item(self) -> ChangeSetItem[origin_of(self)]:
        """Returns the change the iterator is positioned on, without copying it.

        Call `next()` first. Use `item().to_owned()` to keep a copy.

        Returns:
            The current change. It is only valid until the next call to `next()`.
        """
        return ChangeSetItem[origin_of(self)](self.it.value())

    def __iter__(mut self) -> BorrowedIterator[Self, origin_of(self)]:
        """Loops over the remaining changes, copying each one out.

        Returns:
            A `for`-loop iterator that leaves this iterator usable for `raise_if_error()`.
        """
        return BorrowedIterator(Pointer(to=self))

    def raise_if_error(self) raises SlightError:
        """Re-raises the error that ended a `for` loop over this iterator, if there was one.

        Raises:
            SlightError: The error that stopped iteration.
        """
        if self.error:
            raise self.error.value().copy()

    def _advance(mut self) raises SlightError -> Bool:
        """Moves to the next change, for a `for` loop.

        Returns:
            True if there is a change, False when iteration is complete.

        Raises:
            SlightError: If the changeset is corrupt.
        """
        return self.next()

    def _current(mut self) raises SlightError -> ChangeSetChange:
        """Copies out the change `_advance()` just moved to.

        Returns:
            The change.

        Raises:
            SlightError: If reading the change fails.
        """
        return self.item().to_owned()

    def _set_error(mut self, var error: SlightError):
        """Stores the error that ended a `for` loop.

        Args:
            error: The error.
        """
        self.error = error^


# ── ChangeGroup ─────────────────────────────────────────────────────────


struct ChangeGroup(Movable):
    """Combines several changesets into one.

    Unlike `ChangeSet.concat()`, a changegroup merges any number of changesets and consolidates
    changes to the same row (e.g. an insert followed by a delete cancels out).
    """

    var group: MutExternalPointer[sqlite3_changegroup]
    """The SQLite changegroup."""

    def __init__(out self) raises SlightError:
        """Creates an empty changegroup.

        Raises:
            SqliteError: If SQLite runs out of memory.
            FunctionUnavailableError: If the session extension is not available.
        """
        var maybe_group: Optional[MutExternalPointer[sqlite3_changegroup]] = None
        _check(sqlite3changegroup_new(Pointer(to=maybe_group)), "sqlite3changegroup_new")
        guard case .some(group) = maybe_group else:
            raise SqliteError(SqliteResult.NO_MEM, "sqlite3changegroup_new returned no changegroup")
        self.group = group

    def __deinit__(deinit self):
        """Deletes the changegroup."""
        try:
            sqlite3changegroup_delete(self.group)
        except:
            pass

    def add(mut self, changeset: ChangeSet) raises SlightError:
        """Adds a changeset to the group.

        Args:
            changeset: The changeset to add.

        Raises:
            SqliteError: If the changeset is corrupt or mixes changesets and patchsets.
            FunctionUnavailableError: If the session extension is not available.
        """
        # `sqlite3changegroup_add` takes `void *`, but it only parses the buffer and copies the changes
        # into the group (see the comment in `ChangeSet.concat`), so the changeset stays immutably borrowed.
        _check(
            sqlite3changegroup_add(
                self.group,
                c_int(len(changeset)),
                changeset.as_bytes().unsafe_ptr().unsafe_bitcast[NoneType]().unsafe_mut_cast[True](),
            ),
            "sqlite3changegroup_add",
        )

    def output(mut self) raises SlightError -> ChangeSet:
        """Returns a changeset with the combined effect of every changeset added so far.

        Returns:
            The combined changeset.

        Raises:
            SqliteError: If SQLite runs out of memory.
            FunctionUnavailableError: If the session extension is not available.
        """
        var size: c_int = 0
        var buf: Optional[MutExternalPointer[NoneType]] = None
        _check(
            sqlite3changegroup_output(self.group, Pointer(to=size), Pointer(to=buf)),
            "sqlite3changegroup_output",
        )
        return _take_changeset(size, buf)


# ── Session ─────────────────────────────────────────────────────────────


def _table_filter_callback(ctx: MutExternalPointer[NoneType], table: ImmExternalPointer[c_char]) abi("C") -> c_int:
    """C-compatible table filter for sessions and `Connection.apply()`.

    Args:
        ctx: Void pointer whose address value IS the `TableFilterFn` pointer.
        table: The table name.

    Returns:
        1 to include the table, 0 to skip it.
    """
    var fn_as_int = Int(ctx)
    var callback = Pointer(to=fn_as_int).unsafe_bitcast[TableFilterFn]()[]
    return c_int(1) if callback(String(CStringSpan(unsafe_from_ptr=table))) else c_int(0)


def _table_filter_trampoline_ptr() -> MutExternalPointer[SessionTableFilterCallbackFn]:
    """Builds a stable pointer to `_table_filter_callback`.

    Returns:
        A pointer suitable for passing as `xFilter`.
    """
    var fn_val: SessionTableFilterCallbackFn = _table_filter_callback
    return Pointer(to=fn_val).unsafe_bitcast[MutExternalPointer[SessionTableFilterCallbackFn]]()[]


def _fn_ctx(callback: TableFilterFn) -> MutExternalPointer[NoneType]:
    """Encodes a `TableFilterFn` as the context pointer `_table_filter_callback` expects.

    Args:
        callback: The filter.

    Returns:
        The function's address as a `void *`.
    """
    var fn_val = callback
    return Pointer(to=fn_val).unsafe_bitcast[MutExternalPointer[NoneType]]()[]


struct Session[conn: MutOrigin](Movable):
    """Records changes made to a connection's tables; created with `Connection.session()`.

    Nothing is recorded until tables are attached with `attach()`. Only tables with a declared
    PRIMARY KEY are recorded, unless `set_rowid_tables(True)` is called first.

    A session uses the connection's pre-update hook, so while a session exists the connection
    cannot register its own (see `Connection.register_preupdate_hook()`).

    Parameters:
        conn: The origin of the connection, which must outlive the session.
    """

    var connection: Pointer[Connection, Self.conn]
    """The connection the session records."""
    var session: MutExternalPointer[sqlite3_session]
    """The SQLite session object."""

    def __init__(out self, connection: Pointer[Connection, Self.conn], var db_name: String = "main") raises SlightError:
        """Creates a session recording database `db_name` of `connection`.

        Args:
            connection: The connection to record.
            db_name: The attached database to record, e.g. `main`.

        Raises:
            SqliteError: If the connection has a pre-update hook registered, or SQLite fails.
            FunctionUnavailableError: If the session extension is not available.
        """
        if connection[]._preupdate_hook_registered:
            raise SqliteError(
                SqliteResult.MISUSE,
                String("cannot create a session while a pre-update hook is registered; call clear_preupdate_hook()"),
            )
        var session: Optional[MutExternalPointer[sqlite3_session]] = None
        var rc = sqlite3session_create(connection[].unsafe_ptr(), db_name.as_c_string_span().ptr(), Pointer(to=session))
        if rc != SqliteResult.OK or not session:
            raise connection[].decode_error(rc)

        self.connection = connection
        self.session = session.value()
        self.connection[]._session_count += 1

    def __deinit__(deinit self):
        """Deletes the session."""
        try:
            sqlite3session_delete(self.session)
        except:
            pass
        self.connection[]._session_count -= 1

    def attach(mut self, var table: Optional[String] = None) raises SlightError:
        """Starts recording changes to `table`, or to every table when `table` is `None`.

        Args:
            table: The table to record, or `None` for all tables, including ones created later.

        Raises:
            SqliteError: If SQLite fails.
            FunctionUnavailableError: If the session extension is not available.
        """
        self.connection[].raise_if_error(
            sqlite3session_attach(self.session, Optional(table.value().as_c_string_span().ptr()) if table else None)
        )

    def set_table_filter(mut self, filter: TableFilterFn) raises FunctionUnavailableError:
        """Records only the tables `filter` accepts, when tables are attached with `attach()` (no argument).

        Args:
            filter: Receives each table name; returns `True` to record the table.

        Raises:
            FunctionUnavailableError: If the session extension is not available.
        """
        sqlite3session_table_filter(self.session, _table_filter_trampoline_ptr(), _fn_ctx(filter))

    def clear_table_filter(mut self) raises FunctionUnavailableError:
        """Removes the table filter.

        Raises:
            FunctionUnavailableError: If the session extension is not available.
        """
        sqlite3session_table_filter(self.session, None, _NULL_PTR)

    def changeset(mut self) raises SlightError -> ChangeSet:
        """Returns the changes recorded so far as a changeset.

        A changeset records every column's old and new values, so it can be inverted and can
        detect conflicts precisely.

        Returns:
            The changeset.

        Raises:
            SqliteError: If SQLite fails.
            FunctionUnavailableError: If the session extension is not available.
        """
        var size: c_int = 0
        var buf: Optional[MutExternalPointer[NoneType]] = None
        self.connection[].raise_if_error(sqlite3session_changeset(self.session, Pointer(to=size), Pointer(to=buf)))
        return _take_changeset(size, buf)

    def patchset(mut self) raises SlightError -> ChangeSet:
        """Returns the changes recorded so far as a patchset.

        A patchset is smaller than a changeset: deletes record only the primary key and updates
        only the new values of changed columns. It cannot be inverted.

        Returns:
            The patchset.

        Raises:
            SqliteError: If SQLite fails.
            FunctionUnavailableError: If the session extension is not available.
        """
        var size: c_int = 0
        var buf: Optional[MutExternalPointer[NoneType]] = None
        self.connection[].raise_if_error(sqlite3session_patchset(self.session, Pointer(to=size), Pointer(to=buf)))
        return _take_changeset(size, buf)

    def diff(mut self, var from_db: String, var table: String) raises SlightError:
        """Records the changes that would turn `table` in database `from_db` into the session's copy.

        Both databases must be attached to the connection and `table` must have the same schema
        in both. The table must already be attached to the session.

        Args:
            from_db: The attached database to compare against.
            table: The table to compare.

        Raises:
            SqliteError: If the schemas differ or SQLite fails, with SQLite's message.
            FunctionUnavailableError: If the session extension is not available.
        """
        var maybe_errmsg: Optional[MutExternalPointer[c_char]] = None
        var rc = sqlite3session_diff(
            self.session, from_db.as_c_string_span().ptr(), table.as_c_string_span().ptr(), Pointer(to=maybe_errmsg)
        )
        if rc == SqliteResult.OK:
            return

        guard case .some(errmsg) = maybe_errmsg else:
            raise self.connection[].decode_error(rc)

        var msg = String(CStringSpan(unsafe_from_ptr=errmsg))
        sqlite3_free(errmsg.unsafe_bitcast[NoneType]())
        raise SqliteError(rc, msg^)

    def is_empty(self) raises FunctionUnavailableError -> Bool:
        """Returns whether the session has recorded no changes.

        Returns:
            `True` if no changes have been recorded.

        Raises:
            FunctionUnavailableError: If the session extension is not available.
        """
        return sqlite3session_isempty(self.session) != 0

    def is_enabled(self) raises FunctionUnavailableError -> Bool:
        """Returns whether the session is recording changes.

        Returns:
            `True` if the session is enabled.

        Raises:
            FunctionUnavailableError: If the session extension is not available.
        """
        return sqlite3session_enable(self.session, -1) != 0

    def set_enabled(mut self, enabled: Bool) raises FunctionUnavailableError:
        """Pauses or resumes recording. Sessions start enabled.

        Args:
            enabled: Whether to record changes.

        Raises:
            FunctionUnavailableError: If the session extension is not available.
        """
        _ = sqlite3session_enable(self.session, c_int(1) if enabled else c_int(0))

    def is_indirect(self) raises FunctionUnavailableError -> Bool:
        """Returns whether changes are currently recorded as indirect.

        Returns:
            `True` if the indirect flag is set.

        Raises:
            FunctionUnavailableError: If the session extension is not available.
        """
        return sqlite3session_indirect(self.session, -1) != 0

    def set_indirect(mut self, indirect: Bool) raises FunctionUnavailableError:
        """Marks changes recorded from now on as indirect (or direct again).

        Changes made by triggers and foreign key actions are always indirect.

        Args:
            indirect: Whether to mark changes as indirect.

        Raises:
            FunctionUnavailableError: If the session extension is not available.
        """
        _ = sqlite3session_indirect(self.session, c_int(1) if indirect else c_int(0))

    def set_rowid_tables(mut self, enabled: Bool) raises SlightError:
        """Records tables without a declared PRIMARY KEY too, keyed by their rowid.

        Must be called before any table is attached. Requires SQLite 3.43.0 or later.

        Args:
            enabled: Whether to record tables without a primary key.

        Raises:
            SqliteError: If tables are already attached or SQLite is too old.
            FunctionUnavailableError: If the session extension is not available.
        """
        var value = c_int(1) if enabled else c_int(0)
        self.connection[].raise_if_error(
            sqlite3session_object_config(self.session, SQLITE_SESSION_OBJCONFIG_ROWID, Pointer(to=value)),
        )

    def set_size_tracking(mut self, enabled: Bool) raises SlightError:
        """Enables `changeset_size()`. Must be called before any table is attached.

        Args:
            enabled: Whether to track the size of the changeset.

        Raises:
            SqliteError: If tables are already attached.
            FunctionUnavailableError: If the session extension is not available.
        """
        var value = c_int(1) if enabled else c_int(0)
        self.connection[].raise_if_error(
            sqlite3session_object_config(self.session, SQLITE_SESSION_OBJCONFIG_SIZE, Pointer(to=value)),
        )

    def changeset_size(self) raises FunctionUnavailableError -> Int64:
        """Returns the size of the changeset `changeset()` would return, without building it.

        Returns:
            The size in bytes, or 0 unless `set_size_tracking(True)` was called.

        Raises:
            FunctionUnavailableError: If the session extension is not available.
        """
        return sqlite3session_changeset_size(self.session)

    def memory_used(self) raises FunctionUnavailableError -> Int64:
        """Returns the heap memory the session is using.

        Returns:
            The number of bytes.

        Raises:
            FunctionUnavailableError: If the session extension is not available.
        """
        return sqlite3session_memory_used(self.session)


# ── Apply ───────────────────────────────────────────────────────────────


struct _ApplyContext:
    """State shared with the C callbacks during `Connection.apply()`."""

    var conflict: ConflictHandlerFn
    """The user's conflict handler."""
    var filter: Optional[TableFilterFn]
    """The user's table filter, if any."""
    var error: Optional[SlightError]
    """The first error the conflict handler raised, re-raised once the apply returns."""

    def __init__(out self, conflict: ConflictHandlerFn, filter: Optional[TableFilterFn]):
        """Creates the context.

        Args:
            conflict: The conflict handler.
            filter: The table filter, if any.
        """
        self.conflict = conflict
        self.filter = filter
        self.error = None


def _apply_filter_callback(ctx: MutExternalPointer[NoneType], table: ImmExternalPointer[c_char]) abi("C") -> c_int:
    """C-compatible table filter for `sqlite3changeset_apply_v2`.

    Args:
        ctx: Pointer to the `_ApplyContext`.
        table: The table name.

    Returns:
        1 to apply changes to the table, 0 to skip them.
    """
    var context = ctx.unsafe_bitcast[_ApplyContext]()
    guard case .some(filt) = context[].filter else:
        return c_int(1)
    return c_int(1) if filt(String(CStringSpan(unsafe_from_ptr=table))) else c_int(0)


def _apply_conflict_callback(
    ctx: MutExternalPointer[NoneType], conflict: c_int, it: MutExternalPointer[sqlite3_changeset_iter]
) abi("C") -> c_int:
    """C-compatible conflict handler for `sqlite3changeset_apply_v2`.

    Errors the user's handler raises can't cross into C, so they are stored in the context and
    the apply is aborted; `Connection.apply()` re-raises them.

    Args:
        ctx: Pointer to the `_ApplyContext`.
        conflict: The `SQLITE_CHANGESET_*` conflict type.
        it: The iterator positioned on the conflicting change.

    Returns:
        The `SQLITE_CHANGESET_*` resolution.
    """
    var context = ctx.unsafe_bitcast[_ApplyContext]()
    try:
        var item = ChangeSetItem(it)
        return context[].conflict(ConflictType(conflict), item).code()
    except e:
        if not context[].error:
            context[].error = e^
        return SQLITE_CHANGESET_ABORT


def _apply_filter_trampoline_ptr() -> MutExternalPointer[SessionTableFilterCallbackFn]:
    """Builds a stable pointer to `_apply_filter_callback`.

    Returns:
        A pointer suitable for passing as `xFilter` to `sqlite3changeset_apply_v2`.
    """
    var fn_val: SessionTableFilterCallbackFn = _apply_filter_callback
    return Pointer(to=fn_val).unsafe_bitcast[MutExternalPointer[SessionTableFilterCallbackFn]]()[]


def _apply_conflict_trampoline_ptr() -> MutExternalPointer[ChangeSetConflictCallbackFn]:
    """Builds a stable pointer to `_apply_conflict_callback`.

    Returns:
        A pointer suitable for passing as `xConflict` to `sqlite3changeset_apply_v2`.
    """
    var fn_val: ChangeSetConflictCallbackFn = _apply_conflict_callback
    return Pointer(to=fn_val).unsafe_bitcast[MutExternalPointer[ChangeSetConflictCallbackFn]]()[]
