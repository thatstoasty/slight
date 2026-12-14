"""[Unlock Notification](http://sqlite.org/unlock_notify.html).

This module provides the unlock-notify mechanism for SQLite shared-cache mode.
When a connection receives `SQLITE_LOCKED` due to shared-cache contention,
`wait_for_unlock_notify` can be used to block until the lock holder commits
or rolls back, then retry the operation.

Note: Mojo does not currently have Mutex/Condvar, so this implementation uses
a simple spin-wait with `sleep` instead of condition-variable signaling.
"""

from std.atomic import Atomic
from std.ffi import c_int

from slight.ffi.types import (
    MutExternalPointer,
)


def _unlock_notify_cb(
    ap_arg: MutPointer[MutExternalPointer[NoneType], MutUntrackedOrigin],
    n_arg: c_int,
) abi("C"):
    """C-compatible unlock-notify callback.

    Called by SQLite when the blocking connection's transaction is finished.
    Iterates over each notification argument and sets its fired flag. This may run on
    another thread than the waiter, so the flag is atomic.

    Args:
        ap_arg: Array of opaque pointers, each pointing to an `Atomic[UInt8]` flag.
        n_arg: Number of entries in the array.
    """
    for i in range(Int(n_arg)):
        ap_arg[unsafe_offset=i].unsafe_bitcast[Atomic[UInt8]]()[].store(1)
