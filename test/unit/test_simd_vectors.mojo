from harness import run_suite
from std.testing import TestSuite, assert_equal, assert_false, assert_raises, assert_true
from std.utils.numerics import inf, nan

from slight import Connection, Row


comptime F4 = SIMD[DType.float32, 4]
comptime I4 = SIMD[DType.int64, 4]
comptime B4 = SIMD[DType.uint8, 4]


def text(row: Row) raises -> String:
    return row.get[String](0)


def as_[T: Movable & Deinitable](row: Row) raises -> T:
    return row.get[T](0)


def round_trip[dtype: DType, //](v: SIMD[dtype, _]) raises:
    var db = Connection.open_in_memory()
    var back = db.one_row("SELECT ?1", as_[type_of(v)], (v,))
    comptime if dtype.is_floating_point():
        # The compiler can't compare vectors of 8-bit floats.
        assert_true(back.cast[DType.float64]() == v.cast[DType.float64](), String(dtype))
    else:
        assert_true(back == v, String(dtype))


def test_all_dtypes_round_trip() raises:
    round_trip(SIMD[DType.bool, 4](True, False, True, True))
    round_trip(SIMD[DType.int8, 4](-128, 127, 0, 1))
    round_trip(SIMD[DType.int16, 2](-32768, 32767))
    round_trip(SIMD[DType.int32, 2](Int32.min, Int32.max))
    round_trip(SIMD[DType.int64, 2](Int64.min, Int64.max))
    round_trip(SIMD[DType.int256, 2](-5, 5))
    round_trip(SIMD[DType.int, 2](-5, 5))
    round_trip(SIMD[DType.uint8, 4](0, 255, 1, 2))
    round_trip(SIMD[DType.uint16, 2](0, 65535))
    round_trip(SIMD[DType.uint32, 2](0, UInt32.max))
    round_trip(SIMD[DType.uint64, 2](0, 9223372036854775807))
    round_trip(SIMD[DType.uint, 2](0, 7))
    round_trip(SIMD[DType.float16, 2](0.5, -1.5))
    round_trip(SIMD[DType.bfloat16, 2](0.5, -1.5))
    round_trip(SIMD[DType.float32, 4](0.1, Float32.max_finite, -0.0, 1e-45))
    round_trip(SIMD[DType.float64, 2](0.1, Float64.max_finite))
    round_trip(SIMD[DType.float8_e5m2, 2](0.5, -1.5))
    round_trip(SIMD[DType.float32, 64](0.25))


def test_storage_format() raises:
    var db = Connection.open_in_memory()
    var q = "SELECT typeof(?1) || ' ' || CASE typeof(?1) WHEN 'blob' THEN hex(?1) ELSE ?1 END"
    assert_equal(db.one_row(q, text, (F4(0.5, 1, -2, 3),)), "text [0.5,1.0,-2.0,3.0]")
    assert_equal(db.one_row(q, text, (I4(1, 2, 3, 4),)), "text [1,2,3,4]")
    assert_equal(db.one_row(q, text, (SIMD[DType.bool, 2](True, False),)), "text [1,0]")
    assert_equal(db.one_row(q, text, (B4(1, 2, 254, 255),)), "blob 0102FEFF")
    # Same representation as an `Array` of the same elements.
    var a: Array[Float32, 4] = [0.5, 1, -2, 3]
    assert_equal(db.one_row(q, text, (a^,)), "text [0.5,1.0,-2.0,3.0]")


def test_spread() raises:
    var db = Connection.open_in_memory()
    var q = "SELECT ?1 || ',' || ?2 || ',' || ?3 || ',' || ?4"
    assert_equal(db.one_row(q, text, I4(1, 2, 3, 4)), "1,2,3,4")
    assert_equal(db.one_row(q, text, B4(1, 2, 3, 4)), "1,2,3,4")
    assert_equal(db.one_row("SELECT :a || :b", text, SIMD[DType.int64, 2](1, 2)), "12")
    # A repeated parameter counts once.
    assert_equal(db.one_row("SELECT ?1 || ?2 || ?1", text, SIMD[DType.int64, 2](1, 2)), "121")
    var stmt = db.prepare("SELECT ?1 + ?2")
    for row in stmt.query(SIMD[DType.int64, 2](40, 2)):
        assert_equal(row.get[Int](0), 42)


def test_spread_count_mismatch() raises:
    var db = Connection.open_in_memory()
    with assert_raises(contains="got 4, expected 3"):
        _ = db.one_row("SELECT ?1 || ?2 || ?3", text, I4(1, 2, 3, 4))
    with assert_raises(contains="got 4, expected 5"):
        _ = db.one_row("SELECT ?1 || ?2 || ?3 || ?4 || ?5", text, I4(1, 2, 3, 4))
    # Never falls back to binding the whole vector to a single parameter.
    with assert_raises(contains="got 4, expected 1"):
        _ = db.one_row("SELECT ?1", text, I4(1, 2, 3, 4))


def test_int128_lanes_spread() raises:
    # Each lane is its own parameter, so there is no JSON to get in the way.
    var db = Connection.open_in_memory()
    assert_equal(db.one_row("SELECT typeof(?1) || length(?2)", text, SIMD[DType.int128, 2](1, 2)), "blob16")


def test_mixed_tuple_keeps_positions() raises:
    var db = Connection.open_in_memory()
    assert_equal(db.one_row("SELECT ?1 || ?2 || ?3", text, (7, I4(1, 2, 3, 4), "x")), "7[1,2,3,4]x")


def test_wrong_length() raises:
    var db = Connection.open_in_memory()
    with assert_raises(contains="expected a JSON array of 4 elements, got 3"):
        _ = db.one_row("SELECT '[1,2,3]'", as_[F4])
    with assert_raises(contains="expected a JSON array of 4 elements, got 0"):
        _ = db.one_row("SELECT '[]'", as_[F4])
    with assert_raises(contains="blob"):
        _ = db.one_row("SELECT x'010203'", as_[B4])


def test_wrong_storage_class() raises:
    var db = Connection.open_in_memory()
    with assert_raises(contains="INTEGER"):
        _ = db.one_row("SELECT 1", as_[F4])
    with assert_raises(contains="NULL"):
        _ = db.one_row("SELECT NULL", as_[F4])
    with assert_raises(contains="TEXT"):
        _ = db.one_row("SELECT '[1,2,3,4]'", as_[B4])
    with assert_raises():
        _ = db.one_row("SELECT 'nope'", as_[F4])
    with assert_raises():
        _ = db.one_row("SELECT '[1,\"a\",3,4]'", as_[F4])


def test_lane_range() raises:
    var db = Connection.open_in_memory()
    with assert_raises():
        _ = db.one_row("SELECT '[1,300]'", as_[SIMD[DType.int8, 2]])
    with assert_raises():
        _ = db.one_row("SELECT '[1,-1]'", as_[SIMD[DType.uint32, 2]])
    with assert_raises():
        _ = db.one_row("SELECT '[1,1e300]'", as_[SIMD[DType.float32, 2]])
    with assert_raises():
        _ = db.one_row("SELECT ?1", text, (SIMD[DType.uint64, 2](0, UInt64.max),))


def test_nan_and_infinity() raises:
    var db = Connection.open_in_memory()
    var infs = SIMD[DType.float32, 2](inf[DType.float32](), -inf[DType.float32]())
    round_trip(infs)
    # NaN is written as null, as for `Array`, so it doesn't read back.
    var nans = SIMD[DType.float32, 2](nan[DType.float32](), 1)
    assert_equal(db.one_row("SELECT ?1", text, (nans,)), "[null,1.0]")
    with assert_raises(contains="NULL"):
        _ = db.one_row("SELECT '[null,1.0]'", as_[SIMD[DType.float32, 2]])


def test_nested() raises:
    var db = Connection.open_in_memory()
    var v = I4(1, 2, 3, 4)
    var l: List[I4] = [v, v + 1]
    assert_equal(db.one_row("SELECT ?1", text, (l.copy(),)), "[[1,2,3,4],[2,3,4,5]]")
    var back = db.one_row("SELECT ?1", as_[List[I4]], (l^,))
    assert_equal(len(back), 2)
    assert_true(back[1] == v + 1)
    # As params, a list of vectors gives one parameter per vector.
    var two: List[I4] = [v, v]
    assert_equal(db.one_row("SELECT ?1 || ?2", text, two), "[1,2,3,4][1,2,3,4]")
    # JSON can't hold the BLOB of a byte vector, as for `Array[Byte]`.
    var bytes: List[B4] = [B4(1)]
    with assert_raises(contains="JSON cannot hold BLOB"):
        _ = db.one_row("SELECT ?1", text, (bytes^,))
    # Scalars in a list are still written as numbers.
    var scalars: List[Float32] = [1, 2]
    assert_equal(db.one_row("SELECT ?1", text, (scalars^,)), "[1.0,2.0]")


def test_optional() raises:
    var db = Connection.open_in_memory()
    assert_false(Bool(db.one_row("SELECT NULL", as_[Optional[F4]])))
    var some = db.one_row("SELECT '[1,2,3,4]'", as_[Optional[F4]])
    assert_true(some.value() == F4(1, 2, 3, 4))
    var l = db.one_row("SELECT '[null,[1,2,3,4]]'", as_[List[Optional[F4]]])
    assert_false(Bool(l[0]))
    assert_true(l[1].value() == F4(1, 2, 3, 4))
    # `Optional` as params is one parameter, so its vector isn't spread.
    assert_equal(db.one_row("SELECT ?1", text, Optional(I4(1, 2, 3, 4))), "[1,2,3,4]")


@fieldwise_init
struct Movie(Copyable, Movable):
    var id: Int
    var embedding: F4
    var tag: B4


def test_typed_rows() raises:
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE m(id INTEGER, embedding TEXT, tag BLOB)")
    _ = db.execute("INSERT INTO m VALUES (?, ?, ?)", (1, F4(1, 2, 3, 4), B4(9)))
    var stmt = db.prepare("SELECT * FROM m")
    var rows = stmt.query[Movie]().collect()
    assert_equal(len(rows), 1)
    assert_true(rows[0].embedding == F4(1, 2, 3, 4))
    assert_true(rows[0].tag == B4(9))


def main() raises:
    run_suite(TestSuite.discover_tests[__functions_in_module()]())
