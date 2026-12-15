from slight.sqlite3.api import sqlite
from slight.sqlite3.types import FunctionUnavailableError
from std.ffi import c_int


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
