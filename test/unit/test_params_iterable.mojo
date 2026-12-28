"""Tests for binding iterables that don't conform to `Params`."""
from harness import run_suite
from slight.connection import Connection
from slight.error import BindError
from slight.params import Params
from slight.row import Row
from slight.statement import Statement
from std.collections import Deque, LinkedList, Set
from std.iter import map
from std.itertools import count, cycle
from std.testing import TestSuite, assert_equal, assert_false, assert_raises, assert_true


comptime TWO_DIGITS = "SELECT ?1 * 10 + ?2"


struct OwnedOnly(Copyable, IterableOwned):
    """Can only be iterated over by consuming it."""

    comptime IteratorOwnedType: Iterator = type_of(range(0, 1))

    var start: Int
    var end: Int

    def __init__(out self, start: Int, end: Int):
        self.start = start
        self.end = end

    def __iter__(var self) -> Self.IteratorOwnedType:
        return range(self.start, self.end)


struct ReversedPair(Iterable, Params):
    """Iterates in one order, but its `Params` implementation binds in the other."""

    comptime IteratorType[
        iterable_mut: Bool, //, iterable_origin: Origin[mut=iterable_mut]
    ]: Iterator = type_of(range(0, 1))

    def __init__(out self):
        pass

    def __iter__(ref self) -> Self.IteratorType[origin_of(self)]:
        return range(1, 3)

    def bind[origin: MutOrigin, //](self, mut stmt: Statement[origin]) raises BindError:
        stmt.bind_parameter(2, 1)
        stmt.bind_parameter(1, 2)


def test_std_collections() raises:
    var db = Connection.open_in_memory()
    var set: Set[Int] = {1, 2}
    var deque: Deque[Int] = [3, 4]
    var linked: LinkedList[Int] = [5, 6]
    var list = [7, 8, 9]
    assert_equal(db.one_column[Int](TWO_DIGITS, set), 12)
    assert_equal(db.one_column[Int](TWO_DIGITS, deque), 34)
    assert_equal(db.one_column[Int](TWO_DIGITS, linked), 56)
    assert_equal(db.one_column[Int](TWO_DIGITS, Span(list)[1:]), 89)


def test_lazy_iterators() raises:
    var db = Connection.open_in_memory()
    var list = [1, 2]
    var dict: Dict[String, Int] = {"a": 3, "b": 4}

    def double(var x: Int) -> Int:
        return x * 2

    assert_equal(db.one_column[Int](TWO_DIGITS, range(1, 3)), 12)
    assert_equal(db.one_column[Int](TWO_DIGITS, map(list, double)), 24)
    assert_equal(db.one_column[Int](TWO_DIGITS, dict.values()), 34)
    assert_equal(db.one_column[String]("SELECT ?1 || ?2", dict.keys()), "ab")


def test_strings_are_copied_by_sqlite() raises:
    """The elements that `map` makes are destroyed as soon as they are bound."""
    var db = Connection.open_in_memory()

    def label(var x: Int) -> String:
        return String("a string too long to be stored inline: ", x)

    assert_equal(
        db.one_column[String]("SELECT ?1 || '|' || ?2", map(range(2), label)),
        "a string too long to be stored inline: 0|a string too long to be stored inline: 1",
    )


def test_iterable_owned_is_copied() raises:
    var db = Connection.open_in_memory()
    var params = OwnedOnly(1, 3)
    assert_equal(db.one_column[Int](TWO_DIGITS, params), 12)
    assert_equal(db.one_column[Int](TWO_DIGITS, params), 12)


def test_params_takes_priority() raises:
    var db = Connection.open_in_memory()
    assert_equal(db.one_column[Int](TWO_DIGITS, ReversedPair()), 21)


def test_every_method() raises:
    var db = Connection.open_in_memory()

    def get(r: Row) raises -> Int:
        return r.get[Int](0)

    db.execute_batch("CREATE TABLE t (a INTEGER, b INTEGER)")
    assert_equal(db.execute("INSERT INTO t VALUES (?1, ?2)", range(1, 3)), 1)
    with db.transaction() as tx:
        assert_equal(tx.execute("INSERT INTO t VALUES (?1, ?2)", range(3, 5)), 1)
    assert_equal(db.one_row(TWO_DIGITS, get, range(1, 3)), 12)
    assert_equal(db.maybe_one_row(TWO_DIGITS, get, range(1, 3)).value(), 12)
    var cursor = db.cursor(TWO_DIGITS, range(1, 3))
    assert_equal(cursor.get[Int](0), 12)

    var insert = db.prepare("INSERT INTO t VALUES (?1, ?2)")
    assert_equal(insert.insert(range(5, 7)), 3)

    var stmt = db.prepare("SELECT a FROM t WHERE a IN (?1, ?2) ORDER BY a")
    assert_true(stmt.exists(range(1, 3)))
    assert_false(stmt.exists(range(10, 12)))
    var total = 0
    for a in stmt.query(get, range(1, 4, 2)):
        total += a
    assert_equal(total, 4)


def test_wrong_count() raises:
    var db = Connection.open_in_memory()
    with assert_raises(contains="Invalid parameter count: got 1, expected 2"):
        _ = db.one_column[Int](TWO_DIGITS, range(1))
    with assert_raises(contains="Invalid parameter count: got 5, expected 2"):
        _ = db.one_column[Int](TWO_DIGITS, range(5))
    with assert_raises(contains="Invalid parameter count: got 0, expected 2"):
        _ = db.one_column[Int](TWO_DIGITS, Set[Int]())
    with assert_raises(contains="Invalid parameter count: got 1, expected 0"):
        _ = db.one_column[Int]("SELECT 1", range(1))
    assert_equal(db.one_column[Int]("SELECT 1", range(0)), 1)


def test_short_iterable_does_not_reuse_old_bindings() raises:
    var db = Connection.open_in_memory()
    var stmt = db.prepare(TWO_DIGITS)
    assert_equal(stmt.one_column[Int](range(1, 3)), 12)
    with assert_raises(contains="Invalid parameter count: got 1, expected 2"):
        _ = stmt.one_column[Int](range(1))
    assert_equal(stmt.one_column[Int](range(3, 5)), 34)


def test_infinite_iterators_raise() raises:
    var db = Connection.open_in_memory()
    var list = [1]
    with assert_raises(contains="Invalid parameter count: got 3, expected 2"):
        _ = db.one_column[Int](TWO_DIGITS, count())
    with assert_raises(contains="Invalid parameter count: got 3, expected 2"):
        _ = db.one_column[Int](TWO_DIGITS, cycle(list))


def test_optional_is_one_parameter() raises:
    """An `Optional` is iterable, but is bound as a single value, so an empty one is NULL."""
    var db = Connection.open_in_memory()
    var empty = Optional[Int](None)
    assert_equal(db.one_column[Int]("SELECT ?1", Optional(5)), 5)
    assert_equal(db.one_column[String]("SELECT ?1", Optional(String("text"))), "text")
    assert_true(db.one_column[Bool]("SELECT ?1 IS NULL", empty))
    assert_true(db.one_column[Bool]("SELECT ?1 IS NULL", (empty,)))

    # NULL replaces the value from the previous run.
    var stmt = db.prepare("SELECT ?1 IS NULL")
    assert_false(stmt.one_column[Bool](Optional(5)))
    assert_true(stmt.one_column[Bool](empty))

    with assert_raises(contains="Invalid parameter count: got 1, expected 0"):
        _ = db.one_column[Int]("SELECT 1", empty)
    with assert_raises(contains="Invalid parameter count: got 1, expected 2"):
        _ = db.one_column[Int](TWO_DIGITS, empty)


def main() raises:
    run_suite(TestSuite.discover_tests[__functions_in_module()]())
