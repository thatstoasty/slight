"""The busy handler and busy timeout."""
from slight.sqlite3.api import sqlite
from slight.sqlite3.db import sqlite3_connection
from slight.sqlite3.types import SQLITE_LINK_STATIC, MutExternalPointer
from std.ffi import c_int, external_call


comptime BusyHandlerFn = def(c_int) abi("C") thin -> Bool
"""A busy handler callback function.

The argument is the number of times the busy handler has been invoked
previously for the same locking event. Return `True` to retry,
`False` to stop retrying (which causes `SQLITE_BUSY` to be returned).
"""
comptime BusyHandlerCallbackFn = def(MutExternalPointer[NoneType], c_int) abi("C") thin -> c_int
"""A busy handler callback function.

The argument is the number of times the busy handler has been invoked
previously for the same locking event. Return `True` to retry,
`False` to stop retrying (which causes `SQLITE_BUSY` to be returned).
"""


def sqlite3_busy_handler(
    db: MutPointer[sqlite3_connection, _],
    callback: BusyHandlerCallbackFn,
    arg: MutPointer[NoneType, _],
) -> c_int:
    """Register A Callback To Handle SQLITE_BUSY Errors.

    This routine sets a callback function that might be invoked with the
    user data pointer, any time a table in a database is busy. The callback
    function can sleep, or take other action, to wait for the table to become
    available. If the busy callback returns 0, then no additional attempts
    are made to access the database and SQLITE_BUSY is returned.

    Args:
        db: Database connection handle.
        callback: Function to call when a table is busy.
        arg: User data pointer passed to callback.

    Returns:
        SQLITE_OK on success, or an error code on failure.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_busy_handler", c_int](db, callback, arg)
    else:
        return sqlite()._sqlite3_busy_handler(db, callback, arg)


def sqlite3_busy_timeout(db: MutPointer[sqlite3_connection, _], ms: c_int) -> c_int:
    """Set A Busy Timeout.

    This routine sets a busy handler that sleeps for a specified amount of
    time when a table is locked. The handler will sleep multiple times until
    at least "ms" milliseconds of sleeping have accumulated. After at least
    "ms" milliseconds of sleeping, the handler returns 0 which causes
    sqlite3_step() to return SQLITE_BUSY.

    Calling this routine with an argument less than or equal to zero turns
    off all busy handlers.

    Args:
        db: Database connection handle.
        ms: Maximum time to wait in milliseconds.

    Returns:
        SQLITE_OK on success, or an error code on failure.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_busy_timeout", c_int](db, ms)
    else:
        return sqlite()._sqlite3_busy_timeout(db, ms)
