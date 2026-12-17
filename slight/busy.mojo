"""Busy handler (when the database is locked).

This module provides the busy handler callback type and the C-compatible
callback wrapper used to bridge user-defined Mojo functions to the SQLite
`sqlite3_busy_handler()` API.
"""

from slight.sqlite3.busy import BusyHandlerFn
from slight.sqlite3.types import MutExternalPointer
from std.ffi import c_int


def _busy_handler_callback(p_arg: MutExternalPointer[NoneType], count: c_int) abi("C") -> c_int:
    """C-compatible busy handler callback that delegates to a Mojo function.

    This function is passed as the callback to `sqlite3_busy_handler()`.
    It reconstructs the user's `BusyHandlerFn` from the `p_arg` void pointer
    and invokes it with the retry count.

    Args:
        p_arg: Void pointer whose address value IS the `BusyHandlerFn` pointer.
        count: Number of times the busy handler has been invoked for this event.

    Returns:
        Non-zero to retry, zero to return SQLITE_BUSY.
    """
    var fn_as_int = Int(p_arg)
    var handler = Pointer(to=fn_as_int).unsafe_bitcast[BusyHandlerFn]()[]
    return c_int(handler(Int32(count)))
