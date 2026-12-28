"""SQLite's memory allocator, and shared-memory lock flags."""
from slight.sqlite3.api import sqlite
from slight.sqlite3.types import SQLITE_LINK_STATIC, MutExternalPointer
from std.ffi import c_int, external_call


comptime SQLITE_SHM_UNLOCK: c_int = 1
"""SQLITE Shared-Memory Lock Flag: xShmLock releases the lock."""
comptime SQLITE_SHM_LOCK: c_int = 2
"""SQLITE Shared-Memory Lock Flag: xShmLock acquires the lock."""
comptime SQLITE_SHM_SHARED: c_int = 4
"""SQLITE Shared-Memory Lock Flag: xShmLock operates on a shared lock."""
comptime SQLITE_SHM_EXCLUSIVE: c_int = 8
"""SQLITE Shared-Memory Lock Flag: xShmLock operates on an exclusive lock."""
comptime SQLITE_SHM_NLOCK: c_int = 8
"""SQLITE Shared-Memory Lock Flag: The number of shared-memory lock slots available to xShmLock."""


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
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_malloc64", Optional[MutExternalPointer[NoneType]]](size)
    else:
        return sqlite()._sqlite3_malloc64(size)


def sqlite3_free(ptr: MutExternalPointer[NoneType]):
    """Memory Deallocation.

    This routine releases memory previously returned by `sqlite3_malloc`,
    `sqlite3_malloc64`, `sqlite3_realloc`, or `sqlite3_realloc64`.
    Passing a NULL pointer to `sqlite3_free` is a harmless no-op.

    Args:
        ptr: Pointer to memory to free.
    """
    comptime if SQLITE_LINK_STATIC:
        external_call["sqlite3_free", NoneType](ptr)
    else:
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
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_msize", UInt64](ptr)
    else:
        return sqlite()._sqlite3_msize(ptr)
