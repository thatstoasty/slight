"""SQLite Result wrapper."""
from slight.ffi.types import (
    SQLITE_ABORT,
    SQLITE_ABORT_ROLLBACK,
    SQLITE_AUTH,
    SQLITE_AUTH_USER,
    SQLITE_BUSY,
    SQLITE_BUSY_RECOVERY,
    SQLITE_BUSY_SNAPSHOT,
    SQLITE_BUSY_TIMEOUT,
    SQLITE_CANTOPEN,
    SQLITE_CANTOPEN_CONVPATH,
    SQLITE_CANTOPEN_DIRTYWAL,
    SQLITE_CANTOPEN_FULLPATH,
    SQLITE_CANTOPEN_ISDIR,
    SQLITE_CANTOPEN_NOTEMPDIR,
    SQLITE_CANTOPEN_SYMLINK,
    SQLITE_CONSTRAINT,
    SQLITE_CONSTRAINT_CHECK,
    SQLITE_CONSTRAINT_COMMITHOOK,
    SQLITE_CONSTRAINT_DATATYPE,
    SQLITE_CONSTRAINT_FOREIGNKEY,
    SQLITE_CONSTRAINT_FUNCTION,
    SQLITE_CONSTRAINT_NOTNULL,
    SQLITE_CONSTRAINT_PINNED,
    SQLITE_CONSTRAINT_PRIMARYKEY,
    SQLITE_CONSTRAINT_ROWID,
    SQLITE_CONSTRAINT_TRIGGER,
    SQLITE_CONSTRAINT_UNIQUE,
    SQLITE_CONSTRAINT_VTAB,
    SQLITE_CORRUPT,
    SQLITE_CORRUPT_INDEX,
    SQLITE_CORRUPT_SEQUENCE,
    SQLITE_CORRUPT_VTAB,
    SQLITE_DONE,
    SQLITE_EMPTY,
    SQLITE_ERROR,
    SQLITE_ERROR_KEY,
    SQLITE_ERROR_MISSING_COLLSEQ,
    SQLITE_ERROR_RESERVESIZE,
    SQLITE_ERROR_RETRY,
    SQLITE_ERROR_SNAPSHOT,
    SQLITE_ERROR_UNABLE,
    SQLITE_FORMAT,
    SQLITE_FULL,
    SQLITE_INTERNAL,
    SQLITE_INTERRUPT,
    SQLITE_IOERR,
    SQLITE_IOERR_ACCESS,
    SQLITE_IOERR_AUTH,
    SQLITE_IOERR_BADKEY,
    SQLITE_IOERR_BEGIN_ATOMIC,
    SQLITE_IOERR_BLOCKED,
    SQLITE_IOERR_CHECKRESERVEDLOCK,
    SQLITE_IOERR_CLOSE,
    SQLITE_IOERR_CODEC,
    SQLITE_IOERR_COMMIT_ATOMIC,
    SQLITE_IOERR_CONVPATH,
    SQLITE_IOERR_CORRUPTFS,
    SQLITE_IOERR_DATA,
    SQLITE_IOERR_DELETE,
    SQLITE_IOERR_DELETE_NOENT,
    SQLITE_IOERR_DIR_CLOSE,
    SQLITE_IOERR_DIR_FSYNC,
    SQLITE_IOERR_FSTAT,
    SQLITE_IOERR_FSYNC,
    SQLITE_IOERR_GETTEMPPATH,
    SQLITE_IOERR_IN_PAGE,
    SQLITE_IOERR_LOCK,
    SQLITE_IOERR_MMAP,
    SQLITE_IOERR_NOMEM,
    SQLITE_IOERR_RDLOCK,
    SQLITE_IOERR_READ,
    SQLITE_IOERR_ROLLBACK_ATOMIC,
    SQLITE_IOERR_SEEK,
    SQLITE_IOERR_SHMLOCK,
    SQLITE_IOERR_SHMMAP,
    SQLITE_IOERR_SHMOPEN,
    SQLITE_IOERR_SHMSIZE,
    SQLITE_IOERR_SHORT_READ,
    SQLITE_IOERR_TRUNCATE,
    SQLITE_IOERR_UNLOCK,
    SQLITE_IOERR_VNODE,
    SQLITE_IOERR_WRITE,
    SQLITE_LOCKED,
    SQLITE_LOCKED_SHAREDCACHE,
    SQLITE_LOCKED_VTAB,
    SQLITE_MISMATCH,
    SQLITE_MISUSE,
    SQLITE_NOLFS,
    SQLITE_NOMEM,
    SQLITE_NOTADB,
    SQLITE_NOTFOUND,
    SQLITE_NOTICE,
    SQLITE_NOTICE_RBU,
    SQLITE_NOTICE_RECOVER_ROLLBACK,
    SQLITE_NOTICE_RECOVER_WAL,
    SQLITE_OK,
    SQLITE_OK_LOAD_PERMANENTLY,
    SQLITE_OK_SYMLINK,
    SQLITE_PERM,
    SQLITE_PROTOCOL,
    SQLITE_RANGE,
    SQLITE_READONLY,
    SQLITE_READONLY_CANTINIT,
    SQLITE_READONLY_CANTLOCK,
    SQLITE_READONLY_DBMOVED,
    SQLITE_READONLY_DIRECTORY,
    SQLITE_READONLY_RECOVERY,
    SQLITE_READONLY_ROLLBACK,
    SQLITE_ROW,
    SQLITE_SCHEMA,
    SQLITE_TOOBIG,
    SQLITE_WARNING,
    SQLITE_WARNING_AUTOINDEX,
)
from slight.util import _c_char_ptr_to_string_span

from slight.ffi import sqlite3


struct SqliteResult(Equatable, Intable, TrivialRegisterPassable, Writable):
    """A wrapper around SQLite result codes that provides more descriptive error handling and utilities."""

    var value: Int32
    """The underlying SQLite result code value."""
    comptime OK = Self(SQLITE_OK)
    """A successful result."""
    comptime ERROR = Self(SQLITE_ERROR)
    """A generic error."""
    comptime INTERNAL = Self(SQLITE_INTERNAL)
    """Internal logic error in SQLite."""
    comptime PERM = Self(SQLITE_PERM)
    """Access permission denied."""
    comptime ABORT = Self(SQLITE_ABORT)
    """Callback routine requested an abort."""
    comptime BUSY = Self(SQLITE_BUSY)
    """The database file is locked."""
    comptime LOCKED = Self(SQLITE_LOCKED)
    """A table in the database is locked."""
    comptime NO_MEM = Self(SQLITE_NOMEM)
    """A malloc() failed."""
    comptime READ_ONLY = Self(SQLITE_READONLY)
    """Attempt to write a readonly database."""
    comptime INTERRUPT = Self(SQLITE_INTERRUPT)
    """Operation terminated by sqlite3_interrupt()."""
    comptime IO_ERROR = Self(SQLITE_IOERR)
    """Some kind of disk I/O error occurred."""
    comptime CORRUPT = Self(SQLITE_CORRUPT)
    """The database disk image is malformed."""
    comptime NOT_FOUND = Self(SQLITE_NOTFOUND)
    """Unknown opcode in sqlite3_file_control()."""
    comptime FULL = Self(SQLITE_FULL)
    """Insertion failed because database is full."""
    comptime CANT_OPEN = Self(SQLITE_CANTOPEN)
    """Unable to open the database file."""
    comptime PROTOCOL = Self(SQLITE_PROTOCOL)
    """Database lock protocol error."""
    comptime EMPTY = Self(SQLITE_EMPTY)
    """Database is empty."""
    comptime SCHEMA = Self(SQLITE_SCHEMA)
    """The database schema changed."""
    comptime TOO_BIG = Self(SQLITE_TOOBIG)
    """String or BLOB exceeds size limit."""
    comptime CONSTRAINT = Self(SQLITE_CONSTRAINT)
    """A constraint violation occurred."""
    comptime MISMATCH = Self(SQLITE_MISMATCH)
    """Data type mismatch."""
    comptime MISUSE = Self(SQLITE_MISUSE)
    """Library used incorrectly."""
    comptime NOLFS = Self(SQLITE_NOLFS)
    """Large file support is disabled."""
    comptime AUTH = Self(SQLITE_AUTH)
    """Authorization denied."""
    comptime FORMAT = Self(SQLITE_FORMAT)
    """Not used."""
    comptime RANGE = Self(SQLITE_RANGE)
    """2nd parameter to sqlite3_bind out of range."""
    comptime NOT_A_DB = Self(SQLITE_NOTADB)
    """File opened that is not a database file."""
    comptime NOTICE = Self(SQLITE_NOTICE)
    """Notifications from sqlite3_log()."""
    comptime WARNING = Self(SQLITE_WARNING)
    """The function sqlite3_step() has another row ready."""
    comptime ROW = Self(SQLITE_ROW)
    """The function sqlite3_step() has finished executing."""
    comptime DONE = Self(SQLITE_DONE)
    """A result code indicating that the function sqlite3_step() has finished executing."""
    comptime LOCKED_SHAREDCACHE = Self(SQLITE_LOCKED_SHAREDCACHE)
    """A table in the database is locked (shared cache)."""

    # Extended result codes. SQLite API calls return primary codes, but `Connection.extended_error_code()`
    # reports the extended code of the connection's most recent error. Generated from sqlite3.h.
    comptime ERROR_MISSING_COLLSEQ = Self(SQLITE_ERROR_MISSING_COLLSEQ)
    """`SQLITE_ERROR_MISSING_COLLSEQ` (257)."""
    comptime ERROR_RETRY = Self(SQLITE_ERROR_RETRY)
    """`SQLITE_ERROR_RETRY` (513)."""
    comptime ERROR_SNAPSHOT = Self(SQLITE_ERROR_SNAPSHOT)
    """`SQLITE_ERROR_SNAPSHOT` (769)."""
    comptime ERROR_RESERVESIZE = Self(SQLITE_ERROR_RESERVESIZE)
    """`SQLITE_ERROR_RESERVESIZE` (1025)."""
    comptime ERROR_KEY = Self(SQLITE_ERROR_KEY)
    """`SQLITE_ERROR_KEY` (1281)."""
    comptime ERROR_UNABLE = Self(SQLITE_ERROR_UNABLE)
    """`SQLITE_ERROR_UNABLE` (1537)."""
    comptime IOERR_READ = Self(SQLITE_IOERR_READ)
    """`SQLITE_IOERR_READ` (266)."""
    comptime IOERR_SHORT_READ = Self(SQLITE_IOERR_SHORT_READ)
    """`SQLITE_IOERR_SHORT_READ` (522)."""
    comptime IOERR_WRITE = Self(SQLITE_IOERR_WRITE)
    """`SQLITE_IOERR_WRITE` (778)."""
    comptime IOERR_FSYNC = Self(SQLITE_IOERR_FSYNC)
    """`SQLITE_IOERR_FSYNC` (1034)."""
    comptime IOERR_DIR_FSYNC = Self(SQLITE_IOERR_DIR_FSYNC)
    """`SQLITE_IOERR_DIR_FSYNC` (1290)."""
    comptime IOERR_TRUNCATE = Self(SQLITE_IOERR_TRUNCATE)
    """`SQLITE_IOERR_TRUNCATE` (1546)."""
    comptime IOERR_FSTAT = Self(SQLITE_IOERR_FSTAT)
    """`SQLITE_IOERR_FSTAT` (1802)."""
    comptime IOERR_UNLOCK = Self(SQLITE_IOERR_UNLOCK)
    """`SQLITE_IOERR_UNLOCK` (2058)."""
    comptime IOERR_RDLOCK = Self(SQLITE_IOERR_RDLOCK)
    """`SQLITE_IOERR_RDLOCK` (2314)."""
    comptime IOERR_DELETE = Self(SQLITE_IOERR_DELETE)
    """`SQLITE_IOERR_DELETE` (2570)."""
    comptime IOERR_BLOCKED = Self(SQLITE_IOERR_BLOCKED)
    """`SQLITE_IOERR_BLOCKED` (2826)."""
    comptime IOERR_NOMEM = Self(SQLITE_IOERR_NOMEM)
    """`SQLITE_IOERR_NOMEM` (3082)."""
    comptime IOERR_ACCESS = Self(SQLITE_IOERR_ACCESS)
    """`SQLITE_IOERR_ACCESS` (3338)."""
    comptime IOERR_CHECKRESERVEDLOCK = Self(SQLITE_IOERR_CHECKRESERVEDLOCK)
    """`SQLITE_IOERR_CHECKRESERVEDLOCK` (3594)."""
    comptime IOERR_LOCK = Self(SQLITE_IOERR_LOCK)
    """`SQLITE_IOERR_LOCK` (3850)."""
    comptime IOERR_CLOSE = Self(SQLITE_IOERR_CLOSE)
    """`SQLITE_IOERR_CLOSE` (4106)."""
    comptime IOERR_DIR_CLOSE = Self(SQLITE_IOERR_DIR_CLOSE)
    """`SQLITE_IOERR_DIR_CLOSE` (4362)."""
    comptime IOERR_SHMOPEN = Self(SQLITE_IOERR_SHMOPEN)
    """`SQLITE_IOERR_SHMOPEN` (4618)."""
    comptime IOERR_SHMSIZE = Self(SQLITE_IOERR_SHMSIZE)
    """`SQLITE_IOERR_SHMSIZE` (4874)."""
    comptime IOERR_SHMLOCK = Self(SQLITE_IOERR_SHMLOCK)
    """`SQLITE_IOERR_SHMLOCK` (5130)."""
    comptime IOERR_SHMMAP = Self(SQLITE_IOERR_SHMMAP)
    """`SQLITE_IOERR_SHMMAP` (5386)."""
    comptime IOERR_SEEK = Self(SQLITE_IOERR_SEEK)
    """`SQLITE_IOERR_SEEK` (5642)."""
    comptime IOERR_DELETE_NOENT = Self(SQLITE_IOERR_DELETE_NOENT)
    """`SQLITE_IOERR_DELETE_NOENT` (5898)."""
    comptime IOERR_MMAP = Self(SQLITE_IOERR_MMAP)
    """`SQLITE_IOERR_MMAP` (6154)."""
    comptime IOERR_GETTEMPPATH = Self(SQLITE_IOERR_GETTEMPPATH)
    """`SQLITE_IOERR_GETTEMPPATH` (6410)."""
    comptime IOERR_CONVPATH = Self(SQLITE_IOERR_CONVPATH)
    """`SQLITE_IOERR_CONVPATH` (6666)."""
    comptime IOERR_VNODE = Self(SQLITE_IOERR_VNODE)
    """`SQLITE_IOERR_VNODE` (6922)."""
    comptime IOERR_AUTH = Self(SQLITE_IOERR_AUTH)
    """`SQLITE_IOERR_AUTH` (7178)."""
    comptime IOERR_BEGIN_ATOMIC = Self(SQLITE_IOERR_BEGIN_ATOMIC)
    """`SQLITE_IOERR_BEGIN_ATOMIC` (7434)."""
    comptime IOERR_COMMIT_ATOMIC = Self(SQLITE_IOERR_COMMIT_ATOMIC)
    """`SQLITE_IOERR_COMMIT_ATOMIC` (7690)."""
    comptime IOERR_ROLLBACK_ATOMIC = Self(SQLITE_IOERR_ROLLBACK_ATOMIC)
    """`SQLITE_IOERR_ROLLBACK_ATOMIC` (7946)."""
    comptime IOERR_DATA = Self(SQLITE_IOERR_DATA)
    """`SQLITE_IOERR_DATA` (8202)."""
    comptime IOERR_CORRUPTFS = Self(SQLITE_IOERR_CORRUPTFS)
    """`SQLITE_IOERR_CORRUPTFS` (8458)."""
    comptime IOERR_IN_PAGE = Self(SQLITE_IOERR_IN_PAGE)
    """`SQLITE_IOERR_IN_PAGE` (8714)."""
    comptime IOERR_BADKEY = Self(SQLITE_IOERR_BADKEY)
    """`SQLITE_IOERR_BADKEY` (8970)."""
    comptime IOERR_CODEC = Self(SQLITE_IOERR_CODEC)
    """`SQLITE_IOERR_CODEC` (9226)."""
    comptime LOCKED_VTAB = Self(SQLITE_LOCKED_VTAB)
    """`SQLITE_LOCKED_VTAB` (518)."""
    comptime BUSY_RECOVERY = Self(SQLITE_BUSY_RECOVERY)
    """`SQLITE_BUSY_RECOVERY` (261)."""
    comptime BUSY_SNAPSHOT = Self(SQLITE_BUSY_SNAPSHOT)
    """`SQLITE_BUSY_SNAPSHOT` (517)."""
    comptime BUSY_TIMEOUT = Self(SQLITE_BUSY_TIMEOUT)
    """`SQLITE_BUSY_TIMEOUT` (773)."""
    comptime CANTOPEN_NOTEMPDIR = Self(SQLITE_CANTOPEN_NOTEMPDIR)
    """`SQLITE_CANTOPEN_NOTEMPDIR` (270)."""
    comptime CANTOPEN_ISDIR = Self(SQLITE_CANTOPEN_ISDIR)
    """`SQLITE_CANTOPEN_ISDIR` (526)."""
    comptime CANTOPEN_FULLPATH = Self(SQLITE_CANTOPEN_FULLPATH)
    """`SQLITE_CANTOPEN_FULLPATH` (782)."""
    comptime CANTOPEN_CONVPATH = Self(SQLITE_CANTOPEN_CONVPATH)
    """`SQLITE_CANTOPEN_CONVPATH` (1038)."""
    comptime CANTOPEN_DIRTYWAL = Self(SQLITE_CANTOPEN_DIRTYWAL)
    """`SQLITE_CANTOPEN_DIRTYWAL` (1294)."""
    comptime CANTOPEN_SYMLINK = Self(SQLITE_CANTOPEN_SYMLINK)
    """`SQLITE_CANTOPEN_SYMLINK` (1550)."""
    comptime CORRUPT_VTAB = Self(SQLITE_CORRUPT_VTAB)
    """`SQLITE_CORRUPT_VTAB` (267)."""
    comptime CORRUPT_SEQUENCE = Self(SQLITE_CORRUPT_SEQUENCE)
    """`SQLITE_CORRUPT_SEQUENCE` (523)."""
    comptime CORRUPT_INDEX = Self(SQLITE_CORRUPT_INDEX)
    """`SQLITE_CORRUPT_INDEX` (779)."""
    comptime READONLY_RECOVERY = Self(SQLITE_READONLY_RECOVERY)
    """`SQLITE_READONLY_RECOVERY` (264)."""
    comptime READONLY_CANTLOCK = Self(SQLITE_READONLY_CANTLOCK)
    """`SQLITE_READONLY_CANTLOCK` (520)."""
    comptime READONLY_ROLLBACK = Self(SQLITE_READONLY_ROLLBACK)
    """`SQLITE_READONLY_ROLLBACK` (776)."""
    comptime READONLY_DBMOVED = Self(SQLITE_READONLY_DBMOVED)
    """`SQLITE_READONLY_DBMOVED` (1032)."""
    comptime READONLY_CANTINIT = Self(SQLITE_READONLY_CANTINIT)
    """`SQLITE_READONLY_CANTINIT` (1288)."""
    comptime READONLY_DIRECTORY = Self(SQLITE_READONLY_DIRECTORY)
    """`SQLITE_READONLY_DIRECTORY` (1544)."""
    comptime ABORT_ROLLBACK = Self(SQLITE_ABORT_ROLLBACK)
    """`SQLITE_ABORT_ROLLBACK` (516)."""
    comptime CONSTRAINT_CHECK = Self(SQLITE_CONSTRAINT_CHECK)
    """`SQLITE_CONSTRAINT_CHECK` (275)."""
    comptime CONSTRAINT_COMMITHOOK = Self(SQLITE_CONSTRAINT_COMMITHOOK)
    """`SQLITE_CONSTRAINT_COMMITHOOK` (531)."""
    comptime CONSTRAINT_FOREIGNKEY = Self(SQLITE_CONSTRAINT_FOREIGNKEY)
    """`SQLITE_CONSTRAINT_FOREIGNKEY` (787)."""
    comptime CONSTRAINT_FUNCTION = Self(SQLITE_CONSTRAINT_FUNCTION)
    """`SQLITE_CONSTRAINT_FUNCTION` (1043)."""
    comptime CONSTRAINT_NOTNULL = Self(SQLITE_CONSTRAINT_NOTNULL)
    """`SQLITE_CONSTRAINT_NOTNULL` (1299)."""
    comptime CONSTRAINT_PRIMARYKEY = Self(SQLITE_CONSTRAINT_PRIMARYKEY)
    """`SQLITE_CONSTRAINT_PRIMARYKEY` (1555)."""
    comptime CONSTRAINT_TRIGGER = Self(SQLITE_CONSTRAINT_TRIGGER)
    """`SQLITE_CONSTRAINT_TRIGGER` (1811)."""
    comptime CONSTRAINT_UNIQUE = Self(SQLITE_CONSTRAINT_UNIQUE)
    """`SQLITE_CONSTRAINT_UNIQUE` (2067)."""
    comptime CONSTRAINT_VTAB = Self(SQLITE_CONSTRAINT_VTAB)
    """`SQLITE_CONSTRAINT_VTAB` (2323)."""
    comptime CONSTRAINT_ROWID = Self(SQLITE_CONSTRAINT_ROWID)
    """`SQLITE_CONSTRAINT_ROWID` (2579)."""
    comptime CONSTRAINT_PINNED = Self(SQLITE_CONSTRAINT_PINNED)
    """`SQLITE_CONSTRAINT_PINNED` (2835)."""
    comptime CONSTRAINT_DATATYPE = Self(SQLITE_CONSTRAINT_DATATYPE)
    """`SQLITE_CONSTRAINT_DATATYPE` (3091)."""
    comptime NOTICE_RECOVER_WAL = Self(SQLITE_NOTICE_RECOVER_WAL)
    """`SQLITE_NOTICE_RECOVER_WAL` (283)."""
    comptime NOTICE_RECOVER_ROLLBACK = Self(SQLITE_NOTICE_RECOVER_ROLLBACK)
    """`SQLITE_NOTICE_RECOVER_ROLLBACK` (539)."""
    comptime NOTICE_RBU = Self(SQLITE_NOTICE_RBU)
    """`SQLITE_NOTICE_RBU` (795)."""
    comptime WARNING_AUTOINDEX = Self(SQLITE_WARNING_AUTOINDEX)
    """`SQLITE_WARNING_AUTOINDEX` (284)."""
    comptime AUTH_USER = Self(SQLITE_AUTH_USER)
    """`SQLITE_AUTH_USER` (279)."""
    comptime OK_LOAD_PERMANENTLY = Self(SQLITE_OK_LOAD_PERMANENTLY)
    """`SQLITE_OK_LOAD_PERMANENTLY` (256)."""
    comptime OK_SYMLINK = Self(SQLITE_OK_SYMLINK)
    """`SQLITE_OK_SYMLINK` (512)."""

    @implicit
    def __init__(out self, value: Int32):
        """Initializes a SqliteResult with the given result code value.

        Args:
            value: The SQLite result code value to wrap.
        """
        self.value = value

    def __int__(self) -> Int:
        """Converts the SqliteResult to its underlying integer value.

        Returns:
            The integer value of the SQLite result code.
        """
        return Int(self.value)

    def __eq__(self, other: Int32) -> Bool:
        """Checks if this SqliteResult is equal to a raw integer result code.

        Args:
            other: The raw integer result code to compare against.

        Returns:
            True if the SqliteResult's value is equal to the raw integer result code, False otherwise.
        """
        return self.value == other

    def __ne__(self, other: Int32) -> Bool:
        """Checks if this SqliteResult is not equal to a raw integer result code.

        Args:
            other: The raw integer result code to compare against.

        Returns:
            True if the SqliteResult's value is not equal to the raw integer result code, False otherwise.
        """
        return self.value != other

    def name(self) -> StaticString:
        """Returns the SQLite name of this result code, e.g. `SQLITE_CONSTRAINT_UNIQUE`.

        Covers every primary and extended result code in `sqlite3.h`.

        Returns:
            The code's name, or `SQLITE_UNKNOWN` for a value SQLite does not define.
        """
        if self.value == SQLITE_OK:
            return "SQLITE_OK"
        elif self.value == SQLITE_ERROR:
            return "SQLITE_ERROR"
        elif self.value == SQLITE_INTERNAL:
            return "SQLITE_INTERNAL"
        elif self.value == SQLITE_PERM:
            return "SQLITE_PERM"
        elif self.value == SQLITE_ABORT:
            return "SQLITE_ABORT"
        elif self.value == SQLITE_BUSY:
            return "SQLITE_BUSY"
        elif self.value == SQLITE_LOCKED:
            return "SQLITE_LOCKED"
        elif self.value == SQLITE_NOMEM:
            return "SQLITE_NOMEM"
        elif self.value == SQLITE_READONLY:
            return "SQLITE_READONLY"
        elif self.value == SQLITE_INTERRUPT:
            return "SQLITE_INTERRUPT"
        elif self.value == SQLITE_IOERR:
            return "SQLITE_IOERR"
        elif self.value == SQLITE_CORRUPT:
            return "SQLITE_CORRUPT"
        elif self.value == SQLITE_NOTFOUND:
            return "SQLITE_NOTFOUND"
        elif self.value == SQLITE_FULL:
            return "SQLITE_FULL"
        elif self.value == SQLITE_CANTOPEN:
            return "SQLITE_CANTOPEN"
        elif self.value == SQLITE_PROTOCOL:
            return "SQLITE_PROTOCOL"
        elif self.value == SQLITE_EMPTY:
            return "SQLITE_EMPTY"
        elif self.value == SQLITE_SCHEMA:
            return "SQLITE_SCHEMA"
        elif self.value == SQLITE_TOOBIG:
            return "SQLITE_TOOBIG"
        elif self.value == SQLITE_CONSTRAINT:
            return "SQLITE_CONSTRAINT"
        elif self.value == SQLITE_MISMATCH:
            return "SQLITE_MISMATCH"
        elif self.value == SQLITE_MISUSE:
            return "SQLITE_MISUSE"
        elif self.value == SQLITE_NOLFS:
            return "SQLITE_NOLFS"
        elif self.value == SQLITE_AUTH:
            return "SQLITE_AUTH"
        elif self.value == SQLITE_FORMAT:
            return "SQLITE_FORMAT"
        elif self.value == SQLITE_RANGE:
            return "SQLITE_RANGE"
        elif self.value == SQLITE_NOTADB:
            return "SQLITE_NOTADB"
        elif self.value == SQLITE_NOTICE:
            return "SQLITE_NOTICE"
        elif self.value == SQLITE_WARNING:
            return "SQLITE_WARNING"
        elif self.value == SQLITE_ROW:
            return "SQLITE_ROW"
        elif self.value == SQLITE_DONE:
            return "SQLITE_DONE"
        elif self.value == SQLITE_ERROR_MISSING_COLLSEQ:
            return "SQLITE_ERROR_MISSING_COLLSEQ"
        elif self.value == SQLITE_ERROR_RETRY:
            return "SQLITE_ERROR_RETRY"
        elif self.value == SQLITE_ERROR_SNAPSHOT:
            return "SQLITE_ERROR_SNAPSHOT"
        elif self.value == SQLITE_ERROR_RESERVESIZE:
            return "SQLITE_ERROR_RESERVESIZE"
        elif self.value == SQLITE_ERROR_KEY:
            return "SQLITE_ERROR_KEY"
        elif self.value == SQLITE_ERROR_UNABLE:
            return "SQLITE_ERROR_UNABLE"
        elif self.value == SQLITE_IOERR_READ:
            return "SQLITE_IOERR_READ"
        elif self.value == SQLITE_IOERR_SHORT_READ:
            return "SQLITE_IOERR_SHORT_READ"
        elif self.value == SQLITE_IOERR_WRITE:
            return "SQLITE_IOERR_WRITE"
        elif self.value == SQLITE_IOERR_FSYNC:
            return "SQLITE_IOERR_FSYNC"
        elif self.value == SQLITE_IOERR_DIR_FSYNC:
            return "SQLITE_IOERR_DIR_FSYNC"
        elif self.value == SQLITE_IOERR_TRUNCATE:
            return "SQLITE_IOERR_TRUNCATE"
        elif self.value == SQLITE_IOERR_FSTAT:
            return "SQLITE_IOERR_FSTAT"
        elif self.value == SQLITE_IOERR_UNLOCK:
            return "SQLITE_IOERR_UNLOCK"
        elif self.value == SQLITE_IOERR_RDLOCK:
            return "SQLITE_IOERR_RDLOCK"
        elif self.value == SQLITE_IOERR_DELETE:
            return "SQLITE_IOERR_DELETE"
        elif self.value == SQLITE_IOERR_BLOCKED:
            return "SQLITE_IOERR_BLOCKED"
        elif self.value == SQLITE_IOERR_NOMEM:
            return "SQLITE_IOERR_NOMEM"
        elif self.value == SQLITE_IOERR_ACCESS:
            return "SQLITE_IOERR_ACCESS"
        elif self.value == SQLITE_IOERR_CHECKRESERVEDLOCK:
            return "SQLITE_IOERR_CHECKRESERVEDLOCK"
        elif self.value == SQLITE_IOERR_LOCK:
            return "SQLITE_IOERR_LOCK"
        elif self.value == SQLITE_IOERR_CLOSE:
            return "SQLITE_IOERR_CLOSE"
        elif self.value == SQLITE_IOERR_DIR_CLOSE:
            return "SQLITE_IOERR_DIR_CLOSE"
        elif self.value == SQLITE_IOERR_SHMOPEN:
            return "SQLITE_IOERR_SHMOPEN"
        elif self.value == SQLITE_IOERR_SHMSIZE:
            return "SQLITE_IOERR_SHMSIZE"
        elif self.value == SQLITE_IOERR_SHMLOCK:
            return "SQLITE_IOERR_SHMLOCK"
        elif self.value == SQLITE_IOERR_SHMMAP:
            return "SQLITE_IOERR_SHMMAP"
        elif self.value == SQLITE_IOERR_SEEK:
            return "SQLITE_IOERR_SEEK"
        elif self.value == SQLITE_IOERR_DELETE_NOENT:
            return "SQLITE_IOERR_DELETE_NOENT"
        elif self.value == SQLITE_IOERR_MMAP:
            return "SQLITE_IOERR_MMAP"
        elif self.value == SQLITE_IOERR_GETTEMPPATH:
            return "SQLITE_IOERR_GETTEMPPATH"
        elif self.value == SQLITE_IOERR_CONVPATH:
            return "SQLITE_IOERR_CONVPATH"
        elif self.value == SQLITE_IOERR_VNODE:
            return "SQLITE_IOERR_VNODE"
        elif self.value == SQLITE_IOERR_AUTH:
            return "SQLITE_IOERR_AUTH"
        elif self.value == SQLITE_IOERR_BEGIN_ATOMIC:
            return "SQLITE_IOERR_BEGIN_ATOMIC"
        elif self.value == SQLITE_IOERR_COMMIT_ATOMIC:
            return "SQLITE_IOERR_COMMIT_ATOMIC"
        elif self.value == SQLITE_IOERR_ROLLBACK_ATOMIC:
            return "SQLITE_IOERR_ROLLBACK_ATOMIC"
        elif self.value == SQLITE_IOERR_DATA:
            return "SQLITE_IOERR_DATA"
        elif self.value == SQLITE_IOERR_CORRUPTFS:
            return "SQLITE_IOERR_CORRUPTFS"
        elif self.value == SQLITE_IOERR_IN_PAGE:
            return "SQLITE_IOERR_IN_PAGE"
        elif self.value == SQLITE_IOERR_BADKEY:
            return "SQLITE_IOERR_BADKEY"
        elif self.value == SQLITE_IOERR_CODEC:
            return "SQLITE_IOERR_CODEC"
        elif self.value == SQLITE_LOCKED_SHAREDCACHE:
            return "SQLITE_LOCKED_SHAREDCACHE"
        elif self.value == SQLITE_LOCKED_VTAB:
            return "SQLITE_LOCKED_VTAB"
        elif self.value == SQLITE_BUSY_RECOVERY:
            return "SQLITE_BUSY_RECOVERY"
        elif self.value == SQLITE_BUSY_SNAPSHOT:
            return "SQLITE_BUSY_SNAPSHOT"
        elif self.value == SQLITE_BUSY_TIMEOUT:
            return "SQLITE_BUSY_TIMEOUT"
        elif self.value == SQLITE_CANTOPEN_NOTEMPDIR:
            return "SQLITE_CANTOPEN_NOTEMPDIR"
        elif self.value == SQLITE_CANTOPEN_ISDIR:
            return "SQLITE_CANTOPEN_ISDIR"
        elif self.value == SQLITE_CANTOPEN_FULLPATH:
            return "SQLITE_CANTOPEN_FULLPATH"
        elif self.value == SQLITE_CANTOPEN_CONVPATH:
            return "SQLITE_CANTOPEN_CONVPATH"
        elif self.value == SQLITE_CANTOPEN_DIRTYWAL:
            return "SQLITE_CANTOPEN_DIRTYWAL"
        elif self.value == SQLITE_CANTOPEN_SYMLINK:
            return "SQLITE_CANTOPEN_SYMLINK"
        elif self.value == SQLITE_CORRUPT_VTAB:
            return "SQLITE_CORRUPT_VTAB"
        elif self.value == SQLITE_CORRUPT_SEQUENCE:
            return "SQLITE_CORRUPT_SEQUENCE"
        elif self.value == SQLITE_CORRUPT_INDEX:
            return "SQLITE_CORRUPT_INDEX"
        elif self.value == SQLITE_READONLY_RECOVERY:
            return "SQLITE_READONLY_RECOVERY"
        elif self.value == SQLITE_READONLY_CANTLOCK:
            return "SQLITE_READONLY_CANTLOCK"
        elif self.value == SQLITE_READONLY_ROLLBACK:
            return "SQLITE_READONLY_ROLLBACK"
        elif self.value == SQLITE_READONLY_DBMOVED:
            return "SQLITE_READONLY_DBMOVED"
        elif self.value == SQLITE_READONLY_CANTINIT:
            return "SQLITE_READONLY_CANTINIT"
        elif self.value == SQLITE_READONLY_DIRECTORY:
            return "SQLITE_READONLY_DIRECTORY"
        elif self.value == SQLITE_ABORT_ROLLBACK:
            return "SQLITE_ABORT_ROLLBACK"
        elif self.value == SQLITE_CONSTRAINT_CHECK:
            return "SQLITE_CONSTRAINT_CHECK"
        elif self.value == SQLITE_CONSTRAINT_COMMITHOOK:
            return "SQLITE_CONSTRAINT_COMMITHOOK"
        elif self.value == SQLITE_CONSTRAINT_FOREIGNKEY:
            return "SQLITE_CONSTRAINT_FOREIGNKEY"
        elif self.value == SQLITE_CONSTRAINT_FUNCTION:
            return "SQLITE_CONSTRAINT_FUNCTION"
        elif self.value == SQLITE_CONSTRAINT_NOTNULL:
            return "SQLITE_CONSTRAINT_NOTNULL"
        elif self.value == SQLITE_CONSTRAINT_PRIMARYKEY:
            return "SQLITE_CONSTRAINT_PRIMARYKEY"
        elif self.value == SQLITE_CONSTRAINT_TRIGGER:
            return "SQLITE_CONSTRAINT_TRIGGER"
        elif self.value == SQLITE_CONSTRAINT_UNIQUE:
            return "SQLITE_CONSTRAINT_UNIQUE"
        elif self.value == SQLITE_CONSTRAINT_VTAB:
            return "SQLITE_CONSTRAINT_VTAB"
        elif self.value == SQLITE_CONSTRAINT_ROWID:
            return "SQLITE_CONSTRAINT_ROWID"
        elif self.value == SQLITE_CONSTRAINT_PINNED:
            return "SQLITE_CONSTRAINT_PINNED"
        elif self.value == SQLITE_CONSTRAINT_DATATYPE:
            return "SQLITE_CONSTRAINT_DATATYPE"
        elif self.value == SQLITE_NOTICE_RECOVER_WAL:
            return "SQLITE_NOTICE_RECOVER_WAL"
        elif self.value == SQLITE_NOTICE_RECOVER_ROLLBACK:
            return "SQLITE_NOTICE_RECOVER_ROLLBACK"
        elif self.value == SQLITE_NOTICE_RBU:
            return "SQLITE_NOTICE_RBU"
        elif self.value == SQLITE_WARNING_AUTOINDEX:
            return "SQLITE_WARNING_AUTOINDEX"
        elif self.value == SQLITE_AUTH_USER:
            return "SQLITE_AUTH_USER"
        elif self.value == SQLITE_OK_LOAD_PERMANENTLY:
            return "SQLITE_OK_LOAD_PERMANENTLY"
        elif self.value == SQLITE_OK_SYMLINK:
            return "SQLITE_OK_SYMLINK"
        return "SQLITE_UNKNOWN"

    def primary(self) -> Self:
        """Returns the primary result code, i.e. the low 8 bits of an extended result code.

        For example, `SQLITE_CONSTRAINT_UNIQUE` (2067) has the primary code `SQLITE_CONSTRAINT` (19).

        Returns:
            The primary result code.
        """
        return Self(self.value & 0xFF)

    def write_repr_to(self) -> String:
        """Returns a string representation of the SqliteResult, including its integer value.

        Returns:
            A string representation of the SqliteResult.
        """
        return String(t"SqliteResult({self.value})")

    def write_to(self, mut writer: Some[Writer]):
        """Writes the result code's name, value and SQLite's English description of it.

        For example, `[SQLITE_CONSTRAINT_UNIQUE (2067)] constraint failed`. The description
        comes from `sqlite3_errstr()`, which describes an extended code by its primary code.

        Args:
            writer: The writer to write to.
        """
        writer.write("[", self.name(), " (", self.value, ")] ")
        var description = sqlite3.sqlite3_errstr(self.value)
        if description:
            writer.write(_c_char_ptr_to_string_span(description.value()))
        else:
            writer.write("unknown error")
