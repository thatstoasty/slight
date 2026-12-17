"""Tests for `Connection.set_collation_needed` and the auto-extension functions."""

from harness import run_suite
from slight.collation import CollationNeeded
from slight.connection import Connection
from slight.load_extension import cancel_auto_extension, register_auto_extension, reset_auto_extension
from slight.sqlite3.db import sqlite3_connection
from slight.sqlite3.extension import sqlite3_api_routines
from slight.sqlite3.types import ImmExternalPointer, MutExternalPointer
from std.ffi import c_char, c_int
from std.testing import TestSuite, assert_equal, assert_raises, assert_true


def _reverse(left: Span[Byte, ImmUntrackedOrigin], right: Span[Byte, ImmUntrackedOrigin]) -> Int:
    var l = String(unsafe_from_utf8=left)
    var r = String(unsafe_from_utf8=right)
    return -1 if l > r else (1 if l < r else 0)


def _define_reverse(mut request: CollationNeeded) raises:
    if request.name == "reverse":
        request.create_collation(_reverse)


def _db() raises -> Connection:
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE t (s TEXT); INSERT INTO t VALUES ('b'), ('a'), ('c');")
    return db^


def test_collation_defined_on_demand() raises:
    var db = _db()
    with assert_raises(contains="no such collation sequence"):
        _ = db.prepare("SELECT s FROM t ORDER BY s COLLATE reverse")
    db.set_collation_needed(_define_reverse)
    var stmt = db.prepare("SELECT group_concat(s) FROM (SELECT s FROM t ORDER BY s COLLATE reverse)")
    assert_equal(stmt.one_column[String](), "c,b,a")


def test_unhandled_collation_still_fails() raises:
    var db = _db()
    db.set_collation_needed(_define_reverse)
    with assert_raises(contains="no such collation sequence: other"):
        _ = db.prepare("SELECT s FROM t ORDER BY s COLLATE other")


def test_clear_collation_needed() raises:
    var db = _db()
    db.set_collation_needed(_define_reverse)
    db.clear_collation_needed()
    with assert_raises(contains="no such collation sequence"):
        _ = db.prepare("SELECT s FROM t ORDER BY s COLLATE reverse")


def _failing_extension(
    db: MutExternalPointer[sqlite3_connection],
    err: MutExternalPointer[MutExternalPointer[c_char]],
    api: ImmExternalPointer[sqlite3_api_routines],
) abi("C") -> c_int:
    return 1  # SQLITE_ERROR: makes opening a connection fail, proving the entry point ran.


def test_auto_extension_runs_on_open() raises:
    register_auto_extension(_failing_extension)
    try:
        with assert_raises():
            _ = Connection.open_in_memory()
    finally:
        assert_true(cancel_auto_extension(_failing_extension))
    _ = Connection.open_in_memory()
    # Cancelling an entry point that isn't registered reports False.
    assert_equal(cancel_auto_extension(_failing_extension), False)


def test_reset_auto_extension() raises:
    register_auto_extension(_failing_extension)
    reset_auto_extension()
    _ = Connection.open_in_memory()


def main() raises:
    run_suite(TestSuite.discover_tests[__functions_in_module()]())
