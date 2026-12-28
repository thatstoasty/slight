"""Virtual tables: the module structs, and functions their callbacks use."""
from slight.sqlite3.api import sqlite
from slight.sqlite3.context import sqlite3_context
from slight.sqlite3.db import sqlite3_connection
from slight.sqlite3.types import (
    _VARIADIC_ARGS_ON_STACK,
    _VARIADIC_PAD,
    SQLITE_LINK_STATIC,
    CFunctionPointer,
    FunctionUnavailableError,
    ImmExternalPointer,
    MutExternalPointer,
)
from slight.sqlite3.value import ResultDestructorFn, sqlite3_value
from std.ffi import c_char, c_int, c_uchar, external_call


comptime SQLITE_INDEX_SCAN_UNIQUE: c_int = 1
"""SQLITE Virtual Table Scan Flag: The scan visits at most one row."""
comptime SQLITE_INDEX_CONSTRAINT_EQ: c_int = 2
"""SQLITE Virtual Table Constraint Operator: `=`."""
comptime SQLITE_INDEX_CONSTRAINT_GT: c_int = 4
"""SQLITE Virtual Table Constraint Operator: `>`."""
comptime SQLITE_INDEX_CONSTRAINT_LE: c_int = 8
"""SQLITE Virtual Table Constraint Operator: `<=`."""
comptime SQLITE_INDEX_CONSTRAINT_LT: c_int = 16
"""SQLITE Virtual Table Constraint Operator: `<`."""
comptime SQLITE_INDEX_CONSTRAINT_GE: c_int = 32
"""SQLITE Virtual Table Constraint Operator: `>=`."""
comptime SQLITE_INDEX_CONSTRAINT_MATCH: c_int = 64
"""SQLITE Virtual Table Constraint Operator: `MATCH`."""
comptime SQLITE_INDEX_CONSTRAINT_LIKE: c_int = 65
"""SQLITE Virtual Table Constraint Operator: `LIKE`."""
comptime SQLITE_INDEX_CONSTRAINT_GLOB: c_int = 66
"""SQLITE Virtual Table Constraint Operator: `GLOB`."""
comptime SQLITE_INDEX_CONSTRAINT_REGEXP: c_int = 67
"""SQLITE Virtual Table Constraint Operator: `REGEXP`."""
comptime SQLITE_INDEX_CONSTRAINT_NE: c_int = 68
"""SQLITE Virtual Table Constraint Operator: `!=` or `<>`."""
comptime SQLITE_INDEX_CONSTRAINT_ISNOT: c_int = 69
"""SQLITE Virtual Table Constraint Operator: `IS NOT`."""
comptime SQLITE_INDEX_CONSTRAINT_ISNOTNULL: c_int = 70
"""SQLITE Virtual Table Constraint Operator: `IS NOT NULL`."""
comptime SQLITE_INDEX_CONSTRAINT_ISNULL: c_int = 71
"""SQLITE Virtual Table Constraint Operator: `IS NULL`."""
comptime SQLITE_INDEX_CONSTRAINT_IS: c_int = 72
"""SQLITE Virtual Table Constraint Operator: `IS`."""
comptime SQLITE_INDEX_CONSTRAINT_LIMIT: c_int = 73
"""SQLITE Virtual Table Constraint Operator: A LIMIT clause; the right-hand value is the row limit."""
comptime SQLITE_INDEX_CONSTRAINT_OFFSET: c_int = 74
"""SQLITE Virtual Table Constraint Operator: An OFFSET clause; the right-hand value is the offset."""
comptime SQLITE_INDEX_CONSTRAINT_FUNCTION: c_int = 150
"""SQLITE Virtual Table Constraint Operator: The lowest value used for constraints on functions overloaded with xFindFunction."""

comptime SQLITE_VTAB_CONSTRAINT_SUPPORT: c_int = 1
"""SQLITE Virtual Table Config Option: The virtual table supports ON CONFLICT constraint handling."""
comptime SQLITE_VTAB_INNOCUOUS: c_int = 2
"""SQLITE Virtual Table Config Option: The virtual table is safe to use even from untrusted schemas."""
comptime SQLITE_VTAB_DIRECTONLY: c_int = 3
"""SQLITE Virtual Table Config Option: The virtual table may only be used from top-level SQL."""
comptime SQLITE_VTAB_USES_ALL_SCHEMAS: c_int = 4
"""SQLITE Virtual Table Config Option: Using the virtual table requires a read transaction on every attached schema."""

comptime SQLITE_ROLLBACK: c_int = 1
"""SQLITE Conflict Resolution Mode: ON CONFLICT ROLLBACK, as reported by sqlite3_vtab_on_conflict()."""
comptime SQLITE_FAIL: c_int = 3
"""SQLITE Conflict Resolution Mode: ON CONFLICT FAIL, as reported by sqlite3_vtab_on_conflict()."""
comptime SQLITE_REPLACE: c_int = 5
"""SQLITE Conflict Resolution Mode: ON CONFLICT REPLACE, as reported by sqlite3_vtab_on_conflict()."""


@fieldwise_init
struct sqlite3_vtab(Movable):
    """Structures used by the virtual table interface."""

    var pModule: Optional[MutExternalPointer[sqlite3_module]]
    """A pointer to the module that implements the virtual table. This is set by the xCreate or xConnect method of the module and is used by SQLite to call the appropriate methods on the module when executing queries against the virtual table."""
    var nRef: c_int
    """The number of references to this virtual table. SQLite uses this value to manage the lifetime of the virtual table. When the reference count drops to zero, SQLite will call the xDisconnect or xDestroy method of the module to clean up the virtual table."""
    var zErrMsg: Optional[MutExternalPointer[c_char]]
    """A pointer to an error message string. If an error occurs in the xCreate, xConnect, xBestIndex, xDisconnect, or xDestroy methods of the module, the module can set this pointer to point to a string that describes the error. SQLite will free the memory associated with this string when it is no longer needed."""


@fieldwise_init
struct sqlite3_vtab_cursor(Movable):
    """Cursor Object for Virtual Tables."""

    var pVtab: Optional[MutExternalPointer[sqlite3_vtab]]
    """A pointer to the virtual table that this cursor is associated with. This is set by the xOpen method of the module and is used by SQLite to call the appropriate methods on the module when executing queries against the virtual table."""


comptime VtabCreateCallbackFn = def(
    MutExternalPointer[sqlite3_connection],
    MutExternalPointer[NoneType],
    c_int,
    MutExternalPointer[MutExternalPointer[c_char]],
    MutExternalPointer[MutExternalPointer[sqlite3_vtab]],
    MutExternalPointer[MutExternalPointer[c_char]],
) abi("C") thin -> c_int
"""Called to create a new virtual table. It should create a new instance of the virtual table and return SQLITE_OK on success or an appropriate error code on failure."""
comptime VtabConnectCallbackFn = def(
    MutExternalPointer[sqlite3_connection],
    MutExternalPointer[NoneType],
    c_int,
    MutExternalPointer[MutExternalPointer[c_char]],
    MutExternalPointer[MutExternalPointer[sqlite3_vtab]],
    MutExternalPointer[MutExternalPointer[c_char]],
) abi("C") thin -> c_int
"""Called to connect to an existing virtual table. It should initialize a new instance of the virtual table and return SQLITE_OK on success or an appropriate error code on failure."""
comptime VtabBestIndexCallbackFn = def(MutExternalPointer[sqlite3_vtab], MutExternalPointer[sqlite3_index_info]) abi(
    "C"
) thin -> c_int
"""Called to determine the best way to access a virtual table. It should analyze the query constraints and return SQLITE_OK on success or an appropriate error code on failure."""
comptime VtabDisconnectCallbackFn = def(MutExternalPointer[sqlite3_vtab]) abi("C") thin -> c_int
"""Called to disconnect from a virtual table. It should clean up any resources associated with the virtual table and return SQLITE_OK on success or an appropriate error code on failure."""
comptime VtabDestroyCallbackFn = def(MutExternalPointer[sqlite3_vtab]) abi("C") thin -> c_int
"""Called to destroy a virtual table. It should clean up any resources associated with the virtual table and return SQLITE_OK on success or an appropriate error code on failure."""
comptime VtabOpenCallbackFn = def(
    MutExternalPointer[sqlite3_vtab], MutExternalPointer[MutExternalPointer[sqlite3_vtab_cursor]]
) abi("C") thin -> c_int
"""Called to open a new cursor on a virtual table. It should create a new instance of the cursor and return SQLITE_OK on success or an appropriate error code on failure."""
comptime VtabCloseCallbackFn = def(MutExternalPointer[sqlite3_vtab_cursor]) abi("C") thin -> c_int
"""Called to close a cursor on a virtual table. It should clean up any resources associated with the cursor and return SQLITE_OK on success or an appropriate error code on failure."""
comptime VtabFilterCallbackFn = def(
    MutExternalPointer[sqlite3_vtab_cursor],
    c_int,
    Optional[ImmExternalPointer[c_char]],
    c_int,
    MutExternalPointer[MutExternalPointer[sqlite3_value]],
) abi("C") thin -> c_int
"""Called to begin a search of a virtual table. It should initialize the cursor to point to the first row of the result set and return SQLITE_OK on success or an appropriate error code on failure."""
comptime VtabNextCallbackFn = def(MutExternalPointer[sqlite3_vtab_cursor]) abi("C") thin -> c_int
"""Called to advance a cursor to the next row of the result set. It should move the cursor to the next row and return SQLITE_OK on success or an appropriate error code on failure."""
comptime VtabEofCallbackFn = def(MutExternalPointer[sqlite3_vtab_cursor]) abi("C") thin -> c_int
"""Called to determine if a cursor has reached the end of the result set. It should return 1 if the cursor is at the end of the result set and 0 otherwise."""
comptime VtabColumnCallbackFn = def(
    MutExternalPointer[sqlite3_vtab_cursor], MutExternalPointer[sqlite3_context], c_int
) abi("C") thin -> c_int
"""Called to retrieve a column value from the current row of the result set. It should use the sqlite3_result_*() interfaces to return the value of the specified column and return SQLITE_OK on success or an appropriate error code on failure."""
comptime VtabRowidCallbackFn = def(MutExternalPointer[sqlite3_vtab_cursor], MutExternalPointer[Int64]) abi(
    "C"
) thin -> c_int
"""Called to retrieve the rowid of the current row of the result set. It should store the rowid in the provided pointer and return SQLITE_OK on success or an appropriate error code on failure."""
comptime VtabUpdateCallbackFn = def(
    MutExternalPointer[sqlite3_vtab],
    c_int,
    MutExternalPointer[MutExternalPointer[sqlite3_value]],
    MutExternalPointer[Int64],
) abi("C") thin -> c_int
"""Called to update the virtual table. It should perform the specified update operation (insert, update, or delete) and return SQLITE_OK on success or an appropriate error code on failure."""
comptime VtabBeginCallbackFn = def(MutExternalPointer[sqlite3_vtab]) abi("C") thin -> c_int
"""Called to begin a transaction on the virtual table. It should return SQLITE_OK on success or an appropriate error code on failure."""
comptime VtabSyncCallbackFn = def(MutExternalPointer[sqlite3_vtab]) abi("C") thin -> c_int
"""Called to sync the virtual table. It should return SQLITE_OK on success or an appropriate error code on failure."""
comptime VtabCommitCallbackFn = def(MutExternalPointer[sqlite3_vtab]) abi("C") thin -> c_int
"""Called to commit a transaction on the virtual table. It should return SQLITE_OK on success or an appropriate error code on failure."""
comptime VtabRollbackCallbackFn = def(MutExternalPointer[sqlite3_vtab]) abi("C") thin -> c_int
"""Called to roll back a transaction on the virtual table. It should return SQLITE_OK on success or an appropriate error code on failure."""
comptime VtabOverloadedFunctionFn = def(
    MutExternalPointer[sqlite3_context], c_int, MutExternalPointer[MutExternalPointer[sqlite3_value]]
) abi("C") thin -> None
"""The SQL function a virtual table's xFindFunction returns, called like any other scalar function."""
comptime VtabFindFunctionCallbackFn = def(
    MutExternalPointer[sqlite3_vtab],
    c_int,
    ImmExternalPointer[c_char],
    MutExternalPointer[Optional[CFunctionPointer[VtabOverloadedFunctionFn]]],
    MutExternalPointer[Optional[MutExternalPointer[NoneType]]],
) abi("C") thin -> c_int
"""Called when a query uses a SQL function whose first argument is a column of the virtual table. To overload the function, it should store the replacement and its user data through the last two arguments and return 1, or `SQLITE_INDEX_CONSTRAINT_FUNCTION` or more to also offer it to xBestIndex as a constraint. Otherwise it should return 0."""
comptime VtabRenameCallbackFn = def(MutExternalPointer[sqlite3_vtab], ImmExternalPointer[c_char]) abi("C") thin -> c_int
"""Called to rename a virtual table. It should rename the virtual table to the specified name and return SQLITE_OK on success or an appropriate error code on failure."""
comptime VtabSavepointCallbackFn = def(MutExternalPointer[sqlite3_vtab], c_int) abi("C") thin -> c_int
"""Called to create a savepoint on the virtual table. It should return SQLITE_OK on success or an appropriate error code on failure."""
comptime VtabReleaseCallbackFn = def(MutExternalPointer[sqlite3_vtab], c_int) abi("C") thin -> c_int
"""Called to release a savepoint on the virtual table. It should return SQLITE_OK on success or an appropriate error code on failure."""
comptime VtabRollbackToCallbackFn = def(MutExternalPointer[sqlite3_vtab], c_int) abi("C") thin -> c_int
"""Called to roll back to a savepoint on the virtual table. It should return SQLITE_OK on success or an appropriate error code on failure."""
comptime VtabShadowNameCallbackFn = def(ImmExternalPointer[c_char]) abi("C") thin -> c_int
"""Called to retrieve the shadow name of a virtual table. It should return SQLITE_OK on success or an appropriate error code on failure."""
comptime VtabIntegrityCallbackFn = def(
    MutExternalPointer[sqlite3_vtab],
    ImmExternalPointer[c_char],
    ImmExternalPointer[c_char],
    c_int,
    MutExternalPointer[Optional[MutExternalPointer[c_char]]],
) abi("C") thin -> c_int
"""Called to check the integrity of a virtual table. It should perform the integrity check and return SQLITE_OK on success or an appropriate error code on failure."""


struct _sqlite3_index_info_sqlite3_index_constraint_usage(Movable):
    var argvIndex: c_int
    var omit: c_uchar


struct _sqlite3_index_info_sqlite3_index_orderby(Movable):
    var iColumn: c_int
    var desc: c_uchar


struct _sqlite3_index_info_sqlite3_index_constraint(Movable):
    var iColumn: c_int
    var op: c_uchar
    var usable: c_uchar
    var iTermOffset: c_int


struct sqlite3_index_info(Movable):
    """Information about query constraints passed to the xBestIndex method of a virtual table module."""

    var nConstraint: c_int
    """The number of entries in the aConstraint array."""
    var aConstraint: MutExternalPointer[_sqlite3_index_info_sqlite3_index_constraint]
    """The array of query constraints."""
    var nOrderBy: c_int
    """The number of entries in the aOrderBy array."""
    var aOrderBy: MutExternalPointer[_sqlite3_index_info_sqlite3_index_orderby]
    """The array of order by clauses."""
    var aConstraintUsage: MutExternalPointer[_sqlite3_index_info_sqlite3_index_constraint_usage]
    """The array of constraint usage information."""
    var idxNum: c_int
    """An integer that the xBestIndex method can use to pass information."""
    var idxStr: MutExternalPointer[c_char]
    """A string that the xBestIndex method can use to pass information to the xFilter method. The string is not interpreted by SQLite and is only used for communication between the xBestIndex and xFilter methods."""
    var needToFreeIdxStr: c_int
    """A flag that indicates whether the idxStr string needs to be freed by SQLite. If the xBestIndex method sets this flag to 1, then SQLite will free the idxStr string after it is used. If the flag is set to 0, then the xBestIndex method is responsible for managing the memory of the idxStr string."""
    var orderByConsumed: c_int
    """An integer that the xBestIndex method can set to indicate that the order by clauses are satisfied by an index. If this value is set to 1, then SQLite will not require the xFilter method to satisfy the order by clauses. If it is set to 0, then the xFilter method must satisfy the order by clauses."""
    var estimatedCost: Float64
    """An estimate of the cost of using the query plan. The xBestIndex method can set this value to indicate the estimated cost of using the query plan. SQLite uses this value to compare different query plans and choose the one with the lowest estimated cost. The cost is an arbitrary number that is only used for comparison purposes, so it does not have a specific unit or meaning outside of the context of comparing query plans."""
    var estimatedRows: Int64
    """An estimate of the number of rows returned by the query plan. The xBestIndex method can set this value to indicate the estimated number of rows that will be returned by the query plan. SQLite uses this value to compare different query plans and choose the one with the lowest estimated cost. The number of rows is an arbitrary number that is only used for comparison purposes, so it does not have a specific unit or meaning outside of the context of comparing query plans."""
    var idxFlags: c_int
    """An integer that the xBestIndex method can use to pass information to the xFilter method. The xBestIndex method can set this value to indicate certain properties of the query plan. For example, it can set the `SQLITE_INDEX_SCAN_UNIQUE` flag to indicate that the query plan will only return a single row. The xFilter method can then use this information to optimize the execution of the query."""
    var colUsed: UInt64
    """A bitmask that indicates which columns of the virtual table are used by the query. The xBestIndex method can set this value to indicate which columns of the virtual table are used by the query. Each bit in the bitmask corresponds to a column of the virtual table, with the least significant bit corresponding to the first column. If a bit is set to 1, it indicates that the corresponding column is used by the query. This information can be used by SQLite to optimize the execution of the query."""


@fieldwise_init
struct sqlite3_module(Copyable):
    """Virtual Table Module."""

    var iVersion: c_int
    """The version number of the virtual table module. This should be set to 0 for the initial version of the module. Future versions may add new methods to the module, and the version number can be used to indicate which version of the module is being used."""
    var xCreate: Optional[CFunctionPointer[VtabCreateCallbackFn]]
    """Called to create a new virtual table. It should create a new instance of the virtual table and return SQLITE_OK on success or an appropriate error code on failure.

    None makes the module eponymous-only, usable as a table-valued function but not with
    `CREATE VIRTUAL TABLE`."""
    var xConnect: VtabConnectCallbackFn
    """Called to connect to an existing virtual table. It should initialize a new instance of the virtual table and return SQLITE_OK on success or an appropriate error code on failure."""
    var xBestIndex: VtabBestIndexCallbackFn
    """Called to determine the best way to access a virtual table. It should analyze the query constraints and return SQLITE_OK on success or an appropriate error code on failure."""
    var xDisconnect: VtabDisconnectCallbackFn
    """Called to disconnect from a virtual table. It should clean up any resources associated with the virtual table and return SQLITE_OK on success or an appropriate error code on failure."""
    var xDestroy: VtabDestroyCallbackFn
    """Called to destroy a virtual table. It should clean up any resources associated with the virtual table and return SQLITE_OK on success or an appropriate error code on failure."""
    var xOpen: VtabOpenCallbackFn
    """Called to open a new cursor on a virtual table. It should create a new instance of the cursor and return SQLITE_OK on success or an appropriate error code on failure."""
    var xClose: VtabCloseCallbackFn
    """Called to close a cursor on a virtual table. It should clean up any resources associated with the cursor and return SQLITE_OK on success or an appropriate error code on failure."""
    var xFilter: VtabFilterCallbackFn
    """Called to begin a search of a virtual table. It should initialize the cursor to point to the first row of the result set and return SQLITE_OK on success or an appropriate error code on failure."""
    var xNext: VtabNextCallbackFn
    """Called to advance a cursor to the next row of the result set. It should move the cursor to the next row and return SQLITE_OK on success or an appropriate error code on failure."""
    var xEof: VtabEofCallbackFn
    """Called to determine if a cursor has reached the end of the result set. It should return 1 if the cursor is at the end of the result set and 0 otherwise."""
    var xColumn: VtabColumnCallbackFn
    """Called to retrieve a column value from the current row of the result set. It should use the sqlite3_result_*() interfaces to return the value of the specified column and return SQLITE_OK on success or an appropriate error code on failure."""
    var xRowid: VtabRowidCallbackFn
    """Called to retrieve the rowid of the current row of the result set. It should store the rowid in the provided pointer and return SQLITE_OK on success or an appropriate error code on failure."""
    var xUpdate: Optional[CFunctionPointer[VtabUpdateCallbackFn]]
    """Called to update the virtual table. It should perform the specified update operation (insert, update, or delete) and return SQLITE_OK on success or an appropriate error code on failure.

    None makes the table read-only, so SQLite refuses to prepare a statement that writes to it."""
    var xBegin: Optional[CFunctionPointer[VtabBeginCallbackFn]]
    """Called to begin a transaction on the virtual table. It should return SQLITE_OK on success or an appropriate error code on failure.

    None means SQLite doesn't track transactions on the table, so xSync, xCommit and xRollback aren't called for writes either."""
    var xSync: Optional[CFunctionPointer[VtabSyncCallbackFn]]
    """Called to sync the virtual table. It should return SQLITE_OK on success or an appropriate error code on failure.

    None if there is nothing to do."""
    var xCommit: Optional[CFunctionPointer[VtabCommitCallbackFn]]
    """Called to commit a transaction on the virtual table. It should return SQLITE_OK on success or an appropriate error code on failure.

    None if there is nothing to do."""
    var xRollback: Optional[CFunctionPointer[VtabRollbackCallbackFn]]
    """Called to roll back a transaction on the virtual table. It should return SQLITE_OK on success or an appropriate error code on failure.

    None if there is nothing to do."""
    var xFindFunction: Optional[CFunctionPointer[VtabFindFunctionCallbackFn]]
    """Called to find an application-defined SQL function. It should search for the specified function and return SQLITE_OK on success or an appropriate error code on failure.

    None if the table overloads no functions."""
    var xRename: VtabRenameCallbackFn
    """Called to rename a virtual table. It should rename the virtual table to the specified name and return SQLITE_OK on success or an appropriate error code on failure."""
    var xSavepoint: Optional[CFunctionPointer[VtabSavepointCallbackFn]]
    """Called to create a savepoint on the virtual table. It should return SQLITE_OK on success or an appropriate error code on failure.

    None if the table doesn't support savepoints."""
    var xRelease: Optional[CFunctionPointer[VtabReleaseCallbackFn]]
    """Called to release a savepoint on the virtual table. It should return SQLITE_OK on success or an appropriate error code on failure.

    None if the table doesn't support savepoints."""
    var xRollbackTo: Optional[CFunctionPointer[VtabRollbackToCallbackFn]]
    """Called to roll back to a savepoint on the virtual table. It should return SQLITE_OK on success or an appropriate error code on failure.

    None if the table doesn't support savepoints: `ROLLBACK TO` then leaves its rows as they are."""
    var xShadowName: Optional[CFunctionPointer[VtabShadowNameCallbackFn]]
    """Called to determine if a shadow table name is reserved. It should return 1 if the name is reserved and 0 otherwise.

    None if the table has no shadow tables."""
    var xIntegrity: Optional[CFunctionPointer[VtabIntegrityCallbackFn]]
    """Called to perform an integrity check on the virtual table. It should return SQLITE_OK on success or an appropriate error code on failure.

    None if there is nothing to check. SQLite only calls it if `iVersion` is at least 4."""


def sqlite3_create_module_v2(
    db: MutPointer[sqlite3_connection, _],
    zName: ImmPointer[c_char, _],
    p: ImmPointer[sqlite3_module, _],
    pClientData: Optional[MutPointer[NoneType, _]],
    destructor_callback: ResultDestructorFn,
) raises FunctionUnavailableError -> c_int:
    """Register A Virtual Table Implementation.

    This routine is used to register a new virtual table module with a
    database connection. Virtual tables allow applications to publish
    application data as SQL tables. The module implementation is provided
    via the sqlite3_module structure. The destructor_callback callback is invoked
    when the module is unregistered.

    Args:
        db: Database connection handle.
        zName: Name of the virtual table module.
        p: Pointer to the module implementation structure. SQLite uses it until the module is unregistered.
        pClientData: User data pointer passed to module methods as `pAux`,
            or None for no client data.
        destructor_callback: Destructor invoked on pClientData when the
            module is unregistered. Pass
            `DestructorHint.static.destructor()` (a NULL callback) when the
            caller retains ownership of pClientData.

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_create_module_v2`.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_create_module_v2", c_int](db, zName, p, pClientData, destructor_callback)
    else:
        guard case .some(func) = sqlite()._sqlite3_create_module_v2 else:
            raise FunctionUnavailableError("sqlite3_create_module_v2")
        return func(db, zName, p, pClientData, destructor_callback)


def sqlite3_vtab_config(db: MutPointer[sqlite3_connection, _], op: c_int) raises FunctionUnavailableError -> c_int:
    """Configure Virtual Table Behavior.

    This interface is used to configure virtual table implementations.
    The first argument is the database connection the virtual table is
    being created within. The second argument is a configuration option.
    Valid values for op include SQLITE_VTAB_CONSTRAINT_SUPPORT and
    SQLITE_VTAB_INNOCUOUS.

    Args:
        db: Database connection handle.
        op: Configuration option identifier.

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_vtab_config`.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_vtab_config", c_int, num_fixed_args=2](db, op)
    else:
        guard case .some(func) = sqlite()._sqlite3_vtab_config else:
            raise FunctionUnavailableError("sqlite3_vtab_config")
        return func(db, op)


def sqlite3_vtab_config(
    db: MutPointer[sqlite3_connection, _], op: c_int, value: c_int
) raises FunctionUnavailableError -> c_int:
    """Configure Virtual Table Behavior, for an option that takes an integer.

    Calls `sqlite3_vtab_config(db, op, value)`, passing `value` as a
    variadic argument. `SQLITE_VTAB_CONSTRAINT_SUPPORT` is the option that
    takes one.

    Args:
        db: Database connection handle.
        op: Configuration option identifier.
        value: The option's integer argument.

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_vtab_config`.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_vtab_config", c_int, num_fixed_args=2](db, op, value)
    else:
        guard case .some(func) = sqlite()._sqlite3_vtab_config else:
            raise FunctionUnavailableError("sqlite3_vtab_config")
        comptime if _VARIADIC_ARGS_ON_STACK:
            # C promotes a variadic `int` to an 8-byte stack slot on Apple ARM64.
            return func(
                db,
                op,
                _VARIADIC_PAD,
                _VARIADIC_PAD,
                _VARIADIC_PAD,
                _VARIADIC_PAD,
                _VARIADIC_PAD,
                _VARIADIC_PAD,
                Int64(value),
            )
        else:
            return func(db, op, value)


def sqlite3_vtab_on_conflict(db: MutPointer[sqlite3_connection, _]) raises FunctionUnavailableError -> c_int:
    """Determine The Virtual Table Conflict Policy.

    This function may only be called from within a call to the xUpdate
    method of a virtual table implementation for an INSERT or UPDATE
    operation. The value returned is one of SQLITE_ROLLBACK, SQLITE_IGNORE,
    SQLITE_FAIL, SQLITE_ABORT, or SQLITE_REPLACE, according to the ON
    CONFLICT mode of the SQL statement that triggered the call to xUpdate.

    Args:
        db: Database connection handle.

    Returns:
        The ON CONFLICT mode (ROLLBACK, IGNORE, FAIL, ABORT, or REPLACE).

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_vtab_on_conflict`.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_vtab_on_conflict", c_int](db)
    else:
        guard case .some(func) = sqlite()._sqlite3_vtab_on_conflict else:
            raise FunctionUnavailableError("sqlite3_vtab_on_conflict")
        return func(db)


def sqlite3_vtab_nochange(ctx: MutPointer[sqlite3_context, _]) raises FunctionUnavailableError -> c_int:
    """Detect No-Op Column Updates.

    This function is used within virtual table UPDATE methods to determine
    if a column value is actually being changed. It returns non-zero if
    the column is not being changed, which can allow virtual table
    implementations to optimize UPDATE operations.

    Args:
        ctx: SQL function context.

    Returns:
        Non-zero if the column is unchanged, zero if it is being updated.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_vtab_nochange`.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_vtab_nochange", c_int](ctx)
    else:
        guard case .some(func) = sqlite()._sqlite3_vtab_nochange else:
            raise FunctionUnavailableError("sqlite3_vtab_nochange")
        return func(ctx)


def sqlite3_vtab_collation(
    pIdxInfo: MutPointer[sqlite3_index_info, _], iCons: c_int
) raises FunctionUnavailableError -> Optional[ImmExternalPointer[c_char]]:
    """Get Collation For A Virtual Table Constraint.

    This function is used within the xBestIndex method of a virtual table
    implementation to determine the collation sequence for a constraint.
    The function returns the name of the collation sequence or None if
    the constraint has no explicit collation.

    Args:
        pIdxInfo: Virtual table index information structure.
        iCons: Index of the constraint in the aConstraint array.

    Returns:
        Name of the collation sequence, or None if an OOM error occurs or if the constraint has no explicit collation.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_vtab_collation`.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_vtab_collation", Optional[ImmExternalPointer[c_char]]](pIdxInfo, iCons)
    else:
        guard case .some(func) = sqlite()._sqlite3_vtab_collation else:
            raise FunctionUnavailableError("sqlite3_vtab_collation")
        return func(pIdxInfo, iCons)


def sqlite3_vtab_distinct(pIdxInfo: MutPointer[sqlite3_index_info, _]) raises FunctionUnavailableError -> c_int:
    """Determine If A Virtual Table Query Is DISTINCT.

    This function is used within the xBestIndex method of a virtual table
    implementation to determine if the query will apply a DISTINCT operator.
    Returns 1 if DISTINCT, 2 if UNIQUE, or 0 otherwise. This information
    can help virtual tables optimize query execution.

    Args:
        pIdxInfo: Virtual table index information structure.

    Returns:
        1 for DISTINCT, 2 for UNIQUE, 0 for neither.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_vtab_distinct`.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_vtab_distinct", c_int](pIdxInfo)
    else:
        guard case .some(func) = sqlite()._sqlite3_vtab_distinct else:
            raise FunctionUnavailableError("sqlite3_vtab_distinct")
        return func(pIdxInfo)


def sqlite3_vtab_in(
    pIdxInfo: MutPointer[sqlite3_index_info, _], iCons: c_int, bHandle: c_int
) raises FunctionUnavailableError -> c_int:
    """Identify And Handle IN Constraints In xBestIndex (SQLite 3.38+).

    Returns non-zero if constraint `iCons` is an `IN` operator that can be processed all at once.
    With `bHandle` 1 the virtual table asks for the whole right-hand side list in xFilter
    (read with `sqlite3_vtab_in_first`/`_next`); 0 asks for one value at a time; -1 only asks.

    Args:
        pIdxInfo: Virtual table index information structure.
        iCons: The constraint index.
        bHandle: 1 to handle the IN all at once, 0 not to, -1 to only ask.

    Returns:
        Non-zero if the constraint is an IN that can be handled all at once.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_vtab_in`.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_vtab_in", c_int](pIdxInfo, iCons, bHandle)
    else:
        guard case .some(func) = sqlite()._sqlite3_vtab_in else:
            raise FunctionUnavailableError("sqlite3_vtab_in")
        return func(pIdxInfo, iCons, bHandle)


def sqlite3_vtab_in_first(
    pVal: MutPointer[sqlite3_value, _],
    ppOut: MutPointer[Optional[MutPointer[sqlite3_value, _]], _],
) raises FunctionUnavailableError -> c_int:
    """Find The First Value Of An IN Constraint's Right-Hand Side (SQLite 3.38+).

    Args:
        pVal: The xFilter argument for an IN constraint handled all at once.
        ppOut: Receives the first value, or NULL if the list is empty.

    Returns:
        SQLITE_OK, SQLITE_DONE if there are no values, or an error code.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_vtab_in_first`.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_vtab_in_first", c_int](pVal, ppOut)
    else:
        guard case .some(func) = sqlite()._sqlite3_vtab_in_first else:
            raise FunctionUnavailableError("sqlite3_vtab_in_first")
        return func(pVal, ppOut)


def sqlite3_vtab_in_next(
    pVal: MutPointer[sqlite3_value, _],
    ppOut: MutPointer[Optional[MutPointer[sqlite3_value, _]], _],
) raises FunctionUnavailableError -> c_int:
    """Find The Next Value Of An IN Constraint's Right-Hand Side (SQLite 3.38+).

    Args:
        pVal: The xFilter argument for an IN constraint handled all at once.
        ppOut: Receives the next value, or NULL at the end.

    Returns:
        SQLITE_OK, SQLITE_DONE at the end, or an error code.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_vtab_in_next`.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_vtab_in_next", c_int](pVal, ppOut)
    else:
        guard case .some(func) = sqlite()._sqlite3_vtab_in_next else:
            raise FunctionUnavailableError("sqlite3_vtab_in_next")
        return func(pVal, ppOut)


def sqlite3_vtab_rhs_value(
    pIdxInfo: MutPointer[sqlite3_index_info, _],
    iCons: c_int,
    ppVal: MutPointer[Optional[MutPointer[sqlite3_value, _]], _],
) raises FunctionUnavailableError -> c_int:
    """Constraint Values In xBestIndex (SQLite 3.38+).

    Args:
        pIdxInfo: Virtual table index information structure.
        iCons: The constraint index.
        ppVal: Receives the right-hand side value, if it is known while planning.

    Returns:
        SQLITE_OK if the value is available, SQLITE_NOTFOUND if not, or an error code.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_vtab_rhs_value`.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_vtab_rhs_value", c_int](pIdxInfo, iCons, ppVal)
    else:
        guard case .some(func) = sqlite()._sqlite3_vtab_rhs_value else:
            raise FunctionUnavailableError("sqlite3_vtab_rhs_value")
        return func(pIdxInfo, iCons, ppVal)


def sqlite3_declare_vtab(
    db: MutPointer[sqlite3_connection, _],
    zSQL: ImmPointer[c_char, _],
) raises FunctionUnavailableError -> c_int:
    """Declare The Schema Of A Virtual Table.

    This interface is used within the xCreate or xConnect methods of
    a virtual table module to declare the schema of the virtual table.
    The zSQL argument must be a CREATE TABLE SQL statement that describes
    the virtual table's columns and their declared types.

    This function must be called exactly once per invocation of
    xCreate or xConnect.

    Args:
        db: Database connection passed to xCreate or xConnect.
        zSQL: CREATE TABLE statement describing the virtual table schema.

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_declare_vtab`.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_declare_vtab", c_int](db, zSQL)
    else:
        guard case .some(func) = sqlite()._sqlite3_declare_vtab else:
            raise FunctionUnavailableError("sqlite3_declare_vtab")
        return func(db, zSQL)
