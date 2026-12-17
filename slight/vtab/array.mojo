"""`rarray`: a table-valued function that returns the values of a `ValueArray` parameter as rows.

The Mojo counterpart of SQLite's `carray` extension (named `rarray`, as in rusqlite). It lets one
parameter carry a whole list, e.g. for `IN`:

```mojo
from slight.types import ValueArray, Value
from slight.vtab.array import load_module

load_module(db)
var ids = ValueArray([Value.integer(1), Value.integer(3)])
var stmt = db.prepare("SELECT name FROM users WHERE id IN rarray(?1)")
for row in stmt.query([ids]):
    print(row.get[String](0))
```

`rarray` has one visible column, `value`, and a hidden `pointer` column that takes the argument.
Anything other than a bound `ValueArray` (a literal, NULL, another type) yields no rows. The module is
eponymous-only and innocuous.
"""

from slight.connection import Connection
from slight.context import Context
from slight.error import SlightError
from slight.sqlite3.types import MutExternalPointer
from slight.sqlite3.value import sqlite3_value
from slight.sqlite3.vtab import sqlite3_index_info
from slight.types.array import ARRAY_POINTER_TYPE, ValueArray
from slight.vtab.index_info import FilterArgs, IndexConstraintOp, IndexInfo
from std.ffi import c_int

from slight.vtab.vtab import VTabConfig, VTabConnection, VTabConnectResult


comptime _COLUMN_POINTER = 1
"""The hidden `pointer` column, which takes the `ValueArray` argument."""


@fieldwise_init
struct ArrayTab(Movable):
    """The `rarray` virtual table. It has no state of its own."""

    var _unused: Int
    """Placeholder; the table keeps no state."""


@fieldwise_init
struct ArrayCursor(Movable):
    """A scan over one bound `ValueArray`."""

    var array: Optional[ValueArray]
    """The array being scanned, or None if the argument wasn't a `ValueArray`."""
    var row_id: Int
    """The 1-based position of the current value."""


def _connect[
    origin: ImmOrigin, //
](
    db: VTabConnection,
    aux: MutExternalPointer[NoneType],
    module_name: String,
    database_name: String,
    table_name: String,
    args: Span[String, origin],
) raises -> VTabConnectResult[ArrayTab]:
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
    return VTabConnectResult[ArrayTab](schema="CREATE TABLE x(value, pointer hidden)", vtab=ArrayTab(0))


def _best_index(vtab: MutExternalPointer[ArrayTab], index_info: MutExternalPointer[sqlite3_index_info]) raises -> Bool:
    """xBestIndex: passes the `pointer` argument to xFilter when it is usable.

    Args:
        vtab: The table.
        index_info: The planner's request.

    Returns:
        True; a plan is always usable (without the argument it just returns no rows).
    """
    var info = IndexInfo(index_info)
    for i in range(info.constraint_count()):
        var c = info.constraint(i)
        if c.usable and c.op == IndexConstraintOp.EQ and c.column == _COLUMN_POINTER:
            info.set_argv_index(i, 1)
            info.set_omit(i)
            info.set_estimated_cost(1.0)
            info.set_estimated_rows(100)
            info.set_idx_num(1)
            return True
    # Without the argument there is nothing to scan; steer the planner away from this plan.
    info.set_estimated_cost(2_147_483_647.0)
    info.set_estimated_rows(2_147_483_647)
    info.set_idx_num(0)
    return True


def _open(vtab: MutExternalPointer[ArrayTab]) raises -> ArrayCursor:
    """xOpen: creates an empty cursor; xFilter positions it.

    Args:
        vtab: The table.

    Returns:
        The cursor.
    """
    return ArrayCursor(array=None, row_id=1)


def _filter(
    cursor: MutExternalPointer[ArrayCursor],
    idx_num: c_int,
    idx_str: Optional[StringSpan[ImmUntrackedOrigin]],
    argv: MutExternalPointer[MutExternalPointer[sqlite3_value]],
    argc: c_int,
) raises:
    """xFilter: takes a reference to the bound `ValueArray` and starts at its first value.

    Args:
        cursor: The cursor.
        idx_num: 1 if xBestIndex passed the argument, else 0.
        idx_str: Unused.
        argv: The argument values.
        argc: The number of arguments.

    Raises:
        Error: If the loaded libsqlite3 does not provide `sqlite3_value_pointer`.
    """
    var args = FilterArgs(argv, argc)
    cursor[].array = None
    if idx_num > 0 and len(args) > 0:
        var ptr = args.pointer[ValueArray](0, ARRAY_POINTER_TYPE)
        if ptr:
            # Keep our own reference, so the cursor doesn't depend on SQLite's copy.
            cursor[].array = ptr.value()[].copy()
    cursor[].row_id = 1


def _next(cursor: MutExternalPointer[ArrayCursor]) raises:
    """xNext: moves to the next value.

    Args:
        cursor: The cursor.
    """
    cursor[].row_id += 1


def _eof(cursor: MutExternalPointer[ArrayCursor]) -> Bool:
    """xEof: reports whether every value has been returned.

    Args:
        cursor: The cursor.

    Returns:
        True past the last value, or immediately if there is no array.
    """
    ref c = cursor[]
    if not c.array:
        return True
    return c.row_id > len(c.array.value())


def _column(cursor: MutExternalPointer[ArrayCursor], mut ctx: Context, col: c_int) raises:
    """xColumn: returns the current value. The hidden `pointer` column reads as NULL.

    Args:
        cursor: The cursor.
        ctx: The result context.
        col: The column index.
    """
    ref c = cursor[]
    if col == _COLUMN_POINTER or not c.array:
        return
    ctx.set_result_value(c.array.value()[c.row_id - 1])


def _rowid(cursor: MutExternalPointer[ArrayCursor]) raises -> Int64:
    """xRowid: returns the 1-based position of the current value.

    Args:
        cursor: The cursor.

    Returns:
        The rowid.
    """
    return Int64(cursor[].row_id)


def load_module(mut conn: Connection) raises SlightError:
    """Registers the `rarray` table-valued function on `conn`.

    Args:
        conn: The connection to register it on.

    Raises:
        SqliteError: If the module cannot be registered.
        FunctionUnavailableError: If the loaded libsqlite3 does not provide `sqlite3_create_module_v2`.
    """
    conn.create_module[
        ArrayTab,
        ArrayCursor,
        _connect,
        _best_index,
        _open,
        _filter,
        _next,
        _eof,
        _column,
        _rowid,
        eponymous_only=True,
    ]("rarray")
