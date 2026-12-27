"""Tests for the `generate_series` table-valued function."""

from harness import run_suite
from slight.connection import Connection
from slight.vtab.series import load_module
from std.testing import TestSuite, assert_equal, assert_false, assert_raises


def _db() raises -> Connection:
    var db = Connection.open_in_memory()
    load_module(db)
    return db^


def _series(mut db: Connection, source: String) raises -> String:
    """Returns the values `source` produces, comma-separated, in the order SQLite returns them."""
    var stmt = db.prepare(String("SELECT ifnull(group_concat(value), '') FROM (SELECT value FROM ", source, ")"))
    return stmt.one_column[String]()


def test_ascending() raises:
    var db = _db()
    assert_equal(_series(db, "generate_series(1, 5)"), "1,2,3,4,5")
    assert_equal(_series(db, "generate_series(0, 100, 25)"), "0,25,50,75,100")
    assert_equal(_series(db, "generate_series(1, 10, 3)"), "1,4,7,10")
    assert_equal(_series(db, "generate_series(1, 10, 4)"), "1,5,9")
    assert_equal(_series(db, "generate_series(3, 3)"), "3")


def test_negative_step_counts_down_from_start() raises:
    var db = _db()
    assert_equal(_series(db, "generate_series(10, 1, -3)"), "10,7,4,1")
    assert_equal(_series(db, "generate_series(1, 10, -3)"), "")


def test_zero_step_null_and_empty() raises:
    var db = _db()
    assert_equal(_series(db, "generate_series(1, 4, 0)"), "1,2,3,4")
    assert_equal(_series(db, "generate_series(5, 1)"), "")
    assert_equal(_series(db, "generate_series(1, NULL)"), "")
    assert_equal(_series(db, "generate_series(NULL, 5)"), "")


def test_order_by_is_consumed() raises:
    var db = _db()
    assert_equal(_series(db, "generate_series(1, 10, 4) ORDER BY value DESC"), "9,5,1")
    assert_equal(_series(db, "generate_series(10, 1, -4) ORDER BY value"), "2,6,10")

    # The table returns rows in order itself, so SQLite doesn't add a sort step.
    var plan = db.prepare("EXPLAIN QUERY PLAN SELECT value FROM generate_series(1, 5) ORDER BY value DESC")
    for row in plan.query():
        assert_false("TEMP B-TREE" in row.get[String](3))


def test_defaults_and_limit() raises:
    var db = _db()
    # Without stop, the series runs to 4294967295; LIMIT keeps it short.
    assert_equal(_series(db, "generate_series(7) LIMIT 3"), "7,8,9")
    var stmt = db.prepare("SELECT max(value) FROM generate_series(4294967290)")
    assert_equal(stmt.one_column[Int](), 4294967295)


def test_no_overflow_at_int64_limits() raises:
    var db = _db()
    assert_equal(
        _series(db, "generate_series(9223372036854775800, 9223372036854775807, 5)"),
        "9223372036854775800,9223372036854775805",
    )
    assert_equal(
        _series(db, "generate_series(-9223372036854775806, -9223372036854775808, -1)"),
        "-9223372036854775806,-9223372036854775807,-9223372036854775808",
    )
    assert_equal(_series(db, "generate_series(-9223372036854775808, 9223372036854775807, 9223372036854775807)"), "-9223372036854775808,-1,9223372036854775806")


def test_hidden_columns() raises:
    var db = _db()
    var stmt = db.prepare("SELECT start, stop, step, value FROM generate_series(2, 8, 3) ORDER BY value")
    var seen = String()
    for row in stmt.query():
        seen += String(row.get[Int](0), "/", row.get[Int](1), "/", row.get[Int](2), "/", row.get[Int](3), ";")
    assert_equal(seen, "2/8/3/2;2/8/3/5;2/8/3/8;")


def test_join_with_arguments_from_another_table() raises:
    # SQLite first tries scanning the series before `t`, when `t.n` isn't known yet; the module
    # rejects that plan by returning False from xBestIndex, and SQLite picks the other join order.
    var db = _db()
    db.execute_batch("CREATE TABLE t(n INTEGER); INSERT INTO t VALUES (2), (3);")
    var stmt = db.prepare(
        "SELECT group_concat(n || ':' || value) FROM (SELECT t.n, s.value FROM t, generate_series(1, t.n) s)"
    )
    assert_equal(stmt.one_column[String](), "2:1,2:2,3:1,3:2,3:3")


def test_where_clause_on_hidden_columns() raises:
    var db = _db()
    assert_equal(_series(db, "generate_series WHERE start = 2 AND stop = 4"), "2,3,4")


def test_eponymous_only() raises:
    var db = _db()
    with assert_raises():
        db.execute_batch("CREATE VIRTUAL TABLE s USING generate_series")


def main() raises:
    run_suite(TestSuite.discover_tests[__functions_in_module()]())
