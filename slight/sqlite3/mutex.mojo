"""Mutex types."""
from std.ffi import c_int


comptime SQLITE_MUTEX_FAST: c_int = 0
"""SQLITE Mutex Type: A non-recursive mutex."""
comptime SQLITE_MUTEX_RECURSIVE: c_int = 1
"""SQLITE Mutex Type: A recursive mutex."""
comptime SQLITE_MUTEX_STATIC_MAIN: c_int = 2
"""SQLITE Mutex Type: Static mutex used by SQLite internally."""
comptime SQLITE_MUTEX_STATIC_MEM: c_int = 3
"""SQLITE Mutex Type: Static mutex used by sqlite3_malloc()."""
comptime SQLITE_MUTEX_STATIC_MEM2: c_int = 4
"""SQLITE Mutex Type: Not used."""
comptime SQLITE_MUTEX_STATIC_OPEN: c_int = 4
"""SQLITE Mutex Type: Static mutex used when opening shared B-trees."""
comptime SQLITE_MUTEX_STATIC_PRNG: c_int = 5
"""SQLITE Mutex Type: Static mutex used by sqlite3_randomness()."""
comptime SQLITE_MUTEX_STATIC_LRU: c_int = 6
"""SQLITE Mutex Type: Static mutex used for the LRU page list."""
comptime SQLITE_MUTEX_STATIC_LRU2: c_int = 7
"""SQLITE Mutex Type: Not used."""
comptime SQLITE_MUTEX_STATIC_PMEM: c_int = 7
"""SQLITE Mutex Type: Static mutex used by the page cache memory allocator."""
comptime SQLITE_MUTEX_STATIC_APP1: c_int = 8
"""SQLITE Mutex Type: Static mutex reserved for use by the application."""
comptime SQLITE_MUTEX_STATIC_APP2: c_int = 9
"""SQLITE Mutex Type: Static mutex reserved for use by the application."""
comptime SQLITE_MUTEX_STATIC_APP3: c_int = 10
"""SQLITE Mutex Type: Static mutex reserved for use by the application."""
comptime SQLITE_MUTEX_STATIC_VFS1: c_int = 11
"""SQLITE Mutex Type: Static mutex reserved for use by the built-in VFS."""
comptime SQLITE_MUTEX_STATIC_VFS2: c_int = 12
"""SQLITE Mutex Type: Static mutex reserved for use by an extension VFS."""
comptime SQLITE_MUTEX_STATIC_VFS3: c_int = 13
"""SQLITE Mutex Type: Static mutex reserved for use by an application VFS."""
comptime SQLITE_MUTEX_STATIC_MASTER: c_int = 2
"""SQLITE Mutex Type: Deprecated alias for SQLITE_MUTEX_STATIC_MAIN."""
