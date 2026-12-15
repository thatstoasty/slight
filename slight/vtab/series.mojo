"""`generate_series`: a table-valued function that returns a sequence of integers.

Behaves like the `generate_series` in SQLite's own `series.c` extension. After `load_module(conn)`:

```sql
SELECT value FROM generate_series(1, 10);           -- 1, 2, ..., 10
SELECT value FROM generate_series(0, 100, 25);      -- 0, 25, 50, 75, 100
SELECT value FROM generate_series(10, 1, -3);       -- 10, 7, 4, 1
SELECT value FROM generate_series(1, 5) ORDER BY value DESC;  -- no separate sort
```

The arguments are the hidden columns `start`, `stop` and `step`:

- `start` defaults to 0, `stop` to 4294967295 (so always give a `stop` or a `LIMIT`), `step` to 1.
- Values start at `start` and move by `step` without passing `stop`, so a positive step needs
  `start <= stop` and a negative step needs `start >= stop`; otherwise there are no rows.
- A step of 0 is treated as 1. If any argument is NULL, no rows are returned.

The module is eponymous-only: it is used as a function in `FROM` and cannot be created with
`CREATE VIRTUAL TABLE`. It is marked innocuous, so it can also be used in triggers and views.
"""

from slight.connection import Connection
from slight.context import Context
from slight.error import SlightError
from slight.sqlite3.types import MutExternalPointer
from slight.sqlite3.value import sqlite3_value
from slight.sqlite3.vtab import sqlite3_index_info
from slight.vtab.index_info import FilterArgs, IndexConstraintOp, IndexInfo
from std.ffi import c_int

from slight.vtab.vtab import VTabConfig, VTabConnection, VTabConnectResult


comptime _COLUMN_VALUE = 0
"""The `value` column."""
comptime _COLUMN_START = 1
"""The hidden `start` column (first argument)."""
comptime _COLUMN_STOP = 2
"""The hidden `stop` column (second argument)."""
comptime _COLUMN_STEP = 3
"""The hidden `step` column (third argument)."""

comptime _PLAN_START = 1
"""Plan flag: `start` is passed to xFilter."""
comptime _PLAN_STOP = 2
"""Plan flag: `stop` is passed to xFilter."""
comptime _PLAN_STEP = 4
"""Plan flag: `step` is passed to xFilter."""
comptime _PLAN_DESC = 8
"""Plan flag: `ORDER BY value DESC` was consumed, so return values from high to low."""
comptime _PLAN_ASC = 16
"""Plan flag: `ORDER BY value` was consumed, so return values from low to high."""

comptime _DEFAULT_STOP: Int64 = 0xFFFF_FFFF
"""The `stop` used when no `stop` argument is given."""


@fieldwise_init
struct SeriesTab(Movable):
    """The `generate_series` virtual table. It has no state of its own."""

    var _unused: Int
    """Placeholder; the table keeps no state."""


@fieldwise_init
struct SeriesCursor(Movable):
    """A scan over one `generate_series(...)` call."""

    var start: Int64
    """The `start` argument in effect."""
    var stop: Int64
    """The `stop` argument in effect."""
    var step: Int64
    """The `step` argument in effect."""
    var value: Int64
    """The current value."""
    var end: Int64
    """The last value the scan returns."""
    var stride: UInt64
    """The distance between values (the absolute value of `step`)."""
    var descending: Bool
    """Whether the scan moves from high values to low ones."""
    var row_id: Int64
    """The 1-based position of the current value."""
    var done: Bool
    """Set once every value has been returned."""


def _connect[
    origin: ImmOrigin, //
](
    db: VTabConnection,
    aux: MutExternalPointer[NoneType],
    module_name: String,
    database_name: String,
    table_name: String,
    args: Span[String, origin],
) raises -> VTabConnectResult[SeriesTab]:
    """xConnect: declares the schema and marks the function innocuous.

    Args:
        db: The connection.
        aux: Unused.
        module_name: The module name.
        database_name: The database name.
        table_name: The table name.
        args: Unused module arguments.

    Returns:
        The schema and table state.

    Raises:
        Error: If configuring the virtual table fails.
    """
    var conn = VTabConnection(db.db)
    conn.config(VTabConfig.INNOCUOUS)
    return VTabConnectResult[SeriesTab](
        schema="CREATE TABLE x(value, start hidden, stop hidden, step hidden)",
        vtab=SeriesTab(0),
    )


def _best_index(vtab: MutExternalPointer[SeriesTab], index_info: MutExternalPointer[sqlite3_index_info]) raises -> Bool:
    """xBestIndex: passes `start`, `stop` and `step` to xFilter and picks a scan order.

    Args:
        vtab: The table.
        index_info: The planner's request.

    Returns:
        True to accept the plan, or False to reject it when an argument is given but not
        usable in this join order, so SQLite tries another.

    Raises:
        Error: Never; required by `VTabBestIndexFn`.
    """
    var info = IndexInfo(index_info)
    var plan = 0
    var unusable = 0
    # The constraint index for start, stop and step, or -1.
    var slots: List[Int] = [-1, -1, -1]
    for i in range(info.constraint_count()):
        var c = info.constraint(i)
        if c.column < _COLUMN_START or c.column > _COLUMN_STEP:
            continue
        var slot = c.column - _COLUMN_START
        var mask = 1 << slot
        if not c.usable:
            unusable |= mask
        elif c.op == IndexConstraintOp.EQ:
            plan |= mask
            slots[slot] = i

    # Pass the arguments to xFilter in start, stop, step order.
    var n_arg = 0
    for slot in range(3):
        if slots[slot] >= 0:
            n_arg += 1
            info.set_argv_index(slots[slot], n_arg)
            info.set_omit(slots[slot])

    # An argument exists but can't be used in this join order: ask SQLite for another plan.
    if unusable & ~plan:
        return False

    if plan & _PLAN_START and plan & _PLAN_STOP:
        # Both bounds are known, so the scan is small.
        info.set_estimated_cost(1.0 if plan & _PLAN_STEP else 2.0)
        info.set_estimated_rows(1000)
        if info.order_by_count() == 1 and info.order_by(0).column == _COLUMN_VALUE:
            plan |= _PLAN_DESC if info.order_by(0).desc else _PLAN_ASC
            info.set_order_by_consumed()
    else:
        # A missing bound means a huge span of numbers; make the planner avoid it.
        info.set_estimated_rows(2_147_483_647)
    info.set_idx_num(plan)
    return True


def _open(vtab: MutExternalPointer[SeriesTab]) raises -> SeriesCursor:
    """xOpen: creates an empty cursor; xFilter positions it.

    Args:
        vtab: The table.

    Returns:
        The cursor.
    """
    return SeriesCursor(start=0, stop=0, step=1, value=0, end=0, stride=1, descending=False, row_id=0, done=True)


def _filter(
    cursor: MutExternalPointer[SeriesCursor],
    idx_num: c_int,
    idx_str: Optional[StringSpan[ImmUntrackedOrigin]],
    argv: MutExternalPointer[MutExternalPointer[sqlite3_value]],
    argc: c_int,
) raises:
    """xFilter: reads the arguments chosen by xBestIndex and positions the cursor on the first value.

    Args:
        cursor: The cursor.
        idx_num: The plan flags from xBestIndex.
        idx_str: Unused.
        argv: The argument values.
        argc: The number of arguments.
    """
    var plan = Int(idx_num)
    var args = FilterArgs(argv, argc)
    var i = 0
    var start: Int64 = 0
    var stop: Int64 = _DEFAULT_STOP
    var step: Int64 = 1
    if plan & _PLAN_START:
        start = args.int64(i)
        i += 1
    if plan & _PLAN_STOP:
        stop = args.int64(i)
        i += 1
    if plan & _PLAN_STEP:
        step = args.int64(i)
        if step == 0:
            step = 1

    ref c = cursor[]
    c.start = start
    c.stop = stop
    c.step = step
    c.row_id = 1
    c.done = True

    # A NULL argument produces no rows.
    for j in range(len(args)):
        if args.is_null(j):
            return

    # The values lie in [low, high] and are spaced `stride` apart from `start`, which is `low`
    # for a positive step and `high` for a negative one.
    var low = start if step > 0 else stop
    var high = stop if step > 0 else start
    if low > high:
        return
    # Unsigned arithmetic so that ranges wider than Int64 can represent don't overflow.
    var stride = step.cast[DType.uint64]() if step > 0 else (-(step + 1)).cast[DType.uint64]() + 1
    var span = high.cast[DType.uint64]() - low.cast[DType.uint64]()
    var reach = (span // stride) * stride
    var first: Int64  # The smallest value in the series.
    var last: Int64  # The largest value in the series.
    if step > 0:
        first = low
        last = (low.cast[DType.uint64]() + reach).cast[DType.int64]()
    else:
        last = high
        first = (high.cast[DType.uint64]() - reach).cast[DType.int64]()

    # Without an ORDER BY to satisfy, follow the direction of the step.
    c.descending = Bool(plan & _PLAN_DESC) or (step < 0 and not (plan & _PLAN_ASC))
    c.stride = stride
    c.value = last if c.descending else first
    c.end = first if c.descending else last
    c.done = False


def _next(cursor: MutExternalPointer[SeriesCursor]) raises:
    """xNext: moves to the next value. Stops exactly at the last value, so it never overflows.

    Args:
        cursor: The cursor.
    """
    ref c = cursor[]
    if c.value == c.end:
        c.done = True
        return
    if c.descending:
        c.value = (c.value.cast[DType.uint64]() - c.stride).cast[DType.int64]()
    else:
        c.value = (c.value.cast[DType.uint64]() + c.stride).cast[DType.int64]()
    c.row_id += 1


def _eof(cursor: MutExternalPointer[SeriesCursor]) -> Bool:
    """xEof: reports whether the series is exhausted.

    Args:
        cursor: The cursor.

    Returns:
        True once every value has been returned.
    """
    return cursor[].done


def _column(cursor: MutExternalPointer[SeriesCursor], mut ctx: Context, col: c_int) raises:
    """xColumn: returns the current value, or the `start`, `stop` and `step` in effect.

    Args:
        cursor: The cursor.
        ctx: The result context.
        col: The column index.
    """
    ref c = cursor[]
    if col == _COLUMN_START:
        ctx.result_int64(c.start)
    elif col == _COLUMN_STOP:
        ctx.result_int64(c.stop)
    elif col == _COLUMN_STEP:
        ctx.result_int64(c.step)
    else:
        ctx.result_int64(c.value)


def _rowid(cursor: MutExternalPointer[SeriesCursor]) raises -> Int64:
    """xRowid: returns the 1-based position of the current value.

    Args:
        cursor: The cursor.

    Returns:
        The rowid.
    """
    return cursor[].row_id


def load_module(mut conn: Connection) raises SlightError:
    """Registers the `generate_series` table-valued function on `conn`.

    Args:
        conn: The connection to register it on.

    Raises:
        SqliteError: If the module cannot be registered.
        FunctionUnavailableError: If the loaded libsqlite3 does not provide `sqlite3_create_module_v2`.
    """
    conn.create_module[
        SeriesTab,
        SeriesCursor,
        _connect,
        _best_index,
        _open,
        _filter,
        _next,
        _eof,
        _column,
        _rowid,
        eponymous_only=True,
    ]("generate_series")
