from harness import run_suite
from slight.connection import Connection
from slight.context import Context
from slight.result import SqliteResult
from slight.sqlite3.types import MutExternalPointer
from slight.sqlite3.value import sqlite3_value, sqlite3_value_int64
from slight.sqlite3.vtab import sqlite3_index_info, sqlite3_module
from std.ffi import c_int, c_uchar
from std.testing import TestSuite, assert_equal, assert_raises, assert_true

from slight.vtab.vtab import VTabConnection, VTabConnectResult, make_read_only_module


# ===----------------------------------------------------------------------=== #
# generate_series virtual table
#
# Registers an eponymous table-valued function:
#   SELECT value FROM generate_series(start, stop[, step])
#
# State  : GenerateSeriesVTab  — holds start / stop / step from xConnect
# Cursor : GenerateSeriesCursor — holds the current value
# ===----------------------------------------------------------------------=== #


@fieldwise_init
struct GenerateSeriesVTab(Movable):
    var start: Int64
    var stop: Int64
    var step: Int64


@fieldwise_init
struct GenerateSeriesCursor(Movable):
    var current: Int64
    var start: Int64
    var stop: Int64
    var step: Int64
    var done: Bool


# ---- xConnect / xCreate --------------------------------------------------

def gs_connect[origin: ImmOrigin, //](
    db: VTabConnection,
    aux: MutExternalPointer[NoneType],
    module_name: String,
    database_name: String,
    table_name: String,
    argv: Span[String, origin],
) raises -> VTabConnectResult[GenerateSeriesVTab]:
    """Parse (start, stop, step) from module argv and declare the schema."""
    # argv[0] = module name, argv[1] = database name, argv[2+] = user args
    var start: Int64 = 1
    var stop: Int64 = 0
    var step: Int64 = 1
    if len(argv) > 2:
        try:
            start = Int64(atol(argv[2]))
        except:
            pass
    if len(argv) > 3:
        try:
            stop = Int64(atol(argv[3]))
        except:
            pass
    if len(argv) > 4:
        try:
            step = Int64(atol(argv[4]))
        except:
            pass
    return VTabConnectResult[GenerateSeriesVTab](
        schema="CREATE TABLE x(value INTEGER, start INTEGER HIDDEN, stop INTEGER HIDDEN, step INTEGER HIDDEN)",
        vtab=GenerateSeriesVTab(start=start, stop=stop, step=step),
    )


# ---- xBestIndex ----------------------------------------------------------

def gs_best_index(
    vtab: MutExternalPointer[GenerateSeriesVTab],
    index_info: MutExternalPointer[sqlite3_index_info],
) raises -> Bool:
    """Pass SQLITE_INDEX_CONSTRAINT_EQ on hidden cols 1,2,3 to xFilter.

    Assigns fixed argv indices: start→1, stop→2, step→3 so that xFilter
    always receives them in a consistent order.
    """
    var n = Int(index_info[].nConstraint)
    for i in range(n):
        if index_info[].aConstraint[unsafe_offset=i].usable == c_uchar(0):
            continue
        var col = Int(index_info[].aConstraint[unsafe_offset=i].iColumn)
        if col == 1:  # start
            index_info[].aConstraintUsage[unsafe_offset=i].argvIndex = c_int(1)
            index_info[].aConstraintUsage[unsafe_offset=i].omit = c_uchar(1)
        elif col == 2:  # stop
            index_info[].aConstraintUsage[unsafe_offset=i].argvIndex = c_int(2)
            index_info[].aConstraintUsage[unsafe_offset=i].omit = c_uchar(1)
        elif col == 3:  # step
            index_info[].aConstraintUsage[unsafe_offset=i].argvIndex = c_int(3)
            index_info[].aConstraintUsage[unsafe_offset=i].omit = c_uchar(1)
    return True


# ---- xOpen ---------------------------------------------------------------

def gs_open(vtab: MutExternalPointer[GenerateSeriesVTab]) raises -> GenerateSeriesCursor:
    """Create an initial cursor; xFilter sets the actual start position."""
    return GenerateSeriesCursor(
        current=0, start=0, stop=0, step=1, done=True
    )


# ---- xFilter -------------------------------------------------------------

def gs_filter(
    cursor: MutExternalPointer[GenerateSeriesCursor],
    idx_num: c_int,
    idx_str: Optional[StringSpan[ImmUntrackedOrigin]],
    argv: MutExternalPointer[MutExternalPointer[sqlite3_value]],
    argc: c_int,
) raises:
    """Set current = start; mark done if start > stop."""
    # For table-valued function usage the hidden column constraints pass
    # start, stop, step as argv[0], argv[1], argv[2].
    var start: Int64 = cursor[].start
    var stop: Int64 = cursor[].stop
    var step: Int64 = cursor[].step
    if argc > 0:
        start = sqlite3_value_int64(argv[unsafe_offset=0])
    if argc > 1:
        stop = sqlite3_value_int64(argv[unsafe_offset=1])
    if argc > 2:
        step = sqlite3_value_int64(argv[unsafe_offset=2])
    if step <= 0:
        step = 1
    cursor[].start = start
    cursor[].stop = stop
    cursor[].step = step
    cursor[].current = start
    cursor[].done = start > stop


# ---- xNext ---------------------------------------------------------------

def gs_next(cursor: MutExternalPointer[GenerateSeriesCursor]) raises:
    cursor[].current += cursor[].step
    cursor[].done = cursor[].current > cursor[].stop


# ---- xEof ----------------------------------------------------------------

def gs_eof(cursor: MutExternalPointer[GenerateSeriesCursor]) -> Bool:
    return cursor[].done


# ---- xColumn -------------------------------------------------------------

def gs_column(
    cursor: MutExternalPointer[GenerateSeriesCursor],
    mut ctx: Context,
    col: c_int,
) raises:
    """Return the current value (column 0)."""
    if col == 0:
        ctx.result_int64(cursor[].current)


# ---- xRowid --------------------------------------------------------------

def gs_rowid(cursor: MutExternalPointer[GenerateSeriesCursor]) raises -> Int64:
    return cursor[].current


# ===----------------------------------------------------------------------=== #
# Tests
# ===----------------------------------------------------------------------=== #


def test_generate_series_basic() raises:
    """Query generate_series(1, 5, 1) and expect values 1–5."""
    var conn = Connection.open_in_memory()
    conn.create_module[
        GenerateSeriesVTab,
        GenerateSeriesCursor,
        gs_connect,
        gs_best_index,
        gs_open,
        gs_filter,
        gs_next,
        gs_eof,
        gs_column,
        gs_rowid,
    ]("generate_series")

    var expected = List[Int64]()
    expected.append(1)
    expected.append(2)
    expected.append(3)
    expected.append(4)
    expected.append(5)
    var idx = 0
    var stmt = conn.prepare(
        "SELECT value FROM generate_series(1, 5, 1) ORDER BY value"
    )
    for row in stmt.query():
        var val = row.get[Int64](0)
        assert_equal(val, expected[idx])
        idx += 1
    assert_equal(idx, 5)


def test_generate_series_step() raises:
    """Query generate_series(0, 10, 2) and expect even numbers 0–10."""
    var conn = Connection.open_in_memory()
    conn.create_module[
        GenerateSeriesVTab,
        GenerateSeriesCursor,
        gs_connect,
        gs_best_index,
        gs_open,
        gs_filter,
        gs_next,
        gs_eof,
        gs_column,
        gs_rowid,
    ]("generate_series")

    var expected = List[Int64]()
    expected.append(0)
    expected.append(2)
    expected.append(4)
    expected.append(6)
    expected.append(8)
    expected.append(10)
    var idx = 0
    var stmt = conn.prepare(
        "SELECT value FROM generate_series(0, 10, 2) ORDER BY value"
    )
    for row in stmt.query():
        assert_equal(row.get[Int64](0), expected[idx])
        idx += 1
    assert_equal(idx, 6)


def test_generate_series_empty() raises:
    """Query generate_series(5, 1, 1) — start > stop — expect no rows."""
    var conn = Connection.open_in_memory()
    conn.create_module[
        GenerateSeriesVTab,
        GenerateSeriesCursor,
        gs_connect,
        gs_best_index,
        gs_open,
        gs_filter,
        gs_next,
        gs_eof,
        gs_column,
        gs_rowid,
    ]("generate_series")

    var count = 0
    var stmt = conn.prepare("SELECT value FROM generate_series(5, 1, 1)")
    for _ in stmt.query():
        count += 1
    assert_equal(count, 0)


def _module[eponymous_only: Bool]() -> ImmPointer[sqlite3_module, ImmStaticOrigin]:
    return make_read_only_module[
        gs_connect, gs_best_index, gs_open, gs_filter, gs_next, gs_eof, gs_column, gs_rowid, eponymous_only
    ]()


def _x_create_address(module: ImmPointer[sqlite3_module, _]) -> Int:
    return Pointer(to=module[].xCreate).unsafe_bitcast[Int]()[]


def test_module_is_shared() raises:
    assert_true(_module[False]() == _module[False]())
    assert_true(_module[True]() != _module[False]())


def test_x_create_is_null_only_when_eponymous_only() raises:
    # The modules are built at compile time, where some casts of a function silently give NULL.
    assert_equal(_x_create_address(_module[True]()), 0)
    assert_true(_x_create_address(_module[False]()) != 0)


def test_read_only_module_rejects_writes_at_prepare() raises:
    assert_equal(Pointer(to=_module[False]()[].xUpdate).unsafe_bitcast[Int]()[], 0)

    var conn = Connection.open_in_memory()
    conn.create_module[
        GenerateSeriesVTab,
        GenerateSeriesCursor,
        gs_connect,
        gs_best_index,
        gs_open,
        gs_filter,
        gs_next,
        gs_eof,
        gs_column,
        gs_rowid,
    ]("generate_series")
    conn.execute_batch("CREATE VIRTUAL TABLE s USING generate_series")
    for sql in ["INSERT INTO s(value) VALUES (1)", "UPDATE s SET value = 1", "DELETE FROM s"]:
        with assert_raises(contains="may not be modified"):
            _ = conn.prepare(sql)


def test_module_outlives_the_borrowed_connection_that_registered_it() raises:
    var owner = Connection.open_in_memory()
    for _ in range(3):
        var borrowed = Connection.unsafe_borrow(owner.db.db)
        borrowed.create_module[
            GenerateSeriesVTab,
            GenerateSeriesCursor,
            gs_connect,
            gs_best_index,
            gs_open,
            gs_filter,
            gs_next,
            gs_eof,
            gs_column,
            gs_rowid,
        ]("generate_series")
        assert_true(borrowed^.close() == SqliteResult.OK)

    owner.execute_batch("CREATE VIRTUAL TABLE s USING generate_series")
    assert_equal(owner.one_column[Int64]("SELECT sum(value) FROM generate_series(1, 10)"), 55)
    assert_true(owner^.close() == SqliteResult.OK)


def main() raises:
    run_suite(TestSuite.discover_tests[__functions_in_module()]())
