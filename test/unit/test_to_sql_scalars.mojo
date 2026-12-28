"""Scalars bound as parameters: the storage class each is written as, and the extremes of each type.

Collections, wrappers and pointers are in `test_to_sql_collections.mojo`. Random values are covered by
`test_property_round_trip.mojo`; the values here are the ones worth checking on every run.
"""
from harness import run_suite
from slight.connection import Connection
from slight.context import Context
from slight.types.to_sql import ToSQL
from std.testing import TestSuite, assert_equal, assert_raises, assert_true
from std.utils.numerics import inf, nan


comptime QUOTE = "SELECT typeof(?1) || ':' || quote(?1)"


def _store_and_load[T: Copyable & Deinitable](mut db: Connection, value: T) raises -> T:
    """Writes `value` to a column without affinity and reads it back."""
    db.execute_batch("CREATE TABLE IF NOT EXISTS t (v); DELETE FROM t")
    _ = db.execute("INSERT INTO t VALUES (?1)", (value.copy(),))
    return db.one_column[T]("SELECT v FROM t")


def test_bool() raises:
    var db = Connection.open_in_memory()
    assert_equal(db.one_column[String](QUOTE, (True,)), "integer:1")
    assert_equal(db.one_column[String](QUOTE, (False,)), "integer:0")


def test_literals() raises:
    """A literal in a tuple becomes an `Int` or `Float64`, so call `to_sql` on the literals themselves."""
    match (42).to_sql():
        case .owned(.integer(value)):
            assert_equal(value, 42)
        case _:
            raise Error("expected an owned integer")
    match (2.5).to_sql():
        case .owned(.real(value)):
            assert_equal(value, 2.5)
        case _:
            raise Error("expected an owned real")


def test_strings() raises:
    var db = Connection.open_in_memory()
    var text = String("it's, long enough to be allocated on the heap")
    assert_equal(db.one_column[String](QUOTE, (text.copy(),)), "text:'it''s, long enough to be allocated on the heap'")
    assert_equal(
        db.one_column[String](QUOTE, (StringSpan(text),)), "text:'it''s, long enough to be allocated on the heap'"
    )
    # An empty string is not NULL.
    assert_equal(db.one_column[String](QUOTE, (String(),)), "text:''")
    assert_equal(db.one_column[String](QUOTE, (StringSpan(""),)), "text:''")


def test_none() raises:
    var db = Connection.open_in_memory()
    assert_equal(db.one_column[String](QUOTE, (NoneType(),)), "null:NULL")


def test_bare_none() raises:
    """A `None` literal has its own type, not `NoneType`, wherever nothing converts it."""
    var db = Connection.open_in_memory()
    assert_equal(db.one_column[String](QUOTE, (None,)), "null:NULL")
    assert_equal(db.one_column[String](QUOTE, [None]), "null:NULL")
    assert_equal(db.one_column[String]("SELECT quote(?1) || quote(?2) || quote(?3)", (1, None, "a")), "1NULL'a'")
    assert_equal(db.one_column[String]("SELECT quote(:a)", {":a": None}), "NULL")

    db.execute_batch("CREATE TABLE t (a INTEGER, b TEXT)")
    _ = db.execute("INSERT INTO t VALUES (?1, ?2)", (1, None))
    assert_true(db.one_column[Bool]("SELECT b IS NULL FROM t"))


def test_bare_none_in_a_collection() raises:
    var db = Connection.open_in_memory()
    assert_equal(db.one_column[String](QUOTE, ((1, None, String("a")),)), """text:'[1,null,"a"]'""")


def test_optional() raises:
    var db = Connection.open_in_memory()
    var none: Optional[Int] = None
    assert_equal(db.one_column[String](QUOTE, (none,)), "null:NULL")
    assert_equal(db.one_column[String](QUOTE, (Optional(5),)), "integer:5")
    assert_equal(db.one_column[String](QUOTE, (Optional(String("a")),)), "text:'a'")


def test_codepoint() raises:
    """A `Codepoint` is stored as its number, up to the largest one."""
    var db = Connection.open_in_memory()
    assert_equal(db.one_column[String](QUOTE, (Codepoint("a"),)), "integer:97")
    assert_equal(db.one_column[String](QUOTE, (Codepoint("é"),)), "integer:233")
    assert_equal(db.one_column[String](QUOTE, (Codepoint("😀"),)), "integer:128512")


def _check_integer_extremes[dtype: DType](mut db: Connection) raises where dtype.is_integral():
    comptime T = Scalar[dtype]
    assert_equal(_store_and_load(db, T.min), T.min)
    assert_equal(_store_and_load(db, T.max), T.max)
    assert_equal(_store_and_load(db, T(0)), T(0))


def test_integer_extremes_round_trip() raises:
    """Integers have no NaN or infinity; the largest and smallest values are where one could wrap."""
    var db = Connection.open_in_memory()
    _check_integer_extremes[DType.int8](db)
    _check_integer_extremes[DType.int16](db)
    _check_integer_extremes[DType.int32](db)
    _check_integer_extremes[DType.int64](db)
    _check_integer_extremes[DType.int](db)
    _check_integer_extremes[DType.int128](db)
    _check_integer_extremes[DType.uint8](db)
    _check_integer_extremes[DType.uint16](db)
    _check_integer_extremes[DType.uint32](db)
    _check_integer_extremes[DType.uint128](db)

    # SQLite's INTEGER is signed, so the upper half of the 64-bit unsigned types doesn't fit.
    assert_equal(_store_and_load(db, UInt64(Int64.max)), UInt64(Int64.max))
    assert_equal(_store_and_load(db, UInt(Int64.max)), UInt(Int64.max))
    with assert_raises(contains="ToSQLError.out_of_range"):
        _ = _store_and_load(db, UInt64.max)
    with assert_raises(contains="ToSQLError.out_of_range"):
        _ = _store_and_load(db, UInt.max)


def _check_float_extremes[dtype: DType](mut db: Connection) raises where dtype.is_floating_point():
    comptime T = Scalar[dtype]
    assert_equal(_store_and_load(db, inf[dtype]()), inf[dtype]())
    assert_equal(_store_and_load(db, -inf[dtype]()), -inf[dtype]())
    assert_equal(_store_and_load(db, T.max_finite), T.max_finite)
    assert_equal(_store_and_load(db, T.min_finite), T.min_finite)


def test_infinity_round_trips() raises:
    var db = Connection.open_in_memory()
    _check_float_extremes[DType.float16](db)
    _check_float_extremes[DType.float32](db)
    _check_float_extremes[DType.float64](db)


def test_infinity_is_stored_as_real() raises:
    """SQLite itself must see an infinity, not a large number or text."""
    var db = Connection.open_in_memory()
    comptime is_infinity = "SELECT typeof(?1) = 'real' AND ?1 = 9e999"
    comptime is_negative_infinity = "SELECT typeof(?1) = 'real' AND ?1 = -9e999"
    assert_true(db.one_column[Bool](is_infinity, (inf[DType.float64](),)))
    assert_true(db.one_column[Bool](is_infinity, (inf[DType.float32](),)))
    assert_true(db.one_column[Bool](is_infinity, (inf[DType.float16](),)))
    assert_true(db.one_column[Bool](is_infinity, (inf[DType.bfloat16](),)))
    assert_true(db.one_column[Bool](is_infinity, (inf[DType.float8_e5m2](),)))
    assert_true(db.one_column[Bool](is_negative_infinity, (-inf[DType.float64](),)))
    assert_true(db.one_column[Bool](is_negative_infinity, (-inf[DType.float32](),)))
    assert_true(db.one_column[Bool](is_negative_infinity, (-inf[DType.float16](),)))
    assert_true(db.one_column[Bool](is_negative_infinity, (-inf[DType.bfloat16](),)))
    assert_true(db.one_column[Bool](is_negative_infinity, (-inf[DType.float8_e5m2](),)))


def _check_nan[dtype: DType](mut db: Connection) raises where dtype.is_floating_point():
    assert_equal(db.one_column[String](QUOTE, (nan[dtype](),)), "null:NULL")
    # Reading it back needs an Optional; a plain float raises instead of inventing a value.
    assert_true(_store_and_load(db, Optional(nan[dtype]())) is None)
    with assert_raises(contains="value is NULL, expected REAL or INTEGER"):
        _ = _store_and_load(db, nan[dtype]())


def test_nan_is_stored_as_null() raises:
    var db = Connection.open_in_memory()
    _check_nan[DType.float16](db)
    _check_nan[DType.float32](db)
    _check_nan[DType.float64](db)


def test_nan_is_rejected_by_not_null() raises:
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE strict_floats (v REAL NOT NULL)")
    with assert_raises(contains="NOT NULL constraint failed"):
        _ = db.execute("INSERT INTO strict_floats VALUES (?1)", (nan[DType.float64](),))


def _echo_float(mut ctx: Context) raises -> Float64:
    return ctx.get[Float64](0)


def _make_nan(mut ctx: Context) raises -> Float64:
    return nan[DType.float64]()


def test_function_results_can_be_non_finite() raises:
    """A SQL function's result is written by other code than a bound parameter."""
    var db = Connection.open_in_memory()
    db.create_scalar_function[_echo_float]("echo_float", n_arg=1)
    db.create_scalar_function[_make_nan]("make_nan", n_arg=0)
    var infinity = inf[DType.float64]()
    assert_equal(db.one_column[Float64]("SELECT echo_float(?1)", (infinity,)), infinity)
    assert_equal(db.one_column[Float64]("SELECT echo_float(?1)", (-infinity,)), -infinity)
    assert_equal(db.one_column[String]("SELECT typeof(make_nan())"), "null")


def main() raises:
    run_suite(TestSuite.discover_tests[__functions_in_module()]())
