"""Tracing the statements a connection runs."""
from slight.sqlite3.api import sqlite
from slight.sqlite3.db import sqlite3_connection
from slight.sqlite3.types import (
    SQLITE_LINK_STATIC,
    CFunctionPointer,
    FunctionUnavailableError,
    ImmExternalPointer,
    MutExternalPointer,
)
from std.ffi import c_char, c_int, c_uint, external_call


comptime SQLITE_TRACE_STMT: c_uint = 1
"""SQLITE Trace Event: A prepared statement starts running, and each time a trigger program starts."""
comptime SQLITE_TRACE_PROFILE: c_uint = 2
"""SQLITE Trace Event: A statement finishes; the callback receives its run time in nanoseconds."""
comptime SQLITE_TRACE_ROW: c_uint = 4
"""SQLITE Trace Event: A statement produces a row of results."""
comptime SQLITE_TRACE_CLOSE: c_uint = 8
"""SQLITE Trace Event: A database connection closes."""

comptime TraceCallbackFn = def(MutExternalPointer[NoneType], ImmExternalPointer[c_char]) abi("C") thin
"""Callback type for SQLite trace callbacks."""
comptime TraceV2CallbackFn = def(
    c_uint, MutExternalPointer[NoneType], MutExternalPointer[NoneType], MutExternalPointer[NoneType]
) abi("C") thin -> c_int
"""Callback type for SQLite trace v2 callbacks."""


def sqlite3_trace(
    db: MutPointer[sqlite3_connection, _],
    xTrace: TraceCallbackFn,
    pArg: MutPointer[NoneType, _],
) raises FunctionUnavailableError -> Optional[MutExternalPointer[NoneType]]:
    """Deprecated SQL Trace Hook.

    This routine registers a callback function that is invoked at various
    times when an SQL statement is being run by `sqlite3_step`. The callback
    is passed a UTF-8 rendering of the SQL statement text as the statement
    first begins executing. This interface is deprecated; use `sqlite3_trace_v2`
    instead.

    Args:
        db: Database connection handle.
        xTrace: Trace callback function.
        pArg: User data pointer passed to callback.

    Returns:
        Previously registered user data pointer.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_trace`.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_trace", Optional[MutExternalPointer[NoneType]]](db, xTrace, pArg)
    else:
        guard case .some(func) = sqlite()._sqlite3_trace else:
            raise FunctionUnavailableError("sqlite3_trace")
        return func(db, xTrace, pArg)


def sqlite3_trace_v2(
    db: MutPointer[sqlite3_connection, _],
    uMask: c_uint,
    xCallback: Optional[CFunctionPointer[TraceV2CallbackFn]],
    pCtx: Optional[MutPointer[NoneType, _]],
) -> c_int:
    """SQL Trace Event Callbacks.

    This interface registers a callback function that is invoked to provide
    tracing and/or profiling information about the execution of SQL statements.
    The callback can be selectively enabled for different trace event types
    using the uMask parameter. This is the preferred interface for tracing
    and profiling, superseding sqlite3_trace() and sqlite3_profile().

    Args:
        db: Database connection handle.
        uMask: Bitmask of trace event types to monitor.
        xCallback: Trace callback function.
        pCtx: User data pointer passed to callback.

    Returns:
        SQLITE_OK on success, or an error code on failure.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_trace_v2", c_int](db, uMask, xCallback, pCtx)
    else:
        return sqlite()._sqlite3_trace_v2(db, uMask, xCallback, pCtx)
