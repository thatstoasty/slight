"""Types read out of a column: what each accepts, and what it rejects.

Integers, floats, text and blobs are also covered by `test_property_round_trip.mojo` and `test_statement.mojo`.
"""
from harness import run_suite
from slight.types.value import Value
from std.math import isnan
from std.memory import ArcPointer, OwnedPointer, bitcast
from std.testing import TestSuite, assert_equal, assert_false, assert_raises, assert_true
from std.utils.numerics import inf

from slight import Connection


def test_codepoint() raises:
    var db = Connection.open_in_memory()
    for text in ["a", "é", "😀"]:
        # `unicode()` is SQLite's own conversion, so this doesn't only compare slight with itself.
        assert_equal(String(db.one_column[Codepoint]("SELECT unicode(?1)", (String(text),))), String(text))
    var codepoint = Codepoint("é")
    assert_true(db.one_column[Codepoint]("SELECT ?1", (codepoint,)) == codepoint)


def test_codepoint_rejects_invalid_numbers() raises:
    """Negative, past the last codepoint, a surrogate, and one that would wrap to `a` in 32 bits."""
    var db = Connection.open_in_memory()
    for sql in ["SELECT -1", "SELECT 0x110000", "SELECT 0xD800", "SELECT 0x100000061"]:
        with assert_raises(contains="out_of_range"):
            _ = db.one_column[Codepoint](String(sql))
    with assert_raises(contains="value is TEXT"):
        _ = db.one_column[Codepoint]("SELECT 'a'")


def test_value_keeps_the_storage_class() raises:
    var db = Connection.open_in_memory()
    match db.one_column[Value]("SELECT NULL"):
        case .null():
            pass
        case _:
            raise Error("expected null")
    match db.one_column[Value]("SELECT 9223372036854775807"):
        case .integer(value):
            assert_equal(value, Int64.max)
        case _:
            raise Error("expected an integer")
    match db.one_column[Value]("SELECT 5.0"):
        case .real(value):
            assert_equal(value, 5.0)
        case _:
            raise Error("expected a real")
    match db.one_column[Value]("SELECT '5'"):
        case .text(value):
            assert_equal(value, "5")
        case _:
            raise Error("expected text")
    match db.one_column[Value]("SELECT x'0001'"):
        case .blob(value):
            assert_equal(value, [Byte(0), Byte(1)])
        case _:
            raise Error("expected a blob")


def test_value_outlives_its_row() raises:
    """SQLite reuses a row's memory on the next step, so a `Value` must have copied it."""
    var db = Connection.open_in_memory()
    var stmt = db.prepare("SELECT 'first, long enough for the heap' UNION ALL SELECT 'other, long enough for the heap'")
    var values = List[Value]()
    for row in stmt.query():
        values.append(row.get[Value](0))
    assert_equal(String(values[0]), "first, long enough for the heap")
    assert_equal(String(values[1]), "other, long enough for the heap")


def test_pointers() raises:
    var db = Connection.open_in_memory()
    assert_equal(db.one_column[OwnedPointer[Int]]("SELECT 5")[], 5)
    assert_equal(db.one_column[ArcPointer[Int]]("SELECT 5")[], 5)
    var text = String("long enough that it has to be heap allocated")
    assert_equal(db.one_column[OwnedPointer[String]]("SELECT ?1", (OwnedPointer(text),))[], text)
    assert_equal(db.one_column[ArcPointer[String]]("SELECT ?1", (ArcPointer(text),))[], text)


def test_pointers_and_null() raises:
    var db = Connection.open_in_memory()
    assert_false(Bool(db.one_column[Optional[ArcPointer[Int]]]("SELECT NULL")))
    assert_false(Bool(db.one_column[ArcPointer[Optional[Int]]]("SELECT NULL")[]))
    with assert_raises(contains="value is NULL"):
        _ = db.one_column[ArcPointer[Int]]("SELECT NULL")
    with assert_raises(contains="value is TEXT"):
        _ = db.one_column[OwnedPointer[Int]]("SELECT 'a'")


def test_byte_array() raises:
    var db = Connection.open_in_memory()
    var bytes: Array[Byte, 4] = [0, 1, 254, 255]
    var read = db.one_column[Array[Byte, 4]]("SELECT ?1", (bytes.copy(),))
    for i in range(4):
        assert_equal(read[i], bytes[i])
    assert_equal(len(db.one_column[Array[Byte, 0]]("SELECT x''")), 0)


def test_byte_array_needs_the_exact_size() raises:
    var db = Connection.open_in_memory()
    for sql in ["SELECT x'000102'", "SELECT x'0001020304'", "SELECT x''"]:
        with assert_raises(contains="invalid_blob_size"):
            _ = db.one_column[Array[Byte, 4]](String(sql))
    with assert_raises(contains="value is TEXT"):
        _ = db.one_column[Array[Byte, 4]]("SELECT 'abcd'")


def test_scalar_bool() raises:
    var db = Connection.open_in_memory()
    assert_true(Bool(db.one_column[Scalar[DType.bool]]("SELECT 1")))
    assert_false(Bool(db.one_column[Scalar[DType.bool]]("SELECT 0")))


def test_256_bit_integers() raises:
    comptime I = Scalar[DType.int256]
    comptime U = Scalar[DType.uint256]
    var db = Connection.open_in_memory()
    assert_equal(db.one_column[I]("SELECT ?1", (I(Int64.min),)), I(Int64.min))
    assert_equal(db.one_column[I]("SELECT ?1", (I(Int64.max),)), I(Int64.max))
    assert_equal(db.one_column[U]("SELECT ?1", (U(Int64.max),)), U(Int64.max))
    with assert_raises(contains="out_of_range(-1)"):
        _ = db.one_column[U]("SELECT -1")


def _check_every_float8[dtype: DType](mut db: Connection) raises:
    """There are only 256 values, so write and read them all."""
    var stmt = db.prepare("SELECT ?1")
    for bits in range(256):
        var value = bitcast[dtype](UInt8(bits))
        for row in stmt.query((value,)):
            if isnan(Float64(value)):
                assert_true(row.get[Optional[Scalar[dtype]]](0) is None)
            else:
                assert_equal(bitcast[DType.uint8](row.get[Scalar[dtype]](0)), UInt8(bits))


def test_every_float8_round_trips() raises:
    """Includes the zeros, subnormals and, for `float8_e5m2`, the infinities."""
    var db = Connection.open_in_memory()
    _check_every_float8[DType.float8_e4m3fn](db)
    _check_every_float8[DType.float8_e4m3fnuz](db)
    _check_every_float8[DType.float8_e5m2](db)
    _check_every_float8[DType.float8_e5m2fnuz](db)
    _check_every_float8[DType.float8_e8m0fnu](db)


def _check_float8_rejects[dtype: DType](mut db: Connection, sql: String) raises:
    with assert_raises(contains="does not fit"):
        _ = db.one_column[Scalar[dtype]](sql)


def test_float8_rejects_what_does_not_fit() raises:
    """Mojo's cast would clamp these to the largest finite value."""
    var db = Connection.open_in_memory()
    _check_float8_rejects[DType.float8_e4m3fn](db, "SELECT 1e6")
    _check_float8_rejects[DType.float8_e4m3fnuz](db, "SELECT -1e6")
    _check_float8_rejects[DType.float8_e5m2](db, "SELECT 1e6")
    _check_float8_rejects[DType.float8_e5m2fnuz](db, "SELECT 1e6")
    # These have no infinity.
    _check_float8_rejects[DType.float8_e4m3fn](db, "SELECT 9e999")
    _check_float8_rejects[DType.float8_e5m2fnuz](db, "SELECT -9e999")
    # Only positive powers of two.
    _check_float8_rejects[DType.float8_e8m0fnu](db, "SELECT 0.0")
    _check_float8_rejects[DType.float8_e8m0fnu](db, "SELECT -2.0")
    _check_float8_rejects[DType.float8_e8m0fnu](db, "SELECT 1e39")


def _check_float_overflow[dtype: DType](mut db: Connection, too_large: Float64) raises where dtype.is_floating_point():
    comptime T = Scalar[dtype]
    for value in [too_large, -too_large, Float64.max_finite, Float64.min_finite]:
        with assert_raises(contains="does not fit"):
            _ = db.one_column[T]("SELECT ?1", (value,))
    # An infinity that was stored as one is not an overflow.
    assert_equal(db.one_column[T]("SELECT 9e999"), inf[dtype]())
    assert_equal(db.one_column[T]("SELECT -9e999"), -inf[dtype]())
    # The largest value, and a number just above it that rounds to it.
    var largest = Float64(T.max_finite)
    assert_equal(db.one_column[T]("SELECT ?1", (largest,)), T.max_finite)
    assert_equal(db.one_column[T]("SELECT ?1", (largest * (1 + 1e-12),)), T.max_finite)
    # Too small to represent is a loss of precision, as for 0.1, not an overflow.
    assert_equal(db.one_column[T]("SELECT 1e-300"), T(0))


def test_float_overflow_raises() raises:
    var db = Connection.open_in_memory()
    _check_float_overflow[DType.float16](db, 70000.0)
    _check_float_overflow[DType.bfloat16](db, 3.5e38)
    _check_float_overflow[DType.float32](db, 3.5e38)
    # An INTEGER read as a float is checked too.
    with assert_raises(contains="does not fit"):
        _ = db.one_column[Float16]("SELECT 70000")
    assert_equal(db.one_column[Float64]("SELECT 1.7976931348623157e308"), Float64.max_finite)
    assert_equal(db.one_column[Float64]("SELECT 9e999"), inf[DType.float64]())


def test_bfloat16() raises:
    comptime T = Scalar[DType.bfloat16]
    var db = Connection.open_in_memory()
    for value in [T(1.5), T(-0.25), T.max_finite, T.min_finite, inf[DType.bfloat16](), -inf[DType.bfloat16]()]:
        assert_equal(db.one_column[T]("SELECT ?1", (value,)), value)


def main() raises:
    run_suite(TestSuite.discover_tests[__functions_in_module()]())
