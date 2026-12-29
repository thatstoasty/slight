"""Tests for the experimental `Cursor` API.

The compile-time guarantees (a view can't outlive the row it came from) can't be
tested from inside a passing program; these cover the runtime behavior.
"""
from harness import run_suite
from slight.connection import Connection
from std.testing import TestSuite, assert_equal, assert_false, assert_raises

from slight.experimental import Cursor


def _db() raises -> Connection:
    var db = Connection.open_in_memory()
    db.execute_batch(
        """
        CREATE TABLE users (id INTEGER PRIMARY KEY, name TEXT NOT NULL);
        INSERT INTO users (id, name) VALUES (1, 'ada'), (2, 'grace'), (3, 'edsger');
        """
    )
    return db^


def test_cursor_reads_every_row() raises:
    var db = _db()
    var names = List[String]()
    var cursor = db.cursor("SELECT id, name FROM users ORDER BY id")
    while cursor.has_row():
        var current = cursor^
        assert_equal(current.get[Int](0), len(names) + 1)
        names.append(current.get[String](1))
        cursor = current^.next()
    assert_equal(names, ["ada", "grace", "edsger"])


def test_cursor_binds_params() raises:
    var db = _db()
    var cursor = db.cursor("SELECT name FROM users WHERE id > ?1 ORDER BY id", (1,))
    assert_equal(cursor.get[String](0), "grace")
    cursor = cursor^.next()
    assert_equal(cursor.get[String](0), "edsger")
    cursor = cursor^.next()
    assert_false(cursor.has_row())


def test_cursor_row_views_borrow_the_cursor() raises:
    var db = _db()
    var cursor = db.cursor("SELECT name FROM users WHERE id = 2")
    var row = cursor.row()
    assert_equal(row.unsafe_get_ref(0).unsafe_as_string_span(), "grace")


def test_empty_result_has_no_row() raises:
    var db = _db()
    var cursor = db.cursor("SELECT name FROM users WHERE id = 99")
    assert_false(cursor.has_row())
    with assert_raises(contains="QueryReturnedNoRows"):
        _ = cursor.row()


def test_next_past_the_end_does_not_rerun_the_query() raises:
    var db = _db()
    var cursor = db.cursor("SELECT id FROM users WHERE id = 1")
    cursor = cursor^.next()
    assert_false(cursor.has_row())
    cursor = cursor^.next()
    assert_false(cursor.has_row())


def test_into_statement_resets_for_reuse() raises:
    var db = _db()
    var stmt = db.prepare("SELECT name FROM users WHERE id = ?1")
    var cursor = stmt^.cursor((1,))
    assert_equal(cursor.get[String](0), "ada")

    # Stop partway through: the statement comes back reset and can run again.
    stmt = cursor^.into_statement()
    var again = Cursor(stmt^, (3,))
    assert_equal(again.get[String](0), "edsger")
    stmt = again^.into_statement()
    var names = List[String]()
    for row in stmt.query((2,)):
        names.append(row.get[String](0))
    assert_equal(names, ["grace"])


def test_cursor_column_metadata() raises:
    var db = _db()
    var cursor = db.cursor("SELECT id, name AS user_name FROM users")
    assert_equal(cursor.column_count(), 2)
    assert_equal(cursor.column_name(1), "user_name")


def test_cursor_error_from_first_step() raises:
    var db = _db()
    # abs() of the smallest integer overflows when the first row is computed.
    with assert_raises(contains="integer overflow"):
        _ = db.cursor("SELECT abs(-9223372036854775808)")



def test_rows_iterates_every_row() raises:
    var db = _db()
    var cursor = db.cursor("SELECT name FROM users ORDER BY id")
    var names = List[String]()
    for row in cursor.rows():
        names.append(row.get[String](0))
    cursor.raise_if_error()
    assert_equal(names, ["ada", "grace", "edsger"])
    assert_false(cursor.has_row())


def test_rows_starts_at_the_current_row() raises:
    var db = _db()
    var cursor = db.cursor("SELECT name FROM users ORDER BY id")
    cursor = cursor^.next()
    var names = List[String]()
    for row in cursor.rows():
        names.append(row.get[String](0))
    assert_equal(names, ["grace", "edsger"])


def test_rows_after_break_keeps_the_statement() raises:
    var db = _db()
    var cursor = db.cursor("SELECT name FROM users ORDER BY id")
    for row in cursor.rows():
        assert_equal(row.get[String](0), "ada")
        break
    # The cursor is still on the row the loop stopped at.
    assert_equal(cursor.get[String](0), "ada")
    var stmt = cursor^.into_statement()
    var again = stmt^.cursor()
    assert_equal(again.get[String](0), "ada")


def test_rows_error_is_raised_after_the_loop() raises:
    var db = _db()
    # abs() of the smallest integer overflows on the second row.
    var cursor = db.cursor("SELECT abs(column1) FROM (VALUES (1), (-9223372036854775808))")
    var seen = 0
    for row in cursor.rows():
        assert_equal(row.get[Int](0), 1)
        seen += 1
    assert_equal(seen, 1)
    assert_false(cursor.has_row())
    with assert_raises(contains="integer overflow"):
        cursor.raise_if_error()

    # Unlike `next()`, the error doesn't finalize the statement.
    var stmt = cursor^.into_statement()
    var again = stmt^.cursor()
    assert_equal(again.get[Int](0), 1)


def test_rows_on_an_empty_result() raises:
    var db = _db()
    var cursor = db.cursor("SELECT name FROM users WHERE id = 99")
    var seen = 0
    for _ in cursor.rows():
        seen += 1
    assert_equal(seen, 0)


def main() raises:
    run_suite(TestSuite.discover_tests[__functions_in_module()]())
