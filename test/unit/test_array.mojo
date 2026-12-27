"""Tests for `ValueArray` parameters and the `rarray` table-valued function."""

from harness import run_suite
from slight.connection import Connection
from slight.context import Context
from slight.vtab.array import load_module
from std.testing import TestSuite, assert_equal, assert_raises

from slight.types import PointerRef, ToSQL, ToSQLOutput, Value, ValueArray


def _db() raises -> Connection:
    var db = Connection.open_in_memory()
    load_module(db)
    return db^


def _ints(*values: Int) -> ValueArray:
    var list = List[Value]()
    for v in values:
        list.append(Value.integer(Int64(v)))
    return ValueArray(list^)


def test_values_and_types() raises:
    var db = _db()
    var a = ValueArray([Value.integer(1), Value.text("two"), Value.real(3.5), Value(), Value.blob([0xAB])])
    var stmt = db.prepare("SELECT group_concat(typeof(value) || '=' || quote(value), ',') FROM rarray(?1)")
    assert_equal(stmt.one_column[String]([a]), "integer=1,text='two',real=3.5,null=NULL,blob=X'AB'")


def test_in_clause() raises:
    var db = _db()
    db.execute_batch(
        "CREATE TABLE users (id INTEGER PRIMARY KEY, name TEXT);"
        "INSERT INTO users VALUES (1, 'ann'), (2, 'bob'), (3, 'cat'), (4, 'dan');"
    )
    var stmt = db.prepare("SELECT group_concat(name) FROM (SELECT name FROM users WHERE id IN rarray(?1) ORDER BY id)")
    assert_equal(stmt.one_column[String]([_ints(4, 1, 9)]), "ann,dan")
    # The same statement, rebound with a different array.
    assert_equal(stmt.one_column[String]([_ints(2, 3)]), "bob,cat")


def test_rowid_and_order() raises:
    var db = _db()
    var stmt = db.prepare("SELECT group_concat(rowid || ':' || value) FROM rarray(?1)")
    assert_equal(stmt.one_column[String]([_ints(30, 10, 20)]), "1:30,2:10,3:20")


def test_empty_array() raises:
    var db = _db()
    var stmt = db.prepare("SELECT count(*) FROM rarray(?1)")
    assert_equal(stmt.one_column[Int]([ValueArray(List[Value]())]), 0)


def test_non_array_argument_yields_no_rows() raises:
    var db = _db()
    var stmt = db.prepare("SELECT count(*) FROM rarray(?1)")
    assert_equal(stmt.one_column[Int]([42]), 0)
    var literal = db.prepare("SELECT count(*) FROM rarray(NULL)")
    assert_equal(literal.one_column[Int](), 0)


def test_array_reads_as_null_outside_rarray() raises:
    var db = _db()
    var stmt = db.prepare("SELECT ?1 IS NULL")
    assert_equal(stmt.one_column[Bool]([_ints(1, 2)]), True)


def test_sqlite_releases_its_reference() raises:
    var a = _ints(1, 2, 3)
    assert_equal(a.values.count(), 1)
    var db = _db()
    var stmt = db.prepare("SELECT count(*) FROM rarray(?1)")
    stmt.bind_parameter(a, 1)
    # The statement holds a reference until the parameter is cleared or rebound.
    assert_equal(a.values.count(), 2)
    stmt.clear_bindings()
    assert_equal(a.values.count(), 1)

    # Parameters bound through `query` are released when the statement is finalized.
    assert_equal(stmt.one_column[Int]([a]), 3)
    stmt^.finalize()
    assert_equal(a.values.count(), 1)


def _make_array(mut ctx: Context) raises -> ValueArray:
    var list = List[Value]()
    for i in range(ctx.get_int64(0)):
        list.append(Value.integer(i * 10))
    return ValueArray(list^)


def test_function_result_feeds_rarray() raises:
    var db = _db()
    db.create_scalar_function[_make_array]("make_array", n_arg=1)
    var stmt = db.prepare("SELECT group_concat(value) FROM rarray(make_array(3))")
    assert_equal(stmt.one_column[String](), "0,10,20")


def test_unbound_output_does_not_take_a_reference() raises:
    # A pointer output only boxes a copy when SQLite takes it, so dropping one can't leak.
    var a = _ints(1, 2)
    var output = a.to_sql()
    assert_equal(a.values.count(), 1)
    _ = output^


@fieldwise_init
struct _Point(Copyable, ToSQL):
    var x: Int
    var y: Int

    def to_sql[ref_origin: ImmOrigin, //](ref[ref_origin] self) -> ToSQLOutput[ref_origin]:
        return PointerRef[ref_origin].to(self, "test_point".as_c_string_span())


def _point_sum(mut ctx: Context) raises -> Int:
    var p = ctx.get_pointer[_Point](0, "test_point".as_c_string_span())
    if not p:
        return -1
    return p.value()[].x + p.value()[].y


def test_custom_pointer_type() raises:
    var db = Connection.open_in_memory()
    db.create_scalar_function[_point_sum]("point_sum", n_arg=1)
    var stmt = db.prepare("SELECT point_sum(?1)")
    assert_equal(stmt.one_column[Int]([_Point(3, 4)]), 7)
    # A different tag (or a plain value) isn't readable as a `_Point`.
    assert_equal(stmt.one_column[Int]([_ints(1)]), -1)
    assert_equal(stmt.one_column[Int]([5]), -1)


def test_eponymous_only() raises:
    var db = _db()
    with assert_raises():
        db.execute_batch("CREATE VIRTUAL TABLE a USING rarray")


def main() raises:
    run_suite(TestSuite.discover_tests[__functions_in_module()]())
