"""Aggregate and window functions registered from a state type, whose arguments and result are converted by type."""
from harness import run_suite
from slight.connection import Connection
from slight.context import Context
from slight.functions import AggregateState, FunctionFlags
from std.testing import TestSuite, assert_equal, assert_false, assert_raises, assert_true


struct Avg(AggregateState, Copyable):
    comptime Result = Optional[Float64]
    var sum: Float64
    var n: Int

    def __init__(out self):
        self.sum = 0
        self.n = 0

    def step(mut self, x: Float64):
        self.sum += x
        self.n += 1

    def inverse(mut self, x: Float64):
        self.sum -= x
        self.n -= 1

    def step_weighted(mut self, x: Float64, weight: Int):
        self.sum += x * Float64(weight)
        self.n += weight

    def inverse_weighted(mut self, x: Float64, weight: Int):
        self.sum -= x * Float64(weight)
        self.n -= weight

    def finalize(self) -> Optional[Float64]:
        if self.n == 0:
            return None
        return self.sum / Float64(self.n)


struct Count(AggregateState):
    """Not `Copyable`, which only window functions need."""

    comptime Result = Int
    var rows: Int
    var nulls: Int

    def __init__(out self):
        self.rows = 0
        self.nulls = 0

    def step(mut self, x: Optional[Int]):
        self.rows += 1
        if not x:
            self.nulls += 1

    def step_int(mut self, x: Int):
        self.rows += 1

    def finalize(self) -> Int:
        return self.rows * 10 + self.nulls


struct Join(AggregateState, Copyable):
    """Owns heap memory, and has a step function for each number of arguments."""

    comptime Result = String
    var parts: List[String]

    def __init__(out self):
        self.parts = []

    def step1(mut self, a: String):
        self.parts.append(a)

    def inverse1(mut self, a: String):
        _ = self.parts.pop(0)

    def step3(mut self, a: Int, b: Int, c: Int):
        self.parts.append(String(a, b, c))

    def inverse3(mut self, a: Int, b: Int, c: Int):
        _ = self.parts.pop(0)

    def step4(mut self, a: Int, b: Int, c: Int, d: Int):
        self.parts.append(String(a, b, c, d))

    def inverse4(mut self, a: Int, b: Int, c: Int, d: Int):
        _ = self.parts.pop(0)

    def step5(mut self, a: Int, b: Int, c: Int, d: Int, e: Int):
        self.parts.append(String(a, b, c, d, e))

    def inverse5(mut self, a: Int, b: Int, c: Int, d: Int, e: Int):
        _ = self.parts.pop(0)

    def step6(mut self, a: Int, b: Int, c: Int, d: Int, e: Int, f: Int):
        self.parts.append(String(a, b, c, d, e, f))

    def inverse6(mut self, a: Int, b: Int, c: Int, d: Int, e: Int, f: Int):
        _ = self.parts.pop(0)

    def step7(mut self, a: Int, b: Int, c: Int, d: Int, e: Int, f: Int, g: Int):
        self.parts.append(String(a, b, c, d, e, f, g))

    def inverse7(mut self, a: Int, b: Int, c: Int, d: Int, e: Int, f: Int, g: Int):
        _ = self.parts.pop(0)

    def step8(mut self, a: Int, b: String, c: Float64, d: Bool, e: Int, f: Int, g: Int, h: Optional[Int]):
        self.parts.append(String(a, b, c, d, e, f, g, h.or_else(-1)))

    def inverse8(mut self, a: Int, b: String, c: Float64, d: Bool, e: Int, f: Int, g: Int, h: Optional[Int]):
        _ = self.parts.pop(0)

    def finalize(self) -> String:
        return ",".join(self.parts)


struct Fails(AggregateState, Copyable):
    """Each function raises for one particular value."""

    comptime Result = Int
    var total: Int

    def __init__(out self):
        self.total = 0

    def step(mut self, x: Int) raises:
        if x == -1:
            raise Error("step failed on purpose")
        self.total += x

    def inverse(mut self, x: Int) raises:
        if x == 2:
            raise Error("inverse failed on purpose")
        self.total -= x

    def finalize(self) raises -> Int:
        if self.total == 100:
            raise Error("finalize failed on purpose")
        return self.total


struct Live(AggregateState, Copyable):
    """Counts live instances in the `Int` whose address is the first argument."""

    comptime Result = Int
    var live: Optional[Pointer[Int, MutUntrackedOrigin]]

    def __init__(out self):
        self.live = None

    def __init__(out self, *, copy: Self):
        self.live = copy.live
        if self.live:
            self.live.value()[] += 1

    def __deinit__(deinit self):
        if self.live:
            self.live.value()[] -= 1

    def step(mut self, address: Int, x: Int):
        if not self.live:
            self.live = Pointer[Int, MutUntrackedOrigin](unsafe_from_address=address)
            self.live.value()[] += 1

    def inverse(mut self, address: Int, x: Int):
        pass

    def finalize(self) raises -> Int:
        return self.live.value()[] if self.live else 0


def context_init(mut ctx: Context) raises -> Int:
    return 0


def context_step(mut ctx: Context, mut acc: Int) raises:
    acc += len(ctx)


def context_final(mut ctx: Context, acc: Int) raises -> Int:
    return acc


def _column[T: Copyable & Deinitable](mut db: Connection, sql: String) raises -> List[T]:
    var stmt = db.prepare(sql)
    var results = List[T]()
    var rows = stmt.query()
    for row in rows:
        results.append(row.get[T](0))
    rows.raise_if_error()
    return results^


def test_aggregate() raises:
    var db = Connection.open_in_memory()
    db.create_aggregate_function[Avg.step]("my_avg")
    db.create_aggregate_function[Avg.step_weighted]("my_avg")
    db.execute_batch("CREATE TABLE t (g TEXT, x REAL, w INTEGER)")
    db.execute_batch("INSERT INTO t VALUES ('a', 1, 1), ('b', 10, 1), ('a', 4, 2), ('c', NULL, 1), ('a', NULL, 1)")
    # Rows with a NULL are skipped.
    assert_equal(db.one_column[Float64]("SELECT my_avg(x) FROM t WHERE g = 'a'"), 2.5)
    assert_equal(db.one_column[Float64]("SELECT my_avg(x, w) FROM t WHERE g = 'a'"), 3.0)
    # Each group has its own state, and the group with only NULLs has a new one.
    var averages = _column[Optional[Float64]](db, "SELECT my_avg(x) FROM t GROUP BY g ORDER BY g")
    assert_equal(len(averages), 3)
    assert_equal(averages[0].value(), 2.5)
    assert_equal(averages[1].value(), 10.0)
    assert_false(Bool(averages[2]))
    assert_equal(db.one_column[Float64]("SELECT my_avg(DISTINCT x) FILTER (WHERE x > 1) FROM t"), 7.0)
    # Two calls in one query don't share their state.
    assert_equal(db.one_column[Float64]("SELECT my_avg(x) + my_avg(x * 2) FROM t WHERE g = 'a'"), 7.5)


def test_no_rows() raises:
    var db = Connection.open_in_memory()
    db.create_aggregate_function[Avg.step]("my_avg")
    db.create_aggregate_function[Count.step]("my_count")
    db.execute_batch("CREATE TABLE t (x)")
    assert_true(db.one_column[Bool]("SELECT my_avg(x) IS NULL FROM t"))
    assert_equal(db.one_column[Int]("SELECT my_count(x) FROM t"), 0)


def test_optional_argument_receives_null() raises:
    var db = Connection.open_in_memory()
    db.create_aggregate_function[Count.step]("with_nulls")
    db.create_aggregate_function[Count.step_int]("without_nulls")
    db.execute_batch("CREATE TABLE t (x); INSERT INTO t VALUES (1), (NULL), (3)")
    assert_equal(db.one_column[Int]("SELECT with_nulls(x) FROM t"), 31)
    assert_equal(db.one_column[Int]("SELECT without_nulls(x) FROM t"), 20)


def test_window() raises:
    var db = Connection.open_in_memory()
    db.create_window_function[Avg.step, Avg.inverse]("my_avg")
    db.create_window_function[Avg.step_weighted, Avg.inverse_weighted]("my_avg")
    db.execute_batch("CREATE TABLE t (id INTEGER, x REAL); INSERT INTO t VALUES (1, 1), (2, NULL), (3, 5), (4, 7)")
    # The same as SQLite's own function, also when a row with a NULL enters and leaves the window.
    for frame in [
        "ROWS 1 PRECEDING",
        "ROWS BETWEEN 1 PRECEDING AND 1 FOLLOWING",
        "ROWS BETWEEN 1 FOLLOWING AND 2 FOLLOWING",
        "ROWS BETWEEN CURRENT ROW AND UNBOUNDED FOLLOWING",
        "ROWS BETWEEN 2 PRECEDING AND CURRENT ROW EXCLUDE CURRENT ROW",
    ]:
        for call in ["my_avg(x)", "my_avg(x, 3)"]:
            var expected = _column[Optional[Float64]](
                db, String("SELECT avg(x) OVER (ORDER BY id ", frame, ") FROM t")
            )
            var actual = _column[Optional[Float64]](
                db, String("SELECT ", call, " OVER (ORDER BY id ", frame, ") FROM t")
            )
            assert_equal(len(actual), 4)
            for i in range(4):
                assert_equal(actual[i].or_else(-1), expected[i].or_else(-1))
    # It's also an aggregate function.
    assert_equal(db.one_column[Float64]("SELECT my_avg(x) FROM t WHERE id != 4"), 3.0)
    assert_true(db.one_column[Bool]("SELECT my_avg(x) IS NULL FROM t WHERE id > 4"))


def test_argument_counts() raises:
    var db = Connection.open_in_memory()
    db.create_window_function[Join.step1, Join.inverse1]("j")
    db.create_window_function[Join.step3, Join.inverse3]("j")
    db.create_window_function[Join.step4, Join.inverse4]("j")
    db.create_window_function[Join.step5, Join.inverse5]("j")
    db.create_window_function[Join.step6, Join.inverse6]("j")
    db.create_window_function[Join.step7, Join.inverse7]("j")
    db.create_window_function[Join.step8, Join.inverse8]("j")
    db.create_aggregate_function[Join.step1]("a")
    db.create_aggregate_function[Join.step3]("a")
    db.create_aggregate_function[Join.step4]("a")
    db.create_aggregate_function[Join.step5]("a")
    db.create_aggregate_function[Join.step6]("a")
    db.create_aggregate_function[Join.step7]("a")
    db.create_aggregate_function[Join.step8]("a")
    db.execute_batch("CREATE TABLE t (x INTEGER); INSERT INTO t VALUES (1), (2), (3)")
    var arguments = [
        "(CAST(x AS TEXT))",
        "(x,2,3)",
        "(x,2,3,4)",
        "(x,2,3,4,5)",
        "(x,2,3,4,5,6)",
        "(x,2,3,4,5,6,7)",
        "(x,'b',2.5,1,5,6,7,NULL)",
    ]
    var suffixes = ["", "23", "234", "2345", "23456", "234567", "b2.5True567-1"]
    for i in range(len(arguments)):
        ref suffix = suffixes[i]
        var last_two = String("2", suffix, ",3", suffix)
        var all_rows = String("1", suffix, ",", last_two)
        assert_equal(db.one_column[String](String("SELECT a", arguments[i], " FROM t")), all_rows)
        assert_equal(
            _column[String](db, String("SELECT j", arguments[i], " OVER (ORDER BY x ROWS 1 PRECEDING) FROM t"))[2],
            last_two,
        )
    with assert_raises(contains="wrong number of arguments to function a()"):
        _ = db.prepare("SELECT a(1, 2) FROM t")


def test_errors() raises:
    var db = Connection.open_in_memory()
    db.create_window_function[Fails.step, Fails.inverse]("fails")
    db.execute_batch("CREATE TABLE t (x INTEGER); INSERT INTO t VALUES (1), (2), (3), (4)")
    with assert_raises(contains="step failed on purpose"):
        _ = db.one_column[Int]("SELECT fails(x - 2) FROM t")
    with assert_raises(contains="finalize failed on purpose"):
        _ = db.one_column[Int]("SELECT fails(x * 10) FROM t")
    with assert_raises(contains="inverse failed on purpose"):
        _ = _column[Int](db, "SELECT fails(x) OVER (ORDER BY x ROWS 1 PRECEDING) FROM t")
    with assert_raises(contains="finalize failed on purpose"):
        _ = _column[Int](db, "SELECT fails(x * 100) OVER (ORDER BY x ROWS 1 PRECEDING) FROM t")
    with assert_raises(contains="argument 1: FromSQLError.invalid_type(value is TEXT, expected INTEGER)"):
        _ = db.one_column[Int]("SELECT fails('a') FROM t")
    assert_equal(db.one_column[Int]("SELECT fails(x) FROM t"), 10)


def test_states_are_destroyed() raises:
    var live = List[Int](length=1, fill=0)
    var address = Int(live.unsafe_ptr())
    var db = Connection.open_in_memory()
    db.create_window_function[Live.step, Live.inverse]("live")
    db.execute_batch("CREATE TABLE t (x); INSERT INTO t VALUES (1), (2), (3)")
    assert_equal(db.one_column[Int]("SELECT live(?1, x) FROM t", (address,)), 1)
    assert_equal(live[0], 0)
    # The state, and the copy that `finalize` is called on.
    assert_equal(db.one_column[Int]("SELECT live(?1, x) OVER (ROWS 1 PRECEDING) FROM t", (address,)), 2)
    assert_equal(live[0], 0)
    # A query that fails after the state was created.
    with assert_raises(contains="argument 2"):
        _ = db.one_column[Int]("SELECT live(?1, iif(x = 3, 'a', x)) FROM t", (address,))
    assert_equal(live[0], 0)
    # A query that is dropped before its last group.
    var stmt = db.prepare("SELECT live(?1, x) FROM t GROUP BY x")
    for row in stmt.query((address,)):
        assert_equal(row.get[Int](0), 1)
        break
    _ = stmt^
    assert_equal(live[0], 0)


def test_with_context_functions() raises:
    """Functions that take a `Context` still work, also under the same name."""
    var db = Connection.open_in_memory()
    db.create_aggregate_function[Avg.step]("f")
    db.create_aggregate_function[context_init, context_step, context_final]("f", n_arg=-1)
    assert_equal(db.one_column[Float64]("SELECT f(4.0)"), 4.0)
    assert_equal(db.one_column[Int]("SELECT f(4, 5, 6)"), 3)


def test_flags_and_removal() raises:
    var db = Connection.open_in_memory()
    db.create_aggregate_function[Avg.step]("my_avg", flags=FunctionFlags.utf8 | FunctionFlags.direct_only)
    db.execute_batch("CREATE TABLE t (x); INSERT INTO t VALUES (2); CREATE VIEW v AS SELECT my_avg(x) AS a FROM t")
    assert_equal(db.one_column[Float64]("SELECT my_avg(x) FROM t"), 2.0)
    with assert_raises(contains="unsafe use of my_avg()"):
        _ = db.one_column[Float64]("SELECT a FROM v")
    db.remove_function("my_avg", 1)
    with assert_raises(contains="no such function"):
        _ = db.prepare("SELECT my_avg(1)")


def main() raises:
    run_suite(TestSuite.discover_tests[__functions_in_module()]())
