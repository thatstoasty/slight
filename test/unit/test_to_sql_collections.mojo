"""Collections bound as a single parameter: bytes as a BLOB, anything else as a JSON array in TEXT."""
from harness import run_suite
from slight.connection import Connection
from slight.types.to_sql import ToSQL, ToSQLOutput
from slight.types.value import Value
from std.collections import Counter, Deque, LinkedList, Set
from std.memory import ArcPointer, OwnedPointer
from std.testing import TestSuite, assert_equal, assert_raises
from std.utils import Variant
from std.utils.numerics import inf, nan


comptime QUOTE = "SELECT typeof(?1) || ':' || ?1"


@fieldwise_init
struct Tag(Copyable):
    """Converts to an owned TEXT value that needs escaping."""

    var name: String


__extension Tag(ToSQL):
    def to_sql[ref_origin: ImmOrigin, //](ref[ref_origin] self) -> ToSQLOutput[ref_origin]:
        return Value.text(String('"', self.name, '"'))


def test_each_collection() raises:
    var db = Connection.open_in_memory()
    var list: List[Int] = [1, 2, 3]
    assert_equal(db.one_column[String](QUOTE, (list.copy(),)), "text:[1,2,3]")
    assert_equal(db.one_column[String](QUOTE, (Span(list),)), "text:[1,2,3]")
    var array: Array[Int, 3] = [1, 2, 3]
    assert_equal(db.one_column[String](QUOTE, (array^,)), "text:[1,2,3]")
    var deque: Deque[Int] = [1, 2, 3]
    assert_equal(db.one_column[String](QUOTE, (deque^,)), "text:[1,2,3]")
    var linked: LinkedList[Int] = [1, 2, 3]
    assert_equal(db.one_column[String](QUOTE, (linked^,)), "text:[1,2,3]")
    var set: Set[Int] = {1, 2, 3}
    assert_equal(db.one_column[String](QUOTE, (set^,)), "text:[1,2,3]")


def test_empty() raises:
    var db = Connection.open_in_memory()
    assert_equal(db.one_column[String](QUOTE, (List[Int](),)), "text:[]")


def test_element_types() raises:
    var db = Connection.open_in_memory()
    assert_equal(db.one_column[String](QUOTE, ([True, False],)), "text:[1,0]")
    assert_equal(db.one_column[String](QUOTE, ([1.5, -2.0],)), "text:[1.5,-2.0]")
    var optionals: List[Optional[Int]] = [Optional(1), None]
    assert_equal(db.one_column[String](QUOTE, (optionals^,)), "text:[1,null]")
    assert_equal(db.one_column[String](QUOTE, ([Tag("a")],)), 'text:["\\"a\\""]')


def test_strings_round_trip_through_sqlite_json() raises:
    var db = Connection.open_in_memory()
    var text = String('quote " backslash \\ newline \n control \x01 é')
    var list: List[String] = [String("first"), text]
    assert_equal(db.one_column[String]("SELECT ?1 ->> 1", (list.copy(),)), text)
    assert_equal(db.one_column[Int]("SELECT json_array_length(?1)", (list^,)), 2)


def test_non_finite_floats_are_valid_json() raises:
    var db = Connection.open_in_memory()
    var values = [nan[DType.float64](), inf[DType.float64](), -inf[DType.float64]()]
    assert_equal(db.one_column[String](QUOTE, (values.copy(),)), "text:[null,9e999,-9e999]")
    assert_equal(db.one_column[Int]("SELECT json_valid(?1)", (values^,)), 1)


def test_non_finite_floats_survive_sqlite_json() raises:
    """SQLite's JSON functions read the `9e999` back as an infinity, and `null` as NULL."""
    var db = Connection.open_in_memory()
    var infinity = inf[DType.float64]()
    var values: List[Float64] = [infinity, -infinity, nan[DType.float64](), Float64.max_finite]
    assert_equal(db.one_column[Float64]("SELECT ?1 ->> 0", (values.copy(),)), infinity)
    assert_equal(db.one_column[Float64]("SELECT ?1 ->> 1", (values.copy(),)), -infinity)
    assert_equal(db.one_column[String]("SELECT typeof(?1 ->> 2)", (values.copy(),)), "null")
    assert_equal(db.one_column[Float64]("SELECT ?1 ->> 3", (values^,)), Float64.max_finite)

    var narrow: List[Float32] = [inf[DType.float32](), -inf[DType.float32](), nan[DType.float32]()]
    assert_equal(db.one_column[String](QUOTE, (narrow^,)), "text:[9e999,-9e999,null]")
    var dict: Dict[String, Float64] = {"a": infinity, "b": -infinity, "c": nan[DType.float64]()}
    assert_equal(db.one_column[String](QUOTE, (dict^,)), 'text:{"a":9e999,"b":-9e999,"c":null}')


def test_integer_extremes_in_json() raises:
    var db = Connection.open_in_memory()
    var values: List[Int64] = [Int64.min, Int64.max]
    assert_equal(db.one_column[Int64]("SELECT ?1 ->> 0", (values.copy(),)), Int64.min)
    assert_equal(db.one_column[Int64]("SELECT ?1 ->> 1", (values^,)), Int64.max)


def test_nested_collections_are_not_quoted_again() raises:
    var db = Connection.open_in_memory()
    var lists: List[List[Int]] = [[1, 2], List[Int](), [3]]
    assert_equal(db.one_column[String](QUOTE, (lists^,)), "text:[[1,2],[],[3]]")
    var tuples = [(1, String("a")), (2, String("b"))]
    assert_equal(db.one_column[String](QUOTE, (tuples^,)), 'text:[[1,"a"],[2,"b"]]')
    var dicts = [{"k": 1}]
    assert_equal(db.one_column[String](QUOTE, (dicts^,)), 'text:[{"k":1}]')


def test_bytes_stay_a_blob() raises:
    var db = Connection.open_in_memory()
    var bytes: List[Byte] = [1, 2]
    assert_equal(db.one_column[String]("SELECT quote(?1)", (Span(bytes),)), "X'0102'")
    assert_equal(db.one_column[String]("SELECT quote(?1)", (bytes.copy(),)), "X'0102'")


def test_blob_elements_raise() raises:
    var db = Connection.open_in_memory()
    var blobs: List[List[Byte]] = [[Byte(1)]]
    with assert_raises(contains="JSON cannot hold BLOB values"):
        _ = db.one_column[String](QUOTE, (blobs^,))


def test_json_output_owns_its_text() raises:
    """The JSON is computed, so the output must not borrow from a string that `to_sql` freed."""
    var list: List[Int] = [1]
    var tuple = (1, 2)
    var from_list = list.to_sql()
    var from_tuple = tuple.to_sql()
    match from_list:
        case .owned(value):
            assert_equal(String(value), "[1]")
        case _:
            raise Error("expected an owned value")
    match from_tuple:
        case .owned(value):
            assert_equal(String(value), "[1,2]")
        case _:
            raise Error("expected an owned value")


def test_tuple_uses_to_sql() raises:
    var db = Connection.open_in_memory()
    var optional: Optional[Int] = None
    var tuple = (1, True, 1.5, String('a"b'), Tag("t"), optional, (2, String("c")))
    assert_equal(db.one_column[String](QUOTE, (tuple^,)), 'text:[1,1,1.5,"a\\"b","\\"t\\"",null,[2,"c"]]')


def test_variant_binds_active_value() raises:
    var db = Connection.open_in_memory()
    comptime V = Variant[Int, String, List[Int]]
    assert_equal(db.one_column[String](QUOTE, (V(5),)), "integer:5")
    assert_equal(db.one_column[String](QUOTE, (V(String("hi")),)), "text:hi")
    assert_equal(db.one_column[String](QUOTE, (V(List[Int]([1, 2])),)), "text:[1,2]")


def test_nested_variants_and_optionals() raises:
    """Text is quoted only when the value held isn't JSON already."""
    var db = Connection.open_in_memory()
    comptime V = Variant[Int, String, List[Int]]
    var variants: List[V] = [V(5), V(String("[1]")), V(List[Int]([1, 2]))]
    assert_equal(db.one_column[String](QUOTE, (variants^,)), 'text:[5,"[1]",[1,2]]')
    var optionals: List[Optional[List[Int]]] = [Optional(List[Int]([1])), None]
    assert_equal(db.one_column[String](QUOTE, (optionals^,)), "text:[[1],null]")
    assert_equal(db.one_column[String](QUOTE, (List([Optional(String("a"))]),)), 'text:["a"]')


def test_dict_uses_to_sql() raises:
    var db = Connection.open_in_memory()
    var flags: Dict[String, Bool] = {"a": True, 'q"': False}
    assert_equal(db.one_column[String](QUOTE, (flags^,)), 'text:{"a":1,"q\\"":0}')
    assert_equal(db.one_column[String](QUOTE, (Dict[String, Int](),)), "text:{}")
    var lists: Dict[String, List[Int]] = {"a": [1, 2], "b": []}
    assert_equal(db.one_column[String](QUOTE, (lists^,)), 'text:{"a":[1,2],"b":[]}')
    var nested: Dict[String, Dict[String, String]] = {"a": {"b": "c"}}
    assert_equal(db.one_column[String]("SELECT ?1 ->> '$.a.b'", (nested^,)), "c")


def test_dict_keys_become_strings() raises:
    var db = Connection.open_in_memory()
    var ints: Dict[Int, Float64] = {1: 1.5, 2: 2.5}
    assert_equal(db.one_column[String](QUOTE, (ints^,)), 'text:{"1":1.5,"2":2.5}')
    var tuples: Dict[Tuple[Int, String], Int] = {(1, String("a")): 2}
    assert_equal(db.one_column[Int]("SELECT json_valid(?1)", (tuples.copy(),)), 1)
    assert_equal(db.one_column[String]("SELECT key FROM json_each(?1)", (tuples^,)), '[1,"a"]')


def test_dict_with_blob_values_raises() raises:
    var db = Connection.open_in_memory()
    var blobs: Dict[String, List[Byte]] = {"a": [1]}
    with assert_raises(contains="JSON cannot hold BLOB values"):
        _ = db.one_column[String](QUOTE, (blobs^,))


def test_counter() raises:
    var db = Connection.open_in_memory()
    var words = Counter[String]()
    words["a"] = 2
    words["b"] = 1
    assert_equal(db.one_column[String](QUOTE, (words^,)), 'text:{"a":2,"b":1}')
    var flags = Counter[Bool]()
    flags[True] = 3
    assert_equal(db.one_column[String](QUOTE, (flags^,)), 'text:{"1":3}')


def test_pointers_bind_their_pointee() raises:
    var db = Connection.open_in_memory()
    var number = 5
    assert_equal(db.one_column[String](QUOTE, (Pointer(to=number),)), "integer:5")
    assert_equal(db.one_column[String](QUOTE, (OwnedPointer(5),)), "integer:5")
    assert_equal(db.one_column[String](QUOTE, (ArcPointer(5),)), "integer:5")

    var text = String("a string long enough that it has to be heap allocated")
    assert_equal(db.one_column[String](QUOTE, (Pointer(to=text),)), "text:" + text)
    assert_equal(db.one_column[String](QUOTE, (OwnedPointer(text),)), "text:" + text)
    assert_equal(db.one_column[String](QUOTE, (ArcPointer(text),)), "text:" + text)

    var bytes: List[Byte] = [1, 2]
    assert_equal(db.one_column[String]("SELECT quote(?1)", (ArcPointer(bytes^),)), "X'0102'")


def test_nested_pointers() raises:
    """Text behind a pointer is quoted only if it isn't JSON already."""
    var db = Connection.open_in_memory()
    var strings: List[ArcPointer[String]] = [ArcPointer(String("[1]"))]
    assert_equal(db.one_column[String](QUOTE, (strings^,)), 'text:["[1]"]')
    var lists: List[ArcPointer[List[Int]]] = [ArcPointer(List[Int]([1, 2]))]
    assert_equal(db.one_column[String](QUOTE, (lists^,)), "text:[[1,2]]")


def main() raises:
    run_suite(TestSuite.discover_tests[__functions_in_module()]())
