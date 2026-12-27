"""Tests for 128-bit integers: `Int128` and `UInt128` are stored as 16-byte BLOBs that sort
numerically (rusqlite's `i128_blob` format), and also read from INTEGER columns."""

from harness import run_suite
from std.testing import TestSuite, assert_equal, assert_false, assert_raises

from slight import Connection


def test_always_bound_as_blob() raises:
    var db = Connection.open_in_memory()
    comptime sql = "SELECT typeof(?1) || ':' || length(?1)"
    assert_equal(db.one_column[String](sql, (Int128(5),)), "blob:16")
    assert_equal(db.one_column[String](sql, (UInt128(5),)), "blob:16")


def test_int128_round_trip_and_order() raises:
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE t (v BLOB, label TEXT)")
    var values: List[Int128] = [0, -1, -2, 1, 2, Int128.min, Int128.max]
    var labels: List[String] = ["zero", "neg_one", "neg_two", "one", "two", "min", "max"]
    for i in range(len(values)):
        _ = db.execute("INSERT INTO t VALUES (?, ?)", (values[i], labels[i]))

    var expected_labels: List[String] = ["min", "neg_two", "neg_one", "zero", "one", "two", "max"]
    var expected: List[Int128] = [Int128.min, -2, -1, 0, 1, 2, Int128.max]
    var stmt = db.prepare("SELECT v, label FROM t ORDER BY v")
    var i = 0
    for row in stmt.query():
        assert_equal(row.get[Int128](0), expected[i])
        assert_equal(row.get[String](1), expected_labels[i])
        i += 1
    assert_equal(i, 7)


def test_int128_matches_rusqlite_bytes() raises:
    var db = Connection.open_in_memory()
    comptime sql = "SELECT hex(?)"
    assert_equal(db.one_column[String](sql, (Int128(0),)), "80" + "00" * 15)
    assert_equal(db.one_column[String](sql, (Int128(-1),)), "7F" + "FF" * 15)
    assert_equal(db.one_column[String](sql, (Int128.min,)), "00" * 16)
    assert_equal(db.one_column[String](sql, (Int128.max,)), "FF" * 16)
    # A blob rusqlite wrote for 258 reads back here.
    assert_equal(db.one_column[Int128]("SELECT x'80000000000000000000000000000102'"), 258)


def test_uint128_round_trip_and_bytes() raises:
    var db = Connection.open_in_memory()
    assert_equal(db.one_column[UInt128]("SELECT ?", (UInt128.max,)), UInt128.max)
    assert_equal(db.one_column[String]("SELECT hex(?)", (UInt128(1),)), "00" * 15 + "01")
    assert_equal(db.one_column[Int]("SELECT ? < ?", (UInt128(255), UInt128(256))), 1)


def test_reads_integer_columns() raises:
    var db = Connection.open_in_memory()
    var stmt = db.prepare("SELECT -9223372036854775808, 9223372036854775807, 42")
    for row in stmt.query():
        assert_equal(row.get[Int128](0), Int128(Int64.min))
        assert_equal(row.get[Int128](1), Int128(Int64.max))
        assert_equal(row.get[UInt128](2), UInt128(42))


def test_uint128_rejects_negative_integer() raises:
    var db = Connection.open_in_memory()
    with assert_raises(contains="out_of_range"):
        _ = db.one_column[UInt128]("SELECT -1")


def test_errors() raises:
    var db = Connection.open_in_memory()
    with assert_raises(contains="invalid_blob_size"):
        _ = db.one_column[Int128]("SELECT x'0102'")
    with assert_raises(contains="expected BLOB or INTEGER"):
        _ = db.one_column[UInt128]("SELECT 'nope'")
    with assert_raises(contains="expected BLOB or INTEGER"):
        _ = db.one_column[Int128]("SELECT 1.5")


def test_null() raises:
    var db = Connection.open_in_memory()
    assert_false(Bool(db.one_column[Optional[Int128]]("SELECT NULL")))
    assert_equal(db.one_column[Int]("SELECT ? IS NULL", (Optional[Int128](None),)), 1)
    assert_equal(db.one_column[Optional[UInt128]]("SELECT ?", (Optional[UInt128](7),)).value(), 7)


def main() raises:
    run_suite(TestSuite.discover_tests[__functions_in_module()]())
