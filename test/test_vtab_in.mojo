"""Tests for `IndexInfo.distinct()`, `is_in_constraint`, `set_in_constraint`, `rhs_value` and
`FilterArgs.in_values()`.

`inlist` returns the values its `value` column is constrained to, so `WHERE value IN (...)`
reads the list back as rows. Its other columns report what the table saw: how many times
xFilter ran, the constraint's right-hand side at planning time, and the DISTINCT mode.
"""

from harness import run_suite
from slight.connection import Connection
from slight.context import Context
from slight.sqlite3.types import MutExternalPointer
from slight.sqlite3.value import sqlite3_value
from slight.sqlite3.vtab import sqlite3_index_info
from std.ffi import c_int
from std.testing import TestSuite, assert_equal, assert_true

from slight.vtab import FilterArgs, IndexConstraintOp, IndexInfo
from slight.vtab.vtab import VTabConnection, VTabConnectResult


comptime _LIST = 1
"""idx_num: argument 0 is a whole IN list."""
comptime _ONE = 2
"""idx_num: argument 0 is a single value."""


struct InTab(Movable):
    var whole_lists: Bool
    var filters: Int
    var rhs: String
    var distinct: String

    def __init__(out self, whole_lists: Bool):
        self.whole_lists = whole_lists
        self.filters = 0
        self.rhs = "none"  # Kept across xBestIndex calls: SQLite also asks about plans without the constraint.
        self.distinct = ""


struct InCursor(Movable):
    var tab: MutExternalPointer[InTab]
    var values: List[Int64]
    var i: Int

    def __init__(out self, tab: MutExternalPointer[InTab]):
        self.tab = tab
        self.values = []
        self.i = 0


def _connect[
    origin: ImmOrigin, //
](
    db: VTabConnection,
    aux: MutExternalPointer[NoneType],
    module_name: String,
    database_name: String,
    table_name: String,
    args: Span[String, origin],
) raises -> VTabConnectResult[InTab]:
    var whole = len(args) > 0 and args[0] == "whole"
    return VTabConnectResult[InTab](schema="CREATE TABLE x(value, filters, rhs, distinct_mode)", vtab=InTab(whole))


def _best_index(vtab: MutExternalPointer[InTab], index_info: MutExternalPointer[sqlite3_index_info]) raises -> Bool:
    var info = IndexInfo(index_info)
    vtab[].distinct = String(info.distinct())
    for i in range(info.constraint_count()):
        var c = info.constraint(i)
        if c.column != 0 or c.op != IndexConstraintOp.EQ:
            continue
        if not c.usable:
            return False  # The value comes from a table not yet in this join order.
        var rhs = info.rhs_value(i)
        vtab[].rhs = String(rhs.value()) if rhs else "unknown"
        info.set_argv_index(i, 1)
        if vtab[].whole_lists and info.is_in_constraint(i):
            assert_true(info.set_in_constraint(i))
            info.set_idx_num(_LIST)
            info.set_idx_str("list")
        else:
            info.set_idx_num(_ONE)
            info.set_idx_str("one")
            info.set_scan_unique()  # `value = x` returns at most one row.
        assert_equal(info.idx_str().value(), "list" if info.idx_num() == _LIST else "one")
        return True
    return True


def _open(vtab: MutExternalPointer[InTab]) raises -> InCursor:
    return InCursor(vtab)


def _filter(
    cursor: MutExternalPointer[InCursor],
    idx_num: c_int,
    idx_str: Optional[StringSpan[ImmUntrackedOrigin]],
    argv: MutExternalPointer[MutExternalPointer[sqlite3_value]],
    argc: c_int,
) raises:
    cursor[].tab[].filters += 1
    # xBestIndex's idx_str arrives with the matching idx_num.
    if idx_num == _LIST:
        assert_equal(String(idx_str.value()), "list")
    elif idx_num == _ONE:
        assert_equal(String(idx_str.value()), "one")
    else:
        assert_true(not idx_str)
    cursor[].values = []
    cursor[].i = 0
    var args = FilterArgs(argv, argc)
    if idx_num == _LIST:
        var values = args.in_values(0)
        while True:
            var value = values.next()
            if not value:
                break
            cursor[].values.append(value.value().as_int64())
    elif idx_num == _ONE:
        cursor[].values.append(args.get[Int64](0))


def _next(cursor: MutExternalPointer[InCursor]) raises:
    cursor[].i += 1


def _eof(cursor: MutExternalPointer[InCursor]) -> Bool:
    return cursor[].i >= len(cursor[].values)


def _column(cursor: MutExternalPointer[InCursor], mut ctx: Context, col: c_int) raises:
    if col == 0:
        ctx.result_int64(cursor[].values[cursor[].i])
    elif col == 1:
        ctx.result_int64(Int64(cursor[].tab[].filters))
    elif col == 2:
        ctx.result_text(cursor[].tab[].rhs.copy())
    else:
        ctx.result_text(cursor[].tab[].distinct.copy())


def _rowid(cursor: MutExternalPointer[InCursor]) raises -> Int64:
    return Int64(cursor[].i)


def _db() raises -> Connection:
    var db = Connection.open_in_memory()
    db.create_module[InTab, InCursor, _connect, _best_index, _open, _filter, _next, _eof, _column, _rowid]("inlist")
    db.execute_batch("CREATE VIRTUAL TABLE whole USING inlist(whole); CREATE VIRTUAL TABLE each USING inlist(each);")
    return db^


def _query(mut db: Connection, sql: String) raises -> String:
    var stmt = db.prepare(sql)
    return stmt.one_column[String]()


def test_in_list_in_one_filter_call() raises:
    var db = _db()
    var sql = "SELECT group_concat(value || '/' || filters, ' ') FROM (SELECT * FROM {} WHERE value IN (3, 1, 2, 3) ORDER BY value)"
    # Taken as one list: a single xFilter call sees every value once, duplicates removed.
    assert_equal(_query(db, sql.format("whole")), "1/1 2/1 3/1")
    # Without set_in_constraint, SQLite runs xFilter once per value.
    var each = _query(db, sql.format("each"))
    assert_equal(each, "1/1 2/2 3/3")


def test_in_list_from_parameters() raises:
    var db = _db()
    var stmt = db.prepare("SELECT group_concat(value, ' ') FROM (SELECT value FROM whole WHERE value IN (?1, ?2) ORDER BY value)")
    assert_equal(stmt.one_column[String]((5, 4)), "4 5")


def test_in_list_from_subquery() raises:
    var db = _db()
    db.execute_batch("CREATE TABLE ids (id INTEGER); INSERT INTO ids VALUES (8), (6), (8);")
    var sql = "SELECT group_concat(value, ' ') FROM (SELECT value FROM whole WHERE value IN (SELECT id FROM ids) ORDER BY value)"
    assert_equal(_query(db, sql), "6 8")


def test_rhs_value() raises:
    var db = _db()
    assert_equal(_query(db, "SELECT rhs FROM each WHERE value = 7"), "7")
    var stmt = db.prepare("SELECT rhs FROM each WHERE value = ?1")
    # The plan is made when the statement is prepared, before parameters are bound.
    assert_equal(stmt.one_column[String]((9,)), "unknown")
    db.execute_batch("CREATE TABLE ids (id INTEGER); INSERT INTO ids VALUES (4);")
    # In a join the value comes from another table, so it isn't known while planning.
    assert_equal(_query(db, "SELECT rhs FROM ids, each ON each.value = ids.id"), "unknown")


def test_distinct() raises:
    var db = _db()
    assert_equal(_query(db, "SELECT distinct_mode FROM each WHERE value = 1"), "ordered")
    assert_equal(_query(db, "SELECT DISTINCT distinct_mode FROM each WHERE value = 1"), "distinct")
    assert_equal(_query(db, "SELECT distinct_mode FROM each WHERE value = 1 GROUP BY value"), "grouped")


def main() raises:
    run_suite(TestSuite.discover_tests[__functions_in_module()]())
