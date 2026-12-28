"""Being notified when a shared-cache lock is released."""
from slight.sqlite3.api import sqlite
from slight.sqlite3.db import sqlite3_connection
from slight.sqlite3.types import SQLITE_LINK_STATIC, FunctionUnavailableError, MutExternalPointer
from std.ffi import c_int, external_call


comptime UnlockNotifyCallbackFn = def(MutExternalPointer[MutExternalPointer[NoneType]], c_int) abi("C") thin
"""Callback type for SQLite unlock notify callbacks."""


def sqlite3_unlock_notify(
    pBlocked: MutPointer[sqlite3_connection, _],
    xNotify: UnlockNotifyCallbackFn,
    pNotifyArg: MutPointer[NoneType, _],
) raises FunctionUnavailableError -> c_int:
    """Unlock Notification.

    This routine registers a callback function that is invoked when a
    database connection that is currently blocked waiting for a lock
    becomes unblocked. This is useful for implementing custom deadlock
    detection and resolution strategies in multi-threaded applications.

    This interface is only available if SQLite is compiled with the
    SQLITE_ENABLE_UNLOCK_NOTIFY preprocessor symbol defined.

    Args:
        pBlocked: Database connection that may be blocked.
        xNotify: Callback function to invoke when unblocked.
        pNotifyArg: User data pointer passed to callback.

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_unlock_notify`.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_unlock_notify", c_int](pBlocked, xNotify, pNotifyArg)
    else:
        guard case .some(func) = sqlite()._sqlite3_unlock_notify else:
            raise FunctionUnavailableError("sqlite3_unlock_notify")
        return func(pBlocked, xNotify, pNotifyArg)
