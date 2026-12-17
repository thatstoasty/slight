"""Tests for the `vtablog` virtual table (`slight.vtab.vtablog`).

vtablog prints every call SQLite makes to it, so running this file also shows the call log.
The assertions check what the table returns and which arguments it accepts.
"""

from harness import run_suite
from slight.connection import Connection
from std.testing import TestSuite, assert_equal, assert_raises

from slight.vtab import vtablog


def _db() raises -> Connection:
    var db = Connection.open_in_memory()
    vtablog.load_module(db)
    db.execute_batch("CREATE VIRTUAL TABLE temp.log USING vtablog(schema='CREATE TABLE x(a, b, c)', rows=3)")
    return db^


def test_scan() raises:
    var db = _db()
    var stmt = db.prepare("SELECT group_concat(rowid || a || b || c, ' ') FROM log")
    assert_equal(stmt.one_column[String](), "0a0b0c0 1a1b1c1 2a2b2c2")


def test_writes_are_logged_but_change_nothing() raises:
    var db = _db()
    assert_equal(db.execute("DELETE FROM log WHERE a = ?1", ("a1",)), 1)
    assert_equal(db.execute("INSERT INTO log (a, b, c) VALUES (?1, ?2, ?3)", ("a", "b", "c")), 1)
    assert_equal(db.last_insert_row_id(), 3)  # vtablog reports `rows` as the new rowid.
    assert_equal(db.execute("UPDATE log SET b = ?1, c = ?2 WHERE a = ?3", ("bn", "cn", "a1")), 1)
    assert_equal(db.execute("UPDATE log SET b = '' WHERE a IN (?1, ?2)", ("a1", "a2")), 2)
    var stmt = db.prepare("SELECT count(*) FROM log")
    assert_equal(stmt.one_column[Int](), 3)


def test_transaction() raises:
    var db = _db()
    db.execute_batch("BEGIN; INSERT INTO log (a) VALUES (1); ROLLBACK;")
    db.execute_batch("BEGIN; INSERT INTO log (a) VALUES (1); COMMIT;")


def test_default_rows_and_drop() raises:
    var db = Connection.open_in_memory()
    vtablog.load_module(db)
    db.execute_batch("CREATE VIRTUAL TABLE t USING vtablog(schema='CREATE TABLE x(v)')")
    var count = db.prepare("SELECT count(*) FROM t")
    assert_equal(count.one_column[Int](), 10)
    db.execute_batch("DROP TABLE t")


def test_invalid_arguments() raises:
    var db = Connection.open_in_memory()
    vtablog.load_module(db)
    with assert_raises(contains="no schema defined"):
        db.execute_batch("CREATE VIRTUAL TABLE t USING vtablog(rows=3)")
    with assert_raises(contains="more than one 'schema' argument"):
        db.execute_batch("CREATE VIRTUAL TABLE t USING vtablog(schema='CREATE TABLE x(a)', schema='CREATE TABLE x(b)')")
    with assert_raises(contains="invalid 'rows' argument 'many'"):
        db.execute_batch("CREATE VIRTUAL TABLE t USING vtablog(schema='CREATE TABLE x(a)', rows=many)")
    with assert_raises(contains="unrecognized argument 'colour'"):
        db.execute_batch("CREATE VIRTUAL TABLE t USING vtablog(schema='CREATE TABLE x(a)', colour=red)")


def main() raises:
    run_suite(TestSuite.discover_tests[__functions_in_module()]())
