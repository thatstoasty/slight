"""Tests for Connection.backup / Connection.backup_to."""

from harness import run_suite
from slight.backup import Progress
from std import tempfile
from std.pathlib import Path
from std.testing import TestSuite, assert_equal, assert_raises, assert_true

from slight import Connection, Row


def test_backup_to_copies_table_contents() raises:
    """`backup_to()` should copy all rows from the source into the destination."""
    var src = Connection.open_in_memory()
    src.execute_batch("CREATE TABLE t (value INTEGER)")
    _ = src.execute("INSERT INTO t (value) VALUES (?1)", (1,))
    _ = src.execute("INSERT INTO t (value) VALUES (?1)", (2,))
    _ = src.execute("INSERT INTO t (value) VALUES (?1)", (3,))

    var dst = Connection.open_in_memory()
    src.backup_to(dst)

    def get_count(r: Row) raises -> Int:
        return r.get[Int](0)

    assert_equal(dst.one_row("SELECT COUNT(*) FROM t", get_count), 3)


def test_backup_incremental_step() raises:
    """The incremental Backup handle should copy pages a few at a time until done."""
    var src = Connection.open_in_memory()
    src.execute_batch("CREATE TABLE t (value TEXT)")
    for i in range(200):
        _ = src.execute("INSERT INTO t (value) VALUES (?1)", (String("row-") + String(i),))

    var dst = Connection.open_in_memory()
    var backup = src.backup(dst)

    var steps = 0
    try:
        while backup.step(1):
            steps += 1
            # Guard against runaway loops if step() never finishes.
            assert_true(steps < 100000)
    finally:
        backup^.finish()

    def get_count(r: Row) raises -> Int:
        return r.get[Int](0)

    assert_equal(dst.one_row("SELECT COUNT(*) FROM t", get_count), 200)
    assert_true(steps > 0)



def _no_progress_expected(p: Progress) raises:
    assert_true(p.page_count > 0)
    assert_true(p.remaining <= p.page_count)


def _stop(p: Progress) raises:
    raise Error("stopped by progress")


def test_backup_to_file_and_restore() raises:
    with tempfile.TemporaryDirectory() as tmp:
        var path = Path(tmp) / "copy.db"
        var db = Connection.open_in_memory()
        db.execute_batch(
            "CREATE TABLE t (x); WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n WHERE i < 500)"
            " INSERT INTO t SELECT randomblob(100) FROM n;"
        )
        db.backup_to_file(path, progress=_no_progress_expected)
        var restored = Connection.open_in_memory()
        restored.restore_from_file(path)
        var stmt = restored.prepare("SELECT count(*) FROM t")
        assert_equal(stmt.one_column[Int](), 500)


def test_progress_can_stop_backup() raises:
    with tempfile.TemporaryDirectory() as tmp:
        var db = Connection.open_in_memory()
        db.execute_batch("CREATE TABLE t (x); INSERT INTO t VALUES (1);")
        with assert_raises(contains="stopped by progress"):
            db.backup_to_file(Path(tmp) / "copy.db", progress=_stop)


def test_run_to_completion_reports_progress() raises:
    var source = Connection.open_in_memory()
    source.execute_batch(
        "CREATE TABLE t (x); WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n WHERE i < 500)"
        " INSERT INTO t SELECT randomblob(100) FROM n;"
    )
    var dest = Connection.open_in_memory()
    var backup = source.backup(dest)
    try:
        backup.run_to_completion(pages_per_step=5, pause_ms=0, progress=_no_progress_expected)
        assert_equal(backup.progress().remaining, 0)
    finally:
        backup^.finish()


def main() raises:
    run_suite(TestSuite.discover_tests[__functions_in_module()]())
