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
from std.utils.lock import SpinWaiter

from slight.c.types import (
    MutExternalPointer,
    SQLITE_LOCKED,
    SQLITE_LOCKED_SHAREDCACHE,
    SQLITE_OK,
    sqlite3_connection,
)
from slight.api import sqlite_ffi
from slight.result import SqliteResult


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


def is_locked[conn_origin: ImmOrigin, //](db: ImmPointer[sqlite3_connection, conn_origin], rc: SqliteResult) -> Bool:
    """Check whether a result code indicates shared-cache lock contention.

    Args:
        db: The database connection handle.
        rc: The result code returned by a recent SQLite API call.

    Returns:
        True if the error is SQLITE_LOCKED due to shared-cache contention.
    """
    if rc == SQLITE_LOCKED_SHAREDCACHE:
        return True
    return rc.value & 0xFF == SQLITE_LOCKED and sqlite_ffi()[].extended_errcode(db) == SqliteResult.LOCKED_SHAREDCACHE


def wait_for_unlock_notify[
    conn_origin: MutOrigin, //
](db: MutPointer[sqlite3_connection, conn_origin],) -> SqliteResult:
    """Block until an unlock-notify callback fires, then return SQLITE_OK.

    This function registers for an unlock-notify callback via
    `sqlite3_unlock_notify()`, then spins (with short sleeps) until the
    callback sets the fired flag to True.

    If `sqlite3_unlock_notify()` returns an error (e.g. SQLITE_LOCKED
    indicating potential deadlock), that error code is returned immediately
    and the caller should roll back the current transaction.

    Args:
        db: The blocked database connection handle.

    Returns:
        SQLITE_OK after the notification fires, or an error code if
        registering the notification fails. Returns SQLITE_LOCKED_SHAREDCACHE
        if the loaded libsqlite3 does not provide `sqlite3_unlock_notify`.
    """
    # Set from `_unlock_notify_cb`, possibly on another thread, while this one polls it.
    var fired = Atomic[UInt8](0)
    var notify_arg = Pointer(to=fired).unsafe_bitcast[NoneType]()

    var rc: SqliteResult
    try:
        rc = sqlite_ffi()[].unlock_notify(
            db,
            _unlock_notify_cb,
            notify_arg,
        )
    except:
        # Without `sqlite3_unlock_notify` there is no way to wait, so report the lock as-is.
        return SqliteResult.LOCKED_SHAREDCACHE
    debug_assert(
        rc == SQLITE_LOCKED or rc == SQLITE_LOCKED_SHAREDCACHE or rc == SQLITE_OK,
        "unexpected result from sqlite3_unlock_notify",
    )
    if rc == SqliteResult.OK:
        var waiter = SpinWaiter()
        while fired.load() == 0:
            waiter.wait()

    return rc
