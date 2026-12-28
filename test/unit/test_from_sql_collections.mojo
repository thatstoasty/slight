"""Collections read from JSON text, which must read back whatever `ToSQL` wrote."""
from harness import run_suite
from slight.types.from_sql import FromSQL, FromSQLError
from slight.types.value import Value
from slight.types.value_ref import ValueRef
from std.collections import Counter, Deque, LinkedList, Set
from std.memory import ArcPointer
from std.testing import TestSuite, assert_equal, assert_false, assert_raises, assert_true
from std.utils.numerics import inf, nan

from slight import AsJSON, Connection


def _round_trip[T: Copyable & Deinitable](mut db: Connection, value: List[T]) raises -> List[T]:
    return db.one_column[List[T]]("SELECT ?1", (value.copy(),))


def test_scalars_round_trip() raises:
    var db = Connection.open_in_memory()
    var ints: List[Int64] = [0, -1, Int64.min, Int64.max]
    assert_equal(_round_trip(db, ints), ints)
    var bools: List[Bool] = [True, False]
    assert_equal(_round_trip(db, bools), bools)
    var strings: List[String] = ["", "null", "[1]", 'quote " backslash \\ newline \n control \x01 é 😀']
    assert_equal(_round_trip(db, strings), strings)
    assert_equal(len(_round_trip(db, List[Int]())), 0)


def test_floats_round_trip() raises:
    var db = Connection.open_in_memory()
    var infinity = inf[DType.float64]()
    var floats: List[Float64] = [1.5, -0.1, 5.0, infinity, -infinity, Float64.max_finite, 5e-324, 1e300]
    assert_equal(_round_trip(db, floats), floats)
    var narrow: List[Float32] = [0.1, inf[DType.float32](), Float32.max_finite]
    assert_equal(_round_trip(db, narrow), narrow)


def test_nan_and_none_are_null() raises:
    var db = Connection.open_in_memory()
    var optionals: List[Optional[Int]] = [Optional(1), None]
    assert_equal(_round_trip(db, optionals), optionals)
    var floats: List[Float64] = [nan[DType.float64]()]
    assert_true(db.one_column[List[Optional[Float64]]]("SELECT ?1", (floats.copy(),))[0] is None)
    with assert_raises(contains="value is NULL"):
        _ = _round_trip(db, floats)


def test_nested_lists_round_trip() raises:
    var db = Connection.open_in_memory()
    var lists: List[List[Int]] = [[1, 2], [], [3]]
    assert_equal(_round_trip(db, lists), lists)
    var deep: List[List[List[String]]] = [[["a]", '"b'], []], []]
    assert_equal(_round_trip(db, deep), deep)
    var optionals: List[Optional[List[Int]]] = [Optional(List[Int]([1])), None]
    assert_equal(_round_trip(db, optionals), optionals)


def test_other_elements_round_trip() raises:
    var db = Connection.open_in_memory()
    var codepoints: List[Codepoint] = [Codepoint("a"), Codepoint("é")]
    assert_equal(_round_trip(db, codepoints), codepoints)
    var pointers: List[ArcPointer[String]] = [ArcPointer(String("a"))]
    assert_equal(_round_trip(db, pointers)[0][], "a")


def test_as_json_elements_round_trip() raises:
    """`AsJSON` gets each element's own JSON, so a string keeps its quotes and `null` stays JSON."""
    var db = Connection.open_in_memory()
    var ints: List[AsJSON[Int]] = [AsJSON(1), AsJSON(2)]
    assert_equal(_round_trip(db, ints)[1].value, 2)
    var strings: List[AsJSON[String]] = [AsJSON(String("5"))]
    assert_equal(_round_trip(db, strings)[0].value, "5")
    var none: Optional[Int] = None
    var optionals: List[AsJSON[Optional[Int]]] = [AsJSON(none)]
    assert_false(Bool(_round_trip(db, optionals)[0].value))


def test_wrapped_as_json_elements_round_trip() raises:
    var db = Connection.open_in_memory()
    var strings: List[Optional[AsJSON[String]]] = [Optional(AsJSON(String("5"))), None]
    var read = _round_trip(db, strings)
    assert_equal(read[0].value().value, "5")
    assert_false(Bool(read[1]))
    var pointers: List[ArcPointer[AsJSON[Int]]] = [ArcPointer(AsJSON(5))]
    assert_equal(_round_trip(db, pointers)[0][].value, 5)
    # A string isn't parsed again as JSON.
    with assert_raises(contains="FromSQLError.other"):
        _ = db.one_column[List[Optional[AsJSON[Int]]]]("SELECT '[\"5\"]'")


def test_matches_json_each() raises:
    """Every kind of element converts to the value SQLite's own `json_each` gives."""
    var db = Connection.open_in_memory()
    var json = String(' [ 1 , -0, 2.0, 1e2, 1E400, -9e999, 9223372036854775808, "a\\u00e9", true, false, null, [1, 2], {"a":1} ] ')
    var values = db.one_column[List[Value]]("SELECT ?1", (json,))
    var expected = List[Value]()
    var stmt = db.prepare("SELECT value FROM json_each(?1)")
    for row in stmt.query((json,)):
        expected.append(row.get[Value](0))
    assert_equal(len(values), 13)
    assert_equal(len(expected), 13)
    for i in range(11):
        assert_equal(String(values[i]), String(expected[i]))
    # SQLite removes the whitespace in a nested array; slight keeps the text as it was.
    assert_equal(String(values[11]), "[1, 2]")
    assert_equal(String(values[12]), '{"a":1}')


def test_bytes_are_still_a_blob() raises:
    var db = Connection.open_in_memory()
    var bytes: List[Byte] = [1, 2]
    assert_equal(_round_trip(db, bytes), bytes)
    with assert_raises(contains="value is TEXT, expected BLOB"):
        _ = db.one_column[List[Byte]]("SELECT '[1,2]'")
    with assert_raises(contains="value is BLOB, expected TEXT"):
        _ = db.one_column[List[Int]]("SELECT x'0102'")


def test_null_column() raises:
    var db = Connection.open_in_memory()
    assert_false(Bool(db.one_column[Optional[List[Int]]]("SELECT NULL")))
    with assert_raises(contains="value is NULL, expected TEXT"):
        _ = db.one_column[List[Int]]("SELECT NULL")


def test_invalid_json_raises() raises:
    var db = Connection.open_in_memory()
    for json in ["", "x", "{}", "1", "null", "[1", "[1,]", "[1 2]", "[1]x", "[01]", "[tru]", "[nan]"]:
        with assert_raises(contains="FromSQLError.other"):
            _ = db.one_column[List[Int]]("SELECT ?1", (String(json),))
    with assert_raises(contains="FromSQLError"):
        _ = db.one_column[List[List[Int]]]("SELECT '[[1 2]]'")


def test_elements_are_converted_strictly() raises:
    """The same rules as for a column of the element's type."""
    var db = Connection.open_in_memory()
    with assert_raises(contains="out_of_range(300)"):
        _ = db.one_column[List[Int8]]("SELECT '[1,300]'")
    with assert_raises(contains="value is TEXT"):
        _ = db.one_column[List[Int]]("SELECT '[\"1\"]'")
    with assert_raises(contains="value is INTEGER"):
        _ = db.one_column[List[String]]("SELECT '[1]'")
    with assert_raises(contains="does not fit"):
        _ = db.one_column[List[Float32]]("SELECT '[1e300]'")


def test_values_outlive_their_row() raises:
    var db = Connection.open_in_memory()
    var stmt = db.prepare(
        """SELECT '["first, long enough for the heap"]' UNION ALL SELECT '["other, long enough for the heap"]'"""
    )
    var lists = List[List[String]]()
    for row in stmt.query():
        lists.append(row.get[List[String]](0))
    assert_equal(lists[0][0], "first, long enough for the heap")
    assert_equal(lists[1][0], "other, long enough for the heap")


def test_other_sequences_round_trip() raises:
    var db = Connection.open_in_memory()
    var infinity = inf[DType.float64]()

    var deque = Deque[Float64]()
    deque.append(1.5)
    deque.append(-infinity)
    assert_true(db.one_column[Deque[Float64]]("SELECT ?1", (deque.copy(),)) == deque)

    var linked = LinkedList[String]()
    linked.append("a")
    linked.append('"b"')
    var read = db.one_column[LinkedList[String]]("SELECT ?1", (linked.copy(),))
    assert_equal(len(read), 2)
    assert_true(read == linked)

    var strings: Array[String, 3] = ["a", "", "long enough that it has to be heap allocated"]
    var read_strings = db.one_column[Array[String, 3]]("SELECT ?1", (strings.copy(),))
    for i in range(3):
        assert_equal(read_strings[i], strings[i])

    assert_equal(len(db.one_column[Deque[Int]]("SELECT '[]'")), 0)
    assert_equal(len(db.one_column[LinkedList[Int]]("SELECT '[]'")), 0)
    assert_equal(len(db.one_column[Array[Int, 0]]("SELECT '[]'")), 0)


def test_set() raises:
    var db = Connection.open_in_memory()
    var words = Set[String]()
    words.add("a")
    words.add("b")
    assert_true(db.one_column[Set[String]]("SELECT ?1", (words.copy(),)) == words)
    assert_equal(len(db.one_column[Set[Int]]("SELECT '[1, 2, 1]'")), 2)
    assert_equal(len(db.one_column[Set[Int]]("SELECT '[]'")), 0)


def test_only_lists_and_arrays_of_bytes_are_blobs() raises:
    """`ToSQL` writes the other collections as JSON even if they hold bytes."""
    var db = Connection.open_in_memory()
    var deque = Deque[Byte]()
    deque.append(7)
    assert_true(db.one_column[Deque[Byte]]("SELECT ?1", (deque.copy(),)) == deque)


def test_tuple() raises:
    var db = Connection.open_in_memory()
    # `Codepoint` and `ArcPointer` have no default value.
    comptime T = Tuple[Int, String, Optional[Float64], List[Int], Codepoint, ArcPointer[String]]
    var read = db.one_column[T]("SELECT ?1", ((1, "a", None, List[Int]([1, 2]), Codepoint("é"), String("b")),))
    assert_equal(read[0], 1)
    assert_equal(read[1], "a")
    assert_true(read[2] is None)
    assert_equal(read[3], [1, 2])
    assert_true(read[4] == Codepoint("é"))
    assert_equal(read[5][], "b")
    var pairs = db.one_column[List[Tuple[Int, String]]]("SELECT '[[1,\"a\"],[2,\"b\"]]'")
    assert_equal(pairs[1][0], 2)
    assert_equal(pairs[1][1], "b")


def test_fixed_lengths_must_match() raises:
    var db = Connection.open_in_memory()
    for json in ["[]", "[1]", "[1,2,3]"]:
        with assert_raises(contains="expected a JSON array of 2 elements"):
            _ = db.one_column[Tuple[Int, Int]]("SELECT ?1", (String(json),))
        with assert_raises(contains="expected a JSON array of 2 elements"):
            _ = db.one_column[Array[Int, 2]]("SELECT ?1", (String(json),))


def test_dict_round_trips() raises:
    var db = Connection.open_in_memory()
    var infinity = inf[DType.float64]()
    var floats: Dict[String, Float64] = {"": 1.5, 'quote " \n é': infinity, "null": -infinity, "1": 0.0}
    assert_true(db.one_column[Dict[String, Float64]]("SELECT ?1", (floats.copy(),)) == floats)
    assert_equal(len(db.one_column[Dict[String, Int]]("SELECT '{}'")), 0)
    var nested: Dict[String, Dict[String, List[Int]]] = {"a": {"b": [1, 2]}}
    var read = db.one_column[Dict[String, Dict[String, List[Int]]]]("SELECT ?1", (nested.copy(),))
    assert_equal(read["a"]["b"], [1, 2])


def test_dict_keys() raises:
    """JSON keys are strings, so other types are read from the JSON in the string."""
    var db = Connection.open_in_memory()
    var ints: Dict[Int, String] = {1: "a", -2: "b"}
    assert_true(db.one_column[Dict[Int, String]]("SELECT ?1", (ints.copy(),)) == ints)
    var bools: Dict[Bool, Int] = {True: 1, False: 2}
    assert_true(db.one_column[Dict[Bool, Int]]("SELECT ?1", (bools.copy(),)) == bools)
    var floats: Dict[Float64, Int] = {0.5: 1, inf[DType.float64](): 2}
    assert_true(db.one_column[Dict[Float64, Int]]("SELECT ?1", (floats.copy(),)) == floats)
    var tuples: Dict[Tuple[Int, String], Int] = {(1, String("a")): 2}
    var read = db.one_column[Dict[Tuple[Int, String], Int]]("SELECT ?1", (tuples.copy(),))
    assert_equal(read[(1, String("a"))], 2)


def test_dict_rejects_invalid_input() raises:
    var db = Connection.open_in_memory()
    for json in ["", "[]", "null", '{"1":1', '{"1" 1}', '{"1":1,}', "{1:1}", '{"a":1}', '{"":1}', '{"1 2":1}']:
        with assert_raises(contains="FromSQLError.other"):
            _ = db.one_column[Dict[Int, Int]]("SELECT ?1", (String(json),))
    with assert_raises(contains="out_of_range(300)"):
        _ = db.one_column[Dict[Int8, Int]]("SELECT '{\"300\":1}'")
    with assert_raises(contains="value is TEXT"):
        _ = db.one_column[Dict[String, Int]]("SELECT '{\"a\":\"1\"}'")


def test_repeated_key_raises() raises:
    var db = Connection.open_in_memory()
    with assert_raises(contains="Duplicate key"):
        _ = db.one_column[Dict[String, Int]]("SELECT '{\"a\":1,\"a\":2}'")


def test_counter() raises:
    var db = Connection.open_in_memory()
    var words = Counter[String]()
    words["a"] = 2
    words["b"] = 1
    var read = db.one_column[Counter[String]]("SELECT ?1", (words.copy(),))
    assert_equal(len(read), 2)
    assert_equal(read["a"], 2)
    assert_equal(read["b"], 1)
    assert_equal(db.one_column[Counter[Int]]("SELECT '{\"5\":3}'")[5], 3)
    with assert_raises(contains="value is REAL"):
        _ = db.one_column[Counter[String]]("SELECT '{\"a\":1.5}'")


def test_only_text_is_read_as_json() raises:
    var db = Connection.open_in_memory()
    with assert_raises(contains="value is NULL, expected TEXT"):
        _ = db.one_column[Dict[String, Int]]("SELECT NULL")
    with assert_raises(contains="value is BLOB, expected TEXT"):
        _ = db.one_column[Tuple[Int, Int]]("SELECT x'01'")
    assert_false(Bool(db.one_column[Optional[Set[Int]]]("SELECT NULL")))


struct Tracked(FromSQL, Movable):
    """Counts how many of it exist, in the `Int` whose address it's read from."""

    var count: Pointer[Int, MutUntrackedOrigin]

    def __init__(out self, value: ValueRef) raises FromSQLError:
        var address = value.as_int64()
        self.count = Pointer[Int, MutUntrackedOrigin](unsafe_from_address=Int(address))
        self.count[] += 1

    def __deinit__(deinit self):
        self.count[] -= 1


def test_errors_destroy_the_elements_already_read() raises:
    """Arrays and tuples are filled in uninitialized memory, where Mojo doesn't track what to destroy."""
    var db = Connection.open_in_memory()
    var live = 0
    var count = Pointer(to=live)
    var address = Int(count)
    var bad = String(t'[{address},{address},"x"]')
    with assert_raises(contains="value is TEXT"):
        _ = db.one_column[Tuple[Tracked, Tracked, Tracked]]("SELECT ?1", (bad,))
    assert_equal(count[], 0)
    with assert_raises(contains="value is TEXT"):
        _ = db.one_column[Array[Tracked, 3]]("SELECT ?1", (bad,))
    assert_equal(count[], 0)

    var good = String(t"[{address},{address}]")
    var pair = db.one_column[Tuple[Tracked, Tracked]]("SELECT ?1", (good,))
    assert_equal(count[], 2)
    _ = pair^
    assert_equal(count[], 0)
    var array = db.one_column[Array[Tracked, 2]]("SELECT ?1", (good,))
    assert_equal(count[], 2)
    _ = array^
    assert_equal(count[], 0)


def main() raises:
    run_suite(TestSuite.discover_tests[__functions_in_module()]())
