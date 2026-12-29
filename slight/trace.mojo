"""Tracing, profiling, and error logging.

This module provides trace event codes, statement status counters,
and a callback-based tracing API for monitoring SQL statement execution,
profiling performance, and logging errors.

The primary entry point is `Connection.trace()`, which registers a
callback for selected trace events. The deprecated `Connection.trace()`
and `Connection.profile()` are superseded by `trace`.

See:
- https://www.sqlite.org/c3ref/trace.html
- https://www.sqlite.org/c3ref/c_trace.html
- https://www.sqlite.org/c3ref/c_stmtstatus_counter.html
"""

from slight.error import SqliteError
from slight.result import SqliteResult
from slight.sqlite3.db import sqlite3_connection, sqlite3_db_filename, sqlite3_get_autocommit
from slight.sqlite3.log import LogCallbackFn, sqlite3_config_log, sqlite3_log
from slight.sqlite3.statement import sqlite3_expanded_sql, sqlite3_sql, sqlite3_stmt, sqlite3_stmt_status
from slight.sqlite3.types import (
    _NULL_PTR,
    CFunctionPointer,
    ImmExternalPointer,
    ImmExternalStringSpan,
    MutExternalPointer,
)
from std.ffi import CStringSpan, c_char, c_int


# ── Trace event codes (bitmask) ────────────────────────────────────────


@fieldwise_init
struct TraceEventCodes(
    Equatable,
    TrivialRegisterPassable,
    Writable,
):
    """Bitmask of trace event types for `Connection.trace()`.

    Multiple codes can be combined with `|` (bitwise OR).
    """

    var value: UInt32
    """The raw bitmask value."""

    comptime stmt = Self(0x01)
    """Fires when a prepared statement first begins running, and possibly at
    other times during execution (e.g. start of a trigger subprogram)."""

    comptime profile = Self(0x02)
    """Fires when a statement finishes, providing elapsed wall-clock time."""

    comptime row = Self(0x04)
    """Fires whenever a prepared statement generates a single row of result."""

    comptime close = Self(0x08)
    """Fires when a database connection closes."""

    @staticmethod
    def all() -> Self:
        """Return a mask that enables all trace event types.

        Returns:
            A `TraceEventCodes` with `stmt`, `profile`, `row`, and `close` enabled.
        """
        return Self(0x0F)

    @staticmethod
    def empty() -> Self:
        """Return an empty mask (no events enabled).

        Returns:
            A `TraceEventCodes` with no events enabled.
        """
        return Self(0)

    def __or__(self, other: Self) -> Self:
        """Combine two masks using bitwise OR.

        Args:
            other: The other mask to combine.

        Returns:
            A new mask with all events from both operands.
        """
        return Self(self.value | other.value)

    def __and__(self, other: Self) -> Self:
        """Intersect two masks using bitwise AND.

        Args:
            other: The other mask to intersect.

        Returns:
            A new mask with only events present in both operands.
        """
        return Self(self.value & other.value)

    def __contains__(self, code: Self) -> Bool:
        """Test whether `code` is fully contained in this mask.

        Args:
            code: The event code to test.

        Returns:
            True if every bit set in `code` is also set in `self`.
        """
        return (self.value & code.value) == code.value

    def __eq__(self, other: Self) -> Bool:
        """Test equality.

        Args:
            other: The other mask.

        Returns:
            True if both masks have the same value.
        """
        return self.value == other.value

    def write_to(self, mut writer: Some[Writer]):
        """Write a human-readable representation.

        Args:
            writer: The writer to write to.
        """
        var first = True
        if TraceEventCodes.stmt in self:
            writer.write("SQLITE_TRACE_STMT")
            first = False
        if TraceEventCodes.profile in self:
            if not first:
                writer.write("|")
            writer.write("SQLITE_TRACE_PROFILE")
            first = False
        if TraceEventCodes.row in self:
            if not first:
                writer.write("|")
            writer.write("SQLITE_TRACE_ROW")
            first = False
        if TraceEventCodes.close in self:
            if not first:
                writer.write("|")
            writer.write("SQLITE_TRACE_CLOSE")
            first = False
        if first:
            writer.write("(none)")


# ── Statement status counters ──────────────────────────────────────────


enum StatementStatus(Equatable, ImplicitlyCopyable, Writable):
    """Status counters for prepared statements.

    Used with `TraceEvent.get_status()` and `Statement.get_status()`.
    Each case corresponds to a `SQLITE_STMTSTATUS_*` constant; see `code()`.
    """

    case full_scan_step
    """Number of full-scan steps taken by the virtual machine."""

    case sort
    """Number of sort operations performed."""

    case auto_index
    """Number of automatic indexes created."""

    case vm_step
    """Number of virtual machine operations executed."""

    case reprepare
    """Number of times the prepared statement has been automatically
    re-prepared."""

    case run
    """Number of times the prepared statement has been run."""

    case filter_miss
    """Number of Bloom filter misses."""

    case filter_hit
    """Number of Bloom filter hits."""

    case mem_used
    """Approximate heap memory used by the prepared statement (bytes)."""

    def code(self) -> Int32:
        """Returns the raw `SQLITE_STMTSTATUS_*` code.

        Returns:
            The integer code SQLite uses for this counter.
        """
        match self:
            case .full_scan_step:
                return 1
            case .sort:
                return 2
            case .auto_index:
                return 3
            case .vm_step:
                return 4
            case .reprepare:
                return 5
            case .run:
                return 6
            case .filter_miss:
                return 7
            case .filter_hit:
                return 8
            case .mem_used:
                return 99

    def write_to(self, mut writer: Some[Writer]):
        """Write a human-readable representation.

        Args:
            writer: The writer to write to.
        """
        match self:
            case .full_scan_step:
                writer.write("SQLITE_STMTSTATUS_FULLSCAN_STEP")
            case .sort:
                writer.write("SQLITE_STMTSTATUS_SORT")
            case .auto_index:
                writer.write("SQLITE_STMTSTATUS_AUTOINDEX")
            case .vm_step:
                writer.write("SQLITE_STMTSTATUS_VM_STEP")
            case .reprepare:
                writer.write("SQLITE_STMTSTATUS_REPREPARE")
            case .run:
                writer.write("SQLITE_STMTSTATUS_RUN")
            case .filter_miss:
                writer.write("SQLITE_STMTSTATUS_FILTER_MISS")
            case .filter_hit:
                writer.write("SQLITE_STMTSTATUS_FILTER_HIT")
            case .mem_used:
                writer.write("SQLITE_STMTSTATUS_MEMUSED")


# ── Trace event ────────────────────────────────────────────────────────


comptime TraceFn = def(TraceEvent) thin -> NoneType
"""User-provided trace callback type for `Connection.trace()`.

The callback receives a `TraceEvent` whose `event_code` indicates
which kind of event occurred. Use the accessor methods to extract
event-specific data.
"""


@fieldwise_init
struct TraceEvent:
    """A single trace event delivered to a `TraceFn` callback.

    The `event_code` field indicates which event fired. The `_p` and
    `_x` pointers carry event-specific data:

    | Event   | `_p`                   | `_x`                          |
    |---------|------------------------|-------------------------------|
    | stmt    | `sqlite3_stmt*`        | `const char*` (unexpanded SQL)|
    | profile | `sqlite3_stmt*`        | `int64*` (elapsed ns)         |
    | row     | `sqlite3_stmt*`        | (unused)                      |
    | close   | `sqlite3*`             | (unused)                      |
    """

    var event_code: UInt32
    """The trace event type (one of TraceEventCodes values)."""
    var _p: MutExternalPointer[NoneType]
    """First opaque pointer from the C callback."""
    var _x: MutExternalPointer[NoneType]
    """Second opaque pointer from the C callback."""

    # ── Event-type predicates ──

    def is_stmt(self) -> Bool:
        """True when this is a STMT event.

        Returns:
            True if the event code is SQLITE_TRACE_STMT.
        """
        return self.event_code == TraceEventCodes.stmt.value

    def is_profile(self) -> Bool:
        """True when this is a PROFILE event.

        Returns:
            True if the event code is SQLITE_TRACE_PROFILE.
        """
        return self.event_code == TraceEventCodes.profile.value

    def is_row(self) -> Bool:
        """True when this is a ROW event.

        Returns:
            True if the event code is SQLITE_TRACE_ROW.
        """
        return self.event_code == TraceEventCodes.row.value

    def is_close(self) -> Bool:
        """True when this is a CLOSE event.

        Returns:
            True if the event code is SQLITE_TRACE_CLOSE.
        """
        return self.event_code == TraceEventCodes.close.value

    # ── STMT / PROFILE / ROW accessors (statement-based events) ──

    def sql(self) -> String:
        """Return the unexpanded SQL text passed by the STMT event.

        Only valid for STMT events. For other events the result is undefined.

        Returns:
            The SQL text as a `String`.
        """
        var ptr = self._x.unsafe_bitcast[c_char]().unsafe_mut_cast[False]()
        return String(CStringSpan(unsafe_from_ptr=ptr))

    def stmt_sql(self) -> String:
        """Return the SQL text from the statement handle.

        Valid for `stmt`, `profile`, and `row` events.

        Returns:
            The statement's SQL text, or an empty string if unavailable.
        """
        var stmt = self._p.unsafe_bitcast[sqlite3_stmt]()
        guard case .some(sql) = sqlite3_sql(stmt) else:
            return ""
        return String(sql)

    def expanded_sql(self) raises SqliteError -> String:
        """Return expanded SQL (parameters substituted) from the statement.

        Valid for `stmt`, `profile`, and `row` events.

        Returns:
            The expanded SQL as a `String`.

        Raises:
            Error: If the expanded SQL string cannot be allocated due to an OOM error.
        """
        var stmt = self._p.unsafe_bitcast[sqlite3_stmt]()
        guard case .some(s) = sqlite3_expanded_sql(stmt) else:
            raise SqliteError(SqliteResult.no_mem, "")
        return String(unsafe_from_utf8_ptr=s)

    def duration_ns(self) -> Int64:
        """Return elapsed wall-clock time in nanoseconds.

        Only valid for PROFILE events. For other events the result is
        undefined.

        Returns:
            Elapsed nanoseconds as `Int64`.
        """
        return self._x.unsafe_bitcast[Int64]()[]

    def get_status(self, status: StatementStatus) -> Int32:
        """Read a statement status counter.

        Valid for `stmt`, `profile`, and `row` events.

        Args:
            status: Which counter to read.

        Returns:
            The current value of the counter.
        """
        var stmt = self._p.unsafe_bitcast[sqlite3_stmt]()
        return sqlite3_stmt_status(stmt, status.code(), 0)

    def is_autocommit(self) -> Bool:
        """Test whether the connection is in auto-commit mode.

        Only valid for CLOSE events.

        Returns:
            True if the connection is in auto-commit mode.
        """
        var db = self._p.unsafe_bitcast[sqlite3_connection]()
        return sqlite3_get_autocommit(db) != 0

    def db_filename(self) -> Optional[String]:
        """Return the filename of the main database.

        Only valid for CLOSE events.

        Returns:
            The filename, or `None` if unavailable (e.g. in-memory).
        """
        var db = self._p.unsafe_bitcast[sqlite3_connection]()
        var db_name = "main"
        guard case .some(file) = sqlite3_db_filename(db, db_name.as_c_string_span().ptr()) else:
            return None

        var s = String(unsafe_from_utf8_ptr=file)
        if s.byte_length() == 0:
            return None

        return s^


# ── C-compatible trace callback ────────────────────────────────────────


def _trace_v2_callback(
    evt: UInt32,
    ctx: MutExternalPointer[NoneType],
    p: MutExternalPointer[NoneType],
    x: MutExternalPointer[NoneType],
) abi("C") -> c_int:
    """C-compatible callback for `sqlite3_trace_v2`.

    Reconstructs the user's `TraceFn` from the `ctx` void pointer and
    invokes it with a `TraceEvent`.

    Args:
        evt: The trace event type bitmask.
        ctx: Void pointer whose address value IS the `TraceFn` pointer.
        p: First data pointer (meaning depends on event type).
        x: Second data pointer (meaning depends on event type).

    Returns:
        Always returns 0 (SQLITE_OK).
    """
    # Transmute: recover def pointer from the void pointer address value
    # (reverse of `f as *mut c_void` in Rust)
    var fn_as_int = Int(ctx)
    var callback = Pointer(to=fn_as_int).unsafe_bitcast[TraceFn]()[]
    callback(TraceEvent(evt, p, x))
    return 0


def log(err_code: Int32, var msg: String):
    """Write a message into the SQLite error log.

    The message goes to the callback set with `config_log()`, and nowhere if
    none is set. It is logged verbatim: `%` characters are not format directives.

    Args:
        err_code: An SQLite error code to associate with the message.
        msg: The log message text.
    """
    # Log through "%s" so `%` sequences in the message are not read as format directives.
    var fmt = "%s"
    sqlite3_log(err_code, fmt.as_c_string_span().ptr(), msg.as_c_string_span().ptr())


# ── Error log callback ─────────────────────────────────────────────────


comptime LogFn = def(Int32, ImmExternalStringSpan) thin -> NoneType
"""Error log callback for `config_log()`: receives the result code and the message.

The message only lives for the duration of the call; copy it to keep it.
"""


def _log_callback(arg: MutExternalPointer[NoneType], err_code: c_int, msg: ImmExternalPointer[c_char]) abi("C"):
    """C-compatible callback for `sqlite3_config(SQLITE_CONFIG_LOG, ...)`.

    Reconstructs the user's `LogFn` from the `arg` void pointer and invokes it.

    Args:
        arg: Void pointer whose address value IS the `LogFn` pointer.
        err_code: The result code associated with the message.
        msg: The NUL-terminated log message.
    """
    var fn_as_int = Int(arg)
    var callback = Pointer(to=fn_as_int).unsafe_bitcast[LogFn]()[]
    callback(err_code, StringSpan(unsafe_from_utf8=CStringSpan(unsafe_from_ptr=msg)))


def config_log(callback: LogFn) raises SqliteError:
    """Set the process-wide SQLite error log callback.

    SQLite calls `callback` with a result code and a message for each error and
    warning it logs, including the messages written with `log()`. See
    https://www.sqlite.org/errlog.html.

    This wraps `sqlite3_config(SQLITE_CONFIG_LOG, ...)`, which is not
    threadsafe: call it while no other thread uses SQLite. SQLite 3.42 and later
    accept it at any time; older versions only before SQLite is initialized,
    i.e. before the process opens its first connection. The callback must not
    call SQLite itself, and must be safe to call from any thread that uses SQLite.

    Args:
        callback: The function to call for each logged message.

    Raises:
        SqliteError: With `SQLITE_MISUSE` if the loaded SQLite is older than 3.42 and already initialized.
    """
    var fn_val = callback
    # Transmute: store the def pointer VALUE as the void pointer address.
    var arg = Pointer(to=fn_val).unsafe_bitcast[MutExternalPointer[NoneType]]()[]
    _raise_if_config_log_failed(sqlite3_config_log(CFunctionPointer[LogCallbackFn](_log_callback), arg))


def clear_config_log() raises SqliteError:
    """Remove the error log callback set with `config_log()`, turning SQLite's error log off.

    The same rules as `config_log()` apply.

    Raises:
        SqliteError: With `SQLITE_MISUSE` if the loaded SQLite is older than 3.42 and already initialized.
    """
    _raise_if_config_log_failed(sqlite3_config_log(None, _NULL_PTR))


def _raise_if_config_log_failed(result: SqliteResult) raises SqliteError:
    """Raises a `SqliteError` unless `result` is `SQLITE_OK`.

    Args:
        result: The result of `sqlite3_config(SQLITE_CONFIG_LOG, ...)`.

    Raises:
        SqliteError: If `result` is not `SQLITE_OK`.
    """
    if result != SqliteResult.ok:
        raise SqliteError(
            result,
            "sqlite3_config(SQLITE_CONFIG_LOG) failed: SQLite older than 3.42 only accepts it before initialization",
        )
