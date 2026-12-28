"""Result codes, and functions that describe the last error."""
from slight.sqlite3.api import sqlite
from slight.sqlite3.db import sqlite3_connection
from slight.sqlite3.types import SQLITE_LINK_STATIC, FunctionUnavailableError, ImmExternalPointer
from std.ffi import c_char, c_int, external_call


comptime SQLITE_OK: c_int = 0
"""SQLITE Result Code: Successful result."""
comptime SQLITE_ERROR: c_int = 1
"""SQLITE Result Code: SQL error or missing database."""
comptime SQLITE_INTERNAL: c_int = 2
"""SQLITE Result Code: Internal logic error in SQLite."""
comptime SQLITE_PERM: c_int = 3
"""SQLITE Result Code: Access permission denied."""
comptime SQLITE_ABORT: c_int = 4
"""SQLITE Result Code: Callback routine requested an abort."""
comptime SQLITE_BUSY: c_int = 5
"""SQLITE Result Code: The database file is locked."""
comptime SQLITE_LOCKED: c_int = 6
"""SQLITE Result Code: A table in the database is locked."""
comptime SQLITE_NOMEM: c_int = 7
"""SQLITE Result Code: A malloc() failed."""
comptime SQLITE_READONLY: c_int = 8
"""SQLITE Result Code: Attempt to write a readonly database."""
comptime SQLITE_INTERRUPT: c_int = 9
"""SQLITE Result Code: Operation terminated by sqlite3_interrupt()."""
comptime SQLITE_IOERR: c_int = 10
"""SQLITE Result Code: Some kind of disk I/O error occurred."""
comptime SQLITE_CORRUPT: c_int = 11
"""SQLITE Result Code: The database disk image is malformed."""
comptime SQLITE_NOTFOUND: c_int = 12
"""SQLITE Result Code: The requested item could not be found."""
comptime SQLITE_FULL: c_int = 13
"""SQLITE Result Code: The database is full."""
comptime SQLITE_CANTOPEN: c_int = 14
"""SQLITE Result Code: The database file could not be opened."""
comptime SQLITE_PROTOCOL: c_int = 15
"""SQLITE Result Code: A protocol error occurred."""
comptime SQLITE_EMPTY: c_int = 16
"""SQLITE Result Code: The database is empty."""
comptime SQLITE_SCHEMA: c_int = 17
"""SQLITE Result Code: The database schema has changed."""
comptime SQLITE_TOOBIG: c_int = 18
"""SQLITE Result Code: The data is too large."""
comptime SQLITE_CONSTRAINT: c_int = 19
"""SQLITE Result Code: A constraint violation occurred."""
comptime SQLITE_MISMATCH: c_int = 20
"""SQLITE Result Code: Data type mismatch."""
comptime SQLITE_MISUSE: c_int = 21
"""SQLITE Result Code: The library was used incorrectly."""
comptime SQLITE_NOLFS: c_int = 22
"""SQLITE Result Code: The database is too large for the file system."""
comptime SQLITE_AUTH: c_int = 23
"""SQLITE Result Code: Authorization denied."""
comptime SQLITE_FORMAT: c_int = 24
"""SQLITE Result Code: Auxiliary database format error."""
comptime SQLITE_RANGE: c_int = 25
"""SQLITE Result Code: 2nd parameter to sqlite3_bind out of range."""
comptime SQLITE_NOTADB: c_int = 26
"""SQLITE Result Code: File opened that is not a database file."""
comptime SQLITE_NOTICE: c_int = 27
"""SQLITE Result Code: Notifications from sqlite3_log()."""
comptime SQLITE_WARNING: c_int = 28
"""SQLITE Result Code: Warnings from sqlite3_log()."""
comptime SQLITE_ROW: c_int = 100
"""SQLITE Result Code: sqlite3_step() has another row ready."""
comptime SQLITE_DONE: c_int = 101
"""SQLITE Result Code: sqlite3_step() has finished executing."""
comptime SQLITE_ERROR_MISSING_COLLSEQ: c_int = 257
"""SQLITE Extended Result Code: An SQL statement could not be prepared because a collating sequence named in it is not defined."""
comptime SQLITE_ERROR_RETRY: c_int = 513
"""SQLITE Extended Result Code: Used internally by SQLite to request that a statement be prepared again."""
comptime SQLITE_ERROR_SNAPSHOT: c_int = 769
"""SQLITE Extended Result Code: A historical snapshot could not be opened, typically because it is no longer available."""
comptime SQLITE_ERROR_RESERVESIZE: c_int = 1025
"""SQLITE Extended Result Code: `SQLITE_ERROR | (4<<8)`. sqlite3.h defines it, but SQLite does not document its meaning."""
comptime SQLITE_ERROR_KEY: c_int = 1281
"""SQLITE Extended Result Code: `SQLITE_ERROR | (5<<8)`. sqlite3.h defines it, but SQLite does not document its meaning."""
comptime SQLITE_ERROR_UNABLE: c_int = 1537
"""SQLITE Extended Result Code: `SQLITE_ERROR | (6<<8)`. sqlite3.h defines it, but SQLite does not document its meaning."""
comptime SQLITE_IOERR_READ: c_int = 266
"""SQLITE Extended Result Code: An I/O error in the VFS layer while trying to read from a file on disk."""
comptime SQLITE_IOERR_SHORT_READ: c_int = 522
"""SQLITE Extended Result Code: A read in the VFS layer could not return the requested number of bytes."""
comptime SQLITE_IOERR_WRITE: c_int = 778
"""SQLITE Extended Result Code: An I/O error in the VFS layer while trying to write to a file on disk."""
comptime SQLITE_IOERR_FSYNC: c_int = 1034
"""SQLITE Extended Result Code: An I/O error while trying to flush previously written content to persistent storage."""
comptime SQLITE_IOERR_DIR_FSYNC: c_int = 1290
"""SQLITE Extended Result Code: An I/O error while trying to fsync a directory to make a file creation or deletion durable."""
comptime SQLITE_IOERR_TRUNCATE: c_int = 1546
"""SQLITE Extended Result Code: An I/O error in the VFS layer while trying to truncate a file."""
comptime SQLITE_IOERR_FSTAT: c_int = 1802
"""SQLITE Extended Result Code: An I/O error while trying to invoke fstat() (or equivalent) on a file."""
comptime SQLITE_IOERR_UNLOCK: c_int = 2058
"""SQLITE Extended Result Code: An I/O error within the xUnlock method of a VFS file."""
comptime SQLITE_IOERR_RDLOCK: c_int = 2314
"""SQLITE Extended Result Code: An I/O error while trying to obtain a read lock."""
comptime SQLITE_IOERR_DELETE: c_int = 2570
"""SQLITE Extended Result Code: An I/O error within the xDelete method of a VFS."""
comptime SQLITE_IOERR_BLOCKED: c_int = 2826
"""SQLITE Extended Result Code: No longer used."""
comptime SQLITE_IOERR_NOMEM: c_int = 3082
"""SQLITE Extended Result Code: An operation could not finish because the VFS layer could not allocate memory."""
comptime SQLITE_IOERR_ACCESS: c_int = 3338
"""SQLITE Extended Result Code: An I/O error within the xAccess method of a VFS."""
comptime SQLITE_IOERR_CHECKRESERVEDLOCK: c_int = 3594
"""SQLITE Extended Result Code: An I/O error within the xCheckReservedLock method of a VFS file."""
comptime SQLITE_IOERR_LOCK: c_int = 3850
"""SQLITE Extended Result Code: An I/O error in the advisory file locking logic."""
comptime SQLITE_IOERR_CLOSE: c_int = 4106
"""SQLITE Extended Result Code: An I/O error within the xClose method of a VFS file."""
comptime SQLITE_IOERR_DIR_CLOSE: c_int = 4362
"""SQLITE Extended Result Code: No longer used."""
comptime SQLITE_IOERR_SHMOPEN: c_int = 4618
"""SQLITE Extended Result Code: An I/O error within the xShmMap method while opening the WAL-index shared memory."""
comptime SQLITE_IOERR_SHMSIZE: c_int = 4874
"""SQLITE Extended Result Code: An I/O error within the xShmMap method while checking the size of the WAL-index shared memory."""
comptime SQLITE_IOERR_SHMLOCK: c_int = 5130
"""SQLITE Extended Result Code: No longer used."""
comptime SQLITE_IOERR_SHMMAP: c_int = 5386
"""SQLITE Extended Result Code: An I/O error within the xShmMap method while mapping WAL-index shared memory into the process."""
comptime SQLITE_IOERR_SEEK: c_int = 5642
"""SQLITE Extended Result Code: An I/O error within the xRead or xWrite method while seeking the file descriptor."""
comptime SQLITE_IOERR_DELETE_NOENT: c_int = 5898
"""SQLITE Extended Result Code: The xDelete method of a VFS failed because the file to delete does not exist."""
comptime SQLITE_IOERR_MMAP: c_int = 6154
"""SQLITE Extended Result Code: An I/O error within the xFetch or xUnfetch method while trying to memory-map part of the file."""
comptime SQLITE_IOERR_GETTEMPPATH: c_int = 6410
"""SQLITE Extended Result Code: The VFS could not find a directory in which to create temporary files."""
comptime SQLITE_IOERR_CONVPATH: c_int = 6666
"""SQLITE Extended Result Code: Used only by Cygwin VFS: the cygwin_conv_path() system call failed."""
comptime SQLITE_IOERR_VNODE: c_int = 6922
"""SQLITE Extended Result Code: Reserved for use by extensions; not used by the SQLite core."""
comptime SQLITE_IOERR_AUTH: c_int = 7178
"""SQLITE Extended Result Code: Reserved for use by extensions; not used by the SQLite core."""
comptime SQLITE_IOERR_BEGIN_ATOMIC: c_int = 7434
"""SQLITE Extended Result Code: The underlying OS failed to start a batch-atomic write (SQLITE_FCNTL_BEGIN_ATOMIC_WRITE)."""
comptime SQLITE_IOERR_COMMIT_ATOMIC: c_int = 7690
"""SQLITE Extended Result Code: The underlying OS failed to commit a batch-atomic write (SQLITE_FCNTL_COMMIT_ATOMIC_WRITE)."""
comptime SQLITE_IOERR_ROLLBACK_ATOMIC: c_int = 7946
"""SQLITE Extended Result Code: The underlying OS failed to roll back a batch-atomic write (SQLITE_FCNTL_ROLLBACK_ATOMIC_WRITE)."""
comptime SQLITE_IOERR_DATA: c_int = 8202
"""SQLITE Extended Result Code: The checksum VFS shim found a checksum mismatch on a page read from disk."""
comptime SQLITE_IOERR_CORRUPTFS: c_int = 8458
"""SQLITE Extended Result Code: A seek or read failure was caused by a corrupt filesystem rather than a corrupt database."""
comptime SQLITE_IOERR_IN_PAGE: c_int = 8714
"""SQLITE Extended Result Code: An OS error occurred while reading a page from a memory-mapped database file."""
comptime SQLITE_IOERR_BADKEY: c_int = 8970
"""SQLITE Extended Result Code: `SQLITE_IOERR | (35<<8)`. sqlite3.h defines it, but SQLite does not document its meaning."""
comptime SQLITE_IOERR_CODEC: c_int = 9226
"""SQLITE Extended Result Code: `SQLITE_IOERR | (36<<8)`. sqlite3.h defines it, but SQLite does not document its meaning."""
comptime SQLITE_LOCKED_SHAREDCACHE: c_int = 262
"""SQLITE Extended Result Code: SQLITE_LOCKED with shared cache."""
comptime SQLITE_LOCKED_VTAB: c_int = 518
"""SQLITE Extended Result Code: Not used by the SQLite core; available to virtual table implementations to report a locked table."""
comptime SQLITE_BUSY_RECOVERY: c_int = 261
"""SQLITE Extended Result Code: Another connection is recovering a WAL-mode database after a crash."""
comptime SQLITE_BUSY_SNAPSHOT: c_int = 517
"""SQLITE Extended Result Code: A read transaction could not be upgraded to a write transaction because its snapshot is stale."""
comptime SQLITE_BUSY_TIMEOUT: c_int = 773
"""SQLITE Extended Result Code: A blocking Posix advisory file lock request in the VFS timed out."""
comptime SQLITE_CANTOPEN_NOTEMPDIR: c_int = 270
"""SQLITE Extended Result Code: No longer used."""
comptime SQLITE_CANTOPEN_ISDIR: c_int = 526
"""SQLITE Extended Result Code: The file could not be opened because it is a directory."""
comptime SQLITE_CANTOPEN_FULLPATH: c_int = 782
"""SQLITE Extended Result Code: The OS could not convert the filename into a full pathname."""
comptime SQLITE_CANTOPEN_CONVPATH: c_int = 1038
"""SQLITE Extended Result Code: Used only by Cygwin VFS: the cygwin_conv_path() system call failed while opening a file."""
comptime SQLITE_CANTOPEN_DIRTYWAL: c_int = 1294
"""SQLITE Extended Result Code: Not used."""
comptime SQLITE_CANTOPEN_SYMLINK: c_int = 1550
"""SQLITE Extended Result Code: The file is a symbolic link and SQLITE_OPEN_NOFOLLOW was set."""
comptime SQLITE_CORRUPT_VTAB: c_int = 267
"""SQLITE Extended Result Code: Content in a virtual table is corrupt."""
comptime SQLITE_CORRUPT_SEQUENCE: c_int = 523
"""SQLITE Extended Result Code: The schema of the sqlite_sequence table is corrupt."""
comptime SQLITE_CORRUPT_INDEX: c_int = 779
"""SQLITE Extended Result Code: An index is missing entries or has extra ones; it may be fixed with REINDEX."""
comptime SQLITE_READONLY_RECOVERY: c_int = 264
"""SQLITE Extended Result Code: A WAL-mode database cannot be opened because it needs recovery, which requires write access."""
comptime SQLITE_READONLY_CANTLOCK: c_int = 520
"""SQLITE Extended Result Code: A read-only WAL-mode database could not be opened because its shared-memory file is unwritable."""
comptime SQLITE_READONLY_ROLLBACK: c_int = 776
"""SQLITE Extended Result Code: The database has a hot journal that needs to be rolled back, but no write access to do so."""
comptime SQLITE_READONLY_DBMOVED: c_int = 1032
"""SQLITE Extended Result Code: The database file was renamed or unlinked since it was opened, so it cannot be modified."""
comptime SQLITE_READONLY_CANTINIT: c_int = 1288
"""SQLITE Extended Result Code: The shared-memory region used by WAL mode exists but its content is unreliable and unusable."""
comptime SQLITE_READONLY_DIRECTORY: c_int = 1544
"""SQLITE Extended Result Code: The database is read-only because its directory does not allow creating a journal file."""
comptime SQLITE_ABORT_ROLLBACK: c_int = 516
"""SQLITE Extended Result Code: An SQL statement was aborted because the transaction it was part of was rolled back."""
comptime SQLITE_CONSTRAINT_CHECK: c_int = 275
"""SQLITE Extended Result Code: A CHECK constraint failed."""
comptime SQLITE_CONSTRAINT_COMMITHOOK: c_int = 531
"""SQLITE Extended Result Code: A commit hook callback returned non-zero, turning the COMMIT into a ROLLBACK."""
comptime SQLITE_CONSTRAINT_FOREIGNKEY: c_int = 787
"""SQLITE Extended Result Code: A foreign key constraint failed."""
comptime SQLITE_CONSTRAINT_FUNCTION: c_int = 1043
"""SQLITE Extended Result Code: Available for use by extension functions; not used by the SQLite core."""
comptime SQLITE_CONSTRAINT_NOTNULL: c_int = 1299
"""SQLITE Extended Result Code: A NOT NULL constraint failed."""
comptime SQLITE_CONSTRAINT_PRIMARYKEY: c_int = 1555
"""SQLITE Extended Result Code: A PRIMARY KEY constraint failed."""
comptime SQLITE_CONSTRAINT_TRIGGER: c_int = 1811
"""SQLITE Extended Result Code: A RAISE function within a trigger fired, causing the SQL statement to abort."""
comptime SQLITE_CONSTRAINT_UNIQUE: c_int = 2067
"""SQLITE Extended Result Code: A UNIQUE constraint failed."""
comptime SQLITE_CONSTRAINT_VTAB: c_int = 2323
"""SQLITE Extended Result Code: Available for use by virtual table implementations; not used by the SQLite core."""
comptime SQLITE_CONSTRAINT_ROWID: c_int = 2579
"""SQLITE Extended Result Code: A rowid is not unique."""
comptime SQLITE_CONSTRAINT_PINNED: c_int = 2835
"""SQLITE Extended Result Code: An UPDATE trigger tried to delete the row being updated in the middle of the update."""
comptime SQLITE_CONSTRAINT_DATATYPE: c_int = 3091
"""SQLITE Extended Result Code: An insert or update put a value of the wrong type into a column of a STRICT table."""
comptime SQLITE_NOTICE_RECOVER_WAL: c_int = 283
"""SQLITE Extended Result Code: Passed to sqlite3_log() when a WAL-mode database file is recovered."""
comptime SQLITE_NOTICE_RECOVER_ROLLBACK: c_int = 539
"""SQLITE Extended Result Code: Passed to sqlite3_log() when a hot journal is rolled back."""
comptime SQLITE_NOTICE_RBU: c_int = 795
"""SQLITE Extended Result Code: Used by the RBU extension to report a notice through sqlite3_log()."""
comptime SQLITE_WARNING_AUTOINDEX: c_int = 284
"""SQLITE Extended Result Code: Passed to sqlite3_log() when an automatic index is created; the schema may need a permanent index."""
comptime SQLITE_AUTH_USER: c_int = 279
"""SQLITE Extended Result Code: No longer used."""
comptime SQLITE_OK_LOAD_PERMANENTLY: c_int = 256
"""SQLITE Extended Result Code: Returned by an extension's init function to keep the extension loaded after the connection closes."""
comptime SQLITE_OK_SYMLINK: c_int = 512
"""SQLITE Extended Result Code: Used internally by the unix VFS to report that a pathname was a symbolic link."""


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
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_extended_result_codes", c_int](db, onoff)
    else:
        return sqlite()._sqlite3_extended_result_codes(db, onoff)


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
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_errcode", c_int](db)
    else:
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
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_extended_errcode", c_int](db)
    else:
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
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_errmsg", Optional[ImmExternalPointer[c_char]]](db)
    else:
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
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_errstr", Optional[ImmExternalPointer[c_char]]](e)
    else:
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
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_error_offset", c_int](db)
    else:
        guard case .some(func) = sqlite()._sqlite3_error_offset else:
            raise FunctionUnavailableError("sqlite3_error_offset")
        return func(db)
