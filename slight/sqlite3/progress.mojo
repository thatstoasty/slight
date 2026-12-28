"""The progress handler, called periodically during long queries."""
from slight.sqlite3.api import sqlite
from slight.sqlite3.db import sqlite3_connection
from slight.sqlite3.types import SQLITE_LINK_STATIC, CFunctionPointer, FunctionUnavailableError, MutExternalPointer
from std.ffi import c_int, external_call


comptime QueryProgressCallbackFn = def(MutExternalPointer[NoneType]) abi("C") thin -> c_int
"""Callback type for SQLite query progress callbacks."""


def sqlite3_progress_handler(
    db: MutPointer[sqlite3_connection, _],
    nOps: c_int,
    xProgress: Optional[CFunctionPointer[QueryProgressCallbackFn]],
    pArg: Optional[MutPointer[NoneType, _]],
) raises FunctionUnavailableError:
    """Query Progress Callbacks.

    This routine registers a callback function that is invoked periodically
    during long running calls to sqlite3_step() for a statement on the
    database connection identified by the first argument. The progress
    callback is invoked once for every N virtual machine opcodes, where N
    is the second argument to this function. If the progress callback returns
    non-zero, the operation is interrupted.

    Args:
        db: Database connection handle.
        nOps: Invoke callback after this many virtual machine operations.
        xProgress: Progress callback function.
        pArg: User data pointer passed to callback.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_progress_handler`.
    """
    comptime if SQLITE_LINK_STATIC:
        external_call["sqlite3_progress_handler", NoneType](db, nOps, xProgress, pArg)
    else:
        guard case .some(func) = sqlite()._sqlite3_progress_handler else:
            raise FunctionUnavailableError("sqlite3_progress_handler")
        func(db, nOps, xProgress, pArg)
