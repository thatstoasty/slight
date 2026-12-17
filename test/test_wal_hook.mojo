"""Tests for `Connection.register_wal_hook` and `Connection.file()` (`sqlite3_file_control`).

WAL mode needs a real file, so these tests use a temporary directory.
"""

from harness import run_suite
from slight.checkpoint import CheckpointMode
from slight.connection import Connection
from slight.hooks import Wal
from std import tempfile
from std.pathlib import Path
from std.testing import TestSuite, assert_equal, assert_false, assert_raises, assert_true


def _wal_db(path: Path) raises -> Connection:
    var db = Connection.open(path)
    db.execute_batch("PRAGMA journal_mode=WAL; CREATE TABLE t (x INTEGER);")
    return db^


def _truncate_on_commit(mut wal: Wal) raises:
    assert_equal(wal.db_name, "main")
    assert_true(wal.pages > 0)
    _ = wal.checkpoint(CheckpointMode.truncate)


def _always_fail(mut wal: Wal) raises:
    raise Error("wal hook says no")


def _wal_frames(mut db: Connection) raises -> Int:
    # A passive checkpoint reports how many frames are in the WAL.
    return db.wal_checkpoint_v2(CheckpointMode.passive)[0]


def test_wal_hook_can_checkpoint() raises:
    with tempfile.TemporaryDirectory() as tmp:
        var db = _wal_db(Path(tmp) / "hook.db")
        db.register_wal_hook(_truncate_on_commit)
        db.execute_batch("INSERT INTO t VALUES (1)")
        # The hook truncated the WAL right after the commit.
        assert_equal(_wal_frames(db), 0)

        db.clear_wal_hook()
        db.execute_batch("INSERT INTO t VALUES (2)")
        assert_true(_wal_frames(db) > 0)


def test_raising_wal_hook_reports_error_but_commits() raises:
    with tempfile.TemporaryDirectory() as tmp:
        var db = _wal_db(Path(tmp) / "fail.db")
        db.register_wal_hook(_always_fail)
        with assert_raises():
            db.execute_batch("INSERT INTO t VALUES (1)")
        db.clear_wal_hook()
        var stmt = db.prepare("SELECT count(*) FROM t")
        assert_equal(stmt.one_column[Int](), 1)


def test_data_version_changes_on_write() raises:
    with tempfile.TemporaryDirectory() as tmp:
        var db = _wal_db(Path(tmp) / "dv.db")
        var before = db.file().data_version()
        assert_equal(db.file().data_version(), before)
        db.execute_batch("INSERT INTO t VALUES (1)")
        assert_true(db.file().data_version() != before)


def test_persist_wal() raises:
    with tempfile.TemporaryDirectory() as tmp:
        var path = Path(tmp) / "persist.db"
        var db = _wal_db(path)
        assert_false(db.file().persist_wal())
        db.file().set_persist_wal(True)
        assert_true(db.file().persist_wal())
        db.execute_batch("INSERT INTO t VALUES (1)")
        _ = db^.close()
        # With persistent WAL, closing the last connection keeps the -wal file.
        assert_true(Path(String(path) + "-wal").exists())


def test_other_file_controls() raises:
    with tempfile.TemporaryDirectory() as tmp:
        var db = _wal_db(Path(tmp) / "misc.db")
        assert_false(db.file().has_moved())
        assert_equal(db.file().reserve_bytes(), 0)
        db.file().set_chunk_size(64 * 1024)
        db.file().set_size_hint(1024 * 1024)


def test_unknown_database_raises() raises:
    var db = Connection.open_in_memory()
    with assert_raises():
        _ = db.file("nope").data_version()



def test_powersafe_overwrite_and_mmap_size() raises:
    with tempfile.TemporaryDirectory() as tmp:
        var db = _wal_db(Path(tmp) / "psow.db")
        var f = db.file()
        var initial = f.powersafe_overwrite()
        f.set_powersafe_overwrite(not initial)
        assert_equal(f.powersafe_overwrite(), not initial)
        assert_equal(f.mmap_size(), 0)  # Off unless PRAGMA mmap_size or this turns it on.
        assert_equal(f.set_mmap_size(1 << 20), 0)  # Returns the previous limit.
        assert_equal(f.mmap_size(), 1 << 20)


def test_size_limit_needs_memdb() raises:
    var plain = Connection.open_in_memory()
    with assert_raises(contains="SQLITE_NOTFOUND"):
        _ = plain.file().size_limit()

    var db = Connection.open("/size_limit", vfs=String("memdb"))
    assert_true(db.file().size_limit() > 0)
    assert_equal(db.file().set_size_limit(16384), 16384)
    assert_equal(db.file().size_limit(), 16384)
    with assert_raises(contains="SQLITE_FULL"):
        db.execute_batch(
            "CREATE TABLE t (x); WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n WHERE i < 1000)"
            " INSERT INTO t SELECT randomblob(100) FROM n;"
        )

def main() raises:
    run_suite(TestSuite.discover_tests[__functions_in_module()]())
