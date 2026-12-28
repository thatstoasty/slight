"""Database connections: opening, closing and querying their state."""
from slight.sqlite3.api import sqlite
from slight.sqlite3.statement import sqlite3_stmt
from slight.sqlite3.types import (
    SQLITE_LINK_STATIC,
    CFunctionPointer,
    FunctionUnavailableError,
    ImmExternalPointer,
    MutExternalPointer,
)
from slight.sqlite3.value import ResultDestructorFn
from std.ffi import c_char, c_int, external_call


struct sqlite3_connection(Movable):
    """Database Connection Handle.

    Each open SQLite database is represented by a pointer to an instance of
    the opaque structure named "sqlite3".  It is useful to think of an sqlite3
    pointer as an object.  The [sqlite3_open()], [sqlite3_open16()], and
    [sqlite3_open_v2()] interfaces are its constructors, and [sqlite3_close()]
    and [sqlite3_close_v2()] are its destructors.  There are many other
    interfaces (such as
    [sqlite3_prepare_v2()], [sqlite3_create_function()], and
    [sqlite3_busy_timeout()] to name but three) that are methods on an
    sqlite3 object."""

    pass


def sqlite3_close(connection: MutPointer[sqlite3_connection, _]) -> c_int:
    """Closing A Database Connection.

    ^The `sqlite3_close()` and `sqlite3_close_v2()` routines are destructors
    for the [sqlite3] object.
    ^Calls to `sqlite3_close()` and `sqlite3_close_v2()` return [SQLITE_OK] if
    the [sqlite3] object is successfully destroyed and all associated
    resources are deallocated.

    Ideally, applications should [sqlite3_finalize | finalize] all
    [prepared statements], [sqlite3_blob_close | close] all [BLOB handles], and
    [sqlite3_backup_finish | finish] all [sqlite3_backup] objects associated
    with the [sqlite3] object prior to attempting to close the object.
    ^If the database connection is associated with unfinalized prepared
    statements, BLOB handlers, and/or unfinished sqlite3_backup objects then
    `sqlite3_close()` will leave the database connection open and return
    [SQLITE_BUSY]. ^If `sqlite3_close_v2()` is called with unfinalized prepared
    statements, unclosed BLOB handlers, and/or unfinished sqlite3_backups,
    it returns [SQLITE_OK] regardless, but instead of deallocating the database
    connection immediately, it marks the database connection as an unusable
    "zombie" and makes arrangements to automatically deallocate the database
    connection after all prepared statements are finalized, all BLOB handles
    are closed, and all backups have finished. The `sqlite3_close_v2()` interface
    is intended for use with host languages that are garbage collected, and
    where the order in which destructors are called is arbitrary.

    ^If an [sqlite3] object is destroyed while a transaction is open,
    the transaction is automatically rolled back.

    The C parameter to [sqlite3_close(C)] and [sqlite3_close_v2(C)]
    must be either a NULL
    pointer or an [sqlite3] object pointer obtained
    from [sqlite3_open()], or
    [sqlite3_open_v2()], and not previously closed.
    ^Calling `sqlite3_close()` or `sqlite3_close_v2()` with a NULL pointer
    argument is a harmless no-op.

    Args:
        connection: The connection to close.

    Returns:
        SQLITE_OK on success, or SQLITE_BUSY if a statement, BLOB handle or backup is still open.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_close", c_int](connection)
    else:
        return sqlite()._sqlite3_close(connection)


def sqlite3_last_insert_rowid(db: ImmPointer[sqlite3_connection, _]) -> Int64:
    """Last Insert Rowid.

    Each entry in most SQLite tables has a unique 64-bit signed integer key
    called the "rowid". This function returns the rowid of the most recent
    successful INSERT into the database from the database connection shown
    in the first argument.

    Args:
        db: Database connection handle.

    Returns:
        The rowid of the most recent INSERT, or 0 if no INSERTs have been performed.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_last_insert_rowid", Int64](db)
    else:
        return sqlite()._sqlite3_last_insert_rowid(db)


def sqlite3_changes(db: MutPointer[sqlite3_connection, _]) -> c_int:
    """Count The Number of Rows Modified.

    This function returns the number of rows modified, inserted or deleted
    by the most recently completed INSERT, UPDATE, or DELETE statement on
    the database connection specified in the first argument.

    Args:
        db: Database connection handle.

    Returns:
        Number of rows changed by the most recent INSERT, UPDATE, or DELETE.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_changes", c_int](db)
    else:
        return sqlite()._sqlite3_changes(db)


def sqlite3_changes64(db: ImmPointer[sqlite3_connection, _]) -> Int64:
    """Count The Number of Rows Modified (64-bit).

    This function works the same as sqlite3_changes() except that it
    returns the count as a 64-bit signed integer. This routine can
    return accurate change counts even when more than 2 billion rows
    are modified.

    The sqlite3_changes64() function returns the number of rows modified,
    inserted or deleted by the most recently completed INSERT, UPDATE,
    or DELETE statement on the database connection specified in the
    first argument.

    Args:
        db: Database connection handle.

    Returns:
        Number of rows changed by the most recent INSERT, UPDATE, or DELETE
        as a 64-bit signed integer.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_changes64", Int64](db)
    else:
        return sqlite()._sqlite3_changes64(db)


def sqlite3_total_changes(db: MutPointer[sqlite3_connection, _]) -> c_int:
    """Count The Total Number of Rows Modified.

    This function returns the total number of rows inserted, modified or
    deleted by all INSERT, UPDATE or DELETE statements completed since
    the database connection was opened, including those executed as part
    of trigger programs.

    Changes made as part of foreign key actions are not counted separately,
    nor are changes made by executing individual SQL statements within
    a trigger program.

    Args:
        db: Database connection handle.

    Returns:
        Total number of rows changed since the database connection was opened.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_total_changes", c_int](db)
    else:
        return sqlite()._sqlite3_total_changes(db)


def sqlite3_total_changes64(db: ImmPointer[sqlite3_connection, _]) -> Int64:
    """Count The Total Number of Rows Modified (64-bit).

    This function works the same as sqlite3_total_changes() except that it
    returns the count as a 64-bit signed integer. This routine can return
    accurate change counts even when more than 2 billion rows have been
    modified in total.

    This function returns the total number of rows inserted, modified or
    deleted by all INSERT, UPDATE or DELETE statements completed since
    the database connection was opened, including those executed as part
    of trigger programs.

    Args:
        db: Database connection handle.

    Returns:
        Total number of rows changed since the database connection was opened
        as a 64-bit signed integer.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_total_changes64", Int64](db)
    else:
        return sqlite()._sqlite3_total_changes64(db)


def sqlite3_interrupt(db: MutPointer[sqlite3_connection, _]):
    """Interrupt A Long-Running Query.

    This routine causes any pending database operation to abort and
    return at its earliest opportunity. This routine is typically
    called in response to a user action such as pressing "Cancel"
    or Ctrl+C where the user wants a long query operation to halt
    immediately.

    It is safe to call this routine from a thread different from the
    thread that is currently running the database operation. But it
    is not safe to call this routine with a database connection that
    is closed or might close before sqlite3_interrupt() returns.

    Args:
        db: Database connection handle.
    """
    comptime if SQLITE_LINK_STATIC:
        external_call["sqlite3_interrupt", NoneType](db)
    else:
        sqlite()._sqlite3_interrupt(db)


def sqlite3_is_interrupted(db: ImmPointer[sqlite3_connection, _]) raises FunctionUnavailableError -> c_int:
    """Test To See If An Interrupt Is Pending.

    This routine returns 1 if sqlite3_interrupt() has been called
    on the database connection and the interrupt is still pending,
    or 0 otherwise. This routine does not clear the interrupt flag.

    This routine is intended to be called from within SQL functions
    or virtual table methods to check whether the current SQL statement
    should be interrupted.

    Args:
        db: Database connection handle.

    Returns:
        1 if an interrupt is pending, 0 otherwise.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_is_interrupted`.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_is_interrupted", c_int](db)
    else:
        guard case .some(func) = sqlite()._sqlite3_is_interrupted else:
            raise FunctionUnavailableError("sqlite3_is_interrupted")
        return func(db)


def sqlite3_open_v2(
    filename: ImmPointer[c_char, _],
    ppDb: MutPointer[Optional[MutPointer[sqlite3_connection, _]], _],
    flags: c_int,
    zVfs: Optional[ImmPointer[c_char, _]],
) -> c_int:
    """Open A Database Connection with specified flags and VFS.

    This routine opens a connection to an SQLite database file and returns
    a database connection object. This is the preferred method for opening
    database connections as it allows specification of behavior flags and
    a custom VFS module.

    The flags parameter controls various aspects of database connection:
    - SQLITE_OPEN_READONLY: open read-only
    - SQLITE_OPEN_READWRITE: open for reading and writing
    - SQLITE_OPEN_CREATE: create database if it doesn't exist
    - SQLITE_OPEN_URI: interpret filename as URI
    - SQLITE_OPEN_MEMORY: open as in-memory database
    - SQLITE_OPEN_NOMUTEX: disable connection mutexing
    - SQLITE_OPEN_FULLMUTEX: enable connection mutexing
    - SQLITE_OPEN_SHAREDCACHE: enable shared cache mode
    - SQLITE_OPEN_PRIVATECACHE: disable shared cache mode

    Args:
        filename: Database filename (UTF-8 encoded).
        ppDb: OUT: SQLite db handle.
        flags: Behavior control flags.
        zVfs: Name of VFS module to use (None for default).

    Returns:
        SQLITE_OK on success, or an error code on failure.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_open_v2", c_int](
            filename,
            ppDb,
            flags,
            zVfs,
        )
    else:
        return sqlite()._sqlite3_open_v2(
            filename,
            ppDb,
            flags,
            zVfs,
        )


def sqlite3_table_column_metadata(
    db: MutPointer[sqlite3_connection, _],
    zDbName: Optional[Pointer[c_char, _]],
    zTableName: Pointer[c_char, _],
    zColumnName: Optional[Pointer[c_char, _]],
    pzDataType: MutPointer[Optional[Pointer[c_char, _]], _],
    pzCollSeq: MutPointer[Optional[Pointer[c_char, _]], _],
    pNotNull: Optional[Pointer[c_int, _]],
    pPrimaryKey: Optional[Pointer[c_int, _]],
    pAutoinc: Optional[Pointer[c_int, _]],
) raises FunctionUnavailableError -> c_int:
    """Extract Metadata About A Column Of A Table.

    This routine returns metadata about a specific column of a specific table
    in a database. The returned information includes the data type, collating
    sequence, whether the column can be NULL, whether it is part of the primary
    key, and whether it is autoincrement.

    This routine requires that SQLite be compiled with the
    SQLITE_ENABLE_COLUMN_METADATA preprocessor symbol.

    Args:
        db: Database connection handle.
        zDbName: Database name (e.g., "main", "temp").
        zTableName: Table name.
        zColumnName: Column name.
        pzDataType: OUT: Data type name.
        pzCollSeq: OUT: Collation sequence name.
        pNotNull: OUT: True if column has NOT NULL constraint.
        pPrimaryKey: OUT: True if column is part of primary key.
        pAutoinc: OUT: True if column is AUTOINCREMENT.

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_table_column_metadata`.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_table_column_metadata", c_int](
            db, zDbName, zTableName, zColumnName, pzDataType, pzCollSeq, pNotNull, pPrimaryKey, pAutoinc
        )
    else:
        guard case .some(func) = sqlite()._sqlite3_table_column_metadata else:
            raise FunctionUnavailableError("sqlite3_table_column_metadata")
        return func(db, zDbName, zTableName, zColumnName, pzDataType, pzCollSeq, pNotNull, pPrimaryKey, pAutoinc)


def sqlite3_get_autocommit(db: ImmPointer[sqlite3_connection, _]) -> c_int:
    """Test For Auto-Commit Mode.

    This routine returns non-zero if the database connection is in
    autocommit mode. Autocommit mode is on by default. Autocommit mode
    is disabled by a BEGIN statement and re-enabled by a COMMIT or ROLLBACK.

    Args:
        db: Database connection handle.

    Returns:
        Non-zero if in autocommit mode, zero otherwise.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_get_autocommit", c_int](db)
    else:
        return sqlite()._sqlite3_get_autocommit(db)


def sqlite3_db_name(db: MutPointer[sqlite3_connection, _], N: c_int) -> Optional[ImmExternalPointer[c_char]]:
    """Return The Schema Name For A Database.

    This routine returns the schema name for the N-th database on the
    database connection. The main database file has index 0, the temp
    database has index 1. Additional databases (attached via ATTACH)
    have indices starting at 2.

    Args:
        db: Database connection handle.
        N: Database index (0 for main, 1 for temp, 2+ for attached).

    Returns:
        Pointer to the schema name, or None if N is out of range.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_db_name", Optional[ImmExternalPointer[c_char]]](db, N)
    else:
        return sqlite()._sqlite3_db_name(db, N)


def sqlite3_db_filename(
    db: ImmPointer[sqlite3_connection, _], zDbName: ImmPointer[c_char, _]
) -> Optional[ImmExternalPointer[c_char]]:
    """Return The Filename For A Database.

    This routine returns the filename for the database schema specified
    by zDbName. The filename is returned as UTF-8. If the schema does
    not exist or if it is an in-memory or temporary database, this
    routine returns NULL or an empty string.

    Args:
        db: Database connection handle.
        zDbName: Name of the database schema.

    Returns:
        Pointer to the filename, or None if not found or an empty string if the database is in-memory or temporary.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_db_filename", Optional[ImmExternalPointer[c_char]]](db, zDbName)
    else:
        return sqlite()._sqlite3_db_filename(db, zDbName)


def sqlite3_db_readonly(db: ImmPointer[sqlite3_connection, _], zDbName: ImmPointer[c_char, _]) -> c_int:
    """Determine If A Database Is Read-Only.

    This routine returns 1 if the database is read-only, 0 if it is
    read-write, or -1 if the zDbName is not the name of a database on
    connection db.

    Args:
        db: Database connection handle.
        zDbName: Name of the database schema to check.

    Returns:
        1 if read-only, 0 if read-write, -1 if not found.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_db_readonly", c_int](db, zDbName)
    else:
        return sqlite()._sqlite3_db_readonly(db, zDbName)


def sqlite3_txn_state(
    db: ImmPointer[sqlite3_connection, _], zSchema: Optional[ImmPointer[c_char, _]]
) raises FunctionUnavailableError -> c_int:
    """Determine The Transaction State Of A Database.

    This routine returns the current transaction state of schema zSchema
    in database connection db. The return value is one of:
    - SQLITE_TXN_NONE: No transaction is currently active
    - SQLITE_TXN_READ: A read transaction is active
    - SQLITE_TXN_WRITE: A write transaction is active

    Args:
        db: Database connection handle.
        zSchema: Name of the schema to query (NULL for main database).

    Returns:
        The transaction state code.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_txn_state`.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_txn_state", c_int](db, zSchema)
    else:
        guard case .some(func) = sqlite()._sqlite3_txn_state else:
            raise FunctionUnavailableError("sqlite3_txn_state")
        return func(db, zSchema)


def sqlite3_next_stmt(
    pDb: ImmPointer[sqlite3_connection, _], pStmt: Optional[MutPointer[sqlite3_stmt, _]]
) -> Optional[MutExternalPointer[sqlite3_stmt]]:
    """Find The Next Prepared Statement.

    This interface returns a pointer to the next prepared statement after
    pStmt associated with database connection pDb. If pStmt is NULL then
    this interface returns a pointer to the first prepared statement
    associated with the database connection. Returns NULL if there are
    no (more) prepared statements.

    Args:
        pDb: Database connection handle.
        pStmt: Current statement pointer (NULL to get first statement).

    Returns:
        Pointer to next prepared statement, or None if none.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_next_stmt", Optional[MutExternalPointer[sqlite3_stmt]]](pDb, pStmt)
    else:
        return sqlite()._sqlite3_next_stmt(pDb, pStmt)


def sqlite3_db_release_memory(db: MutPointer[sqlite3_connection, _]) -> c_int:
    """Release Memory Used By A Database Connection.

    This routine attempts to free as much heap memory as possible from
    database connection db. This is useful when the application needs to
    reduce memory usage temporarily without closing the database connection.

    Args:
        db: Database connection handle.

    Returns:
        SQLITE_OK on success, or an error code on failure.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_db_release_memory", c_int](db)
    else:
        return sqlite()._sqlite3_db_release_memory(db)


def sqlite3_set_errmsg(
    db: MutPointer[sqlite3_connection, _],
    errcode: c_int,
    zErrMsg: Optional[ImmPointer[c_char, _]],
) raises FunctionUnavailableError -> c_int:
    """Set The Error Code And Message Of A Connection (SQLite 3.51+).

    Args:
        db: Database connection handle.
        errcode: The result code to report.
        zErrMsg: The message, copied by SQLite; NULL for the default message of `errcode`.

    Returns:
        SQLITE_OK, or SQLITE_MISUSE for a bad handle.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_set_errmsg`.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_set_errmsg", c_int](db, errcode, zErrMsg)
    else:
        guard case .some(func) = sqlite()._sqlite3_set_errmsg else:
            raise FunctionUnavailableError("sqlite3_set_errmsg")
        return func(db, errcode, zErrMsg)


def sqlite3_set_clientdata(
    db: MutPointer[sqlite3_connection, _],
    zName: ImmPointer[c_char, _],
    pData: Optional[MutPointer[NoneType, _]],
    xDestructor: Optional[CFunctionPointer[ResultDestructorFn]],
) raises FunctionUnavailableError -> c_int:
    """Attach Client Data To A Connection (SQLite 3.44+).

    Replaces any data stored under `zName`, calling its destructor.

    Args:
        db: Database connection handle.
        zName: The key.
        pData: The data, or NULL to remove the entry.
        xDestructor: Called on `pData` when it's replaced or the connection closes.

    Returns:
        SQLITE_OK, or SQLITE_NOMEM.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_set_clientdata`.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_set_clientdata", c_int](db, zName, pData, xDestructor)
    else:
        guard case .some(func) = sqlite()._sqlite3_set_clientdata else:
            raise FunctionUnavailableError("sqlite3_set_clientdata")
        return func(db, zName, pData, xDestructor)


def sqlite3_get_clientdata(
    db: MutPointer[sqlite3_connection, _], zName: ImmPointer[c_char, _]
) raises FunctionUnavailableError -> Optional[MutExternalPointer[NoneType]]:
    """Retrieve Client Data From A Connection (SQLite 3.44+).

    Args:
        db: Database connection handle.
        zName: The key.

    Returns:
        The data stored under `zName`, or NULL.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_get_clientdata`.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_get_clientdata", Optional[MutExternalPointer[NoneType]]](db, zName)
    else:
        guard case .some(func) = sqlite()._sqlite3_get_clientdata else:
            raise FunctionUnavailableError("sqlite3_get_clientdata")
        return func(db, zName)


def sqlite3_db_cacheflush(db: MutPointer[sqlite3_connection, _]) raises FunctionUnavailableError -> c_int:
    """Flush Cached Database Pages.

    This routine attempts to flush any dirty pages in the database cache
    to disk. This is similar to what happens during a checkpoint, but
    it does not truncate or reset the write-ahead log. This routine is
    useful for ensuring data is written to disk before doing operations
    that require a consistent on-disk state.

    Args:
        db: Database connection handle.

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_db_cacheflush`.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_db_cacheflush", c_int](db)
    else:
        guard case .some(func) = sqlite()._sqlite3_db_cacheflush else:
            raise FunctionUnavailableError("sqlite3_db_cacheflush")
        return func(db)
