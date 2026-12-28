"""Global and per-connection configuration options."""
from slight.sqlite3.api import sqlite
from slight.sqlite3.db import sqlite3_connection
from slight.sqlite3.result import SQLITE_MISUSE
from slight.sqlite3.types import _VARIADIC_ARGS_ON_STACK, _VARIADIC_PAD, SQLITE_LINK_STATIC
from std.ffi import c_int, external_call


# Sqlite Config
comptime SQLITE_CONFIG_SINGLETHREAD: c_int = 1
"""SQLITE Config Option: Sets the threading mode to single-thread: all mutexing is disabled."""
comptime SQLITE_CONFIG_MULTITHREAD: c_int = 2
"""SQLITE Config Option: Sets the threading mode to multi-thread: connections must not be shared between threads."""
comptime SQLITE_CONFIG_SERIALIZED: c_int = 3
"""SQLITE Config Option: Sets the threading mode to serialized: connections may be shared between threads."""
comptime SQLITE_CONFIG_MALLOC: c_int = 4
"""SQLITE Config Option: Replaces the memory allocator with an sqlite3_mem_methods object."""
comptime SQLITE_CONFIG_GETMALLOC: c_int = 5
"""SQLITE Config Option: Gets the current memory allocator into an sqlite3_mem_methods object."""
comptime SQLITE_CONFIG_SCRATCH: c_int = 6
"""SQLITE Config Option: No longer used."""
comptime SQLITE_CONFIG_PAGECACHE: c_int = 7
"""SQLITE Config Option: Provides a static memory buffer for the default page cache."""
comptime SQLITE_CONFIG_HEAP: c_int = 8
"""SQLITE Config Option: Provides a static memory buffer for SQLite's general-purpose memory allocator."""
comptime SQLITE_CONFIG_MEMSTATUS: c_int = 9
"""SQLITE Config Option: Enables or disables collection of memory allocation statistics."""
comptime SQLITE_CONFIG_MUTEX: c_int = 10
"""SQLITE Config Option: Replaces the mutex implementation with an sqlite3_mutex_methods object."""
comptime SQLITE_CONFIG_GETMUTEX: c_int = 11
"""SQLITE Config Option: Gets the current mutex implementation into an sqlite3_mutex_methods object."""
comptime SQLITE_CONFIG_LOOKASIDE: c_int = 13
"""SQLITE Config Option: Sets the default lookaside memory slot size and count for new connections."""
comptime SQLITE_CONFIG_PCACHE: c_int = 14
"""SQLITE Config Option: No-op; superseded by SQLITE_CONFIG_PCACHE2."""
comptime SQLITE_CONFIG_GETPCACHE: c_int = 15
"""SQLITE Config Option: No-op; superseded by SQLITE_CONFIG_GETPCACHE2."""
comptime SQLITE_CONFIG_LOG: c_int = 16
"""SQLITE Config Option: Sets the global error log callback used by sqlite3_log()."""
comptime SQLITE_CONFIG_URI: c_int = 17
"""SQLITE Config Option: Enables or disables URI filename handling globally."""
comptime SQLITE_CONFIG_PCACHE2: c_int = 18
"""SQLITE Config Option: Replaces the page cache implementation with an sqlite3_pcache_methods2 object."""
comptime SQLITE_CONFIG_GETPCACHE2: c_int = 19
"""SQLITE Config Option: Gets the current page cache implementation into an sqlite3_pcache_methods2 object."""
comptime SQLITE_CONFIG_COVERING_INDEX_SCAN: c_int = 20
"""SQLITE Config Option: Enables or disables the use of covering indexes for full table scans."""
comptime SQLITE_CONFIG_SQLLOG: c_int = 21
"""SQLITE Config Option: Sets the SQL log callback (requires SQLITE_ENABLE_SQLLOG)."""
comptime SQLITE_CONFIG_MMAP_SIZE: c_int = 22
"""SQLITE Config Option: Sets the default and maximum memory-mapped I/O sizes."""
comptime SQLITE_CONFIG_WIN32_HEAPSIZE: c_int = 23
"""SQLITE Config Option: Sets the maximum size of the Windows heap used by the Win32 allocator."""
comptime SQLITE_CONFIG_PCACHE_HDRSZ: c_int = 24
"""SQLITE Config Option: Gets the number of extra bytes the page cache needs per page."""
comptime SQLITE_CONFIG_PMASZ: c_int = 25
"""SQLITE Config Option: Sets the minimum size of PMAs used by the multi-threaded sorter."""
comptime SQLITE_CONFIG_STMTJRNL_SPILL: c_int = 26
"""SQLITE Config Option: Sets the size at which statement journals spill from memory to disk."""
comptime SQLITE_CONFIG_SMALL_MALLOC: c_int = 27
"""SQLITE Config Option: Hints that SQLite should avoid large memory allocations."""
comptime SQLITE_CONFIG_SORTERREF_SIZE: c_int = 28
"""SQLITE Config Option: Sets the size threshold above which the sorter stores references instead of values."""
comptime SQLITE_CONFIG_MEMDB_MAXSIZE: c_int = 29
"""SQLITE Config Option: Sets the default maximum size of an in-memory database created by sqlite3_deserialize."""
comptime SQLITE_CONFIG_ROWID_IN_VIEW: c_int = 30
"""SQLITE Config Option: Enables or disables the legacy rowid column on views (requires SQLITE_ALLOW_ROWID_IN_VIEW)."""

# Sqlite DB Config
comptime SQLITE_DBCONFIG_MAINDBNAME: c_int = 1000
"""SQLITE Database Config Option: Changes the schema name of the main database."""
comptime SQLITE_DBCONFIG_LOOKASIDE: c_int = 1001
"""SQLITE Database Config Option: Configures the lookaside memory allocator for the connection."""
comptime SQLITE_DBCONFIG_ENABLE_FKEY: c_int = 1002
"""SQLITE Database Config Option: Enables or disables foreign key enforcement."""
comptime SQLITE_DBCONFIG_ENABLE_TRIGGER: c_int = 1003
"""SQLITE Database Config Option: Enables or disables triggers."""
comptime SQLITE_DBCONFIG_ENABLE_FTS3_TOKENIZER: c_int = 1004
"""SQLITE Database Config Option: Enables or disables the two-argument fts3_tokenizer() function."""
comptime SQLITE_DBCONFIG_ENABLE_LOAD_EXTENSION: c_int = 1005
"""SQLITE Database Config Option: Enables or disables sqlite3_load_extension() without enabling the SQL load_extension() function."""
comptime SQLITE_DBCONFIG_NO_CKPT_ON_CLOSE: c_int = 1006
"""SQLITE Database Config Option: Disables the checkpoint normally run when the last connection to a WAL database closes."""
comptime SQLITE_DBCONFIG_ENABLE_QPSG: c_int = 1007
"""SQLITE Database Config Option: Enables or disables the query planner stability guarantee."""
comptime SQLITE_DBCONFIG_TRIGGER_EQP: c_int = 1008
"""SQLITE Database Config Option: Includes trigger programs in EXPLAIN QUERY PLAN output."""
comptime SQLITE_DBCONFIG_RESET_DATABASE: c_int = 1009
"""SQLITE Database Config Option: Allows a VACUUM to reset the database to empty, for recovering from corruption."""
comptime SQLITE_DBCONFIG_DEFENSIVE: c_int = 1010
"""SQLITE Database Config Option: Enables defensive mode, which blocks SQL features that can corrupt the database file."""
comptime SQLITE_DBCONFIG_WRITABLE_SCHEMA: c_int = 1011
"""SQLITE Database Config Option: Enables or disables writes to the sqlite_schema table."""
comptime SQLITE_DBCONFIG_LEGACY_ALTER_TABLE: c_int = 1012
"""SQLITE Database Config Option: Enables or disables the legacy ALTER TABLE RENAME behaviour."""
comptime SQLITE_DBCONFIG_DQS_DML: c_int = 1013
"""SQLITE Database Config Option: Enables or disables double-quoted string literals in DML statements."""
comptime SQLITE_DBCONFIG_DQS_DDL: c_int = 1014
"""SQLITE Database Config Option: Enables or disables double-quoted string literals in DDL statements."""
comptime SQLITE_DBCONFIG_ENABLE_VIEW: c_int = 1015
"""SQLITE Database Config Option: Enables or disables views."""
comptime SQLITE_DBCONFIG_LEGACY_FILE_FORMAT: c_int = 1016
"""SQLITE Database Config Option: Enables or disables the legacy file format for newly created databases."""
comptime SQLITE_DBCONFIG_TRUSTED_SCHEMA: c_int = 1017
"""SQLITE Database Config Option: Controls whether SQL functions and virtual tables in the schema are trusted."""
comptime SQLITE_DBCONFIG_STMT_SCANSTATUS: c_int = 1018
"""SQLITE Database Config Option: Enables or disables collection of sqlite3_stmt_scanstatus() statistics."""
comptime SQLITE_DBCONFIG_REVERSE_SCANORDER: c_int = 1019
"""SQLITE Database Config Option: Makes table and index scans run in reverse order, to find order-dependent bugs."""
comptime SQLITE_DBCONFIG_ENABLE_ATTACH_CREATE: c_int = 1020
"""SQLITE Database Config Option: Lets `ATTACH` create a database file that doesn't exist yet."""
comptime SQLITE_DBCONFIG_ENABLE_ATTACH_WRITE: c_int = 1021
"""SQLITE Database Config Option: Lets `ATTACH` open a database read-write (off makes attached databases read-only)."""
comptime SQLITE_DBCONFIG_ENABLE_COMMENTS: c_int = 1022
"""SQLITE Database Config Option: Allows SQL comments in SQL text."""
comptime SQLITE_DBCONFIG_FP_DIGITS: c_int = 1023
"""SQLITE Database Config Option: The significant digits used when converting floating point values to text."""
comptime SQLITE_DBCONFIG_MAX: c_int = 1023
"""SQLITE Database Config Option: The largest SQLITE_DBCONFIG option code defined by this SQLite version."""


def sqlite3_threadsafe() -> c_int:
    """Test if the library is threadsafe.

    Returns zero if and only if SQLite was compiled with mutexing code
    omitted due to the SQLITE_THREADSAFE compile-time option being set to 0.

    Returns:
        Non-zero if SQLite is threadsafe, 0 if not threadsafe.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_threadsafe", c_int]()
    else:
        return sqlite()._sqlite3_threadsafe()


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
        SQLITE_OK on success, or an error code on failure: SQLITE_MISUSE in a loadable extension.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_config", c_int, num_fixed_args=1](op)
    else:
        # Extensions aren't given this function: the host has already configured SQLite.
        guard case .some(func) = sqlite()._sqlite3_config else:
            return SQLITE_MISUSE
        return func(op)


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
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_db_config", c_int, num_fixed_args=2](db, op)
    else:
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
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_db_config", c_int, num_fixed_args=2](db, op, value, result)
    elif _VARIADIC_ARGS_ON_STACK:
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
