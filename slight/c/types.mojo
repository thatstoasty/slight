"""Opaque pointer and callback typedefs matching SQLite3's C types."""
from std.ffi import c_char, c_int, c_uchar, c_uint
from std.memory import OpaquePointer
from std.utils import StaticTuple


comptime ImmExternalPointer[type: AnyType] = ImmPointer[
    type, origin=ImmUntrackedOrigin, address_space=AddressSpace.GENERIC, ...
]
"""Immable External Pointer. This points to data owned by SQLite and should not be modified by Mojo code.

Parameters:
    type: The type of the data the pointer points to.
"""
comptime MutExternalPointer[type: AnyType] = MutPointer[
    type, origin=MutUntrackedOrigin, address_space=AddressSpace.GENERIC, ...
]
"""Mutable External Pointer. This points to data owned by SQLite and may be modified by Mojo code.

Parameters:
    type: The type of the data the pointer points to.
"""
comptime ImmExternalSpan[type: AnyType] = Span[type, origin=ImmUntrackedOrigin, ...]
"""Immable External Span. This points to data owned by SQLite and should not be modified by Mojo code.

Parameters:
    type: The type of the data the span points to.
"""
comptime MutExternalSpan[type: AnyType] = Span[type, origin=MutUntrackedOrigin, ...]
"""Mutable External Span. This points to data owned by SQLite and may be modified by Mojo code.

Parameters:
    type: The type of the data the span points to.
"""
comptime ImmExternalStringSlice = StringSpan[origin=ImmUntrackedOrigin]
"""Immable External StringSpan. This points to data owned by SQLite and should not be modified by Mojo code."""
comptime MutExternalStringSlice = StringSpan[origin=MutUntrackedOrigin]
"""Mutable External StringSpan. This points to data owned by SQLite and may be modified by Mojo code."""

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
comptime SQLITE_ERROR_RETRY: c_int = 513
comptime SQLITE_ERROR_SNAPSHOT: c_int = 769
comptime SQLITE_IOERR_READ: c_int = 266
comptime SQLITE_IOERR_SHORT_READ: c_int = 522
comptime SQLITE_IOERR_WRITE: c_int = 778
comptime SQLITE_IOERR_FSYNC: c_int = 1034
comptime SQLITE_IOERR_DIR_FSYNC: c_int = 1290
comptime SQLITE_IOERR_TRUNCATE: c_int = 1546
comptime SQLITE_IOERR_FSTAT: c_int = 1802
comptime SQLITE_IOERR_UNLOCK: c_int = 2058
comptime SQLITE_IOERR_RDLOCK: c_int = 2314
comptime SQLITE_IOERR_DELETE: c_int = 2570
comptime SQLITE_IOERR_BLOCKED: c_int = 2826
comptime SQLITE_IOERR_NOMEM: c_int = 3082
comptime SQLITE_IOERR_ACCESS: c_int = 3338
comptime SQLITE_IOERR_CHECKRESERVEDLOCK: c_int = 3594
comptime SQLITE_IOERR_LOCK: c_int = 3850
comptime SQLITE_IOERR_CLOSE: c_int = 4106
comptime SQLITE_IOERR_DIR_CLOSE: c_int = 4362
comptime SQLITE_IOERR_SHMOPEN: c_int = 4618
comptime SQLITE_IOERR_SHMSIZE: c_int = 4874
comptime SQLITE_IOERR_SHMLOCK: c_int = 5130
comptime SQLITE_IOERR_SHMMAP: c_int = 5386
comptime SQLITE_IOERR_SEEK: c_int = 5642
comptime SQLITE_IOERR_DELETE_NOENT: c_int = 5898
comptime SQLITE_IOERR_MMAP: c_int = 6154
comptime SQLITE_IOERR_GETTEMPPATH: c_int = 6410
comptime SQLITE_IOERR_CONVPATH: c_int = 6666
comptime SQLITE_IOERR_VNODE: c_int = 6922
comptime SQLITE_IOERR_AUTH: c_int = 7178
comptime SQLITE_IOERR_BEGIN_ATOMIC: c_int = 7434
comptime SQLITE_IOERR_COMMIT_ATOMIC: c_int = 7690
comptime SQLITE_IOERR_ROLLBACK_ATOMIC: c_int = 7946
comptime SQLITE_IOERR_DATA: c_int = 8202
comptime SQLITE_IOERR_CORRUPTFS: c_int = 8458
comptime SQLITE_IOERR_IN_PAGE: c_int = 8714
comptime SQLITE_LOCKED_SHAREDCACHE: c_int = 262
"""SQLITE Extended Result Code: SQLITE_LOCKED with shared cache."""
comptime SQLITE_LOCKED_VTAB: c_int = 518
comptime SQLITE_BUSY_RECOVERY: c_int = 261
comptime SQLITE_BUSY_SNAPSHOT: c_int = 517
comptime SQLITE_BUSY_TIMEOUT: c_int = 773
comptime SQLITE_CANTOPEN_NOTEMPDIR: c_int = 270
comptime SQLITE_CANTOPEN_ISDIR: c_int = 526
comptime SQLITE_CANTOPEN_FULLPATH: c_int = 782
comptime SQLITE_CANTOPEN_CONVPATH: c_int = 1038
comptime SQLITE_CANTOPEN_DIRTYWAL: c_int = 1294
comptime SQLITE_CANTOPEN_SYMLINK: c_int = 1550
comptime SQLITE_CORRUPT_VTAB: c_int = 267
comptime SQLITE_CORRUPT_SEQUENCE: c_int = 523
comptime SQLITE_CORRUPT_INDEX: c_int = 779
comptime SQLITE_READONLY_RECOVERY: c_int = 264
comptime SQLITE_READONLY_CANTLOCK: c_int = 520
comptime SQLITE_READONLY_ROLLBACK: c_int = 776
comptime SQLITE_READONLY_DBMOVED: c_int = 1032
comptime SQLITE_READONLY_CANTINIT: c_int = 1288
comptime SQLITE_READONLY_DIRECTORY: c_int = 1544
comptime SQLITE_ABORT_ROLLBACK: c_int = 516
comptime SQLITE_CONSTRAINT_CHECK: c_int = 275
comptime SQLITE_CONSTRAINT_COMMITHOOK: c_int = 531
comptime SQLITE_CONSTRAINT_FOREIGNKEY: c_int = 787
comptime SQLITE_CONSTRAINT_FUNCTION: c_int = 1043
comptime SQLITE_CONSTRAINT_NOTNULL: c_int = 1299
comptime SQLITE_CONSTRAINT_PRIMARYKEY: c_int = 1555
comptime SQLITE_CONSTRAINT_TRIGGER: c_int = 1811
comptime SQLITE_CONSTRAINT_UNIQUE: c_int = 2067
comptime SQLITE_CONSTRAINT_VTAB: c_int = 2323
comptime SQLITE_CONSTRAINT_ROWID: c_int = 2579
comptime SQLITE_CONSTRAINT_PINNED: c_int = 2835
comptime SQLITE_CONSTRAINT_DATATYPE: c_int = 3091
comptime SQLITE_NOTICE_RECOVER_WAL: c_int = 283
comptime SQLITE_NOTICE_RECOVER_ROLLBACK: c_int = 539
comptime SQLITE_NOTICE_RBU: c_int = 795
comptime SQLITE_WARNING_AUTOINDEX: c_int = 284
comptime SQLITE_AUTH_USER: c_int = 279
comptime SQLITE_OK_LOAD_PERMANENTLY: c_int = 256
comptime SQLITE_OK_SYMLINK: c_int = 512
comptime SQLITE_OPEN_READONLY: c_int = 0x00000001  # Ok for sqlite3_open_v2()
"""SQLITE Open Flag: Read Only."""
comptime SQLITE_OPEN_READWRITE: c_int = 0x00000002  # Ok for sqlite3_open_v2()
"""SQLITE Open Flag: Read Write."""
comptime SQLITE_OPEN_CREATE: c_int = 0x00000004  # Ok for sqlite3_open_v2()
"""SQLITE Open Flag: Create (if the database file does not exist)."""
comptime SQLITE_OPEN_DELETEONCLOSE: c_int = 0x00000008  # VFS only
"""SQLITE Open Flag: Delete the database file when the connection is closed."""
comptime SQLITE_OPEN_EXCLUSIVE: c_int = 0x00000010  # VFS only
"""SQLITE Open Flag: Fail if the database file already exists."""
comptime SQLITE_OPEN_AUTOPROXY: c_int = 0x00000020  # VFS only
"""SQLITE Open Flag: Automatically use a proxy if the file is not accessible."""
comptime SQLITE_OPEN_URI: c_int = 0x00000040  # Ok for sqlite3_open_v2()
"""SQLITE Open Flag: Interpret the filename as a URI with query parameters."""
comptime SQLITE_OPEN_MEMORY: c_int = 0x00000080  # Ok for sqlite3_open_v2()
"""SQLITE Open Flag: Open an in-memory database."""
comptime SQLITE_OPEN_MAIN_DB: c_int = 0x00000100  # VFS only
"""SQLITE Open Flag: Open the main database file."""
comptime SQLITE_OPEN_TEMP_DB: c_int = 0x00000200  # VFS only
"""SQLITE Open Flag: Open the temporary database file."""
comptime SQLITE_OPEN_TRANSIENT_DB: c_int = 0x00000400  # VFS only
"""SQLITE Open Flag: Open a transient database that is automatically deleted when the connection is closed."""
comptime SQLITE_OPEN_MAIN_JOURNAL: c_int = 0x00000800  # VFS only
"""SQLITE Open Flag: Open the main journal file."""
comptime SQLITE_OPEN_TEMP_JOURNAL: c_int = 0x00001000  # VFS only
"""SQLITE Open Flag: Open the temporary journal file."""
comptime SQLITE_OPEN_SUBJOURNAL: c_int = 0x00002000  # VFS only
"""SQLITE Open Flag: Open the sub-journal file."""
comptime SQLITE_OPEN_SUPER_JOURNAL: c_int = 0x00004000  # VFS only
"""SQLITE Open Flag: Open the super-journal file."""
comptime SQLITE_OPEN_NOMUTEX: c_int = 0x00008000  # Ok for sqlite3_open_v2()
"""SQLITE Open Flag: Do not use mutexes. The connection will be single-threaded."""
comptime SQLITE_OPEN_FULLMUTEX: c_int = 0x00010000  # Ok for sqlite3_open_v2()
"""SQLITE Open Flag: Use mutexes for serialized threading mode."""
comptime SQLITE_OPEN_SHAREDCACHE: c_int = 0x00020000  # Ok for sqlite3_open_v2()
"""SQLITE Open Flag: Enable shared cache mode for the connection."""
comptime SQLITE_OPEN_PRIVATECACHE: c_int = 0x00040000  # Ok for sqlite3_open_v2()
"""SQLITE Open Flag: Disable shared cache mode for the connection."""
comptime SQLITE_OPEN_WAL: c_int = 0x00080000  # VFS only
"""SQLITE Open Flag: Open the database in WAL mode."""
comptime SQLITE_OPEN_NOFOLLOW: c_int = 0x01000000  # Ok for sqlite3_open_v2()
"""SQLITE Open Flag: Do not follow symbolic links when opening the database file."""
comptime SQLITE_OPEN_EXRESCODE: c_int = 0x02000000  # Extended result codes
"""SQLITE Open Flag: Return extended error codes from sqlite3_open_v2()."""
comptime SQLITE_OPEN_MASTER_JOURNAL: c_int = 16384
comptime SQLITE_IOCAP_ATOMIC: c_int = 1
comptime SQLITE_IOCAP_ATOMIC512: c_int = 2
comptime SQLITE_IOCAP_ATOMIC1K: c_int = 4
comptime SQLITE_IOCAP_ATOMIC2K: c_int = 8
comptime SQLITE_IOCAP_ATOMIC4K: c_int = 16
comptime SQLITE_IOCAP_ATOMIC8K: c_int = 32
comptime SQLITE_IOCAP_ATOMIC16K: c_int = 64
comptime SQLITE_IOCAP_ATOMIC32K: c_int = 128
comptime SQLITE_IOCAP_ATOMIC64K: c_int = 256
comptime SQLITE_IOCAP_SAFE_APPEND: c_int = 512
comptime SQLITE_IOCAP_SEQUENTIAL: c_int = 1024
comptime SQLITE_IOCAP_UNDELETABLE_WHEN_OPEN: c_int = 2048
comptime SQLITE_IOCAP_POWERSAFE_OVERWRITE: c_int = 4096
comptime SQLITE_IOCAP_IMMUTABLE: c_int = 8192
comptime SQLITE_IOCAP_BATCH_ATOMIC: c_int = 16384
comptime SQLITE_LOCK_NONE: c_int = 0
comptime SQLITE_LOCK_SHARED: c_int = 1
comptime SQLITE_LOCK_RESERVED: c_int = 2
comptime SQLITE_LOCK_PENDING: c_int = 3
comptime SQLITE_LOCK_EXCLUSIVE: c_int = 4
comptime SQLITE_SYNC_NORMAL: c_int = 2
comptime SQLITE_SYNC_FULL: c_int = 3
comptime SQLITE_SYNC_DATAONLY: c_int = 16
comptime SQLITE_FCNTL_LOCKSTATE: c_int = 1
comptime SQLITE_FCNTL_GET_LOCKPROXYFILE: c_int = 2
comptime SQLITE_FCNTL_SET_LOCKPROXYFILE: c_int = 3
comptime SQLITE_FCNTL_LAST_ERRNO: c_int = 4
comptime SQLITE_FCNTL_SIZE_HINT: c_int = 5
comptime SQLITE_FCNTL_CHUNK_SIZE: c_int = 6
comptime SQLITE_FCNTL_FILE_POINTER: c_int = 7
comptime SQLITE_FCNTL_SYNC_OMITTED: c_int = 8
comptime SQLITE_FCNTL_WIN32_AV_RETRY: c_int = 9
comptime SQLITE_FCNTL_PERSIST_WAL: c_int = 10
comptime SQLITE_FCNTL_OVERWRITE: c_int = 11
comptime SQLITE_FCNTL_VFSNAME: c_int = 12
comptime SQLITE_FCNTL_POWERSAFE_OVERWRITE: c_int = 13
comptime SQLITE_FCNTL_PRAGMA: c_int = 14
comptime SQLITE_FCNTL_BUSYHANDLER: c_int = 15
comptime SQLITE_FCNTL_TEMPFILENAME: c_int = 16
comptime SQLITE_FCNTL_MMAP_SIZE: c_int = 18
comptime SQLITE_FCNTL_TRACE: c_int = 19
comptime SQLITE_FCNTL_HAS_MOVED: c_int = 20
comptime SQLITE_FCNTL_SYNC: c_int = 21
comptime SQLITE_FCNTL_COMMIT_PHASETWO: c_int = 22
comptime SQLITE_FCNTL_WIN32_SET_HANDLE: c_int = 23
comptime SQLITE_FCNTL_WAL_BLOCK: c_int = 24
comptime SQLITE_FCNTL_ZIPVFS: c_int = 25
comptime SQLITE_FCNTL_RBU: c_int = 26
comptime SQLITE_FCNTL_VFS_POINTER: c_int = 27
comptime SQLITE_FCNTL_JOURNAL_POINTER: c_int = 28
comptime SQLITE_FCNTL_WIN32_GET_HANDLE: c_int = 29
comptime SQLITE_FCNTL_PDB: c_int = 30
comptime SQLITE_FCNTL_BEGIN_ATOMIC_WRITE: c_int = 31
comptime SQLITE_FCNTL_COMMIT_ATOMIC_WRITE: c_int = 32
comptime SQLITE_FCNTL_ROLLBACK_ATOMIC_WRITE: c_int = 33
comptime SQLITE_FCNTL_LOCK_TIMEOUT: c_int = 34
comptime SQLITE_FCNTL_DATA_VERSION: c_int = 35
comptime SQLITE_FCNTL_SIZE_LIMIT: c_int = 36
comptime SQLITE_FCNTL_CKPT_DONE: c_int = 37
comptime SQLITE_FCNTL_RESERVE_BYTES: c_int = 38
comptime SQLITE_FCNTL_CKPT_START: c_int = 39
comptime SQLITE_FCNTL_EXTERNAL_READER: c_int = 40
comptime SQLITE_FCNTL_CKSM_FILE: c_int = 41
comptime SQLITE_FCNTL_RESET_CACHE: c_int = 42
comptime SQLITE_GET_LOCKPROXYFILE: c_int = 2
comptime SQLITE_SET_LOCKPROXYFILE: c_int = 3
comptime SQLITE_LAST_ERRNO: c_int = 4
comptime SQLITE_ACCESS_EXISTS: c_int = 0
comptime SQLITE_ACCESS_READWRITE: c_int = 1
comptime SQLITE_ACCESS_READ: c_int = 2
comptime SQLITE_SHM_UNLOCK: c_int = 1
comptime SQLITE_SHM_LOCK: c_int = 2
comptime SQLITE_SHM_SHARED: c_int = 4
comptime SQLITE_SHM_EXCLUSIVE: c_int = 8
comptime SQLITE_SHM_NLOCK: c_int = 8
comptime SQLITE_CONFIG_SINGLETHREAD: c_int = 1
comptime SQLITE_CONFIG_MULTITHREAD: c_int = 2
comptime SQLITE_CONFIG_SERIALIZED: c_int = 3
comptime SQLITE_CONFIG_MALLOC: c_int = 4
comptime SQLITE_CONFIG_GETMALLOC: c_int = 5
comptime SQLITE_CONFIG_SCRATCH: c_int = 6
comptime SQLITE_CONFIG_PAGECACHE: c_int = 7
comptime SQLITE_CONFIG_HEAP: c_int = 8
comptime SQLITE_CONFIG_MEMSTATUS: c_int = 9
comptime SQLITE_CONFIG_MUTEX: c_int = 10
comptime SQLITE_CONFIG_GETMUTEX: c_int = 11
comptime SQLITE_CONFIG_LOOKASIDE: c_int = 13
comptime SQLITE_CONFIG_PCACHE: c_int = 14
comptime SQLITE_CONFIG_GETPCACHE: c_int = 15
comptime SQLITE_CONFIG_LOG: c_int = 16
comptime SQLITE_CONFIG_URI: c_int = 17
comptime SQLITE_CONFIG_PCACHE2: c_int = 18
comptime SQLITE_CONFIG_GETPCACHE2: c_int = 19
comptime SQLITE_CONFIG_COVERING_INDEX_SCAN: c_int = 20
comptime SQLITE_CONFIG_SQLLOG: c_int = 21
comptime SQLITE_CONFIG_MMAP_SIZE: c_int = 22
comptime SQLITE_CONFIG_WIN32_HEAPSIZE: c_int = 23
comptime SQLITE_CONFIG_PCACHE_HDRSZ: c_int = 24
comptime SQLITE_CONFIG_PMASZ: c_int = 25
comptime SQLITE_CONFIG_STMTJRNL_SPILL: c_int = 26
comptime SQLITE_CONFIG_SMALL_MALLOC: c_int = 27
comptime SQLITE_CONFIG_SORTERREF_SIZE: c_int = 28
comptime SQLITE_CONFIG_MEMDB_MAXSIZE: c_int = 29
comptime SQLITE_CONFIG_ROWID_IN_VIEW: c_int = 30
comptime SQLITE_DBCONFIG_MAINDBNAME: c_int = 1000
comptime SQLITE_DBCONFIG_LOOKASIDE: c_int = 1001
comptime SQLITE_DBCONFIG_ENABLE_FKEY: c_int = 1002
comptime SQLITE_DBCONFIG_ENABLE_TRIGGER: c_int = 1003
comptime SQLITE_DBCONFIG_ENABLE_FTS3_TOKENIZER: c_int = 1004
comptime SQLITE_DBCONFIG_ENABLE_LOAD_EXTENSION: c_int = 1005
comptime SQLITE_DBCONFIG_NO_CKPT_ON_CLOSE: c_int = 1006
comptime SQLITE_DBCONFIG_ENABLE_QPSG: c_int = 1007
comptime SQLITE_DBCONFIG_TRIGGER_EQP: c_int = 1008
comptime SQLITE_DBCONFIG_RESET_DATABASE: c_int = 1009
comptime SQLITE_DBCONFIG_DEFENSIVE: c_int = 1010
comptime SQLITE_DBCONFIG_WRITABLE_SCHEMA: c_int = 1011
comptime SQLITE_DBCONFIG_LEGACY_ALTER_TABLE: c_int = 1012
comptime SQLITE_DBCONFIG_DQS_DML: c_int = 1013
comptime SQLITE_DBCONFIG_DQS_DDL: c_int = 1014
comptime SQLITE_DBCONFIG_ENABLE_VIEW: c_int = 1015
comptime SQLITE_DBCONFIG_LEGACY_FILE_FORMAT: c_int = 1016
comptime SQLITE_DBCONFIG_TRUSTED_SCHEMA: c_int = 1017
comptime SQLITE_DBCONFIG_STMT_SCANSTATUS: c_int = 1018
comptime SQLITE_DBCONFIG_REVERSE_SCANORDER: c_int = 1019
comptime SQLITE_DBCONFIG_MAX: c_int = 1019
comptime SQLITE_DENY: c_int = 1
comptime SQLITE_IGNORE: c_int = 2
comptime SQLITE_CREATE_INDEX: c_int = 1
comptime SQLITE_CREATE_TABLE: c_int = 2
comptime SQLITE_CREATE_TEMP_INDEX: c_int = 3
comptime SQLITE_CREATE_TEMP_TABLE: c_int = 4
comptime SQLITE_CREATE_TEMP_TRIGGER: c_int = 5
comptime SQLITE_CREATE_TEMP_VIEW: c_int = 6
comptime SQLITE_CREATE_TRIGGER: c_int = 7
comptime SQLITE_CREATE_VIEW: c_int = 8
comptime SQLITE_DELETE: c_int = 9
comptime SQLITE_DROP_INDEX: c_int = 10
comptime SQLITE_DROP_TABLE: c_int = 11
comptime SQLITE_DROP_TEMP_INDEX: c_int = 12
comptime SQLITE_DROP_TEMP_TABLE: c_int = 13
comptime SQLITE_DROP_TEMP_TRIGGER: c_int = 14
comptime SQLITE_DROP_TEMP_VIEW: c_int = 15
comptime SQLITE_DROP_TRIGGER: c_int = 16
comptime SQLITE_DROP_VIEW: c_int = 17
comptime SQLITE_INSERT: c_int = 18
comptime SQLITE_PRAGMA: c_int = 19
comptime SQLITE_READ: c_int = 20
comptime SQLITE_SELECT: c_int = 21
comptime SQLITE_TRANSACTION: c_int = 22
comptime SQLITE_UPDATE: c_int = 23
comptime SQLITE_ATTACH: c_int = 24
comptime SQLITE_DETACH: c_int = 25
comptime SQLITE_ALTER_TABLE: c_int = 26
comptime SQLITE_REINDEX: c_int = 27
comptime SQLITE_ANALYZE: c_int = 28
comptime SQLITE_CREATE_VTABLE: c_int = 29
comptime SQLITE_DROP_VTABLE: c_int = 30
comptime SQLITE_FUNCTION: c_int = 31
comptime SQLITE_SAVEPOINT: c_int = 32
comptime SQLITE_COPY: c_int = 0
comptime SQLITE_RECURSIVE: c_int = 33
comptime SQLITE_TRACE_STMT: c_uint = 1
comptime SQLITE_TRACE_PROFILE: c_uint = 2
comptime SQLITE_TRACE_ROW: c_uint = 4
comptime SQLITE_TRACE_CLOSE: c_uint = 8
comptime SQLITE_LIMIT_LENGTH: c_int = 0
comptime SQLITE_LIMIT_SQL_LENGTH: c_int = 1
comptime SQLITE_LIMIT_COLUMN: c_int = 2
comptime SQLITE_LIMIT_EXPR_DEPTH: c_int = 3
comptime SQLITE_LIMIT_COMPOUND_SELECT: c_int = 4
comptime SQLITE_LIMIT_VDBE_OP: c_int = 5
comptime SQLITE_LIMIT_FUNCTION_ARG: c_int = 6
comptime SQLITE_LIMIT_ATTACHED: c_int = 7
comptime SQLITE_LIMIT_LIKE_PATTERN_LENGTH: c_int = 8
comptime SQLITE_LIMIT_VARIABLE_NUMBER: c_int = 9
comptime SQLITE_LIMIT_TRIGGER_DEPTH: c_int = 10
comptime SQLITE_LIMIT_WORKER_THREADS: c_int = 11
comptime SQLITE_PREPARE_PERSISTENT: c_uint = 1
comptime SQLITE_PREPARE_NORMALIZE: c_uint = 2
comptime SQLITE_PREPARE_NO_VTAB: c_uint = 4
comptime SQLITE_INTEGER: c_int = 1
comptime SQLITE_FLOAT: c_int = 2
comptime SQLITE_BLOB: c_int = 4
comptime SQLITE_NULL: c_int = 5
comptime SQLITE_TEXT: c_int = 3
comptime SQLITE3_TEXT: c_int = 3
comptime SQLITE_UTF8: c_int = 1
comptime SQLITE_UTF16LE: c_int = 2
comptime SQLITE_UTF16BE: c_int = 3
comptime SQLITE_UTF16: c_int = 4
comptime SQLITE_ANY: c_int = 5
comptime SQLITE_UTF16_ALIGNED: c_int = 8
comptime SQLITE_DETERMINISTIC: c_int = 2048
comptime SQLITE_DIRECTONLY: c_int = 524288
comptime SQLITE_SUBTYPE: c_int = 1048576
comptime SQLITE_INNOCUOUS: c_int = 2097152
comptime SQLITE_RESULT_SUBTYPE: c_int = 16777216
comptime SQLITE_WIN32_DATA_DIRECTORY_TYPE: c_int = 1
comptime SQLITE_WIN32_TEMP_DIRECTORY_TYPE: c_int = 2
comptime SQLITE_TXN_NONE: c_int = 0
comptime SQLITE_TXN_READ: c_int = 1
comptime SQLITE_TXN_WRITE: c_int = 2
comptime SQLITE_INDEX_SCAN_UNIQUE: c_int = 1
comptime SQLITE_INDEX_CONSTRAINT_EQ: c_int = 2
comptime SQLITE_INDEX_CONSTRAINT_GT: c_int = 4
comptime SQLITE_INDEX_CONSTRAINT_LE: c_int = 8
comptime SQLITE_INDEX_CONSTRAINT_LT: c_int = 16
comptime SQLITE_INDEX_CONSTRAINT_GE: c_int = 32
comptime SQLITE_INDEX_CONSTRAINT_MATCH: c_int = 64
comptime SQLITE_INDEX_CONSTRAINT_LIKE: c_int = 65
comptime SQLITE_INDEX_CONSTRAINT_GLOB: c_int = 66
comptime SQLITE_INDEX_CONSTRAINT_REGEXP: c_int = 67
comptime SQLITE_INDEX_CONSTRAINT_NE: c_int = 68
comptime SQLITE_INDEX_CONSTRAINT_ISNOT: c_int = 69
comptime SQLITE_INDEX_CONSTRAINT_ISNOTNULL: c_int = 70
comptime SQLITE_INDEX_CONSTRAINT_ISNULL: c_int = 71
comptime SQLITE_INDEX_CONSTRAINT_IS: c_int = 72
comptime SQLITE_INDEX_CONSTRAINT_LIMIT: c_int = 73
comptime SQLITE_INDEX_CONSTRAINT_OFFSET: c_int = 74
comptime SQLITE_INDEX_CONSTRAINT_FUNCTION: c_int = 150
comptime SQLITE_MUTEX_FAST: c_int = 0
comptime SQLITE_MUTEX_RECURSIVE: c_int = 1
comptime SQLITE_MUTEX_STATIC_MAIN: c_int = 2
comptime SQLITE_MUTEX_STATIC_MEM: c_int = 3
comptime SQLITE_MUTEX_STATIC_MEM2: c_int = 4
comptime SQLITE_MUTEX_STATIC_OPEN: c_int = 4
comptime SQLITE_MUTEX_STATIC_PRNG: c_int = 5
comptime SQLITE_MUTEX_STATIC_LRU: c_int = 6
comptime SQLITE_MUTEX_STATIC_LRU2: c_int = 7
comptime SQLITE_MUTEX_STATIC_PMEM: c_int = 7
comptime SQLITE_MUTEX_STATIC_APP1: c_int = 8
comptime SQLITE_MUTEX_STATIC_APP2: c_int = 9
comptime SQLITE_MUTEX_STATIC_APP3: c_int = 10
comptime SQLITE_MUTEX_STATIC_VFS1: c_int = 11
comptime SQLITE_MUTEX_STATIC_VFS2: c_int = 12
comptime SQLITE_MUTEX_STATIC_VFS3: c_int = 13
comptime SQLITE_MUTEX_STATIC_MASTER: c_int = 2
comptime SQLITE_TESTCTRL_FIRST: c_int = 5
comptime SQLITE_TESTCTRL_PRNG_SAVE: c_int = 5
comptime SQLITE_TESTCTRL_PRNG_RESTORE: c_int = 6
comptime SQLITE_TESTCTRL_PRNG_RESET: c_int = 7
comptime SQLITE_TESTCTRL_FK_NO_ACTION: c_int = 7
comptime SQLITE_TESTCTRL_BITVEC_TEST: c_int = 8
comptime SQLITE_TESTCTRL_FAULT_INSTALL: c_int = 9
comptime SQLITE_TESTCTRL_BENIGN_MALLOC_HOOKS: c_int = 10
comptime SQLITE_TESTCTRL_PENDING_BYTE: c_int = 11
comptime SQLITE_TESTCTRL_ASSERT: c_int = 12
comptime SQLITE_TESTCTRL_ALWAYS: c_int = 13
comptime SQLITE_TESTCTRL_RESERVE: c_int = 14
comptime SQLITE_TESTCTRL_JSON_SELFCHECK: c_int = 14
comptime SQLITE_TESTCTRL_OPTIMIZATIONS: c_int = 15
comptime SQLITE_TESTCTRL_ISKEYWORD: c_int = 16
comptime SQLITE_TESTCTRL_SCRATCHMALLOC: c_int = 17
comptime SQLITE_TESTCTRL_INTERNAL_FUNCTIONS: c_int = 17
comptime SQLITE_TESTCTRL_LOCALTIME_FAULT: c_int = 18
comptime SQLITE_TESTCTRL_EXPLAIN_STMT: c_int = 19
comptime SQLITE_TESTCTRL_ONCE_RESET_THRESHOLD: c_int = 19
comptime SQLITE_TESTCTRL_NEVER_CORRUPT: c_int = 20
comptime SQLITE_TESTCTRL_VDBE_COVERAGE: c_int = 21
comptime SQLITE_TESTCTRL_BYTEORDER: c_int = 22
comptime SQLITE_TESTCTRL_ISINIT: c_int = 23
comptime SQLITE_TESTCTRL_SORTER_MMAP: c_int = 24
comptime SQLITE_TESTCTRL_IMPOSTER: c_int = 25
comptime SQLITE_TESTCTRL_PARSER_COVERAGE: c_int = 26
comptime SQLITE_TESTCTRL_RESULT_INTREAL: c_int = 27
comptime SQLITE_TESTCTRL_PRNG_SEED: c_int = 28
comptime SQLITE_TESTCTRL_EXTRA_SCHEMA_CHECKS: c_int = 29
comptime SQLITE_TESTCTRL_SEEK_COUNT: c_int = 30
comptime SQLITE_TESTCTRL_TRACEFLAGS: c_int = 31
comptime SQLITE_TESTCTRL_TUNE: c_int = 32
comptime SQLITE_TESTCTRL_LOGEST: c_int = 33
comptime SQLITE_TESTCTRL_USELONGDOUBLE: c_int = 34
comptime SQLITE_TESTCTRL_LAST: c_int = 34
comptime SQLITE_STATUS_MEMORY_USED: c_int = 0
comptime SQLITE_STATUS_PAGECACHE_USED: c_int = 1
comptime SQLITE_STATUS_PAGECACHE_OVERFLOW: c_int = 2
comptime SQLITE_STATUS_SCRATCH_USED: c_int = 3
comptime SQLITE_STATUS_SCRATCH_OVERFLOW: c_int = 4
comptime SQLITE_STATUS_MALLOC_SIZE: c_int = 5
comptime SQLITE_STATUS_PARSER_STACK: c_int = 6
comptime SQLITE_STATUS_PAGECACHE_SIZE: c_int = 7
comptime SQLITE_STATUS_SCRATCH_SIZE: c_int = 8
comptime SQLITE_STATUS_MALLOC_COUNT: c_int = 9
comptime SQLITE_DBSTATUS_LOOKASIDE_USED: c_int = 0
comptime SQLITE_DBSTATUS_CACHE_USED: c_int = 1
comptime SQLITE_DBSTATUS_SCHEMA_USED: c_int = 2
comptime SQLITE_DBSTATUS_STMT_USED: c_int = 3
comptime SQLITE_DBSTATUS_LOOKASIDE_HIT: c_int = 4
comptime SQLITE_DBSTATUS_LOOKASIDE_MISS_SIZE: c_int = 5
comptime SQLITE_DBSTATUS_LOOKASIDE_MISS_FULL: c_int = 6
comptime SQLITE_DBSTATUS_CACHE_HIT: c_int = 7
comptime SQLITE_DBSTATUS_CACHE_MISS: c_int = 8
comptime SQLITE_DBSTATUS_CACHE_WRITE: c_int = 9
comptime SQLITE_DBSTATUS_DEFERRED_FKS: c_int = 10
comptime SQLITE_DBSTATUS_CACHE_USED_SHARED: c_int = 11
comptime SQLITE_DBSTATUS_CACHE_SPILL: c_int = 12
comptime SQLITE_DBSTATUS_MAX: c_int = 12
comptime SQLITE_STMTSTATUS_FULLSCAN_STEP: c_int = 1
comptime SQLITE_STMTSTATUS_SORT: c_int = 2
comptime SQLITE_STMTSTATUS_AUTOINDEX: c_int = 3
comptime SQLITE_STMTSTATUS_VM_STEP: c_int = 4
comptime SQLITE_STMTSTATUS_REPREPARE: c_int = 5
comptime SQLITE_STMTSTATUS_RUN: c_int = 6
comptime SQLITE_STMTSTATUS_FILTER_MISS: c_int = 7
comptime SQLITE_STMTSTATUS_FILTER_HIT: c_int = 8
comptime SQLITE_STMTSTATUS_MEMUSED: c_int = 99
comptime SQLITE_CHECKPOINT_PASSIVE: c_int = 0
comptime SQLITE_CHECKPOINT_FULL: c_int = 1
comptime SQLITE_CHECKPOINT_RESTART: c_int = 2
comptime SQLITE_CHECKPOINT_TRUNCATE: c_int = 3
comptime SQLITE_VTAB_CONSTRAINT_SUPPORT: c_int = 1
comptime SQLITE_VTAB_INNOCUOUS: c_int = 2
comptime SQLITE_VTAB_DIRECTONLY: c_int = 3
comptime SQLITE_VTAB_USES_ALL_SCHEMAS: c_int = 4
comptime SQLITE_ROLLBACK: c_int = 1
comptime SQLITE_FAIL: c_int = 3
comptime SQLITE_REPLACE: c_int = 5
comptime SQLITE_SCANSTAT_NLOOP: c_int = 0
comptime SQLITE_SCANSTAT_NVISIT: c_int = 1
comptime SQLITE_SCANSTAT_EST: c_int = 2
comptime SQLITE_SCANSTAT_NAME: c_int = 3
comptime SQLITE_SCANSTAT_EXPLAIN: c_int = 4
comptime SQLITE_SCANSTAT_SELECTID: c_int = 5
comptime SQLITE_SCANSTAT_PARENTID: c_int = 6
comptime SQLITE_SCANSTAT_NCYCLE: c_int = 7
comptime SQLITE_SCANSTAT_COMPLEX: c_int = 1
comptime SQLITE_SERIALIZE_NOCOPY: c_uint = 0x0001
"""SQLITE Serialize Flag: Return a pointer to the database's own in-memory buffer
instead of a fresh copy. Only succeeds if the database is already entirely
in-memory and contiguous the caller must not free the returned pointer."""
comptime SQLITE_DESERIALIZE_FREEONCLOSE: c_uint = 0x0001
"""SQLITE Deserialize Flag: SQLite will call `sqlite3_free()` on the supplied
buffer when the database connection closes."""
comptime SQLITE_DESERIALIZE_RESIZEABLE: c_uint = 0x0002
"""SQLITE Deserialize Flag: Allow SQLite to grow the buffer using
`sqlite3_realloc64()` if the database needs to expand."""
comptime SQLITE_DESERIALIZE_READONLY: c_uint = 0x0004
"""SQLITE Deserialize Flag: Treat the deserialized database as read-only."""
comptime NOT_WITHIN: c_int = 0
comptime PARTLY_WITHIN: c_int = 1
comptime FULLY_WITHIN: c_int = 2
comptime SQLITE_SESSION_OBJCONFIG_SIZE: c_int = 1
comptime SQLITE_SESSION_OBJCONFIG_ROWID: c_int = 2
comptime SQLITE_CHANGESETSTART_INVERT: c_int = 2
comptime SQLITE_CHANGESETAPPLY_NOSAVEPOINT: c_int = 1
comptime SQLITE_CHANGESETAPPLY_INVERT: c_int = 2
comptime SQLITE_CHANGESETAPPLY_IGNORENOOP: c_int = 4
comptime SQLITE_CHANGESETAPPLY_FKNOACTION: c_int = 8
comptime SQLITE_CHANGESET_DATA: c_int = 1
comptime SQLITE_CHANGESET_NOTFOUND: c_int = 2
comptime SQLITE_CHANGESET_CONFLICT: c_int = 3
comptime SQLITE_CHANGESET_CONSTRAINT: c_int = 4
comptime SQLITE_CHANGESET_FOREIGN_KEY: c_int = 5
comptime SQLITE_CHANGESET_OMIT: c_int = 0
comptime SQLITE_CHANGESET_REPLACE: c_int = 1
comptime SQLITE_CHANGESET_ABORT: c_int = 2
comptime SQLITE_SESSION_CONFIG_STRMSIZE: c_int = 1
comptime FTS5_TOKENIZE_QUERY: c_int = 1
comptime FTS5_TOKENIZE_PREFIX: c_int = 2
comptime FTS5_TOKENIZE_DOCUMENT: c_int = 4
comptime FTS5_TOKENIZE_AUX: c_int = 8
comptime FTS5_TOKEN_COLOCATED: c_int = 1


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


struct sqlite3_file(Movable):
    """OS Interface Open File Handle.

    An [sqlite3_file] object represents an open file in the
    [sqlite3_vfs | OS interface layer].  Individual OS interface
    implementations will
    want to subclass this object by appending additional fields
    for their own use.  The pMethods entry is a pointer to an
    [sqlite3_io_methods] object that defines methods for performing
    I/O operations on the open file.
    """

    pass


# ===----------------------------------------------------------------------=== #
# Callback Type Aliases
# ===----------------------------------------------------------------------=== #

comptime ScalarFnCallback = def(
    MutExternalPointer[sqlite3_context],
    c_int,
    MutExternalPointer[MutExternalPointer[sqlite3_value]],
) abi("C") thin
"""Callback type for scalar SQL functions.

The callback receives:
- The SQL function context pointer.
- The number of arguments (argc).
- A pointer to the array of argument values (argv).

Use `Context` to conveniently access arguments and set results.
"""

comptime AggStepCallback = def(
    MutExternalPointer[sqlite3_context],
    c_int,
    MutExternalPointer[MutExternalPointer[sqlite3_value]],
) abi("C") thin
"""Callback type for the step function of an aggregate SQL function.

Called once for each row in an aggregate group.
"""

comptime AggFinalCallback = def(MutExternalPointer[sqlite3_context]) abi("C") thin
"""Callback type for the finalize function of an aggregate SQL function.

Called once after all rows have been processed to compute the final result.
"""

comptime WindowValueCallback = def(MutExternalPointer[sqlite3_context]) abi("C") thin
"""Callback type for the value function of a window aggregate function.

Returns the current value of the aggregate without finalizing.
"""

comptime WindowInverseCallback = def(
    MutExternalPointer[sqlite3_context],
    c_int,
    MutExternalPointer[MutExternalPointer[sqlite3_value]],
) abi("C") thin
"""Callback type for the inverse function of a window aggregate function.

Called when a row leaves the window frame.
"""

comptime ResultDestructorFn = def(Optional[MutExternalPointer[NoneType]]) abi("C") thin
"""Constants Defining Special Destructor Behavior.

These are special values for the destructor that is passed in as the
final argument to routines like `sqlite3_result_blob()`.

If the destructor argument is `SQLITE_STATIC`, it means that the content pointer is constant
and will never change. It does not need to be destroyed. The
`SQLITE_TRANSIENT` value means that the content will likely change in
the near future and that SQLite should make its own private copy of
the content before returning."""

comptime ExtensionEntrypointCallbackFn = def(
    MutExternalPointer[sqlite3_connection],
    MutExternalPointer[MutExternalPointer[c_char]],
    ImmExternalPointer[sqlite3_api_routines],
) abi("C") thin -> c_int
"""Callback type for registering SQLite extensions."""
comptime CancelExtensionCallbackFn = def() abi("C") thin -> c_int
"""Callback type for canceling the loading of an SQLite extension."""

comptime TraceCallbackFn = def(MutExternalPointer[NoneType], ImmExternalPointer[c_char]) abi("C") thin
"""Callback type for SQLite trace callbacks."""
comptime TraceV2CallbackFn = def(
    c_uint, MutExternalPointer[NoneType], MutExternalPointer[NoneType], MutExternalPointer[NoneType]
) abi("C") thin -> c_int
"""Callback type for SQLite trace v2 callbacks."""
comptime ProfileCallbackFn = def(MutExternalPointer[NoneType], ImmExternalPointer[c_char], UInt64) abi("C") thin
"""Callback type for SQLite profile callbacks."""
comptime QueryProgressCallbackFn = def(MutExternalPointer[NoneType]) abi("C") thin -> c_int
"""Callback type for SQLite query progress callbacks."""
comptime CollationCompareCallbackFn = def(
    MutExternalPointer[NoneType],
    c_int,
    ImmExternalPointer[NoneType],
    c_int,
    ImmExternalPointer[NoneType],
) abi("C") thin -> c_int
"""Callback type for SQLite collation compare callbacks."""
comptime CollationNeededCallbackFn = def(
    MutExternalPointer[NoneType],
    MutExternalPointer[sqlite3_connection],
    c_int,
    ImmExternalPointer[c_char],
) abi("C") thin
"""Callback type for SQLite unknown collation needed callbacks."""
comptime UpdateHookCallbackFn = def(
    MutExternalPointer[NoneType],
    c_int,
    MutExternalPointer[c_char],
    MutExternalPointer[c_char],
    Int64,
) thin
"""Callback type for SQLite update hook callbacks."""
comptime CommitHookCallbackFn = def(MutExternalPointer[NoneType]) abi("C") thin -> c_int
"""Callback type for SQLite commit hook callbacks."""
comptime RollbackHookCallbackFn = def(MutExternalPointer[NoneType]) abi("C") thin
"""Callback type for SQLite rollback hook callbacks."""
comptime UnlockNotifyCallbackFn = def(MutExternalPointer[MutExternalPointer[NoneType]], c_int) abi("C") thin
"""Callback type for SQLite unlock notify callbacks."""
comptime WALHookCallbackFn = def(
    MutExternalPointer[NoneType],
    MutExternalPointer[sqlite3_connection],
    MutExternalPointer[c_char],
    c_int,
) abi("C") thin -> c_int
"""Callback type for SQLite WAL hook callbacks."""
comptime MemoryAlarmCallbackFn = def(MutExternalPointer[NoneType], Int64, c_int) abi("C") thin
"""Callback type for SQLite memory alarm callbacks."""
comptime BusyHandlerFn = def(c_int) abi("C") thin -> Bool
"""A busy handler callback function.

The argument is the number of times the busy handler has been invoked
previously for the same locking event. Return `True` to retry,
`False` to stop retrying (which causes `SQLITE_BUSY` to be returned).
"""


comptime ExecCallbackFn = def(
    data: MutExternalPointer[NoneType],
    argc: c_int,
    argv: MutExternalPointer[MutExternalPointer[c_char]],
    azColName: MutExternalPointer[MutExternalPointer[c_char]],
) abi("C") thin -> c_int
"""Callback Function Type for `sqlite3_exec()`."""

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

comptime BusyHandlerCallbackFn = def(MutExternalPointer[NoneType], c_int) abi("C") thin -> c_int
"""A busy handler callback function.

The argument is the number of times the busy handler has been invoked
previously for the same locking event. Return `True` to retry,
`False` to stop retrying (which causes `SQLITE_BUSY` to be returned).
"""


struct sqlite3_api_routines(Movable):
    """SQLite API Routines.

    This struct contains function pointers for all the SQLite C API routines.
    It is used when registering extensions with `sqlite3_auto_extension()`.
    """

    pass


struct sqlite3_backup(Movable):
    """Online Backup Object.

    The sqlite3_backup object records state information about an ongoing
    online backup operation.

    The sqlite3_backup object is created by a call to `sqlite3_backup_init()` and is destroyed by a call to
    `sqlite3_backup_finish()`."""

    pass


struct sqlite3_snapshot(Movable):
    """Database Snapshot.

    An instance of the snapshot object records the state of a [WAL mode]
    database for some specific point in history.

    In [WAL mode], multiple [database connections] that are open on the
    same database file can each be reading a different historical version
    of the database file.  When a [database connection] begins a read
    transaction, that connection sees an unchanging copy of the database
    as it existed for the point in time when the transaction first started.
    Subsequent changes to the database from other connections are not seen
    by the reader until a new read transaction is started.

    The sqlite3_snapshot object records state information about an historical
    version of the database file so that it is possible to later open a new read
    transaction that sees that historical version of the database rather than
    the most recent version.
    """

    var hidden: StaticTuple[UInt8, 48]
    """Opaque data used internally by SQLite to represent the snapshot. The actual contents are not exposed."""


struct sqlite3_stmt(Movable):
    """Prepared Statement Object.

    An instance of this object represents a single SQL statement that
    has been compiled into binary form and is ready to be evaluated.
    Think of each SQL statement as a separate computer program.  The
    original SQL text is source code.  A prepared statement object
    is the compiled object code.  All SQL must be converted into a
    prepared statement before it can be run.
    The life-cycle of a prepared statement object usually goes like this:

    1. Create the prepared statement object using `sqlite3_prepare_v2()`.
    2. Bind values to `parameters` using the `sqlite3_bind_()` interfaces.
    3. Run the SQL by calling `sqlite3_step()` one or more times.
    4. Reset the prepared statement using `sqlite3_reset()` then go back
        to step 2.  Do this zero or more times.
    5. Destroy the object using `sqlite3_finalize()`.
    """

    pass


struct sqlite3_value(Movable):
    """Dynamically Typed Value Object.

    SQLite uses the `sqlite3_value` object to represent all values
    that can be stored in a database table. SQLite uses dynamic typing
    for the values it stores.

    Values stored in `sqlite3_value` objects
    can be integers, floating point values, strings, BLOBs, or NULL.
    An sqlite3_value object may be either "protected" or "unprotected".
    Some interfaces require a protected `sqlite3_value`. Other interfaces
    will accept either a protected or an unprotected `sqlite3_value`.
    Every interface that accepts `sqlite3_value` arguments specifies
    whether or not it requires a protected `sqlite3_value`.  The
    `sqlite3_value_dup()` interface can be used to construct a new
    protected `sqlite3_value` from an unprotected `sqlite3_value`.
    The terms "protected" and "unprotected" refer to whether or not
    a mutex is held.  An internal mutex is held for a protected
    `sqlite3_value` object but no mutex is held for an unprotected
    `sqlite3_value` object. If SQLite is compiled to be single-threaded
    (with `SQLITE_THREADSAFE=0` and with `sqlite3_threadsafe()` returning 0)
    or if SQLite is run in one of reduced mutex modes
    `SQLITE_CONFIG_SINGLETHREAD` or `SQLITE_CONFIG_MULTITHREAD`,
    then there is no distinction between protected and unprotected
    `sqlite3_value` objects and they can be used interchangeably.  However,
    for maximum code portability it is recommended that applications
    still make the distinction between protected and unprotected
    `sqlite3_value` objects even when not strictly required.

    The `sqlite3_value` objects that are passed as parameters into the
    implementation of `application-defined SQL functions` are protected.

    The `sqlite3_value` objects returned by `sqlite3_vtab_rhs_value()`
    are protected.

    The `sqlite3_value` object returned by
    `sqlite3_column_value()` is unprotected.
    Unprotected `sqlite3_value` objects may only be used as arguments
    to `sqlite3_result_value()`, `sqlite3_bind_value()`, and
    `sqlite3_value_dup()`.

    The `sqlite3_value_blob | sqlite3_value_type()` family of
    interfaces require protected `sqlite3_value` objects."""

    pass


struct sqlite3_context(Movable):
    """SQL Function Context Object.

    The context in which an SQL function executes is stored in an
    sqlite3_context object.  ^A pointer to an sqlite3_context object
    is always first parameter to `application-defined SQL functions`.
    The application-defined SQL function implementation will pass this
    pointer through into calls to `sqlite3_result_int | sqlite3_result()`,
    `sqlite3_aggregate_context()`, `sqlite3_user_data()`,
    `sqlite3_context_db_handle()`, `sqlite3_get_auxdata()`,
    and/or `sqlite3_set_auxdata()`."""

    pass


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
comptime VtabFindFunctionCallbackFn = def(
    MutExternalPointer[sqlite3_vtab],
    c_int,
    ImmExternalPointer[c_char],
    def(
        MutExternalPointer[sqlite3_context], c_int, MutExternalPointer[MutExternalPointer[sqlite3_value]]
    ) abi("C") thin -> MutExternalPointer[MutExternalPointer[NoneType]],
    MutExternalPointer[MutExternalPointer[NoneType]],
) abi("C") thin -> c_int
"""Called to find an application-defined SQL function. It should search for the specified function and return SQLITE_OK on success or an appropriate error code on failure."""
comptime VtabRenameCallbackFn = def(MutExternalPointer[sqlite3_vtab], MutExternalPointer[c_char]) abi("C") thin -> c_int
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
    MutExternalPointer[MutExternalPointer[c_char]],
    MutExternalPointer[MutExternalPointer[c_char]],
) abi("C") thin -> c_int
"""Called to check the integrity of a virtual table. It should perform the integrity check and return SQLITE_OK on success or an appropriate error code on failure."""


@fieldwise_init
struct sqlite3_module(Movable):
    """Virtual Table Module."""

    var iVersion: c_int
    """The version number of the virtual table module. This should be set to 0 for the initial version of the module. Future versions may add new methods to the module, and the version number can be used to indicate which version of the module is being used."""
    var xCreate: VtabCreateCallbackFn
    """Called to create a new virtual table. It should create a new instance of the virtual table and return SQLITE_OK on success or an appropriate error code on failure."""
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
    var xUpdate: VtabUpdateCallbackFn
    """Called to update the virtual table. It should perform the specified update operation (insert, update, or delete) and return SQLITE_OK on success or an appropriate error code on failure."""
    var xBegin: VtabBeginCallbackFn
    """Called to begin a transaction on the virtual table. It should return SQLITE_OK on success or an appropriate error code on failure."""
    var xSync: VtabSyncCallbackFn
    """Called to sync the virtual table. It should return SQLITE_OK on success or an appropriate error code on failure."""
    var xCommit: VtabCommitCallbackFn
    """Called to commit a transaction on the virtual table. It should return SQLITE_OK on success or an appropriate error code on failure."""
    var xRollback: VtabRollbackCallbackFn
    """Called to roll back a transaction on the virtual table. It should return SQLITE_OK on success or an appropriate error code on failure."""
    var xFindFunction: VtabFindFunctionCallbackFn
    """Called to find an application-defined SQL function. It should search for the specified function and return SQLITE_OK on success or an appropriate error code on failure."""
    var xRename: VtabRenameCallbackFn
    """Called to rename a virtual table. It should rename the virtual table to the specified name and return SQLITE_OK on success or an appropriate error code on failure."""
    var xSavepoint: VtabSavepointCallbackFn
    """Called to create a savepoint on the virtual table. It should return SQLITE_OK on success or an appropriate error code on failure."""
    var xRelease: VtabReleaseCallbackFn
    """Called to release a savepoint on the virtual table. It should return SQLITE_OK on success or an appropriate error code on failure."""
    var xRollbackTo: VtabRollbackToCallbackFn
    """Called to roll back to a savepoint on the virtual table. It should return SQLITE_OK on success or an appropriate error code on failure."""
    var xShadowName: VtabShadowNameCallbackFn
    """Called to determine if a shadow table name is reserved. It should return 1 if the name is reserved and 0 otherwise."""
    var xIntegrity: VtabIntegrityCallbackFn
    """Called to perform an integrity check on the virtual table. It should return SQLITE_OK on success or an appropriate error code on failure."""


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


struct sqlite3_blob(Movable):
    """A Handle To An Open BLOB.

    An instance of this object represents an open BLOB on which
    `sqlite3_blob_open | incremental BLOB I/O` can be performed.

    * Objects of this type are created by `sqlite3_blob_open()`
    and destroyed by `sqlite3_blob_close()`.
    * The `sqlite3_blob_read()` and `sqlite3_blob_write()` interfaces
    can be used to read or write small subsections of the BLOB.
    * The `sqlite3_blob_bytes()` interface returns the size of the BLOB in bytes."""

    pass
