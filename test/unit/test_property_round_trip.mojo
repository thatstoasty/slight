"""Property-based tests: any value written to SQLite is read back unchanged.

These need `mozz`, which the `tests` environment has and the default one doesn't.

The seed is fixed so that a run is repeatable. To look for new failures, pass another seed, or 0 for a random
one: `pixi run unit_tests -k round_trip --mojo-build-args='-D PROPERTY_SEED=0'`. A failure prints the simplest failing value and a `replay`
string that repeats it.
"""

from harness import run_suite
from mozz import binary, booleans, floats, forall, integers, optionals, scalars, text, tuples
from slight.connection import Connection
from slight.context import Context
from std.math import isnan
from std.sys import get_defined_int
from std.testing import TestSuite, assert_raises


comptime SEED = UInt64(get_defined_int["PROPERTY_SEED", 1]())
"""The seed for every property; 0 picks a random one."""


def _database() raises -> Connection:
    """Opens a database with a table `t` whose `v` column stores values as they are bound."""
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE t (id INTEGER PRIMARY KEY, v)")
    return db^


def _store_and_load[T: Copyable & Deinitable](mut db: Connection, value: T) raises -> T:
    """Writes `value` to a row, replacing the previous one, and reads it back."""
    _ = db.execute("INSERT OR REPLACE INTO t VALUES (1, ?1)", (value.copy(),))
    return db.one_column[T]("SELECT v FROM t")


def _check_integers[dtype: DType]() raises where dtype.is_integral():
    var db = _database()

    def round_trips(value: Scalar[dtype]) raises {mut db} -> Bool:
        return _store_and_load(db, value) == value

    forall(scalars[dtype](), round_trips, seed=SEED)


def test_integers() raises:
    _check_integers[DType.int8]()
    _check_integers[DType.int16]()
    _check_integers[DType.int32]()
    _check_integers[DType.int64]()
    _check_integers[DType.int]()
    _check_integers[DType.uint8]()
    _check_integers[DType.uint16]()
    _check_integers[DType.uint32]()
    _check_integers[DType.int128]()
    _check_integers[DType.uint128]()


def test_uint64_round_trips_or_is_rejected() raises:
    """SQLite integers are signed, so the upper half of UInt64 must raise rather than wrap."""
    var db = _database()

    def holds(value: UInt64) raises {mut db} -> Bool:
        if value <= UInt64(Int64.max):
            return _store_and_load(db, value) == value
        # The write itself must raise: reading back a wrapped, negative value would raise the same error.
        with assert_raises(contains="ToSQLError.out_of_range"):
            _ = db.execute("INSERT OR REPLACE INTO t VALUES (1, ?1)", (value,))
        return True

    forall(scalars[DType.uint64](), holds, seed=SEED)


def _check_narrowing[dtype: DType]() raises where dtype.is_integral():
    var db = _database()

    def holds(value: Int64) raises {mut db} -> Bool:
        _ = _store_and_load(db, value)
        if Int64(Scalar[dtype].min) <= value <= Int64(Scalar[dtype].max):
            return Int64(db.one_column[Scalar[dtype]]("SELECT v FROM t")) == value
        with assert_raises(contains="out_of_range"):
            _ = db.one_column[Scalar[dtype]]("SELECT v FROM t")
        return True

    forall(scalars[DType.int64](), holds, seed=SEED)


def test_reading_into_a_narrower_integer_never_wraps() raises:
    _check_narrowing[DType.int8]()
    _check_narrowing[DType.uint16]()
    _check_narrowing[DType.int32]()


def test_int128_order_matches_sqlite() raises:
    """128-bit integers are stored as BLOBs, which SQLite must still sort by value."""
    var db = _database()

    def holds(pair: Tuple[Int128, Int128]) raises {mut db} -> Bool:
        return db.one_column[Bool]("SELECT ?1 < ?2", (pair[0], pair[1])) == (pair[0] < pair[1])

    forall(tuples(scalars[DType.int128](), scalars[DType.int128]()), holds, seed=SEED)


def test_floats() raises:
    """Every Float64 survives except NaN, which SQLite stores as NULL."""
    var db = _database()

    def holds(value: Float64) raises {mut db} -> Bool:
        var loaded = _store_and_load(db, Optional(value))
        if isnan(value):
            return not loaded
        return loaded.value() == value

    forall(floats(allow_nan=True, allow_infinity=True), holds, seed=SEED)

    def narrow_round_trips(value: Float32) raises {mut db} -> Bool:
        return _store_and_load(db, value) == value

    forall(floats[DType.float32](allow_infinity=True), narrow_round_trips, seed=SEED)


def test_text() raises:
    """Text survives with its NUL and multi-byte characters, and SQLite agrees on its length."""
    var db = _database()

    def holds(value: String) raises {mut db} -> Bool:
        if _store_and_load(db, value) != value:
            return False
        return db.one_column[Int]("SELECT length(CAST(v AS BLOB)) FROM t") == value.byte_length()

    forall(text(), holds, seed=SEED, examples=["", "\0", "a\0b", "it's", "é😀"])


def test_blobs() raises:
    var db = _database()

    def holds(value: List[UInt8]) raises {mut db} -> Bool:
        if _store_and_load(db, value) != value:
            return False
        return db.one_column[Int]("SELECT length(v) FROM t") == len(value)

    forall(binary(), holds, seed=SEED, examples=[List[UInt8]()])


def test_lists_as_json() raises:
    """Lists of anything but bytes are stored as JSON text, which must not lose digits or characters."""
    var db = _database()

    def float_holds(value: Float64) raises {mut db} -> Bool:
        return _store_and_load(db, List[Float64]([value, value])) == [value, value]

    forall(floats(allow_infinity=True), float_holds, seed=SEED)

    def int_holds(value: Int64) raises {mut db} -> Bool:
        return _store_and_load(db, List[Int64]([value, value])) == [value, value]

    forall(scalars[DType.int64](), int_holds, seed=SEED)

    def text_holds(value: String) raises {mut db} -> Bool:
        return _store_and_load(db, List[String]([value, value])) == [value, value]

    forall(text(), text_holds, seed=SEED, examples=["", "\0", "a\0b", '"', "\\", "é😀"])


def test_dicts_as_json() raises:
    """JSON keys are strings, so other key types must be written and read back as the same key."""
    var db = _database()

    def text_holds(key: String) raises {mut db} -> Bool:
        var dict: Dict[String, String] = {key: key}
        return _store_and_load(db, dict.copy()) == dict

    forall(text(), text_holds, seed=SEED, examples=["", "null", "1", "\0", '"', "\\", "é😀"])

    def int_holds(key: Int64) raises {mut db} -> Bool:
        var dict: Dict[Int64, Int64] = {key: key}
        return _store_and_load(db, dict.copy()) == dict

    forall(scalars[DType.int64](), int_holds, seed=SEED)

    def float_holds(key: Float64) raises {mut db} -> Bool:
        var dict: Dict[Float64, Float64] = {key: key}
        return _store_and_load(db, dict.copy()) == dict

    forall(floats(allow_infinity=True), float_holds, seed=SEED)


def test_optionals_and_booleans() raises:
    """None is not confused with a zero or an empty string."""
    var db = _database()

    def optional_text(value: Optional[String]) raises {mut db} -> Bool:
        return _store_and_load(db, value) == value

    forall(optionals(text(max_len=8)), optional_text, seed=SEED)

    def optional_int(value: Optional[Int]) raises {mut db} -> Bool:
        return _store_and_load(db, value) == value

    forall(optionals(integers()), optional_int, seed=SEED)

    def boolean(value: Bool) raises {mut db} -> Bool:
        return _store_and_load(db, value) == value

    forall(booleans(), boolean, seed=SEED, trials=20)


@fieldwise_init
struct _Record(Copyable):
    var name: String
    var count: Int
    var data: List[UInt8]
    var note: Optional[String]


def test_struct_rows() raises:
    """`query[T]()` puts each column in the right field."""
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE r (name TEXT, count INTEGER, data BLOB, note TEXT)")

    def holds(value: Tuple[String, Int, List[UInt8], Optional[String]]) raises {mut db} -> Bool:
        db.execute_batch("DELETE FROM r")
        _ = db.execute(
            "INSERT INTO r VALUES (?1, ?2, ?3, ?4)", (value[0].copy(), value[1], value[2].copy(), value[3].copy())
        )
        var stmt = db.prepare("SELECT * FROM r")
        var rows = stmt.query[_Record]().collect()
        return (
            len(rows) == 1
            and rows[0].name == value[0]
            and rows[0].count == value[1]
            and rows[0].data == value[2]
            and rows[0].note == value[3]
        )

    forall(tuples(text(), integers(), binary(), optionals(text())), holds, seed=SEED)


def _echo_text(mut ctx: Context) raises -> String:
    return ctx.get[String](0)


def _echo_int(mut ctx: Context) raises -> Int64:
    return ctx.get_int64(0)


def test_scalar_function_arguments_and_results() raises:
    """Values pass through a Mojo SQL function unchanged."""
    var db = Connection.open_in_memory()
    db.create_scalar_function[_echo_text]("echo_text", n_arg=1)
    db.create_scalar_function[_echo_int]("echo_int", n_arg=1)

    def text_holds(value: String) raises {mut db} -> Bool:
        return db.one_column[String]("SELECT echo_text(?1)", (value.copy(),)) == value

    forall(text(), text_holds, seed=SEED)

    def int_holds(value: Int64) raises {mut db} -> Bool:
        return db.one_column[Int64]("SELECT echo_int(?1)", (value,)) == value

    forall(scalars[DType.int64](), int_holds, seed=SEED)


def main() raises:
    run_suite(TestSuite.discover_tests[__functions_in_module()]())
