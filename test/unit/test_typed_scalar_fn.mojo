"""Scalar functions registered from plain Mojo functions, whose arguments and result are converted by type."""
from harness import run_suite
from slight.connection import Connection
from slight.context import Context
from slight.functions import FunctionFlags
from slight.types.from_sql import FromSQL, FromSQLError
from slight.types.to_sql import ToSQL, ToSQLError, ToSQLOutput
from slight.types.value import Value
from slight.types.value_ref import ValueRef
from std.testing import TestSuite, assert_equal, assert_false, assert_raises, assert_true


def answer() -> Int:
    return 42


def halve(x: Float64) -> Float64:
    return x / 2


def repeat(text: String, count: Int) -> String:
    return text * count


def or_zero(x: Optional[Int]) -> Int:
    return x.or_else(0)


def describe(x: Value) -> String:
    return String(x)


def positive(x: Int) -> Optional[Int]:
    return Optional(x) if x > 0 else None


def add(a: Int, b: Optional[Int]) -> Int:
    return a + b.or_else(100)


def fail(x: Int) raises -> Int:
    raise Error("failed on purpose")


def total(values: List[Int]) -> Int:
    var sum = 0
    for value in values:
        sum += value
    return sum


def reverse(data: List[Byte]) -> List[Byte]:
    var result = List[Byte](capacity=len(data))
    for i in range(len(data)):
        result.append(data[len(data) - 1 - i])
    return result^


def join3(a: Int, b: Int, c: Int) -> String:
    return String(a, b, c)


def join4(a: Int, b: Int, c: Int, d: Int) -> String:
    return String(a, b, c, d)


def join5(a: Int, b: Int, c: Int, d: Int, e: Int) -> String:
    return String(a, b, c, d, e)


def join6(a: Int, b: Int, c: Int, d: Int, e: Int, f: Int) -> String:
    return String(a, b, c, d, e, f)


def join7(a: Int, b: Int, c: Int, d: Int, e: Int, f: Int, g: Int) -> String:
    return String(a, b, c, d, e, f, g)


def join8(a: Int, b: String, c: Float64, d: Bool, e: Int, f: Int, g: Int, h: Optional[Int]) -> String:
    return String(a, b, c, d, e, f, g, h.or_else(-1))


def count_args(ctx: Context) raises -> Int:
    return len(ctx)


@fieldwise_init
struct Celsius(Copyable, FromSQL, ToSQL):
    """A type of the user's own, stored as REAL."""

    var degrees: Float64

    def __init__(out self, value: ValueRef) raises FromSQLError:
        self.degrees = Float64(value)

    def to_sql[ref_origin: ImmOrigin, //](ref[ref_origin] self) raises ToSQLError -> ToSQLOutput[ref_origin]:
        return Value.real(self.degrees)


def warmer(x: Celsius) -> Celsius:
    return Celsius(x.degrees + 1)


struct Counted(Movable, ToSQL, FromSQL):
    """Counts live instances in the `Int` whose address is the argument."""

    var live: Pointer[Int, MutUntrackedOrigin]

    def __init__(out self, value: ValueRef) raises FromSQLError:
        self.live = Pointer[Int, MutUntrackedOrigin](unsafe_from_address=Int(value))
        self.live[] += 1

    def __deinit__(deinit self):
        self.live[] -= 1

    def to_sql[ref_origin: ImmOrigin, //](ref[ref_origin] self) raises ToSQLError -> ToSQLOutput[ref_origin]:
        return Value.integer(Int64(self.live[]))


def count_live(a: Counted, b: Int) -> Int:
    return a.live[]


def test_types() raises:
    var db = Connection.open_in_memory()
    db.create_scalar_function[answer]("answer")
    db.create_scalar_function[halve]("halve")
    db.create_scalar_function[repeat]("repeat")
    db.create_scalar_function[total]("total")
    db.create_scalar_function[reverse]("reverse")
    db.create_scalar_function[warmer]("warmer")
    assert_equal(db.one_column[Int]("SELECT answer()"), 42)
    assert_equal(db.one_column[Float64]("SELECT halve(5.0)"), 2.5)
    # Converted like a column, so a Float64 also takes an INTEGER.
    assert_equal(db.one_column[Float64]("SELECT halve(5)"), 2.5)
    assert_equal(db.one_column[String]("SELECT repeat('né', 3)"), "nénéné")
    assert_equal(db.one_column[Int]("SELECT total('[1,2,3]')"), 6)
    assert_equal(db.one_column[String]("SELECT hex(reverse(x'010203'))"), "030201")
    assert_equal(db.one_column[Float64]("SELECT warmer(20.5)"), 21.5)


def test_argument_counts() raises:
    var db = Connection.open_in_memory()
    db.create_scalar_function[join3]("j")
    db.create_scalar_function[join4]("j")
    db.create_scalar_function[join5]("j")
    db.create_scalar_function[join6]("j")
    db.create_scalar_function[join7]("j")
    db.create_scalar_function[join8]("j")
    # One name, with an overload for each number of arguments.
    assert_equal(db.one_column[String]("SELECT j(1,2,3)"), "123")
    assert_equal(db.one_column[String]("SELECT j(1,2,3,4)"), "1234")
    assert_equal(db.one_column[String]("SELECT j(1,2,3,4,5)"), "12345")
    assert_equal(db.one_column[String]("SELECT j(1,2,3,4,5,6)"), "123456")
    assert_equal(db.one_column[String]("SELECT j(1,2,3,4,5,6,7)"), "1234567")
    assert_equal(db.one_column[String]("SELECT j(1,'b',2.5,1,5,6,7,NULL)"), "1b2.5True567-1")
    assert_true(db.one_column[Bool]("SELECT j(1,'b',2.5,1,5,6,NULL,8) IS NULL"))
    with assert_raises(contains="wrong number of arguments to function j()"):
        _ = db.prepare("SELECT j(1,2)")


def test_null_arguments() raises:
    var db = Connection.open_in_memory()
    db.create_scalar_function[repeat]("repeat")
    db.create_scalar_function[fail]("fail")
    db.create_scalar_function[or_zero]("or_zero")
    db.create_scalar_function[describe]("describe")
    db.create_scalar_function[add]("add_")
    assert_true(db.one_column[Bool]("SELECT repeat(NULL, 3) IS NULL AND repeat('a', NULL) IS NULL"))
    # The function isn't called, and the other arguments aren't converted either.
    assert_true(db.one_column[Bool]("SELECT fail(NULL) IS NULL AND repeat(NULL, 'b') IS NULL"))
    assert_equal(db.one_column[Int]("SELECT or_zero(NULL)"), 0)
    assert_equal(db.one_column[Int]("SELECT or_zero(7)"), 7)
    assert_equal(db.one_column[String]("SELECT describe(NULL) || describe(1) || describe('x')"), "NULL1x")
    assert_equal(db.one_column[Int]("SELECT add_(1, NULL)"), 101)
    assert_true(db.one_column[Bool]("SELECT add_(NULL, 1) IS NULL"))


def test_null_results() raises:
    var db = Connection.open_in_memory()
    db.create_scalar_function[positive]("positive")
    assert_true(db.one_column[Bool]("SELECT positive(-1) IS NULL"))
    assert_equal(db.one_column[Int]("SELECT positive(3)"), 3)


def test_errors() raises:
    var db = Connection.open_in_memory()
    db.create_scalar_function[fail]("fail")
    db.create_scalar_function[repeat]("repeat")
    with assert_raises(contains="failed on purpose"):
        _ = db.one_column[Int]("SELECT fail(1)")
    with assert_raises(contains="argument 2: FromSQLError.invalid_type(value is TEXT, expected INTEGER)"):
        _ = db.one_column[String]("SELECT repeat('a', 'b')")
    # The connection still works afterwards.
    assert_equal(db.one_column[String]("SELECT repeat('a', 2)"), "aa")


def test_arguments_are_destroyed() raises:
    var live = List[Int](length=1, fill=0)
    var address = Int(live.unsafe_ptr())
    var db = Connection.open_in_memory()
    db.create_scalar_function[count_live]("count_live")
    assert_equal(db.one_column[Int]("SELECT count_live(?1, 1)", (address,)), 1)
    assert_equal(live[0], 0)
    # The second argument fails to convert after the first one was created.
    with assert_raises(contains="argument 2"):
        _ = db.one_column[Int]("SELECT count_live(?1, 'x')", (address,))
    assert_equal(live[0], 0)


def test_many_rows() raises:
    var db = Connection.open_in_memory()
    db.create_scalar_function[add]("add_")
    db.execute_batch("CREATE TABLE t (a INTEGER, b INTEGER); INSERT INTO t VALUES (1, 10), (NULL, 20), (3, NULL)")
    var stmt = db.prepare("SELECT add_(a, b) FROM t WHERE coalesce(add_(a, b), 0) != 5 ORDER BY rowid")
    var results = List[Optional[Int]]()
    for row in stmt.query():
        results.append(row.get[Optional[Int]](0))
    assert_equal(len(results), 3)
    assert_equal(results[0].value(), 11)
    assert_false(Bool(results[1]))
    assert_equal(results[2].value(), 103)


def test_with_context_functions() raises:
    """Functions that take a `Context` still work, also under the same name."""
    var db = Connection.open_in_memory()
    db.create_scalar_function[halve]("f")
    db.create_scalar_function[count_args]("f", n_arg=-1)
    assert_equal(db.one_column[Float64]("SELECT f(4.0)"), 2.0)
    assert_equal(db.one_column[Int]("SELECT f(4, 5, 6)"), 3)


def test_flags_and_removal() raises:
    var db = Connection.open_in_memory()
    # SQLite only allows deterministic functions in an index.
    db.create_scalar_function[halve]("halve")
    db.create_scalar_function[halve]("halve_volatile", flags=FunctionFlags.utf8)
    db.execute_batch("CREATE TABLE t (x REAL); CREATE INDEX i ON t (halve(x))")
    with assert_raises(contains="non-deterministic"):
        db.execute_batch("CREATE INDEX j ON t (halve_volatile(x))")
    db.remove_function("halve_volatile", 1)
    with assert_raises(contains="no such function"):
        _ = db.prepare("SELECT halve_volatile(1)")


def main() raises:
    run_suite(TestSuite.discover_tests[__functions_in_module()]())
