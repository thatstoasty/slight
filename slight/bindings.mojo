# """SQLite Bindings for Slight."""
# from std.ffi import c_char, c_int, c_uchar, c_uint, CStringSpan
# from std.memory import MutOpaquePointer, ImmOpaquePointer, MutPointer
# from std.pathlib import Path
# from slight.c.raw_bindings import _sqlite3, FunctionUnavailableError, _NULL_PTR, _NULL_C_STRING
# from slight.sqlite_buffer import SqliteMallocString
# from slight.ffi.types import (
#     AggFinalCallback,
#     AggStepCallback,
#     AuthCallbackFn,
#     ImmExternalPointer,
#     MutExternalPointer,
#     ResultDestructorFn,
#     ScalarFnCallback,
#     ExtensionEntrypointCallbackFn,
#     WindowInverseCallback,
#     WindowValueCallback,
#     TraceCallbackFn,
#     LogCallbackFn,
#     TraceV2CallbackFn,
#     ProfileCallbackFn,
#     QueryProgressCallbackFn,
#     CollationCompareCallbackFn,
#     CollationNeededCallbackFn,
#     UpdateHookCallbackFn,
#     PreupdateHookCallbackFn,
#     CommitHookCallbackFn,
#     RollbackHookCallbackFn,
#     CancelExtensionCallbackFn,
#     UnlockNotifyCallbackFn,
#     WALHookCallbackFn,
#     BusyHandlerCallbackFn,
#     MemoryAlarmCallbackFn,
#     sqlite3_backup,
#     sqlite3_blob,
#     sqlite3_changegroup,
#     sqlite3_changeset_iter,
#     sqlite3_session,
#     SessionTableFilterCallbackFn,
#     ChangeSetConflictCallbackFn,
#     sqlite3_connection,
#     sqlite3_context,
#     sqlite3_file,
#     sqlite3_index_info,
#     sqlite3_module,
#     sqlite3_snapshot,
#     sqlite3_stmt,
#     sqlite3_value,
#     SQLITE_TXN_NONE,
#     SQLITE_TXN_READ,
#     SQLITE_TXN_WRITE,
# )
# from slight.result import SqliteResult
# from slight.enums import DataType, DestructorHint, TextEncoding, StatementIsExplain, DatabaseReadOnly
# from slight.transaction import TransactionState
# from slight.flags import OpenFlag, PrepFlag


# # def _ptr_to_span(var ptr: ImmExternalPointer[NoneType]) -> Span[Byte, ImmUntrackedOrigin]:
# #     return Span(unsafe_from_ptr=ptr.unsafe_bitcast[Byte]())


# struct sqlite3(Movable):
#     """SQLite3 C API binding struct.

#     This struct provides a high-level interface to the SQLite3 C library
#     by dynamically loading the shared library and exposing the C functions
#     as Mojo methods. It handles the FFI (Foreign Function Interface) calls
#     to the underlying SQLite3 C implementation.
#     """

#     var lib: _sqlite3
#     """The loaded SQLite3 library instance."""

#     def __init__(out self):
#         """Initializes the sqlite3 struct by loading the SQLite3 library.

#         Returns:
#             An instance of the sqlite3 struct with the library loaded.
#         """
#         self.lib = _sqlite3()

#     def has_function(self, name: String) -> Bool:
#         """Returns whether the loaded SQLite library provides the given C API function.

#         Core functions are always present: the library fails to load without them. Functions that
#         are deprecated, depend on compile-time options (such as `sqlite3_load_extension` or
#         `sqlite3_unlock_notify`), or were added in recent SQLite versions may be missing. Using a
#         feature whose function is missing raises `FunctionUnavailableError`.

#         Optional functions are looked up once when the library loads, so checking one is a field
#         read rather than a symbol lookup.

#         Args:
#             name: The C function name, e.g. `"sqlite3_load_extension"`.

#         Returns:
#             True if the loaded library exports the function.
#         """
#         return self.lib.has_symbol(name)

#     def version(self) -> CStringSpan[ImmUntrackedOrigin]:
#         """Get the SQLite library version string.

#         Returns a pointer to a string containing the version of the SQLite
#         library that is running. This corresponds to the SQLITE_VERSION
#         string.

#         Returns:
#             StringSpan containing the SQLite version.
#         """
#         return CStringSpan(unsafe_from_ptr=self.lib.sqlite3_libversion())

#     def source_id(self) -> CStringSpan[ImmUntrackedOrigin]:
#         """Get the SQLite source ID.

#         Returns a pointer to a string containing the date and time of
#         the check-in (UTC) and a SHA1 hash of the entire source tree.

#         Returns:
#             StringSpan containing the SQLite source identifier.
#         """
#         return CStringSpan(unsafe_from_ptr=self.lib.sqlite3_sourceid())

#     def library_version_number(self) -> c_int:
#         """Get the SQLite library version number.

#         Returns an integer equal to SQLITE_VERSION_NUMBER. The version
#         number is in the format (X*1000000 + Y*1000 + Z) where X, Y, and Z
#         are the major, minor, and release numbers respectively.

#         Returns:
#             The SQLite library version as an integer.
#         """
#         return self.lib.sqlite3_libversion_number()

#     def test_thread_safety(self) -> SqliteResult:
#         """Test if the library is threadsafe.

#         Returns zero if and only if SQLite was compiled with mutexing code
#         omitted due to the SQLITE_THREADSAFE compile-time option being set to 0.

#         Returns:
#             Non-zero if SQLite is threadsafe, 0 if not threadsafe.
#         """
#         return self.lib.sqlite3_threadsafe()

#     def close[
#         conn_origin: MutOrigin, //
#     ](self, connection: MutPointer[sqlite3_connection, conn_origin]) -> SqliteResult:
#         """Closing A Database Connection.

#         * The `sqlite3_close()` and `sqlite3_close_v2()` routines are destructors
#         for the [sqlite3] object.
#         * Calls to `sqlite3_close()` and `sqlite3_close_v2()` return [SQLITE_OK] if
#         the [sqlite3] object is successfully destroyed and all associated
#         resources are deallocated.

#         Ideally, applications should [sqlite3_finalize | finalize] all
#         [prepared statements], [sqlite3_blob_close | close] all [BLOB handles], and
#         [sqlite3_backup_finish | finish] all [sqlite3_backup] objects associated
#         with the [sqlite3] object prior to attempting to close the object.
#         * If the database connection is associated with unfinalized prepared
#         statements, BLOB handlers, and/or unfinished sqlite3_backup objects then
#         `sqlite3_close()` will leave the database connection open and return
#         [SQLITE_BUSY].
#         * If `sqlite3_close_v2()` is called with unfinalized prepared
#         statements, unclosed BLOB handlers, and/or unfinished sqlite3_backups,
#         it returns [SQLITE_OK] regardless, but instead of deallocating the database
#         connection immediately, it marks the database connection as an unusable
#         "zombie" and makes arrangements to automatically deallocate the database
#         connection after all prepared statements are finalized, all BLOB handles
#         are closed, and all backups have finished. The `sqlite3_close_v2()` interface
#         is intended for use with host languages that are garbage collected, and
#         where the order in which destructors are called is arbitrary.

#         * If an [sqlite3] object is destroyed while a transaction is open,
#         the transaction is automatically rolled back.

#         The C parameter to [sqlite3_close(C)] and [sqlite3_close_v2(C)]
#         must be either a NULL
#         pointer or an [sqlite3] object pointer obtained
#         from [sqlite3_open()], [sqlite3_open16()], or
#         [sqlite3_open_v2()], and not previously closed.
#         * Calling `sqlite3_close()` or `sqlite3_close_v2()` with a NULL pointer
#         argument is a harmless no-op.

#         Args:
#             connection: The database connection to close.

#         Returns:
#             [SQLITE_OK] on success, or an error code on failure.
#         """
#         return self.lib.sqlite3_close(connection)

#     def configure_sqlite(self, op: c_int) -> SqliteResult:
#         """Configure The SQLite Library.

#         The sqlite3_config() interface is used to make global configuration
#         changes to SQLite in order to tune SQLite to the specific needs of
#         the application. The default configuration is recommended for most
#         applications, but advanced applications may wish to fine-tune SQLite.

#         The sqlite3_config() interface is not threadsafe. The application
#         must ensure that no other SQLite interfaces are invoked by other
#         threads while sqlite3_config() is running. Furthermore, sqlite3_config()
#         may only be invoked prior to library initialization using
#         sqlite3_initialize() or after shutdown by sqlite3_shutdown().

#         Args:
#             op: Configuration option to set (e.g., SQLITE_CONFIG_SINGLETHREAD).

#         Returns:
#             SQLITE_OK on success, or an error code on failure.
#         """
#         return self.lib.sqlite3_config(op)

#     def configure_database_connection[
#         conn_origin: MutOrigin, //
#     ](self, db: MutPointer[sqlite3_connection, conn_origin], op: c_int) -> SqliteResult:
#         """Configure Database Connection Options.

#         The sqlite3_db_config() interface is used to make configuration
#         changes to a database connection. The interface is similar to
#         sqlite3_config() except that the changes apply to a single database
#         connection specified in the first argument.

#         The sqlite3_db_config() interface should only be used immediately
#         after creating the database connection using sqlite3_open() or its
#         variants, and before the database connection is used to prepare
#         and execute SQL statements.

#         Args:
#             db: Database connection handle.
#             op: Configuration option to set (e.g., SQLITE_DBCONFIG_ENABLE_FKEY).

#         Returns:
#             SQLITE_OK on success, or an error code on failure.
#         """
#         return self.lib.sqlite3_db_config(db, op)

#     def db_config_int[
#         conn_origin: MutOrigin, //
#     ](self, db: MutPointer[sqlite3_connection, conn_origin], op: c_int, value: c_int) -> Tuple[SqliteResult, c_int]:
#         """Reads or sets a `sqlite3_db_config` option that takes `int, int*` (the on/off options).

#         Args:
#             db: Database connection handle.
#             op: The `SQLITE_DBCONFIG_*` option.
#             value: The new value, or -1 to read the current value without changing it.

#         Returns:
#             The result code, and the option's value after the call.
#         """
#         var out = c_int(0)
#         var rc = self.lib.sqlite3_db_config_int(
#             db, op, value, MutExternalPointer[c_int](unsafe_from_address=Int(Pointer(to=out)))
#         )
#         return (SqliteResult(rc), out)

#     def extended_result_codes[
#         conn_origin: MutOrigin, //
#     ](self, db: MutPointer[sqlite3_connection, conn_origin], onoff: c_int) -> SqliteResult:
#         """Enable Or Disable Extended Result Codes.

#         The sqlite3_extended_result_codes() routine enables or disables the
#         extended result codes feature of SQLite. The extended result codes
#         are disabled by default for historical compatibility reasons.

#         When extended result codes are enabled, SQLite will return more
#         specific error codes that provide additional information about
#         the nature of an error. For example, instead of just returning
#         SQLITE_IOERR, SQLite might return SQLITE_IOERR_READ, SQLITE_IOERR_WRITE,
#         SQLITE_IOERR_FSYNC, etc.

#         Args:
#             db: Database connection handle.
#             onoff: Enable extended codes if non-zero, disable if zero.

#         Returns:
#             SQLITE_OK on success, or an error code on failure.
#         """
#         return self.lib.sqlite3_extended_result_codes(db, onoff)

#     def last_insert_rowid[conn_origin: ImmOrigin, //](self, db: ImmPointer[sqlite3_connection, conn_origin]) -> Int64:
#         """Last Insert Rowid.

#         Each entry in most SQLite tables has a unique 64-bit signed integer key
#         called the "rowid". This function returns the rowid of the most recent
#         successful INSERT into the database from the database connection shown
#         in the first argument.

#         Args:
#             db: Database connection handle.

#         Returns:
#             The rowid of the most recent INSERT, or 0 if no INSERTs have been performed.
#         """
#         return self.lib.sqlite3_last_insert_rowid(db)

#     def changes[conn_origin: MutOrigin, //](self, db: MutPointer[sqlite3_connection, conn_origin]) -> Int32:
#         """Count The Number of Rows Modified.

#         This function returns the number of rows modified, inserted or deleted
#         by the most recently completed INSERT, UPDATE, or DELETE statement on
#         the database connection specified in the first argument.

#         Args:
#             db: Database connection handle.

#         Returns:
#             Number of rows changed by the most recent INSERT, UPDATE, or DELETE.
#         """
#         return self.lib.sqlite3_changes(db)

#     def changes64[conn_origin: ImmOrigin, //](self, db: ImmPointer[sqlite3_connection, conn_origin]) -> Int64:
#         """Count The Number of Rows Modified (64-bit).

#         This function works the same as sqlite3_changes() except that it
#         returns the count as a 64-bit signed integer. This routine can
#         return accurate change counts even when more than 2 billion rows
#         are modified.

#         The sqlite3_changes64() function returns the number of rows modified,
#         inserted or deleted by the most recently completed INSERT, UPDATE,
#         or DELETE statement on the database connection specified in the
#         first argument.

#         Args:
#             db: Database connection handle.

#         Returns:
#             Number of rows changed by the most recent INSERT, UPDATE, or DELETE
#             as a 64-bit signed integer.
#         """
#         return self.lib.sqlite3_changes64(db)

#     def total_changes[
#         conn_origin: MutOrigin, //
#     ](self, db: MutPointer[sqlite3_connection, conn_origin]) -> SqliteResult:
#         """Count The Total Number of Rows Modified.

#         This function returns the total number of rows inserted, modified or
#         deleted by all INSERT, UPDATE or DELETE statements completed since
#         the database connection was opened, including those executed as part
#         of trigger programs.

#         Changes made as part of foreign key actions are not counted separately,
#         nor are changes made by executing individual SQL statements within
#         a trigger program.

#         Args:
#             db: Database connection handle.

#         Returns:
#             Total number of rows changed since the database connection was opened.
#         """
#         return self.lib.sqlite3_total_changes(db)

#     def total_changes64[conn_origin: ImmOrigin, //](self, db: ImmPointer[sqlite3_connection, conn_origin]) -> Int64:
#         """Count The Total Number of Rows Modified (64-bit).

#         This function works the same as sqlite3_total_changes() except that it
#         returns the count as a 64-bit signed integer. This routine can return
#         accurate change counts even when more than 2 billion rows have been
#         modified in total.

#         This function returns the total number of rows inserted, modified or
#         deleted by all INSERT, UPDATE or DELETE statements completed since
#         the database connection was opened, including those executed as part
#         of trigger programs.

#         Args:
#             db: Database connection handle.

#         Returns:
#             Total number of rows changed since the database connection was opened
#             as a 64-bit signed integer.
#         """
#         return self.lib.sqlite3_total_changes64(db)

#     def interrupt[conn_origin: MutOrigin, //](self, db: MutPointer[sqlite3_connection, conn_origin]):
#         """Interrupt A Long-Running Query.

#         This routine causes any pending database operation to abort and
#         return at its earliest opportunity. This routine is typically
#         called in response to a user action such as pressing "Cancel"
#         or Ctrl+C where the user wants a long query operation to halt
#         immediately.

#         It is safe to call this routine from a thread different from the
#         thread that is currently running the database operation. But it
#         is not safe to call this routine with a database connection that
#         is closed or might close before sqlite3_interrupt() returns.

#         Args:
#             db: Database connection handle.
#         """
#         self.lib.sqlite3_interrupt(db)

#     def is_interrupted[
#         conn_origin: ImmOrigin, //
#     ](self, db: ImmPointer[sqlite3_connection, conn_origin]) raises FunctionUnavailableError -> Bool:
#         """Test To See If An Interrupt Is Pending.

#         This routine returns 1 if sqlite3_interrupt() has been called
#         on the database connection and the interrupt is still pending,
#         or 0 otherwise. This routine does not clear the interrupt flag.

#         This routine is intended to be called from within SQL functions
#         or virtual table methods to check whether the current SQL statement
#         should be interrupted.

#         Args:
#             db: Database connection handle.

#         Returns:
#             1 if an interrupt is pending, 0 otherwise.

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_is_interrupted`.
#         """
#         return self.lib.sqlite3_is_interrupted(db) == 1

#     def busy_handler[
#         conn_origin: MutOrigin, arg_origin: MutOrigin, //
#     ](
#         self,
#         db: MutPointer[sqlite3_connection, conn_origin],
#         callback: BusyHandlerCallbackFn,
#         arg: MutOpaquePointer[arg_origin],
#     ) -> SqliteResult:
#         """Set A Busy Handler.

#         This routine sets a callback function that is invoked when an attempt is made
#         to access a database table that is locked by another thread or process. The
#         callback is invoked with a copy of the user data pointer provided in the
#         third argument and the number of times that the access has been retried as
#         the second argument. If the callback returns zero, the access is denied and
#         the sqlite3_busy_handler() routine returns [SQLITE_BUSY]. If the callback
#         returns non-zero, the access is retried. If the callback continues to return
#         non-zero and the access is retried more than 100 times, sqlite3_busy_handler()
#         returns [SQLITE_BUSY] to prevent an infinite loop.

#         Parameters:
#             arg_origin: The origin of the user data pointer passed to the callback.

#         Args:
#             db: Database connection handle.
#             callback: User-defined callback function to handle busy events.
#             arg: User data pointer passed to the callback.

#         Returns:
#             [SQLITE_OK] on success, or an error code on failure.
#         """
#         return self.lib.sqlite3_busy_handler(db, callback, arg)

#     def busy_timeout[
#         conn_origin: MutOrigin, //
#     ](self, db: MutPointer[sqlite3_connection, conn_origin], ms: c_int) -> SqliteResult:
#         """Set A Busy Timeout.

#         This routine sets a busy handler that sleeps for a specified amount of time
#         when a table is locked.

#         Args:
#             db: Database connection.
#             ms: Timeout in milliseconds.

#         Returns:
#             Result code (SQLITE_OK on success).
#         """
#         return self.lib.sqlite3_busy_timeout(db, ms)

#     def malloc64(self, size: UInt64) -> Optional[MutExternalPointer[NoneType]]:
#         """Allocate Memory (64-bit).

#         This routine allocates memory using SQLite's memory allocation subsystem.

#         Args:
#             size: Number of bytes to allocate.

#         Returns:
#             Pointer to allocated memory or NULL on failure.
#         """
#         return self.lib.sqlite3_malloc64(size)

#     def free(self, ptr: MutExternalPointer[NoneType]):
#         """Free Memory.

#         This routine frees memory that was obtained from malloc64.

#         Args:
#             ptr: Pointer to memory to free.
#         """
#         self.lib.sqlite3_free(ptr)

#     def msize(self, ptr: MutExternalPointer[NoneType]) -> UInt64:
#         """Memory Size.

#         This routine returns the size of a memory allocation obtained from malloc64.

#         Args:
#             ptr: Pointer to allocated memory.

#         Returns:
#             Size of the allocation in bytes.
#         """
#         return self.lib.sqlite3_msize(ptr)

#     def set_authorizer[
#         userdata_origin: MutOrigin,
#         conn_origin: MutOrigin,
#         //,
#         auth_callback: AuthCallbackFn,
#     ](
#         self, db: MutPointer[sqlite3_connection, conn_origin], pUserData: MutOpaquePointer[userdata_origin]
#     ) raises FunctionUnavailableError -> SqliteResult:
#         """Register An Authorizer Callback.

#         This routine registers a callback function to be invoked by SQLite whenever
#         it tries to access a database or perform certain operations. The callback
#         can approve, deny, or ignore the action.

#         Parameters:
#             userdata_origin: The origin of the user data pointer passed to the callback.
#             auth_callback: The callback function that SQLite will invoke for authorization checks.

#         Args:
#             db: Database connection.
#             pUserData: User data pointer passed to the callback.

#         Returns:
#             Result code (SQLITE_OK on success).

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_set_authorizer`.
#         """
#         return self.lib.sqlite3_set_authorizer[auth_callback](db, pUserData)

#     def remove_authorizer[
#         conn_origin: MutOrigin, //
#     ](self, db: MutPointer[sqlite3_connection, conn_origin]) raises FunctionUnavailableError -> SqliteResult:
#         """Register An Authorizer Callback.

#         This routine registers a callback function to be invoked by SQLite whenever
#         it tries to access a database or perform certain operations. The callback
#         can approve, deny, or ignore the action.

#         Args:
#             db: Database connection.

#         Returns:
#             Result code (SQLITE_OK on success).

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 is missing a C function this needs.
#         """
#         return self.lib.sqlite3_remove_authorizer(db)

#     def trace[
#         arg_origin: MutOrigin, conn_origin: MutOrigin, //
#     ](
#         self,
#         db: MutPointer[sqlite3_connection, conn_origin],
#         xTrace: TraceCallbackFn,
#         pArg: MutOpaquePointer[arg_origin],
#     ) raises FunctionUnavailableError -> Optional[MutExternalPointer[NoneType]]:
#         """Register A Trace Callback (Deprecated).

#         This routine registers a callback function to be invoked for each SQL
#         statement as it is executed. This function is deprecated - use trace_v2 instead.

#         Parameters:
#             arg_origin: The origin of the user data pointer passed to the callback.

#         Args:
#             db: Database connection.
#             xTrace: Callback function invoked for each SQL statement.
#             pArg: User data pointer passed to callback.

#         Returns:
#             Pointer to the previous trace callback data.

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_trace`.
#         """
#         return self.lib.sqlite3_trace(db, xTrace, pArg)

#     def profile[
#         arg_origin: MutOrigin, conn_origin: MutOrigin, //
#     ](
#         self,
#         db: MutPointer[sqlite3_connection, conn_origin],
#         xProfile: ProfileCallbackFn,
#         pArg: MutOpaquePointer[arg_origin],
#     ) raises FunctionUnavailableError -> Optional[MutExternalPointer[NoneType]]:
#         """Register A Profile Callback (Deprecated).

#         This routine registers a callback function to be invoked when each SQL
#         statement finishes, providing execution time information. This function
#         is deprecated - use trace_v2 instead.

#         Parameters:
#             arg_origin: The origin of the user data pointer passed to the callback.

#         Args:
#             db: Database connection.
#             xProfile: Callback function invoked when statements finish.
#             pArg: User data pointer passed to callback.

#         Returns:
#             Pointer to the previous profile callback data.

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_profile`.
#         """
#         return self.lib.sqlite3_profile(db, xProfile, pArg)

#     def trace_v2[
#         conn_origin: MutOrigin, //
#     ](
#         self,
#         db: MutPointer[sqlite3_connection, conn_origin],
#         uMask: UInt32,
#         xCallback: TraceV2CallbackFn,
#         pCtx: Optional[MutExternalPointer[NoneType]],
#     ) -> SqliteResult:
#         """Register A Trace Callback (Version 2).

#         This routine registers a callback function to be invoked for various
#         tracing events based on the mask parameter.

#         Args:
#             db: Database connection.
#             uMask: Bitmask of trace events to monitor.
#             xCallback: Callback function invoked for trace events.
#             pCtx: User data pointer passed to callback.

#         Returns:
#             Result code (SQLITE_OK on success).
#         """
#         return self.lib.sqlite3_trace_v2(db, uMask, xCallback, pCtx)

#     def progress_handler[
#         arg_origin: MutOrigin, conn_origin: MutOrigin, //
#     ](
#         self,
#         db: MutPointer[sqlite3_connection, conn_origin],
#         nOps: c_int,
#         xProgress: QueryProgressCallbackFn,
#         pArg: MutOpaquePointer[arg_origin],
#     ) raises FunctionUnavailableError:
#         """Register A Progress Callback.

#         This routine registers a callback function to be invoked periodically
#         during long-running operations. The callback can be used to provide
#         progress feedback or to interrupt the operation.

#         Parameters:
#             arg_origin: The origin of the user data pointer passed to the callback.

#         Args:
#             db: Database connection.
#             nOps: Number of virtual machine instructions between callbacks.
#             xProgress: Callback function invoked periodically.
#             pArg: User data pointer passed to callback.

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_progress_handler`.
#         """
#         self.lib.sqlite3_progress_handler(db, nOps, xProgress, pArg)

#     def open_v2[
#         db_origin: MutOrigin, conn_origin: MutOrigin, //
#     ](
#         self,
#         mut filename: String,
#         ppDb: MutPointer[Optional[MutPointer[sqlite3_connection, conn_origin]], db_origin],
#         flags: OpenFlag,
#         var zVfs: Optional[String] = None,
#     ) -> SqliteResult:
#         """Open A Database Connection with specified flags and VFS.

#         This routine opens a connection to an SQLite database file and returns
#         a database connection object. This is the preferred method for opening
#         database connections as it allows specification of behavior flags and
#         a custom VFS module.

#         The flags parameter controls various aspects of database connection:
#         - SQLITE_OPEN_READONLY: open read-only
#         - SQLITE_OPEN_READWRITE: open for reading and writing
#         - SQLITE_OPEN_CREATE: create database if it doesn't exist
#         - SQLITE_OPEN_URI: interpret filename as URI
#         - SQLITE_OPEN_MEMORY: open as in-memory database
#         - SQLITE_OPEN_NOMUTEX: disable connection mutexing
#         - SQLITE_OPEN_FULLMUTEX: enable connection mutexing
#         - SQLITE_OPEN_SHAREDCACHE: enable shared cache mode
#         - SQLITE_OPEN_PRIVATECACHE: disable shared cache mode

#         Args:
#             filename: Database filename (UTF-8 encoded).
#             ppDb: OUT: SQLite db handle.
#             flags: Behavior control flags.
#             zVfs: Name of VFS module to use (NULL for default).

#         Returns:
#             SQLITE_OK on success, or an error code on failure.
#         """
#         if zVfs:
#             return self.lib.sqlite3_open_v2(
#                 filename.as_c_string_span().ptr(), ppDb, flags.value, zVfs.value().as_c_string_span().ptr()
#             )
#         else:
#             return self.lib.sqlite3_open_v2(filename.as_c_string_span().ptr(), ppDb, flags.value)

#     def errcode[conn_origin: ImmOrigin, //](self, db: ImmPointer[sqlite3_connection, conn_origin]) -> SqliteResult:
#         """Retrieve the most recent error code for a database connection.

#         This function returns the numeric result code or extended result code
#         for the most recent failed SQLite call associated with a database connection.
#         If a prior API call failed but the most recent API call succeeded, this
#         function returns SQLITE_OK.

#         Args:
#             db: Database connection handle.

#         Returns:
#             Most recent error code (SQLITE_OK if no error).
#         """
#         return self.lib.sqlite3_errcode(db)

#     def extended_errcode[
#         conn_origin: ImmOrigin, //
#     ](self, db: ImmPointer[sqlite3_connection, conn_origin]) -> SqliteResult:
#         """Retrieve the most recent extended error code for a database connection.

#         This function returns the extended result code for the most recent
#         failed SQLite call associated with a database connection. Extended
#         result codes provide additional information about error conditions
#         beyond the basic result codes.

#         Args:
#             db: Database connection handle.

#         Returns:
#             Most recent extended error code.
#         """
#         return self.lib.sqlite3_extended_errcode(db)

#     def errmsg[
#         conn_origin: ImmOrigin, //
#     ](self, db: ImmPointer[sqlite3_connection, conn_origin]) -> Optional[CStringSpan[ImmUntrackedOrigin]]:
#         """Retrieve the English-language error message for the most recent error.

#         This function returns a pointer to a UTF-8 encoded error message
#         describing the most recent failed SQLite call associated with a
#         database connection. The error string persists until the next
#         SQLite call, at which point it may be overwritten.

#         Args:
#             db: Database connection handle.

#         Returns:
#             Optional error message.
#         """
#         return self.lib.sqlite3_errmsg(db).map(_c_char_ptr_to_string_span)

#     def errstr(self, e: c_int) -> Optional[CStringSpan[ImmUntrackedOrigin]]:
#         """Retrieve the English-language text for a result code.

#         This function returns a pointer to a UTF-8 encoded string that
#         describes the result code value passed in the argument. Unlike
#         sqlite3_errmsg(), this function returns a generic description
#         of the error code rather than information about a specific error
#         that occurred in a database connection.

#         Args:
#             e: Result code value.

#         Returns:
#             Optional descriptive text for the result code.
#             If None is returned, then it's typically due to:
#             * Invalid Result Code: The value passed to `sqlite3_errstr` is not recognized by the current version of SQLite as a valid error or result code.
#             * No Error Available: No error message is currently available for that database connection.
#         """
#         return self.lib.sqlite3_errstr(e).map(_c_char_ptr_to_string_span)

#     def error_offset[
#         conn_origin: MutOrigin, //
#     ](self, db: MutPointer[sqlite3_connection, conn_origin]) raises FunctionUnavailableError -> Optional[c_int]:
#         """Get byte offset of SQL error.

#         This function returns the byte offset into the SQL text of the most
#         recent SQL statement that resulted in an error. The byte offset is
#         measured from the beginning of the SQL statement and is zero-based.
#         If there is no error, or if the error is not associated with a
#         particular offset in the SQL text, this function returns -1.

#         Args:
#             db: Database connection handle.

#         Returns:
#             Byte offset of error in SQL text, or None if not applicable.

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_error_offset`.
#         """
#         return self.lib.sqlite3_error_offset(db)

#     def limit[
#         conn_origin: ImmOrigin, //
#     ](self, db: ImmPointer[sqlite3_connection, conn_origin], id: c_int, newVal: c_int) -> c_int:
#         """Set or retrieve run-time limits on database connection.

#         This function allows applications to impose limits on various
#         operations that can consume significant memory, time, or other
#         resources. It can both set new limits and query current limits.

#         Common limit categories include:
#         - SQLITE_LIMIT_LENGTH: maximum length of strings or BLOB
#         - SQLITE_LIMIT_SQL_LENGTH: maximum length of SQL statements
#         - SQLITE_LIMIT_COLUMN: maximum number of columns in a table
#         - SQLITE_LIMIT_EXPR_DEPTH: maximum depth of expression tree
#         - SQLITE_LIMIT_COMPOUND_SELECT: maximum terms in compound SELECT
#         - SQLITE_LIMIT_VDBE_OP: maximum number of VDBE opcodes
#         - SQLITE_LIMIT_FUNCTION_ARG: maximum number of function arguments
#         - SQLITE_LIMIT_ATTACHED: maximum number of attached databases
#         - SQLITE_LIMIT_LIKE_PATTERN_LENGTH: maximum length of LIKE pattern
#         - SQLITE_LIMIT_VARIABLE_NUMBER: maximum parameter index
#         - SQLITE_LIMIT_TRIGGER_DEPTH: maximum trigger recursion depth
#         - SQLITE_LIMIT_WORKER_THREADS: maximum number of worker threads

#         Args:
#             db: Database connection handle.
#             id: Limit category identifier.
#             newVal: New limit value (-1 to query current value without changing).

#         Returns:
#             Previous limit value.
#         """
#         return self.lib.sqlite3_limit(db, id, newVal)

#     def prepare_v2[
#         origin: ImmOrigin, conn_origin: MutOrigin, //
#     ](
#         self,
#         db: MutPointer[sqlite3_connection, conn_origin],
#         mut zSql: String,
#         nByte: c_int,
#         mut ppStmt: MutExternalPointer[sqlite3_stmt],
#         mut pzTail: ImmPointer[c_char, origin],
#     ) -> SqliteResult:
#         """Compile an SQL statement into a prepared statement object (Version 2).

#         This function compiles SQL text into a prepared statement object that
#         can be executed using sqlite3_step() and other prepared statement APIs.
#         This is the recommended version for most applications, as it provides
#         better error handling and performance compared to the original
#         sqlite3_prepare() function.

#         Parameters:
#             origin: The origin of the pzTail pointer.

#         Args:
#             db: Database connection handle.
#             zSql: UTF-8 encoded SQL statement text.
#             nByte: Maximum length of zSql in bytes (or -1 for null-terminated).
#             ppStmt: OUT: Compiled prepared statement object.
#             pzTail: OUT: Pointer to unused portion of zSql (or NULL).

#         Returns:
#             SQLITE_OK on success, or an error code on failure.
#         """
#         return self.lib.sqlite3_prepare_v2(
#             db, zSql.as_c_string_span().ptr(), nByte, Pointer(to=ppStmt), Pointer(to=pzTail)
#         )

#     def prepare_v3[
#         conn_origin: MutOrigin, sql: ImmOrigin, tail: MutOrigin, //
#     ](
#         self,
#         db: MutPointer[sqlite3_connection, conn_origin],
#         zSql: ImmPointer[c_char, sql],
#         nByte: c_int,
#         prepFlags: UInt32,
#         mut ppStmt: Optional[MutExternalPointer[sqlite3_stmt]],
#         pzTail: MutPointer[ImmPointer[c_char, origin=sql], tail],
#     ) -> SqliteResult:
#         """Compile an SQL statement into a prepared statement object (Version 3).

#         This function is an enhanced version of sqlite3_prepare_v2() that allows
#         additional preparation flags to be specified. It provides more control over
#         the preparation process and can be used for advanced use cases.

#         Parameters:
#             sql: The origin of the zSql pointer.
#             tail: The origin of the pzTail pointer.

#         Args:
#             db: Database connection handle.
#             zSql: UTF-8 encoded SQL statement text.
#             nByte: Maximum length of zSql in bytes (or -1 for null-terminated).
#             prepFlags: Preparation flags (e.g., SQLITE_PREPARE_PERSISTENT).
#             ppStmt: Compiled prepared statement object.
#             pzTail: Pointer to unused portion of zSql (or NULL).

#         Returns:
#             SQLITE_OK on success, or an error code on failure.
#         """
#         return self.lib.sqlite3_prepare_v3(db, zSql, nByte, prepFlags, Pointer(to=ppStmt), pzTail)

#     def sql[
#         stmt_origin: ImmOrigin, //
#     ](self, pStmt: ImmPointer[sqlite3_stmt, stmt_origin]) -> Optional[CStringSpan[ImmUntrackedOrigin]]:
#         """Retrieve the SQL text of a prepared statement.

#         Returns a pointer to a copy of the UTF-8 SQL text used to create the
#         prepared statement if that statement was compiled using sqlite3_prepare_v2()
#         or its variants.

#         Args:
#             pStmt: Pointer to the prepared statement.

#         Returns:
#             Pointer to the SQL text used to create the statement.
#         """
#         return self.lib.sqlite3_sql(pStmt).map(_c_char_ptr_to_string_span)

#     def expanded_sql[
#         stmt_origin: ImmOrigin, //
#     ](self, pStmt: ImmPointer[sqlite3_stmt, stmt_origin]) -> Optional[SqliteMallocString]:
#         """Retrieve SQL with bound parameters expanded.

#         Returns a pointer to a UTF-8 string containing the SQL text of the
#         prepared statement with bound parameters expanded inline. This is useful
#         for debugging and logging purposes.

#         Args:
#             pStmt: Pointer to the prepared statement.

#         Returns:
#             A String wrapper around a pointer to the expanded SQL text, or None if the expanded SQL string
#             could not be allocated by sqlite due to an OOM error
#             or if the result would exceed the maximum string length determined by the `SQLITE_LIMIT_LENGTH`.
#         """
#         return self.lib.sqlite3_expanded_sql(pStmt).map(_ptr_to_sqlite_malloc_string)

#     def stmt_readonly[stmt_origin: ImmOrigin, //](self, pStmt: ImmPointer[sqlite3_stmt, stmt_origin]) -> Bool:
#         """Determine if a prepared statement is read-only.

#         Returns true (non-zero) if and only if the prepared statement makes
#         no direct changes to the content of the database file. Note that
#         application-defined SQL functions or virtual tables might change
#         the database indirectly as a side effect.

#         Args:
#             pStmt: Pointer to the prepared statement.

#         Returns:
#             Non-zero if the statement is read-only, zero if it writes.
#         """
#         return self.lib.sqlite3_stmt_readonly(pStmt) != 0

#     def stmt_isexplain[
#         stmt_origin: ImmOrigin, //
#     ](self, pStmt: ImmPointer[sqlite3_stmt, stmt_origin]) raises FunctionUnavailableError -> StatementIsExplain:
#         """Determine If A Prepared Statement Is An EXPLAIN.

#         This routine returns 1 if the prepared statement is an EXPLAIN statement,
#         or 2 if the statement is an EXPLAIN QUERY PLAN. It returns 0 if the
#         statement is an ordinary statement or a NULL pointer.

#         Args:
#             pStmt: Pointer to the prepared statement.

#         Returns:
#             1 for EXPLAIN, 2 for EXPLAIN QUERY PLAN, 0 otherwise.

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_stmt_isexplain`.
#         """
#         var state = self.lib.sqlite3_stmt_isexplain(pStmt)
#         if state == 0:
#             return StatementIsExplain.other
#         elif state == 1:
#             return StatementIsExplain.explain
#         else:
#             # TODO: sqlite should return only 2 here, not going to try handling the case
#             # where sqlite returns an invalid value, for now.
#             return StatementIsExplain.explain_query_plan

#     def stmt_busy(self, pStmt: MutExternalPointer[sqlite3_stmt]) -> Bool:
#         """Determine If A Prepared Statement Has Been Reset.

#         This routine returns true (non-zero) if the prepared statement has
#         been stepped at least once using sqlite3_step() but has not run to
#         completion and/or has not been reset using sqlite3_reset(). This
#         function is useful for detecting if a statement is currently active.

#         Args:
#             pStmt: Pointer to the prepared statement.

#         Returns:
#             Non-zero if the statement is busy, zero if it is not.
#         """
#         return self.lib.sqlite3_stmt_busy(pStmt) != 0

#     def bind_blob64[
#         value_origin: ImmOrigin, stmt_origin: MutOrigin, //
#     ](
#         self,
#         pStmt: MutPointer[sqlite3_stmt, stmt_origin],
#         idx: c_int,
#         value: ImmOpaquePointer[value_origin],
#         n: UInt64,
#         destructor_callback: ResultDestructorFn,
#     ) -> SqliteResult:
#         """Binding Values To Prepared Statements - BLOB (64-bit).

#         This routine binds a BLOB value to a parameter in a prepared statement.
#         The parameter is identified by its index (1-based). This version accepts
#         a 64-bit length value for BLOBs larger than 2GB.

#         Parameters:
#             value_origin: The origin of the BLOB data pointer.

#         Args:
#             pStmt: Prepared statement.
#             idx: Index of the parameter (1-based).
#             value: Pointer to the BLOB data.
#             n: Number of bytes in the BLOB.
#             destructor_callback: Destructor callback for the BLOB data.

#         Returns:
#             SQLITE_OK on success, or an error code on failure.
#         """
#         return self.lib.sqlite3_bind_blob64(pStmt, idx, value, n, destructor_callback)

#     def bind_double[
#         stmt_origin: MutOrigin, //
#     ](self, pStmt: MutPointer[sqlite3_stmt, stmt_origin], idx: c_int, value: Float64) -> SqliteResult:
#         """Binding Values To Prepared Statements - REAL.

#         This routine binds a floating point value to a parameter in a prepared statement.
#         The parameter is identified by its index (1-based).

#         Args:
#             pStmt: Prepared statement.
#             idx: Index of the parameter (1-based).
#             value: The floating point value to bind.

#         Returns:
#             SQLITE_OK on success, or an error code on failure.
#         """
#         return self.lib.sqlite3_bind_double(pStmt, idx, value)

#     def bind_int64[
#         stmt_origin: MutOrigin, //
#     ](self, pStmt: MutPointer[sqlite3_stmt, stmt_origin], idx: c_int, value: Int64) -> SqliteResult:
#         """Binding Values To Prepared Statements - INTEGER (64-bit).

#         This routine binds a 64-bit signed integer value to a parameter in a
#         prepared statement. The parameter is identified by its index (1-based).

#         Args:
#             pStmt: Prepared statement.
#             idx: Index of the parameter (1-based).
#             value: The 64-bit integer value to bind.

#         Returns:
#             SQLITE_OK on success, or an error code on failure.
#         """
#         return self.lib.sqlite3_bind_int64(pStmt, idx, value)

#     def bind_null[
#         stmt_origin: MutOrigin, //
#     ](self, pStmt: MutPointer[sqlite3_stmt, stmt_origin], idx: c_int) -> SqliteResult:
#         """Binding Values To Prepared Statements - NULL.

#         This routine binds a NULL value to a parameter in a prepared statement.
#         The parameter is identified by its index (1-based).

#         Args:
#             pStmt: Prepared statement.
#             idx: Index of the parameter (1-based).

#         Returns:
#             SQLITE_OK on success, or an error code on failure.
#         """
#         return self.lib.sqlite3_bind_null(pStmt, idx)

#     def bind_text64[
#         origin: ImmOrigin, stmt_origin: MutOrigin, //
#     ](
#         self,
#         pStmt: MutPointer[sqlite3_stmt, stmt_origin],
#         idx: c_int,
#         value: StringSpan[origin],
#         n: UInt64,
#         encoding: TextEncoding,
#         destructor_callback: ResultDestructorFn,
#     ) -> SqliteResult:
#         """Binding Values To Prepared Statements - TEXT (64-bit).

#         This routine binds a text string to a parameter in a prepared statement.
#         The parameter is identified by its index (1-based). This version accepts
#         a 64-bit length value for strings larger than 2GB.

#         `value` does **not** need to be NUL-terminated: SQLite uses the explicit
#         byte count `n` and ignores anything past it. Taking a borrowed span here
#         (rather than an owned `String`) avoids a copy at every call site.

#         Parameters:
#             origin: The origin of the borrowed text.

#         Args:
#             pStmt: Prepared statement.
#             idx: Index of the parameter (1-based).
#             value: The text to bind. Need not be NUL-terminated.
#             n: Number of bytes in the string.
#             encoding: Text encoding (SQLITE_UTF8, SQLITE_UTF16, etc.).
#             destructor_callback: Destructor callback for the string data.

#         Returns:
#             SQLITE_OK on success, or an error code on failure.
#         """
#         return self.lib.sqlite3_bind_text64(
#             pStmt, idx, value.unsafe_ptr().unsafe_bitcast[c_char](), n, encoding.code(), destructor_callback
#         )

#     def bind_pointer[
#         value_origin: MutOrigin, stmt_origin: MutOrigin, //
#     ](
#         self,
#         pStmt: MutPointer[sqlite3_stmt, stmt_origin],
#         idx: c_int,
#         value: MutOpaquePointer[value_origin],
#         typeStr: CStringSpan[ImmStaticOrigin],
#         destructor_callback: ResultDestructorFn,
#     ) raises FunctionUnavailableError -> SqliteResult:
#         """Binding Values To Prepared Statements - Pointer.

#         This routine binds a pointer value to a parameter in a prepared statement.
#         The pointer is identified by a type string and can be retrieved later
#         using sqlite3_value_pointer(). This is useful for passing application-
#         defined objects through SQL.

#         Parameters:
#             value_origin: The origin of the pointer data.

#         Args:
#             pStmt: Prepared statement.
#             idx: Index of the parameter (1-based).
#             value: Pointer to application data.
#             typeStr: Type tag for the pointer. SQLite keeps this pointer and compares against it later, so it
#                 must be a string literal, e.g. `"carray".as_c_string_span()`.
#             destructor_callback: Destructor callback for the pointer data.

#         Returns:
#             SQLITE_OK on success, or an error code on failure.

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_bind_pointer`.
#         """
#         return self.lib.sqlite3_bind_pointer[](pStmt, idx, value, typeStr.ptr(), destructor_callback)

#     def bind_zeroblob[
#         stmt_origin: MutOrigin, //
#     ](self, pStmt: MutPointer[sqlite3_stmt, stmt_origin], idx: c_int, n: c_int) -> SqliteResult:
#         """Binding Values To Prepared Statements - Zeroblob.

#         This routine binds a BLOB filled with zeros to a parameter in a prepared
#         statement. The parameter is identified by its index (1-based). This is
#         more efficient than creating a zero-filled buffer in application memory.

#         Args:
#             pStmt: Prepared statement.
#             idx: Index of the parameter (1-based).
#             n: Size of the zeroblob in bytes.

#         Returns:
#             SQLITE_OK on success, or an error code on failure.
#         """
#         return self.lib.sqlite3_bind_zeroblob(pStmt, idx, n)

#     def bind_parameter_count[stmt_origin: ImmOrigin, //](self, pStmt: ImmPointer[sqlite3_stmt, stmt_origin]) -> c_int:
#         """Return the number of parameters in a prepared statement.

#         This function returns the number of SQL parameters in the prepared
#         statement. SQL parameters are tokens such as "?" or ":name" or "$var"
#         that are used to substitute values at runtime.

#         Args:
#             pStmt: Pointer to the prepared statement.

#         Returns:
#             The number of SQL parameters in the prepared statement.
#         """
#         return self.lib.sqlite3_bind_parameter_count(pStmt)

#     def bind_parameter_name(
#         self, pStmt: MutExternalPointer[sqlite3_stmt], idx: c_int
#     ) -> Optional[CStringSpan[ImmUntrackedOrigin]]:
#         """Get the name of a parameter in a prepared statement.

#         This function returns the name of the N-th SQL parameter in the prepared
#         statement. SQL parameters of the form "?NNN" or ":AAA" or "@AAA" or "$AAA"
#         have a name which is the string "?NNN" or ":AAA" or "@AAA" or "$AAA"
#         respectively. Parameters of the form "?" without a following integer have
#         no name and this function returns NULL.

#         Args:
#             pStmt: Pointer to the prepared statement.
#             idx: Index of the parameter (1-based).

#         Returns:
#             The name of the parameter, or None if it has no name.
#         """
#         return self.lib.sqlite3_bind_parameter_name(pStmt, idx).map(_c_char_ptr_to_string_span)

#     def bind_parameter_index[
#         stmt_origin: ImmOrigin, //
#     ](self, pStmt: ImmPointer[sqlite3_stmt, stmt_origin], mut zName: String) -> c_int:
#         """Get the index of a named parameter.

#         This function returns the index of an SQL parameter given its name.
#         The index value returned is suitable for use as the second parameter
#         to sqlite3_bind(). A zero is returned if no matching parameter is found.

#         Args:
#             pStmt: Pointer to the prepared statement.
#             zName: Name of the parameter to find.

#         Returns:
#             Index of the parameter (1-based), or 0 if not found.
#         """
#         return self.lib.sqlite3_bind_parameter_index(pStmt, zName.as_c_string_span().ptr())

#     def clear_bindings[stmt_origin: MutOrigin, //](self, pStmt: MutPointer[sqlite3_stmt, stmt_origin]) -> SqliteResult:
#         """Reset All Bindings On A Prepared Statement.

#         Contrary to the intuition of many, sqlite3_reset() does not reset
#         the bindings on a prepared statement. This routine resets all
#         parameters to NULL.

#         Args:
#             pStmt: Prepared statement.

#         Returns:
#             SQLITE_OK on success, or an error code on failure.
#         """
#         return self.lib.sqlite3_clear_bindings(pStmt)

#     def column_count[stmt_origin: ImmOrigin, //](self, pStmt: ImmPointer[sqlite3_stmt, stmt_origin]) -> c_int:
#         """Return the number of columns in a result set.

#         This function returns the number of columns in the result set returned
#         by the prepared statement. This value does not change from one execution
#         of the prepared statement to the next.

#         Args:
#             pStmt: Pointer to the prepared statement.

#         Returns:
#             The number of columns in the result set.
#         """
#         return self.lib.sqlite3_column_count(pStmt)

#     def column_name[
#         stmt_origin: ImmOrigin, //
#     ](self, pStmt: ImmPointer[sqlite3_stmt, stmt_origin], N: c_int) -> Optional[CStringSpan[ImmUntrackedOrigin]]:
#         """Get the name of a column in a result set.

#         This function returns the name assigned to a particular column in the
#         result set of a SELECT statement. The leftmost column is number 0.
#         The name is the value of the "AS" clause for that column, if present.
#         Otherwise, it is the name of the column in the table.

#         Args:
#             pStmt: Pointer to the prepared statement.
#             N: Index of the column (0-based).

#         Returns:
#             The column name, or None if N is out of range.
#         """
#         return self.lib.sqlite3_column_name(pStmt, N).map(_c_char_ptr_to_string_span)

#     def column_database_name(
#         self, pStmt: MutExternalPointer[sqlite3_stmt], idx: c_int
#     ) raises FunctionUnavailableError -> Optional[CStringSpan[ImmUntrackedOrigin]]:
#         """Get the database name of a column.

#         This function returns the name of the database that is the origin of
#         a particular result column in a SELECT statement. Requires SQLite to
#         be compiled with SQLITE_ENABLE_COLUMN_METADATA.

#         Args:
#             pStmt: Pointer to the prepared statement.
#             idx: Index of the column (0-based).

#         Returns:
#             The database name, or None if not available.

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_column_database_name`.
#         """
#         return self.lib.sqlite3_column_database_name(pStmt, idx).map(_c_char_ptr_to_string_span)

#     def column_table_name(
#         self, pStmt: MutExternalPointer[sqlite3_stmt], idx: c_int
#     ) raises FunctionUnavailableError -> Optional[CStringSpan[ImmUntrackedOrigin]]:
#         """Get the table name of a column.

#         This function returns the name of the table that is the origin of
#         a particular result column in a SELECT statement. Requires SQLite to
#         be compiled with SQLITE_ENABLE_COLUMN_METADATA.

#         Args:
#             pStmt: Pointer to the prepared statement.
#             idx: Index of the column (0-based).

#         Returns:
#             The table name, or None if not available.

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_column_table_name`.
#         """
#         return self.lib.sqlite3_column_table_name(pStmt, idx).map(_c_char_ptr_to_string_span)

#     def column_origin_name(
#         self, pStmt: MutExternalPointer[sqlite3_stmt], idx: c_int
#     ) raises FunctionUnavailableError -> Optional[CStringSpan[ImmUntrackedOrigin]]:
#         """Get the origin column name.

#         This function returns the name of the table column that is the origin
#         of a particular result column in a SELECT statement. Requires SQLite to
#         be compiled with `SQLITE_ENABLE_COLUMN_METADATA`.

#         Args:
#             pStmt: Pointer to the prepared statement.
#             idx: Index of the column (0-based).

#         Returns:
#             The origin column name, or None if not available or sqlite was not compiled
#             with `SQLITE_ENABLE_COLUMN_METADATA`.

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_column_origin_name`.
#         """
#         return self.lib.sqlite3_column_origin_name(pStmt, idx).map(_c_char_ptr_to_string_span)

#     def column_decltype(
#         self, pStmt: MutExternalPointer[sqlite3_stmt], idx: c_int
#     ) raises FunctionUnavailableError -> Optional[CStringSpan[ImmUntrackedOrigin]]:
#         """Get the declared datatype of a column.

#         This function returns the declared datatype of a result column. The
#         datatype is the type declaration as it appears in the CREATE TABLE
#         statement. For example, in "CREATE TABLE t1(c1 VARIANT)", the declared
#         type of column c1 is "VARIANT".

#         Args:
#             pStmt: Pointer to the prepared statement.
#             idx: Index of the column (0-based).

#         Returns:
#             The declared datatype, or None if not available.

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_column_decltype`.
#         """
#         return self.lib.sqlite3_column_decltype(pStmt, idx).map(_c_char_ptr_to_string_span)

#     def step[stmt_origin: MutOrigin, //](self, pStmt: MutPointer[sqlite3_stmt, stmt_origin]) -> SqliteResult:
#         """Execute a prepared statement.

#         This function is used to evaluate a prepared statement that has been
#         previously prepared with sqlite3_prepare_v2() or one of its variants.

#         The statement is executed until a row of data is ready, a call to
#         sqlite3_finalize() is made, or an error occurs. When a row is ready,
#         this function returns SQLITE_ROW. When the statement has been completely
#         executed or an error occurs, it returns SQLITE_DONE or an error code.

#         Args:
#             pStmt: Pointer to the prepared statement to execute.

#         Returns:
#             SQLITE_ROW if a row is ready, SQLITE_DONE if execution is complete,
#             or an error code if an error occurred.
#         """
#         return self.lib.sqlite3_step(pStmt)

#     def column_blob[
#         stmt_origin: ImmOrigin, //
#     ](self, pStmt: ImmPointer[sqlite3_stmt, stmt_origin], iCol: c_int) -> Optional[ImmExternalPointer[NoneType]]:
#         """Result Values From A Query - BLOB.

#         These routines return information about a single column of the current
#         result row of a query. This routine returns the value of the specified
#         column as a BLOB (Binary Large OBject).

#         Args:
#             pStmt: Prepared statement being evaluated.
#             iCol: Index of the column (leftmost column is 0).

#         Returns:
#             Pointer to the BLOB data, or NULL if the column is NULL.
#         """
#         return self.lib.sqlite3_column_blob(pStmt, iCol)

#     def column_double[
#         stmt_origin: ImmOrigin, //
#     ](self, pStmt: ImmPointer[sqlite3_stmt, stmt_origin], iCol: c_int) -> Float64:
#         """Result Values From A Query - REAL.

#         This routine returns the value of the specified column as a floating
#         point number (double precision). If the column contains a NULL value
#         or cannot be converted to a floating point number, it returns 0.0.

#         Args:
#             pStmt: Prepared statement being evaluated.
#             iCol: Index of the column (leftmost column is 0).

#         Returns:
#             The column value as a double precision floating point number.
#         """
#         return self.lib.sqlite3_column_double(pStmt, iCol)

#     def column_int64[
#         stmt_origin: ImmOrigin, //
#     ](self, pStmt: ImmPointer[sqlite3_stmt, stmt_origin], iCol: c_int) -> Int64:
#         """Result Values From A Query - INTEGER (64-bit).

#         This routine returns the value of the specified column as a 64-bit
#         signed integer. If the column contains a NULL value or cannot be
#         converted to an integer, it returns 0.

#         Args:
#             pStmt: Prepared statement being evaluated.
#             iCol: Index of the column (leftmost column is 0).

#         Returns:
#             The column value as a 64-bit signed integer.
#         """
#         return self.lib.sqlite3_column_int64(pStmt, iCol)

#     def column_text[
#         stmt_origin: ImmOrigin, //
#     ](self, pStmt: ImmPointer[sqlite3_stmt, stmt_origin], iCol: c_int) -> Optional[StringSpan[ImmUntrackedOrigin]]:
#         """Retrieve column data as UTF-8 text.

#         This function returns the value of the specified column as a UTF-8
#         encoded string. The column is specified by its index (0-based) in
#         the result set. The length comes from `sqlite3_column_bytes`, called
#         after `sqlite3_column_text` as SQLite requires, so text containing NUL
#         bytes is returned in full.

#         Args:
#             pStmt: Pointer to the prepared statement.
#             iCol: Index of the column (0-based).

#         Returns:
#             A StringSpan containing the column value as UTF-8 text, or None if the column is NULL.
#         """
#         guard case .some(ptr) = self.lib.sqlite3_column_text(pStmt, iCol) else:
#             return None
#         var n = self.lib.sqlite3_column_bytes(pStmt, iCol)
#         return _sized_text(ptr, n)

#     def column_value(
#         self, pStmt: MutExternalPointer[sqlite3_stmt], iCol: c_int
#     ) -> Optional[MutExternalPointer[sqlite3_value]]:
#         """Result Values From A Query - Unprotected `sqlite3_value`.

#         This routine returns the sqlite3_value object for the specified column.
#         The returned value is unprotected, meaning it is only valid until the
#         next call to sqlite3_step() or sqlite3_reset(). Use sqlite3_value_*()
#         functions to extract information from the returned value.

#         Args:
#             pStmt: Prepared statement being evaluated.
#             iCol: Index of the column (leftmost column is 0).

#         Returns:
#             Pointer to the sqlite3_value object for the column, None if the `sqlite3_value` cannot be retrieved for the given column index.
#         """
#         return self.lib.sqlite3_column_value(pStmt, iCol)

#     def column_bytes[
#         stmt_origin: ImmOrigin, //
#     ](self, pStmt: ImmPointer[sqlite3_stmt, stmt_origin], iCol: c_int) -> c_int:
#         """Size Of A BLOB Or TEXT Result In Bytes.

#         This routine returns the number of bytes in a BLOB or TEXT result.
#         For BLOBs, this is the exact size. For TEXT, this is the number of
#         bytes in the UTF-8 encoding. This routine must be called after
#         sqlite3_column_blob() or sqlite3_column_text().

#         Args:
#             pStmt: Prepared statement being evaluated.
#             iCol: Index of the column (leftmost column is 0).

#         Returns:
#             Number of bytes in the BLOB or TEXT value.
#         """
#         return self.lib.sqlite3_column_bytes(pStmt, iCol)

#     def column_type[
#         stmt_origin: ImmOrigin, //
#     ](self, pStmt: ImmPointer[sqlite3_stmt, stmt_origin], iCol: c_int) -> c_int:
#         """Datatype Code For The Initial Data Type Of A Result Column.

#         This routine returns one of SQLITE_INTEGER, SQLITE_FLOAT, SQLITE_TEXT,
#         SQLITE_BLOB, or SQLITE_NULL, indicating the datatype of the result
#         column. The return value is only meaningful if no automatic type
#         conversions have been performed.

#         Args:
#             pStmt: Prepared statement being evaluated.
#             iCol: Index of the column (leftmost column is 0).

#         Returns:
#             Datatype code (SQLITE_INTEGER, SQLITE_FLOAT, SQLITE_TEXT, SQLITE_BLOB, or SQLITE_NULL).
#         """
#         return self.lib.sqlite3_column_type(pStmt, iCol)

#     def finalize[stmt_origin: MutOrigin, //](self, pStmt: MutPointer[sqlite3_stmt, stmt_origin]) -> SqliteResult:
#         """Finalize a prepared statement.

#         This function is used to delete a prepared statement. If the most recent
#         evaluation of the statement was successful, then sqlite3_finalize() returns
#         SQLITE_OK. If the most recent evaluation failed, then sqlite3_finalize()
#         returns the appropriate error code.

#         Args:
#             pStmt: Pointer to the prepared statement to finalize.

#         Returns:
#             SQLITE_OK on success, or an error code if the statement failed.
#         """
#         return self.lib.sqlite3_finalize(pStmt)

#     def reset[stmt_origin: MutOrigin, //](self, pStmt: MutPointer[sqlite3_stmt, stmt_origin]) -> SqliteResult:
#         """Reset a prepared statement.

#         This function resets a prepared statement back to its initial state,
#         ready to be re-executed. Any SQL statement variables that had values
#         bound to them using the sqlite3_bind_*() functions retain their values.
#         Use sqlite3_clear_bindings() to reset the bindings.

#         Args:
#             pStmt: Pointer to the prepared statement to reset.

#         Returns:
#             SQLITE_OK on success, or an error code if an error occurred during
#             the most recent evaluation of the statement.
#         """
#         return self.lib.sqlite3_reset(pStmt)

#     def remove_function[
#         conn_origin: MutOrigin, //
#     ](self, db: MutPointer[sqlite3_connection, conn_origin], mut zFunctionName: String, nArg: c_int,) -> SqliteResult:
#         """Remove a user-defined SQL function or aggregate.

#         This function is used to remove a user-defined SQL function or aggregate from the database connection.

#         Args:
#             db: Database connection handle.
#             zFunctionName: Name of the SQL function to create.
#             nArg: Number of arguments the function accepts (-1 for variable).

#         Returns:
#             SQLITE_OK on success, or an error code on failure.
#         """
#         return self.lib.sqlite3_remove_function(
#             db,
#             zFunctionName.as_c_string_span().ptr(),
#             nArg,
#         )

#     def create_scalar_function[
#         conn_origin: MutOrigin, //
#     ](
#         self,
#         db: MutPointer[sqlite3_connection, conn_origin],
#         zFunctionName: StringSpan,
#         nArg: c_int,
#         eTextRep: c_int,
#         pApp: Optional[MutExternalPointer[NoneType]],
#         xFunc: ScalarFnCallback,
#         xDestroy: Optional[ResultDestructorFn],
#     ) -> SqliteResult:
#         """Create Or Redefine SQL Functions.

#         This function is used to add SQL functions or aggregates or to redefine
#         the behavior of existing SQL functions or aggregates. For scalar functions,
#         only xFunc should be non-NULL. For aggregate functions, xStep and xFinal
#         should be non-NULL and xFunc should be NULL.

#         Args:
#             db: Database connection handle.
#             zFunctionName: Name of the SQL function to create.
#             nArg: Number of arguments the function accepts (-1 for variable).
#             eTextRep: Text encoding (SQLITE_UTF8, SQLITE_UTF16, etc.).
#             pApp: Application data pointer passed to callbacks, or `None` for no data.
#             xFunc: Callback for scalar functions.
#             xDestroy: Callback SQLite invokes on `pApp` when the function is deleted, or `None` for no destructor.

#         Returns:
#             SQLITE_OK on success, or an error code on failure.
#         """
#         var func_name = String(zFunctionName)
#         return self.lib.sqlite3_create_scalar_function(
#             db, func_name.as_c_string_span().ptr(), nArg, eTextRep, pApp, xFunc, xDestroy
#         )

#     def create_aggregate_function[
#         conn_origin: MutOrigin, //
#     ](
#         self,
#         db: MutPointer[sqlite3_connection, conn_origin],
#         zFunctionName: StringSpan,
#         nArg: c_int,
#         eTextRep: c_int,
#         pApp: Optional[MutExternalPointer[NoneType]],
#         xStep: AggStepCallback,
#         xFinal: AggFinalCallback,
#         xDestroy: Optional[ResultDestructorFn],
#     ) -> SqliteResult:
#         """Create Or Redefine SQL Functions.

#         This function is used to add SQL functions or aggregates or to redefine
#         the behavior of existing SQL functions or aggregates. For scalar functions,
#         only xFunc should be non-NULL. For aggregate functions, xStep and xFinal
#         should be non-NULL and xFunc should be NULL.

#         Args:
#             db: Database connection handle.
#             zFunctionName: Name of the SQL function to create.
#             nArg: Number of arguments the function accepts (-1 for variable).
#             eTextRep: Text encoding (SQLITE_UTF8, SQLITE_UTF16, etc.).
#             pApp: Application data pointer passed to callbacks, or `None` for no data.
#             xStep: Callback for aggregate step functions.
#             xFinal: Callback for aggregate finalization.
#             xDestroy: Callback SQLite invokes on `pApp` when the function is deleted, or `None` for no destructor.

#         Returns:
#             SQLITE_OK on success, or an error code on failure.
#         """
#         var func_name = String(zFunctionName)
#         return self.lib.sqlite3_create_aggregate_function(
#             db, func_name.as_c_string_span().ptr(), nArg, eTextRep, pApp, xStep, xFinal, xDestroy
#         )

#     def create_window_function[
#         conn_origin: MutOrigin, //
#     ](
#         self,
#         db: MutPointer[sqlite3_connection, conn_origin],
#         zFunctionName: StringSpan,
#         nArg: c_int,
#         eTextRep: c_int,
#         pApp: Optional[MutExternalPointer[NoneType]],
#         xStep: AggStepCallback,
#         xFinal: AggFinalCallback,
#         xValue: WindowValueCallback,
#         xInverse: WindowInverseCallback,
#         xDestroy: Optional[ResultDestructorFn],
#     ) raises FunctionUnavailableError -> SqliteResult:
#         """Create Or Redefine SQL Functions.

#         This function is used to add SQL functions or aggregates or to redefine
#         the behavior of existing SQL functions or aggregates. For scalar functions,
#         only xFunc should be non-NULL. For aggregate functions, xStep and xFinal
#         should be non-NULL and xFunc should be NULL.

#         Args:
#             db: Database connection handle.
#             zFunctionName: Name of the SQL function to create.
#             nArg: Number of arguments the function accepts (-1 for variable).
#             eTextRep: Text encoding (SQLITE_UTF8, SQLITE_UTF16, etc.).
#             pApp: Application data pointer passed to callbacks, or `None` for no data.
#             xStep: Callback for aggregate step functions.
#             xFinal: Callback for aggregate finalization.
#             xValue: Callback for window value functions.
#             xInverse: Callback for window inverse functions.
#             xDestroy: Callback SQLite invokes on `pApp` when the function is deleted, or `None` for no destructor.

#         Returns:
#             SQLITE_OK on success, or an error code on failure.

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_create_window_function`.
#         """
#         var func_name = String(zFunctionName)
#         return self.lib.sqlite3_create_window_function(
#             db,
#             func_name.as_c_string_span().ptr(),
#             nArg,
#             eTextRep,
#             pApp,
#             xStep,
#             xFinal,
#             xValue,
#             xInverse,
#             xDestroy,
#         )

#     def aggregate_count(self, ctx: MutExternalPointer[sqlite3_context]) raises FunctionUnavailableError -> SqliteResult:
#         """Number Of Rows In An Aggregate Context (Deprecated).

#         This function returns the number of times that the step function of
#         an aggregate has been called. This function is deprecated.

#         Args:
#             ctx: SQL function context.

#         Returns:
#             Number of times the aggregate step function has been called.

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_aggregate_count`.
#         """
#         return self.lib.sqlite3_aggregate_count(ctx)

#     def expired(self, pStmt: MutExternalPointer[sqlite3_stmt]) raises FunctionUnavailableError -> Bool:
#         """Determine If A Prepared Statement Is Expired (Deprecated).

#         This function was used to determine if a prepared statement had been
#         expired and needed to be reprepared. It is deprecated and always
#         returns 0.

#         Args:
#             pStmt: Prepared statement handle.

#         Returns:
#             Always returns 0.

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_expired`.
#         """
#         return self.lib.sqlite3_expired(pStmt) == 0

#     def transfer_bindings(
#         self, fromStmt: MutExternalPointer[sqlite3_stmt], toStmt: MutExternalPointer[sqlite3_stmt]
#     ) raises FunctionUnavailableError -> SqliteResult:
#         """Transfer Bindings From One Statement To Another (Deprecated).

#         This function was used to transfer bindings from one prepared statement
#         to another. It is deprecated.

#         Args:
#             fromStmt: Source statement handle.
#             toStmt: Destination statement handle.

#         Returns:
#             SQLITE_OK on success, or an error code on failure.

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_transfer_bindings`.
#         """
#         return self.lib.sqlite3_transfer_bindings(fromStmt, toStmt)

#     def global_recover(self) raises FunctionUnavailableError -> SqliteResult:
#         """Attempt To Free Heap Memory (Deprecated).

#         This function was used to attempt to recover from allocation failures.
#         It is deprecated and always returns SQLITE_OK.

#         Returns:
#             Always returns SQLITE_OK.

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_global_recover`.
#         """
#         return self.lib.sqlite3_global_recover()

#     def thread_cleanup(self) raises FunctionUnavailableError:
#         """Clean Up Thread-Local Storage (Deprecated).

#         This function was used to clean up thread-local storage for SQLite.
#         It is deprecated and does nothing in modern versions of SQLite.

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_thread_cleanup`.
#         """
#         self.lib.sqlite3_thread_cleanup()

#     def memory_alarm[
#         origin: MutOrigin, //
#     ](
#         self,
#         callback: MemoryAlarmCallbackFn,
#         arg: MutOpaquePointer[origin],
#         n: Int64,
#     ) raises FunctionUnavailableError -> SqliteResult:
#         """Register A Callback For Memory Allocation Events (Deprecated).

#         This function was used to register a callback that would be invoked
#         when memory usage exceeded a threshold. It is deprecated.

#         Parameters:
#             origin: The origin of the arg pointer.

#         Args:
#             callback: Callback function to invoke.
#             arg: User data pointer passed to callback.
#             n: Memory threshold in bytes.

#         Returns:
#             SQLITE_OK on success, or an error code on failure.

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_memory_alarm`.
#         """
#         return self.lib.sqlite3_memory_alarm(callback, arg, n)

#     def value_blob(self, value: MutExternalPointer[sqlite3_value]) -> Optional[Span[Byte, ImmUntrackedOrigin]]:
#         """Obtaining SQL Values - BLOB.

#         This routine extracts a BLOB value from an sqlite3_value object.

#         Args:
#             value: Pointer to the sqlite3_value object.

#         Returns:
#             Span of bytes representing the BLOB value, or None if the value is NULL.
#         """
#         guard case .some(ptr) = self.lib.sqlite3_value_blob(value) else:
#             # SQLite returns a NULL pointer for a zero-length BLOB too; only the type tells them apart.
#             match DataType(self.lib.sqlite3_value_type(value)):
#                 case DataType.blob:
#                     return Span[Byte, ImmUntrackedOrigin]()
#                 case _:
#                     return None

#         return Span(unsafe_ptr=ptr.unsafe_bitcast[Byte](), length=Int(self.lib.sqlite3_value_bytes(value)))

#     def value_double(self, value: MutExternalPointer[sqlite3_value]) -> Float64:
#         """Obtaining SQL Values - REAL.

#         This routine extracts a floating point value from an sqlite3_value object.

#         Args:
#             value: Pointer to the sqlite3_value object.

#         Returns:
#             The value as a double precision floating point number.
#         """
#         return self.lib.sqlite3_value_double(value)

#     def value_int64(self, value: MutExternalPointer[sqlite3_value]) -> Int64:
#         """Obtaining SQL Values - INTEGER (64-bit).

#         This routine extracts a 64-bit signed integer value from an sqlite3_value object.

#         Args:
#             value: Pointer to the sqlite3_value object.

#         Returns:
#             The value as a 64-bit signed integer.
#         """
#         return self.lib.sqlite3_value_int64(value)

#     def value_pointer(
#         self, value: MutExternalPointer[sqlite3_value], typeStr: CStringSpan[ImmStaticOrigin]
#     ) raises FunctionUnavailableError -> Optional[MutExternalPointer[NoneType]]:
#         """Obtaining SQL Values - Pointer.

#         This routine extracts a pointer value from an sqlite3_value object.
#         The pointer must have been set using sqlite3_bind_pointer() or
#         sqlite3_result_pointer() with the same type string.

#         Args:
#             value: Pointer to the sqlite3_value object.
#             typeStr: Type tag for the pointer. SQLite keeps this pointer and compares against it later, so it
#                 must be a string literal, e.g. `"carray".as_c_string_span()`.

#         Returns:
#             The opaque pointer, or None if the pointer value cannot be retrieved. This may indicate that the type string does not match or the value is not a pointer.

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_value_pointer`.
#         """
#         return self.lib.sqlite3_value_pointer(value, typeStr.ptr())

#     def value_text(self, value: MutExternalPointer[sqlite3_value]) -> Optional[StringSpan[ImmUntrackedOrigin]]:
#         """Obtaining SQL Values - TEXT.

#         This routine extracts a text string from an sqlite3_value object. The
#         length comes from `sqlite3_value_bytes`, called after
#         `sqlite3_value_text` as SQLite requires, so text containing NUL bytes
#         is returned in full.

#         Args:
#             value: Pointer to the sqlite3_value object.

#         Returns:
#             The value as a UTF-8 encoded string, or None if the value is NULL.
#         """
#         guard case .some(ptr) = self.lib.sqlite3_value_text(value) else:
#             return None
#         var n = self.lib.sqlite3_value_bytes(value)
#         return _sized_text(ptr, n)

#     def value_bytes(self, value: MutExternalPointer[sqlite3_value]) -> c_int:
#         """Size Of A BLOB Or TEXT Value In Bytes.

#         This routine returns the number of bytes in a BLOB or TEXT value.

#         Args:
#             value: Pointer to the sqlite3_value object.

#         Returns:
#             Number of bytes in the value.
#         """
#         return self.lib.sqlite3_value_bytes(value)

#     def value_type(self, value: MutExternalPointer[sqlite3_value]) -> c_int:
#         """Datatype Code For An sqlite3_value.

#         This routine returns the datatype code for the value.

#         Args:
#             value: Pointer to the sqlite3_value object.

#         Returns:
#             Datatype code (SQLITE_INTEGER, SQLITE_FLOAT, SQLITE_TEXT, SQLITE_BLOB, or SQLITE_NULL).
#         """
#         return self.lib.sqlite3_value_type(value)

#     def value_nochange(self, value: MutExternalPointer[sqlite3_value]) raises FunctionUnavailableError -> SqliteResult:
#         """Detect No-Op Column Updates.

#         This function is used within virtual table UPDATE methods to determine
#         if a column value is actually being changed.

#         Args:
#             value: Pointer to the sqlite3_value object.

#         Returns:
#             Non-zero if the column is unchanged, zero if it is being updated.

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_value_nochange`.
#         """
#         return self.lib.sqlite3_value_nochange(value)

#     def value_subtype(self, value: MutExternalPointer[sqlite3_value]) raises FunctionUnavailableError -> UInt32:
#         """Get Subtype Of An sqlite3_value.

#         This routine retrieves the subtype value that was set using
#         sqlite3_result_subtype().

#         Args:
#             value: Pointer to the sqlite3_value object.

#         Returns:
#             The subtype value.

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_value_subtype`.
#         """
#         return self.lib.sqlite3_value_subtype(value)

#     def aggregate_context[
#         origin: MutOrigin, //
#     ](self, ctx: MutPointer[sqlite3_context, origin], nBytes: c_int) -> Optional[MutExternalPointer[NoneType]]:
#         """Get Aggregate Function Context.

#         This routine allocates or returns the aggregate context for an aggregate
#         function. The first time this is called for a particular aggregate, nBytes
#         of zeroed memory is allocated. On subsequent calls, the same pointer is
#         returned.

#         Args:
#             ctx: SQL function context.
#             nBytes: Number of bytes to allocate.

#         Returns:
#             Pointer to the aggregate context, or None if allocation fails.
#         """
#         return self.lib.sqlite3_aggregate_context(ctx, nBytes)

#     def user_data[
#         origin: ImmOrigin, //
#     ](self, ctx: ImmPointer[sqlite3_context, origin]) -> Optional[MutExternalPointer[NoneType]]:
#         """Get User Data For SQL Functions.

#         This routine returns the user data pointer that was passed to
#         sqlite3_create_function() when the SQL function was registered.

#         Args:
#             ctx: SQL function context.

#         Returns:
#             User data pointer or None if no user data was provided or if the context is invalid.
#         """
#         return self.lib.sqlite3_user_data(ctx)

#     def context_db_handle[
#         origin: MutOrigin, //
#     ](self, ctx: MutPointer[sqlite3_context, origin]) -> Optional[MutExternalPointer[sqlite3_connection]]:
#         """Get Database Connection Handle From Context.

#         This routine returns the database connection handle for the function.

#         Args:
#             ctx: SQL function context.

#         Returns:
#             Database connection handle or None if the context is invalid.
#         """
#         return self.lib.sqlite3_context_db_handle(ctx)

#     def get_auxdata[
#         origin: ImmOrigin, //
#     ](self, ctx: ImmPointer[sqlite3_context, origin], N: c_int) -> Optional[MutExternalPointer[NoneType]]:
#         """Get Metadata For SQL Functions.

#         This routine returns metadata that was previously set using
#         sqlite3_set_auxdata(). This is useful for caching per-query data.

#         Args:
#             ctx: SQL function context.
#             N: Index of the auxiliary data.

#         Returns:
#             Previously set auxiliary data pointer, or NULL.
#         """
#         return self.lib.sqlite3_get_auxdata(ctx, N)

#     def set_auxdata[
#         origin: MutOrigin, data_origin: MutOrigin, //
#     ](
#         self,
#         ctx: MutPointer[sqlite3_context, origin],
#         N: c_int,
#         data: MutOpaquePointer[data_origin],
#         destructor_callback: ResultDestructorFn,
#     ):
#         """Set Metadata For SQL Functions.

#         This routine saves metadata that can be retrieved later using
#         sqlite3_get_auxdata(). This is useful for caching per-query data
#         across multiple function calls.

#         Parameters:
#             data_origin: The origin of the data pointer.

#         Args:
#             ctx: SQL function context.
#             N: Index of the auxiliary data.
#             data: Pointer to the data to store.
#             destructor_callback: Callback to free the data when no longer needed.
#         """
#         self.lib.sqlite3_set_auxdata(ctx, N, data, destructor_callback)

#     def result_blob64[
#         origin: MutOrigin, value_origin: ImmOrigin, //
#     ](
#         self,
#         ctx: MutPointer[sqlite3_context, origin],
#         value: ImmOpaquePointer[value_origin],
#         n: UInt64,
#         destructor_callback: ResultDestructorFn,
#     ):
#         """Set The Result Of A Function To A BLOB (64-bit).

#         This routine sets the result of a SQL function to a BLOB value.

#         Parameters:
#             origin: The origin of the value pointer.

#         Args:
#             ctx: SQL function context.
#             value: Pointer to the BLOB data.
#             n: Number of bytes in the BLOB.
#             destructor_callback: Callback to free the BLOB data.
#         """
#         self.lib.sqlite3_result_blob64(ctx, value, n, destructor_callback)

#     def result_double[origin: MutOrigin, //](self, ctx: MutPointer[sqlite3_context, origin], value: Float64):
#         """Set The Result Of A Function To A Floating Point Value.

#         This routine sets the result of a SQL function to a double precision
#         floating point value.

#         Args:
#             ctx: SQL function context.
#             value: The floating point value.
#         """
#         self.lib.sqlite3_result_double(ctx, value)

#     def result_error[origin: MutOrigin, //](self, ctx: MutPointer[sqlite3_context, origin], mut msg: String, n: c_int):
#         """Set The Result Of A Function To An Error.

#         This routine sets the result of a SQL function to an error message.

#         Args:
#             ctx: SQL function context.
#             msg: Error message string.
#             n: Number of bytes in the error message.
#         """
#         self.lib.sqlite3_result_error(ctx, msg.as_c_string_span().ptr(), n)

#     def result_error_toobig[origin: MutOrigin, //](self, ctx: MutPointer[sqlite3_context, origin]):
#         """Set The Result Of A Function To "Too Big" Error.

#         This routine sets the result of a SQL function to SQLITE_TOOBIG error.

#         Args:
#             ctx: SQL function context.
#         """
#         self.lib.sqlite3_result_error_toobig(ctx)

#     def result_error_nomem[origin: MutOrigin, //](self, ctx: MutPointer[sqlite3_context, origin]):
#         """Set The Result Of A Function To "Out Of Memory" Error.

#         This routine sets the result of a SQL function to SQLITE_NOMEM error.

#         Args:
#             ctx: SQL function context.
#         """
#         self.lib.sqlite3_result_error_nomem(ctx)

#     def result_error_code[origin: MutOrigin, //](self, ctx: MutPointer[sqlite3_context, origin], code: c_int):
#         """Set The Result Of A Function To An Error Code.

#         This routine sets the result of a SQL function to a specific error code.

#         Args:
#             ctx: SQL function context.
#             code: The error code.
#         """
#         self.lib.sqlite3_result_error_code(ctx, code)

#     def result_int64[origin: MutOrigin, //](self, ctx: MutPointer[sqlite3_context, origin], value: Int64):
#         """Set The Result Of A Function To A 64-bit Integer.

#         This routine sets the result of a SQL function to a 64-bit signed integer.

#         Args:
#             ctx: SQL function context.
#             value: The 64-bit integer value.
#         """
#         self.lib.sqlite3_result_int64(ctx, value)

#     def result_null[origin: MutOrigin, //](self, ctx: MutPointer[sqlite3_context, origin]):
#         """Set The Result Of A Function To NULL.

#         This routine sets the result of a SQL function to NULL.

#         Args:
#             ctx: SQL function context.
#         """
#         self.lib.sqlite3_result_null(ctx)

#     def result_text64[
#         origin: MutOrigin, //
#     ](
#         self,
#         ctx: MutPointer[sqlite3_context, origin],
#         mut value: String,
#         n: UInt64,
#         encoding: UInt8,
#         destructor_callback: ResultDestructorFn,
#     ):
#         """Set The Result Of A Function To A Text String (64-bit).

#         This routine sets the result of a SQL function to a UTF-8 or UTF-16 text string.

#         Args:
#             ctx: SQL function context.
#             value: The text string.
#             n: Number of bytes in the string.
#             encoding: Text encoding (SQLITE_UTF8 or SQLITE_UTF16).
#             destructor_callback: Callback to free the string.
#         """
#         self.lib.sqlite3_result_text64(ctx, value.as_c_string_span().ptr(), n, encoding, destructor_callback)

#     def result_value[
#         origin: MutOrigin, //
#     ](self, ctx: MutPointer[sqlite3_context, origin], value: MutExternalPointer[sqlite3_value]):
#         """Set The Result Of A Function To A Copy Of Another Value.

#         This routine sets the result of a SQL function to a copy of the given sqlite3_value.

#         Args:
#             ctx: SQL function context.
#             value: The value to copy.
#         """
#         self.lib.sqlite3_result_value(ctx, value)

#     def result_pointer[
#         origin: MutOrigin, ptr_origin: MutOrigin, //
#     ](
#         self,
#         ctx: MutPointer[sqlite3_context, origin],
#         ptr: MutOpaquePointer[ptr_origin],
#         typeStr: CStringSpan[ImmStaticOrigin],
#         destructor_callback: ResultDestructorFn,
#     ) raises FunctionUnavailableError:
#         """Set The Result Of A Function To A Pointer.

#         This routine sets the result of a SQL function to a typed pointer value.

#         Parameters:
#             ptr_origin: The origin of the pointer value.

#         Args:
#             ctx: SQL function context.
#             ptr: The pointer value.
#             typeStr: Type tag for the pointer. SQLite keeps this pointer and compares against it later, so it
#                 must be a string literal, e.g. `"carray".as_c_string_span()`.
#             destructor_callback: Callback to free the pointer.

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_result_pointer`.
#         """
#         self.lib.sqlite3_result_pointer(ctx, ptr, typeStr.ptr(), destructor_callback)

#     def result_zeroblob[origin: MutOrigin, //](self, ctx: MutPointer[sqlite3_context, origin], n: c_int):
#         """Set The Result Of A Function To A Zero-filled BLOB.

#         This routine sets the result of a SQL function to a BLOB containing n bytes
#         of zeros.

#         Args:
#             ctx: SQL function context.
#             n: Number of zero bytes.
#         """
#         self.lib.sqlite3_result_zeroblob(ctx, n)

#     def result_subtype[
#         origin: MutOrigin, //
#     ](self, ctx: MutPointer[sqlite3_context, origin], subtype: UInt32) raises FunctionUnavailableError:
#         """Set The Subtype Of The Result Of A Function.

#         This routine sets the subtype of the result for a SQL function.

#         Args:
#             ctx: SQL function context.
#             subtype: The subtype value.

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_result_subtype`.
#         """
#         self.lib.sqlite3_result_subtype(ctx, subtype)

#     def create_collation_v2[
#         arg_origin: MutOrigin, conn_origin: MutOrigin, //
#     ](
#         self,
#         db: MutPointer[sqlite3_connection, conn_origin],
#         mut zName: String,
#         eTextRep: c_int,
#         pArg: MutOpaquePointer[arg_origin],
#         xCompare: CollationCompareCallbackFn,
#         destructor_callback: ResultDestructorFn,
#     ) -> SqliteResult:
#         """Define New Collating Sequences.

#         This routine creates a new collating sequence for the database connection.

#         Parameters:
#             arg_origin: The origin of the pArg pointer.

#         Args:
#             db: Database connection.
#             zName: Name of the collating sequence.
#             eTextRep: Text encoding (SQLITE_UTF8, SQLITE_UTF16LE, etc.).
#             pArg: User data pointer passed to the callback.
#             xCompare: Comparison function callback.
#             destructor_callback: Callback to free user data.

#         Returns:
#             Result code (SQLITE_OK on success).
#         """
#         return self.lib.sqlite3_create_collation_v2(
#             db, zName.as_c_string_span().ptr(), eTextRep, pArg, xCompare, destructor_callback
#         )

#     def collation_needed[
#         conn_origin: MutOrigin, //
#     ](
#         self,
#         db: MutPointer[sqlite3_connection, conn_origin],
#         pArg: Optional[MutExternalPointer[NoneType]],
#         callback: Optional[MutExternalPointer[CollationNeededCallbackFn]],
#     ) -> SqliteResult:
#         """Collation Needed Callback.

#         This routine registers a callback that is invoked when SQLite needs a collating
#         sequence that has not been defined.


#         Args:
#             db: Database connection.
#             pArg: User data pointer passed to the callback.
#             callback: Callback function invoked when a collation is needed.

#         Returns:
#             Result code (SQLITE_OK on success).
#         """
#         return self.lib.sqlite3_collation_needed(db, pArg, callback)

#     def soft_heap_limit(self, n: c_int) raises FunctionUnavailableError -> SqliteResult:
#         """Set Soft Heap Memory Limit (Deprecated).

#         This routine sets the soft heap memory limit for SQLite. This function is
#         deprecated - use soft_heap_limit64 instead.

#         Args:
#             n: The soft heap limit in bytes.

#         Returns:
#             The previous soft heap limit.

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_soft_heap_limit`.
#         """
#         return self.lib.sqlite3_soft_heap_limit(n)

#     def soft_heap_limit64(self, n: Int64) -> Int64:
#         """Set Soft Heap Memory Limit (64-bit).

#         This routine sets the soft heap memory limit for SQLite. A negative value
#         disables the limit. Zero returns the current limit without changing it.

#         Args:
#             n: The soft heap limit in bytes, or a negative value to disable.

#         Returns:
#             The previous soft heap limit.
#         """
#         return self.lib.sqlite3_soft_heap_limit64(n)

#     def stmt_status[
#         stmt_origin: ImmOrigin, //
#     ](self, pStmt: ImmPointer[sqlite3_stmt, stmt_origin], op: c_int, resetFlg: c_int) -> Int32:
#         """Prepared Statement Status.

#         This routine retrieves runtime status information about a prepared statement.

#         Note the return value is a counter value, not a `SqliteResult` code.

#         Parameters:
#             stmt_origin: The origin of the prepared statement pointer.

#         Args:
#             pStmt: Prepared statement.
#             op: Status parameter to retrieve (SQLITE_STMTSTATUS_*).
#             resetFlg: Non-zero to reset the counter after reading.

#         Returns:
#             The current value of the requested counter.
#         """
#         return Int32(self.lib.sqlite3_stmt_status(pStmt, op, resetFlg))

#     def table_column_metadata[
#         conn_origin: MutOrigin, //
#     ](
#         self,
#         db: MutPointer[sqlite3_connection, conn_origin],
#         mut zTableName: String,
#         var zDbName: Optional[String],
#         var zColumnName: Optional[String],
#         mut pzDataType: Optional[String],
#         mut pzCollSeq: Optional[String],
#         mut pNotNull: Optional[c_int],
#         mut pPrimaryKey: Optional[c_int],
#         mut pAutoinc: Optional[c_int],
#     ) raises FunctionUnavailableError -> SqliteResult:
#         """Extract Metadata About A Column Of A Table.

#         This routine retrieves metadata about a specific column of a specific table
#         in a database. Results are written back into the output arguments.

#         Args:
#             db: Database connection.
#             zTableName: Table name.
#             zDbName: Database name (e.g., "main", "temp").
#             zColumnName: Column name.
#             pzDataType: Output: set to the declared data type, or None if SQLite reports none.
#             pzCollSeq: Output: set to the collating sequence, or None if SQLite reports none.
#             pNotNull: Output for the NOT NULL constraint. Pass None to skip it.
#             pPrimaryKey: Output for the PRIMARY KEY constraint. Pass None to skip it.
#             pAutoinc: Output for the AUTOINCREMENT property. Pass None to skip it.

#         Returns:
#             Result code (SQLITE_OK on success).

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_table_column_metadata`.
#         """
#         # SQLite writes pointers to strings it owns here. They are only valid until the next SQLite call,
#         # so they are copied into `pzDataType` / `pzCollSeq` right after this call.
#         var dt_ptr: Optional[ImmExternalPointer[c_char]] = None
#         var coll_seq_ptr: Optional[ImmExternalPointer[c_char]] = None

#         var result = self.lib.sqlite3_table_column_metadata(
#             db,
#             _opt_ptr(zDbName),
#             zTableName.as_c_string_span().ptr(),
#             _opt_ptr(zColumnName),
#             Pointer(to=dt_ptr),
#             Pointer(to=coll_seq_ptr),
#             _opt_int_to_ptr(pNotNull),
#             _opt_int_to_ptr(pPrimaryKey),
#             _opt_int_to_ptr(pAutoinc),
#         )

#         pzDataType = String(unsafe_from_utf8_ptr=dt_ptr.value()) if dt_ptr else Optional[String](None)
#         pzCollSeq = String(unsafe_from_utf8_ptr=coll_seq_ptr.value()) if coll_seq_ptr else Optional[String](None)
#         return result

#     def load_extension[
#         conn_origin: MutOrigin, //
#     ](
#         self,
#         db: MutPointer[sqlite3_connection, conn_origin],
#         mut zFile: String,
#         mut zProc: Optional[String],
#         mut pzErrMsg: Optional[MutExternalPointer[c_char]],
#     ) raises FunctionUnavailableError -> SqliteResult:
#         """Load An Extension.

#         This routine loads an SQLite extension library from a file.

#         Args:
#             db: Database connection.
#             zFile: Path to the extension library file.
#             zProc: Entry point name (None to use default).
#             pzErrMsg: Output parameter for error message (must be freed with `sqlite3_free`).

#         Returns:
#             Result code (SQLITE_OK on success).

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_load_extension`.
#         """
#         return self.lib.sqlite3_load_extension(
#             db,
#             zFile.as_c_string_span().ptr(),
#             _opt_ptr(zProc),
#             Pointer(to=pzErrMsg),
#         )

#     def enable_load_extension[
#         conn_origin: MutOrigin, //
#     ](
#         self, db: MutPointer[sqlite3_connection, conn_origin], onoff: Bool
#     ) raises FunctionUnavailableError -> SqliteResult:
#         """Enable Or Disable Extension Loading.

#         This routine enables or disables the loading of SQLite extensions.

#         Args:
#             db: Database connection.
#             onoff: 1 to enable, 0 to disable.

#         Returns:
#             Result code (SQLITE_OK on success).

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_enable_load_extension`.
#         """
#         return self.lib.sqlite3_enable_load_extension(db, c_int(1 if onoff else 0))

#     def get_autocommit[conn_origin: ImmOrigin, //](self, db: ImmPointer[sqlite3_connection, conn_origin]) -> Bool:
#         """Test For Auto-Commit Mode.

#         This routine returns true if the database connection is in autocommit mode.

#         Args:
#             db: Database connection.

#         Returns:
#             True if autocommit is enabled, false otherwise.
#         """
#         return self.lib.sqlite3_get_autocommit(db) != 0

#     def db_handle(self, pStmt: MutExternalPointer[sqlite3_stmt]) -> Optional[MutExternalPointer[sqlite3_connection]]:
#         """Find The Database Handle Of A Prepared Statement.

#         This routine returns the database connection handle that owns the
#         prepared statement.

#         Args:
#             pStmt: Prepared statement.

#         Returns:
#             Database connection handle.
#         """
#         return self.lib.sqlite3_db_handle(pStmt)

#     def db_name[
#         conn_origin: MutOrigin, //
#     ](self, db: MutPointer[sqlite3_connection, conn_origin], N: c_int) -> Optional[CStringSpan[ImmUntrackedOrigin]]:
#         """Return The Name Of An Attached Database.

#         This routine returns the name of the Nth attached database.

#         Args:
#             db: Database connection.
#             N: Database index (0 for main database).

#         Returns:
#             Database name.
#         """
#         return self.lib.sqlite3_db_name(db, N).map(_c_char_ptr_to_string_span)

#     def db_filename[
#         conn_origin: ImmOrigin, //
#     ](self, db: ImmPointer[sqlite3_connection, conn_origin], mut zDbName: String) -> Optional[
#         CStringSpan[ImmUntrackedOrigin]
#     ]:
#         """Return The Filename For A Database Connection.

#         This routine returns the filename associated with a database connection.

#         Args:
#             db: Database connection.
#             zDbName: Database name (e.g., "main", "temp").

#         Returns:
#             Filename or None if not available.
#         """
#         return self.lib.sqlite3_db_filename(db, zDbName.as_c_string_span().ptr()).map(_c_char_ptr_to_string_span)

#     def db_readonly[
#         conn_origin: ImmOrigin, //
#     ](self, db: ImmPointer[sqlite3_connection, conn_origin], mut zDbName: String) -> DatabaseReadOnly:
#         """Determine If A Database Is Read-Only.

#         This routine returns 1 if the database is read-only, 0 if it is read-write,
#         or -1 if the database name is not recognized.

#         Args:
#             db: Database connection.
#             zDbName: Database name (e.g., "main", "temp").

#         Returns:
#             DatabaseReadOnly.read_only if read-only, DatabaseReadOnly.read_write if read-write, DatabaseReadOnly.does_not_exist if unknown.
#         """
#         var state = self.lib.sqlite3_db_readonly(db, zDbName.as_c_string_span().ptr())
#         if state == 0:
#             return DatabaseReadOnly.read_write
#         elif state == 1:
#             return DatabaseReadOnly.read_only
#         else:
#             # TODO: Sqlite should only return -1 here, but I'm not going to handle the scenario where it doesn't
#             # The chances that sqlite sends an invalid value is low.
#             return DatabaseReadOnly.does_not_exist

#     def txn_state[
#         conn_origin: ImmOrigin, //
#     ](
#         self, db: ImmPointer[sqlite3_connection, conn_origin], mut zSchema: Optional[String]
#     ) raises FunctionUnavailableError -> Optional[TransactionState]:
#         """Determine The Transaction State Of A Database.

#         Args:
#             db: Database connection.
#             zSchema: Database schema name (e.g., "main", "temp"), or None for the highest state
#                 across all attached databases.

#         Returns:
#             The transaction state, or None if `zSchema` is not an attached database.

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_txn_state`.
#         """
#         var state: c_int
#         if zSchema:
#             state = self.lib.sqlite3_txn_state(db, zSchema.value().as_c_string_span().ptr())
#         else:
#             state = self.lib.sqlite3_txn_state(db, _NULL_C_STRING)

#         if state < 0:
#             return None
#         elif state == SQLITE_TXN_READ:
#             return TransactionState.read
#         elif state == SQLITE_TXN_WRITE:
#             return TransactionState.write
#         else:
#             return TransactionState.none

#     def next_stmt[
#         conn_origin: ImmOrigin, //
#     ](
#         self, pDb: ImmPointer[sqlite3_connection, conn_origin], pStmt: Optional[MutExternalPointer[sqlite3_stmt]]
#     ) -> Optional[MutExternalPointer[sqlite3_stmt]]:
#         """Find The Next Prepared Statement.

#         This routine returns the next prepared statement after pStmt in the list
#         of all prepared statements for the database connection.

#         Args:
#             pDb: Database connection.
#             pStmt: Current prepared statement (NULL to get first statement).

#         Returns:
#             Next prepared statement or NULL.
#         """
#         return self.lib.sqlite3_next_stmt(pDb, pStmt)

#     def update_hook[
#         conn_origin: MutOrigin, //
#     ](
#         self,
#         db: MutPointer[sqlite3_connection, conn_origin],
#         xCallback: Optional[MutExternalPointer[UpdateHookCallbackFn]],
#         pArg: Optional[MutExternalPointer[NoneType]],
#     ):
#         """Register A Callback For Database Updates.

#         This routine registers a callback function with the database connection that
#         is invoked whenever a row is updated, inserted or deleted in a rowid table.
#         Pass `None` for `xCallback` to unregister any existing update hook.

#         Args:
#             db: Database connection.
#             xCallback: Callback function invoked on updates, or `None` to clear.
#             pArg: User data pointer passed to the callback, or `None`.
#         """
#         self.lib.sqlite3_update_hook(db, xCallback, pArg)

#     def preupdate_hook[
#         conn_origin: MutOrigin, //
#     ](
#         self,
#         db: MutPointer[sqlite3_connection, conn_origin],
#         xPreUpdate: Optional[MutExternalPointer[PreupdateHookCallbackFn]],
#         pArg: Optional[MutExternalPointer[NoneType]],
#     ) raises FunctionUnavailableError:
#         """Register A Callback Invoked Before Each Row Change.

#         Pass `None` for `xPreUpdate` to unregister any existing pre-update hook.

#         Args:
#             db: Database connection.
#             xPreUpdate: Callback invoked before each change, or `None` to clear.
#             pArg: User data pointer passed to the callback, or `None`.

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_preupdate_hook`.
#         """
#         self.lib.sqlite3_preupdate_hook(db, xPreUpdate, pArg)

#     def preupdate_old[
#         conn_origin: MutOrigin, value_origin: MutOrigin, //
#     ](
#         self,
#         db: MutPointer[sqlite3_connection, conn_origin],
#         iCol: c_int,
#         ppValue: MutPointer[MutExternalPointer[sqlite3_value], value_origin],
#     ) raises FunctionUnavailableError -> SqliteResult:
#         """Reads a column of the row as it was before the change, from inside a pre-update callback.

#         Only valid for SQLITE_UPDATE and SQLITE_DELETE changes.

#         Args:
#             db: Database connection.
#             iCol: The column index.
#             ppValue: OUT: The column value, valid until the callback returns.

#         Returns:
#             SQLITE_OK on success, or an error code on failure.

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_preupdate_old`.
#         """
#         return self.lib.sqlite3_preupdate_old(db, iCol, ppValue)

#     def preupdate_new[
#         conn_origin: MutOrigin, value_origin: MutOrigin, //
#     ](
#         self,
#         db: MutPointer[sqlite3_connection, conn_origin],
#         iCol: c_int,
#         ppValue: MutPointer[MutExternalPointer[sqlite3_value], value_origin],
#     ) raises FunctionUnavailableError -> SqliteResult:
#         """Reads a column of the row as it will be after the change, from inside a pre-update callback.

#         Only valid for SQLITE_INSERT and SQLITE_UPDATE changes.

#         Args:
#             db: Database connection.
#             iCol: The column index.
#             ppValue: OUT: The column value, valid until the callback returns.

#         Returns:
#             SQLITE_OK on success, or an error code on failure.

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_preupdate_new`.
#         """
#         return self.lib.sqlite3_preupdate_new(db, iCol, ppValue)

#     def preupdate_count[
#         conn_origin: MutOrigin, //
#     ](self, db: MutPointer[sqlite3_connection, conn_origin]) raises FunctionUnavailableError -> Int:
#         """Returns the number of columns in the row being changed, from inside a pre-update callback.

#         Args:
#             db: Database connection.

#         Returns:
#             The number of columns.

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_preupdate_count`.
#         """
#         return Int(self.lib.sqlite3_preupdate_count(db))

#     def preupdate_depth[
#         conn_origin: MutOrigin, //
#     ](self, db: MutPointer[sqlite3_connection, conn_origin]) raises FunctionUnavailableError -> Int:
#         """Returns the trigger depth of the change, from inside a pre-update callback.

#         Args:
#             db: Database connection.

#         Returns:
#             0 for a direct change, 1 for a change made by a trigger, and so on.

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_preupdate_depth`.
#         """
#         return Int(self.lib.sqlite3_preupdate_depth(db))

#     def preupdate_blobwrite[
#         conn_origin: MutOrigin, //
#     ](self, db: MutPointer[sqlite3_connection, conn_origin]) raises FunctionUnavailableError -> Int:
#         """Returns the column being written by `sqlite3_blob_write()`, from inside a pre-update callback.

#         Args:
#             db: Database connection.

#         Returns:
#             The column index, or -1 if the change was not made through `sqlite3_blob_write()`.

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_preupdate_blobwrite`.
#         """
#         return Int(self.lib.sqlite3_preupdate_blobwrite(db))

#     def session_create[
#         conn_origin: MutOrigin, ppSession_origin: MutOrigin, //
#     ](
#         self,
#         db: MutPointer[sqlite3_connection, conn_origin],
#         mut zDb: String,
#         ppSession: MutPointer[Optional[MutExternalPointer[sqlite3_session]], ppSession_origin],
#     ) raises FunctionUnavailableError -> SqliteResult:
#         """Create a new session object attached to database `zDb` of a connection.

#         Args:
#             db: Database connection.
#             zDb: Name of the attached database, e.g. `main`.
#             ppSession: OUT: The new session object.

#         Returns:
#             SQLITE_OK on success, or an error code on failure.

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3session_create`.
#         """
#         return self.lib.sqlite3session_create(db, zDb.as_c_string_span().ptr(), ppSession)

#     def session_delete(
#         self,
#         pSession: MutExternalPointer[sqlite3_session],
#     ) raises FunctionUnavailableError:
#         """Delete a session object.

#         Args:
#             pSession: The session object.

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3session_delete`.
#         """
#         self.lib.sqlite3session_delete(pSession)

#     def session_attach(
#         self,
#         pSession: MutExternalPointer[sqlite3_session],
#         mut zTab: Optional[String],
#     ) raises FunctionUnavailableError -> SqliteResult:
#         """Attach a table to a session, or every table when `zTab` is NULL.

#         Args:
#             pSession: The session object.
#             zTab: Table name, or NULL for all tables.

#         Returns:
#             SQLITE_OK on success, or an error code on failure.

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3session_attach`.
#         """
#         return self.lib.sqlite3session_attach(
#             pSession,
#             (
#                 Optional[ImmExternalPointer[c_char]](
#                     ImmExternalPointer[c_char](unsafe_from_address=Int(zTab.value().as_c_string_span().ptr()))
#                 ) if zTab else _NULL_C_STRING
#             ),
#         )

#     def session_enable(
#         self,
#         pSession: MutExternalPointer[sqlite3_session],
#         bEnable: c_int,
#     ) raises FunctionUnavailableError -> Int:
#         """Enable or disable a session (negative `bEnable` queries).

#         Args:
#             pSession: The session object.
#             bEnable: 1 to enable, 0 to disable, negative to query.

#         Returns:
#             The session's enabled state after the call.

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3session_enable`.
#         """
#         return Int(self.lib.sqlite3session_enable(pSession, bEnable))

#     def session_indirect(
#         self,
#         pSession: MutExternalPointer[sqlite3_session],
#         bIndirect: c_int,
#     ) raises FunctionUnavailableError -> Int:
#         """Set or query a session's indirect flag (negative `bIndirect` queries).

#         Args:
#             pSession: The session object.
#             bIndirect: 1 to set, 0 to clear, negative to query.

#         Returns:
#             The session's indirect flag after the call.

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3session_indirect`.
#         """
#         return Int(self.lib.sqlite3session_indirect(pSession, bIndirect))

#     def session_isempty(
#         self,
#         pSession: MutExternalPointer[sqlite3_session],
#     ) raises FunctionUnavailableError -> Int:
#         """Test whether a session has recorded any changes.

#         Args:
#             pSession: The session object.

#         Returns:
#             Non-zero if the session has recorded no changes.

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3session_isempty`.
#         """
#         return Int(self.lib.sqlite3session_isempty(pSession))

#     def session_changeset[
#         pnChangeSet_origin: MutOrigin, ppChangeSet_origin: MutOrigin, //
#     ](
#         self,
#         pSession: MutExternalPointer[sqlite3_session],
#         pnChangeSet: MutPointer[c_int, pnChangeSet_origin],
#         ppChangeSet: MutPointer[Optional[MutExternalPointer[NoneType]], ppChangeSet_origin],
#     ) raises FunctionUnavailableError -> SqliteResult:
#         """Generate a changeset from a session.

#         Args:
#             pSession: The session object.
#             pnChangeSet: OUT: Size of the changeset in bytes.
#             ppChangeSet: OUT: The changeset, allocated with `sqlite3_malloc`.

#         Returns:
#             SQLITE_OK on success, or an error code on failure.

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3session_changeset`.
#         """
#         return self.lib.sqlite3session_changeset(pSession, pnChangeSet, ppChangeSet)

#     def session_patchset[
#         pnPatchset_origin: MutOrigin, ppPatchset_origin: MutOrigin, //
#     ](
#         self,
#         pSession: MutExternalPointer[sqlite3_session],
#         pnPatchset: MutPointer[c_int, pnPatchset_origin],
#         ppPatchset: MutPointer[Optional[MutExternalPointer[NoneType]], ppPatchset_origin],
#     ) raises FunctionUnavailableError -> SqliteResult:
#         """Generate a patchset from a session.

#         Args:
#             pSession: The session object.
#             pnPatchset: OUT: Size of the patchset in bytes.
#             ppPatchset: OUT: The patchset, allocated with `sqlite3_malloc`.

#         Returns:
#             SQLITE_OK on success, or an error code on failure.

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3session_patchset`.
#         """
#         return self.lib.sqlite3session_patchset(pSession, pnPatchset, ppPatchset)

#     def session_diff[
#         pzErrMsg_origin: MutOrigin, //
#     ](
#         self,
#         pSession: MutExternalPointer[sqlite3_session],
#         mut zFromDb: String,
#         mut zTbl: String,
#         pzErrMsg: MutPointer[Optional[MutExternalPointer[c_char]], pzErrMsg_origin],
#     ) raises FunctionUnavailableError -> SqliteResult:
#         """Load the differences between a table and the same table in another attached database into a session.

#         Args:
#             pSession: The session object.
#             zFromDb: Name of the database to compare against.
#             zTbl: Name of the table.
#             pzErrMsg: OUT: Error message allocated with `sqlite3_malloc`, if any.

#         Returns:
#             SQLITE_OK on success, or an error code on failure.

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3session_diff`.
#         """
#         return self.lib.sqlite3session_diff(
#             pSession, zFromDb.as_c_string_span().ptr(), zTbl.as_c_string_span().ptr(), pzErrMsg
#         )

#     def session_table_filter(
#         self,
#         pSession: MutExternalPointer[sqlite3_session],
#         xFilter: Optional[MutExternalPointer[SessionTableFilterCallbackFn]],
#         pCtx: Optional[MutExternalPointer[NoneType]],
#     ) raises FunctionUnavailableError:
#         """Set a table filter on a session.

#         Args:
#             pSession: The session object.
#             xFilter: Filter callback, or NULL to clear.
#             pCtx: Context pointer passed to the filter.

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3session_table_filter`.
#         """
#         self.lib.sqlite3session_table_filter(pSession, xFilter, pCtx)

#     def session_object_config[
#         pArg_origin: MutOrigin, //
#     ](
#         self,
#         pSession: MutExternalPointer[sqlite3_session],
#         op: c_int,
#         pArg: MutPointer[c_int, pArg_origin],
#     ) raises FunctionUnavailableError -> SqliteResult:
#         """Configure a session object.

#         Args:
#             pSession: The session object.
#             op: An `SQLITE_SESSION_OBJCONFIG_*` option.
#             pArg: IN/OUT: The value to set (negative queries); receives the current value.

#         Returns:
#             SQLITE_OK on success, or an error code on failure.

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3session_object_config`.
#         """
#         return self.lib.sqlite3session_object_config(pSession, op, pArg)

#     def session_changeset_size(
#         self,
#         pSession: MutExternalPointer[sqlite3_session],
#     ) raises FunctionUnavailableError -> Int64:
#         """Return the size of the changeset a session would produce.

#         Args:
#             pSession: The session object.

#         Returns:
#             The size in bytes, or 0 if size tracking is disabled.

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3session_changeset_size`.
#         """
#         return self.lib.sqlite3session_changeset_size(pSession)

#     def session_memory_used(
#         self,
#         pSession: MutExternalPointer[sqlite3_session],
#     ) raises FunctionUnavailableError -> Int64:
#         """Return the heap memory used by a session.

#         Args:
#             pSession: The session object.

#         Returns:
#             The number of bytes used.

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3session_memory_used`.
#         """
#         return self.lib.sqlite3session_memory_used(pSession)

#     def changeset_start_v2[
#         pp_origin: MutOrigin, changeset_origin: MutOrigin, //
#     ](
#         self,
#         pp: MutPointer[Optional[MutExternalPointer[sqlite3_changeset_iter]], pp_origin],
#         nChangeSet: c_int,
#         pChangeSet: MutPointer[NoneType, changeset_origin],
#         flags: c_int,
#     ) raises FunctionUnavailableError -> SqliteResult:
#         """Create an iterator over a changeset.

#         Args:
#             pp: OUT: The new iterator.
#             nChangeSet: Size of the changeset in bytes.
#             pChangeSet: The changeset.
#             flags: `SQLITE_CHANGESETSTART_*` flags.

#         Returns:
#             SQLITE_OK on success, or an error code on failure.

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3changeset_start_v2`.
#         """
#         return self.lib.sqlite3changeset_start_v2(pp, nChangeSet, pChangeSet, flags)

#     def changeset_next(
#         self,
#         pIter: MutExternalPointer[sqlite3_changeset_iter],
#     ) raises FunctionUnavailableError -> SqliteResult:
#         """Advance a changeset iterator.

#         Args:
#             pIter: The changeset iterator.

#         Returns:
#             SQLITE_OK on success, or an error code on failure.

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3changeset_next`.
#         """
#         return self.lib.sqlite3changeset_next(pIter)

#     def changeset_op[
#         pzTab_origin: MutOrigin, pnCol_origin: MutOrigin, pOp_origin: MutOrigin, pbIndirect_origin: MutOrigin, //
#     ](
#         self,
#         pIter: MutExternalPointer[sqlite3_changeset_iter],
#         pzTab: MutPointer[Optional[MutExternalPointer[c_char]], pzTab_origin],
#         pnCol: MutPointer[c_int, pnCol_origin],
#         pOp: MutPointer[c_int, pOp_origin],
#         pbIndirect: MutPointer[c_int, pbIndirect_origin],
#     ) raises FunctionUnavailableError -> SqliteResult:
#         """Read the current change's table, column count, operation, and indirect flag.

#         Args:
#             pIter: The changeset iterator.
#             pzTab: OUT: Table name.
#             pnCol: OUT: Number of columns.
#             pOp: OUT: SQLITE_INSERT, SQLITE_UPDATE, or SQLITE_DELETE.
#             pbIndirect: OUT: Non-zero for an indirect change.

#         Returns:
#             SQLITE_OK on success, or an error code on failure.

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3changeset_op`.
#         """
#         return self.lib.sqlite3changeset_op(pIter, pzTab, pnCol, pOp, pbIndirect)

#     def changeset_pk[
#         pabPK_origin: MutOrigin, pnCol_origin: MutOrigin, //
#     ](
#         self,
#         pIter: MutExternalPointer[sqlite3_changeset_iter],
#         pabPK: MutPointer[Optional[MutExternalPointer[c_uchar]], pabPK_origin],
#         pnCol: MutPointer[c_int, pnCol_origin],
#     ) raises FunctionUnavailableError -> SqliteResult:
#         """Read which columns of the current change's table form its primary key.

#         Args:
#             pIter: The changeset iterator.
#             pabPK: OUT: One flag per column, non-zero for primary key columns.
#             pnCol: OUT: Number of columns.

#         Returns:
#             SQLITE_OK on success, or an error code on failure.

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3changeset_pk`.
#         """
#         return self.lib.sqlite3changeset_pk(pIter, pabPK, pnCol)

#     def changeset_old[
#         ppValue_origin: MutOrigin, //
#     ](
#         self,
#         pIter: MutExternalPointer[sqlite3_changeset_iter],
#         iVal: c_int,
#         ppValue: MutPointer[Optional[MutExternalPointer[sqlite3_value]], ppValue_origin],
#     ) raises FunctionUnavailableError -> SqliteResult:
#         """Read a column value of the row before the change.

#         Args:
#             pIter: The changeset iterator.
#             iVal: Column index.
#             ppValue: OUT: The value, or NULL if it is not part of the change.

#         Returns:
#             SQLITE_OK on success, or an error code on failure.

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3changeset_old`.
#         """
#         return self.lib.sqlite3changeset_old(pIter, iVal, ppValue)

#     def changeset_new[
#         ppValue_origin: MutOrigin, //
#     ](
#         self,
#         pIter: MutExternalPointer[sqlite3_changeset_iter],
#         iVal: c_int,
#         ppValue: MutPointer[Optional[MutExternalPointer[sqlite3_value]], ppValue_origin],
#     ) raises FunctionUnavailableError -> SqliteResult:
#         """Read a column value of the row after the change.

#         Args:
#             pIter: The changeset iterator.
#             iVal: Column index.
#             ppValue: OUT: The value, or NULL if it is not part of the change.

#         Returns:
#             SQLITE_OK on success, or an error code on failure.

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3changeset_new`.
#         """
#         return self.lib.sqlite3changeset_new(pIter, iVal, ppValue)

#     def changeset_conflict[
#         ppValue_origin: MutOrigin, //
#     ](
#         self,
#         pIter: MutExternalPointer[sqlite3_changeset_iter],
#         iVal: c_int,
#         ppValue: MutPointer[Optional[MutExternalPointer[sqlite3_value]], ppValue_origin],
#     ) raises FunctionUnavailableError -> SqliteResult:
#         """Read a column value of the conflicting row in the database, from inside a conflict handler.

#         Args:
#             pIter: The changeset iterator.
#             iVal: Column index.
#             ppValue: OUT: The value, or NULL if it is not part of the change.

#         Returns:
#             SQLITE_OK on success, or an error code on failure.

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3changeset_conflict`.
#         """
#         return self.lib.sqlite3changeset_conflict(pIter, iVal, ppValue)

#     def changeset_fk_conflicts[
#         pnOut_origin: MutOrigin, //
#     ](
#         self,
#         pIter: MutExternalPointer[sqlite3_changeset_iter],
#         pnOut: MutPointer[c_int, pnOut_origin],
#     ) raises FunctionUnavailableError -> SqliteResult:
#         """Read the number of foreign key violations, from inside a SQLITE_CHANGESET_FOREIGN_KEY conflict handler.

#         Args:
#             pIter: The changeset iterator.
#             pnOut: OUT: Number of violations.

#         Returns:
#             SQLITE_OK on success, or an error code on failure.

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3changeset_fk_conflicts`.
#         """
#         return self.lib.sqlite3changeset_fk_conflicts(pIter, pnOut)

#     def changeset_finalize(
#         self,
#         pIter: MutExternalPointer[sqlite3_changeset_iter],
#     ) raises FunctionUnavailableError -> SqliteResult:
#         """Finalize a changeset iterator.

#         Args:
#             pIter: The changeset iterator.

#         Returns:
#             SQLITE_OK on success, or an error code on failure.

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3changeset_finalize`.
#         """
#         return self.lib.sqlite3changeset_finalize(pIter)

#     def changeset_invert[
#         pIn_origin: ImmOrigin, pnOut_origin: MutOrigin, ppOut_origin: MutOrigin, //
#     ](
#         self,
#         nIn: c_int,
#         pIn: ImmPointer[NoneType, pIn_origin],
#         pnOut: MutPointer[c_int, pnOut_origin],
#         ppOut: MutPointer[Optional[MutExternalPointer[NoneType]], ppOut_origin],
#     ) raises FunctionUnavailableError -> SqliteResult:
#         """Invert a changeset.

#         Args:
#             nIn: Size of the input changeset in bytes.
#             pIn: The input changeset.
#             pnOut: OUT: Size of the inverted changeset.
#             ppOut: OUT: The inverted changeset, allocated with `sqlite3_malloc`.

#         Returns:
#             SQLITE_OK on success, or an error code on failure.

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3changeset_invert`.
#         """
#         return self.lib.sqlite3changeset_invert(nIn, pIn, pnOut, ppOut)

#     def changeset_concat[
#         pA_origin: MutOrigin, pB_origin: MutOrigin, pnOut_origin: MutOrigin, ppOut_origin: MutOrigin, //
#     ](
#         self,
#         nA: c_int,
#         pA: MutPointer[NoneType, pA_origin],
#         nB: c_int,
#         pB: MutPointer[NoneType, pB_origin],
#         pnOut: MutPointer[c_int, pnOut_origin],
#         ppOut: MutPointer[Optional[MutExternalPointer[NoneType]], ppOut_origin],
#     ) raises FunctionUnavailableError -> SqliteResult:
#         """Concatenate two changesets.

#         Args:
#             nA: Size of the first changeset.
#             pA: The first changeset.
#             nB: Size of the second changeset.
#             pB: The second changeset.
#             pnOut: OUT: Size of the result.
#             ppOut: OUT: The result, allocated with `sqlite3_malloc`.

#         Returns:
#             SQLITE_OK on success, or an error code on failure.

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3changeset_concat`.
#         """
#         return self.lib.sqlite3changeset_concat(nA, pA, nB, pB, pnOut, ppOut)

#     def changegroup_new[
#         pp_origin: MutOrigin, //
#     ](
#         self,
#         pp: MutPointer[Optional[MutExternalPointer[sqlite3_changegroup]], pp_origin],
#     ) raises FunctionUnavailableError -> SqliteResult:
#         """Create a new changegroup.

#         Args:
#             pp: OUT: The new changegroup.

#         Returns:
#             SQLITE_OK on success, or an error code on failure.

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3changegroup_new`.
#         """
#         return self.lib.sqlite3changegroup_new(pp)

#     def changegroup_add(
#         self,
#         pGrp: MutExternalPointer[sqlite3_changegroup],
#         nData: c_int,
#         pData: MutExternalPointer[NoneType],
#     ) raises FunctionUnavailableError -> SqliteResult:
#         """Add a changeset to a changegroup.

#         Args:
#             pGrp: The changegroup.
#             nData: Size of the changeset in bytes.
#             pData: The changeset.

#         Returns:
#             SQLITE_OK on success, or an error code on failure.

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3changegroup_add`.
#         """
#         return self.lib.sqlite3changegroup_add(pGrp, nData, pData)

#     def changegroup_output[
#         pnData_origin: MutOrigin, ppData_origin: MutOrigin, //
#     ](
#         self,
#         pGrp: MutExternalPointer[sqlite3_changegroup],
#         pnData: MutPointer[c_int, pnData_origin],
#         ppData: MutPointer[Optional[MutExternalPointer[NoneType]], ppData_origin],
#     ) raises FunctionUnavailableError -> SqliteResult:
#         """Produce a changeset from a changegroup.

#         Args:
#             pGrp: The changegroup.
#             pnData: OUT: Size of the changeset.
#             ppData: OUT: The changeset, allocated with `sqlite3_malloc`.

#         Returns:
#             SQLITE_OK on success, or an error code on failure.

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3changegroup_output`.
#         """
#         return self.lib.sqlite3changegroup_output(pGrp, pnData, ppData)

#     def changegroup_delete(
#         self,
#         pGrp: MutExternalPointer[sqlite3_changegroup],
#     ) raises FunctionUnavailableError:
#         """Delete a changegroup.

#         Args:
#             pGrp: The changegroup.

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3changegroup_delete`.
#         """
#         self.lib.sqlite3changegroup_delete(pGrp)

#     def changeset_apply_v2[
#         conn_origin: MutOrigin, //
#     ](
#         self,
#         db: MutPointer[sqlite3_connection, conn_origin],
#         nChangeSet: c_int,
#         pChangeSet: MutExternalPointer[NoneType],
#         xFilter: Optional[MutExternalPointer[SessionTableFilterCallbackFn]],
#         xConflict: Optional[MutExternalPointer[ChangeSetConflictCallbackFn]],
#         pCtx: Optional[MutExternalPointer[NoneType]],
#         flags: c_int,
#     ) raises FunctionUnavailableError -> SqliteResult:
#         """Apply a changeset to a database.

#         Args:
#             db: Database connection.
#             nChangeSet: Size of the changeset in bytes.
#             pChangeSet: The changeset.
#             xFilter: Table filter callback, or NULL for all tables.
#             xConflict: Conflict handler.
#             pCtx: Context pointer passed to both callbacks.
#             flags: `SQLITE_CHANGESETAPPLY_*` flags.

#         Returns:
#             SQLITE_OK on success, or an error code on failure.

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3changeset_apply_v2`.
#         """
#         return SqliteResult(
#             self.lib.sqlite3changeset_apply_v2(
#                 db, nChangeSet, pChangeSet, xFilter, xConflict, pCtx, _NULL_PTR, _NULL_PTR, flags
#             )
#         )

#     def commit_hook[
#         conn_origin: MutOrigin, //
#     ](
#         self,
#         db: MutPointer[sqlite3_connection, conn_origin],
#         xCallback: Optional[MutExternalPointer[CommitHookCallbackFn]],
#         pArg: Optional[MutExternalPointer[NoneType]],
#     ) -> Optional[MutExternalPointer[NoneType]]:
#         """Register A Callback For Commit Events.

#         This routine registers a callback function to be invoked whenever a transaction
#         is committed. If the callback returns non-zero, the commit is converted into a rollback.
#         Pass `None` for `xCallback` to unregister any existing commit hook.

#         Args:
#             db: Database connection.
#             xCallback: Callback function invoked before commits, or `None` to clear.
#             pArg: User data pointer passed to the callback, or `None`.

#         Returns:
#             Pointer to the previous commit hook data.
#         """
#         return self.lib.sqlite3_commit_hook(db, xCallback, pArg)

#     def rollback_hook[
#         conn_origin: MutOrigin, //
#     ](
#         self,
#         db: MutPointer[sqlite3_connection, conn_origin],
#         xCallback: Optional[MutExternalPointer[RollbackHookCallbackFn]],
#         pArg: Optional[MutExternalPointer[NoneType]],
#     ) -> Optional[MutExternalPointer[NoneType]]:
#         """Register A Callback For Rollback Events.

#         This routine registers a callback function to be invoked whenever a transaction
#         is rolled back. Pass `None` for `xCallback` to unregister any existing rollback hook.

#         Args:
#             db: Database connection.
#             xCallback: Callback function invoked on rollback, or `None` to clear.
#             pArg: User data pointer passed to the callback, or `None`.

#         Returns:
#             Pointer to the previous rollback hook data.
#         """
#         return self.lib.sqlite3_rollback_hook(db, xCallback, pArg)

#     def auto_extension(self, xEntryPoint: ExtensionEntrypointCallbackFn) -> SqliteResult:
#         """Register An Auto-Extension.

#         This routine registers a statically linked extension that is automatically
#         loaded into all new database connections.

#         Args:
#             xEntryPoint: Entry point function for the extension.

#         Returns:
#             Result code (SQLITE_OK on success).
#         """
#         return self.lib.sqlite3_auto_extension(xEntryPoint)

#     def db_release_memory[
#         conn_origin: MutOrigin, //
#     ](self, db: MutPointer[sqlite3_connection, conn_origin]) -> SqliteResult:
#         """Free Memory Used By A Database Connection.

#         This routine attempts to free as much heap memory as possible from the
#         database connection.

#         Args:
#             db: Database connection.

#         Returns:
#             Result code (SQLITE_OK on success).
#         """
#         return self.lib.sqlite3_db_release_memory(db)

#     def cancel_auto_extension(self, xEntryPoint: ExtensionEntrypointCallbackFn) -> Bool:
#         """Cancel An Auto-Extension.

#         This routine cancels a prior registration of an auto-extension.

#         Args:
#             xEntryPoint: Entry point function of the extension to cancel.

#         Returns:
#             True if the entry point was registered and is now removed.
#         """
#         return self.lib.sqlite3_cancel_auto_extension(xEntryPoint) == 1

#     def reset_auto_extension(self):
#         """Reset The Auto-Extension List.

#         This routine unregisters all auto-extensions that have been registered.
#         """
#         _ = self.lib.sqlite3_reset_auto_extension()

#     def blob_open[
#         conn_origin: MutOrigin, blob_origin: MutOrigin, //
#     ](
#         self,
#         db: MutPointer[sqlite3_connection, conn_origin],
#         mut zDb: String,
#         mut zTable: String,
#         mut zColumn: String,
#         iRow: Int64,
#         flags: c_int,
#         ppBlob: MutPointer[MutExternalPointer[sqlite3_blob], blob_origin],
#     ) raises FunctionUnavailableError -> SqliteResult:
#         """Open A BLOB For Incremental I/O.

#         This routine opens a handle to the BLOB located in row iRow, column zColumn,
#         table zTable in database zDb.

#         Parameters:
#             conn_origin: The origin of the database connection pointer.
#             blob_origin: The origin of the ppBlob pointer.

#         Args:
#             db: Database connection.
#             zDb: Database name (e.g., "main", "temp").
#             zTable: Table name.
#             zColumn: Column name.
#             iRow: Row ID.
#             flags: SQLITE_OPEN_READONLY or SQLITE_OPEN_READWRITE.
#             ppBlob: Output parameter for the BLOB handle.

#         Returns:
#             Result code (SQLITE_OK on success).

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_blob_open`.
#         """
#         return self.lib.sqlite3_blob_open(
#             db,
#             zDb.as_c_string_span().ptr(),
#             zTable.as_c_string_span().ptr(),
#             zColumn.as_c_string_span().ptr(),
#             iRow,
#             flags,
#             ppBlob,
#         )

#     def blob_reopen[
#         origin: MutOrigin, //
#     ](self, pBlob: MutPointer[sqlite3_blob, origin], iRow: Int64) raises FunctionUnavailableError -> SqliteResult:
#         """Move A BLOB Handle To A New Row.

#         This routine moves an existing BLOB handle to point to a different row
#         of the same database table.

#         Args:
#             pBlob: BLOB handle.
#             iRow: New row ID.

#         Returns:
#             Result code (SQLITE_OK on success).

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_blob_reopen`.
#         """
#         return self.lib.sqlite3_blob_reopen(pBlob, iRow)

#     def blob_close[
#         origin: MutOrigin, //
#     ](self, pBlob: MutPointer[sqlite3_blob, origin]) raises FunctionUnavailableError -> SqliteResult:
#         """Close A BLOB Handle.

#         This routine closes a BLOB handle that was previously opened.

#         Args:
#             pBlob: BLOB handle.

#         Returns:
#             Result code (SQLITE_OK on success).

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_blob_close`.
#         """
#         return self.lib.sqlite3_blob_close(pBlob)

#     def blob_bytes[
#         origin: ImmOrigin, //
#     ](self, pBlob: ImmPointer[sqlite3_blob, origin]) raises FunctionUnavailableError -> c_int:
#         """Return The Size Of An Open BLOB.

#         This routine returns the size in bytes of the BLOB accessible via the
#         BLOB handle.

#         Args:
#             pBlob: BLOB handle.

#         Returns:
#             Size of the BLOB in bytes.

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_blob_bytes`.
#         """
#         return self.lib.sqlite3_blob_bytes(pBlob)

#     def blob_read[
#         blob_origin: ImmOrigin, buffer_origin: MutOrigin, //
#     ](
#         self, pBlob: ImmPointer[sqlite3_blob, blob_origin], Z: MutOpaquePointer[buffer_origin], N: c_int, iOffset: c_int
#     ) raises FunctionUnavailableError -> SqliteResult:
#         """Read Data From A BLOB Incrementally.

#         This routine reads N bytes of data from the BLOB into buffer Z, starting
#         at offset iOffset.

#         Parameters:
#             buffer_origin: The origin of the Z pointer.

#         Args:
#             pBlob: BLOB handle.
#             Z: Buffer to read data into.
#             N: Number of bytes to read.
#             iOffset: Offset within the BLOB to start reading.

#         Returns:
#             Result code (SQLITE_OK on success).

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_blob_read`.
#         """
#         return self.lib.sqlite3_blob_read(pBlob, Z, N, iOffset)

#     def blob_write[
#         blob_origin: MutOrigin, buffer_origin: ImmOrigin, //
#     ](
#         self, pBlob: MutPointer[sqlite3_blob, blob_origin], z: ImmOpaquePointer[buffer_origin], n: c_int, iOffset: c_int
#     ) raises FunctionUnavailableError -> SqliteResult:
#         """Write Data Into A BLOB Incrementally.

#         This routine writes N bytes of data from buffer z into the BLOB, starting
#         at offset iOffset.

#         Parameters:
#             buffer_origin: The origin of the z pointer.

#         Args:
#             pBlob: BLOB handle.
#             z: Buffer containing data to write.
#             n: Number of bytes to write.
#             iOffset: Offset within the BLOB to start writing.

#         Returns:
#             Result code (SQLITE_OK on success).

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_blob_write`.
#         """
#         return self.lib.sqlite3_blob_write(pBlob, z, n, iOffset)

#     def file_control[
#         arg_origin: MutOrigin, conn_origin: MutOrigin, //
#     ](
#         self,
#         db: MutPointer[sqlite3_connection, conn_origin],
#         mut zDbName: String,
#         op: c_int,
#         pArg: MutOpaquePointer[arg_origin],
#     ) -> SqliteResult:
#         """Low-Level Control Of Database Files.

#         This routine provides a direct interface to the VFS layer for low-level
#         control of database files.

#         Parameters:
#             arg_origin: The origin of the pArg pointer.

#         Args:
#             db: Database connection.
#             zDbName: Database name (e.g., "main", "temp").
#             op: Operation code.
#             pArg: Operation-specific argument.

#         Returns:
#             Result code (SQLITE_OK on success).
#         """
#         return self.lib.sqlite3_file_control(db, zDbName.as_c_string_span().ptr(), op, pArg)

#     def backup_init[
#         dest_origin: MutOrigin, source_origin: MutOrigin, //
#     ](
#         self,
#         pDest: MutPointer[sqlite3_connection, dest_origin],
#         mut zDestName: String,
#         pSource: MutPointer[sqlite3_connection, source_origin],
#         mut zSourceName: String,
#     ) -> Optional[MutExternalPointer[sqlite3_backup]]:
#         """Initialize A Database Backup Operation.

#         This routine creates and returns a backup object used to copy the contents
#         of one database into another.

#         Args:
#             pDest: Destination database connection.
#             zDestName: Destination database name.
#             pSource: Source database connection.
#             zSourceName: Source database name.

#         Returns:
#             Backup handle or NULL on error.
#         """
#         return self.lib.sqlite3_backup_init(
#             pDest, zDestName.as_c_string_span().ptr(), pSource, zSourceName.as_c_string_span().ptr()
#         )

#     def backup_step(self, p: MutExternalPointer[sqlite3_backup], nPage: c_int) -> SqliteResult:
#         """Copy Up To nPage Pages Between Databases.

#         This routine copies up to nPage pages from the source database to the
#         destination database.

#         Args:
#             p: Backup handle.
#             nPage: Number of pages to copy, or -1 for all remaining pages.

#         Returns:
#             Result code (SQLITE_OK or SQLITE_DONE on success).
#         """
#         return self.lib.sqlite3_backup_step(p, nPage)

#     def backup_finish(self, p: MutExternalPointer[sqlite3_backup]) -> SqliteResult:
#         """Finish A Backup Operation.

#         This routine finishes a backup operation and releases the backup handle.

#         Args:
#             p: Backup handle.

#         Returns:
#             Result code (SQLITE_OK on success).
#         """
#         return self.lib.sqlite3_backup_finish(p)

#     def backup_remaining(self, p: MutExternalPointer[sqlite3_backup]) -> SqliteResult:
#         """Get Number Of Pages Still To Be Backed Up.

#         This routine returns the number of pages still to be backed up.

#         Args:
#             p: Backup handle.

#         Returns:
#             Number of pages remaining.
#         """
#         return self.lib.sqlite3_backup_remaining(p)

#     def backup_page_count(self, p: MutExternalPointer[sqlite3_backup]) -> SqliteResult:
#         """Get Total Number Of Pages In Source Database.

#         This routine returns the total number of pages in the source database.

#         Args:
#             p: Backup handle.

#         Returns:
#             Total number of pages.
#         """
#         return self.lib.sqlite3_backup_pagecount(p)

#     def unlock_notify[
#         arg_origin: MutOrigin, conn_origin: MutOrigin, //
#     ](
#         self,
#         pBlocked: MutPointer[sqlite3_connection, conn_origin],
#         xNotify: UnlockNotifyCallbackFn,
#         pNotifyArg: MutOpaquePointer[arg_origin],
#     ) raises FunctionUnavailableError -> SqliteResult:
#         """Register An Unlock Notification Callback.

#         This routine registers a callback that is invoked when a database connection
#         that was previously blocked is able to proceed.

#         Parameters:
#             arg_origin: The origin of the pNotifyArg pointer.

#         Args:
#             pBlocked: Database connection that is blocked.
#             xNotify: Callback function to invoke when unblocked.
#             pNotifyArg: User data pointer passed to callback.

#         Returns:
#             Result code (SQLITE_OK on success).

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_unlock_notify`.
#         """
#         return self.lib.sqlite3_unlock_notify(pBlocked, xNotify, pNotifyArg)

#     def config_log(self, xLog: Optional[LogCallbackFn], pArg: Optional[MutExternalPointer[NoneType]]) -> SqliteResult:
#         """Set The Error Log Callback.

#         Wraps `sqlite3_config(SQLITE_CONFIG_LOG, xLog, pArg)`. SQLite 3.42 and
#         later accept it at any time; older versions only before SQLite is
#         initialized. No other thread may be using SQLite while it runs.

#         Args:
#             xLog: The callback SQLite calls with `pArg`, the result code and the message, or `None` to stop logging.
#             pArg: The pointer passed to `xLog` as its first argument. Ignored when `xLog` is `None`.

#         Returns:
#             SQLITE_OK on success, or SQLITE_MISUSE if this SQLite only accepts it before initialization.
#         """
#         return self.lib.sqlite3_config_log(xLog, pArg)

#     def log(self, iErrCode: c_int, mut msg: String):
#         """Write A Message To The Error Log.

#         This routine writes a message to the SQLite error log. The message is
#         logged as is: it is passed to `sqlite3_log` as the argument of a `"%s"`
#         format, so `%` characters in it are not read as format directives.

#         Args:
#             iErrCode: Error code associated with the message.
#             msg: The message to log.
#         """
#         var fmt = String("%s")
#         self.lib.sqlite3_log(iErrCode, fmt.as_c_string_span().ptr(), msg.as_c_string_span().ptr())

#     def wal_hook[
#         conn_origin: MutOrigin, //
#     ](
#         self,
#         db: MutPointer[sqlite3_connection, conn_origin],
#         xCallback: Optional[MutExternalPointer[WALHookCallbackFn]],
#         pArg: Optional[MutExternalPointer[NoneType]],
#     ) raises FunctionUnavailableError -> Optional[MutExternalPointer[NoneType]]:
#         """Register A Write-Ahead Log Commit Hook.

#         This routine registers a callback function to be invoked whenever data is
#         committed to a database in WAL mode.


#         Args:
#             db: Database connection.
#             xCallback: Callback function invoked on WAL commits.
#             pArg: User data pointer passed to callback.

#         Returns:
#             Pointer to the previous WAL hook data.

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_wal_hook`.
#         """
#         return self.lib.sqlite3_wal_hook(db, xCallback, pArg)

#     def wal_autocheckpoint[
#         conn_origin: MutOrigin, //
#     ](self, db: MutPointer[sqlite3_connection, conn_origin], N: c_int) raises FunctionUnavailableError -> SqliteResult:
#         """Configure WAL Auto-Checkpoint.

#         This routine configures the database connection to automatically checkpoint
#         the WAL after N frames have been written.

#         Args:
#             db: Database connection.
#             N: Number of frames between auto-checkpoints (0 to disable).

#         Returns:
#             Result code (SQLITE_OK on success).

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_wal_autocheckpoint`.
#         """
#         return self.lib.sqlite3_wal_autocheckpoint(db, N)

#     def wal_checkpoint[
#         conn_origin: MutOrigin, //
#     ](
#         self, db: MutPointer[sqlite3_connection, conn_origin], var zDb: Optional[String]
#     ) raises FunctionUnavailableError -> SqliteResult:
#         """Checkpoint A Database.

#         This routine checkpoints database zDb attached to connection db.

#         Args:
#             db: Database connection.
#             zDb: Database name (NULL for all databases).

#         Returns:
#             Result code (SQLITE_OK on success).

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_wal_checkpoint`.
#         """
#         return self.lib.sqlite3_wal_checkpoint(db, _opt_ptr(zDb))

#     def wal_checkpoint_v2[
#         log_origin: MutOrigin, checkpoint_origin: MutOrigin, conn_origin: MutOrigin, //
#     ](
#         self,
#         db: MutPointer[sqlite3_connection, conn_origin],
#         var zDb: Optional[String],
#         eMode: c_int,
#         pnLog: MutPointer[c_int, log_origin],
#         pnCkpt: MutPointer[c_int, checkpoint_origin],
#     ) raises FunctionUnavailableError -> SqliteResult:
#         """Checkpoint A Database (Version 2).

#         This routine checkpoints database zDb with additional control over the
#         checkpoint operation and information about the checkpoint.

#         Parameters:
#             log_origin: The origin of the pnLog pointer.
#             checkpoint_origin: The origin of the pnCkpt pointer.

#         Args:
#             db: Database connection.
#             zDb: Database name (NULL for all databases).
#             eMode: Checkpoint mode (PASSIVE, FULL, RESTART, TRUNCATE).
#             pnLog: Output parameter for WAL log size.
#             pnCkpt: Output parameter for checkpointed frames.

#         Returns:
#             Result code (SQLITE_OK on success).

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_wal_checkpoint_v2`.
#         """
#         return self.lib.sqlite3_wal_checkpoint_v2(
#             db,
#             _opt_ptr(zDb),
#             eMode,
#             pnLog,
#             pnCkpt,
#         )

#     def vtab_config[
#         conn_origin: MutOrigin, //
#     ](self, db: MutPointer[sqlite3_connection, conn_origin], op: c_int) raises FunctionUnavailableError -> SqliteResult:
#         """Configure Virtual Table Behavior.

#         This routine configures various aspects of virtual table behavior.

#         Args:
#             db: Database connection.
#             op: Configuration operation.

#         Returns:
#             Result code (SQLITE_OK on success).

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_vtab_config`.
#         """
#         return self.lib.sqlite3_vtab_config(db, op)

#     def vtab_config[
#         conn_origin: MutOrigin, //
#     ](
#         self, db: MutPointer[sqlite3_connection, conn_origin], op: c_int, value: c_int
#     ) raises FunctionUnavailableError -> SqliteResult:
#         """Configure Virtual Table Behavior, for an option that takes an integer.

#         Args:
#             db: Database connection.
#             op: Configuration operation, such as `SQLITE_VTAB_CONSTRAINT_SUPPORT`.
#             value: The operation's integer argument.

#         Returns:
#             Result code (SQLITE_OK on success).

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_vtab_config`.
#         """
#         return self.lib.sqlite3_vtab_config(db, op, value)

#     def vtab_on_conflict[
#         conn_origin: MutOrigin, //
#     ](self, db: MutPointer[sqlite3_connection, conn_origin]) raises FunctionUnavailableError -> SqliteResult:
#         """Determine The ON CONFLICT Mode For A Virtual Table.

#         This routine returns the ON CONFLICT mode for the virtual table update
#         that is in progress.

#         Args:
#             db: Database connection.

#         Returns:
#             ON CONFLICT mode.

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_vtab_on_conflict`.
#         """
#         return self.lib.sqlite3_vtab_on_conflict(db)

#     def vtab_nochange(self, ctx: MutExternalPointer[sqlite3_context]) raises FunctionUnavailableError -> SqliteResult:
#         """Determine If A Column Is Unchanged In An UPDATE.

#         This routine returns true if a column in a virtual table UPDATE operation
#         has not changed.

#         Args:
#             ctx: SQL function context.

#         Returns:
#             Non-zero if the column has not changed.

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_vtab_nochange`.
#         """
#         return self.lib.sqlite3_vtab_nochange(ctx)

#     def vtab_collation(
#         self, pIdxInfo: MutExternalPointer[sqlite3_index_info], iCons: c_int
#     ) raises FunctionUnavailableError -> Optional[CStringSpan[ImmUntrackedOrigin]]:
#         """Get The Collation For A Virtual Table Constraint.

#         This routine returns the name of the collation sequence for a constraint
#         in a virtual table.

#         Args:
#             pIdxInfo: Index info structure.
#             iCons: Constraint index.

#         Returns:
#             Collation name.

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_vtab_collation`.
#         """
#         return self.lib.sqlite3_vtab_collation(pIdxInfo, iCons).map(_c_char_ptr_to_string_span)

#     def vtab_distinct(
#         self, pIdxInfo: MutExternalPointer[sqlite3_index_info]
#     ) raises FunctionUnavailableError -> SqliteResult:
#         """Determine If A Virtual Table Query Is DISTINCT.

#         This routine returns information about whether a query is DISTINCT.

#         Args:
#             pIdxInfo: Index info structure.

#         Returns:
#             DISTINCT mode indicator.

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_vtab_distinct`.
#         """
#         return self.lib.sqlite3_vtab_distinct(pIdxInfo)

#     def set_errmsg(
#         self, db: MutExternalPointer[sqlite3_connection], errcode: c_int, var message: Optional[String]
#     ) raises FunctionUnavailableError -> SqliteResult:
#         """Set The Error Code And Message Of A Connection.

#         Args:
#             db: Database connection handle.
#             errcode: The result code to report.
#             message: The message, or None for the default message of `errcode`.

#         Returns:
#             The result code.

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_set_errmsg`.
#         """
#         if message:
#             return self.lib.sqlite3_set_errmsg(
#                 db, errcode, message.value().as_c_string_span().ptr().unsafe_origin_cast[ImmUntrackedOrigin]()
#             )
#         return self.lib.sqlite3_set_errmsg(db, errcode, None)

#     def set_clientdata(
#         self,
#         db: MutExternalPointer[sqlite3_connection],
#         mut name: String,
#         data: Optional[MutExternalPointer[NoneType]],
#         destructor: Optional[ResultDestructorFn],
#     ) raises FunctionUnavailableError -> SqliteResult:
#         """Attach Client Data To A Connection.

#         Args:
#             db: Database connection handle.
#             name: The key.
#             data: The data, or None to remove the entry.
#             destructor: Called on `data` when it's replaced or the connection closes.

#         Returns:
#             The result code.

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_set_clientdata`.
#         """
#         return self.lib.sqlite3_set_clientdata(
#             db, name.as_c_string_span().ptr().unsafe_origin_cast[ImmUntrackedOrigin](), data, destructor
#         )

#     def get_clientdata(
#         self, db: MutExternalPointer[sqlite3_connection], mut name: String
#     ) raises FunctionUnavailableError -> Optional[MutExternalPointer[NoneType]]:
#         """Retrieve Client Data From A Connection.

#         Args:
#             db: Database connection handle.
#             name: The key.

#         Returns:
#             The data, or None.

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_get_clientdata`.
#         """
#         return self.lib.sqlite3_get_clientdata(
#             db, name.as_c_string_span().ptr().unsafe_origin_cast[ImmUntrackedOrigin]()
#         )

#     def vtab_in(
#         self, pIdxInfo: MutExternalPointer[sqlite3_index_info], iCons: c_int, bHandle: c_int
#     ) raises FunctionUnavailableError -> Bool:
#         """Identify And Handle IN Constraints In xBestIndex.

#         Args:
#             pIdxInfo: Index info structure.
#             iCons: The constraint index.
#             bHandle: 1 to receive the whole IN list in xFilter, 0 to receive one value at a time, -1 to only ask.

#         Returns:
#             True if the constraint is an IN that can be handled all at once.

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_vtab_in`.
#         """
#         return self.lib.sqlite3_vtab_in(pIdxInfo, iCons, bHandle) != 0

#     def vtab_in_first(
#         self,
#         pVal: MutExternalPointer[sqlite3_value],
#         mut out_value: Optional[MutExternalPointer[sqlite3_value]],
#     ) raises FunctionUnavailableError -> SqliteResult:
#         """Find The First Value Of An IN Constraint's Right-Hand Side.

#         Args:
#             pVal: The xFilter argument for an IN constraint handled all at once.
#             out_value: Receives the first value, or None if the list is empty.

#         Returns:
#             SQLITE_OK, SQLITE_DONE if the list is empty, or an error code.

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_vtab_in_first`.
#         """
#         out_value = None
#         return self.lib.sqlite3_vtab_in_first(pVal, Pointer(to=out_value).unsafe_origin_cast[MutUntrackedOrigin]())

#     def vtab_in_next(
#         self,
#         pVal: MutExternalPointer[sqlite3_value],
#         mut out_value: Optional[MutExternalPointer[sqlite3_value]],
#     ) raises FunctionUnavailableError -> SqliteResult:
#         """Find The Next Value Of An IN Constraint's Right-Hand Side.

#         Args:
#             pVal: The xFilter argument for an IN constraint handled all at once.
#             out_value: Receives the next value, or None at the end.

#         Returns:
#             SQLITE_OK, SQLITE_DONE at the end, or an error code.

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_vtab_in_next`.
#         """
#         out_value = None
#         return self.lib.sqlite3_vtab_in_next(pVal, Pointer(to=out_value).unsafe_origin_cast[MutUntrackedOrigin]())

#     def vtab_rhs_value(
#         self,
#         pIdxInfo: MutExternalPointer[sqlite3_index_info],
#         iCons: c_int,
#         mut out_value: Optional[MutExternalPointer[sqlite3_value]],
#     ) raises FunctionUnavailableError -> SqliteResult:
#         """Constraint Values In xBestIndex.

#         Args:
#             pIdxInfo: Index info structure.
#             iCons: The constraint index.
#             out_value: Receives the constraint's right-hand side, if known while planning.

#         Returns:
#             SQLITE_OK if the value is available, SQLITE_NOTFOUND if not, or an error code.

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_vtab_rhs_value`.
#         """
#         out_value = None
#         return self.lib.sqlite3_vtab_rhs_value(
#             pIdxInfo, iCons, Pointer(to=out_value).unsafe_origin_cast[MutUntrackedOrigin]()
#         )

#     def create_module[
#         origin: MutOrigin, conn_origin: MutOrigin, //
#     ](
#         self,
#         db: MutPointer[sqlite3_connection, conn_origin],
#         module_name: StringSpan,
#         module_ptr: MutPointer[sqlite3_module, origin],
#     ) raises FunctionUnavailableError -> SqliteResult:
#         """Register A Virtual Table Module.

#         Registers a virtual table module with a database connection. The module
#         is identified by name and can be used to create virtual tables.

#         SQLite only borrows `module_ptr`; it must remain valid until the module
#         is unregistered by `sqlite3_close`. A NULL destructor is registered so
#         SQLite never frees it — the caller retains ownership and is responsible
#         for freeing the module after the connection is closed.

#         Args:
#             db: Database connection handle.
#             module_name: Name to register the virtual table module under.
#             module_ptr: Pointer to the module implementation. Borrowed by
#                 SQLite; ownership stays with the caller.

#         Returns:
#             SQLITE_OK on success, or an error code on failure.

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_create_module_v2`.
#         """
#         var name = String(module_name)
#         return self.lib.sqlite3_create_module_v2(
#             db,
#             name.as_c_string_span().ptr(),
#             module_ptr,
#             None,
#             DestructorHint.static.destructor(),
#         )

#     def declare_vtab[
#         conn_origin: MutOrigin, //
#     ](
#         self,
#         db: MutPointer[sqlite3_connection, conn_origin],
#         mut schema_sql: String,
#     ) raises FunctionUnavailableError -> SqliteResult:
#         """Declare The Schema Of A Virtual Table.

#         Must be called from within an xCreate or xConnect method to declare
#         the schema of the virtual table via a CREATE TABLE SQL statement.

#         Args:
#             db: Database connection passed to xCreate or xConnect.
#             schema_sql: CREATE TABLE statement describing the virtual table schema.

#         Returns:
#             SQLITE_OK on success, or an error code on failure.

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_declare_vtab`.
#         """
#         return self.lib.sqlite3_declare_vtab(db, schema_sql.as_c_string_span().ptr())

#     def db_cacheflush[
#         conn_origin: MutOrigin, //
#     ](self, db: MutPointer[sqlite3_connection, conn_origin]) raises FunctionUnavailableError -> SqliteResult:
#         """Flush Dirty Pages To Disk.

#         This routine attempts to flush any dirty pages in the pager cache to disk.

#         Args:
#             db: Database connection.

#         Returns:
#             Result code (SQLITE_OK on success).

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_db_cacheflush`.
#         """
#         return self.lib.sqlite3_db_cacheflush(db)

#     def serialize[
#         origin: MutOrigin, conn_origin: MutOrigin, //
#     ](
#         self,
#         db: MutPointer[sqlite3_connection, conn_origin],
#         mut zSchema: String,
#         piSize: MutPointer[Int64, origin],
#         mFlags: UInt32,
#     ) raises FunctionUnavailableError -> Optional[Span[Byte, MutUntrackedOrigin]]:
#         """Serialize A Database.

#         This routine serializes a database into a memory buffer that can be
#         written to disk or transmitted over a network.

#         Unless `mFlags` includes `SQLITE_SERIALIZE_NOCOPY`, the returned buffer
#         is a fresh allocation owned by the caller, who is responsible for
#         freeing it with `sqlite3_free()` once done with it.

#         Args:
#             db: Database connection.
#             zSchema: Database name to serialize.
#             piSize: Output parameter for the size of the serialized database.
#             mFlags: Serialization flags.

#         Returns:
#             The serialized database buffer, or None on error. The buffer
#             remains mutable so the caller can free it after copying out of it.

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_serialize`.
#         """
#         guard case .some(ptr) = self.lib.sqlite3_serialize(db, zSchema.as_c_string_span().ptr(), piSize, mFlags) else:
#             return None

#         return Span(unsafe_ptr=ptr, length=Int(piSize[]))

#     def deserialize[
#         origin: MutOrigin, conn_origin: MutOrigin, //
#     ](
#         self,
#         db: MutPointer[sqlite3_connection, conn_origin],
#         mut zSchema: String,
#         pData: MutPointer[UInt8, origin],
#         szDb: Int64,
#         szBuf: Int64,
#         mFlags: UInt32,
#     ) raises FunctionUnavailableError -> SqliteResult:
#         """Deserialize A Database.

#         This routine deserializes a database from a memory buffer, replacing the
#         current contents of the database.

#         Args:
#             db: Database connection.
#             zSchema: Database name to deserialize into.
#             pData: Pointer to the serialized database buffer.
#             szDb: Size of the database in bytes.
#             szBuf: Size of the buffer in bytes.
#             mFlags: Deserialization flags.

#         Returns:
#             Result code (SQLITE_OK on success).

#         Raises:
#             FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_deserialize`.
#         """
#         return self.lib.sqlite3_deserialize(db, zSchema.as_c_string_span().ptr(), pData, szDb, szBuf, mFlags)
