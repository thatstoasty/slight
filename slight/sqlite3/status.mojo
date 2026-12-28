"""Status counters for the process, a connection or a statement."""
from std.ffi import c_int


# Status
comptime SQLITE_STATUS_MEMORY_USED: c_int = 0
"""SQLITE Status Parameter: Memory currently checked out by sqlite3_malloc(), in bytes."""
comptime SQLITE_STATUS_PAGECACHE_USED: c_int = 1
"""SQLITE Status Parameter: Pages used out of the SQLITE_CONFIG_PAGECACHE buffer."""
comptime SQLITE_STATUS_PAGECACHE_OVERFLOW: c_int = 2
"""SQLITE Status Parameter: Page cache bytes allocated with sqlite3_malloc() because the page cache buffer was full."""
comptime SQLITE_STATUS_SCRATCH_USED: c_int = 3
"""SQLITE Status Parameter: No longer used."""
comptime SQLITE_STATUS_SCRATCH_OVERFLOW: c_int = 4
"""SQLITE Status Parameter: No longer used."""
comptime SQLITE_STATUS_MALLOC_SIZE: c_int = 5
"""SQLITE Status Parameter: The largest memory allocation request handed to sqlite3_malloc()."""
comptime SQLITE_STATUS_PARSER_STACK: c_int = 6
"""SQLITE Status Parameter: The deepest parser stack (requires YYTRACKMAXSTACKDEPTH)."""
comptime SQLITE_STATUS_PAGECACHE_SIZE: c_int = 7
"""SQLITE Status Parameter: The largest page cache allocation request."""
comptime SQLITE_STATUS_SCRATCH_SIZE: c_int = 8
"""SQLITE Status Parameter: No longer used."""
comptime SQLITE_STATUS_MALLOC_COUNT: c_int = 9
"""SQLITE Status Parameter: The number of separate memory allocations currently checked out."""

# DB Status
comptime SQLITE_DBSTATUS_LOOKASIDE_USED: c_int = 0
"""SQLITE Database Status Parameter: Lookaside memory slots currently checked out."""
comptime SQLITE_DBSTATUS_CACHE_USED: c_int = 1
"""SQLITE Database Status Parameter: Heap memory used by all pager caches of the connection, in bytes."""
comptime SQLITE_DBSTATUS_SCHEMA_USED: c_int = 2
"""SQLITE Database Status Parameter: Heap memory used to store the schemas of the connection's databases, in bytes."""
comptime SQLITE_DBSTATUS_STMT_USED: c_int = 3
"""SQLITE Database Status Parameter: Heap and lookaside memory used by the connection's prepared statements, in bytes."""
comptime SQLITE_DBSTATUS_LOOKASIDE_HIT: c_int = 4
"""SQLITE Database Status Parameter: Memory requests satisfied from lookaside memory."""
comptime SQLITE_DBSTATUS_LOOKASIDE_MISS_SIZE: c_int = 5
"""SQLITE Database Status Parameter: Memory requests that missed lookaside because they were too large."""
comptime SQLITE_DBSTATUS_LOOKASIDE_MISS_FULL: c_int = 6
"""SQLITE Database Status Parameter: Memory requests that missed lookaside because all slots were in use."""
comptime SQLITE_DBSTATUS_CACHE_HIT: c_int = 7
"""SQLITE Database Status Parameter: Page cache hits."""
comptime SQLITE_DBSTATUS_CACHE_MISS: c_int = 8
"""SQLITE Database Status Parameter: Page cache misses."""
comptime SQLITE_DBSTATUS_CACHE_WRITE: c_int = 9
"""SQLITE Database Status Parameter: Dirty cache entries written to disk."""
comptime SQLITE_DBSTATUS_DEFERRED_FKS: c_int = 10
"""SQLITE Database Status Parameter: Reports 1 if there are outstanding deferred foreign key constraint violations."""
comptime SQLITE_DBSTATUS_CACHE_USED_SHARED: c_int = 11
"""SQLITE Database Status Parameter: Like CACHE_USED, but shared caches are divided among the connections sharing them."""
comptime SQLITE_DBSTATUS_CACHE_SPILL: c_int = 12
"""SQLITE Database Status Parameter: Dirty cache pages written to disk in the middle of a transaction."""
comptime SQLITE_DBSTATUS_MAX: c_int = 13
"""SQLITE Database Status Parameter: The largest SQLITE_DBSTATUS parameter defined by this SQLite version."""

# DB Status Counters
comptime SQLITE_STMTSTATUS_FULLSCAN_STEP: c_int = 1
"""SQLITE Statement Status Counter: Steps forward in a table as part of a full table scan."""
comptime SQLITE_STMTSTATUS_SORT: c_int = 2
"""SQLITE Statement Status Counter: Sort operations."""
comptime SQLITE_STMTSTATUS_AUTOINDEX: c_int = 3
"""SQLITE Statement Status Counter: Rows inserted into automatic indexes."""
comptime SQLITE_STMTSTATUS_VM_STEP: c_int = 4
"""SQLITE Statement Status Counter: Virtual machine operations run."""
comptime SQLITE_STMTSTATUS_REPREPARE: c_int = 5
"""SQLITE Statement Status Counter: Times the statement was automatically regenerated after a schema change."""
comptime SQLITE_STMTSTATUS_RUN: c_int = 6
"""SQLITE Statement Status Counter: Times the statement has been run."""
comptime SQLITE_STMTSTATUS_FILTER_MISS: c_int = 7
"""SQLITE Statement Status Counter: Bloom filter checks that found the row was not in the join."""
comptime SQLITE_STMTSTATUS_FILTER_HIT: c_int = 8
"""SQLITE Statement Status Counter: Bloom filter checks that passed, so the join step had to be processed."""
comptime SQLITE_STMTSTATUS_MEMUSED: c_int = 99
"""SQLITE Statement Status Counter: Approximate heap memory used by the statement, in bytes."""

# Scan Status
comptime SQLITE_SCANSTAT_NLOOP: c_int = 0
"""SQLITE Scan Status: The number of times the loop was run."""
comptime SQLITE_SCANSTAT_NVISIT: c_int = 1
"""SQLITE Scan Status: The number of rows visited by the loop."""
comptime SQLITE_SCANSTAT_EST: c_int = 2
"""SQLITE Scan Status: The query planner's estimate of rows output per loop iteration."""
comptime SQLITE_SCANSTAT_NAME: c_int = 3
"""SQLITE Scan Status: The name of the index or table used by the loop."""
comptime SQLITE_SCANSTAT_EXPLAIN: c_int = 4
"""SQLITE Scan Status: The EXPLAIN QUERY PLAN text describing the loop."""
comptime SQLITE_SCANSTAT_SELECTID: c_int = 5
"""SQLITE Scan Status: The id of the SELECT statement the loop belongs to."""
comptime SQLITE_SCANSTAT_PARENTID: c_int = 6
"""SQLITE Scan Status: The id of the parent of the current query element."""
comptime SQLITE_SCANSTAT_NCYCLE: c_int = 7
"""SQLITE Scan Status: The approximate number of CPU cycles spent in the loop."""
comptime SQLITE_SCANSTAT_COMPLEX: c_int = 1
"""SQLITE Scan Status: Flag for sqlite3_stmt_scanstatus_v2: report all query elements, not just loops."""
