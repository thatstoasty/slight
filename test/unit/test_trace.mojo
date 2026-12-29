"""Tests for trace event codes, statement status, and trace_v2."""

from harness import run_suite
from slight.connection import Connection
from slight.trace import StatementStatus, TraceEvent, TraceEventCodes, log
from std.testing import TestSuite, assert_equal, assert_false, assert_true


# ===----------------------------------------------------------------------=== #
# test_trace_event_codes_values
#
# Verifies each TraceEventCodes variant has the expected bitmask value.
# ===----------------------------------------------------------------------=== #
def test_trace_event_codes_values() raises:
    assert_equal(Int(TraceEventCodes.stmt.value), 0x01)
    assert_equal(Int(TraceEventCodes.profile.value), 0x02)
    assert_equal(Int(TraceEventCodes.row.value), 0x04)
    assert_equal(Int(TraceEventCodes.close.value), 0x08)
    assert_equal(Int(TraceEventCodes.all().value), 0x0F)
    assert_equal(Int(TraceEventCodes.empty().value), 0)


# ===----------------------------------------------------------------------=== #
# test_trace_event_codes_ops
#
# Tests bitwise operations and containment for TraceEventCodes.
# ===----------------------------------------------------------------------=== #
def test_trace_event_codes_ops() raises:
    var combined = TraceEventCodes.stmt | TraceEventCodes.profile
    assert_equal(Int(combined.value), 0x03)

    # Containment
    assert_true(TraceEventCodes.stmt in combined)
    assert_true(TraceEventCodes.profile in combined)
    assert_false(TraceEventCodes.row in combined)
    assert_false(TraceEventCodes.close in combined)

    # AND
    var intersection = combined & TraceEventCodes.stmt
    assert_equal(Int(intersection.value), 0x01)

    # all() contains every code
    var all_codes = TraceEventCodes.all()
    assert_true(TraceEventCodes.stmt in all_codes)
    assert_true(TraceEventCodes.profile in all_codes)
    assert_true(TraceEventCodes.row in all_codes)
    assert_true(TraceEventCodes.close in all_codes)

    # Equality
    assert_true(TraceEventCodes.stmt == TraceEventCodes.stmt)
    assert_true(TraceEventCodes.stmt != TraceEventCodes.profile)


# ===----------------------------------------------------------------------=== #
# test_statement_status_values
#
# Verifies each StatementStatus variant has the expected integer value.
# ===----------------------------------------------------------------------=== #
def test_statement_status_values() raises:
    assert_equal(Int(StatementStatus.full_scan_step.code()), 1)
    assert_equal(Int(StatementStatus.sort.code()), 2)
    assert_equal(Int(StatementStatus.auto_index.code()), 3)
    assert_equal(Int(StatementStatus.vm_step.code()), 4)
    assert_equal(Int(StatementStatus.reprepare.code()), 5)
    assert_equal(Int(StatementStatus.run.code()), 6)
    assert_equal(Int(StatementStatus.filter_miss.code()), 7)
    assert_equal(Int(StatementStatus.filter_hit.code()), 8)
    assert_equal(Int(StatementStatus.mem_used.code()), 99)


# ===----------------------------------------------------------------------=== #
# test_trace_v2_stmt
#
# Verifies that a STMT trace callback fires with the correct SQL text.
# Since Mojo doesn't support closures/captured state, we use a print-based
# callback and verify the plumbing doesn't crash.
# ===----------------------------------------------------------------------=== #
def _trace_stmt_callback(event: TraceEvent) -> NoneType:
    """Callback that validates STMT events have non-empty SQL."""
    if event.is_stmt():
        var sql = event.sql()
        # stmt_sql() should return the same SQL via the statement handle
        var stmt_sql = event.stmt_sql()
        debug_assert(sql.byte_length() > 0, "STMT event SQL should not be empty")
        debug_assert(stmt_sql.byte_length() > 0, "stmt_sql() should not be empty")
    elif event.is_profile():
        var ns = event.duration_ns()
        debug_assert(ns >= 0, "duration must be non-negative")
        var sort_count = event.get_status(StatementStatus.sort)
        debug_assert(sort_count >= 0, "sort count must be non-negative")
    elif event.is_row():
        var sql = event.stmt_sql()
        debug_assert(sql.byte_length() > 0, "ROW event stmt_sql should not be empty")
    elif event.is_close():
        var autocommit = event.is_autocommit()
        # In-memory databases should be in autocommit mode when closing
        debug_assert(autocommit, "expected autocommit at close")

    return NoneType()


def test_trace_v2_stmt() raises:
    var db = Connection.open_in_memory()
    db.register_trace_function(TraceEventCodes.stmt | TraceEventCodes.profile, _trace_stmt_callback)

    # Execute some SQL to trigger STMT and PROFILE events
    db.execute_batch("CREATE TABLE t1 (id INTEGER PRIMARY KEY, name TEXT)")
    _ = db.execute("INSERT INTO t1 (id, name) VALUES (?1, ?2)", (1, "hello"))

    # Clear the trace callback
    db.clear_trace_function()

    # This should NOT trigger any trace events
    _ = db.execute("INSERT INTO t1 (id, name) VALUES (?1, ?2)", (2, "world"))


# ===----------------------------------------------------------------------=== #
# test_trace_v2_all_events
#
# Verifies trace_v2 with all event types enabled, including ROW and CLOSE.
# ===----------------------------------------------------------------------=== #
def _trace_all_callback(event: TraceEvent) -> NoneType:
    """Callback that exercises all event-type accessors."""
    if event.is_stmt():
        _ = event.sql()
    elif event.is_profile():
        _ = event.duration_ns()
    elif event.is_row():
        try:
            _ = event.expanded_sql()
        except:
            pass
    elif event.is_close():
        _ = event.is_autocommit()
        _ = event.db_filename()

    return NoneType()


def test_trace_v2_all_events() raises:
    # Open in a block so we see the CLOSE event.
    var db = Connection.open_in_memory()
    db.register_trace_function(TraceEventCodes.all(), _trace_all_callback)

    db.execute_batch("CREATE TABLE t3 (x INTEGER); INSERT INTO t3 VALUES (1)")


# ===----------------------------------------------------------------------=== #
# test_trace_v2_disable
#
# Verifies that passing None as the trace callback disables tracing.
# ===----------------------------------------------------------------------=== #
def _trace_should_not_fire(event: TraceEvent) -> NoneType:
    """This callback should never be invoked after being cleared."""
    debug_assert(False, "trace callback should not fire after being cleared")
    return NoneType()


def test_trace_v2_disable() raises:
    var db = Connection.open_in_memory()

    # Set and immediately clear
    db.register_trace_function(TraceEventCodes.all(), _trace_should_not_fire)
    db.clear_trace_function()

    # Execute SQL — should not trigger the cleared callback
    _ = db.execute("CREATE TABLE t2 (x INTEGER)")


# ===----------------------------------------------------------------------=== #
# test_log
#
# Verifies that the log() free function doesn't crash.
# ===----------------------------------------------------------------------=== #
def test_log() raises:
    # sqlite3_log writes to the error log; just verify it doesn't crash.
    var msg = "test log message from Mojo"
    log(Int32(0), msg)


def main() raises:
    run_suite(TestSuite.discover_tests[__functions_in_module()]())
