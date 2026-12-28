"""The deprecated profiling callback."""
from slight.sqlite3.api import sqlite
from slight.sqlite3.db import sqlite3_connection
from slight.sqlite3.types import SQLITE_LINK_STATIC, FunctionUnavailableError, ImmExternalPointer, MutExternalPointer
from std.ffi import c_char, external_call


comptime ProfileCallbackFn = def(MutExternalPointer[NoneType], ImmExternalPointer[c_char], UInt64) abi("C") thin
"""Callback type for SQLite profile callbacks."""


def sqlite3_profile(
    db: MutPointer[sqlite3_connection, _],
    xProfile: ProfileCallbackFn,
    pArg: MutPointer[NoneType, _],
) raises FunctionUnavailableError -> Optional[MutExternalPointer[NoneType]]:
    """Deprecated SQL Profile Hook.

    This routine registers a callback function that is invoked as each SQL
    statement finishes. The profile callback contains the original SQL text
    and an estimate of wall-clock time of how long that statement took to run.
    This interface is deprecated; use sqlite3_trace_v2() instead.

    Args:
        db: Database connection handle.
        xProfile: Profile callback function.
        pArg: User data pointer passed to callback.

    Returns:
        Previously registered user data pointer.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_profile`.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_profile", Optional[MutExternalPointer[NoneType]]](db, xProfile, pArg)
    else:
        guard case .some(func) = sqlite()._sqlite3_profile else:
            raise FunctionUnavailableError("sqlite3_profile")
        return func(db, xProfile, pArg)
