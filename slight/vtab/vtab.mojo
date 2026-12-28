"""Generic `VTab`/`VTabCursor` machinery for implementing SQLite virtual tables in Mojo."""
from slight.context import Context
from slight.sqlite3.context import sqlite3_context
from slight.sqlite3.db import sqlite3_connection
from slight.sqlite3.memory import sqlite3_free
from slight.sqlite3.result import SQLITE_CONSTRAINT, SQLITE_ERROR, SQLITE_OK, SQLITE_READONLY
from slight.sqlite3.types import _NULL_PTR, ImmExternalPointer, MutExternalPointer
from slight.sqlite3.value import sqlite3_value
from slight.sqlite3.vtab import (
    VtabBeginCallbackFn,
    VtabBestIndexCallbackFn,
    VtabCloseCallbackFn,
    VtabColumnCallbackFn,
    VtabCommitCallbackFn,
    VtabConnectCallbackFn,
    VtabCreateCallbackFn,
    VtabDestroyCallbackFn,
    VtabDisconnectCallbackFn,
    VtabEofCallbackFn,
    VtabFilterCallbackFn,
    VtabFindFunctionCallbackFn,
    VtabIntegrityCallbackFn,
    VtabNextCallbackFn,
    VtabOpenCallbackFn,
    VtabReleaseCallbackFn,
    VtabRenameCallbackFn,
    VtabRollbackCallbackFn,
    VtabRollbackToCallbackFn,
    VtabRowidCallbackFn,
    VtabSavepointCallbackFn,
    VtabShadowNameCallbackFn,
    VtabSyncCallbackFn,
    VtabUpdateCallbackFn,
    sqlite3_declare_vtab,
    sqlite3_index_info,
    sqlite3_module,
    sqlite3_vtab,
    sqlite3_vtab_config,
    sqlite3_vtab_cursor,
)
from slight.sqlite_buffer import _sqlite_buffer
from slight.util import MoveDestructible
from slight.vtab.update import UpdateArgs
from std.builtin.globals import global_constant
from std.ffi import CStringSpan, c_char, c_int
from std.memory.alloc import unsafe_alloc
from std.sys import size_of


# ===----------------------------------------------------------------------=== #
# VTabBox / VTabCursorBox — C-compatible wrappers for user vtab/cursor data
# ===----------------------------------------------------------------------=== #


@fieldwise_init
struct VTabBox[T: MoveDestructible](Movable):
    """Extends sqlite3_vtab with user-provided virtual table state.

    The `_base` field MUST be the first field so that a `*sqlite3_vtab` can be
    safely bitcast to a `*VTabBox[T]` and vice versa (C layout guarantee).

    Parameters:
        T: The user-provided virtual table state type.
    """

    var _base: sqlite3_vtab
    """The C-compatible sqlite3_vtab base (must remain at offset 0)."""
    var data: Self.T
    """User-provided virtual table state."""
    var _db: MutExternalPointer[sqlite3_connection]
    """The connection the table belongs to (for `sqlite3_vtab_on_conflict`)."""


@fieldwise_init
struct VTabCursorBox[C: MoveDestructible](Movable):
    """Extends sqlite3_vtab_cursor with user-provided cursor state.

    The `_base` field MUST be the first field so that a `*sqlite3_vtab_cursor`
    can be safely bitcast to a `*VTabCursorBox[C]` and vice versa.

    Parameters:
        C: The user-provided cursor state type.
    """

    var _base: sqlite3_vtab_cursor
    """The C-compatible sqlite3_vtab_cursor base (must remain at offset 0)."""
    var data: Self.C
    """User-provided cursor state."""


# ===----------------------------------------------------------------------=== #
# User callback type aliases
# ===----------------------------------------------------------------------=== #


# TODO: We use this for now because we can't move a value out of a Tuple return.
# So this is a workaround so we don't need to copy the vtab state when returning it from the connect callback.
@fieldwise_init
struct VTabConnectResult[T: MoveDestructible](Movable):
    """Return value of a VTabConnectFn callback.

    Parameters:
        T: The user-provided virtual table state type.
    """

    var schema: String
    """A `CREATE TABLE` SQL string declaring the virtual table schema."""
    var vtab: Self.T
    """The initial virtual table state."""

    def take_schema(deinit self, out schema: String):
        """Consume this result, returning the schema and dropping vtab.

        This is an escape hatch: call only when vtab is already moved out.

        Returns:
            The `CREATE TABLE` SQL string declaring the virtual table schema.
        """
        schema = self.schema^

    def take_vtab(deinit self, mut schema: String, out vtab: Self.T):
        """Consume this result, extracting both the schema and vtab state.

        Moves schema into the provided variable and returns vtab via `out`.

        Args:
            schema: Receives the `CREATE TABLE` schema string.

        Returns:
            The initial virtual table state.
        """
        schema = self.schema^
        vtab = self.vtab^


@fieldwise_init
struct VTabConfig(Copyable, Equatable, TrivialRegisterPassable, Writable):
    """Configuration options for `sqlite3_vtab_config()`."""

    var value: c_int
    """The underlying `sqlite3_vtab_config` option code."""
    comptime CONSTRAINT_SUPPORT = Self(1)
    """Equivalent to `SQLITE_VTAB_CONSTRAINT_SUPPORT`. Passing it to `VTabConnection.config()` turns
    constraint support on; use `VTabConnection.set_constraint_support()` to choose."""
    comptime INNOCUOUS = Self(2)
    """Equivalent to `SQLITE_VTAB_INNOCUOUS`"""
    comptime DIRECT_ONLY = Self(3)
    """Equivalent to `SQLITE_VTAB_DIRECTONLY`"""
    comptime USES_ALL_SCHEMAS = Self(4)
    """Equivalent to `SQLITE_VTAB_USES_ALL_SCHEMAS`"""


@fieldwise_init
struct VTabConnection(Movable):
    """Encapsulates the sqlite3_connection pointer passed to xConnect/xCreate."""

    var db: MutExternalPointer[sqlite3_connection]
    """VTab connection handle supplied by SQLite to xConnect/xCreate callbacks."""

    def config(mut self, config: VTabConfig) raises:
        """Configure various facets of the virtual table interface.

        `VTabConfig.CONSTRAINT_SUPPORT` takes an on/off argument in SQLite; passing
        it here turns constraint support on, like `set_constraint_support(True)`.

        Args:
            config: The configuration option to set.

        Raises:
            Error: If the underlying `sqlite3_vtab_config` call fails.
        """
        if config == VTabConfig.CONSTRAINT_SUPPORT:
            self.set_constraint_support(True)
            return
        var result = sqlite3_vtab_config(self.db, config.value)
        if result != SQLITE_OK:
            raise Error(t"sqlite3_vtab_config failed with code: {result}")

    def set_constraint_support(mut self, enabled: Bool) raises:
        """Declare whether the virtual table's xUpdate supports constraint conflict handling.

        With support on, xUpdate may return `SQLITE_CONSTRAINT` part way through a
        change and SQLite applies the statement's ON CONFLICT mode
        (`sqlite3_vtab_on_conflict`) instead of always aborting. Wraps
        `sqlite3_vtab_config(db, SQLITE_VTAB_CONSTRAINT_SUPPORT, enabled)`, and must
        be called from xConnect or xCreate.

        Args:
            enabled: Whether constraint support is on.

        Raises:
            Error: If the underlying `sqlite3_vtab_config` call fails.
        """
        var result = sqlite3_vtab_config(
            self.db, VTabConfig.CONSTRAINT_SUPPORT.value, c_int(1) if enabled else c_int(0)
        )
        if result != SQLITE_OK:
            raise Error(t"sqlite3_vtab_config failed with code: {result}")

    def unsafe_ptr[
        origin: Origin, address_space: AddressSpace, //
    ](ref[origin, address_space] self) -> Pointer[sqlite3_connection, origin, address_space=address_space]:
        """Retrieves a pointer to the underlying memory.

        Parameters:
            origin: The origin of the `VTabConnection`.
            address_space: The `AddressSpace` of the `VTabConnection`.

        Returns:
            The pointer to the underlying memory.
        """
        return (
            self.db.unsafe_mut_cast[origin.mut]()
            .unsafe_origin_cast[origin]()
            .unsafe_address_space_cast[address_space]()
        )


comptime VTabConnectFn[T: MoveDestructible] = def[origin: ImmOrigin, //](
    VTabConnection,
    MutExternalPointer[NoneType],  # Maybe make this a Copyable struct and pass a pointer to a copy?
    String,
    String,
    String,
    Span[String, origin],
) raises thin -> VTabConnectResult[T]
"""User-provided xCreate / xConnect callback.

Called when a virtual table is created or an existing one is reconnected to.
Must return a `VTabConnectResult[T]` containing:
- A `CREATE TABLE` SQL string declaring the virtual table schema.
- The initial virtual table state of type `T`.

Parameters:
    T: The user-provided virtual table state type.
"""

comptime VTabBestIndexFn[T: MoveDestructible] = def(
    MutExternalPointer[T],
    MutExternalPointer[sqlite3_index_info],
) raises thin -> Bool
"""User-provided xBestIndex callback.

Called to determine the best index to use for a given query. The function
should inspect and fill in fields of the `sqlite3_index_info` struct (wrap it in
an `IndexInfo` for a safe view) and return `True` to accept the plan.

Return `False` to reject the plan (`SQLITE_CONSTRAINT`), e.g. when a constraint
the table requires is present but not usable in it; SQLite then tries a
different join order. Raising fails the query. To say the rows already come
out in `ORDER BY` order, call `IndexInfo.set_order_by_consumed()`.

Parameters:
    T: The user-provided virtual table state type.
"""

comptime VTabOpenFn[T: MoveDestructible, C: MoveDestructible] = def(MutExternalPointer[T],) raises thin -> C
"""User-provided xOpen callback.

Called to create a new cursor for iterating over the virtual table. Returns
the initial cursor state of type `C`.

Parameters:
    T: The user-provided virtual table state type.
    C: The user-provided cursor state type.
"""

comptime VTabFilterFn[C: MoveDestructible] = def(
    MutExternalPointer[C],
    c_int,
    Optional[StringSpan[ImmUntrackedOrigin]],
    MutExternalPointer[MutExternalPointer[sqlite3_value]],
    c_int,
) raises thin
"""User-provided xFilter callback.

Called to begin a search of the virtual table. Arguments:
- Pointer to cursor state.
- `idxNum`: integer selected by xBestIndex.
- `idxStr`: optional string selected by xBestIndex.
- `argv`: array of constraint values.
- `argc`: number of constraint values.

Parameters:
    C: The user-provided cursor state type.
"""

comptime VTabNextFn[C: MoveDestructible] = def(MutExternalPointer[C]) raises thin
"""User-provided xNext callback.

Advances the cursor to the next row.

Parameters:
    C: The user-provided cursor state type.
"""

comptime VTabEofFn[C: MoveDestructible] = def(MutExternalPointer[C]) thin -> Bool
"""User-provided xEof callback.

Returns `True` when the cursor has no more rows to return.

Parameters:
    C: The user-provided cursor state type.
"""

comptime VTabColumnFn[C: MoveDestructible] = def(
    cursor: MutExternalPointer[C],
    mut ctx: Context,
    col: c_int,
) raises thin
"""User-provided xColumn callback.

Called to retrieve the value of the column at index `iCol` from the current
cursor row. Use the `Context` to set the result value.

Parameters:
    C: The user-provided cursor state type.
"""

comptime VTabRowidFn[C: MoveDestructible] = def(MutExternalPointer[C]) raises thin -> Int64
"""User-provided xRowid callback.

Returns the rowid of the current cursor row.

Parameters:
    C: The user-provided cursor state type.
"""

comptime VTabDestroyFn[T: MoveDestructible] = def(MutExternalPointer[T]) raises thin
"""User-provided xDestroy callback for a writable module.

Called on `DROP TABLE`, before the table state is dropped, to remove whatever `create_fn`
made (files, shadow tables, ...). A plain disconnect only drops the state. Raising makes
the `DROP TABLE` fail and keeps the table, though SQLite reports a generic error rather
than the raised message.

Parameters:
    T: The user-provided virtual table state type.
"""

comptime VTabDeleteFn[T: MoveDestructible] = def(MutExternalPointer[T], UpdateArgs) raises thin
"""User-provided xUpdate callback for a DELETE.

`args` has one value, the rowid of the row to delete (`args.int64(0)`). Raising makes the
statement fail with the error's message.

Parameters:
    T: The user-provided virtual table state type.
"""

comptime VTabInsertFn[T: MoveDestructible] = def(MutExternalPointer[T], UpdateArgs) raises thin -> Int64
"""User-provided xUpdate callback for an INSERT.

`args[1]` is the new rowid, or NULL to choose one; `args[2:]` are the column values.
Returns the rowid of the inserted row (what `last_insert_rowid()` then reports).

Parameters:
    T: The user-provided virtual table state type.
"""

comptime VTabUpdateFn[T: MoveDestructible] = def(MutExternalPointer[T], UpdateArgs) raises thin
"""User-provided xUpdate callback for an UPDATE.

`args[0]` is the row's current rowid, `args[1]` its new rowid (the same unless the
statement sets it), and `args[2:]` the column values; see `UpdateArgs.no_change()`.

Parameters:
    T: The user-provided virtual table state type.
"""

comptime VTabTransactionFn[T: MoveDestructible] = def(MutExternalPointer[T]) raises thin
"""User-provided xBegin / xSync / xCommit / xRollback callback for a writable module.

SQLite calls xBegin before the first change in a transaction, then either xSync and
xCommit, or xRollback. Raising from xBegin or xSync fails the statement or the commit.

Parameters:
    T: The user-provided virtual table state type.
"""


# ===----------------------------------------------------------------------=== #
# Stub callbacks for optional sqlite3_module fields (read-only vtab)
# ===----------------------------------------------------------------------=== #


def _vtab_stub_begin(pVTab: MutExternalPointer[sqlite3_vtab]) abi("C") -> c_int:
    """Stub xBegin — transactions not supported."""
    return SQLITE_OK


def _vtab_stub_sync(pVTab: MutExternalPointer[sqlite3_vtab]) abi("C") -> c_int:
    """Stub xSync — transactions not supported."""
    return SQLITE_OK


def _vtab_stub_commit(pVTab: MutExternalPointer[sqlite3_vtab]) abi("C") -> c_int:
    """Stub xCommit — transactions not supported."""
    return SQLITE_OK


def _vtab_stub_rollback(pVTab: MutExternalPointer[sqlite3_vtab]) abi("C") -> c_int:
    """Stub xRollback — transactions not supported."""
    return SQLITE_OK


def _vtab_stub_find_function(
    pVtab: MutExternalPointer[sqlite3_vtab],
    nArg: c_int,
    zName: ImmExternalPointer[c_char],
    pxFunc: def(MutExternalPointer[sqlite3_context], c_int, MutExternalPointer[MutExternalPointer[sqlite3_value]]) abi(
        "C"
    ) thin -> MutExternalPointer[MutExternalPointer[NoneType]],
    ppArg: MutExternalPointer[MutExternalPointer[NoneType]],
) abi("C") -> c_int:
    """Stub xFindFunction — no overloaded SQL functions."""
    return c_int(0)


def _vtab_stub_rename(
    pVtab: MutExternalPointer[sqlite3_vtab],
    zNew: MutExternalPointer[c_char],
) abi("C") -> c_int:
    """Stub xRename — renaming not supported (read-only)."""
    return SQLITE_READONLY


def _vtab_stub_savepoint(
    pVTab: MutExternalPointer[sqlite3_vtab],
    iSavepoint: c_int,
) abi("C") -> c_int:
    """Stub xSavepoint — savepoints not supported."""
    return SQLITE_OK


def _vtab_stub_release(
    pVTab: MutExternalPointer[sqlite3_vtab],
    iSavepoint: c_int,
) abi("C") -> c_int:
    """Stub xRelease — savepoints not supported."""
    return SQLITE_OK


def _vtab_stub_rollback_to(
    pVTab: MutExternalPointer[sqlite3_vtab],
    iSavepoint: c_int,
) abi("C") -> c_int:
    """Stub xRollbackTo — savepoints not supported."""
    return SQLITE_OK


def _vtab_stub_shadow_name(zName: ImmExternalPointer[c_char]) abi("C") -> c_int:
    """Stub xShadowName — no shadow tables."""
    return c_int(0)


def _vtab_stub_integrity(
    pVTab: MutExternalPointer[sqlite3_vtab],
    zSchema: MutExternalPointer[MutExternalPointer[c_char]],
    pzErr: MutExternalPointer[MutExternalPointer[c_char]],
) abi("C") -> c_int:
    """Stub xIntegrity — no integrity check implemented."""
    return SQLITE_OK


# ===----------------------------------------------------------------------=== #
# C-compatible callback wrappers (parameterized over user callback types)
# ===----------------------------------------------------------------------=== #


def _vtab_xConnect[
    T: MoveDestructible,
    connect_fn: VTabConnectFn[T],
](
    db: MutExternalPointer[sqlite3_connection],
    pAux: MutExternalPointer[NoneType],
    argc: c_int,
    argv: MutExternalPointer[MutExternalPointer[c_char]],
    ppVTab: MutExternalPointer[MutExternalPointer[sqlite3_vtab]],
    pzErr: MutExternalPointer[MutExternalPointer[c_char]],
) abi("C") -> c_int:
    """xCreate / xConnect trampoline.

    Parses SQLite-supplied module arguments, calls the user `connect_fn`,
    declares the virtual table schema, and allocates a `VTabBox[T]` for
    the vtab lifetime.

    Parameters:
        T: The user-provided virtual table state type.
        connect_fn: The user-provided xCreate / xConnect implementation.
    """
    comptime assert (
        reflect[VTabBox[T]].field_offset[index=0]() == 0
    ), "VTabBox._base must be at offset 0: SQLite's sqlite3_vtab* is bitcast to VTabBox*"
    # Build a List[String] from the argv array supplied by SQLite.
    var connection = VTabConnection(db)

    try:
        var result = connect_fn(
            connection,
            pAux,
            String(unsafe_from_utf8_ptr=argv[unsafe_offset=0]),
            String(unsafe_from_utf8_ptr=argv[unsafe_offset=1]),
            String(unsafe_from_utf8_ptr=argv[unsafe_offset=2]),
            [String(unsafe_from_utf8_ptr=argv[unsafe_offset=i]) for i in range(3, Int(argc))],
        )
        var schema = ""
        var vtab_data = result^.take_vtab(schema)

        # Register the schema with SQLite — must happen inside xCreate/xConnect.
        var rc = sqlite3_declare_vtab(db, schema.as_c_string_span().ptr())
        if rc != SQLITE_OK:
            return rc

        # Allocate VTabBox[T] on the heap.
        var vtab_base = sqlite3_vtab(pModule=None, nRef=c_int(0), zErrMsg=None)
        var box_ptr = unsafe_alloc[VTabBox[T]](count=1)  # TODO: Maybe use OwnedPointer here instead of VTabBox
        box_ptr.unsafe_write(VTabBox[T](_base=vtab_base^, data=vtab_data^, _db=db))

        # Write the vtab pointer back to SQLite.
        ppVTab[] = box_ptr.unsafe_bitcast[sqlite3_vtab]()
        return SQLITE_OK
    except e:
        # SQLite reports this message, e.g. "vtable constructor failed: <table>" becomes the error text.
        var message = _sqlite_buffer(String(e))
        if message:
            pzErr[] = message.value()
        return SQLITE_ERROR


def _vtab_xBestIndex[
    T: MoveDestructible,
    //,
    best_index_fn: VTabBestIndexFn[T],
](pVTab: MutExternalPointer[sqlite3_vtab], pIdxInfo: MutExternalPointer[sqlite3_index_info],) abi("C") -> c_int:
    """xBestIndex trampoline.

    Casts the sqlite3_vtab pointer to the full VTabBox[T], then calls the
    user-provided xBestIndex implementation.

    Parameters:
        T: The user-provided virtual table state type.
        best_index_fn: The user-provided xBestIndex implementation.
    """
    var box_ptr = pVTab.unsafe_bitcast[VTabBox[T]]()
    try:
        var data_ptr = Pointer(to=box_ptr[].data).unsafe_origin_cast[MutUntrackedOrigin]()
        # False means the plan is unusable: SQLite then tries another one instead of failing.
        return SQLITE_OK if best_index_fn(data_ptr, pIdxInfo) else SQLITE_CONSTRAINT
    except:
        return SQLITE_ERROR


def _vtab_xDisconnect[
    T: MoveDestructible
](pVTab: MutExternalPointer[sqlite3_vtab],) abi("C") -> c_int:
    """xDisconnect / xDestroy trampoline.

    Moves the user data out of the VTabBox[T], drops it (triggering the
    destructor), then frees the heap allocation.

    Parameters:
        T: The user-provided virtual table state type.
    """
    var box_ptr = pVTab.unsafe_bitcast[VTabBox[T]]()
    # Destroy the user data in-place so its destructor runs (frees inner heap
    # allocations) before we free the raw VTabBox memory.
    Pointer(to=box_ptr[].data).unsafe_deinit_pointee()
    box_ptr.unsafe_free()
    return SQLITE_OK


def _vtab_xOpen[
    T: MoveDestructible,
    C: MoveDestructible,
    //,
    open_fn: VTabOpenFn[T, C],
](
    pVTab: MutExternalPointer[sqlite3_vtab],
    ppCursor: MutExternalPointer[MutExternalPointer[sqlite3_vtab_cursor]],
) abi(
    "C"
) -> c_int:
    """xOpen trampoline.

    Calls the user-provided xOpen implementation and allocates a VTabCursorBox[C]
    for the cursor lifetime.

    Parameters:
        T: The user-provided virtual table state type.
        C: The user-provided cursor state type.
        open_fn: The user-provided xOpen implementation.
    """
    var box_ptr = pVTab.unsafe_bitcast[VTabBox[T]]()
    try:
        var cursor_data = open_fn(Pointer(to=box_ptr[].data).unsafe_origin_cast[MutUntrackedOrigin]())

        # Allocate VTabCursorBox[C] on the heap.
        var cursor_base = sqlite3_vtab_cursor(pVtab=None)
        comptime assert (
            reflect[VTabCursorBox[C]].field_offset[index=0]() == 0
        ), "VTabCursorBox._base must be at offset 0: SQLite's sqlite3_vtab_cursor* is bitcast to VTabCursorBox*"
        var cursor_box_ptr = unsafe_alloc[VTabCursorBox[C]](count=1)
        cursor_box_ptr.unsafe_write(VTabCursorBox[C](_base=cursor_base^, data=cursor_data^))

        # Write the cursor pointer back to SQLite.
        ppCursor[] = cursor_box_ptr.unsafe_bitcast[sqlite3_vtab_cursor]().unsafe_origin_cast[MutUntrackedOrigin]()
        return SQLITE_OK
    except:
        return SQLITE_ERROR


def _vtab_xClose[
    C: MoveDestructible
](pCursor: MutExternalPointer[sqlite3_vtab_cursor],) abi("C") -> c_int:
    """xClose trampoline.

    Moves the cursor state out of VTabCursorBox[C] (triggering its destructor)
    then frees the heap allocation.

    Parameters:
        C: The user-provided cursor state type.
    """
    var cursor_box_ptr = pCursor.unsafe_bitcast[VTabCursorBox[C]]()
    # Destroy the cursor data in-place so its destructor runs before freeing memory.
    Pointer(to=cursor_box_ptr[].data).unsafe_deinit_pointee()
    cursor_box_ptr.unsafe_free()
    return SQLITE_OK


def _vtab_xFilter[
    C: MoveDestructible,
    //,
    filter_fn: VTabFilterFn[C],
](
    pCursor: MutExternalPointer[sqlite3_vtab_cursor],
    idxNum: c_int,
    idxStr: Optional[ImmExternalPointer[c_char]],
    argc: c_int,
    argv: MutExternalPointer[MutExternalPointer[sqlite3_value]],
) abi("C") -> c_int:
    """xFilter trampoline.

    Converts the raw C parameters into Mojo-friendly types and calls the
    user-provided xFilter implementation.

    Parameters:
        C: The user-provided cursor state type.
        filter_fn: The user-provided xFilter implementation.
    """
    var cursor_box_ptr = pCursor.unsafe_bitcast[VTabCursorBox[C]]()

    # Convert nullable idxStr C pointer to Optional[StringSpan].
    var idx_str: Optional[StringSpan[ImmUntrackedOrigin]] = None
    if idxStr:
        idx_str = StringSpan(unsafe_from_utf8=CStringSpan(unsafe_from_ptr=idxStr.value()))

    try:
        filter_fn(
            Pointer(to=cursor_box_ptr[].data).unsafe_origin_cast[MutUntrackedOrigin](),
            idxNum,
            idx_str,
            argv,
            argc,
        )
        return SQLITE_OK
    except:
        return SQLITE_ERROR


def _vtab_xNext[
    C: MoveDestructible,
    //,
    next_fn: VTabNextFn[C],
](pCursor: MutExternalPointer[sqlite3_vtab_cursor],) abi("C") -> c_int:
    """xNext trampoline.

    Parameters:
        C: The user-provided cursor state type.
        next_fn: The user-provided xNext implementation.
    """
    var cursor_box_ptr = pCursor.unsafe_bitcast[VTabCursorBox[C]]()
    try:
        next_fn(Pointer(to=cursor_box_ptr[].data).unsafe_origin_cast[MutUntrackedOrigin]())
        return SQLITE_OK
    except:
        return SQLITE_ERROR


def _vtab_xEof[
    C: MoveDestructible,
    //,
    eof_fn: VTabEofFn[C],
](pCursor: MutExternalPointer[sqlite3_vtab_cursor],) abi("C") -> c_int:
    """xEof trampoline.

    Returns 1 if the cursor is past the last row, 0 otherwise.

    Parameters:
        C: The user-provided cursor state type.
        eof_fn: The user-provided xEof implementation.
    """
    var cursor_box_ptr = pCursor.unsafe_bitcast[VTabCursorBox[C]]()
    return c_int(1) if eof_fn(Pointer(to=cursor_box_ptr[].data).unsafe_origin_cast[MutUntrackedOrigin]()) else c_int(0)


def _vtab_xColumn[
    C: MoveDestructible,
    //,
    column_fn: VTabColumnFn[C],
](
    pCursor: MutExternalPointer[sqlite3_vtab_cursor],
    pCtx: MutExternalPointer[sqlite3_context],
    iCol: c_int,
) abi(
    "C"
) -> c_int:
    """xColumn trampoline.

    Parameters:
        C: The user-provided cursor state type.
        column_fn: The user-provided xColumn implementation.
    """
    var cursor_box_ptr = pCursor.unsafe_bitcast[VTabCursorBox[C]]()
    var context = Context(pCtx)
    try:
        column_fn(Pointer(to=cursor_box_ptr[].data).unsafe_origin_cast[MutUntrackedOrigin](), context, iCol)
        return SQLITE_OK
    except:
        return SQLITE_ERROR


def _vtab_xRowid[
    C: MoveDestructible,
    //,
    rowid_fn: VTabRowidFn[C],
](pCursor: MutExternalPointer[sqlite3_vtab_cursor], pRowid: MutExternalPointer[Int64],) abi("C") -> c_int:
    """xRowid trampoline.

    Parameters:
        C: The user-provided cursor state type.
        rowid_fn: The user-provided xRowid implementation.
    """
    var cursor_box_ptr = pCursor.unsafe_bitcast[VTabCursorBox[C]]()
    try:
        pRowid[] = rowid_fn(Pointer(to=cursor_box_ptr[].data).unsafe_origin_cast[MutUntrackedOrigin]())
        return SQLITE_OK
    except:
        return SQLITE_ERROR


def _set_vtab_error(pVTab: MutExternalPointer[sqlite3_vtab], message: String):
    """Sets the error message SQLite reports for a failed vtab method.

    Args:
        pVTab: The table.
        message: The message.
    """
    if pVTab[].zErrMsg:
        sqlite3_free(pVTab[].zErrMsg.value().unsafe_bitcast[NoneType]())
    pVTab[].zErrMsg = _sqlite_buffer(message)


def _vtab_xCreate[
    T: MoveDestructible,
    create_fn: VTabConnectFn[T],
](
    db: MutExternalPointer[sqlite3_connection],
    pAux: MutExternalPointer[NoneType],
    argc: c_int,
    argv: MutExternalPointer[MutExternalPointer[c_char]],
    ppVTab: MutExternalPointer[MutExternalPointer[sqlite3_vtab]],
    pzErr: MutExternalPointer[MutExternalPointer[c_char]],
) abi("C") -> c_int:
    """xCreate trampoline for writable modules.

    A separate function from xConnect even when `create_fn` is `connect_fn`: SQLite treats
    a module whose xCreate and xConnect are the same function as eponymous.

    Parameters:
        T: The user-provided virtual table state type.
        create_fn: The user-provided xCreate implementation.
    """
    return _vtab_xConnect[T, create_fn](db, pAux, argc, argv, ppVTab, pzErr)


def _vtab_xDestroy[
    T: MoveDestructible,
    destroy_fn: VTabDestroyFn[T],
](pVTab: MutExternalPointer[sqlite3_vtab],) abi("C") -> c_int:
    """xDestroy trampoline: calls `destroy_fn`, then frees the table like xDisconnect.

    If `destroy_fn` raises, the table stays connected and `DROP TABLE` fails.

    Parameters:
        T: The user-provided virtual table state type.
        destroy_fn: The user-provided xDestroy implementation.
    """
    var box_ptr = pVTab.unsafe_bitcast[VTabBox[T]]()
    try:
        destroy_fn(Pointer(to=box_ptr[].data).unsafe_origin_cast[MutUntrackedOrigin]())
    except e:
        _set_vtab_error(pVTab, String(e))
        return SQLITE_ERROR
    return _vtab_xDisconnect[T](pVTab)


def _vtab_xUpdate[
    T: MoveDestructible,
    //,
    delete_fn: VTabDeleteFn[T],
    insert_fn: VTabInsertFn[T],
    update_fn: VTabUpdateFn[T],
](
    pVTab: MutExternalPointer[sqlite3_vtab],
    nArg: c_int,
    apArg: MutExternalPointer[MutExternalPointer[sqlite3_value]],
    pRowid: MutExternalPointer[Int64],
) abi("C") -> c_int:
    """xUpdate trampoline: dispatches to the delete, insert or update callback.

    Parameters:
        T: The user-provided virtual table state type.
        delete_fn: Called for a DELETE.
        insert_fn: Called for an INSERT.
        update_fn: Called for an UPDATE.
    """
    var box_ptr = pVTab.unsafe_bitcast[VTabBox[T]]()
    var data_ptr = Pointer(to=box_ptr[].data).unsafe_origin_cast[MutUntrackedOrigin]()
    var args = UpdateArgs(apArg, nArg, box_ptr[]._db)
    try:
        if nArg == 1:
            delete_fn(data_ptr, args)
        elif args.is_null(0):
            pRowid[] = insert_fn(data_ptr, args)
        else:
            update_fn(data_ptr, args)
        return SQLITE_OK
    except e:
        _set_vtab_error(pVTab, String(e))
        return SQLITE_ERROR


def _vtab_xTransaction[
    T: MoveDestructible,
    //,
    transaction_fn: VTabTransactionFn[T],
](pVTab: MutExternalPointer[sqlite3_vtab],) abi("C") -> c_int:
    """xBegin / xSync / xCommit / xRollback trampoline.

    Parameters:
        T: The user-provided virtual table state type.
        transaction_fn: The user-provided implementation.
    """
    var box_ptr = pVTab.unsafe_bitcast[VTabBox[T]]()
    try:
        transaction_fn(Pointer(to=box_ptr[].data).unsafe_origin_cast[MutUntrackedOrigin]())
        return SQLITE_OK
    except e:
        _set_vtab_error(pVTab, String(e))
        return SQLITE_ERROR


def no_destroy[T: MoveDestructible](vtab: MutExternalPointer[T]) raises:
    """A `VTabDestroyFn` that does nothing beyond dropping the table state: the default.

    Parameters:
        T: The virtual table state type.

    Args:
        vtab: The table state.

    Raises:
        Never; it raises only to match the callback type.
    """
    pass


def no_transaction[T: MoveDestructible](vtab: MutExternalPointer[T]) raises:
    """A `VTabTransactionFn` that does nothing: the default for each transaction callback.

    Parameters:
        T: The virtual table state type.

    Args:
        vtab: The table state.

    Raises:
        Never; it raises only to match the callback type.
    """
    pass


# ===----------------------------------------------------------------------=== #
# Module factory functions
# ===----------------------------------------------------------------------=== #


@fieldwise_init
struct _ModuleConstant[XCreate: Copyable & Deinitable, XUpdate: Copyable & Deinitable](Copyable):
    """A `sqlite3_module` that can be built at compile time.

    `sqlite3_module.xCreate` and `xUpdate` are nullable data pointers, and at compile time casting a function to
    one silently gives NULL. Here each is either the function itself or a NULL pointer, depending on its type.

    The fields must match `sqlite3_module`'s, in the same order. The README's TODO section says when this can go.

    Parameters:
        XCreate: The type of `xCreate`: `VtabCreateCallbackFn`, or that of `_NULL_PTR`.
        XUpdate: The type of `xUpdate`: `VtabUpdateCallbackFn`, or that of `_NULL_PTR`.
    """

    var iVersion: c_int
    var xCreate: Self.XCreate
    var xConnect: VtabConnectCallbackFn
    var xBestIndex: VtabBestIndexCallbackFn
    var xDisconnect: VtabDisconnectCallbackFn
    var xDestroy: VtabDestroyCallbackFn
    var xOpen: VtabOpenCallbackFn
    var xClose: VtabCloseCallbackFn
    var xFilter: VtabFilterCallbackFn
    var xNext: VtabNextCallbackFn
    var xEof: VtabEofCallbackFn
    var xColumn: VtabColumnCallbackFn
    var xRowid: VtabRowidCallbackFn
    var xUpdate: Self.XUpdate
    var xBegin: VtabBeginCallbackFn
    var xSync: VtabSyncCallbackFn
    var xCommit: VtabCommitCallbackFn
    var xRollback: VtabRollbackCallbackFn
    var xFindFunction: VtabFindFunctionCallbackFn
    var xRename: VtabRenameCallbackFn
    var xSavepoint: VtabSavepointCallbackFn
    var xRelease: VtabReleaseCallbackFn
    var xRollbackTo: VtabRollbackToCallbackFn
    var xShadowName: VtabShadowNameCallbackFn
    var xIntegrity: VtabIntegrityCallbackFn


def _shared_module[
    XCreate: Copyable & Deinitable, XUpdate: Copyable & Deinitable, //, module: _ModuleConstant[XCreate, XUpdate]
]() -> ImmPointer[sqlite3_module, ImmStaticOrigin]:
    """Returns the process's one copy of `module`, which is never freed.

    Parameters:
        XCreate: The type of the module's `xCreate`.
        XUpdate: The type of the module's `xUpdate`.
        module: The module.

    Returns:
        A pointer to the module, as SQLite expects it.
    """
    comptime assert (
        size_of[_ModuleConstant[XCreate, XUpdate]]() == size_of[sqlite3_module]()
    ), "_ModuleConstant must have the same layout as sqlite3_module"
    return Pointer(to=global_constant[module]()).unsafe_bitcast[sqlite3_module]()


def make_read_only_module[
    T: MoveDestructible,
    C: MoveDestructible,
    //,
    connect_fn: VTabConnectFn[T],
    best_index_fn: VTabBestIndexFn[T],
    open_fn: VTabOpenFn[T, C],
    filter_fn: VTabFilterFn[C],
    next_fn: VTabNextFn[C],
    eof_fn: VTabEofFn[C],
    column_fn: VTabColumnFn[C],
    rowid_fn: VTabRowidFn[C],
    eponymous_only: Bool = False,
]() -> ImmPointer[sqlite3_module, ImmStaticOrigin]:
    """Returns the `sqlite3_module` for a read-only virtual table.

    The same callback is used for both xCreate and xConnect, making this an
    eponymous-style module that can be used with `CREATE VIRTUAL TABLE` and as
    a table-valued function. With `eponymous_only`, xCreate is left NULL, so the
    module can only be used as a table-valued function (e.g. `generate_series`).
    xUpdate is always NULL, so SQLite refuses to prepare a statement that writes to the table.

    The module is a constant: every connection that registers it uses the same one, and there is nothing to free.

    Parameters:
        T: The user-provided virtual table state type.
        C: The user-provided cursor state type.
        connect_fn: Called for both xCreate and xConnect.
        best_index_fn: Called for xBestIndex.
        open_fn: Called for xOpen to create a cursor.
        filter_fn: Called for xFilter to begin a scan.
        next_fn: Called for xNext to advance the cursor.
        eof_fn: Called for xEof to check end-of-rows.
        column_fn: Called for xColumn to retrieve a column value.
        rowid_fn: Called for xRowid to retrieve the current rowid.
        eponymous_only: Leave xCreate NULL so `CREATE VIRTUAL TABLE` is rejected.

    Returns:
        The module.
    """

    def build[XCreate: Copyable & Deinitable, //](x_create: XCreate) -> _ModuleConstant[XCreate, type_of(_NULL_PTR)]:
        return _ModuleConstant[XCreate, type_of(_NULL_PTR)](
            iVersion=c_int(3),
            xCreate=x_create.copy(),
            xConnect=_vtab_xConnect[T, connect_fn],
            xBestIndex=_vtab_xBestIndex[best_index_fn],
            xDisconnect=_vtab_xDisconnect[T],
            xDestroy=_vtab_xDisconnect[T],
            xOpen=_vtab_xOpen[open_fn],
            xClose=_vtab_xClose[C],
            xFilter=_vtab_xFilter[filter_fn],
            xNext=_vtab_xNext[next_fn],
            xEof=_vtab_xEof[eof_fn],
            xColumn=_vtab_xColumn[column_fn],
            xRowid=_vtab_xRowid[rowid_fn],
            xUpdate=_NULL_PTR,
            xBegin=_vtab_stub_begin,
            xSync=_vtab_stub_sync,
            xCommit=_vtab_stub_commit,
            xRollback=_vtab_stub_rollback,
            xFindFunction=_vtab_stub_find_function,
            xRename=_vtab_stub_rename,
            xSavepoint=_vtab_stub_savepoint,
            xRelease=_vtab_stub_release,
            xRollbackTo=_vtab_stub_rollback_to,
            xShadowName=_vtab_stub_shadow_name,
            xIntegrity=_vtab_stub_integrity,
        )

    comptime if eponymous_only:
        return _shared_module[build(_NULL_PTR)]()
    else:
        comptime x_create: VtabCreateCallbackFn = _vtab_xConnect[T, connect_fn]
        return _shared_module[build(x_create)]()


def make_update_module[
    T: MoveDestructible,
    C: MoveDestructible,
    //,
    connect_fn: VTabConnectFn[T],
    best_index_fn: VTabBestIndexFn[T],
    open_fn: VTabOpenFn[T, C],
    filter_fn: VTabFilterFn[C],
    next_fn: VTabNextFn[C],
    eof_fn: VTabEofFn[C],
    column_fn: VTabColumnFn[C],
    rowid_fn: VTabRowidFn[C],
    delete_fn: VTabDeleteFn[T],
    insert_fn: VTabInsertFn[T],
    update_fn: VTabUpdateFn[T],
    create_fn: VTabConnectFn[T] = connect_fn,
    destroy_fn: VTabDestroyFn[T] = no_destroy[T],
    begin_fn: VTabTransactionFn[T] = no_transaction[T],
    sync_fn: VTabTransactionFn[T] = no_transaction[T],
    commit_fn: VTabTransactionFn[T] = no_transaction[T],
    rollback_fn: VTabTransactionFn[T] = no_transaction[T],
]() -> ImmPointer[sqlite3_module, ImmStaticOrigin]:
    """Returns the `sqlite3_module` for a writable virtual table.

    Like `make_read_only_module`, plus xUpdate (split into `delete_fn`, `insert_fn` and
    `update_fn`), xDestroy and the transaction callbacks. The table must be made with
    `CREATE VIRTUAL TABLE`: a writable module is never eponymous.

    The module is a constant: every connection that registers it uses the same one, and there is nothing to free.

    Parameters:
        T: The user-provided virtual table state type.
        C: The user-provided cursor state type.
        connect_fn: Called for xConnect, when an existing table is opened.
        best_index_fn: Called for xBestIndex.
        open_fn: Called for xOpen to create a cursor.
        filter_fn: Called for xFilter to begin a scan.
        next_fn: Called for xNext to advance the cursor.
        eof_fn: Called for xEof to check end-of-rows.
        column_fn: Called for xColumn to retrieve a column value.
        rowid_fn: Called for xRowid to retrieve the current rowid.
        delete_fn: Called for a DELETE.
        insert_fn: Called for an INSERT.
        update_fn: Called for an UPDATE.
        create_fn: Called for xCreate, on `CREATE VIRTUAL TABLE`; `connect_fn` by default.
        destroy_fn: Called for xDestroy, on `DROP TABLE`; does nothing by default.
        begin_fn: Called for xBegin; does nothing by default.
        sync_fn: Called for xSync; does nothing by default.
        commit_fn: Called for xCommit; does nothing by default.
        rollback_fn: Called for xRollback; does nothing by default.

    Returns:
        The module.
    """
    comptime module = _ModuleConstant[VtabCreateCallbackFn, VtabUpdateCallbackFn](
        iVersion=c_int(3),
        xCreate=_vtab_xCreate[T, create_fn],
        xConnect=_vtab_xConnect[T, connect_fn],
        xBestIndex=_vtab_xBestIndex[best_index_fn],
        xDisconnect=_vtab_xDisconnect[T],
        xDestroy=_vtab_xDestroy[T, destroy_fn],
        xOpen=_vtab_xOpen[open_fn],
        xClose=_vtab_xClose[C],
        xFilter=_vtab_xFilter[filter_fn],
        xNext=_vtab_xNext[next_fn],
        xEof=_vtab_xEof[eof_fn],
        xColumn=_vtab_xColumn[column_fn],
        xRowid=_vtab_xRowid[rowid_fn],
        xUpdate=_vtab_xUpdate[delete_fn, insert_fn, update_fn],
        xBegin=_vtab_xTransaction[begin_fn],
        xSync=_vtab_xTransaction[sync_fn],
        xCommit=_vtab_xTransaction[commit_fn],
        xRollback=_vtab_xTransaction[rollback_fn],
        xFindFunction=_vtab_stub_find_function,
        xRename=_vtab_stub_rename,
        xSavepoint=_vtab_stub_savepoint,
        xRelease=_vtab_stub_release,
        xRollbackTo=_vtab_stub_rollback_to,
        xShadowName=_vtab_stub_shadow_name,
        xIntegrity=_vtab_stub_integrity,
    )
    return _shared_module[module]()
