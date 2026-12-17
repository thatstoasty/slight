"""Tests for Connection.serialize / Connection.deserialize."""

from harness import run_suite
from std import os
from std.os.path import join
from std.tempfile import mkdtemp
from std.testing import TestSuite, assert_equal, assert_false, assert_raises, assert_true

from slight import Connection, Row


def test_serialize_returns_nonempty_buffer() raises:
    """A file-backed database with a table should serialize to a non-empty buffer."""
    # A fresh file per run: a fixed path would keep table `x` between runs and fail the CREATE.
    var dir = mkdtemp()
    var path = join(dir, "serialize.db")
    var db = Connection.open(path)
    db.execute_batch("CREATE TABLE x AS SELECT 'data'")
    var data = db.serialize()
    assert_true(len(data) > 0)
    _ = db^.close()
    os.remove(path)
    os.rmdir(dir)


def test_deserialize_round_trip() raises:
    """Deserializing a serialized database should reproduce its contents."""
    var src = Connection.open_in_memory()
    src.execute_batch("CREATE TABLE x AS SELECT 'data'")
    var data = src.serialize()

    var dst = Connection.open_in_memory()
    dst.deserialize(data.as_bytes())

    def get_value(r: Row) raises -> String:
        return r.get[String](0)

    assert_equal(dst.one_row("SELECT * FROM x", get_value), "data")


def test_deserialize_allows_writes_by_default() raises:
    """A deserialized database should be writable unless read_only is set."""
    var src = Connection.open_in_memory()
    src.execute_batch("CREATE TABLE t (value INTEGER)")
    var data = src.serialize()

    var dst = Connection.open_in_memory()
    dst.deserialize(data.as_bytes())
    _ = dst.execute("INSERT INTO t (value) VALUES (?1)", (1,))

    def get_count(r: Row) raises -> Int:
        return r.get[Int](0)

    assert_equal(dst.one_row("SELECT COUNT(*) FROM t", get_count), 1)


def test_deserialize_read_only_rejects_writes() raises:
    """A deserialized database opened with read_only=True should reject writes."""
    var src = Connection.open_in_memory()
    src.execute_batch("CREATE TABLE t (value INTEGER)")
    var data = src.serialize()

    var dst = Connection.open_in_memory()
    dst.deserialize(data.as_bytes(), read_only=True)

    with assert_raises():
        _ = dst.execute("INSERT INTO t (value) VALUES (?1)", (1,))


def test_deserialize_empty_database() raises:
    """Deserializing an empty (no-table) database should succeed."""
    var src = Connection.open_in_memory()
    var data = src.serialize()

    var dst = Connection.open_in_memory()
    dst.deserialize(data.as_bytes())


def test_serialize_is_independent_copy() raises:
    """Mutating the source database after serializing should not affect the
    already-serialized buffer or a database deserialized from it."""
    var src = Connection.open_in_memory()
    src.execute_batch("CREATE TABLE t (value INTEGER); INSERT INTO t VALUES (1);")
    var data = src.serialize()

    _ = src.execute("INSERT INTO t (value) VALUES (?1)", (2,))

    var dst = Connection.open_in_memory()
    dst.deserialize(data.as_bytes())

    def get_count(r: Row) raises -> Int:
        return r.get[Int](0)

    assert_equal(dst.one_row("SELECT COUNT(*) FROM t", get_count), 1)


def test_no_copy_returns_none_for_plain_in_memory_database() raises:
    """A plain in-memory database isn't one contiguous buffer, so SQLite can't avoid a copy."""
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE t (value INTEGER)")
    assert_false(db.unsafe_serialize_no_copy())


def test_no_copy_matches_serialize_after_deserialize() raises:
    """A deserialized database is one buffer: the no-copy view equals a copied serialization."""
    var src = Connection.open_in_memory()
    src.execute_batch("CREATE TABLE t (value INTEGER); INSERT INTO t VALUES (1), (2);")
    var data = src.serialize()

    var db = Connection.open_in_memory()
    db.deserialize(data.as_bytes())
    var copy = db.serialize()
    var view = db.unsafe_serialize_no_copy()
    assert_true(view)
    assert_equal(len(view.value()), len(copy))
    assert_true(view.value() == copy.as_bytes())


def test_no_copy_view_round_trips() raises:
    """The no-copy view can be deserialized into another connection, which copies it."""
    var src = Connection.open_in_memory()
    src.execute_batch("CREATE TABLE t (value INTEGER); INSERT INTO t VALUES (7);")
    var data = src.serialize()

    var db = Connection.open_in_memory()
    db.deserialize(data.as_bytes())
    var dst = Connection.open_in_memory()
    dst.deserialize(db.unsafe_serialize_no_copy().value())

    def get_value(r: Row) raises -> Int:
        return r.get[Int](0)

    assert_equal(dst.one_row("SELECT value FROM t", get_value), 7)


def main() raises:
    run_suite(TestSuite.discover_tests[__functions_in_module()]())
