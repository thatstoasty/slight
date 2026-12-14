"""Commit, rollback, update, and pre-update hooks.

This module provides the Mojo-facing callback types and C-ABI trampolines
used to bridge user-defined Mojo functions to the SQLite
`sqlite3_commit_hook()`, `sqlite3_rollback_hook()`, `sqlite3_update_hook()`, and
`sqlite3_preupdate_hook()` APIs.

The primary entry points are `Connection.register_commit_hook()`,
`Connection.register_rollback_hook()`, `Connection.register_update_hook()`, and
`Connection.register_preupdate_hook()`.

See:
- https://www.sqlite.org/c3ref/commit_hook.html
- https://www.sqlite.org/c3ref/update_hook.html
- https://www.sqlite.org/c3ref/preupdate_blobwrite.html
"""

from slight.checkpoint import CheckpointMode
from slight.error import SlightError, SqliteError
from slight.ffi.types import (
    CommitHookCallbackFn,
    MutExternalPointer,
    PreupdateHookCallbackFn,
    RollbackHookCallbackFn,
    UpdateHookCallbackFn,
    WALHookCallbackFn,
    sqlite3_connection,
    sqlite3_value,
)
from slight.result import SqliteResult
from slight.statement import InvalidColumnIndexError
from slight.types.value_ref import ValueRef
from std.ffi import CStringSpan, c_char, c_int
from std.memory import MutPointer
from std.os import abort

from slight.ffi import sqlite3


# ── Update operation codes ─────────────────────────────────────────────


__enum UpdateOperation(Equatable, ImplicitlyCopyable, Writable):
    """The kind of row-level change reported by an update hook callback.

    Corresponds to the `SQLITE_INSERT`, `SQLITE_UPDATE`, and `SQLITE_DELETE`
    action codes; see `code()`.
    """

    case insert
    """`SQLITE_INSERT`: A new row was inserted."""
    case delete
    """`SQLITE_DELETE`: A row was deleted."""
    case update
    """`SQLITE_UPDATE`: A row was updated."""

    def __init__(out self, code: Int32):
        """Converts a raw action code, as passed to an update hook.

        Args:
            code: The raw action code.

        Notes:
            The update hook only ever receives the three codes above, so any other value aborts.
        """
        if code == 18:
            self = Self.insert
        elif code == 9:
            self = Self.delete
        elif code == 23:
            self = Self.update
        else:
            abort(t"[UNREACHABLE] invalid update hook action code: {code}")

    def code(self) -> Int32:
        """Returns the raw `SQLITE_*` action code.

        Returns:
            The integer code SQLite uses for this operation.
        """
        match self:
            case .insert:
                return 18
            case .delete:
                return 9
            case .update:
                return 23

    def __eq__(self, other: Self) -> Bool:
        """Test equality.

        Args:
            other: The other operation.

        Returns:
            True if both are the same operation.
        """
        return self.code() == other.code()

    def write_to(self, mut writer: Some[Writer]):
        """Write a human-readable representation.

        Args:
            writer: The writer to write to.
        """
        match self:
            case .insert:
                writer.write("SQLITE_INSERT")
            case .delete:
                writer.write("SQLITE_DELETE")
            case .update:
                writer.write("SQLITE_UPDATE")


# ── Callback types ──────────────────────────────────────────────────────


comptime CommitHookFn = def() thin -> Bool
"""User-provided commit hook callback type for `Connection.register_commit_hook()`.

Return `True` to veto the commit and convert it into a rollback, or `False`
to allow the commit to proceed.
"""

comptime RollbackHookFn = def() thin -> NoneType
"""User-provided rollback hook callback type for `Connection.register_rollback_hook()`.

Invoked whenever a transaction is rolled back.
"""

comptime UpdateHookFn = def(UpdateOperation, String, String, Int64) thin -> NoneType
"""User-provided update hook callback type for `Connection.register_update_hook()`.

Invoked whenever a row is inserted, updated, or deleted in a rowid table.
Receives the operation type, the database name, the table name, and the
rowid of the affected row.
"""


comptime PreupdateHookFn = def(UpdateOperation, String, String, PreupdateCase) thin -> NoneType
"""User-provided pre-update hook callback type for `Connection.register_preupdate_hook()`.

Invoked before each row is inserted, updated, or deleted, in rowid and
WITHOUT ROWID tables alike. Receives the operation type, the database name,
the table name, and a `PreupdateCase` for reading the row's values.
"""


# ── Pre-update case ─────────────────────────────────────────────────────


struct PreupdateCase:
    """The row change a pre-update hook is being called for.

    Reads the row's column values as they are before the change (`old_value`) and as they
    will be after it (`new_value`). It is only valid while the hook callback runs, so it is
    passed by reference and can be neither copied nor moved out of the callback.
    """

    var db: MutExternalPointer[sqlite3_connection]
    """The connection the change is happening on."""
    var operation: UpdateOperation
    """The kind of change: insert, update, or delete."""
    var _old_key: Int64
    """The rowid of the row before the change (`iKey1`)."""
    var _new_key: Int64
    """The rowid of the row after the change (`iKey2`)."""

    def __init__(
        out self,
        db: MutExternalPointer[sqlite3_connection],
        operation: UpdateOperation,
        old_key: Int64,
        new_key: Int64,
    ):
        """Creates the case passed to a pre-update hook callback.

        Args:
            db: The connection the change is happening on.
            operation: The kind of change.
            old_key: The rowid of the row before the change.
            new_key: The rowid of the row after the change.
        """
        self.db = db
        self.operation = operation
        self._old_key = old_key
        self._new_key = new_key

    def column_count(self) -> Int:
        """Returns the number of columns in the row being changed.

        Returns:
            The number of columns.
        """
        try:
            return Int(sqlite3.sqlite3_preupdate_count(self.db))
        except:
            # Unreachable: `sqlite3_preupdate_count` ships with `sqlite3_preupdate_hook`,
            # which must exist for this callback to run at all.
            return 0

    def depth(self) -> Int:
        """Returns the trigger depth of the change.

        Returns:
            0 if the change was made directly by a statement, 1 if it was made by a trigger
            that statement fired, 2 for a trigger fired by that trigger, and so on.
        """
        try:
            return Int(sqlite3.sqlite3_preupdate_depth(self.db))
        except:
            # Unreachable: `sqlite3_preupdate_depth` ships with `sqlite3_preupdate_hook`.
            return 0

    def blob_write_column(self) -> Optional[Int]:
        """Returns the column being written, if the change comes from an incremental BLOB write.

        SQLite reports a `Blob.write()` to the hook as a delete, since the row's new values
        are not available; use this to tell it apart from a real delete.

        Returns:
            The index of the column being written by `Blob.write()`, or `None` for any other
            change (and when the loaded libsqlite3, older than 3.36, cannot tell).
        """
        try:
            var col = sqlite3.sqlite3_preupdate_blobwrite(self.db)
            if col >= 0:
                return Int(col)
        except:
            pass
        return None

    def old_rowid(self) -> Optional[Int64]:
        """Returns the rowid of the row before the change.

        For WITHOUT ROWID tables the value is meaningless.

        Returns:
            The rowid for an update or delete, or `None` for an insert.
        """
        if self.operation == UpdateOperation.insert:
            return None
        return self._old_key

    def new_rowid(self) -> Optional[Int64]:
        """Returns the rowid of the row after the change.

        For WITHOUT ROWID tables the value is meaningless.

        Returns:
            The rowid for an insert or update, or `None` for a delete.
        """
        if self.operation == UpdateOperation.delete:
            return None
        return self._new_key

    def old_value(self, col: Int) raises SlightError -> ValueRef[origin_of(self)]:
        """Returns a column's value as it is before the change.

        Args:
            col: The column index (0-based).

        Returns:
            The value, valid until the callback returns.

        Raises:
            SqliteError: If the change is an insert, which has no old row.
            InvalidColumnIndexError: If `col` is out of range.
        """
        return self._value[new=False](col)

    def new_value(self, col: Int) raises SlightError -> ValueRef[origin_of(self)]:
        """Returns a column's value as it will be after the change.

        Args:
            col: The column index (0-based).

        Returns:
            The value, valid until the callback returns.

        Raises:
            SqliteError: If the change is a delete, which has no new row.
            InvalidColumnIndexError: If `col` is out of range.
        """
        return self._value[new=True](col)

    def _value[new: Bool](self, col: Int) raises SlightError -> ValueRef[origin_of(self)]:
        """Shared implementation of `old_value` and `new_value`.

        Parameters:
            new: Whether to read the new value rather than the old one.

        Args:
            col: The column index (0-based).

        Returns:
            The value.

        Raises:
            SqliteError: If SQLite rejects the call for this kind of change.
            InvalidColumnIndexError: If `col` is out of range.
        """
        var count = self.column_count()
        if col < 0 or col >= count:
            raise InvalidColumnIndexError(col, count)

        comptime name = "sqlite3_preupdate_new" if new else "sqlite3_preupdate_old"
        var value = MutExternalPointer[sqlite3_value].unsafe_dangling()
        var rc: SqliteResult
        try:
            comptime if new:
                rc = sqlite3.sqlite3_preupdate_new(self.db, Int32(col), Pointer(to=value))
            else:
                rc = sqlite3.sqlite3_preupdate_old(self.db, Int32(col), Pointer(to=value))
        except:
            # Unreachable in practice: both functions ship with `sqlite3_preupdate_hook`.
            raise SqliteError(SqliteResult.MISUSE, String(name, " is unavailable"))

        if rc != SqliteResult.OK:
            raise SqliteError(
                rc, String(name, " is only valid for ", "inserts and updates" if new else "updates and deletes")
            )
        return ValueRef[origin_of(self)](value)


# ── C-compatible callbacks ──────────────────────────────────────────────


def _commit_hook_callback(ctx: MutExternalPointer[NoneType]) abi("C") -> c_int:
    """C-compatible callback for `sqlite3_commit_hook`.

    Reconstructs the user's `CommitHookFn` from the `ctx` void pointer and
    invokes it. A non-zero return converts the commit into a rollback.

    A cleared hook is unregistered with a NULL `xCallback`, so SQLite never
    invokes this trampoline once cleared; `ctx` is always a live callback.

    Args:
        ctx: Void pointer whose address value IS the `CommitHookFn` pointer.

    Returns:
        Non-zero to veto the commit (convert to rollback), zero to allow it.
    """
    var fn_as_int = Int(ctx)
    var callback = Pointer(to=fn_as_int).unsafe_bitcast[CommitHookFn]()[]
    if callback():
        return c_int(1)
    return c_int(0)


def _rollback_hook_callback(ctx: MutExternalPointer[NoneType]) abi("C"):
    """C-compatible callback for `sqlite3_rollback_hook`.

    Reconstructs the user's `RollbackHookFn` from the `ctx` void pointer and
    invokes it.

    A cleared hook is unregistered with a NULL `xCallback`, so SQLite never
    invokes this trampoline once cleared; `ctx` is always a live callback.

    Args:
        ctx: Void pointer whose address value IS the `RollbackHookFn` pointer.
    """
    var fn_as_int = Int(ctx)
    var callback = Pointer(to=fn_as_int).unsafe_bitcast[RollbackHookFn]()[]
    callback()


def _update_hook_callback(
    ctx: MutExternalPointer[NoneType],
    op: c_int,
    db_name: MutExternalPointer[c_char],
    table_name: MutExternalPointer[c_char],
    rowid: Int64,
):
    """C-compatible callback for `sqlite3_update_hook`.

    Reconstructs the user's `UpdateHookFn` from the `ctx` void pointer,
    decodes the database and table names, and invokes it.

    A cleared hook is unregistered with a NULL `xCallback`, so SQLite never
    invokes this trampoline once cleared; `ctx` is always a live callback.

    Args:
        ctx: Void pointer whose address value IS the `UpdateHookFn` pointer.
        op: The operation code (SQLITE_INSERT, SQLITE_UPDATE, SQLITE_DELETE).
        db_name: The database name (e.g. "main"), as a `const char*`.
        table_name: The name of the affected table, as a `const char*`.
        rowid: The rowid of the row affected by the change.
    """
    var fn_as_int = Int(ctx)
    var callback = Pointer(to=fn_as_int).unsafe_bitcast[UpdateHookFn]()[]
    var db_str = String(CStringSpan(unsafe_from_ptr=db_name.unsafe_mut_cast[False]()))
    var table_str = String(CStringSpan(unsafe_from_ptr=table_name.unsafe_mut_cast[False]()))
    callback(
        UpdateOperation(Int32(op)),
        db_str,
        table_str,
        rowid,
    )


def _preupdate_hook_callback(
    ctx: MutExternalPointer[NoneType],
    db: MutExternalPointer[sqlite3_connection],
    op: c_int,
    db_name: MutExternalPointer[c_char],
    table_name: MutExternalPointer[c_char],
    old_key: Int64,
    new_key: Int64,
) abi("C"):
    """C-compatible callback for `sqlite3_preupdate_hook`.

    Reconstructs the user's `PreupdateHookFn` from the `ctx` void pointer,
    decodes the database and table names, and invokes it with a
    `PreupdateCase` for the change.

    A cleared hook is unregistered with a NULL `xPreUpdate`, so SQLite never
    invokes this trampoline once cleared; `ctx` is always a live callback.

    Args:
        ctx: Void pointer whose address value IS the `PreupdateHookFn` pointer.
        db: The connection the change is happening on.
        op: The operation code (SQLITE_INSERT, SQLITE_UPDATE, SQLITE_DELETE).
        db_name: The database name (e.g. "main"), as a `const char*`.
        table_name: The name of the affected table, as a `const char*`.
        old_key: The rowid of the row before the change.
        new_key: The rowid of the row after the change.
    """
    var fn_as_int = Int(ctx)
    var callback = Pointer(to=fn_as_int).unsafe_bitcast[PreupdateHookFn]()[]
    var db_str = String(CStringSpan(unsafe_from_ptr=db_name.unsafe_mut_cast[False]()))
    var table_str = String(CStringSpan(unsafe_from_ptr=table_name.unsafe_mut_cast[False]()))
    var operation = UpdateOperation(Int32(op))
    var change = PreupdateCase(db, operation, old_key, new_key)
    callback(operation, db_str, table_str, change)


# ── Stable trampoline pointers ───────────────────────────────────────────
#
# `Pointer(to=some_def_value)` materializes a fresh temporary on each
# use rather than pointing at stable static storage, which is unsafe here
# since SQLite retains `xCallback` past the registering call's return. We
# instead dereference the trampoline once to get its (stable) code address,
# then rebuild an `Pointer` from that raw address on every call.


def _commit_hook_trampoline_ptr() -> MutExternalPointer[CommitHookCallbackFn]:
    """Build a stable pointer to `_commit_hook_callback`.

    Returns:
        A pointer suitable for passing as `xCallback` to `sqlite3_commit_hook`.
    """
    var fn_val: CommitHookCallbackFn = _commit_hook_callback
    var addr = Pointer(to=fn_val).unsafe_bitcast[Int]()[]
    return MutExternalPointer[CommitHookCallbackFn](unsafe_from_address=addr)


def _rollback_hook_trampoline_ptr() -> MutExternalPointer[RollbackHookCallbackFn]:
    """Build a stable pointer to `_rollback_hook_callback`.

    Returns:
        A pointer suitable for passing as `xCallback` to `sqlite3_rollback_hook`.
    """
    var fn_val: RollbackHookCallbackFn = _rollback_hook_callback
    var addr = Pointer(to=fn_val).unsafe_bitcast[Int]()[]
    return MutExternalPointer[RollbackHookCallbackFn](unsafe_from_address=addr)


def _update_hook_trampoline_ptr() -> MutExternalPointer[UpdateHookCallbackFn]:
    """Build a stable pointer to `_update_hook_callback`.

    Returns:
        A pointer suitable for passing as `xCallback` to `sqlite3_update_hook`.
    """
    var fn_val: UpdateHookCallbackFn = _update_hook_callback
    var addr = Pointer(to=fn_val).unsafe_bitcast[Int]()[]
    return MutExternalPointer[UpdateHookCallbackFn](unsafe_from_address=addr)


def _preupdate_hook_trampoline_ptr() -> MutExternalPointer[PreupdateHookCallbackFn]:
    """Build a stable pointer to `_preupdate_hook_callback`.

    Returns:
        A pointer suitable for passing as `xPreUpdate` to `sqlite3_preupdate_hook`.
    """
    var fn_val: PreupdateHookCallbackFn = _preupdate_hook_callback
    var addr = Pointer(to=fn_val).unsafe_bitcast[Int]()[]
    return MutExternalPointer[PreupdateHookCallbackFn](unsafe_from_address=addr)


struct Wal:
    """Passed to a `WalHookFn` after a commit in WAL mode."""

    var _db: MutExternalPointer[sqlite3_connection]
    """The connection that committed."""
    var db_name: String
    """The database that was written to, e.g. `main`."""
    var pages: Int
    """The number of pages now in the write-ahead log."""

    def __init__(out self, db: MutExternalPointer[sqlite3_connection], var db_name: String, pages: Int):
        """Creates the handle.

        Args:
            db: The connection.
            db_name: The database name.
            pages: The WAL size in pages.
        """
        self._db = db
        self.db_name = db_name^
        self.pages = pages

    def checkpoint(mut self, mode: CheckpointMode = CheckpointMode.passive) raises SlightError -> Tuple[Int, Int]:
        """Checkpoints this database, as `Connection.wal_checkpoint_v2` does.

        Args:
            mode: The checkpoint mode; `passive` (the default) never waits for other connections.

        Returns:
            `(log_frames, checkpointed_frames)`.

        Raises:
            SqliteError: If the checkpoint fails (e.g. `SQLITE_BUSY` for a blocking mode).
            FunctionUnavailableError: If the loaded libsqlite3 does not provide `sqlite3_wal_checkpoint_v2`.
        """
        var log_frames: c_int = 0
        var checkpointed: c_int = 0
        var rc = sqlite3.sqlite3_wal_checkpoint_v2(
            self._db,
            self.db_name.as_c_string_span().ptr(),
            mode.code(),
            Pointer(to=log_frames),
            Pointer(to=checkpointed),
        )
        if rc != SqliteResult.OK:
            raise SqliteError(rc, String("wal checkpoint of ", self.db_name, " failed"))
        return (Int(log_frames), Int(checkpointed))


comptime WalHookFn = def(mut Wal) thin raises -> None
"""Callback for `Connection.register_wal_hook()`, called after each commit in WAL mode.

Raising makes the statement that committed report an error (the commit itself stands).
"""


def _wal_hook_callback(
    ctx: MutExternalPointer[NoneType],
    db: MutExternalPointer[sqlite3_connection],
    db_name: MutExternalPointer[c_char],
    pages: c_int,
) abi("C") -> c_int:
    """C-compatible callback for `sqlite3_wal_hook`.

    Args:
        ctx: Void pointer whose address value IS the `WalHookFn` pointer.
        db: The connection.
        db_name: The database name.
        pages: The WAL size in pages.

    Returns:
        SQLITE_OK, or SQLITE_ERROR if the callback raised.
    """
    var fn_as_int = Int(ctx)
    var callback = Pointer(to=fn_as_int).unsafe_bitcast[WalHookFn]()[]
    var wal = Wal(db, String(CStringSpan(unsafe_from_ptr=db_name.unsafe_mut_cast[False]())), Int(pages))
    try:
        callback(wal)
        return SqliteResult.OK.value
    except:
        return SqliteResult.ERROR.value


def _wal_hook_trampoline_ptr() -> MutExternalPointer[WALHookCallbackFn]:
    """Build a stable pointer to `_wal_hook_callback`.

    Returns:
        A pointer suitable for passing as `xCallback` to `sqlite3_wal_hook`.
    """
    var fn_val: WALHookCallbackFn = _wal_hook_callback
    var addr = Pointer(to=fn_val).unsafe_bitcast[Int]()[]
    return MutExternalPointer[WALHookCallbackFn](unsafe_from_address=addr)
