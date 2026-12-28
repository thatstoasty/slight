"""Flags for opening files, checking access, syncing, preparing statements and creating functions."""
from std.ffi import c_int, c_uint


# Open Flags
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
"""SQLITE Open Flag: Deprecated alias for SQLITE_OPEN_SUPER_JOURNAL (VFS only)."""

# Sync Flags
comptime SQLITE_SYNC_NORMAL: c_int = 2
"""SQLITE Sync Flag: Use normal fsync() semantics for xSync."""
comptime SQLITE_SYNC_FULL: c_int = 3
"""SQLITE Sync Flag: Use Mac OS X style fullsync instead of fsync() for xSync."""
comptime SQLITE_SYNC_DATAONLY: c_int = 16
"""SQLITE Sync Flag: Only the file data, not its inode metadata, needs to be synced."""

# Access Flags
comptime SQLITE_ACCESS_EXISTS: c_int = 0
"""SQLITE Access Flag: xAccess checks whether the file exists."""
comptime SQLITE_ACCESS_READWRITE: c_int = 1
"""SQLITE Access Flag: xAccess checks whether the file is readable and writable."""
comptime SQLITE_ACCESS_READ: c_int = 2
"""SQLITE Access Flag: xAccess checks whether the file is readable (unused)."""

# Prep Flags
comptime SQLITE_PREPARE_PERSISTENT: c_uint = 1
"""SQLITE Prepare Flag: The statement will be kept and reused many times; avoid the lookaside allocator."""
comptime SQLITE_PREPARE_NORMALIZE: c_uint = 2
"""SQLITE Prepare Flag: No-op; previously requested a normalized SQL string."""
comptime SQLITE_PREPARE_NO_VTAB: c_uint = 4
"""SQLITE Prepare Flag: Fail to prepare the statement if it uses any virtual tables."""

# Function Flags
comptime SQLITE_DETERMINISTIC: c_int = 2048
"""SQLITE Function Flag: The function always returns the same result for the same inputs within a statement."""
comptime SQLITE_DIRECTONLY: c_int = 524288
"""SQLITE Function Flag: The function may only be called from top-level SQL, not from triggers, views or the schema."""
comptime SQLITE_SUBTYPE: c_int = 1048576
"""SQLITE Function Flag: The function may call sqlite3_value_subtype() to inspect the subtypes of its arguments."""
comptime SQLITE_INNOCUOUS: c_int = 2097152
"""SQLITE Function Flag: The function is unlikely to cause problems even if misused, so it may be used in the schema."""
comptime SQLITE_RESULT_SUBTYPE: c_int = 16777216
"""SQLITE Function Flag: The function may call sqlite3_result_subtype() to set a subtype on its result."""
