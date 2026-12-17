from slight.sqlite3.api import sqlite
from slight.sqlite3.db import sqlite3_connection
from slight.sqlite3.types import (
    _NULL_PTR,
    SQLITE_LINK_STATIC,
    FunctionUnavailableError,
    ImmExternalPointer,
    MutExternalPointer,
    _c_fn_ptr,
)
from std.ffi import c_char, c_int, external_call


comptime SQLITE_DENY: c_int = 1
"""SQLITE Authorizer Return Code: Abort the SQL statement with an error."""
comptime SQLITE_IGNORE: c_int = 2
"""SQLITE Authorizer Return Code: Deny the action without raising an error (e.g. read NULL instead of the column's value)."""
comptime SQLITE_CREATE_INDEX: c_int = 1
"""SQLITE Authorizer Action Code: Create an index (args: index name, table name)."""
comptime SQLITE_CREATE_TABLE: c_int = 2
"""SQLITE Authorizer Action Code: Create a table (args: table name, NULL)."""
comptime SQLITE_CREATE_TEMP_INDEX: c_int = 3
"""SQLITE Authorizer Action Code: Create a temporary index (args: index name, table name)."""
comptime SQLITE_CREATE_TEMP_TABLE: c_int = 4
"""SQLITE Authorizer Action Code: Create a temporary table (args: table name, NULL)."""
comptime SQLITE_CREATE_TEMP_TRIGGER: c_int = 5
"""SQLITE Authorizer Action Code: Create a temporary trigger (args: trigger name, table name)."""
comptime SQLITE_CREATE_TEMP_VIEW: c_int = 6
"""SQLITE Authorizer Action Code: Create a temporary view (args: view name, NULL)."""
comptime SQLITE_CREATE_TRIGGER: c_int = 7
"""SQLITE Authorizer Action Code: Create a trigger (args: trigger name, table name)."""
comptime SQLITE_CREATE_VIEW: c_int = 8
"""SQLITE Authorizer Action Code: Create a view (args: view name, NULL)."""
comptime SQLITE_DELETE: c_int = 9
"""SQLITE Authorizer Action Code: Delete rows from a table (args: table name, NULL)."""
comptime SQLITE_DROP_INDEX: c_int = 10
"""SQLITE Authorizer Action Code: Drop an index (args: index name, table name)."""
comptime SQLITE_DROP_TABLE: c_int = 11
"""SQLITE Authorizer Action Code: Drop a table (args: table name, NULL)."""
comptime SQLITE_DROP_TEMP_INDEX: c_int = 12
"""SQLITE Authorizer Action Code: Drop a temporary index (args: index name, table name)."""
comptime SQLITE_DROP_TEMP_TABLE: c_int = 13
"""SQLITE Authorizer Action Code: Drop a temporary table (args: table name, NULL)."""
comptime SQLITE_DROP_TEMP_TRIGGER: c_int = 14
"""SQLITE Authorizer Action Code: Drop a temporary trigger (args: trigger name, table name)."""
comptime SQLITE_DROP_TEMP_VIEW: c_int = 15
"""SQLITE Authorizer Action Code: Drop a temporary view (args: view name, NULL)."""
comptime SQLITE_DROP_TRIGGER: c_int = 16
"""SQLITE Authorizer Action Code: Drop a trigger (args: trigger name, table name)."""
comptime SQLITE_DROP_VIEW: c_int = 17
"""SQLITE Authorizer Action Code: Drop a view (args: view name, NULL)."""
comptime SQLITE_INSERT: c_int = 18
"""SQLITE Authorizer Action Code: Insert rows into a table (args: table name, NULL)."""
comptime SQLITE_PRAGMA: c_int = 19
"""SQLITE Authorizer Action Code: Run a pragma (args: pragma name, first argument or NULL)."""
comptime SQLITE_READ: c_int = 20
"""SQLITE Authorizer Action Code: Read a column (args: table name, column name)."""
comptime SQLITE_SELECT: c_int = 21
"""SQLITE Authorizer Action Code: Run a SELECT statement (args: NULL, NULL)."""
comptime SQLITE_TRANSACTION: c_int = 22
"""SQLITE Authorizer Action Code: Begin, commit or roll back a transaction (args: operation, NULL)."""
comptime SQLITE_UPDATE: c_int = 23
"""SQLITE Authorizer Action Code: Update a column (args: table name, column name)."""
comptime SQLITE_ATTACH: c_int = 24
"""SQLITE Authorizer Action Code: Attach a database (args: filename, NULL)."""
comptime SQLITE_DETACH: c_int = 25
"""SQLITE Authorizer Action Code: Detach a database (args: database name, NULL)."""
comptime SQLITE_ALTER_TABLE: c_int = 26
"""SQLITE Authorizer Action Code: Alter a table (args: database name, table name)."""
comptime SQLITE_REINDEX: c_int = 27
"""SQLITE Authorizer Action Code: Rebuild an index (args: index name, NULL)."""
comptime SQLITE_ANALYZE: c_int = 28
"""SQLITE Authorizer Action Code: Analyze a table (args: table name, NULL)."""
comptime SQLITE_CREATE_VTABLE: c_int = 29
"""SQLITE Authorizer Action Code: Create a virtual table (args: table name, module name)."""
comptime SQLITE_DROP_VTABLE: c_int = 30
"""SQLITE Authorizer Action Code: Drop a virtual table (args: table name, module name)."""
comptime SQLITE_FUNCTION: c_int = 31
"""SQLITE Authorizer Action Code: Call an SQL function (args: NULL, function name)."""
comptime SQLITE_SAVEPOINT: c_int = 32
"""SQLITE Authorizer Action Code: Begin, release or roll back a savepoint (args: operation, savepoint name)."""
comptime SQLITE_COPY: c_int = 0
"""SQLITE Authorizer Action Code: No longer used."""
comptime SQLITE_RECURSIVE: c_int = 33
"""SQLITE Authorizer Action Code: Run a recursive common table expression (args: NULL, NULL)."""

comptime AuthCallbackFn = def(
    MutExternalPointer[NoneType],
    c_int,
    Optional[ImmExternalPointer[c_char]],
    Optional[ImmExternalPointer[c_char]],
    Optional[ImmExternalPointer[c_char]],
    Optional[ImmExternalPointer[c_char]],
) abi("C") thin -> c_int
"""Callback Function Type for `sqlite3_set_authorizer()`.

The four `const char*` arguments may be NULL depending on the action code and
are modeled as `Optional[ImmExternalPointer[c_char]]` the null-pointer niche
lets a NULL argument arrive as `None`.
"""


def sqlite3_set_authorizer[
    origin: MutOrigin,
    //,
    auth_callback: AuthCallbackFn,
](
    db: MutPointer[sqlite3_connection, _], pUserData: Optional[MutPointer[NoneType, origin]]
) raises FunctionUnavailableError -> c_int:
    """Compile-Time Authorization Callbacks.

    This routine registers an authorizer callback with a particular database
    connection. The authorizer callback is invoked as SQL statements are being
    compiled by `sqlite3_prepare` or its variants. At various points during
    the compilation process, the authorizer callback is invoked to see if the
    action being coded is allowed. The authorizer callback should return
    SQLITE_OK to allow the action, SQLITE_IGNORE to cause the entire SQL
    statement to be silently ignored, or SQLITE_DENY to cause the entire
    SQL statement to fail with an error.

    Params:
        auth_callback: Authorizer callback function.

    Args:
        db: Database connection handle.
        pUserData: User data pointer passed to callback.

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_set_authorizer`.
    """
    var user_data = Optional[Pointer[NoneType, origin]](pUserData.value()) if pUserData else None
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_set_authorizer", c_int](db, _c_fn_ptr(auth_callback), user_data)
    else:
        guard case .some(func) = sqlite()._sqlite3_set_authorizer else:
            raise FunctionUnavailableError("sqlite3_set_authorizer")
        return func(db, auth_callback, user_data)


def sqlite3_remove_authorizer(db: MutPointer[sqlite3_connection, _]) raises FunctionUnavailableError -> c_int:
    """Compile-Time Authorization Callbacks.

    This routine registers an authorizer callback with a particular database
    connection. The authorizer callback is invoked as SQL statements are being
    compiled by `sqlite3_prepare` or its variants. At various points during
    the compilation process, the authorizer callback is invoked to see if the
    action being coded is allowed. The authorizer callback should return
    SQLITE_OK to allow the action, SQLITE_IGNORE to cause the entire SQL
    statement to be silently ignored, or SQLITE_DENY to cause the entire
    SQL statement to fail with an error.

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_set_authorizer`.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_set_authorizer", c_int](db, _NULL_PTR, _NULL_PTR)
    else:
        guard case .some(func) = sqlite()._sqlite3_set_authorizer else:
            raise FunctionUnavailableError("sqlite3_set_authorizer")
        return func(db, _NULL_PTR, _NULL_PTR)
