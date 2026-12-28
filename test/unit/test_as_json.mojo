"""`AsJSON`: any value stored as JSON text and parsed back."""
import emberjson
from harness import run_suite
from std.testing import TestSuite, assert_equal, assert_false, assert_raises, assert_true
from std.utils.numerics import inf, nan

from slight import AsJSON, Connection


comptime TYPED = "SELECT typeof(?1) || ':' || ?1"


@fieldwise_init
struct Settings(Copyable, Defaultable):
    """Implements neither `ToSQL` nor `FromSQL`."""

    var theme: String
    var font_size: Int
    var tags: List[String]

    def __init__(out self):
        self.theme = ""
        self.font_size = 0
        self.tags = []


@fieldwise_init
struct MoveOnly(Movable):
    var x: Int


def test_struct_round_trips() raises:
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE users (settings TEXT)")
    var text = String('a "quoted" \\ theme \n é')
    _ = db.execute("INSERT INTO users VALUES (?1)", (AsJSON(Settings(text, 14, ["x", "y"])),))
    assert_equal(db.one_column[String]("SELECT settings ->> 'theme' FROM users"), text)

    var read = db.one_column[AsJSON[Settings]]("SELECT settings FROM users").into_inner()
    assert_equal(read.theme, text)
    assert_equal(read.font_size, 14)
    assert_equal(len(read.tags), 2)
    assert_equal(read.tags[1], "y")


def test_values_outlive_their_row() raises:
    """The parsed value owns its strings, so stepping the statement doesn't touch them."""
    var db = Connection.open_in_memory()
    db.execute_batch("""
        CREATE TABLE t (v TEXT);
        INSERT INTO t VALUES ('["first, long enough to be heap allocated"]'), ('["second, also long enough for the heap"]');
    """)
    var stmt = db.prepare("SELECT v FROM t ORDER BY rowid")
    var values = List[List[String]]()
    for row in stmt.query():
        values.append(row.get[AsJSON[List[String]]](0).into_inner())
    assert_equal(values[0][0], "first, long enough to be heap allocated")
    assert_equal(values[1][0], "second, also long enough for the heap")


def test_uses_emberjson_rules() raises:
    """Unlike binding the list itself, which stores `[1,0]`."""
    var db = Connection.open_in_memory()
    var flags: List[Bool] = [True, False]
    assert_equal(db.one_column[String](TYPED, (AsJSON(flags^),)), "text:[true,false]")
    assert_equal(db.one_column[String](TYPED, (AsJSON(String("hi")),)), 'text:"hi"')
    assert_equal(db.one_column[String](TYPED, (AsJSON(5),)), "text:5")


def test_move_only_value() raises:
    var db = Connection.open_in_memory()
    assert_equal(db.one_column[String](TYPED, (AsJSON(MoveOnly(1)),)), 'text:{"x":1}')
    assert_equal(db.one_column[AsJSON[MoveOnly]]("SELECT '{\"x\":2}'").value.x, 2)


def test_nested_in_a_collection() raises:
    """The JSON is embedded, not quoted again as a string."""
    var db = Connection.open_in_memory()
    var list: List[AsJSON[Point]] = [AsJSON(Point(1)), AsJSON(Point(2))]
    assert_equal(db.one_column[String](TYPED, (list^,)), 'text:[{"x":1},{"x":2}]')
    assert_equal(db.one_column[String](TYPED, ((1, AsJSON(String("a"))),)), 'text:[1,"a"]')


@fieldwise_init
struct Point(Copyable):
    var x: Int


def test_null() raises:
    """A NULL column needs `Optional` outside; JSON's own `null` needs it inside."""
    var db = Connection.open_in_memory()
    assert_false(Bool(db.one_column[Optional[AsJSON[Int]]]("SELECT NULL")))
    assert_equal(db.one_column[Optional[AsJSON[Int]]]("SELECT '5'").value().value, 5)
    with assert_raises(contains="value is NULL, expected TEXT"):
        _ = db.one_column[AsJSON[Int]]("SELECT NULL")

    var none: Optional[Int] = None
    assert_equal(db.one_column[String](TYPED, (AsJSON(none),)), "text:null")
    assert_false(Bool(db.one_column[AsJSON[Optional[Int]]]("SELECT 'null'").value))


def test_emberjson_value() raises:
    var db = Connection.open_in_memory()
    var value = db.one_column[AsJSON[emberjson.Value]]("SELECT '{\"a\":[1,2]}'")
    assert_true(value.value.is_object())
    assert_equal(db.one_column[String](TYPED, (value^,)), 'text:{"a":[1,2]}')


def test_non_finite_floats_become_null() raises:
    """With emberjson, NaN and both infinities become `null`, and the `9e999` that `ToSQL` writes can't be read."""
    var db = Connection.open_in_memory()
    var infinity = inf[DType.float64]()
    var values: List[Float64] = [nan[DType.float64](), infinity, -infinity]
    assert_equal(db.one_column[String](TYPED, (AsJSON(values^),)), "text:[null,null,null]")
    with assert_raises(contains="Infinite float"):
        _ = db.one_column[AsJSON[List[Float64]]]("SELECT '[9e999]'")


def test_bad_columns_raise() raises:
    var db = Connection.open_in_memory()
    with assert_raises():
        _ = db.one_column[AsJSON[MoveOnly]]("SELECT 'not json'")
    with assert_raises(contains="missing field: font_size"):
        _ = db.one_column[AsJSON[Settings]]("SELECT '{\"theme\":\"dark\"}'")
    with assert_raises(contains="expected TEXT"):
        _ = db.one_column[AsJSON[Int]]("SELECT 5")


def main() raises:
    run_suite(TestSuite.discover_tests[__functions_in_module()]())
