"""The deprecated memory alarm callback."""
from slight.sqlite3.api import sqlite
from slight.sqlite3.types import SQLITE_LINK_STATIC, FunctionUnavailableError, MutExternalPointer
from std.ffi import c_int, external_call


comptime MemoryAlarmCallbackFn = def(MutExternalPointer[NoneType], Int64, c_int) abi("C") thin
"""Callback type for SQLite memory alarm callbacks."""


def sqlite3_memory_alarm(
    callback: MemoryAlarmCallbackFn,
    arg: MutPointer[NoneType, _],
    n: Int64,
) raises FunctionUnavailableError -> c_int:
    """Register A Callback For Memory Allocation Events (Deprecated).

    This function was used to register a callback that would be invoked
    when memory usage exceeded a threshold. It is deprecated and may be
    removed in a future release.

    Args:
        callback: Callback function to invoke.
        arg: User data pointer passed to callback.
        n: Memory threshold in bytes.

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_memory_alarm`.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_memory_alarm", c_int](callback, arg, n)
    else:
        guard case .some(func) = sqlite()._sqlite3_memory_alarm else:
            raise FunctionUnavailableError("sqlite3_memory_alarm")
        return func(callback, arg, n)
