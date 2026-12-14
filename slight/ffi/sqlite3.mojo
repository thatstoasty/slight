from slight.ffi.api import sqlite
from slight.ffi.types import (
    SQLITE_CONFIG_LOG,
    AggFinalCallback,
    AggStepCallback,
    AuthCallbackFn,
    BusyHandlerCallbackFn,
    CancelExtensionCallbackFn,
    ChangeSetConflictCallbackFn,
    CollationCompareCallbackFn,
    CollationNeededCallbackFn,
    CommitHookCallbackFn,
    ExtensionEntrypointCallbackFn,
    ImmExternalPointer,
    LogCallbackFn,
    MemoryAlarmCallbackFn,
    MutExternalPointer,
    PreupdateHookCallbackFn,
    ProfileCallbackFn,
    QueryProgressCallbackFn,
    ResultDestructorFn,
    RollbackHookCallbackFn,
    ScalarFnCallback,
    SessionTableFilterCallbackFn,
    TraceCallbackFn,
    TraceV2CallbackFn,
    UnlockNotifyCallbackFn,
    UpdateHookCallbackFn,
    WALHookCallbackFn,
    WindowInverseCallback,
    WindowValueCallback,
    sqlite3_backup,
    sqlite3_blob,
    sqlite3_changegroup,
    sqlite3_changeset_iter,
    sqlite3_connection,
    sqlite3_context,
    sqlite3_file,
    sqlite3_index_info,
    sqlite3_module,
    sqlite3_session,
    sqlite3_snapshot,
    sqlite3_stmt,
    sqlite3_value,
)
from std import os
from std.ffi import CompilationTarget, c_char, c_int, c_uchar, c_uint
from std.memory import ImmOpaquePointer, MutOpaquePointer


# Typed NULL constants for optional C pointer arguments.
#
# `get_function[RetType]` infers each parameter's ABI from the argument passed at
# the call site, so a bare `None` literal is `NoneType` and does NOT lower to a
# null pointer — it silently corrupts the call. Always pass one of these instead
# of `None` for a nullable pointer slot.
comptime _NULL_C_STRING = Optional[ImmExternalPointer[c_char]](None)
"""NULL `const char *`."""
comptime _NULL_PTR = Optional[MutExternalPointer[NoneType]](None)
"""NULL `void *`. Also used for null function-pointer slots, which are
ABI-identical to a nullable `void *`."""
comptime _VARIADIC_ARGS_ON_STACK = CompilationTarget.is_apple_silicon()
"""Whether C passes variadic arguments on the stack instead of in registers.

`_DLCallable` can only make fixed-argument calls. On Linux (x86-64 and AArch64)
a variadic argument goes in the same register a fixed one in its position would,
so calling a variadic C function as if it took that many fixed arguments works.
Apple's ARM64 ABI instead passes every variadic argument on the stack. A call
there fills the eight argument registers (x0-x7) first, the fixed arguments then
`_VARIADIC_PAD` values, so the arguments after them land on the stack where
the callee looks for them.
"""
comptime _VARIADIC_PAD: Int64 = 0
"""Filler for an argument register the callee never reads (see `_VARIADIC_ARGS_ON_STACK`)."""


@fieldwise_init
struct FunctionUnavailableError(Copyable, Writable):
    """An optional SQLite C API function is missing from the loaded libsqlite3.

    Functions that are deprecated, depend on compile-time options, or are newer than the loaded
    SQLite version may be left out of the library. Use `sqlite3.sqlite3_has_function(name)` to
    check before using a feature that needs one.
    """

    var name: StaticString
    """The C function name, e.g. `"sqlite3_load_extension"`."""

    def write_to(self, mut writer: Some[Writer]):
        """Writes a description of the error.

        Args:
            writer: The writer to write to.
        """
        writer.write(
            self.name,
            " is not available in the loaded libsqlite3: it was left out by the library's compile-time options",
            " or is newer than its SQLite version.",
        )


def sqlite3_has_function(name: String) -> Bool:
    """Returns whether the loaded SQLite library provides the given C API function.

    Core functions are always present: the library fails to load without them. Functions that
    are deprecated, depend on compile-time options (such as `sqlite3_load_extension` or
    `sqlite3_unlock_notify`), or were added in recent SQLite versions may be missing. Using a
    feature whose function is missing raises `FunctionUnavailableError`.

    Optional functions are looked up once when the library loads, so checking one is a field
    read rather than a symbol lookup.

    Args:
        name: The C function name, e.g. `"sqlite3_load_extension"`.

    Returns:
        True if the loaded library exports the function.
    """
    return sqlite().has_symbol(name)


def sqlite3_libversion() -> ImmExternalPointer[c_char]:
    """Get the SQLite library version string.

    Returns a pointer to a string containing the version of the SQLite
    library that is running. This corresponds to the SQLITE_VERSION
    string.

    Returns:
        Pointer to a null-terminated string containing the SQLite version.
    """
    return sqlite()._sqlite3_libversion()


def sqlite3_sourceid() -> ImmExternalPointer[c_char]:
    """Get the SQLite source ID.

    Returns a pointer to a string containing the date and time of
    the check-in (UTC) and a SHA1 hash of the entire source tree.

    Returns:
        Pointer to a string containing the SQLite source identifier.
    """
    return sqlite()._sqlite3_sourceid()


def sqlite3_libversion_number() -> c_int:
    """Get the SQLite library version number.

    Returns an integer equal to SQLITE_VERSION_NUMBER. The version
    number is in the format (X*1000000 + Y*1000 + Z) where X, Y, and Z
    are the major, minor, and release numbers respectively.

    Returns:
        The SQLite library version as an integer.
    """
    return sqlite()._sqlite3_libversion_number()


def sqlite3_threadsafe() -> c_int:
    """Test if the library is threadsafe.

    Returns zero if and only if SQLite was compiled with mutexing code
    omitted due to the SQLITE_THREADSAFE compile-time option being set to 0.

    Returns:
        Non-zero if SQLite is threadsafe, 0 if not threadsafe.
    """
    return sqlite()._sqlite3_threadsafe()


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
    """
    return sqlite()._sqlite3_close(connection)


def sqlite3_config(op: c_int) -> c_int:
    """Configure The SQLite Library.

    The sqlite3_config() interface is used to make global configuration
    changes to SQLite in order to tune SQLite to the specific needs of
    the application. The default configuration is recommended for most
    applications, but advanced applications may wish to fine-tune SQLite.

    The sqlite3_config() interface is not threadsafe. The application
    must ensure that no other SQLite interfaces are invoked by other
    threads while sqlite3_config() is running. Furthermore, sqlite3_config()
    may only be invoked prior to library initialization using
    sqlite3_initialize() or after shutdown by sqlite3_shutdown().

    Args:
        op: Configuration option to set (e.g., SQLITE_CONFIG_SINGLETHREAD).

    Returns:
        SQLITE_OK on success, or an error code on failure.
    """
    return sqlite()._sqlite3_config(op)


def sqlite3_config_log(xLog: Optional[LogCallbackFn], pArg: Optional[MutPointer[NoneType, _]]) -> c_int:
    """Set The Error Log Callback.

    Calls `sqlite3_config(SQLITE_CONFIG_LOG, xLog, pArg)`, passing both as
    variadic arguments. SQLite calls `xLog(pArg, iErrCode, zMsg)` for each
    message written to the error log; a `None` callback turns logging off.

    Unlike most `sqlite3_config()` options, SQLite 3.42 and later accept it
    at any time; older versions only before SQLite is initialized (before
    the first connection opens) or after shutdown. No other thread may be
    using SQLite while it runs.

    Args:
        xLog: The callback, or `None` to stop logging.
        pArg: The pointer passed to `xLog` as its first argument. Ignored when `xLog` is `None`.

    Returns:
        SQLITE_OK on success, or SQLITE_MISUSE if this SQLite only accepts it before initialization.
    """
    comptime if _VARIADIC_ARGS_ON_STACK:
        if xLog and pArg:
            return sqlite()._sqlite3_config(
                SQLITE_CONFIG_LOG,
                _VARIADIC_PAD,
                _VARIADIC_PAD,
                _VARIADIC_PAD,
                _VARIADIC_PAD,
                _VARIADIC_PAD,
                _VARIADIC_PAD,
                _VARIADIC_PAD,
                xLog.value(),
                pArg.value(),
            )
        # A NULL callback, so SQLite stops logging.
        return sqlite()._sqlite3_config(
            SQLITE_CONFIG_LOG,
            _VARIADIC_PAD,
            _VARIADIC_PAD,
            _VARIADIC_PAD,
            _VARIADIC_PAD,
            _VARIADIC_PAD,
            _VARIADIC_PAD,
            _VARIADIC_PAD,
            _VARIADIC_PAD,
            _VARIADIC_PAD,
        )
    else:
        if xLog and pArg:
            return sqlite()._sqlite3_config(SQLITE_CONFIG_LOG, xLog.value(), pArg.value())
        return sqlite()._sqlite3_config(SQLITE_CONFIG_LOG, _VARIADIC_PAD, _VARIADIC_PAD)


def sqlite3_db_config(db: MutPointer[sqlite3_connection, _], op: c_int) -> c_int:
    """Configure Database Connection Options.

    The sqlite3_db_config() interface is used to make configuration
    changes to a database connection. The interface is similar to
    sqlite3_config() except that the changes apply to a single database
    connection specified in the first argument.

    The sqlite3_db_config() interface should only be used immediately
    after creating the database connection using sqlite3_open() or its
    variants, and before the database connection is used to prepare
    and execute SQL statements.

    Args:
        db: Database connection handle.
        op: Configuration option to set (e.g., SQLITE_DBCONFIG_ENABLE_FKEY).

    Returns:
        SQLITE_OK on success, or an error code on failure.
    """
    return sqlite()._sqlite3_db_config(db, op)


def sqlite3_db_config_int(
    db: MutPointer[sqlite3_connection, _],
    op: c_int,
    value: c_int,
    result: MutPointer[c_int, _],
) -> c_int:
    """Calls `sqlite3_db_config(db, op, value, result)` for an option taking `int, int*`.

    Those are the on/off options such as `SQLITE_DBCONFIG_ENABLE_FKEY`, plus
    `SQLITE_DBCONFIG_FP_DIGITS`. The two trailing arguments are variadic.

    Args:
        db: Database connection handle.
        op: The `SQLITE_DBCONFIG_*` option.
        value: The new value; negative leaves the option unchanged (a query).
        result: Receives the option's value after the call.

    Returns:
        SQLITE_OK on success, or an error code (e.g. SQLITE_ERROR for an unknown option).
    """
    comptime if _VARIADIC_ARGS_ON_STACK:
        return sqlite()._sqlite3_db_config(
            db,
            op,
            _VARIADIC_PAD,
            _VARIADIC_PAD,
            _VARIADIC_PAD,
            _VARIADIC_PAD,
            _VARIADIC_PAD,
            _VARIADIC_PAD,
            Int64(value),
            result,
        )
    else:
        return sqlite()._sqlite3_db_config(db, op, value, result)


def sqlite3_extended_result_codes(db: MutPointer[sqlite3_connection, _], onoff: c_int) -> c_int:
    """Enable Or Disable Extended Result Codes.

    The sqlite3_extended_result_codes() routine enables or disables the
    extended result codes feature of SQLite. The extended result codes
    are disabled by default for historical compatibility reasons.

    When extended result codes are enabled, SQLite will return more
    specific error codes that provide additional information about
    the nature of an error. For example, instead of just returning
    SQLITE_IOERR, SQLite might return SQLITE_IOERR_READ, SQLITE_IOERR_WRITE,
    SQLITE_IOERR_FSYNC, etc.

    Args:
        db: Database connection handle.
        onoff: Enable extended codes if non-zero, disable if zero.

    Returns:
        SQLITE_OK on success, or an error code on failure.
    """
    return sqlite()._sqlite3_extended_result_codes(db, onoff)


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
    guard case .some(func) = sqlite()._sqlite3_is_interrupted else:
        raise FunctionUnavailableError("sqlite3_is_interrupted")
    return func(db)


def sqlite3_busy_handler(
    db: MutPointer[sqlite3_connection, _],
    callback: BusyHandlerCallbackFn,
    arg: MutOpaquePointer[_],
) -> c_int:
    """Register A Callback To Handle SQLITE_BUSY Errors.

    This routine sets a callback function that might be invoked with the
    user data pointer, any time a table in a database is busy. The callback
    function can sleep, or take other action, to wait for the table to become
    available. If the busy callback returns 0, then no additional attempts
    are made to access the database and SQLITE_BUSY is returned.

    Args:
        db: Database connection handle.
        callback: Function to call when a table is busy.
        arg: User data pointer passed to callback.

    Returns:
        SQLITE_OK on success, or an error code on failure.
    """
    return sqlite()._sqlite3_busy_handler(db, callback, arg)


def sqlite3_busy_timeout(db: MutPointer[sqlite3_connection, _], ms: c_int) -> c_int:
    """Set A Busy Timeout.

    This routine sets a busy handler that sleeps for a specified amount of
    time when a table is locked. The handler will sleep multiple times until
    at least "ms" milliseconds of sleeping have accumulated. After at least
    "ms" milliseconds of sleeping, the handler returns 0 which causes
    sqlite3_step() to return SQLITE_BUSY.

    Calling this routine with an argument less than or equal to zero turns
    off all busy handlers.

    Args:
        db: Database connection handle.
        ms: Maximum time to wait in milliseconds.

    Returns:
        SQLITE_OK on success, or an error code on failure.
    """
    return sqlite()._sqlite3_busy_timeout(db, ms)


def sqlite3_malloc64(size: UInt64) -> Optional[MutExternalPointer[NoneType]]:
    """Memory Allocation Subsystem - 64-bit.

    This routine is like `sqlite3_malloc` except that it allocates memory
    with a 64-bit size argument. This routine is intended for use with
    large allocations that may exceed the 32-bit limit.

    Args:
        size: Number of bytes to allocate.

    Returns:
        Pointer to allocated memory, or None if allocation fails.
    """
    return sqlite()._sqlite3_malloc64(size)


def sqlite3_free(ptr: MutExternalPointer[NoneType]):
    """Memory Deallocation.

    This routine releases memory previously returned by `sqlite3_malloc`,
    `sqlite3_malloc64`, `sqlite3_realloc`, or `sqlite3_realloc64`.
    Passing a NULL pointer to `sqlite3_free` is a harmless no-op.

    Args:
        ptr: Pointer to memory to free.
    """
    sqlite()._sqlite3_free(ptr)


def sqlite3_msize(ptr: MutExternalPointer[NoneType]) -> UInt64:
    """Memory Size Of Allocation.

    This routine returns the number of bytes of memory that were allocated
    by `sqlite3_malloc`, `sqlite3_malloc64`, `sqlite3_realloc`, or
    `sqlite3_realloc64`. The size returned is always at least as large
    as the requested size but may be larger.

    Args:
        ptr: Pointer to allocated memory.

    Returns:
        Size of the allocation in bytes.
    """
    return sqlite()._sqlite3_msize(ptr)


def sqlite3_set_authorizer[
    origin: MutOrigin,
    //,
    auth_callback: AuthCallbackFn,
](
    db: MutPointer[sqlite3_connection, _], pUserData: Optional[MutOpaquePointer[origin]]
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
    guard case .some(func) = sqlite()._sqlite3_set_authorizer else:
        raise FunctionUnavailableError("sqlite3_set_authorizer")
    return func(db, _NULL_PTR, _NULL_PTR)


def sqlite3_trace(
    db: MutPointer[sqlite3_connection, _],
    xTrace: TraceCallbackFn,
    pArg: MutOpaquePointer[_],
) raises FunctionUnavailableError -> Optional[MutExternalPointer[NoneType]]:
    """Deprecated SQL Trace Hook.

    This routine registers a callback function that is invoked at various
    times when an SQL statement is being run by `sqlite3_step`. The callback
    is passed a UTF-8 rendering of the SQL statement text as the statement
    first begins executing. This interface is deprecated; use `sqlite3_trace_v2`
    instead.

    Args:
        db: Database connection handle.
        xTrace: Trace callback function.
        pArg: User data pointer passed to callback.

    Returns:
        Previously registered user data pointer.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_trace`.
    """
    guard case .some(func) = sqlite()._sqlite3_trace else:
        raise FunctionUnavailableError("sqlite3_trace")
    return func(db, xTrace, pArg)


def sqlite3_profile(
    db: MutPointer[sqlite3_connection, _],
    xProfile: ProfileCallbackFn,
    pArg: MutOpaquePointer[_],
) raises FunctionUnavailableError -> Optional[MutExternalPointer[NoneType]]:
    """Deprecated SQL Profile Hook.

    This routine registers a callback function that is invoked as each SQL
    statement finishes. The profile callback contains the original SQL text
    and an estimate of wall-clock time of how long that statement took to run.
    This interface is deprecated; use sqlite3_trace_v2() instead.

    Args:
        db: Database connection handle.
        xProfile: Profile callback function.
        pArg: User data pointer passed to callback.

    Returns:
        Previously registered user data pointer.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_profile`.
    """
    guard case .some(func) = sqlite()._sqlite3_profile else:
        raise FunctionUnavailableError("sqlite3_profile")
    return func(db, xProfile, pArg)


def sqlite3_trace_v2(
    db: MutPointer[sqlite3_connection, _],
    uMask: c_uint,
    xCallback: TraceV2CallbackFn,
    pCtx: Optional[MutPointer[NoneType, _]],
) -> c_int:
    """SQL Trace Event Callbacks.

    This interface registers a callback function that is invoked to provide
    tracing and/or profiling information about the execution of SQL statements.
    The callback can be selectively enabled for different trace event types
    using the uMask parameter. This is the preferred interface for tracing
    and profiling, superseding sqlite3_trace() and sqlite3_profile().

    Args:
        db: Database connection handle.
        uMask: Bitmask of trace event types to monitor.
        xCallback: Trace callback function.
        pCtx: User data pointer passed to callback.

    Returns:
        SQLITE_OK on success, or an error code on failure.
    """
    return sqlite()._sqlite3_trace_v2(db, uMask, xCallback, pCtx)


def sqlite3_progress_handler(
    db: MutPointer[sqlite3_connection, _],
    nOps: c_int,
    xProgress: QueryProgressCallbackFn,
    pArg: MutOpaquePointer[_],
) raises FunctionUnavailableError:
    """Query Progress Callbacks.

    This routine registers a callback function that is invoked periodically
    during long running calls to sqlite3_step() for a statement on the
    database connection identified by the first argument. The progress
    callback is invoked once for every N virtual machine opcodes, where N
    is the second argument to this function. If the progress callback returns
    non-zero, the operation is interrupted.

    Args:
        db: Database connection handle.
        nOps: Invoke callback after this many virtual machine operations.
        xProgress: Progress callback function.
        pArg: User data pointer passed to callback.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_progress_handler`.
    """
    guard case .some(func) = sqlite()._sqlite3_progress_handler else:
        raise FunctionUnavailableError("sqlite3_progress_handler")
    func(db, nOps, xProgress, pArg)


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
    return sqlite()._sqlite3_open_v2(
        filename,
        ppDb,
        flags,
        zVfs,
    )


def sqlite3_errcode(db: ImmPointer[sqlite3_connection, _]) -> c_int:
    """Retrieve the most recent error code for a database connection.

    This function returns the numeric result code or extended result code
    for the most recent failed SQLite call associated with a database connection.
    If a prior API call failed but the most recent API call succeeded, this
    function returns SQLITE_OK.

    Args:
        db: Database connection handle.

    Returns:
        Most recent error code (SQLITE_OK if no error).
    """
    return sqlite()._sqlite3_errcode(db)


def sqlite3_extended_errcode(db: ImmPointer[sqlite3_connection, _]) -> c_int:
    """Retrieve the most recent extended error code for a database connection.

    This function returns the extended result code for the most recent
    failed SQLite call associated with a database connection. Extended
    result codes provide additional information about error conditions
    beyond the basic result codes.

    Args:
        db: Database connection handle.

    Returns:
        Most recent extended error code.
    """
    return sqlite()._sqlite3_extended_errcode(db)


def sqlite3_errmsg(db: ImmPointer[sqlite3_connection, _]) -> Optional[ImmExternalPointer[c_char]]:
    """Retrieve the English-language error message for the most recent error.

    This function returns a pointer to a UTF-8 encoded error message
    describing the most recent failed SQLite call associated with a
    database connection. The error string persists until the next
    SQLite call, at which point it may be overwritten.

    Args:
        db: Database connection handle.

    Returns:
        Pointer to UTF-8 encoded error message string.
    """
    return sqlite()._sqlite3_errmsg(db)


def sqlite3_errstr(e: c_int) -> Optional[ImmExternalPointer[c_char]]:
    """Retrieve the English-language text for a result code.

    This function returns a pointer to a UTF-8 encoded string that
    describes the result code value passed in the argument. Unlike
    sqlite3_errmsg(), this function returns a generic description
    of the error code rather than information about a specific error
    that occurred in a database connection.

    Args:
        e: Result code value.

    Returns:
        Pointer to UTF-8 encoded descriptive text for the result code.
    """
    return sqlite()._sqlite3_errstr(e)


def sqlite3_error_offset(db: MutPointer[sqlite3_connection, _]) raises FunctionUnavailableError -> c_int:
    """Get byte offset of SQL error.

    This function returns the byte offset into the SQL text of the most
    recent SQL statement that resulted in an error. The byte offset is
    measured from the beginning of the SQL statement and is zero-based.
    If there is no error, or if the error is not associated with a
    particular offset in the SQL text, this function returns -1.

    Args:
        db: Database connection handle.

    Returns:
        Byte offset of error in SQL text, or -1 if not applicable.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_error_offset`.
    """
    guard case .some(func) = sqlite()._sqlite3_error_offset else:
        raise FunctionUnavailableError("sqlite3_error_offset")
    return func(db)


def sqlite3_limit(db: ImmPointer[sqlite3_connection, _], id: c_int, newVal: c_int) -> c_int:
    """Set or retrieve run-time limits on database connection.

    This function allows applications to impose limits on various
    operations that can consume significant memory, time, or other
    resources. It can both set new limits and query current limits.

    Common limit categories include:
    - SQLITE_LIMIT_LENGTH: maximum length of strings or BLOB
    - SQLITE_LIMIT_SQL_LENGTH: maximum length of SQL statements
    - SQLITE_LIMIT_COLUMN: maximum number of columns in a table
    - SQLITE_LIMIT_EXPR_DEPTH: maximum depth of expression tree
    - SQLITE_LIMIT_COMPOUND_SELECT: maximum terms in compound SELECT
    - SQLITE_LIMIT_VDBE_OP: maximum number of VDBE opcodes
    - SQLITE_LIMIT_FUNCTION_ARG: maximum number of function arguments
    - SQLITE_LIMIT_ATTACHED: maximum number of attached databases
    - SQLITE_LIMIT_LIKE_PATTERN_LENGTH: maximum length of LIKE pattern
    - SQLITE_LIMIT_VARIABLE_NUMBER: maximum parameter index
    - SQLITE_LIMIT_TRIGGER_DEPTH: maximum trigger recursion depth
    - SQLITE_LIMIT_WORKER_THREADS: maximum number of worker threads

    Args:
        db: Database connection handle.
        id: Limit category identifier.
        newVal: New limit value (-1 to query current value without changing).

    Returns:
        Previous limit value.
    """
    return sqlite()._sqlite3_limit(db, id, newVal)


def sqlite3_prepare_v2[
    tail_origin1: ImmOrigin,
    //,
](
    db: MutPointer[sqlite3_connection, _],
    zSql: ImmPointer[c_char, _],
    nByte: c_int,
    ppStmt: MutPointer[Optional[MutPointer[sqlite3_stmt, _]], _],
    pzTail: MutPointer[ImmPointer[c_char, tail_origin1], _],
) -> c_int:
    """Compile an SQL statement into a prepared statement object (Version 2).

    This function compiles SQL text into a prepared statement object that
    can be executed using sqlite3_step() and other prepared statement APIs.
    This is the recommended version for most applications, as it provides
    better error handling and performance compared to the original
    sqlite3_prepare() function.

    Args:
        db: Database connection handle.
        zSql: UTF-8 encoded SQL statement text.
        nByte: Maximum length of zSql in bytes (or -1 for None-terminated).
        ppStmt: OUT: Compiled prepared statement object.
        pzTail: OUT: Pointer to unused portion of zSql (or None).

    Returns:
        SQLITE_OK on success, or an error code on failure.
    """
    return sqlite()._sqlite3_prepare_v2(db, zSql, nByte, ppStmt, pzTail)


def sqlite3_prepare_v3(
    db: MutPointer[sqlite3_connection, _],
    zSql: ImmPointer[c_char, _],
    nByte: c_int,
    prepFlags: c_uint,
    ppStmt: MutPointer[Optional[MutPointer[sqlite3_stmt, _]], _],
    pzTail: MutPointer[ImmPointer[c_char, _], _],
) -> c_int:
    """Compile an SQL statement into a prepared statement object (Version 3).

    This function is similar to sqlite3_prepare_v2() but adds a prepFlags
    parameter that provides additional control over the prepared statement.
    Flags can be used to enable or disable certain optimizations or behaviors.

    Common flags include:
    - SQLITE_PREPARE_PERSISTENT: Prepared statement is likely to be retained
        for a long time and should be optimized accordingly.
    - SQLITE_PREPARE_NORMALIZE: Return normalized SQL text.
    - SQLITE_PREPARE_NO_VTAB: Do not invoke virtual table xConnect methods.

    Args:
        db: Database connection handle.
        zSql: UTF-8 encoded SQL statement text.
        nByte: Maximum length of zSql in bytes (or -1 for None-terminated).
        prepFlags: Flags controlling statement preparation.
        ppStmt: OUT: Compiled prepared statement object.
        pzTail: OUT: Pointer to unused portion of zSql (or None).

    Returns:
        SQLITE_OK on success, or an error code on failure.
    """
    return sqlite()._sqlite3_prepare_v3(db, zSql, nByte, prepFlags, ppStmt, pzTail)


def sqlite3_sql(pStmt: ImmPointer[sqlite3_stmt, _]) -> Optional[ImmExternalPointer[c_char]]:
    """Retrieve the SQL text of a prepared statement.

    Returns a pointer to a copy of the UTF-8 SQL text used to create the
    prepared statement if that statement was compiled using sqlite3_prepare_v2()
    or its variants.

    Args:
        pStmt: Pointer to the prepared statement.

    Returns:
        Pointer to the SQL text used to create the statement.
    """
    return sqlite()._sqlite3_sql(pStmt)


def sqlite3_expanded_sql(pStmt: ImmPointer[sqlite3_stmt, _]) -> Optional[MutExternalPointer[c_char]]:
    """Retrieve SQL with bound parameters expanded.

    Returns a pointer to a UTF-8 string containing the SQL text of the
    prepared statement with bound parameters expanded inline. This is useful
    for debugging and logging purposes.

    Args:
        pStmt: Pointer to the prepared statement.

    Returns:
        Pointer to the expanded SQL text, or None if out of memory.
    """
    return sqlite()._sqlite3_expanded_sql(pStmt)


def sqlite3_stmt_readonly(pStmt: ImmPointer[sqlite3_stmt, _]) -> c_int:
    """Determine if a prepared statement is read-only.

    Returns true (non-zero) if and only if the prepared statement makes
    no direct changes to the content of the database file. Note that
    application-defined SQL functions or virtual tables might change
    the database indirectly as a side effect.

    Args:
        pStmt: Pointer to the prepared statement.

    Returns:
        Non-zero if the statement is read-only, zero if it writes.
    """
    return sqlite()._sqlite3_stmt_readonly(pStmt)


def sqlite3_stmt_isexplain(pStmt: ImmPointer[sqlite3_stmt, _]) raises FunctionUnavailableError -> c_int:
    """Query The EXPLAIN Setting For A Prepared Statement.

    This routine returns 0 if the prepared statement is a normal statement,
    1 if it is an EXPLAIN statement, or 2 if it is an EXPLAIN QUERY PLAN
    statement. This information can be useful for logging and debugging purposes.

    Args:
        pStmt: Pointer to the prepared statement.

    Returns:
        0 for normal statement, 1 for EXPLAIN, 2 for EXPLAIN QUERY PLAN.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_stmt_isexplain`.
    """
    guard case .some(func) = sqlite()._sqlite3_stmt_isexplain else:
        raise FunctionUnavailableError("sqlite3_stmt_isexplain")
    return func(pStmt)


def sqlite3_stmt_busy(pStmt: Optional[MutPointer[sqlite3_stmt, _]]) -> c_int:
    """Determine If A Prepared Statement Has Been Reset.

    This interface returns true (non-zero) if the prepared statement has
    been stepped at least once using sqlite3_step() but has neither run
    to completion (returned SQLITE_DONE from sqlite3_step()) nor been
    reset using sqlite3_reset(). Returns false (zero) otherwise.

    Args:
        pStmt: Pointer to the prepared statement.

    Returns:
        Non-zero if the statement is busy, zero otherwise.
    """
    return sqlite()._sqlite3_stmt_busy(pStmt)


def sqlite3_bind_blob64(
    pStmt: MutPointer[sqlite3_stmt, _],
    idx: c_int,
    value: ImmOpaquePointer[_],
    n: UInt64,
    destructor_callback: ResultDestructorFn,
) -> c_int:
    """Binding Values To Prepared Statements - BLOB (64-bit).

    This routine binds a BLOB value to a parameter in a prepared statement.
    The BLOB size is specified as a 64-bit value, allowing for very large
    BLOBs. The destructor_callback callback is invoked to dispose of the BLOB after
    SQLite is done with it.

    Args:
        pStmt: Prepared statement.
        idx: Index of the parameter (1-based).
        value: Pointer to BLOB data.
        n: Size of BLOB in bytes (64-bit).
        destructor_callback: Function to call when SQLite is done with the BLOB.

    Returns:
        SQLITE_OK on success, or an error code on failure.
    """
    return sqlite()._sqlite3_bind_blob64(pStmt, idx, value, n, destructor_callback)


def sqlite3_bind_double(pStmt: MutPointer[sqlite3_stmt, _], idx: c_int, value: Float64) -> c_int:
    """Binding Values To Prepared Statements - REAL.

    This routine binds a floating point value to a parameter in a prepared statement.
    The parameter is identified by its index (1-based).

    Args:
        pStmt: Prepared statement.
        idx: Index of the parameter (1-based).
        value: The floating point value to bind.

    Returns:
        SQLITE_OK on success, or an error code on failure.
    """
    return sqlite()._sqlite3_bind_double(pStmt, idx, value)


def sqlite3_bind_int64(pStmt: MutPointer[sqlite3_stmt, _], idx: c_int, value: Int64) -> c_int:
    """Binding Values To Prepared Statements - INTEGER (64-bit).

    This routine binds a 64-bit signed integer value to a parameter in a
    prepared statement. The parameter is identified by its index (1-based).

    Args:
        pStmt: Prepared statement.
        idx: Index of the parameter (1-based).
        value: The 64-bit integer value to bind.

    Returns:
        SQLITE_OK on success, or an error code on failure.
    """
    return sqlite()._sqlite3_bind_int64(pStmt, idx, value)


def sqlite3_bind_null(pStmt: MutPointer[sqlite3_stmt, _], idx: c_int) -> c_int:
    """Binding Values To Prepared Statements - NULL.

    This routine binds a NULL value to a parameter in a prepared statement.
    The parameter is identified by its index (1-based).

    Args:
        pStmt: Prepared statement.
        idx: Index of the parameter (1-based).

    Returns:
        SQLITE_OK on success, or an error code on failure.
    """
    return sqlite()._sqlite3_bind_null(pStmt, idx)


def sqlite3_bind_text64(
    pStmt: MutPointer[sqlite3_stmt, _],
    idx: c_int,
    value: ImmPointer[c_char, _],
    n: UInt64,
    encoding: c_uchar,
    destructor_callback: ResultDestructorFn,
) -> c_int:
    """Binding Values To Prepared Statements - TEXT (64-bit).

    This routine binds a text value to a parameter in a prepared statement.
    The text size is specified as a 64-bit value, allowing for very large
    text strings. The encoding parameter specifies the text encoding (UTF-8
    or UTF-16). The destructor_callback callback is invoked to dispose of the text
    after SQLite is done with it.

    Args:
        pStmt: Prepared statement.
        idx: Index of the parameter (1-based).
        value: Pointer to text data.
        n: Length of text in bytes (64-bit).
        encoding: Text encoding (SQLITE_UTF8 or SQLITE_UTF16).
        destructor_callback: Function to call when SQLite is done with the text.

    Returns:
        SQLITE_OK on success, or an error code on failure.
    """
    return sqlite()._sqlite3_bind_text64(pStmt, idx, value, n, destructor_callback, encoding)


def sqlite3_bind_pointer(
    pStmt: MutPointer[sqlite3_stmt, _],
    idx: c_int,
    value: MutOpaquePointer[_],
    typeStr: ImmPointer[c_char, _],
    destructor_callback: ResultDestructorFn,
) raises FunctionUnavailableError -> c_int:
    """Binding Values To Prepared Statements - Pointer.

    This routine binds a pointer value to a parameter in a prepared statement.
    The pointer is tagged with a type string for type safety. The destructor_callback
    callback is invoked to dispose of the pointer after SQLite is done with it.
    This is useful for passing application-specific data structures through
    SQL functions.

    Args:
        pStmt: Prepared statement.
        idx: Index of the parameter (1-based).
        value: Pointer value to bind.
        typeStr: Type identifier string for type safety.
        destructor_callback: Function to call when SQLite is done with the pointer.

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_bind_pointer`.
    """
    guard case .some(func) = sqlite()._sqlite3_bind_pointer else:
        raise FunctionUnavailableError("sqlite3_bind_pointer")
    return func(
        pStmt,
        idx,
        value,
        typeStr,
        destructor_callback,
    )


def sqlite3_bind_zeroblob(pStmt: MutPointer[sqlite3_stmt, _], idx: c_int, n: c_int) -> c_int:
    """Binding Values To Prepared Statements - Zeroblob.

    This routine binds a BLOB filled with zeros to a parameter in a prepared
    statement. The BLOB can later be opened and written to using the
    incremental BLOB I/O routines. This is more efficient than binding a
    zero-filled BLOB directly.

    Args:
        pStmt: Prepared statement.
        idx: Index of the parameter (1-based).
        n: Size of the zeroblob in bytes.

    Returns:
        SQLITE_OK on success, or an error code on failure.
    """
    return sqlite()._sqlite3_bind_zeroblob(pStmt, idx, n)


def sqlite3_bind_parameter_count(pStmt: ImmPointer[sqlite3_stmt, _]) -> c_int:
    """Return the number of parameters in a prepared statement.

    This function returns the number of SQL parameters in the prepared
    statement. SQL parameters are tokens such as "?" or ":name" or "$var"
    that are used to substitute values at runtime.

    Args:
        pStmt: Pointer to the prepared statement.

    Returns:
        The number of SQL parameters in the prepared statement.
    """
    return sqlite()._sqlite3_bind_parameter_count(pStmt)


def sqlite3_bind_parameter_name(pStmt: MutPointer[sqlite3_stmt, _], idx: c_int) -> Optional[ImmExternalPointer[c_char]]:
    """Name Of A Host Parameter.

    This routine returns a pointer to the name of the N-th SQL parameter
    in the prepared statement. SQL parameters of the form "?NNN" or ":AAA"
    or "@AAA" or "$AAA" have a name which is the string "?NNN" or ":AAA"
    or "@AAA" or "$AAA" respectively. Parameters of the form "?" without
    a following integer have no name and this routine returns None.

    Args:
        pStmt: Pointer to the prepared statement.
        idx: Index of the parameter (1-based).

    Returns:
        Pointer to parameter name, or None if no name or invalid index.
    """
    return sqlite()._sqlite3_bind_parameter_name(pStmt, idx)


def sqlite3_bind_parameter_index(pStmt: ImmPointer[sqlite3_stmt, _], zName: ImmPointer[c_char, _]) -> c_int:
    """Index Of A Parameter With A Given Name.

    This routine returns the index of an SQL parameter given its name.
    The index value returned is suitable for use as the second argument
    to sqlite3_bind_*(). A zero is returned if no matching parameter is found.

    Args:
        pStmt: Pointer to the prepared statement.
        zName: Name of the parameter to find.

    Returns:
        Index of the parameter (1-based), or 0 if not found.
    """
    return sqlite()._sqlite3_bind_parameter_index(pStmt, zName)


def sqlite3_clear_bindings(pStmt: MutPointer[sqlite3_stmt, _]) -> c_int:
    """Reset All Bindings On A Prepared Statement.

    Contrary to the intuition of many, sqlite3_reset() does not reset
    the bindings on a prepared statement. This routine resets all
    parameters to NULL.

    Args:
        pStmt: Prepared statement.

    Returns:
        SQLITE_OK on success, or an error code on failure.
    """
    return sqlite()._sqlite3_clear_bindings(pStmt)


def sqlite3_column_count(pStmt: ImmPointer[sqlite3_stmt, _]) -> c_int:
    """Return the number of columns in a result set.

    This function returns the number of columns in the result set returned
    by the prepared statement. This value does not change from one execution
    of the prepared statement to the next.

    Args:
        pStmt: Pointer to the prepared statement.

    Returns:
        The number of columns in the result set.
    """
    return sqlite()._sqlite3_column_count(pStmt)


def sqlite3_column_name(pStmt: ImmPointer[sqlite3_stmt, _], N: c_int) -> Optional[ImmExternalPointer[c_char]]:
    """Column Names In A Result Set.

    This routine returns the name assigned to a particular column in the
    result set of a SELECT statement. The name of a column is either the
    value assigned by the "AS" clause, or the name of the column in the
    table if no AS clause is used.

    Args:
        pStmt: Pointer to the prepared statement.
        N: Index of the column (0-based).

    Returns:
        Pointer to the column name.
    """
    return sqlite()._sqlite3_column_name(pStmt, N)


def sqlite3_column_database_name(
    pStmt: Optional[MutPointer[sqlite3_stmt, _]], idx: c_int
) raises FunctionUnavailableError -> Optional[ImmExternalPointer[c_char]]:
    """Source Of Data In A Query Result.

    This routine returns the name of the database that is the origin of a
    particular result column in a SELECT statement. This routine requires
    that SQLite be compiled with the SQLITE_ENABLE_COLUMN_METADATA
    preprocessor symbol.

    Args:
        pStmt: Pointer to the prepared statement.
        idx: Index of the column (0-based).

    Returns:
        Pointer to the database name.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_column_database_name`.
    """
    guard case .some(func) = sqlite()._sqlite3_column_database_name else:
        raise FunctionUnavailableError("sqlite3_column_database_name")
    return func(pStmt, idx)


def sqlite3_column_table_name(
    pStmt: Optional[MutPointer[sqlite3_stmt, _]], idx: c_int
) raises FunctionUnavailableError -> Optional[ImmExternalPointer[c_char]]:
    """Source Of Data In A Query Result.

    This routine returns the name of the table that is the origin of a
    particular result column in a SELECT statement. This routine requires
    that SQLite be compiled with the SQLITE_ENABLE_COLUMN_METADATA
    preprocessor symbol.

    If the Nth column returned by the statement is an expression or subquery
    and is not a column value, then the function returns None.

    Args:
        pStmt: Pointer to the prepared statement.
        idx: Index of the column (0-based).

    Returns:
        Pointer to the table name or None if the column is an expression or subquery.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_column_table_name`.
    """
    guard case .some(func) = sqlite()._sqlite3_column_table_name else:
        raise FunctionUnavailableError("sqlite3_column_table_name")
    return func(pStmt, idx)


def sqlite3_column_origin_name(
    pStmt: Optional[MutPointer[sqlite3_stmt, _]], idx: c_int
) raises FunctionUnavailableError -> Optional[ImmExternalPointer[c_char]]:
    """Source Of Data In A Query Result.

    This routine returns the name of the table column that is the origin
    of a particular result column in a SELECT statement. This routine
    requires that SQLite be compiled with the SQLITE_ENABLE_COLUMN_METADATA
    preprocessor symbol.

    If the Nth column returned by the statement is an expression or subquery
    and is not a column value, then the function returns None.

    Args:
        pStmt: Pointer to the prepared statement.
        idx: Index of the column (0-based).

    Returns:
        Pointer to the origin column name or None if the column is an expression or subquery.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_column_origin_name`.
    """
    guard case .some(func) = sqlite()._sqlite3_column_origin_name else:
        raise FunctionUnavailableError("sqlite3_column_origin_name")
    return func(pStmt, idx)


def sqlite3_column_decltype(
    pStmt: MutPointer[sqlite3_stmt, _], idx: c_int
) raises FunctionUnavailableError -> Optional[ImmExternalPointer[c_char]]:
    """Declared Datatype Of A Query Result.

    This routine returns the declared datatype of a result column. The
    returned string is UTF-8 encoded and is the datatype declaration as
    it appears in the CREATE TABLE statement. For example, in the database
    schema "CREATE TABLE t1(c1 VARIANT)", the declared type of column c1
    is "VARIANT". If the Nth column of the result set is an expression or subquery,
    then a NULL pointer is returned. The returned string is always UTF-8 encoded.

    Args:
        pStmt: Pointer to the prepared statement.
        idx: Index of the column (0-based).

    Returns:
        Pointer to the declared datatype string, or None if the column is an expression or subquery.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_column_decltype`.
    """
    guard case .some(func) = sqlite()._sqlite3_column_decltype else:
        raise FunctionUnavailableError("sqlite3_column_decltype")
    return func(pStmt, idx)


def sqlite3_step(pStmt: MutPointer[sqlite3_stmt, _]) -> c_int:
    """Execute a prepared statement.

    This function is used to evaluate a prepared statement that has been
    previously prepared with sqlite3_prepare_v2() or one of its variants.

    The statement is executed until a row of data is ready, a call to
    sqlite3_finalize() is made, or an error occurs. When a row is ready,
    this function returns SQLITE_ROW. When the statement has been completely
    executed or an error occurs, it returns SQLITE_DONE or an error code.

    Args:
        pStmt: Pointer to the prepared statement to execute.

    Returns:
        SQLITE_ROW if a row is ready, SQLITE_DONE if execution is complete,
        or an error code if an error occurred.
    """
    return sqlite()._sqlite3_step(pStmt)


def sqlite3_column_blob(pStmt: ImmPointer[sqlite3_stmt, _], iCol: c_int) -> Optional[ImmExternalPointer[NoneType]]:
    """Result Values From A Query - BLOB.

    These routines return information about a single column of the current
    result row of a query. This routine returns the value of the specified
    column as a BLOB (Binary Large OBject).

    Args:
        pStmt: Prepared statement being evaluated.
        iCol: Index of the column (leftmost column is 0).

    Returns:
        Pointer to the BLOB data, or None if the column is NULL.
    """
    return sqlite()._sqlite3_column_blob(pStmt, iCol)


def sqlite3_column_double(pStmt: ImmPointer[sqlite3_stmt, _], iCol: c_int) -> Float64:
    """Result Values From A Query - REAL.

    This routine returns the value of the specified column as a floating
    point number (double precision). If the column contains a NULL value
    or cannot be converted to a floating point number, it returns 0.0.

    Args:
        pStmt: Prepared statement being evaluated.
        iCol: Index of the column (leftmost column is 0).

    Returns:
        The column value as a double precision floating point number.
    """
    return sqlite()._sqlite3_column_double(pStmt, iCol)


def sqlite3_column_int64(pStmt: ImmPointer[sqlite3_stmt, _], iCol: c_int) -> Int64:
    """Result Values From A Query - INTEGER (64-bit).

    This routine returns the value of the specified column as a 64-bit
    signed integer. If the column contains a NULL value or cannot be
    converted to an integer, it returns 0.

    Args:
        pStmt: Prepared statement being evaluated.
        iCol: Index of the column (leftmost column is 0).

    Returns:
        The column value as a 64-bit signed integer.
    """
    return sqlite()._sqlite3_column_int64(pStmt, iCol)


def sqlite3_column_text(pStmt: ImmPointer[sqlite3_stmt, _], iCol: c_int) -> Optional[ImmExternalPointer[c_uchar]]:
    """Retrieve column data as UTF-8 text.

    This function returns the value of the specified column as a UTF-8
    encoded string. The column is specified by its index (0-based) in
    the result set.

    Args:
        pStmt: Pointer to the prepared statement.
        iCol: Index of the column (0-based).

    Returns:
        Pointer to the UTF-8 encoded text value of the column.
    """
    return sqlite()._sqlite3_column_text(pStmt, iCol)


def sqlite3_column_value(
    pStmt: Optional[MutPointer[sqlite3_stmt, _]], iCol: c_int
) -> Optional[MutExternalPointer[sqlite3_value]]:
    """Result Values From A Query - Unprotected sqlite3_value.

    This routine returns the sqlite3_value object for the specified column.
    The returned value is unprotected, meaning it is only valid until the
    next call to sqlite3_step() or sqlite3_reset(). Use sqlite3_value_*()
    functions to extract information from the returned value.

    Args:
        pStmt: Prepared statement being evaluated.
        iCol: Index of the column (leftmost column is 0).

    Returns:
        Pointer to the sqlite3_value object for the column or None if the column is out of range or an OOM error occurs.
    """
    return sqlite()._sqlite3_column_value(pStmt, iCol)


def sqlite3_column_bytes(pStmt: ImmPointer[sqlite3_stmt, _], iCol: c_int) -> c_int:
    """Size Of A BLOB Or TEXT Result In Bytes.

    This routine returns the number of bytes in a BLOB or TEXT result.
    For BLOBs, this is the exact size. For TEXT, this is the number of
    bytes in the UTF-8 encoding. This routine must be called after
    sqlite3_column_blob() or sqlite3_column_text().

    Args:
        pStmt: Prepared statement being evaluated.
        iCol: Index of the column (leftmost column is 0).

    Returns:
        Number of bytes in the BLOB or TEXT value or 0 if the column is NULL.
    """
    return sqlite()._sqlite3_column_bytes(pStmt, iCol)


def sqlite3_column_type(pStmt: ImmPointer[sqlite3_stmt, _], iCol: c_int) -> c_int:
    """Datatype Code For The Initial Data Type Of A Result Column.

    This routine returns one of SQLITE_INTEGER, SQLITE_FLOAT, SQLITE_TEXT,
    SQLITE_BLOB, or SQLITE_NULL, indicating the datatype of the result
    column. The return value is only meaningful if no automatic type
    conversions have been performed.

    Args:
        pStmt: Prepared statement being evaluated.
        iCol: Index of the column (leftmost column is 0).

    Returns:
        Datatype code (SQLITE_INTEGER, SQLITE_FLOAT, SQLITE_TEXT, SQLITE_BLOB, or SQLITE_NULL).
    """
    return sqlite()._sqlite3_column_type(pStmt, iCol)


def sqlite3_finalize(pStmt: MutPointer[sqlite3_stmt, _]) -> c_int:
    """Finalize a prepared statement.

    This function is used to delete a prepared statement. If the most recent
    evaluation of the statement was successful, then sqlite3_finalize() returns
    SQLITE_OK. If the most recent evaluation failed, then sqlite3_finalize()
    returns the appropriate error code.

    Args:
        pStmt: Pointer to the prepared statement to finalize.

    Returns:
        SQLITE_OK on success, or an error code if the statement failed.
    """
    return sqlite()._sqlite3_finalize(pStmt)


def sqlite3_reset(pStmt: MutPointer[sqlite3_stmt, _]) -> c_int:
    """Reset a prepared statement.

    This function resets a prepared statement back to its initial state,
    ready to be re-executed. Any SQL statement variables that had values
    bound to them using the sqlite3_bind_*() functions retain their values.
    Use sqlite3_clear_bindings() to reset the bindings.

    Args:
        pStmt: Pointer to the prepared statement to reset.

    Returns:
        SQLITE_OK on success, or an error code if an error occurred during
        the most recent evaluation of the statement.
    """
    return sqlite()._sqlite3_reset(pStmt)


def sqlite3_remove_function(
    db: MutPointer[sqlite3_connection, _],
    zFunctionName: ImmPointer[c_char, _],
    nArg: c_int,
) -> c_int:
    """Create Or Redefine SQL Functions.

    This function is used to add SQL functions or aggregates or to redefine
    the behavior of existing SQL functions or aggregates. The function
    registers scalar or aggregate functions with a database connection.

    Args:
        db: Database connection handle.
        zFunctionName: Name of the function to create.
        nArg: Number of arguments the function accepts (-1 for variable).

    Returns:
        SQLITE_OK on success, or an error code on failure.
    """
    var eTextRep = c_int(0)
    return sqlite()._sqlite3_create_function_v2(
        db,
        zFunctionName,
        nArg,
        eTextRep,
        _NULL_PTR,
        _NULL_PTR,
        _NULL_PTR,
        _NULL_PTR,
        _NULL_PTR,
    )


def sqlite3_create_scalar_function(
    db: MutPointer[sqlite3_connection, _],
    zFunctionName: ImmPointer[c_char, _],
    nArg: c_int,
    eTextRep: c_int,
    pApp: Optional[MutPointer[NoneType, _]],
    xFunc: ScalarFnCallback,
    xDestroy: Optional[ResultDestructorFn],
) -> c_int:
    """Adds a scalar SQL function or redefines the behavior of an existing scalar SQL function.

    Args:
        db: Database connection handle.
        zFunctionName: Name of the function to create.
        nArg: Number of arguments the function accepts (-1 for variable).
        eTextRep: Text encoding and other flags (SQLITE_UTF8, etc.).
        pApp: User data pointer passed to function callbacks, or `None` for NULL.
        xFunc: Scalar function implementation.
        xDestroy: Destructor SQLite calls on `pApp` when the function is deleted, or `None` for NULL.

    Returns:
        SQLITE_OK on success, or an error code on failure.
    """
    # `pApp` passes through as is, since `None` is represented as NULL. The
    # destructor is unwrapped instead of relying on `Optional`'s layout for a
    # function type.
    if xDestroy:
        return sqlite()._sqlite3_create_function_v2(
            db,
            zFunctionName,
            nArg,
            eTextRep,
            pApp,
            xFunc,
            _NULL_PTR,
            _NULL_PTR,
            xDestroy.value(),
        )
    return sqlite()._sqlite3_create_function_v2(
        db,
        zFunctionName,
        nArg,
        eTextRep,
        pApp,
        xFunc,
        _NULL_PTR,
        _NULL_PTR,
        _NULL_PTR,
    )


def sqlite3_create_aggregate_function(
    db: MutPointer[sqlite3_connection, _],
    zFunctionName: ImmPointer[c_char, _],
    nArg: c_int,
    eTextRep: c_int,
    pApp: Optional[MutPointer[NoneType, _]],
    xStep: AggStepCallback,
    xFinal: AggFinalCallback,
    xDestroy: Optional[ResultDestructorFn],
) -> c_int:
    """Adds an aggregate SQL function or redefines the behavior of an existing aggregate SQL function.

    Args:
        db: Database connection handle.
        zFunctionName: Name of the function to create.
        nArg: Number of arguments the function accepts (-1 for variable).
        eTextRep: Text encoding and other flags (SQLITE_UTF8, etc.).
        pApp: User data pointer passed to function callbacks, or `None` for NULL.
        xStep: Aggregate step function.
        xFinal: Aggregate finalization function.
        xDestroy: Destructor SQLite calls on `pApp` when the function is deleted, or `None` for NULL.

    Returns:
        SQLITE_OK on success, or an error code on failure.
    """
    # See `sqlite3_create_scalar_function` for why `xDestroy` is unwrapped.
    if xDestroy:
        return sqlite()._sqlite3_create_function_v2(
            db, zFunctionName, nArg, eTextRep, pApp, _NULL_PTR, xStep, xFinal, xDestroy.value()
        )
    return sqlite()._sqlite3_create_function_v2(
        db, zFunctionName, nArg, eTextRep, pApp, _NULL_PTR, xStep, xFinal, _NULL_PTR
    )


def sqlite3_create_window_function(
    db: MutPointer[sqlite3_connection, _],
    zFunctionName: ImmPointer[c_char, _],
    nArg: c_int,
    eTextRep: c_int,
    pApp: Optional[MutPointer[NoneType, _]],
    xStep: AggStepCallback,
    xFinal: AggFinalCallback,
    xValue: WindowValueCallback,
    xInverse: WindowInverseCallback,
    xDestroy: Optional[ResultDestructorFn],
) raises FunctionUnavailableError -> c_int:
    """Adds a window aggregate SQL function or redefines the behavior of an existing window aggregate SQL function.

    Args:
        db: Database connection handle.
        zFunctionName: Name of the function to create.
        nArg: Number of arguments the function accepts (-1 for variable).
        eTextRep: Text encoding and other flags (SQLITE_UTF8, etc.).
        pApp: User data pointer passed to function callbacks, or `None` for NULL.
        xStep: Aggregate step function.
        xFinal: Aggregate finalization function.
        xValue: Window function value callback.
        xInverse: Window function inverse callback.
        xDestroy: Destructor SQLite calls on `pApp` when the function is deleted, or `None` for NULL.

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_create_window_function`.
    """
    guard case .some(func) = sqlite()._sqlite3_create_window_function else:
        raise FunctionUnavailableError("sqlite3_create_window_function")
    # See `sqlite3_create_scalar_function` for why `xDestroy` is unwrapped.
    if xDestroy:
        return func(db, zFunctionName, nArg, eTextRep, pApp, xStep, xFinal, xValue, xInverse, xDestroy.value())
    return func(db, zFunctionName, nArg, eTextRep, pApp, xStep, xFinal, xValue, xInverse, _NULL_PTR)


def sqlite3_aggregate_count(ctx: MutPointer[sqlite3_context, _]) raises FunctionUnavailableError -> c_int:
    """Number Of Rows In An Aggregate Context (Deprecated).

    This function returns the number of times that the step function of
    an aggregate has been called. This function is deprecated and may
    be removed in a future release of SQLite.

    Args:
        ctx: SQL function context.

    Returns:
        Number of times the aggregate step function has been called.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_aggregate_count`.
    """
    guard case .some(func) = sqlite()._sqlite3_aggregate_count else:
        raise FunctionUnavailableError("sqlite3_aggregate_count")
    return func(ctx)


def sqlite3_expired(pStmt: Optional[MutPointer[sqlite3_stmt, _]]) raises FunctionUnavailableError -> c_int:
    """Determine If A Prepared Statement Is Expired (Deprecated).

    This function was used to determine if a prepared statement had been
    expired and needed to be reprepared. It is deprecated and always
    returns 0.

    Args:
        pStmt: Prepared statement handle.

    Returns:
        Always returns 0.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_expired`.
    """
    guard case .some(func) = sqlite()._sqlite3_expired else:
        raise FunctionUnavailableError("sqlite3_expired")
    return func(pStmt)


def sqlite3_transfer_bindings(
    fromStmt: Optional[MutPointer[sqlite3_stmt, _]], toStmt: Optional[MutPointer[sqlite3_stmt, _]]
) raises FunctionUnavailableError -> c_int:
    """Transfer Bindings From One Statement To Another (Deprecated).

    This function was used to transfer bindings from one prepared statement
    to another. It is deprecated and may be removed in a future release.

    Args:
        fromStmt: Source statement handle.
        toStmt: Destination statement handle.

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_transfer_bindings`.
    """
    guard case .some(func) = sqlite()._sqlite3_transfer_bindings else:
        raise FunctionUnavailableError("sqlite3_transfer_bindings")
    return func(fromStmt, toStmt)


def sqlite3_global_recover() raises FunctionUnavailableError -> c_int:
    """Attempt To Free Heap Memory (Deprecated).

    This function was used to attempt to recover from allocation failures.
    It is deprecated and may be removed in a future release. It always
    returns SQLITE_OK and does nothing.

    Returns:
        Always returns SQLITE_OK.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_global_recover`.
    """
    guard case .some(func) = sqlite()._sqlite3_global_recover else:
        raise FunctionUnavailableError("sqlite3_global_recover")
    return func()


def sqlite3_thread_cleanup():
    """Clean Up Thread-Local Storage (Deprecated).

    This function was used to clean up thread-local storage for SQLite.
    It is deprecated and does nothing in modern versions of SQLite.
    """
    if sqlite()._sqlite3_thread_cleanup:
        sqlite()._sqlite3_thread_cleanup.value()()


def sqlite3_memory_alarm(
    callback: MemoryAlarmCallbackFn,
    arg: MutPointer[NoneType, _],
    n: Int64,
) raises FunctionUnavailableError -> c_int:
    """Register A Callback For Memory Allocation Events (Deprecated).

    This function was used to register a callback that would be invoked
    when memory usage exceeded a threshold. It is deprecated and may be
    removed in a future release.

    Args:
        callback: Callback function to invoke.
        arg: User data pointer passed to callback.
        n: Memory threshold in bytes.

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_memory_alarm`.
    """
    guard case .some(func) = sqlite()._sqlite3_memory_alarm else:
        raise FunctionUnavailableError("sqlite3_memory_alarm")
    return func(callback, arg, n)


def sqlite3_value_blob(value: MutPointer[sqlite3_value, _]) -> Optional[ImmExternalPointer[NoneType]]:
    """Obtaining SQL Values - BLOB.

    This routine extracts a BLOB value from an sqlite3_value object.
    These routines are used to extract type, size, and content information
    from sqlite3_value objects that are passed as parameters to
    application-defined SQL functions.

    Args:
        value: Pointer to the sqlite3_value object.

    Returns:
        Pointer to the BLOB data or None if the value is not a BLOB or an OOM error occurred.
    """
    return sqlite()._sqlite3_value_blob(value)


def sqlite3_value_double(value: MutPointer[sqlite3_value, _]) -> Float64:
    """Obtaining SQL Values - REAL.

    This routine extracts a floating point value from an sqlite3_value object.

    Args:
        value: Pointer to the sqlite3_value object.

    Returns:
        The value as a double precision floating point number.
    """
    return sqlite()._sqlite3_value_double(value)


def sqlite3_value_int64(value: MutPointer[sqlite3_value, _]) -> Int64:
    """Obtaining SQL Values - INTEGER (64-bit).

    This routine extracts a 64-bit signed integer value from an sqlite3_value object.

    Args:
        value: Pointer to the sqlite3_value object.

    Returns:
        The value as a 64-bit signed integer.
    """
    return sqlite()._sqlite3_value_int64(value)


def sqlite3_value_pointer(
    value: MutPointer[sqlite3_value, _], typeStr: ImmPointer[c_char, _]
) raises FunctionUnavailableError -> Optional[MutExternalPointer[NoneType]]:
    """Obtaining SQL Values - Pointer.

    This routine extracts a pointer value from an sqlite3_value object.
    The pointer is type-checked using the provided type string. Returns
    NULL if the value is not a pointer or if the type string doesn't match.

    Args:
        value: Pointer to the sqlite3_value object.
        typeStr: Type identifier string for type safety.

    Returns:
        The pointer value, or None if not a matching pointer type.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_value_pointer`.
    """
    guard case .some(func) = sqlite()._sqlite3_value_pointer else:
        raise FunctionUnavailableError("sqlite3_value_pointer")
    return func(value, typeStr.unsafe_origin_cast[ImmUntrackedOrigin]())


def sqlite3_value_text(value: MutPointer[sqlite3_value, _]) -> Optional[ImmExternalPointer[c_uchar]]:
    """Obtaining SQL Values - TEXT.

    This routine extracts a UTF-8 text value from an sqlite3_value object.

    Args:
        value: Pointer to the sqlite3_value object.

    Returns:
        Pointer to the UTF-8 encoded text or None if the value is not text or an OOM error occurred.
    """
    return sqlite()._sqlite3_value_text(value)


def sqlite3_value_bytes(value: MutPointer[sqlite3_value, _]) -> c_int:
    """Size Of A BLOB Or TEXT Value In Bytes.

    This routine returns the number of bytes in a BLOB or TEXT value.

    Args:
        value: Pointer to the sqlite3_value object.

    Returns:
        Number of bytes in the value.
    """
    return sqlite()._sqlite3_value_bytes(value)


def sqlite3_value_type(value: MutPointer[sqlite3_value, _]) -> c_int:
    """Datatype Code For An sqlite3_value.

    This routine returns one of SQLITE_INTEGER, SQLITE_FLOAT, SQLITE_TEXT,
    SQLITE_BLOB, or SQLITE_NULL, indicating the datatype of the value.

    Args:
        value: Pointer to the sqlite3_value object.

    Returns:
        Datatype code.
    """
    return sqlite()._sqlite3_value_type(value)


def sqlite3_value_nochange(value: MutPointer[sqlite3_value, _]) raises FunctionUnavailableError -> c_int:
    """Detect Unchanged Columns In An UPDATE.

    This routine returns true if and only if the column corresponding to
    the sqlite3_value is unchanged in an UPDATE operation. This is used
    within update hooks to determine which columns were actually modified.

    Args:
        value: Pointer to the sqlite3_value object.

    Returns:
        Non-zero if the column is unchanged, zero otherwise.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_value_nochange`.
    """
    guard case .some(func) = sqlite()._sqlite3_value_nochange else:
        raise FunctionUnavailableError("sqlite3_value_nochange")
    return func(value)


def sqlite3_value_subtype(value: MutPointer[sqlite3_value, _]) raises FunctionUnavailableError -> c_uint:
    """Finding The Subtype Of SQL Values.

    This routine returns the subtype for an application-defined SQL function
    argument. The subtype information can be used to pass a limited amount
    of context from one SQL function to another.

    Args:
        value: Pointer to the sqlite3_value object.

    Returns:
        The subtype value, or 0 if no subtype is set.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_value_subtype`.
    """
    guard case .some(func) = sqlite()._sqlite3_value_subtype else:
        raise FunctionUnavailableError("sqlite3_value_subtype")
    return func(value)


def sqlite3_aggregate_context(
    ctx: MutPointer[sqlite3_context, _], nBytes: c_int
) -> Optional[MutExternalPointer[NoneType]]:
    """Aggregate Function Context.

    This routine returns a pointer to memory that is unique to the aggregate
    SQL function currently being executed. On the first call, SQLite allocates
    nBytes of memory, zeroes it out, and returns a pointer to it. On subsequent
    calls, the same pointer is returned. This memory is automatically freed
    when the aggregate function finishes.

    This routine is used by aggregate functions to maintain state information
    across multiple invocations of the step function.

    Args:
        ctx: SQL function context pointer.
        nBytes: Number of bytes of memory to allocate on first call.

    Returns:
        Pointer to aggregate context memory, or None if allocation fails.
    """
    return sqlite()._sqlite3_aggregate_context(ctx, nBytes)


def sqlite3_user_data(ctx: ImmPointer[sqlite3_context, _]) -> Optional[MutExternalPointer[NoneType]]:
    """User Data For Functions.

    This routine returns a copy of the pointer that was the pUserData parameter
    (the 5th parameter) of the sqlite3_create_function() or
    sqlite3_create_function16() routine that originally registered the
    application defined function.

    This routine can be used to retrieve user-specific data that was passed
    when the SQL function was created.

    Args:
        ctx: SQL function context pointer.

    Returns:
        User data pointer that was passed during function creation, or None if no user data was set.
    """
    return sqlite()._sqlite3_user_data(ctx)


def sqlite3_context_db_handle(ctx: MutPointer[sqlite3_context, _]) -> Optional[MutExternalPointer[sqlite3_connection]]:
    """Database Connection For Functions.

    This routine returns a copy of the pointer to the database connection
    (the 1st parameter) of the `sqlite3_create_function` or
    `sqlite3_create_function16` routine that originally registered the
    application defined function.

    Args:
        ctx: SQL function context pointer.

    Returns:
        Database connection handle or None if the context is invalid.
    """
    return sqlite()._sqlite3_context_db_handle(ctx)


def sqlite3_get_auxdata(ctx: ImmPointer[sqlite3_context, _], N: c_int) -> Optional[MutExternalPointer[NoneType]]:
    """Function Auxiliary Data.

    This routine returns a pointer to metadata that was previously saved
    by sqlite3_set_auxdata() for the N-th argument of the function. If no
    metadata has been set for that argument, this routine returns NULL.

    Auxiliary data is useful for caching information between multiple
    invocations of the same SQL function within a single statement.

    Args:
        ctx: SQL function context pointer.
        N: Argument index (0-based).

    Returns:
        Auxiliary data pointer, or None if none was set.
    """
    return sqlite()._sqlite3_get_auxdata(ctx, N)


def sqlite3_set_auxdata(
    ctx: MutPointer[sqlite3_context, _],
    N: c_int,
    data: MutOpaquePointer[_],
    destructor_callback: ResultDestructorFn,
):
    """Function Auxiliary Data.

    This routine saves metadata (auxiliary data) for the N-th argument of
    the SQL function. The metadata can be retrieved later using
    sqlite3_get_auxdata(). The destructor_callback callback is invoked when the
    metadata is no longer needed.

    This is useful for caching expensive computations or parsed data
    structures that can be reused across multiple function calls.

    Args:
        ctx: SQL function context pointer.
        N: Argument index (0-based).
        data: Pointer to auxiliary data to save.
        destructor_callback: Function to call when data should be freed.
    """
    sqlite()._sqlite3_set_auxdata(ctx, N, data, destructor_callback)


def sqlite3_result_blob64(
    ctx: MutPointer[sqlite3_context, _],
    value: ImmOpaquePointer[_],
    n: UInt64,
    destructor_callback: ResultDestructorFn,
):
    """Setting The Result Of An SQL Function - BLOB (64-bit).

    This routine sets the result of an application-defined SQL function to
    be a BLOB value. The size is specified as a 64-bit value, allowing for
    very large BLOBs. The destructor_callback callback is invoked to dispose of the
    BLOB after SQLite is done with it.

    Args:
        ctx: SQL function context pointer.
        value: Pointer to BLOB data.
        n: Size of BLOB in bytes (64-bit).
        destructor_callback: Function to call when SQLite is done with the BLOB.
    """
    sqlite()._sqlite3_result_blob64(ctx, value, n, destructor_callback)


def sqlite3_result_double(ctx: MutPointer[sqlite3_context, _], value: Float64):
    """Setting The Result Of An SQL Function - REAL.

    This routine sets the result of an application-defined SQL function to
    be a floating point value.

    Args:
        ctx: SQL function context pointer.
        value: The floating point value to return.
    """
    sqlite()._sqlite3_result_double(ctx, value)


def sqlite3_result_error(ctx: MutPointer[sqlite3_context, _], msg: ImmPointer[c_char, _], n: c_int):
    """Setting The Result Of An SQL Function - Error.

    This routine causes the SQL function to terminate with an error. The
    error message is copied into memory obtained from sqlite3_malloc() so
    the original error message string can be deallocated after this routine
    returns.

    Args:
        ctx: SQL function context pointer.
        msg: Error message text (UTF-8).
        n: Length of error message in bytes, or -1 for None-terminated.
    """
    sqlite()._sqlite3_result_error(ctx, msg, n)


def sqlite3_result_error_toobig(ctx: MutPointer[sqlite3_context, _]):
    """Setting The Result Of An SQL Function - SQLITE_TOOBIG Error.

    This routine causes the SQL function to terminate with the error code
    SQLITE_TOOBIG, indicating that a string or BLOB is too large.

    Args:
        ctx: SQL function context pointer.
    """
    sqlite()._sqlite3_result_error_toobig(ctx)


def sqlite3_result_error_nomem(ctx: MutPointer[sqlite3_context, _]):
    """Setting The Result Of An SQL Function - SQLITE_NOMEM Error.

    This routine causes the SQL function to terminate with the error code
    SQLITE_NOMEM, indicating an out-of-memory condition.

    Args:
        ctx: SQL function context pointer.
    """
    sqlite()._sqlite3_result_error_nomem(ctx)


def sqlite3_result_error_code(ctx: MutPointer[sqlite3_context, _], code: c_int):
    """Setting The Result Of An SQL Function - Error Code.

    This routine changes the error code returned by the SQL function. By
    default, functions return SQLITE_ERROR, but this can be changed to any
    valid error code using this function.

    Args:
        ctx: SQL function context pointer.
        code: Error code to return (e.g., SQLITE_CONSTRAINT, SQLITE_BUSY).
    """
    sqlite()._sqlite3_result_error_code(ctx, code)


def sqlite3_result_int64(ctx: MutPointer[sqlite3_context, _], value: Int64):
    """Setting The Result Of An SQL Function - INTEGER (64-bit).

    This routine sets the result of an application-defined SQL function to
    be a 64-bit signed integer value.

    Args:
        ctx: SQL function context pointer.
        value: The 64-bit integer value to return.
    """
    sqlite()._sqlite3_result_int64(ctx, value)


def sqlite3_result_null(ctx: MutPointer[sqlite3_context, _]):
    """Setting The Result Of An SQL Function - NULL.

    This routine sets the result of an application-defined SQL function to
    be NULL.

    Args:
        ctx: SQL function context pointer.
    """
    sqlite()._sqlite3_result_null(ctx)


def sqlite3_result_text64(
    ctx: MutPointer[sqlite3_context, _],
    value: ImmPointer[c_char, _],
    n: UInt64,
    encoding: c_uchar,
    destructor_callback: ResultDestructorFn,
):
    """Setting The Result Of An SQL Function - TEXT (64-bit).

    This routine sets the result of an application-defined SQL function to
    be a text value. The text size is specified as a 64-bit value, allowing
    for very large text strings. The encoding parameter specifies the text
    encoding (UTF-8 or UTF-16). The destructor_callback callback is invoked to
    dispose of the text after SQLite is done with it.

    Params:
        destructor_callback: Function to call when SQLite is done with the text.

    Args:
        ctx: SQL function context pointer.
        value: Pointer to text data.
        n: Length of text in bytes (64-bit).
        encoding: Text encoding (SQLITE_UTF8 or SQLITE_UTF16).
        destructor_callback: Function to call when SQLite is done with the text.
    """
    sqlite()._sqlite3_result_text64(ctx, value, n, destructor_callback, encoding)


def sqlite3_result_value(ctx: MutPointer[sqlite3_context, _], value: MutPointer[sqlite3_value, _]):
    """Setting The Result Of An SQL Function - Value Copy.

    This routine sets the result of an application-defined SQL function to
    be a copy of the value object passed as the second argument. This is
    useful for passing through values from arguments to results without
    type conversion.

    Args:
        ctx: SQL function context pointer.
        value: Value object to copy as the result.
    """
    sqlite()._sqlite3_result_value(ctx, value)


def sqlite3_result_pointer(
    ctx: MutPointer[sqlite3_context, _],
    ptr: MutPointer[NoneType, _],
    typeStr: ImmPointer[c_char, _],
    destructor_callback: ResultDestructorFn,
) raises FunctionUnavailableError:
    """Setting The Result Of An SQL Function - Pointer.

    This routine sets the result of an application-defined SQL function to
    be a pointer value. The pointer is tagged with a type string for type
    safety. The destructor_callback callback is invoked to dispose of the pointer
    after SQLite is done with it.

    Args:
        ctx: SQL function context pointer.
        ptr: Pointer value to return.
        typeStr: Type identifier string for type safety.
        destructor_callback: Function to call when SQLite is done with the pointer.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_result_pointer`.
    """
    guard case .some(func) = sqlite()._sqlite3_result_pointer else:
        raise FunctionUnavailableError("sqlite3_result_pointer")
    func(
        ctx,
        ptr,
        typeStr,
        destructor_callback,
    )


def sqlite3_result_zeroblob(ctx: MutPointer[sqlite3_context, _], n: c_int):
    """Setting The Result Of An SQL Function - Zeroblob.

    This routine sets the result of an application-defined SQL function to
    be a BLOB filled with zeros. The BLOB can later be opened and written
    to using the incremental BLOB I/O routines.

    Args:
        ctx: SQL function context pointer.
        n: Size of the zeroblob in bytes.
    """
    sqlite()._sqlite3_result_zeroblob(ctx, n)


def sqlite3_result_subtype(ctx: MutPointer[sqlite3_context, _], subtype: c_uint) raises FunctionUnavailableError:
    """Setting The Subtype Of An SQL Function Result.

    This routine sets the subtype of the result value of an application-defined
    SQL function. The subtype information can be used to pass a limited amount
    of context from one SQL function to another.

    Args:
        ctx: SQL function context pointer.
        subtype: Subtype value to set (application-defined).

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_result_subtype`.
    """
    guard case .some(func) = sqlite()._sqlite3_result_subtype else:
        raise FunctionUnavailableError("sqlite3_result_subtype")
    func(ctx, subtype)


def sqlite3_create_collation_v2(
    db: MutPointer[sqlite3_connection, _],
    zName: ImmPointer[c_char, _],
    eTextRep: c_int,
    pArg: MutOpaquePointer[_],
    xCompare: CollationCompareCallbackFn,
    destructor_callback: ResultDestructorFn,
) -> c_int:
    """Define New Collating Sequences.

    This routine adds, removes, or modifies a collating sequence. The
    collating sequence is named by zName and must be specified using UTF-8,
    UTF-16LE, or UTF-16BE encoding. The eTextRep parameter specifies the
    encoding and determines which strings the comparison function will receive.

    The xCompare callback performs the actual comparison. The destructor_callback callback
    is invoked when the collating sequence is deleted, allowing cleanup of
    any resources.

    Args:
        db: Database connection handle.
        zName: Name of the collating sequence.
        eTextRep: Text encoding (SQLITE_UTF8, SQLITE_UTF16LE, or SQLITE_UTF16BE).
        pArg: User data pointer passed to xCompare callback.
        xCompare: Comparison function callback.
        destructor_callback: Destructor for pArg when collation is deleted.

    Returns:
        SQLITE_OK on success, or an error code on failure.
    """
    return sqlite()._sqlite3_create_collation_v2(
        db,
        zName,
        eTextRep,
        pArg,
        xCompare,
        destructor_callback,
    )


def sqlite3_collation_needed(
    db: MutPointer[sqlite3_connection, _],
    pArg: Optional[MutPointer[NoneType, _]],
    callback: Optional[MutExternalPointer[CollationNeededCallbackFn]],
) -> c_int:
    """Collation Needed Callbacks.

    This routine registers a callback function that is invoked whenever an
    unknown collating sequence is encountered. The callback can then create
    the required collating sequence using sqlite3_create_collation(). This
    allows applications to provide collating sequences on demand rather than
    pre-registering all possible collations.

    Args:
        db: Database connection handle.
        pArg: User data pointer passed to callback.
        callback: Function to call when an unknown collation is needed.

    Returns:
        SQLITE_OK on success, or an error code on failure.
    """
    return sqlite()._sqlite3_collation_needed(db, pArg, callback)


def sqlite3_soft_heap_limit(n: c_int) raises FunctionUnavailableError -> c_int:
    """Deprecated Soft Heap Limit.

    This routine is deprecated. Use sqlite3_soft_heap_limit64() instead.
    This routine sets a soft limit on the amount of heap memory that may
    be allocated by SQLite.

    Args:
        n: Soft heap limit in bytes.

    Returns:
        Previous soft heap limit.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_soft_heap_limit`.
    """
    guard case .some(func) = sqlite()._sqlite3_soft_heap_limit else:
        raise FunctionUnavailableError("sqlite3_soft_heap_limit")
    return func(n)


def sqlite3_soft_heap_limit64(n: Int64) -> Int64:
    """Impose A Limit On Heap Size.

    This routine sets and/or queries the soft limit on the amount of heap
    memory that may be allocated by SQLite. SQLite strives to keep heap
    memory below the soft limit by reducing the number of pages held in
    the page cache. If n is negative, then the soft heap limit is disabled.

    Args:
        n: New soft heap limit in bytes (-1 to disable, 0 to query only).

    Returns:
        Previous soft heap limit.
    """
    return sqlite()._sqlite3_soft_heap_limit64(n)


def sqlite3_stmt_status(pStmt: ImmPointer[sqlite3_stmt, _], op: c_int, resetFlg: c_int) -> c_int:
    """Prepared Statement Status.

    This routine is used to retrieve runtime status information about a
    prepared statement. The op parameter determines which status counter to
    retrieve. Common counters include:
    - SQLITE_STMTSTATUS_FULLSCAN_STEP: Number of fullscan steps
    - SQLITE_STMTSTATUS_SORT: Number of sort operations
    - SQLITE_STMTSTATUS_AUTOINDEX: Number of automatic indexes created
    - SQLITE_STMTSTATUS_VM_STEP: Number of virtual machine steps

    Args:
        pStmt: Pointer to the prepared statement.
        op: Status counter to retrieve.
        resetFlg: If non-zero, reset the counter after reading.

    Returns:
        Current value of the requested status counter.
    """
    return sqlite()._sqlite3_stmt_status(pStmt, op, resetFlg)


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
    guard case .some(func) = sqlite()._sqlite3_table_column_metadata else:
        raise FunctionUnavailableError("sqlite3_table_column_metadata")
    return func(db, zDbName, zTableName, zColumnName, pzDataType, pzCollSeq, pNotNull, pPrimaryKey, pAutoinc)


def sqlite3_load_extension(
    db: MutPointer[sqlite3_connection, _],
    zFile: ImmPointer[c_char, _],
    zProc: Optional[ImmPointer[c_char, _]],
    pzErrMsg: MutPointer[Optional[MutPointer[c_char, _]], _],
) raises FunctionUnavailableError -> c_int:
    """Load An Extension.

    This routine attempts to load an SQLite extension library from the file
    named by zFile. If zProc is not NULL, it is the name of the entry point
    to use for loading the extension. If zProc is NULL, SQLite uses a default
    entry point name. If an error occurs, an error message is returned via
    pzErrMsg (which must be freed using sqlite3_free()).

    Extension loading must be enabled using sqlite3_enable_load_extension()
    before this function can be called.

    Args:
        db: Database connection handle.
        zFile: Path to the extension library file.
        zProc: Entry point name (NULL for default).
        pzErrMsg: OUT: Error message pointer (must be freed with sqlite3_free).

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_load_extension`.
    """
    # return sqlite()._fn_sqlite3_load_extension(db, zFile, zProc, pzErrMsg)
    guard case .some(func) = sqlite()._sqlite3_load_extension else:
        raise FunctionUnavailableError("sqlite3_load_extension")
    return func(db, zFile, zProc, pzErrMsg)


def sqlite3_enable_load_extension(
    db: MutPointer[sqlite3_connection, _], onoff: c_int
) raises FunctionUnavailableError -> c_int:
    """Enable Or Disable Extension Loading.

    This routine enables or disables the sqlite3_load_extension() interface.
    Extension loading is off by default for security reasons. An application
    must explicitly enable extension loading before extensions can be loaded.

    Args:
        db: Database connection handle.
        onoff: 1 to enable extension loading, 0 to disable.

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_enable_load_extension`.
    """
    guard case .some(func) = sqlite()._sqlite3_enable_load_extension else:
        raise FunctionUnavailableError("sqlite3_enable_load_extension")
    return func(db, onoff)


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
    return sqlite()._sqlite3_get_autocommit(db)


def sqlite3_db_handle(pStmt: Optional[MutPointer[sqlite3_stmt, _]]) -> Optional[MutExternalPointer[sqlite3_connection]]:
    """Find The Database Handle Of A Prepared Statement.

    This routine returns the database connection pointer that was used to
    create the prepared statement using sqlite3_prepare_v2() or its variants.

    Args:
        pStmt: Pointer to the prepared statement.

    Returns:
        Database connection handle that owns the statement, or None if the statement is invalid.
    """
    return sqlite()._sqlite3_db_handle(pStmt)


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
    return sqlite()._sqlite3_next_stmt(pDb, pStmt)


def sqlite3_update_hook(
    db: MutPointer[sqlite3_connection, _],
    xCallback: Optional[MutExternalPointer[UpdateHookCallbackFn]],
    pArg: Optional[MutPointer[NoneType, _]],
):
    """Data Change Notification Callbacks.

    This routine registers a callback function with the database connection
    that is invoked whenever a row is updated, inserted, or deleted in a
    rowid table. The callback is invoked before the change is committed.
    The callback receives the operation type (INSERT, UPDATE, or DELETE),
    database name, table name, and rowid of the affected row.

    Passing `None` for `xCallback` unregisters any existing update hook.

    Args:
        db: Database connection handle.
        xCallback: Callback function to invoke on data changes, or `None` to clear.
        pArg: User data pointer passed to callback, or `None`.
    """
    sqlite()._sqlite3_update_hook(db, xCallback, pArg)


def sqlite3_preupdate_hook(
    db: MutPointer[sqlite3_connection, _],
    xPreUpdate: Optional[MutExternalPointer[PreupdateHookCallbackFn]],
    pArg: Optional[MutPointer[NoneType, _]],
) raises FunctionUnavailableError:
    """The pre-update hook.

    Registers a callback that is invoked before each row is inserted, updated, or deleted,
    in rowid and WITHOUT ROWID tables alike. Only available when SQLite is compiled with
    `SQLITE_ENABLE_PREUPDATE_HOOK`. Passing `None` for `xPreUpdate` unregisters the hook.

    Args:
        db: Database connection handle.
        xPreUpdate: Callback invoked before each change, or `None` to clear.
        pArg: User data pointer passed to the callback, or `None`.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_preupdate_hook`.
    """
    guard case .some(func) = sqlite()._sqlite3_preupdate_hook else:
        raise FunctionUnavailableError("sqlite3_preupdate_hook")
    _ = func(db, xPreUpdate, pArg)


def sqlite3_preupdate_old(
    db: MutPointer[sqlite3_connection, _],
    iCol: c_int,
    ppValue: MutPointer[MutPointer[sqlite3_value, _], _],
) raises FunctionUnavailableError -> c_int:
    """Reads a column of the row as it was before the change, from inside a pre-update callback.

    Only valid for SQLITE_UPDATE and SQLITE_DELETE changes.

    Args:
        db: Database connection handle.
        iCol: The column index.
        ppValue: OUT: The column value.

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_preupdate_old`.
    """
    guard case .some(func) = sqlite()._sqlite3_preupdate_old else:
        raise FunctionUnavailableError("sqlite3_preupdate_old")
    return func(db, iCol, ppValue)


def sqlite3_preupdate_new(
    db: MutPointer[sqlite3_connection, _],
    iCol: c_int,
    ppValue: MutPointer[MutPointer[sqlite3_value, _], _],
) raises FunctionUnavailableError -> c_int:
    """Reads a column of the row as it will be after the change, from inside a pre-update callback.

    Only valid for SQLITE_INSERT and SQLITE_UPDATE changes.

    Args:
        db: Database connection handle.
        iCol: The column index.
        ppValue: OUT: The column value.

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_preupdate_new`.
    """
    guard case .some(func) = sqlite()._sqlite3_preupdate_new else:
        raise FunctionUnavailableError("sqlite3_preupdate_new")
    return func(db, iCol, ppValue)


def sqlite3_preupdate_count(db: MutPointer[sqlite3_connection, _]) raises FunctionUnavailableError -> c_int:
    """Returns the number of columns in the row being changed, from inside a pre-update callback.

    Args:
        db: Database connection handle.

    Returns:
        The number of columns.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_preupdate_count`.
    """
    guard case .some(func) = sqlite()._sqlite3_preupdate_count else:
        raise FunctionUnavailableError("sqlite3_preupdate_count")
    return func(db)


def sqlite3_preupdate_depth(db: MutPointer[sqlite3_connection, _]) raises FunctionUnavailableError -> c_int:
    """Returns the trigger depth of the change, from inside a pre-update callback.

    0 for a change made directly by a statement, 1 for a change made by a trigger it fired,
    and so on.

    Args:
        db: Database connection handle.

    Returns:
        The trigger depth.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_preupdate_depth`.
    """
    guard case .some(func) = sqlite()._sqlite3_preupdate_depth else:
        raise FunctionUnavailableError("sqlite3_preupdate_depth")
    return func(db)


def sqlite3_preupdate_blobwrite(db: MutPointer[sqlite3_connection, _]) raises FunctionUnavailableError -> c_int:
    """Returns the column being written by `sqlite3_blob_write()`, from inside a pre-update callback.

    Args:
        db: Database connection handle.

    Returns:
        The index of the column being written, or -1 if the change was not made through
        `sqlite3_blob_write()`.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_preupdate_blobwrite`.
    """
    guard case .some(func) = sqlite()._sqlite3_preupdate_blobwrite else:
        raise FunctionUnavailableError("sqlite3_preupdate_blobwrite")
    return func(db)


def sqlite3session_create(
    db: MutPointer[sqlite3_connection, _],
    zDb: ImmPointer[c_char, _],
    ppSession: MutPointer[Optional[MutPointer[sqlite3_session, _]], _],
) raises FunctionUnavailableError -> c_int:
    """Create a new session object attached to database `zDb` of a connection.

    Args:
        db: Database connection.
        zDb: Name of the attached database, e.g. `main`.
        ppSession: OUT: The new session object.

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3session_create`.
    """
    guard case .some(func) = sqlite()._sqlite3session_create else:
        raise FunctionUnavailableError("sqlite3session_create")
    return func(db, zDb, ppSession)


def sqlite3session_delete(
    pSession: MutPointer[sqlite3_session, _],
) raises FunctionUnavailableError:
    """Delete a session object.

    Args:
        pSession: The session object.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3session_delete`.
    """
    guard case .some(func) = sqlite()._sqlite3session_delete else:
        raise FunctionUnavailableError("sqlite3session_delete")
    _ = func(pSession)


def sqlite3session_attach(
    pSession: MutPointer[sqlite3_session, _],
    zTab: Optional[ImmPointer[c_char, _]],
) raises FunctionUnavailableError -> c_int:
    """Attach a table to a session, or every table when `zTab` is NULL.

    Args:
        pSession: The session object.
        zTab: Table name, or NULL for all tables.

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3session_attach`.
    """
    guard case .some(func) = sqlite()._sqlite3session_attach else:
        raise FunctionUnavailableError("sqlite3session_attach")
    return func(pSession, zTab)


def sqlite3session_enable(
    pSession: MutPointer[sqlite3_session, _],
    bEnable: c_int,
) raises FunctionUnavailableError -> c_int:
    """Enable or disable a session (negative `bEnable` queries).

    Args:
        pSession: The session object.
        bEnable: 1 to enable, 0 to disable, negative to query.

    Returns:
        The session's enabled state after the call.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3session_enable`.
    """
    guard case .some(func) = sqlite()._sqlite3session_enable else:
        raise FunctionUnavailableError("sqlite3session_enable")
    return func(pSession, bEnable)


def sqlite3session_indirect(
    pSession: MutPointer[sqlite3_session, _],
    bIndirect: c_int,
) raises FunctionUnavailableError -> c_int:
    """Set or query a session's indirect flag (negative `bIndirect` queries).

    Args:
        pSession: The session object.
        bIndirect: 1 to set, 0 to clear, negative to query.

    Returns:
        The session's indirect flag after the call.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3session_indirect`.
    """
    guard case .some(func) = sqlite()._sqlite3session_indirect else:
        raise FunctionUnavailableError("sqlite3session_indirect")
    return func(pSession, bIndirect)


def sqlite3session_isempty(
    pSession: MutPointer[sqlite3_session, _],
) raises FunctionUnavailableError -> c_int:
    """Test whether a session has recorded any changes.

    Args:
        pSession: The session object.

    Returns:
        Non-zero if the session has recorded no changes.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3session_isempty`.
    """
    guard case .some(func) = sqlite()._sqlite3session_isempty else:
        raise FunctionUnavailableError("sqlite3session_isempty")
    return func(pSession)


def sqlite3session_changeset(
    pSession: MutPointer[sqlite3_session, _],
    pnChangeSet: MutPointer[c_int, _],
    ppChangeSet: MutPointer[Optional[MutPointer[NoneType, _]], _],
) raises FunctionUnavailableError -> c_int:
    """Generate a changeset from a session.

    Args:
        pSession: The session object.
        pnChangeSet: OUT: Size of the changeset in bytes.
        ppChangeSet: OUT: The changeset, allocated with `sqlite3_malloc`.

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3session_changeset`.
    """
    guard case .some(func) = sqlite()._sqlite3session_changeset else:
        raise FunctionUnavailableError("sqlite3session_changeset")
    return func(pSession, pnChangeSet, ppChangeSet)


def sqlite3session_patchset(
    pSession: MutPointer[sqlite3_session, _],
    pnPatchset: MutPointer[c_int, _],
    ppPatchset: MutPointer[Optional[MutPointer[NoneType, _]], _],
) raises FunctionUnavailableError -> c_int:
    """Generate a patchset from a session.

    Args:
        pSession: The session object.
        pnPatchset: OUT: Size of the patchset in bytes.
        ppPatchset: OUT: The patchset, allocated with `sqlite3_malloc`.

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3session_patchset`.
    """
    guard case .some(func) = sqlite()._sqlite3session_patchset else:
        raise FunctionUnavailableError("sqlite3session_patchset")
    return func(pSession, pnPatchset, ppPatchset)


def sqlite3session_diff(
    pSession: MutPointer[sqlite3_session, _],
    zFromDb: ImmPointer[c_char, _],
    zTbl: ImmPointer[c_char, _],
    pzErrMsg: MutPointer[Optional[MutPointer[c_char, _]], _],
) raises FunctionUnavailableError -> c_int:
    """Load the differences between a table and the same table in another attached database into a session.

    Args:
        pSession: The session object.
        zFromDb: Name of the database to compare against.
        zTbl: Name of the table.
        pzErrMsg: OUT: Error message allocated with `sqlite3_malloc`, if any.

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3session_diff`.
    """
    guard case .some(func) = sqlite()._sqlite3session_diff else:
        raise FunctionUnavailableError("sqlite3session_diff")
    return func(pSession, zFromDb, zTbl, pzErrMsg)


def sqlite3session_table_filter(
    pSession: MutPointer[sqlite3_session, _],
    xFilter: Optional[MutExternalPointer[SessionTableFilterCallbackFn]],
    pCtx: Optional[MutPointer[NoneType, _]],
) raises FunctionUnavailableError:
    """Set a table filter on a session.

    Args:
        pSession: The session object.
        xFilter: Filter callback, or NULL to clear.
        pCtx: Context pointer passed to the filter.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3session_table_filter`.
    """
    guard case .some(func) = sqlite()._sqlite3session_table_filter else:
        raise FunctionUnavailableError("sqlite3session_table_filter")
    _ = func(pSession, xFilter, pCtx)


def sqlite3session_object_config(
    pSession: MutPointer[sqlite3_session, _],
    op: c_int,
    pArg: MutPointer[c_int, _],
) raises FunctionUnavailableError -> c_int:
    """Configure a session object.

    Args:
        pSession: The session object.
        op: An `SQLITE_SESSION_OBJCONFIG_*` option.
        pArg: IN/OUT: The value to set (negative queries); receives the current value.

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3session_object_config`.
    """
    guard case .some(func) = sqlite()._sqlite3session_object_config else:
        raise FunctionUnavailableError("sqlite3session_object_config")
    return func(pSession, op, pArg)


def sqlite3session_changeset_size(
    pSession: MutPointer[sqlite3_session, _],
) raises FunctionUnavailableError -> Int64:
    """Return the size of the changeset a session would produce.

    Args:
        pSession: The session object.

    Returns:
        The size in bytes, or 0 if size tracking is disabled.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3session_changeset_size`.
    """
    guard case .some(func) = sqlite()._sqlite3session_changeset_size else:
        raise FunctionUnavailableError("sqlite3session_changeset_size")
    return func(pSession)


def sqlite3session_memory_used(
    pSession: MutPointer[sqlite3_session, _],
) raises FunctionUnavailableError -> Int64:
    """Return the heap memory used by a session.

    Args:
        pSession: The session object.

    Returns:
        The number of bytes used.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3session_memory_used`.
    """
    guard case .some(func) = sqlite()._sqlite3session_memory_used else:
        raise FunctionUnavailableError("sqlite3session_memory_used")
    return func(pSession)


def sqlite3changeset_start_v2(
    pp: MutPointer[Optional[MutPointer[sqlite3_changeset_iter, _]], _],
    nChangeSet: c_int,
    pChangeSet: MutPointer[NoneType, _],
    flags: c_int,
) raises FunctionUnavailableError -> c_int:
    """Create an iterator over a changeset.

    Args:
        pp: OUT: The new iterator.
        nChangeSet: Size of the changeset in bytes.
        pChangeSet: The changeset.
        flags: `SQLITE_CHANGESETSTART_*` flags.

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3changeset_start_v2`.
    """
    guard case .some(func) = sqlite()._sqlite3changeset_start_v2 else:
        raise FunctionUnavailableError("sqlite3changeset_start_v2")
    return func(pp, nChangeSet, pChangeSet, flags)


def sqlite3changeset_next(
    pIter: MutPointer[sqlite3_changeset_iter, _],
) raises FunctionUnavailableError -> c_int:
    """Advance a changeset iterator.

    Args:
        pIter: The changeset iterator.

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3changeset_next`.
    """
    guard case .some(func) = sqlite()._sqlite3changeset_next else:
        raise FunctionUnavailableError("sqlite3changeset_next")
    return func(pIter)


def sqlite3changeset_op(
    pIter: MutPointer[sqlite3_changeset_iter, _],
    pzTab: MutPointer[Optional[MutPointer[c_char, _]], _],
    pnCol: MutPointer[c_int, _],
    pOp: MutPointer[c_int, _],
    pbIndirect: MutPointer[c_int, _],
) raises FunctionUnavailableError -> c_int:
    """Read the current change's table, column count, operation, and indirect flag.

    Args:
        pIter: The changeset iterator.
        pzTab: OUT: Table name.
        pnCol: OUT: Number of columns.
        pOp: OUT: SQLITE_INSERT, SQLITE_UPDATE, or SQLITE_DELETE.
        pbIndirect: OUT: Non-zero for an indirect change.

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3changeset_op`.
    """
    guard case .some(func) = sqlite()._sqlite3changeset_op else:
        raise FunctionUnavailableError("sqlite3changeset_op")
    return func(pIter, pzTab, pnCol, pOp, pbIndirect)


def sqlite3changeset_pk(
    pIter: MutPointer[sqlite3_changeset_iter, _],
    pabPK: MutPointer[Optional[MutPointer[c_uchar, _]], _],
    pnCol: MutPointer[c_int, _],
) raises FunctionUnavailableError -> c_int:
    """Read which columns of the current change's table form its primary key.

    Args:
        pIter: The changeset iterator.
        pabPK: OUT: One flag per column, non-zero for primary key columns.
        pnCol: OUT: Number of columns.

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3changeset_pk`.
    """
    guard case .some(func) = sqlite()._sqlite3changeset_pk else:
        raise FunctionUnavailableError("sqlite3changeset_pk")
    return func(pIter, pabPK, pnCol)


def sqlite3changeset_old(
    pIter: MutPointer[sqlite3_changeset_iter, _],
    iVal: c_int,
    ppValue: MutPointer[Optional[MutPointer[sqlite3_value, _]], _],
) raises FunctionUnavailableError -> c_int:
    """Read a column value of the row before the change.

    Args:
        pIter: The changeset iterator.
        iVal: Column index.
        ppValue: OUT: The value, or NULL if it is not part of the change.

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3changeset_old`.
    """
    guard case .some(func) = sqlite()._sqlite3changeset_old else:
        raise FunctionUnavailableError("sqlite3changeset_old")
    return func(pIter, iVal, ppValue)


def sqlite3changeset_new(
    pIter: MutPointer[sqlite3_changeset_iter, _],
    iVal: c_int,
    ppValue: MutPointer[Optional[MutPointer[sqlite3_value, _]], _],
) raises FunctionUnavailableError -> c_int:
    """Read a column value of the row after the change.

    Args:
        pIter: The changeset iterator.
        iVal: Column index.
        ppValue: OUT: The value, or NULL if it is not part of the change.

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3changeset_new`.
    """
    guard case .some(func) = sqlite()._sqlite3changeset_new else:
        raise FunctionUnavailableError("sqlite3changeset_new")
    return func(pIter, iVal, ppValue)


def sqlite3changeset_conflict(
    pIter: MutPointer[sqlite3_changeset_iter, _],
    iVal: c_int,
    ppValue: MutPointer[Optional[MutPointer[sqlite3_value, _]], _],
) raises FunctionUnavailableError -> c_int:
    """Read a column value of the conflicting row in the database, from inside a conflict handler.

    Args:
        pIter: The changeset iterator.
        iVal: Column index.
        ppValue: OUT: The value, or NULL if it is not part of the change.

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3changeset_conflict`.
    """
    guard case .some(func) = sqlite()._sqlite3changeset_conflict else:
        raise FunctionUnavailableError("sqlite3changeset_conflict")
    return func(pIter, iVal, ppValue)


def sqlite3changeset_fk_conflicts(
    pIter: MutPointer[sqlite3_changeset_iter, _],
    pnOut: MutPointer[c_int, _],
) raises FunctionUnavailableError -> c_int:
    """Read the number of foreign key violations, from inside a SQLITE_CHANGESET_FOREIGN_KEY conflict handler.

    Args:
        pIter: The changeset iterator.
        pnOut: OUT: Number of violations.

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3changeset_fk_conflicts`.
    """
    guard case .some(func) = sqlite()._sqlite3changeset_fk_conflicts else:
        raise FunctionUnavailableError("sqlite3changeset_fk_conflicts")
    return func(pIter, pnOut)


def sqlite3changeset_finalize(
    pIter: MutPointer[sqlite3_changeset_iter, _],
) raises FunctionUnavailableError -> c_int:
    """Finalize a changeset iterator.

    Args:
        pIter: The changeset iterator.

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3changeset_finalize`.
    """
    guard case .some(func) = sqlite()._sqlite3changeset_finalize else:
        raise FunctionUnavailableError("sqlite3changeset_finalize")
    return func(pIter)


def sqlite3changeset_invert(
    nIn: c_int,
    pIn: ImmPointer[NoneType, _],
    pnOut: MutPointer[c_int, _],
    ppOut: MutPointer[Optional[MutPointer[NoneType, _]], _],
) raises FunctionUnavailableError -> c_int:
    """Invert a changeset.

    Args:
        nIn: Size of the input changeset in bytes.
        pIn: The input changeset.
        pnOut: OUT: Size of the inverted changeset.
        ppOut: OUT: The inverted changeset, allocated with `sqlite3_malloc`.

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3changeset_invert`.
    """
    guard case .some(func) = sqlite()._sqlite3changeset_invert else:
        raise FunctionUnavailableError("sqlite3changeset_invert")
    return func(nIn, pIn, pnOut, ppOut)


def sqlite3changeset_concat(
    nA: c_int,
    pA: MutPointer[NoneType, _],
    nB: c_int,
    pB: MutPointer[NoneType, _],
    pnOut: MutPointer[c_int, _],
    ppOut: MutPointer[Optional[MutPointer[NoneType, _]], _],
) raises FunctionUnavailableError -> c_int:
    """Concatenate two changesets.

    Args:
        nA: Size of the first changeset.
        pA: The first changeset.
        nB: Size of the second changeset.
        pB: The second changeset.
        pnOut: OUT: Size of the result.
        ppOut: OUT: The result, allocated with `sqlite3_malloc`.

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3changeset_concat`.
    """
    guard case .some(func) = sqlite()._sqlite3changeset_concat else:
        raise FunctionUnavailableError("sqlite3changeset_concat")
    return func(nA, pA, nB, pB, pnOut, ppOut)


def sqlite3changegroup_new(
    pp: MutPointer[Optional[MutPointer[sqlite3_changegroup, _]], _],
) raises FunctionUnavailableError -> c_int:
    """Create a new changegroup.

    Args:
        pp: OUT: The new changegroup.

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3changegroup_new`.
    """
    guard case .some(func) = sqlite()._sqlite3changegroup_new else:
        raise FunctionUnavailableError("sqlite3changegroup_new")
    return func(pp)


def sqlite3changegroup_add(
    pGrp: MutPointer[sqlite3_changegroup, _],
    nData: c_int,
    pData: MutPointer[NoneType, _],
) raises FunctionUnavailableError -> c_int:
    """Add a changeset to a changegroup.

    Args:
        pGrp: The changegroup.
        nData: Size of the changeset in bytes.
        pData: The changeset.

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3changegroup_add`.
    """
    guard case .some(func) = sqlite()._sqlite3changegroup_add else:
        raise FunctionUnavailableError("sqlite3changegroup_add")
    return func(pGrp, nData, pData)


def sqlite3changegroup_output(
    pGrp: MutPointer[sqlite3_changegroup, _],
    pnData: MutPointer[c_int, _],
    ppData: MutPointer[Optional[MutPointer[NoneType, _]], _],
) raises FunctionUnavailableError -> c_int:
    """Produce a changeset from a changegroup.

    Args:
        pGrp: The changegroup.
        pnData: OUT: Size of the changeset.
        ppData: OUT: The changeset, allocated with `sqlite3_malloc`.

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3changegroup_output`.
    """
    guard case .some(func) = sqlite()._sqlite3changegroup_output else:
        raise FunctionUnavailableError("sqlite3changegroup_output")
    return func(pGrp, pnData, ppData)


def sqlite3changegroup_delete(
    pGrp: MutPointer[sqlite3_changegroup, _],
) raises FunctionUnavailableError:
    """Delete a changegroup.

    Args:
        pGrp: The changegroup.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3changegroup_delete`.
    """
    guard case .some(func) = sqlite()._sqlite3changegroup_delete else:
        raise FunctionUnavailableError("sqlite3changegroup_delete")
    _ = func(pGrp)


def sqlite3changeset_apply_v2(
    db: MutPointer[sqlite3_connection, _],
    nChangeSet: c_int,
    pChangeSet: MutPointer[NoneType, _],
    xFilter: Optional[MutPointer[SessionTableFilterCallbackFn, _]],
    xConflict: Optional[MutPointer[ChangeSetConflictCallbackFn, _]],
    pCtx: Optional[MutPointer[NoneType, _]],
    ppRebase: Optional[MutPointer[NoneType, _]],
    pnRebase: Optional[MutPointer[NoneType, _]],
    flags: c_int,
) raises FunctionUnavailableError -> c_int:
    """Apply a changeset to a database.

    Args:
        db: Database connection.
        nChangeSet: Size of the changeset in bytes.
        pChangeSet: The changeset.
        xFilter: Table filter callback, or NULL for all tables.
        xConflict: Conflict handler.
        pCtx: Context pointer passed to both callbacks.
        ppRebase: OUT: Rebase buffer, or NULL to not collect one.
        pnRebase: OUT: Rebase buffer size, or NULL.
        flags: `SQLITE_CHANGESETAPPLY_*` flags.

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3changeset_apply_v2`.
    """
    guard case .some(func) = sqlite()._sqlite3changeset_apply_v2 else:
        raise FunctionUnavailableError("sqlite3changeset_apply_v2")
    return func(db, nChangeSet, pChangeSet, xFilter, xConflict, pCtx, ppRebase, pnRebase, flags)


def sqlite3_commit_hook(
    db: MutPointer[sqlite3_connection, _],
    xCallback: Optional[MutExternalPointer[CommitHookCallbackFn]],
    pArg: Optional[MutPointer[NoneType, _]],
) -> Optional[MutExternalPointer[NoneType]]:
    """Commit And Rollback Notification Callbacks.

    This routine registers a callback function to be invoked whenever a
    transaction is committed. The callback can return non-zero to convert
    the commit into a rollback. This is useful for implementing custom
    constraints or synchronization logic.

    Passing `None` for `xCallback` unregisters any existing commit hook.

    Args:
        db: Database connection handle.
        xCallback: Callback function invoked before commit, or `None` to clear.
        pArg: User data pointer passed to callback, or `None`.

    Returns:
        Previously registered user data pointer or None if no previous callback was registered.
    """
    return sqlite()._sqlite3_commit_hook(db, xCallback, pArg)


def sqlite3_rollback_hook(
    db: MutPointer[sqlite3_connection, _],
    xCallback: Optional[MutExternalPointer[RollbackHookCallbackFn]],
    pArg: Optional[MutPointer[NoneType, _]],
) -> Optional[MutExternalPointer[NoneType]]:
    """Commit And Rollback Notification Callbacks.

    This routine registers a callback function to be invoked whenever a
    transaction is rolled back. The callback is invoked after the rollback
    has completed. This is useful for cleanup or logging purposes.

    Passing `None` for `xCallback` unregisters any existing rollback hook.

    Args:
        db: Database connection handle.
        xCallback: Callback function invoked after rollback, or `None` to clear.
        pArg: User data pointer passed to callback, or `None`.

    Returns:
        Previously registered user data pointer or None if no previous callback was registered.
    """
    return sqlite()._sqlite3_rollback_hook(db, xCallback, pArg)


def sqlite3_auto_extension(xEntryPoint: ExtensionEntrypointCallbackFn) -> c_int:
    """Register An Auto-Extension.

    This routine registers an extension entry point that is automatically
    invoked whenever a new database connection is created. The extension
    is loaded into each database connection that is created after the
    auto-extension is registered.

    Args:
        xEntryPoint: Extension initialization function.

    Returns:
        SQLITE_OK on success, or an error code on failure.
    """
    return sqlite()._sqlite3_auto_extension(xEntryPoint)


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
    return sqlite()._sqlite3_db_release_memory(db)


def sqlite3_cancel_auto_extension(xEntryPoint: ExtensionEntrypointCallbackFn) -> c_int:
    """Cancel An Auto-Extension.

    This routine unregisters an extension entry point that was previously
    registered using sqlite3_auto_extension(). The extension will no longer
    be automatically loaded into new database connections.

    Args:
        xEntryPoint: Extension initialization function to unregister.

    Returns:
        1 if the extension was found and canceled, 0 otherwise.
    """
    return sqlite()._sqlite3_cancel_auto_extension(xEntryPoint)


def sqlite3_reset_auto_extension() -> c_int:
    """Reset The Automatic Extension Loading.

    This routine disables all automatic extensions previously registered
    using sqlite3_auto_extension(). This is useful when shutting down
    the application or when you want to start fresh with a new set of
    auto-extensions.

    Returns:
        Always returns SQLITE_OK.
    """
    return sqlite()._sqlite3_reset_auto_extension()


def sqlite3_create_module_v2(
    db: MutPointer[sqlite3_connection, _],
    zName: ImmPointer[c_char, _],
    p: MutPointer[sqlite3_module, _],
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
        p: Pointer to the module implementation structure.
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
    guard case .some(func) = sqlite()._sqlite3_create_module_v2 else:
        raise FunctionUnavailableError("sqlite3_create_module_v2")
    return func(db, zName, p, pClientData, destructor_callback)


def sqlite3_blob_open(
    db: MutPointer[sqlite3_connection, _],
    zDb: ImmPointer[c_char, _],
    zTable: ImmPointer[c_char, _],
    zColumn: ImmPointer[c_char, _],
    iRow: Int64,
    flags: c_int,
    ppBlob: MutPointer[Optional[MutPointer[sqlite3_blob, _]], _],
) raises FunctionUnavailableError -> c_int:
    """Open A BLOB For Incremental I/O.

    This routine opens a handle to a BLOB located in row iRow, column
    zColumn, table zTable in database zDb. The BLOB can then be read
    or written using the incremental I/O routines. This is more efficient
    than loading the entire BLOB into memory at once.

    The flags parameter can be SQLITE_OPEN_READONLY to open the BLOB for
    reading only, or SQLITE_OPEN_READWRITE to open it for reading and writing.

    Args:
        db: Database connection handle.
        zDb: Name of the database containing the BLOB.
        zTable: Name of the table containing the BLOB.
        zColumn: Name of the column containing the BLOB.
        iRow: Row ID of the row containing the BLOB.
        flags: Open flags (SQLITE_OPEN_READONLY or SQLITE_OPEN_READWRITE).
        ppBlob: OUT: BLOB handle.

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_blob_open`.
    """
    guard case .some(func) = sqlite()._sqlite3_blob_open else:
        raise FunctionUnavailableError("sqlite3_blob_open")
    return func(
        db,
        zDb,
        zTable,
        zColumn,
        iRow,
        flags,
        ppBlob,
    )


def sqlite3_blob_reopen(pBlob: MutPointer[sqlite3_blob, _], iRow: Int64) raises FunctionUnavailableError -> c_int:
    """Move A BLOB Handle To A New Row.

    This routine moves an existing BLOB handle so that it points to a
    different row of the same database table. This is faster than closing
    and reopening the BLOB handle. The new row must contain a BLOB or
    TEXT value in the same column.

    Args:
        pBlob: BLOB handle to reposition.
        iRow: Row ID of the new row.

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_blob_reopen`.
    """
    guard case .some(func) = sqlite()._sqlite3_blob_reopen else:
        raise FunctionUnavailableError("sqlite3_blob_reopen")
    return func(pBlob, iRow)


def sqlite3_blob_close(pBlob: MutPointer[sqlite3_blob, _]) raises FunctionUnavailableError -> c_int:
    """Close A BLOB Handle.

    This routine closes a BLOB handle that was previously opened by
    sqlite3_blob_open(). Closing a BLOB handle commits any changes that
    were made to the BLOB using sqlite3_blob_write().

    Args:
        pBlob: BLOB handle to close.

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_blob_close`.
    """
    guard case .some(func) = sqlite()._sqlite3_blob_close else:
        raise FunctionUnavailableError("sqlite3_blob_close")
    return func(pBlob)


def sqlite3_blob_bytes(pBlob: ImmPointer[sqlite3_blob, _]) raises FunctionUnavailableError -> c_int:
    """Return The Size Of An Open BLOB.

    This routine returns the size in bytes of the BLOB accessible via
    the successfully opened BLOB handle. The size of the BLOB cannot
    change as long as the BLOB handle remains open.

    Args:
        pBlob: BLOB handle.

    Returns:
        Size of the BLOB in bytes.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_blob_bytes`.
    """
    guard case .some(func) = sqlite()._sqlite3_blob_bytes else:
        raise FunctionUnavailableError("sqlite3_blob_bytes")
    return func(pBlob)


def sqlite3_blob_read(
    pBlob: ImmPointer[sqlite3_blob, _], Z: MutOpaquePointer[_], N: c_int, iOffset: c_int
) raises FunctionUnavailableError -> c_int:
    """Read Data From A BLOB Incrementally.

    This routine reads N bytes of data from the BLOB into buffer Z,
    starting at offset iOffset within the BLOB. This is useful for
    reading large BLOBs in chunks rather than loading the entire BLOB
    into memory.

    Args:
        pBlob: BLOB handle.
        Z: Buffer to read data into.
        N: Number of bytes to read.
        iOffset: Offset within the BLOB to start reading.

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_blob_read`.
    """
    guard case .some(func) = sqlite()._sqlite3_blob_read else:
        raise FunctionUnavailableError("sqlite3_blob_read")
    return func(pBlob, Z, N, iOffset)


def sqlite3_blob_write(
    pBlob: MutPointer[sqlite3_blob, _], z: ImmOpaquePointer[_], n: c_int, iOffset: c_int
) raises FunctionUnavailableError -> c_int:
    """Write Data Into A BLOB Incrementally.

    This routine writes n bytes of data from buffer z into the BLOB,
    starting at offset iOffset within the BLOB. This is useful for
    writing large BLOBs in chunks. The BLOB handle must have been opened
    with the SQLITE_OPEN_READWRITE flag.

    Args:
        pBlob: BLOB handle.
        z: Buffer containing data to write.
        n: Number of bytes to write.
        iOffset: Offset within the BLOB to start writing.

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_blob_write`.
    """
    guard case .some(func) = sqlite()._sqlite3_blob_write else:
        raise FunctionUnavailableError("sqlite3_blob_write")
    return func(pBlob, z, n, iOffset)


def sqlite3_file_control(
    db: MutPointer[sqlite3_connection, _],
    zDbName: ImmPointer[c_char, _],
    op: c_int,
    pArg: MutOpaquePointer[_],
) -> c_int:
    """Low-Level Control Of Database Files.

    This routine provides a low-level interface to the VFS layer for
    performing file control operations. The op parameter specifies which
    operation to perform, and pArg is a pointer to operation-specific data.
    Common operations include SQLITE_FCNTL_LOCKSTATE, SQLITE_FCNTL_PERSIST_WAL,
    and SQLITE_FCNTL_CHUNK_SIZE.

    Args:
        db: Database connection handle.
        zDbName: Name of the database schema.
        op: Operation code.
        pArg: Operation-specific data pointer.

    Returns:
        SQLITE_OK on success, SQLITE_NOTFOUND if unknown op, or error code.
    """
    return sqlite()._sqlite3_file_control(db, zDbName, op, pArg)


def sqlite3_backup_init(
    pDest: MutPointer[sqlite3_connection, _],
    zDestName: ImmPointer[c_char, _],
    pSource: MutPointer[sqlite3_connection, _],
    zSourceName: ImmPointer[c_char, _],
) -> Optional[MutExternalPointer[sqlite3_backup]]:
    """Initialize A Backup Operation.

    This routine initializes a backup operation to copy the contents of
    one database into another. The backup can proceed incrementally using
    sqlite3_backup_step(). This is useful for creating backups without
    blocking the database for extended periods.

    Args:
        pDest: Destination database connection.
        zDestName: Name of destination database schema (e.g., "main").
        pSource: Source database connection.
        zSourceName: Name of source database schema.

    Returns:
        Backup handle, or None on error.
    """
    return sqlite()._sqlite3_backup_init(
        pDest,
        zDestName,
        pSource,
        zSourceName,
    )


def sqlite3_backup_step(p: MutPointer[sqlite3_backup, _], nPage: c_int) -> c_int:
    """Copy Up To nPage Pages.

    This routine copies up to nPage pages from the source database to the
    destination database. If nPage is negative, all remaining pages are
    copied. This routine can be called repeatedly to perform the backup
    incrementally.

    Args:
        p: Backup handle.
        nPage: Number of pages to copy (negative for all remaining).

    Returns:
        SQLITE_OK if complete, SQLITE_DONE if more to do, or error code.
    """
    return sqlite()._sqlite3_backup_step(p, nPage)


def sqlite3_backup_finish(p: MutPointer[sqlite3_backup, _]) -> c_int:
    """Finish A Backup Operation.

    This routine finishes a backup operation and releases all resources
    associated with the backup handle. This routine should be called even
    if the backup fails.

    Args:
        p: Backup handle.

    Returns:
        SQLITE_OK on success, or an error code on failure.
    """
    return sqlite()._sqlite3_backup_finish(p)


def sqlite3_backup_remaining(p: MutPointer[sqlite3_backup, _]) -> c_int:
    """Get Number Of Remaining Pages.

    This routine returns the number of pages still to be backed up at the
    conclusion of the most recent sqlite3_backup_step(). This can be used
    to track backup progress.

    Args:
        p: Backup handle.

    Returns:
        Number of pages remaining to backup.
    """
    return sqlite()._sqlite3_backup_remaining(p)


def sqlite3_backup_pagecount(p: MutPointer[sqlite3_backup, _]) -> c_int:
    """Get Total Number Of Pages.

    This routine returns the total number of pages in the source database
    at the conclusion of the most recent sqlite3_backup_step(). This can
    be used together with sqlite3_backup_remaining() to calculate backup
    progress.

    Args:
        p: Backup handle.

    Returns:
        Total number of pages in source database.
    """
    return sqlite()._sqlite3_backup_pagecount(p)


def sqlite3_unlock_notify(
    pBlocked: MutPointer[sqlite3_connection, _],
    xNotify: UnlockNotifyCallbackFn,
    pNotifyArg: MutOpaquePointer[_],
) raises FunctionUnavailableError -> c_int:
    """Unlock Notification.

    This routine registers a callback function that is invoked when a
    database connection that is currently blocked waiting for a lock
    becomes unblocked. This is useful for implementing custom deadlock
    detection and resolution strategies in multi-threaded applications.

    This interface is only available if SQLite is compiled with the
    SQLITE_ENABLE_UNLOCK_NOTIFY preprocessor symbol defined.

    Args:
        pBlocked: Database connection that may be blocked.
        xNotify: Callback function to invoke when unblocked.
        pNotifyArg: User data pointer passed to callback.

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_unlock_notify`.
    """
    guard case .some(func) = sqlite()._sqlite3_unlock_notify else:
        raise FunctionUnavailableError("sqlite3_unlock_notify")
    return func(pBlocked, xNotify, pNotifyArg)


def sqlite3_log(iErrCode: c_int, zFormat: ImmPointer[c_char, _]):
    """Error Logging Interface.

    This routine is used by SQLite internally to log error and warning
    messages. Applications can also use this interface to write messages
    to the SQLite error log. The format string and arguments follow
    printf conventions.

    Args:
        iErrCode: Error code associated with the message.
        zFormat: Printf-style format string.
    """
    sqlite()._sqlite3_log(iErrCode, zFormat)


def sqlite3_log(iErrCode: c_int, zFormat: ImmPointer[c_char, _], zArg: ImmPointer[c_char, _]):
    """Error Logging Interface, with one string argument for the format.

    Calls `sqlite3_log(iErrCode, zFormat, zArg)`, passing `zArg` as a
    variadic argument. Use it with `zFormat` set to `"%s"` to log a message
    verbatim, without SQLite reading `%` sequences in it as format directives.

    Args:
        iErrCode: Error code associated with the message.
        zFormat: Printf-style format string with a single `%s` directive.
        zArg: The string that `zFormat`'s directive refers to.
    """
    comptime if _VARIADIC_ARGS_ON_STACK:
        sqlite()._sqlite3_log(
            iErrCode,
            zFormat,
            _VARIADIC_PAD,
            _VARIADIC_PAD,
            _VARIADIC_PAD,
            _VARIADIC_PAD,
            _VARIADIC_PAD,
            _VARIADIC_PAD,
            zArg,
        )
    else:
        sqlite()._sqlite3_log(iErrCode, zFormat, zArg)


def sqlite3_wal_hook(
    db: MutPointer[sqlite3_connection, _],
    xCallback: Optional[MutExternalPointer[WALHookCallbackFn]],
    pArg: Optional[MutPointer[NoneType, _]],
) raises FunctionUnavailableError -> Optional[MutExternalPointer[NoneType]]:
    """Write-Ahead Log Commit Hook.

    This routine registers a callback function that is invoked each time
    data is committed to a write-ahead log (WAL). The callback can be
    used to trigger checkpoints or other actions when the WAL reaches
    a certain size.

    Args:
        db: Database connection handle.
        xCallback: Callback function invoked on WAL commits.
        pArg: User data pointer passed to callback.

    Returns:
        Previously registered user data pointer or None if no previous callback was registered.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_wal_hook`.
    """
    guard case .some(func) = sqlite()._sqlite3_wal_hook else:
        raise FunctionUnavailableError("sqlite3_wal_hook")
    return func(db, xCallback, pArg)


def sqlite3_wal_autocheckpoint(
    db: MutPointer[sqlite3_connection, _], N: c_int
) raises FunctionUnavailableError -> c_int:
    """Configure Automatic Checkpointing.

    This routine configures automatic checkpointing of the write-ahead log.
    A checkpoint is automatically invoked after N frames have been written
    to the WAL. Setting N to 0 or a negative value disables automatic
    checkpointing.

    Args:
        db: Database connection handle.
        N: Number of WAL frames before automatic checkpoint (0 to disable).

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_wal_autocheckpoint`.
    """
    guard case .some(func) = sqlite()._sqlite3_wal_autocheckpoint else:
        raise FunctionUnavailableError("sqlite3_wal_autocheckpoint")
    return func(db, N)


def sqlite3_wal_checkpoint(
    db: MutPointer[sqlite3_connection, _], zDb: Optional[ImmPointer[c_char, _]]
) raises FunctionUnavailableError -> c_int:
    """Checkpoint A Database.

    This routine runs a checkpoint operation on database zDb. A checkpoint
    transfers data from the write-ahead log back into the main database
    file. This is equivalent to calling sqlite3_wal_checkpoint_v2() with
    SQLITE_CHECKPOINT_PASSIVE mode.

    Args:
        db: Database connection handle.
        zDb: Name of the database schema to checkpoint (NULL for all).

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_wal_checkpoint`.
    """
    guard case .some(func) = sqlite()._sqlite3_wal_checkpoint else:
        raise FunctionUnavailableError("sqlite3_wal_checkpoint")
    return func(db, zDb)


def sqlite3_wal_checkpoint_v2(
    db: MutPointer[sqlite3_connection, _],
    zDb: Optional[ImmPointer[c_char, _]],
    eMode: c_int,
    pnLog: MutPointer[c_int, _],
    pnCkpt: MutPointer[c_int, _],
) raises FunctionUnavailableError -> c_int:
    """Checkpoint A Database (Version 2).

    This routine runs a checkpoint operation on database zDb with more
    control over the checkpoint behavior. The eMode parameter specifies
    the checkpoint mode:
    - SQLITE_CHECKPOINT_PASSIVE: Do as much as possible without blocking
    - SQLITE_CHECKPOINT_FULL: Block until checkpoint is complete
    - SQLITE_CHECKPOINT_RESTART: Like FULL, also reset the WAL
    - SQLITE_CHECKPOINT_TRUNCATE: Like RESTART, also truncate the WAL

    The pnLog and pnCkpt parameters receive the total number of frames
    in the WAL and the number of frames checkpointed, respectively.

    Args:
        db: Database connection handle.
        zDb: Name of the database schema to checkpoint (NULL for all).
        eMode: Checkpoint mode (PASSIVE, FULL, RESTART, or TRUNCATE).
        pnLog: OUT: Total frames in WAL after checkpoint (or None).
        pnCkpt: OUT: Frames checkpointed (or None).

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_wal_checkpoint_v2`.
    """
    guard case .some(func) = sqlite()._sqlite3_wal_checkpoint_v2 else:
        raise FunctionUnavailableError("sqlite3_wal_checkpoint_v2")
    return func(
        db,
        zDb,
        eMode,
        pnLog,
        pnCkpt,
    )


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
    guard case .some(func) = sqlite()._sqlite3_vtab_distinct else:
        raise FunctionUnavailableError("sqlite3_vtab_distinct")
    return func(pIdxInfo)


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
    guard case .some(func) = sqlite()._sqlite3_set_errmsg else:
        raise FunctionUnavailableError("sqlite3_set_errmsg")
    return func(db, errcode, zErrMsg)


def sqlite3_set_clientdata(
    db: MutPointer[sqlite3_connection, _],
    zName: ImmPointer[c_char, _],
    pData: Optional[MutPointer[NoneType, _]],
    xDestructor: Optional[ResultDestructorFn],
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
    guard case .some(func) = sqlite()._sqlite3_get_clientdata else:
        raise FunctionUnavailableError("sqlite3_get_clientdata")
    return func(db, zName)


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
    guard case .some(func) = sqlite()._sqlite3_declare_vtab else:
        raise FunctionUnavailableError("sqlite3_declare_vtab")
    return func(db, zSQL)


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
    guard case .some(func) = sqlite()._sqlite3_db_cacheflush else:
        raise FunctionUnavailableError("sqlite3_db_cacheflush")
    return func(db)


def sqlite3_serialize(
    db: MutPointer[sqlite3_connection, _],
    zSchema: ImmPointer[c_char, _],
    piSize: MutPointer[Int64, _],
    mFlags: c_uint,
) raises FunctionUnavailableError -> Optional[MutExternalPointer[c_uchar]]:
    """Serialize A Database.

    This routine returns a pointer to memory that is a serialization of
    the database. The serialization is a copy of the database in the
    standard SQLite file format. The size of the serialization is written
    to *piSize. The caller is responsible for freeing the memory using
    sqlite3_free().

    This interface is only available if SQLite is compiled with the
    SQLITE_ENABLE_DESERIALIZE preprocessor symbol defined.

    Args:
        db: Database connection handle.
        zSchema: Name of database schema to serialize (e.g., "main").
        piSize: OUT: Size of the serialization in bytes.
        mFlags: Flags controlling serialization behavior.

    Returns:
        Pointer to serialized database, or None on error.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_serialize`.
    """
    guard case .some(func) = sqlite()._sqlite3_serialize else:
        raise FunctionUnavailableError("sqlite3_serialize")
    return func(db, zSchema, piSize, mFlags)


def sqlite3_deserialize(
    db: MutPointer[sqlite3_connection, _],
    zSchema: ImmPointer[c_char, _],
    pData: MutPointer[c_uchar, _],
    szDb: Int64,
    szBuf: Int64,
    mFlags: c_uint,
) raises FunctionUnavailableError -> c_int:
    """Deserialize A Database.

    This routine causes a database connection to disconnect from database
    zSchema and then reopen zSchema as an in-memory database based on the
    serialization contained in pData. The serialization must be in the
    standard SQLite database file format.

    This interface is only available if SQLite is compiled with the
    SQLITE_ENABLE_DESERIALIZE preprocessor symbol defined.

    Args:
        db: Database connection handle.
        zSchema: Name of database schema to deserialize (e.g., "main").
        pData: Pointer to serialized database data.
        szDb: Size of the database in bytes.
        szBuf: Size of the buffer in bytes (>= szDb).
        mFlags: Flags controlling deserialization behavior.

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_deserialize`.
    """
    guard case .some(func) = sqlite()._sqlite3_deserialize else:
        raise FunctionUnavailableError("sqlite3_deserialize")
    return func(db, zSchema, pData, szDb, szBuf, mFlags)
