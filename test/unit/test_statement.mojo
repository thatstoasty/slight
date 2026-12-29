from harness import run_suite
from slight.connection import Connection
from slight.error import SlightError
from slight.result import SqliteResult
from slight.row import Row
from slight.sqlite3.db import sqlite3_next_stmt
from slight.sqlite3.statement import sqlite3_stmt
from slight.statement import InvalidColumnIndexError, InvalidColumnNameError
from slight.trace import StatementStatus
from slight.types.from_sql import FromSQL, FromSQLError
from slight.types.value_ref import ValueRef
from std.testing import TestSuite, assert_equal, assert_false, assert_raises, assert_true


def test_execute_named() raises:
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE foo(x INTEGER)")

    # TODO: Because the tuple literal syntax is not supported anymore ATM, use the initializer format.
    assert_equal(
        db.execute("INSERT INTO foo(x) VALUES (:x)", {":x": 1}),
        1
    )
    assert_equal(
        db.execute("INSERT INTO foo(x) VALUES (:x)", {":x": 2}),
        1
    )
    assert_equal(
        db.execute("INSERT INTO foo(x) VALUES (:x)", {":x": 3}),
        1
    )

    def get_int32(r: Row) raises -> Int32:
        return Int32(r.get[Int](0))

    assert_equal(
        db.one_row(
            "SELECT SUM(x) FROM foo WHERE x > :x", get_int32,
            {":x": 0}),
        6
    )
    assert_equal(
        db.one_row(
            "SELECT SUM(x) FROM foo WHERE x > :x", get_int32,
            {":x": 1}),
        5
    )


# BROKEN
def test_stmt_execute_named() raises:
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE test (id INTEGER PRIMARY KEY NOT NULL, name TEXT NOT NULL, flag INTEGER)")

    var stmt = db.prepare("INSERT INTO test (name) VALUES (:name)")
    _ = stmt.execute({":name": "one"})
    _ = stmt.execute({":name": "one"})

    def get_count(r: Row) raises -> Int:
        return r.get[Int](0)

    var stmt2 = db.prepare("SELECT COUNT(*) FROM test WHERE name = :name")
    assert_equal(
        stmt2.one_row(get_count, {":name": "one"}),
        2
    )


def test_query_named() raises:
    var db = Connection.open_in_memory()
    db.execute_batch("""CREATE TABLE test (id INTEGER PRIMARY KEY NOT NULL, name TEXT NOT NULL, flag INTEGER);
    INSERT INTO test(id, name) VALUES (1, "one");""")

    var stmt = db.prepare("SELECT id FROM test where name = :name")
    var rows = stmt.query({":name": "one"})
    for row in rows:
        assert_equal(row.get[Int](0), 1)


def test_query_params() raises:
    var db = Connection.open_in_memory()
    db.execute_batch("""CREATE TABLE test (id INTEGER PRIMARY KEY NOT NULL, name TEXT NOT NULL, flag INTEGER);
    INSERT INTO test(id, name) VALUES (1, "one");""")

    var stmt = db.prepare("SELECT id FROM test where name = ?1")
    var rows = stmt.query(["one"])
    for row in rows:
        assert_equal(row.get[Int](0), 1)


def test_query_map_named() raises:
    var db = Connection.open_in_memory()
    db.execute_batch("""CREATE TABLE test (id INTEGER PRIMARY KEY NOT NULL, name TEXT NOT NULL, flag INTEGER);
    INSERT INTO test(id, name) VALUES (1, "one");""")

    def get_doubled_id(r: Row) -> Int:
        try:
            return r.get[Int](0) * 2
        except:
            return 0

    var stmt = db.prepare("SELECT id FROM test where name = :name")
    for row in stmt.query(get_doubled_id, {":name": "one"}):
        assert_equal(row, 2)


@fieldwise_init
struct TestStruct(Writable):
    var id: Int
    var name: String
    var flag: Int


def test_query_as_type_named() raises:
    var db = Connection.open_in_memory()
    db.execute_batch("""CREATE TABLE test (id INTEGER PRIMARY KEY NOT NULL, name TEXT NOT NULL, flag INTEGER);
    INSERT INTO test(id, name, flag) VALUES (1, "one", 7);""")

    # Select every column the struct declares: a narrower SELECT makes the
    # field-count check fail, which currently ends iteration silently and would
    # make this test vacuous.
    var stmt = db.prepare("SELECT id, name, flag FROM test where name = :name")
    var seen = 0
    for row in stmt.query[T=TestStruct]({":name": "one"}):
        seen += 1
        assert_equal(row.id, 1)
        assert_equal(row.name, "one")
        assert_equal(row.flag, 7)
    assert_equal(seen, 1)


def test_missing_named_parameter_raises() raises:
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE test (x TEXT, y TEXT)")

    var stmt = db.prepare("INSERT INTO test (x, y) VALUES (:x, :y)")
    with assert_raises(contains="No value given for parameter :y"):
        _ = stmt.execute({":x": "one"})
    # The statement can still be used, and a value from an earlier execution isn't reused.
    _ = stmt.execute({":x": "one", ":y": "two"})
    with assert_raises(contains="No value given for parameter :x"):
        _ = stmt.execute({":y": "three"})
    var empty: Dict[String, String] = {}
    with assert_raises(contains="No value given for parameter :x"):
        _ = stmt.execute(empty)
    assert_equal(db.one_column[Int]("SELECT count(*) FROM test"), 1)


def test_dict_parameters() raises:
    var db = Connection.open_in_memory()
    # A name used twice is one parameter.
    assert_equal(db.one_column[Int]("SELECT :a + :a + @b", {":a": 1, "@b": 5}), 7)
    # NULL has to be asked for.
    var values: Dict[String, Optional[Int]] = {":a": 1, ":b": None}
    assert_true(db.one_column[Bool]("SELECT :a = 1 AND :b IS NULL", values))
    # Keys can be positions.
    var positions: Dict[Int, Int] = {2: 20, 1: 1}
    assert_equal(db.one_column[Int]("SELECT ?1 + ?2", positions), 21)
    with assert_raises(contains="No value given for parameter ?3"):
        _ = db.one_column[Int]("SELECT ?1 + ?2 + ?3", positions)
    # Neither nameless parameters nor indexes out of range are ignored.
    var one: Dict[Int, Int] = {1: 1}
    with assert_raises(contains="No value given for parameter ?2"):
        _ = db.one_column[Int]("SELECT ? + ?", one)
    for index in [-1, 0, 3]:
        var bad: Dict[Int, Int] = {1: 1, index: 1}
        with assert_raises(contains="SQLITE_RANGE"):
            _ = db.one_column[Int]("SELECT ?1 + ?2", bad)


def test_bind_parameter_leaves_others_null() raises:
    """Binding by hand and stepping works as in SQLite: a parameter that was never bound is NULL."""
    var db = Connection.open_in_memory()
    var stmt = db.prepare("SELECT :x, :y")
    stmt.bind_parameter(1, stmt.parameter_index(":x").value())
    assert_true(stmt.step())
    match stmt.value_ref(0):
        case .integer(value):
            assert_equal(value, 1)
        case _:
            raise Error("Expected an INTEGER!")
    match stmt.value_ref(1):
        case .null():
            pass
        case _:
            raise Error("Expected NULL value!")


def test_insert() raises:
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE foo(x INTEGER UNIQUE)")
    var stmt = db.prepare("INSERT OR IGNORE INTO foo (x) VALUES (?1)")
    assert_equal(stmt.insert([1]), 1)
    assert_equal(stmt.insert([2]), 2)

    with assert_raises(contains="StatementChangedRowsError(row_count=0)"):
        _ = stmt.insert([1])

    var multi = db.prepare("INSERT INTO foo (x) SELECT 3 UNION ALL SELECT 4")
    with assert_raises(contains="StatementChangedRowsError(row_count=2)"):
        _ = multi.insert()


def test_insert_different_tables() raises:
    var db = Connection.open_in_memory()
    db.execute_batch("""
    CREATE TABLE foo(x INTEGER);
    CREATE TABLE bar(x INTEGER);
    """)

    var stmt = db.prepare("INSERT INTO foo VALUES (10)")
    assert_equal(stmt.insert(), 1)

    stmt = db.prepare("INSERT INTO bar VALUES (10)")
    assert_equal(stmt.insert(), 1)


def test_exists() raises:
    var db = Connection.open_in_memory()
    db.execute_batch("""CREATE TABLE foo(x INTEGER);
    INSERT INTO foo VALUES(1);
    INSERT INTO foo VALUES(2);
    """)
    var stmt = db.prepare("SELECT 1 FROM foo WHERE x = ?1")
    assert_true(stmt.exists([1]))

    # TODO: How can I reuse statements after a value has been bound?
    # The statement is reset for execute, but not query
    # assert_true(stmt.exists([2]))
    # assert_false(stmt.exists([0]))


def test_list_params() raises:
    var db = Connection.open_in_memory()

    def get_string(r: Row) raises -> String:
        return r.get[String](0)

    var params: List[String] = ["abc"]
    var s = db.one_row("SELECT printf('[%s]', ?1)", get_string, params)
    assert_equal(s, "[abc]")


def test_array_params() raises:
    var db = Connection.open_in_memory()

    def get_string(r: Row) raises -> String:
        return r.get[String](0)

    var s = db.one_row("SELECT printf('[%s]', ?1)", get_string, ["abc"])
    assert_equal(s, "[abc]")


def test_dict_params() raises:
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE foo(x INTEGER);")

    assert_equal(
        db.execute("INSERT INTO foo(x) VALUES (:x)", {":x": 1}),
        1
    )


def test_tuple_params() raises:
    var db = Connection.open_in_memory()

    def get_string(r: Row) raises -> String:
        return r.get[String](0)

    var s = db.one_row("SELECT printf('[%s]', ?1)", get_string, ("abc",))
    assert_equal(s, "[abc]")

    var s2 = db.one_row(
        "SELECT printf('%d %s %d', ?1, ?2, ?3)", get_string,
        (1, "abc", 2)
    )
    assert_equal(s2, "1 abc 2")

    var s3 = db.one_row(
        "SELECT printf('%d %s %d %d', ?1, ?2, ?3, ?4)", get_string,
        (1, "abc", 2, 4)
    )
    assert_equal(s3, "1 abc 2 4")

    # Large tuple test
    var query = """SELECT printf(
        '%d %s | %d %s | %d %s | %d %s || %d %s | %d %s | %d %s | %d %s',
        ?1, ?2, ?3, ?4,
        ?5, ?6, ?7, ?8,
        ?9, ?10, ?11, ?12,
        ?13, ?14, ?15, ?16
    )"""
    var s4 = db.one_row(
        query, get_string,
        (0, "a", 1, "b", 2, "c", 3, "d", 4, "e", 5, "f", 6, "g", 7, "h")
    )
    assert_equal(s4, "0 a | 1 b | 2 c | 3 d || 4 e | 5 f | 6 g | 7 h")


def test_query_row() raises:
    var db = Connection.open_in_memory()

    def get_int64(r: Row) raises -> Int64:
        return r.get[Int64](0)

    db.execute_batch("""CREATE TABLE foo(x INTEGER, y INTEGER);
    INSERT INTO foo VALUES(1, 3);
    INSERT INTO foo VALUES(2, 4);""")
    var stmt = db.prepare("SELECT y FROM foo WHERE x = ?1")
    var y = stmt.one_row(get_int64, [1])
    assert_equal(y, 3)


def query_one() raises:
    var db = Connection.open_in_memory()

    def get_int64(r: Row) raises -> Int64:
        return r.get[Int64](0)

    db.execute_batch("CREATE TABLE foo(x INTEGER, y INTEGER);")
    var stmt = db.prepare("SELECT y FROM foo WHERE x = ?1")

    # This should return no rows error
    with assert_raises(contains="Query returned no rows"):
        _ = stmt.one_row(get_int64, [1])

    db.execute_batch("INSERT INTO foo VALUES(1, 3);")
    var y2 = stmt.one_row(get_int64, [1])
    assert_equal(y2, 3)

    db.execute_batch("INSERT INTO foo VALUES(1, 3);")
    # This should return more than one row error
    # TODO: Implement query_one method that validates single row
    # with assert_raises(contains="Query returned more than one row"):
    #     _ = stmt.query_one[get_int64]([1])


def test_query_by_column_name() raises:
    var db = Connection.open_in_memory()

    def get_string(r: Row) raises -> Int:
        return r.get[Int]("y")

    db.execute_batch("""BEGIN;
    CREATE TABLE foo(x INTEGER, y INTEGER);
    INSERT INTO foo VALUES(1, 3);
    END;""")
    var stmt = db.prepare("SELECT y FROM foo")
    var y = stmt.one_row(get_string)
    assert_equal(y, 3)


def test_query_by_column_name_ignore_case() raises:
    var db = Connection.open_in_memory()

    def get_int(r: Row) raises -> Int:
        return r.get[Int]("y")

    db.execute_batch("""BEGIN;
    CREATE TABLE foo(x INTEGER, y INTEGER);
    INSERT INTO foo VALUES(1, 3);
    END;""")
    var stmt = db.prepare("SELECT y as Y FROM foo")
    var y = stmt.one_row(get_int)
    assert_equal(y, 3)


def test_expanded_sql() raises:
    var db = Connection.open_in_memory()
    var stmt = db.prepare("SELECT ?1")
    stmt.bind_parameter(1, 1)
    assert_equal(stmt.expanded_sql().value(), "SELECT 1")


def test_bind_parameters() raises:
    var db = Connection.open_in_memory()

    def get_int(r: Row) raises -> Int:
        return r.get[Int](0)

    # Test with list of parameters - one_row doesn't directly support List types like this
    # Instead we'll test parameter binding through the execute path
    var s = db.one_row("SELECT ?1 + ?2", get_int, [5, 10])
    assert_equal(s, 15)


# def test_parameter_name() raises:
#     var db = Connection.open_in_memory()

#     db.execute_batch("CREATE TABLE test (name TEXT, value INTEGER)")
#     var stmt = db.prepare("INSERT INTO test (name, value) VALUES (:name, ?3)")

#     # TODO: parameter_name method is not yet implemented
#     # Test parameter name retrieval
#     # var name1 = stmt.parameter_name(1)
#     # assert_true(name1 is not None)
#     # if name1:
#     #     assert_equal(name1.value(), ":name")

#     # var name0 = stmt.parameter_name(0)
#     # assert_true(name0 is None)

#     # var name2 = stmt.parameter_name(2)
#     # assert_true(name2 is None)

#     # For now, just test that the statement can be prepared
#     assert_true(stmt.column_count() == 0)


def test_empty_stmt() raises:
    var db = Connection.open_in_memory()
    with assert_raises(contains="NoStatementError"):
        _ = db.prepare("")


def test_comment_stmt() raises:
    var db = Connection.open_in_memory()
    with assert_raises(contains="NoStatementError"):
        _ = db.prepare("/*SELECT 1;*/")


def test_comment_and_sql_stmt() raises:
    var db = Connection.open_in_memory()
    _ = db.prepare("/* ... */ SELECT 1;")


def test_semi_colon_stmt() raises:
    var db = Connection.open_in_memory()
    with assert_raises(contains="NoStatementError"):
        _ = db.prepare(";")


def test_utf16_conversion() raises:
    var db = Connection.open_in_memory()

    def get_string(r: Row) raises -> String:
        return r.get[String](0)

    # TODO: pragma_update and pragma_query_value are not yet implemented
    # db.execute("PRAGMA encoding = 'UTF-16le'")
    # var encoding = db.one_row("PRAGMA encoding", get_string)
    # assert_equal(encoding, "UTF-16le")

    db.execute_batch("CREATE TABLE foo(x TEXT)")
    var expected = "テスト"
    _ = db.execute("INSERT INTO foo(x) VALUES (?1)", [expected])
    var actual = db.one_row("SELECT x FROM foo", get_string)
    assert_equal(actual, expected)


def test_is_explain() raises:
    var db = Connection.open_in_memory()
    var stmt = db.prepare("EXPLAIN SELECT 1;")
    assert_true(stmt.is_explain() == .explain)
    assert_true(db.prepare("EXPLAIN QUERY PLAN SELECT 1;").is_explain() == .explain_query_plan)
    assert_true(db.prepare("SELECT 1;").is_explain() == .other)


def test_is_read_only() raises:
    var db = Connection.open_in_memory()
    var stmt = db.prepare("SELECT 1;")
    assert_true(stmt.is_read_only())


def test_column_name_in_error() raises:
    var db = Connection.open_in_memory()
    db.execute_batch("""BEGIN;
        CREATE TABLE foo(x INTEGER, y TEXT);
        INSERT INTO foo VALUES(4, NULL);
        END;""")

    def get_string_from_x(r: Row) raises -> String:
        return r.get[String](0)

    def get_string_from_y(r: Row) raises -> String:
        return r.get[String]("y")

    var stmt = db.prepare("SELECT x as renamed, y FROM foo")
    var rows = stmt.query()

    for row in rows:
        # Test getting integer column as string (should fail)
        with assert_raises(contains="FromSQLError.invalid_type"):
            _ = row.get[String](0)

        # Test getting NULL column as string (should fail)
        with assert_raises(contains="FromSQLError.invalid_type"):
            _ = row.get[String]("y")

        break  # Only test first row


def test_column_name_reference() raises:
    """The `column_name` reference should stay valid until `stmt` is reprepared (or
    reset) even if DB schema is altered (SQLite documentation is
    ambiguous here because it says reference "is valid until (...) the next
    call to `sqlite3_column_name()` or `sqlite3_column_name16()` on the same
    column.". We assume that reference is valid if only
    `sqlite3_column_name()` is used)."""
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE y (x);")
    var stmt = db.prepare("SELECT x FROM y;")
    var column_name = stmt.column_name(0)
    assert_equal(column_name, "x")

    db.execute_batch("ALTER TABLE y RENAME COLUMN x TO z;")
    # column name is not refreshed until statement is re-prepared
    var same_column_name = stmt.column_name(0)
    assert_equal(same_column_name, column_name)


def test_column_names_survive_reprepare() raises:
    """Column names are copies, so a schema change that makes `step()` re-prepare
    the statement (freeing SQLite's copies) leaves them intact."""
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE y (x); INSERT INTO y VALUES (1);")
    var stmt = db.prepare("SELECT * FROM y;")
    var names = stmt.column_names()
    db.execute_batch("ALTER TABLE y RENAME COLUMN x TO renamed_column;")
    for _ in stmt.query():
        pass
    assert_equal(names[0], "x")
    assert_equal(stmt.column_name(0), "renamed_column")


def test_get_status_is_zero_before_running() raises:
    var db = Connection.open_in_memory()
    var stmt = db.prepare("SELECT 1")

    # Counters start at zero on a freshly prepared statement.
    assert_equal(stmt.get_status(StatementStatus.RUN), 0)
    assert_equal(stmt.get_status(StatementStatus.VM_STEP), 0)


def test_get_status_counts_runs() raises:
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE t(a INTEGER); INSERT INTO t VALUES (1),(2),(3);")
    var stmt = db.prepare("SELECT a FROM t ORDER BY a")

    while stmt.step():
        pass
    assert_equal(stmt.get_status(StatementStatus.RUN), 1)
    assert_true(stmt.get_status(StatementStatus.VM_STEP) > 0)

    # Counters accumulate across executions rather than resetting per run.
    stmt.reset()
    while stmt.step():
        pass
    assert_equal(stmt.get_status(StatementStatus.RUN), 2)


def test_get_status_does_not_reset() raises:
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE t(a INTEGER); INSERT INTO t VALUES (1),(2);")
    var stmt = db.prepare("SELECT a FROM t")

    while stmt.step():
        pass

    var first = stmt.get_status(StatementStatus.VM_STEP)
    var second = stmt.get_status(StatementStatus.VM_STEP)
    assert_true(first > 0)
    assert_equal(first, second)


def test_get_status_reset_returns_prior_value_and_clears() raises:
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE t(a INTEGER); INSERT INTO t VALUES (1),(2),(3);")
    var stmt = db.prepare("SELECT a FROM t ORDER BY a")

    while stmt.step():
        pass

    var before = stmt.get_status(StatementStatus.VM_STEP)
    assert_true(before > 0)

    # Resetting reports the value it just cleared...
    assert_equal(stmt.get_status(StatementStatus.VM_STEP, reset=True), before)
    # ...and the counter is zero afterwards.
    assert_equal(stmt.get_status(StatementStatus.VM_STEP), 0)


def test_get_status_reset_only_clears_the_requested_counter() raises:
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE t(a INTEGER); INSERT INTO t VALUES (1),(2),(3);")
    var stmt = db.prepare("SELECT a FROM t ORDER BY a")

    while stmt.step():
        pass

    _ = stmt.get_status(StatementStatus.VM_STEP, reset=True)
    # RUN is untouched by resetting VM_STEP.
    assert_equal(stmt.get_status(StatementStatus.RUN), 1)


def test_status_reflects_query_plan() raises:
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE t(a INTEGER); INSERT INTO t VALUES (3),(1),(2);")

    # An ORDER BY over an unindexed column requires a sort and a full scan.
    var sorted_stmt = db.prepare("SELECT a FROM t ORDER BY a")
    while sorted_stmt.step():
        pass
    assert_true(sorted_stmt.get_status(StatementStatus.SORT) > 0)
    assert_true(sorted_stmt.get_status(StatementStatus.FULLSCAN_STEP) > 0)

    # A constant SELECT touches no table and needs no sort.
    var trivial = db.prepare("SELECT 1")
    _ = trivial.step()
    assert_equal(trivial.get_status(StatementStatus.SORT), 0)
    assert_equal(trivial.get_status(StatementStatus.FULLSCAN_STEP), 0)


# ===----------------------------------------------------------------------=== #
# Row iteration: error reporting and statement reset
# ===----------------------------------------------------------------------=== #

# `abs()` of the minimum Int64 overflows, so this query fails while stepping to its second row.
comptime OVERFLOW_ON_ROW_2 = (
    "SELECT abs(x) FROM (SELECT 1 AS x UNION ALL SELECT -9223372036854775808 UNION ALL SELECT 3)"
)


def _get_int(r: Row) raises -> Int64:
    return r.get[Int64](0)


@fieldwise_init
struct _IntRow:
    var x: Int64


def test_rows_next_raises_step_error() raises:
    var db = Connection.open_in_memory()
    var stmt = db.prepare(OVERFLOW_ON_ROW_2)
    var rows = stmt.query()
    assert_equal(rows.next().value().get[Int64](0), 1)
    with assert_raises(contains="integer overflow"):
        _ = rows.next()
    # A failed statement is finished: it must not silently restart the query.
    assert_false(rows.next())


def test_for_loop_stores_step_error() raises:
    var db = Connection.open_in_memory()
    var stmt = db.prepare(OVERFLOW_ON_ROW_2)
    var rows = stmt.query()
    var seen = 0
    for _ in rows:
        seen += 1
    assert_equal(seen, 1)
    with assert_raises(contains="integer overflow"):
        rows.raise_if_error()


def test_for_loop_without_error_does_not_raise() raises:
    var db = Connection.open_in_memory()
    var stmt = db.prepare("SELECT 1 UNION ALL SELECT 2")
    var rows = stmt.query()
    var seen = 0
    for _ in rows:
        seen += 1
    assert_equal(seen, 2)
    rows.raise_if_error()


def test_one_row_raises_step_error() raises:
    var db = Connection.open_in_memory()
    with assert_raises(contains="integer overflow"):
        _ = db.one_row("SELECT abs(-9223372036854775808)", _get_int)
    with assert_raises(contains="integer overflow"):
        _ = db.one_column[Int64]("SELECT abs(-9223372036854775808)")


def test_mapped_rows_collect_raises_transform_error() raises:
    var db = Connection.open_in_memory()
    var stmt = db.prepare("SELECT 1 UNION ALL SELECT 'text' UNION ALL SELECT 3")
    with assert_raises(contains="FromSQLError.invalid_type"):
        _ = stmt.query(_get_int).collect()


def test_mapped_rows_collect_raises_step_error() raises:
    var db = Connection.open_in_memory()
    var stmt = db.prepare(OVERFLOW_ON_ROW_2)
    with assert_raises(contains="integer overflow"):
        _ = stmt.query(_get_int).collect()


def test_mapped_rows_for_loop_stores_error() raises:
    var db = Connection.open_in_memory()
    var stmt = db.prepare("SELECT 1 UNION ALL SELECT 'text' UNION ALL SELECT 3")
    var mapped = stmt.query(_get_int)
    var seen = 0
    for _ in mapped:
        seen += 1
    assert_equal(seen, 1)
    with assert_raises(contains="FromSQLError.invalid_type"):
        mapped.raise_if_error()


def test_typed_rows_collect_raises_conversion_error() raises:
    var db = Connection.open_in_memory()
    var stmt = db.prepare("SELECT 1 AS x UNION ALL SELECT 'text'")
    with assert_raises(contains="FromSQLError.invalid_type"):
        _ = stmt.query[T=_IntRow]().collect()


struct _Tracked(FromSQL):
    """Counts live instances in the `Int` whose address is the column's value."""

    var live: Pointer[Int, MutUntrackedOrigin]

    def __init__(out self, value: ValueRef) raises FromSQLError:
        self.live = Pointer[Int, MutUntrackedOrigin](unsafe_from_address=Int(value))
        self.live[] += 1

    def __deinit__(deinit self):
        self.live[] -= 1


struct _TrackedRow(Movable):
    var a: _Tracked
    var name: String
    var b: _Tracked
    var n: Int
    var c: _Tracked


def test_typed_rows_destroy_fields_once() raises:
    var live = List[Int](length=1, fill=0)
    var address = Int(live.unsafe_ptr())
    var db = Connection.open_in_memory()
    var stmt = db.prepare("""
        SELECT ?1 AS a, 'a name too long to be stored inline' AS name, ?1 AS b, 1 AS n, ?1 AS c
        UNION ALL SELECT ?1, 'b', ?1, 2, ?1
    """)
    var rows = stmt.query[T=_TrackedRow]([address]).collect()
    assert_equal(len(rows), 2)
    assert_equal(rows[0].name, "a name too long to be stored inline")
    assert_equal(rows[1].n, 2)
    assert_equal(live[0], 6)
    _ = rows^
    assert_equal(live[0], 0)


def test_typed_rows_failed_column_destroys_only_earlier_fields() raises:
    var live = List[Int](length=1, fill=0)
    var address = Int(live.unsafe_ptr())
    var db = Connection.open_in_memory()
    # Fails on the first, a middle and the last column. Destroying a field that was never written
    # would crash or make the count negative; skipping one that was would leave it positive.
    for sql in [
        "SELECT 'bad' AS a, 'a name too long to be stored inline' AS name, ?1 AS b, 1 AS n, ?1 AS c",
        "SELECT ?1 AS a, 'a name too long to be stored inline' AS name, ?1 AS b, 'bad' AS n, ?1 AS c",
        "SELECT ?1 AS a, 'a name too long to be stored inline' AS name, ?1 AS b, 1 AS n, 'bad' AS c",
    ]:
        var stmt = db.prepare(sql)
        with assert_raises(contains="FromSQLError.invalid_type"):
            _ = stmt.query[T=_TrackedRow]([address]).collect()
        assert_equal(live[0], 0)
    # Reading through `live` here keeps the counter allocated until every row is gone.
    assert_equal(len(live), 1)


struct _Name(Copyable):
    var first: String
    var last: String


struct _CaseClash(Movable):
    var x: Int
    var X: Int


def test_typed_rows_match_columns_by_name() raises:
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE p (LAST TEXT, First TEXT); INSERT INTO p VALUES ('Lovelace', 'Ada'), ('Hopper', 'Grace')")
    var stmt = db.prepare("SELECT * FROM p")
    var names = stmt.query[_Name]().collect()
    assert_equal(len(names), 2)
    assert_equal(names[0].first, "Ada")
    assert_equal(names[0].last, "Lovelace")
    assert_equal(names[1].first, "Grace")
    assert_equal(names[1].last, "Hopper")


def test_one_row_typed() raises:
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE p (LAST TEXT, First TEXT); INSERT INTO p VALUES ('Lovelace', 'Ada'), ('Hopper', 'Grace')")
    # A struct is filled by column name, ignoring case.
    var name = db.one_row[_Name]("SELECT * FROM p WHERE first = ?1", ["Ada"])
    assert_equal(name.first, "Ada")
    assert_equal(name.last, "Lovelace")
    # A type that implements `FromSQL` is read from the only column.
    assert_equal(db.one_row[Int]("SELECT count(*) FROM p"), 2)
    assert_equal(db.one_row[String]("SELECT last FROM p WHERE first = 'Grace'"), "Hopper")
    assert_false(Bool(db.one_row[Optional[Int]]("SELECT NULL")))
    # The statement can be used again, also after an error.
    var stmt = db.prepare("SELECT * FROM p WHERE first >= ?1")
    assert_equal(stmt.one_row[_Name](["Grace"]).last, "Hopper")
    with assert_raises(contains="more_than_one_row"):
        _ = stmt.one_row[_Name](["Ada"])
    assert_equal(stmt.one_row[_Name](["Grace"]).last, "Hopper")
    # Through a transaction.
    var tx = db.transaction()
    assert_equal(tx.one_row[_Name]("SELECT * FROM p WHERE last = ?1", ["Hopper"]).first, "Grace")
    tx.commit()


def test_one_row_typed_errors() raises:
    var db = Connection.open_in_memory()
    with assert_raises(contains="no_rows"):
        _ = db.one_row[_Name]("SELECT 'a' AS first, 'b' AS last WHERE 0")
    with assert_raises(contains="no_rows"):
        _ = db.one_row[Int]("SELECT 1 WHERE 0")
    with assert_raises(contains="more_than_one_row"):
        _ = db.one_row[Int]("SELECT 1 UNION ALL SELECT 2")
    with assert_raises(contains="No column named 'last'"):
        _ = db.one_row[_Name]("SELECT 'a' AS first, 'b' AS surname")
    with assert_raises(contains="but the query returned 2"):
        _ = db.one_row[Int]("SELECT 1, 2")
    with assert_raises(contains="FromSQLError.invalid_type"):
        _ = db.one_row[Int]("SELECT 'a'")
    # The second row fails to step, rather than being ignored.
    with assert_raises(contains="integer overflow"):
        _ = db.one_row[Int]("SELECT abs(value) FROM (SELECT 1 AS value UNION ALL SELECT -9223372036854775808)")


def test_one_row_typed_destroys_row_once() raises:
    var live = List[Int](length=1, fill=0)
    var address = Int(live.unsafe_ptr())
    var db = Connection.open_in_memory()
    var sql = "SELECT ?1 AS a, 'a name too long to be stored inline' AS name, ?1 AS b, 1 AS n, ?1 AS c"
    var row = db.one_row[_TrackedRow](sql, [address])
    assert_equal(row.name, "a name too long to be stored inline")
    assert_equal(live[0], 3)
    _ = row^
    assert_equal(live[0], 0)
    # The first row is destroyed when a second one is an error.
    with assert_raises(contains="more_than_one_row"):
        _ = db.one_row[_TrackedRow](String(sql, " UNION ALL ", sql), [address])
    with assert_raises(contains="more_than_one_row"):
        _ = db.one_row[_Tracked]("SELECT ?1 UNION ALL SELECT ?1", [address])
    assert_equal(live[0], 0)


struct _Celsius(Copyable, FromSQL):
    """Implements `FromSQL` itself, so it is read as one value rather than by field."""

    var degrees: Float64

    def __init__(out self, value: ValueRef) raises FromSQLError:
        self.degrees = Float64(value) / 10


def test_query_single_column() raises:
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE t (n INTEGER, s TEXT); INSERT INTO t VALUES (1, 'a'), (2, NULL), (3, 'c')")
    var stmt = db.prepare("SELECT n FROM t WHERE n >= ?1 ORDER BY n")
    assert_equal(stmt.query[Int]([2]).collect(), [2, 3])
    var total = 0
    for n in stmt.query[Int]([1]):
        total += n
    assert_equal(total, 6)
    assert_equal(stmt.query([1]).as_type[Int]().collect(), [1, 2, 3])
    assert_equal(len(stmt.query[Int]([9]).collect()), 0)

    stmt = db.prepare("SELECT s FROM t ORDER BY n")
    var names = stmt.query[Optional[String]]().collect()
    assert_equal(len(names), 3)
    assert_equal(names[0].value(), "a")
    assert_false(Bool(names[1]))
    assert_equal(names[2].value(), "c")

    # A struct that implements `FromSQL` is converted as a whole, whatever the column's name.
    stmt = db.prepare("SELECT 215.0 AS reading")
    assert_equal(stmt.query[_Celsius]().collect()[0].degrees, 21.5)


def test_query_single_column_errors() raises:
    var db = Connection.open_in_memory()
    var stmt = db.prepare("SELECT 1, 2")
    with assert_raises(contains="but the query returned 2"):
        _ = stmt.query[Int]().collect()
    stmt = db.prepare("SELECT 1 UNION ALL SELECT 'a'")
    with assert_raises(contains="FromSQLError.invalid_type"):
        _ = stmt.query[Int]().collect()
    # A `for` loop stops at the error and keeps it.
    var rows = stmt.query[Int]()
    var count = 0
    for _ in rows:
        count += 1
    assert_equal(count, 1)
    with assert_raises(contains="FromSQLError.invalid_type"):
        rows.raise_if_error()


def test_typed_rows_column_mismatch_raises() raises:
    var db = Connection.open_in_memory()
    var stmt = db.prepare("SELECT 'Ada' AS first, 'Lovelace' AS surname")
    with assert_raises(contains="No column named 'last'"):
        _ = stmt.query[_Name]().collect()
    with assert_raises(contains="first, surname"):
        _ = stmt.query[_Name]().collect()
    # A repeated column name leaves another field without a column.
    stmt = db.prepare("SELECT 'Ada' AS first, 'Bob' AS first")
    with assert_raises(contains="No column named 'last'"):
        _ = stmt.query[_Name]().collect()
    stmt = db.prepare("SELECT 'Ada' AS first")
    with assert_raises(contains="Field count mismatch"):
        _ = stmt.query[_Name]().collect()
    stmt = db.prepare("SELECT 1 AS x, 2 AS X")
    with assert_raises(contains="matches more than one field"):
        _ = stmt.query[_CaseClash]().collect()


def test_typed_rows_match_columns_after_schema_change() raises:
    """SQLite recompiles `SELECT *` when the table changes, which can reorder its columns."""
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE p (first TEXT, last TEXT); INSERT INTO p VALUES ('Ada', 'Lovelace')")
    comptime swap = (
        "DROP TABLE p; CREATE TABLE p (last TEXT, first TEXT); INSERT INTO p VALUES ('Hopper', 'Grace')"
    )
    var stmt = db.prepare("SELECT * FROM p")
    var rows = stmt.query[_Name]()
    assert_equal(rows.next().value().first, "Ada")
    assert_false(Bool(rows.next()))
    db.execute_batch(swap)
    rows.reset()
    var name = rows.next().value().copy()
    assert_equal(name.first, "Grace")
    assert_equal(name.last, "Hopper")


def test_statement_reusable_after_early_exit() raises:
    var db = Connection.open_in_memory()
    var stmt = db.prepare("SELECT 1 UNION ALL SELECT 2")
    # Each call must start from the first row, not continue where the last one stopped.
    assert_true(stmt.exists())
    assert_true(stmt.exists())
    assert_true(stmt.exists())
    # `one_row` stops after the second row to report it, which also leaves the statement mid-query.
    with assert_raises(contains="more_than_one_row"):
        _ = stmt.one_row(_get_int)
    with assert_raises(contains="more_than_one_row"):
        _ = stmt.one_row(_get_int)
    assert_equal(stmt.one_column[Int64](), 1)


def test_break_resets_statement() raises:
    var db = Connection.open_in_memory()
    var stmt = db.prepare("SELECT ?1 UNION ALL SELECT ?1 + 1")
    for row in stmt.query([10]):
        assert_equal(row.get[Int64](0), 10)
        break
    # Binding would fail with SQLITE_MISUSE if the statement had been left mid-query.
    var got = stmt.query(_get_int, [20]).collect()
    assert_equal(len(got), 2)
    assert_equal(got[0], 20)
    assert_equal(got[1], 21)


def test_break_on_named_rows_reads_row() raises:
    var db = Connection.open_in_memory()
    var stmt = db.prepare("SELECT 5 UNION ALL SELECT 6")
    var rows = stmt.query()
    for row in rows:
        assert_equal(row.get[Int64](0), 5)
        break
    assert_equal(stmt.one_column[Int64](), 5)


def test_row_keeps_rows_alive() raises:
    var db = Connection.open_in_memory()
    var stmt = db.prepare("SELECT 7")
    var rows = stmt.query()
    var row = rows.next().value()
    # `rows` is not used again, but `row` borrows it, so the statement must not be reset yet.
    var unrelated = "work between next() and get()"
    assert_true(unrelated.byte_length() > 0)
    assert_equal(row.get[Int64](0), 7)


def test_exhausted_rows_do_not_restart() raises:
    var db = Connection.open_in_memory()
    var stmt = db.prepare("SELECT 1")
    var rows = stmt.query()
    assert_true(rows.next())
    assert_false(rows.next())
    assert_false(rows.next())
    rows.reset()
    assert_true(rows.next())


# ===----------------------------------------------------------------------=== #
# Empty BLOBs, integer range checks, parameter counts, prepare cleanup
# ===----------------------------------------------------------------------=== #


def test_empty_blob_column() raises:
    var db = Connection.open_in_memory()
    # sqlite3_column_blob returns a NULL pointer for a zero-length BLOB; this used to abort.
    assert_equal(len(db.one_column[List[Byte]]("SELECT X''")), 0)
    assert_equal(len(db.one_column[List[Byte]]("SELECT zeroblob(0)")), 0)

    var empty = db.one_column[Optional[List[Byte]]]("SELECT X''")
    assert_true(empty)
    assert_equal(len(empty.value()), 0)
    assert_false(db.one_column[Optional[List[Byte]]]("SELECT NULL"))

    db.execute_batch("CREATE TABLE b(v BLOB); INSERT INTO b VALUES (X'');")
    assert_equal(len(db.one_column[List[Byte]]("SELECT v FROM b")), 0)


def test_integer_out_of_range_is_rejected() raises:
    var db = Connection.open_in_memory()
    with assert_raises(contains="FromSQLError.out_of_range"):
        _ = db.one_column[UInt8]("SELECT 256")
    with assert_raises(contains="FromSQLError.out_of_range"):
        _ = db.one_column[Int8]("SELECT -129")
    with assert_raises(contains="FromSQLError.out_of_range"):
        _ = db.one_column[Int32]("SELECT 2147483648")
    with assert_raises(contains="FromSQLError.out_of_range"):
        _ = db.one_column[UInt64]("SELECT -1")
    with assert_raises(contains="FromSQLError.out_of_range"):
        _ = db.one_column[UInt16]("SELECT -1")


def test_integer_boundaries_are_accepted() raises:
    var db = Connection.open_in_memory()
    assert_equal(db.one_column[UInt8]("SELECT 255"), 255)
    assert_equal(db.one_column[Int8]("SELECT -128"), -128)
    assert_equal(db.one_column[Int8]("SELECT 127"), 127)
    assert_equal(db.one_column[Int32]("SELECT -2147483648"), -2147483648)
    assert_equal(db.one_column[UInt32]("SELECT 4294967295"), 4294967295)
    assert_equal(db.one_column[Int64]("SELECT -9223372036854775808"), Int64.min)
    assert_equal(db.one_column[UInt64]("SELECT 9223372036854775807"), UInt64(Int64.max))


def test_unsigned_above_int64_max_is_rejected_when_binding() raises:
    var db = Connection.open_in_memory()
    with assert_raises(contains="ToSQLError.out_of_range"):
        _ = db.one_column[Int64]("SELECT ?1", (UInt64.max,))
    with assert_raises(contains="ToSQLError.out_of_range"):
        _ = db.one_column[Int64]("SELECT ?1", (UInt64(Int64.max) + 1,))
    assert_equal(db.one_column[Int64]("SELECT ?1", (UInt64(Int64.max),)), Int64.max)
    assert_equal(db.one_column[Int64]("SELECT ?1", (UInt32.max,)), Int64(UInt32.max))


def test_wide_integers_bind_when_in_int64_range() raises:
    var db = Connection.open_in_memory()
    comptime sql = "SELECT typeof(?1) || ':' || quote(?1)"
    assert_equal(db.one_column[String](sql, (Scalar[DType.int256](7),)), "integer:7")
    assert_equal(db.one_column[String](sql, (Scalar[DType.uint256](9),)), "integer:9")
    assert_equal(db.one_column[Int64]("SELECT ?1", (Scalar[DType.int256](Int64.min),)), Int64.min)
    assert_equal(db.one_column[Int64]("SELECT ?1", (Scalar[DType.int256](Int64.max),)), Int64.max)
    assert_equal(db.one_column[Int64]("SELECT ?1", (Scalar[DType.uint256](Int64.max),)), Int64.max)
    # Int128 and UInt128 are always stored as 16-byte BLOBs instead; see test_int128.mojo.


def test_wide_integers_outside_int64_are_rejected_when_binding() raises:
    var db = Connection.open_in_memory()
    with assert_raises(contains="ToSQLError.out_of_range"):
        _ = db.one_column[Int64]("SELECT ?1", (Scalar[DType.int256](Int64.max) + 1,))
    with assert_raises(contains="ToSQLError.out_of_range"):
        _ = db.one_column[Int64]("SELECT ?1", (Scalar[DType.int256](Int64.min) - 1,))
    with assert_raises(contains="ToSQLError.out_of_range"):
        _ = db.one_column[Int64]("SELECT ?1", (Scalar[DType.uint256](Int64.max) + 1,))
    with assert_raises(contains="ToSQLError.out_of_range"):
        _ = db.one_column[Int64]("SELECT ?1", (Scalar[DType.uint256].max,))


def test_narrow_float_dtypes_bind_as_real() raises:
    var db = Connection.open_in_memory()
    comptime sql = "SELECT typeof(?1) || ':' || quote(?1)"
    # Built from Float32: a float literal constructs float8_e8m0fnu incorrectly (1.5 -> 2^-127).
    # float4_e2m1fn, float6_e2m3fn, float6_e3m2fn and float8_e3m4 are rejected at compile time.
    comptime for dt in [
        DType.bfloat16,
        DType.float8_e4m3fn,
        DType.float8_e4m3fnuz,
        DType.float8_e5m2,
        DType.float8_e5m2fnuz,
    ]:
        assert_equal(db.one_column[String](sql, (Scalar[dt](Float32(1.5)),)), "real:1.5", String(dt))
    # float8_e8m0fnu only holds powers of two.
    assert_equal(db.one_column[String](sql, (Scalar[DType.float8_e8m0fnu](Float32(2.0)),)), "real:2.0")


def test_missing_params_are_rejected() raises:
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE t(v INTEGER)")
    # Omitting the params used to leave `?` bound to NULL without any error.
    with assert_raises(contains="Invalid parameter count: got 0, expected 1"):
        _ = db.execute("INSERT INTO t VALUES (?)")
    with assert_raises(contains="Invalid parameter count: got 0, expected 2"):
        _ = db.one_column[Int64]("SELECT ?1 + ?2", ())

    var stmt = db.prepare("INSERT INTO t VALUES (?)")
    with assert_raises(contains="Invalid parameter count: got 0, expected 1"):
        _ = stmt.execute()
    with assert_raises(contains="Invalid parameter count: got 0, expected 1"):
        _ = stmt.query()
    assert_equal(db.one_column[Int64]("SELECT count(*) FROM t"), 0)

    # Statements without parameters still accept no params.
    assert_equal(db.execute("INSERT INTO t VALUES (1)"), 1)
    assert_equal(db.one_column[Int64]("SELECT count(*) FROM t", ()), 1)


def test_prepare_errors_do_not_leak_statements() raises:
    var db = Connection.open_in_memory()
    with assert_raises(contains="MultipleStatementError"):
        _ = db.prepare("SELECT 1; SELECT 2")
    with assert_raises(contains="syntax error"):
        _ = db.prepare("SELECT 1; SELEC 2")
    # Both statements prepared above must have been finalized.
    assert_false(sqlite3_next_stmt(db.unsafe_ptr(), Optional[MutPointer[sqlite3_stmt, MutUntrackedOrigin]](None)))

    # Trailing whitespace or comments are not a second statement.
    _ = db.prepare("SELECT 1;  -- trailing comment")


# ===----------------------------------------------------------------------=== #
# Column error types and Statement repr
# ===----------------------------------------------------------------------=== #


def test_invalid_column_index_error() raises:
    var db = Connection.open_in_memory()
    var stmt = db.prepare("SELECT 1 AS one")
    var rows = stmt.query()
    var row = rows.next().value()
    with assert_raises(contains="InvalidColumnIndexError: column index 5 is out of range for a result with 1 column(s)."):
        _ = row.get[Int](5)
    with assert_raises(contains="InvalidColumnIndexError: column index 3 is out of range"):
        _ = row.get_ref(3)
    with assert_raises(contains="InvalidColumnIndexError: column index 9 is out of range"):
        _ = stmt.column_name(9)


def test_invalid_column_name_error() raises:
    var db = Connection.open_in_memory()
    var stmt = db.prepare("SELECT 1 AS one")
    var rows = stmt.query()
    var row = rows.next().value()
    with assert_raises(contains="InvalidColumnNameError: Name provided does not match any column. Column name: nope"):
        _ = row.get[Int]("nope")
    with assert_raises(contains="Column name: missing"):
        _ = stmt.column_index("missing")


def test_invalid_column_error_describes_wrapped_error() raises:
    # `InvalidColumnError` was folded into `SlightError`; its text should still carry the wrapped message.
    var by_index = SlightError(InvalidColumnIndexError(2, 1))
    assert_true(
        "InvalidColumnIndexError: column index 2 is out of range for a result with 1 column(s)." in String(by_index)
    )
    var by_name = SlightError(InvalidColumnNameError("x"))
    assert_true("InvalidColumnNameError: Name provided does not match any column. Column name: x" in String(by_name))


def test_statement_repr() raises:
    var db = Connection.open_in_memory()
    var stmt = db.prepare("SELECT 1")
    assert_equal(stmt.__repr__(), "Statement(SELECT 1)")


# ===----------------------------------------------------------------------=== #
# Error codes, type conversion messages, parameter counts
# ===----------------------------------------------------------------------=== #


def test_error_message_includes_extended_code_name() raises:
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE t(x INTEGER UNIQUE, y NOT NULL); INSERT INTO t VALUES (1, 1);")
    with assert_raises(contains="code=[SQLITE_CONSTRAINT_UNIQUE (2067)] constraint failed, message=UNIQUE constraint failed: t.x"):
        _ = db.execute("INSERT INTO t VALUES (1, 2)")
    with assert_raises(contains="code=[SQLITE_CONSTRAINT_NOTNULL (1299)] constraint failed, message=NOT NULL constraint failed: t.y"):
        _ = db.execute("INSERT INTO t VALUES (2, NULL)")
    # Errors from stepping a statement used to carry only SQLite's message, without the code.
    var stmt = db.prepare("SELECT abs(-9223372036854775808)")
    with assert_raises(contains="code=[SQLITE_ERROR (1)] SQL logic error, message=integer overflow"):
        _ = stmt.one_column[Int64]()


def test_error_code_accessors() raises:
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE t(x INTEGER PRIMARY KEY, y INTEGER CHECK (y > 0));")
    try:
        _ = db.execute("INSERT INTO t VALUES (1, 0)")
        raise Error("expected a CHECK constraint failure")
    except:
        assert_true(db.error_code() == SqliteResult.CONSTRAINT)
        assert_true(db.extended_error_code() == SqliteResult.CONSTRAINT_CHECK)
        assert_true(db.extended_error_code().primary() == SqliteResult.CONSTRAINT)


def test_result_code_names() raises:
    assert_equal(String(SqliteResult.OK.name()), "SQLITE_OK")
    assert_equal(String(SqliteResult.CONSTRAINT.name()), "SQLITE_CONSTRAINT")
    assert_equal(String(SqliteResult(2067).name()), "SQLITE_CONSTRAINT_UNIQUE")
    assert_equal(String(SqliteResult.IOERR_READ.name()), "SQLITE_IOERR_READ")
    assert_equal(String(SqliteResult(12345).name()), "SQLITE_UNKNOWN")
    assert_true(SqliteResult.BUSY_TIMEOUT.primary() == SqliteResult.BUSY)
    # `write_to` used to test SQLITE_NOTFOUND twice, so SQLITE_NOTADB was never described.
    assert_true("SQLITE_NOTADB" in String(SqliteResult(26)))


def test_float64_accepts_integer() raises:
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE t(x INTEGER); INSERT INTO t VALUES (2), (3);")
    assert_equal(db.one_column[Float64]("SELECT sum(x) FROM t"), 5.0)
    assert_equal(db.one_column[Float32]("SELECT 7"), 7.0)
    assert_equal(db.one_column[Optional[Float64]]("SELECT 4").value(), 4.0)
    assert_false(db.one_column[Optional[Float64]]("SELECT NULL"))
    with assert_raises(contains="FromSQLError.invalid_type"):
        _ = db.one_column[Float64]("SELECT 'x'")


def test_conversion_error_names_column_and_types() raises:
    var db = Connection.open_in_memory()
    var stmt = db.prepare("SELECT 1 AS id, 'bob' AS name, NULL AS age")
    var rows = stmt.query()
    var row = rows.next().value()
    with assert_raises(contains='Column 1 ("name"): FromSQLError.invalid_type(value is TEXT, expected INTEGER)'):
        _ = row.get[Int64](1)
    with assert_raises(contains='Column 2 ("age"): FromSQLError.invalid_type(value is NULL, expected TEXT)'):
        _ = row.get[String]("age")
    with assert_raises(contains='Column 0 ("id"): FromSQLError.out_of_range(300)'):
        _ = db.one_column[UInt8]("SELECT 300 AS id")


def test_parameter_count_error_reports_given_count() raises:
    var db = Connection.open_in_memory()
    with assert_raises(contains="Invalid parameter count: got 3, expected 2"):
        _ = db.one_column[Int64]("SELECT ?1 + ?2", (1, 2, 3))
    with assert_raises(contains="Invalid parameter count: got 1, expected 2"):
        _ = db.one_column[Int64]("SELECT ?1 + ?2", (1,))
    with assert_raises(contains="Invalid parameter count: got 5, expected 2"):
        _ = db.one_column[Int64]("SELECT ?1 + ?2", [1, 2, 3, 4, 5])
    with assert_raises(contains="Invalid parameter count: got 1, expected 2"):
        _ = db.one_column[Int64]("SELECT ?1 + ?2", [1])


def test_text_with_embedded_nul_is_read_in_full() raises:
    """TEXT is sized by `sqlite3_column_bytes`, not `strlen`, so a NUL byte doesn't truncate it."""
    var db = Connection.open_in_memory()
    var s = db.one_column[String]("SELECT 'a' || char(0) || 'b'")
    assert_equal(s.byte_length(), 3)
    assert_equal(s, "a\x00b")


def main() raises:
    run_suite(TestSuite.discover_tests[__functions_in_module()]())
    # var suite = TestSuite()
    # suite.test[test_empty_stmt]()
    # suite^.run()

# A `Row` saves its statement's step count; every step or reset makes it stale.
# Reading a stale row trips a `debug_assert`, which aborts, so these check `_is_current()` directly.


def test_row_is_current_until_next_step() raises:
    var db = Connection.open_in_memory()
    var stmt = db.prepare("SELECT 1 UNION ALL SELECT 2")
    var rows = stmt.query()
    var first = rows.next().value()
    assert_true(first._is_current())
    assert_equal(first.get[Int](0), 1)

    var second = rows.next().value()
    assert_false(first._is_current())
    assert_true(second._is_current())
    assert_equal(second.get[Int](0), 2)


def test_row_kept_past_for_loop_is_stale() raises:
    var db = Connection.open_in_memory()
    var stmt = db.prepare("SELECT 1 UNION ALL SELECT 2")
    var kept = Optional[Row[origin_of(db), origin_of(stmt)]](None)
    for row in stmt.query():
        assert_true(row._is_current())
        if not kept:
            kept = row
    # The loop stepped past the first row, then reset the statement.
    assert_false(kept.value()._is_current())


def test_row_is_stale_after_manual_reset() raises:
    var db = Connection.open_in_memory()
    var stmt = db.prepare("SELECT 1")
    assert_true(stmt.step())
    var row = Row(Pointer(to=stmt))
    assert_true(row._is_current())
    stmt.reset()
    assert_false(row._is_current())


def test_for_loop_reads_pass_the_check() raises:
    """Reading each row inside its own iteration never trips the check."""
    var db = Connection.open_in_memory()
    var stmt = db.prepare("SELECT 1 UNION ALL SELECT 2 UNION ALL SELECT 3")
    var total = 0
    for row in stmt.query():
        total += row.get[Int](0)
    assert_equal(total, 6)


def test_unsafe_column_text_on_null_raises_mismatch() raises:
    var db = Connection.open_in_memory()
    var stmt = db.prepare("SELECT NULL, 'x'")
    assert_true(stmt.step())
    with assert_raises(contains="SQLITE_MISMATCH"):
        _ = stmt.stmt._unsafe_column_text(0)
    assert_equal(String(stmt.stmt._unsafe_column_text(1)), "x")


def test_unsafe_column_blob_errors_and_empty_values() raises:
    var db = Connection.open_in_memory()
    var stmt = db.prepare("SELECT NULL, x'', '', x'0102'")
    assert_true(stmt.step())
    with assert_raises(contains="SQLITE_MISMATCH"):
        _ = stmt.stmt._unsafe_column_blob(0)
    # SQLite returns a NULL pointer for zero-length values; these are empty, not errors.
    assert_equal(len(stmt.stmt._unsafe_column_blob(1)), 0)
    assert_equal(len(stmt.stmt._unsafe_column_blob(2)), 0)
    var bytes = stmt.stmt._unsafe_column_blob(3)
    assert_equal(len(bytes), 2)
    assert_equal(bytes[1], 2)
