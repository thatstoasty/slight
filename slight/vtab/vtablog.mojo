"""`vtablog`: a writable virtual table that prints every call SQLite makes to it.

A port of SQLite's `ext/misc/vtablog.c` (and rusqlite's `vtab::vtablog`), useful for seeing
how SQLite drives a virtual table: which plans it asks about, when it opens cursors, and
what it passes to xUpdate and the transaction methods.

```mojo
from slight import Connection
from slight.vtab import vtablog

var db = Connection.open_in_memory()
vtablog.load_module(db)
db.execute_batch(
    "CREATE VIRTUAL TABLE temp.log USING vtablog(schema='CREATE TABLE x(a, b, c)', rows=3)"
)
db.execute_batch("SELECT * FROM log")  # Prints each xOpen, xFilter, xColumn, xNext, ...
```

Arguments:

- `schema=SQL` (required): the `CREATE TABLE` statement declaring the columns.
- `rows=N`: how many rows a scan returns (default 10). Column `i` of row `r` is the
  `i`-th letter followed by `r`, e.g. `b2`; past 26 columns it's `i` then `r`.

Writes are logged but change nothing, so the table always reads the same. An INSERT
reports `rows` as the new rowid.
"""

from slight.connection import Connection
from slight.context import Context
from slight.error import SlightError
from slight.sqlite3.types import MutExternalPointer
from slight.sqlite3.value import sqlite3_value
from slight.sqlite3.vtab import sqlite3_index_info
from slight.vtab.csvtab import _dequote
from slight.vtab.index_info import FilterArgs, IndexInfo
from slight.vtab.update import UpdateArgs
from std.ffi import c_int

from slight.vtab.vtab import VTabConnection, VTabConnectResult


comptime _LETTERS = "abcdefghijklmnopqrstuvwxyz"
"""Column `i` of row `r` reads as `_LETTERS[i]` followed by `r`."""


struct VTabLog(Movable):
    """State of one `vtablog` table."""

    var name: String
    """The table's name, used to label log lines."""
    var n_rows: Int64
    """How many rows a scan returns."""
    var n_cursors: Int
    """How many cursors have been opened, to number them."""

    def __init__(out self, var name: String, n_rows: Int64):
        """Creates the state.

        Args:
            name: The table's name.
            n_rows: How many rows a scan returns.
        """
        self.name = name^
        self.n_rows = n_rows
        self.n_cursors = 0

    def __deinit__(deinit self):
        """Logs the disconnect (xDisconnect or the end of xDestroy)."""
        print(t"VTabLog::disconnect(tab={self.name})")


struct VTabLogCursor(Movable):
    """A scan over a `vtablog` table."""

    var tab: MutExternalPointer[VTabLog]
    """The table being scanned."""
    var id: Int
    """The cursor's number within the table."""
    var rowid: Int64
    """The current row."""

    def __init__(out self, tab: MutExternalPointer[VTabLog], id: Int):
        """Creates a cursor before its first `filter`.

        Args:
            tab: The table.
            id: The cursor's number.
        """
        self.tab = tab
        self.id = id
        self.rowid = 0

    def __deinit__(deinit self):
        """Logs xClose."""
        print(t"VTabLogCursor::close(tab={self.tab[].name}, cursor={self.id})")


def _connect_or_create[
    origin: ImmOrigin, //, is_create: Bool
](table_name: String, database_name: String, args: Span[String, origin]) raises -> VTabConnectResult[VTabLog]:
    """Shared xConnect/xCreate body: parses the arguments and logs the call.

    Parameters:
        origin: The origin of the arguments.
        is_create: Whether this is xCreate.

    Args:
        table_name: The table name.
        database_name: The database name.
        args: The module arguments.

    Returns:
        The declared schema and the table state.

    Raises:
        Error: On a missing schema, a repeated or unknown argument, or a bad `rows`.
    """
    var schema: Optional[String] = None
    var n_rows: Optional[Int64] = None
    var arg_list = String()
    for i in range(len(args)):
        ref arg = args[i]
        arg_list.write(", " if i > 0 else "", arg)
        guard case .some(eq) = arg.find("=") else:
            raise Error(t"unrecognized argument '{arg}'")
        var key = String(StringSpan(unsafe_from_utf8=arg.as_bytes()[:eq]).strip())
        var value = _dequote(StringSpan(unsafe_from_utf8=arg.as_bytes()[eq + 1 :]).strip())
        if key == "schema":
            if schema:
                raise Error("more than one 'schema' argument")
            schema = value^
        elif key == "rows":
            if n_rows:
                raise Error("more than one 'rows' argument")
            try:
                n_rows = Int64(Int(value))
            except:
                raise Error(t"invalid 'rows' argument '{value}'")
        else:
            raise Error(t"unrecognized argument '{key}'")

    print(t"VTabLog::{'create' if is_create else 'connect'}(tab={table_name}, db={database_name}, args=[{arg_list}])")
    if not schema:
        raise Error("no schema defined")
    return VTabConnectResult[VTabLog](schema=schema.take(), vtab=VTabLog(table_name.copy(), n_rows.or_else(10)))


def _connect[
    origin: ImmOrigin, //
](
    db: VTabConnection,
    aux: MutExternalPointer[NoneType],
    module_name: String,
    database_name: String,
    table_name: String,
    args: Span[String, origin],
) raises -> VTabConnectResult[VTabLog]:
    """xConnect.

    Args:
        db: The connection.
        aux: Unused.
        module_name: The module name.
        database_name: The database name.
        table_name: The table name.
        args: The module arguments.

    Returns:
        The schema and table state.

    Raises:
        Error: If the arguments are invalid.
    """
    return _connect_or_create[is_create=False](table_name, database_name, args)


def _create[
    origin: ImmOrigin, //
](
    db: VTabConnection,
    aux: MutExternalPointer[NoneType],
    module_name: String,
    database_name: String,
    table_name: String,
    args: Span[String, origin],
) raises -> VTabConnectResult[VTabLog]:
    """xCreate.

    Args:
        db: The connection.
        aux: Unused.
        module_name: The module name.
        database_name: The database name.
        table_name: The table name.
        args: The module arguments.

    Returns:
        The schema and table state.

    Raises:
        Error: If the arguments are invalid.
    """
    return _connect_or_create[is_create=True](table_name, database_name, args)


def _destroy(vtab: MutExternalPointer[VTabLog]) raises:
    """XDestroy: logs the `DROP TABLE`.

    Args:
        vtab: The table.
    """
    print(t"VTabLog::destroy(tab={vtab[].name})")


def _best_index(vtab: MutExternalPointer[VTabLog], index_info: MutExternalPointer[sqlite3_index_info]) raises -> Bool:
    """XBestIndex: logs the constraints and ORDER BY, and accepts a full scan.

    The first usable `IN (...)` constraint is taken as one list, so xFilter can log its values.

    Args:
        vtab: The table.
        index_info: The planner's question.

    Returns:
        True: every plan is a full scan.
    """
    var info = IndexInfo(index_info)
    print(
        t"VTabLog::best_index(tab={vtab[].name}, constraints={info.constraint_count()},"
        t" order_by={info.order_by_count()}, columns_used={info.columns_used()}, distinct={info.distinct()})"
    )
    var in_constraint: Optional[Int] = None
    for i in range(info.constraint_count()):
        var constraint = info.constraint(i)
        var rhs = info.rhs_value(i)
        var is_in = info.is_in_constraint(i)
        var rhs_text = String(rhs.value()) if rhs else String("unknown")
        print(t"  constraint[{i}]: {constraint}, rhs={rhs_text}, in={is_in}")
        if is_in and constraint.usable and not in_constraint:
            in_constraint = i
    if in_constraint:
        _ = info.set_in_constraint(in_constraint.value())
        info.set_argv_index(in_constraint.value(), 1)
        info.set_idx_num(1)  # Tells xFilter that argument 0 is an IN list.
    for i in range(info.order_by_count()):
        print(t"  order_by[{i}]: {info.order_by(i)}")
    info.set_estimated_cost(500.0)
    info.set_estimated_rows(500)
    return True


def _open(vtab: MutExternalPointer[VTabLog]) raises -> VTabLogCursor:
    """XOpen: numbers and logs the new cursor.

    Args:
        vtab: The table.

    Returns:
        The cursor.
    """
    vtab[].n_cursors += 1
    print(t"VTabLog::open(tab={vtab[].name}, cursor={vtab[].n_cursors})")
    return VTabLogCursor(vtab, vtab[].n_cursors)


def _filter(
    cursor: MutExternalPointer[VTabLogCursor],
    idx_num: c_int,
    idx_str: Optional[StringSpan[ImmUntrackedOrigin]],
    argv: MutExternalPointer[MutExternalPointer[sqlite3_value]],
    argc: c_int,
) raises:
    """XFilter: logs the scan and rewinds to the first row.

    Args:
        cursor: The cursor.
        idx_num: The plan number from xBestIndex.
        idx_str: The plan string from xBestIndex.
        argv: The constraint values.
        argc: How many there are.
    """
    print(t"VTabLogCursor::filter(tab={cursor[].tab[].name}, cursor={cursor[].id}, idx_num={idx_num}, args={argc})")
    if idx_num == 1:
        var values = FilterArgs(argv, argc).in_values(0)
        while True:
            var value = values.next()
            if not value:
                break
            print(t"  in_value: {value.value()}")
    cursor[].rowid = 0


def _next(cursor: MutExternalPointer[VTabLogCursor]) raises:
    """XNext: moves to the next row.

    Args:
        cursor: The cursor.
    """
    print(
        t"VTabLogCursor::next(tab={cursor[].tab[].name}, cursor={cursor[].id}):"
        t" rowid {cursor[].rowid} -> {cursor[].rowid + 1}"
    )
    cursor[].rowid += 1


def _eof(cursor: MutExternalPointer[VTabLogCursor]) -> Bool:
    """XEof: True after `rows` rows.

    Args:
        cursor: The cursor.

    Returns:
        True at the end of the scan.
    """
    var eof = cursor[].rowid >= cursor[].tab[].n_rows
    print(t"VTabLogCursor::eof(tab={cursor[].tab[].name}, cursor={cursor[].id}): {eof}")
    return eof


def _column(cursor: MutExternalPointer[VTabLogCursor], mut ctx: Context, col: c_int) raises:
    """XColumn: returns e.g. `b2` for column 1 of row 2, or nothing for a column an UPDATE leaves alone.

    Args:
        cursor: The cursor.
        ctx: Where to put the value.
        col: The column.
    """
    if ctx.no_change():
        print(t"VTabLogCursor::column(tab={cursor[].tab[].name}, cursor={cursor[].id}, i={col}): no change")
        return
    var value: String
    if col < 26:
        value = String(_LETTERS[byte=Int(col)], cursor[].rowid)
    else:
        value = String(col, cursor[].rowid)
    print(t"VTabLogCursor::column(tab={cursor[].tab[].name}, cursor={cursor[].id}, i={col}): {value}")
    ctx.result_text(value^)


def _rowid(cursor: MutExternalPointer[VTabLogCursor]) raises -> Int64:
    """XRowid: the current row number.

    Args:
        cursor: The cursor.

    Returns:
        The rowid.
    """
    print(t"VTabLogCursor::rowid(tab={cursor[].tab[].name}, cursor={cursor[].id}): {cursor[].rowid}")
    return cursor[].rowid


def _format_args(args: UpdateArgs, with_no_change: Bool) -> String:
    """Formats xUpdate's arguments for the log.

    Args:
        args: The arguments.
        with_no_change: Whether to mark unchanged columns.

    Returns:
        E.g. `[NULL, 3, 'a', <no change>]`.
    """
    var out = String("[")
    for i in range(len(args)):
        if i > 0:
            out.write(", ")
        if with_no_change and i >= 2 and args.no_change(i):
            out.write("<no change>")
        else:
            out.write(args.get_ref(i))
    out.write("]")
    return out^


def _delete(vtab: MutExternalPointer[VTabLog], args: UpdateArgs) raises:
    """XUpdate for a DELETE: logs the rowid.

    Args:
        vtab: The table.
        args: The rowid.
    """
    print(t"VTabLog::delete(tab={vtab[].name}, rowid={args.int64(0)})")


def _insert(vtab: MutExternalPointer[VTabLog], args: UpdateArgs) raises -> Int64:
    """XUpdate for an INSERT: logs the values.

    Args:
        vtab: The table.
        args: The new row.

    Returns:
        `rows`, as the new row's rowid.
    """
    print(t"VTabLog::insert(tab={vtab[].name}, on_conflict={args.on_conflict()}, {_format_args(args, False)})")
    return vtab[].n_rows


def _update(vtab: MutExternalPointer[VTabLog], args: UpdateArgs) raises:
    """XUpdate for an UPDATE: logs the values, marking unchanged columns.

    Args:
        vtab: The table.
        args: The old rowid and the new row.
    """
    print(t"VTabLog::update(tab={vtab[].name}, on_conflict={args.on_conflict()}, {_format_args(args, True)})")


def _begin(vtab: MutExternalPointer[VTabLog]) raises:
    """XBegin.

    Args:
        vtab: The table.
    """
    print(t"VTabLog::begin(tab={vtab[].name})")


def _sync(vtab: MutExternalPointer[VTabLog]) raises:
    """XSync.

    Args:
        vtab: The table.
    """
    print(t"VTabLog::sync(tab={vtab[].name})")


def _commit(vtab: MutExternalPointer[VTabLog]) raises:
    """XCommit.

    Args:
        vtab: The table.
    """
    print(t"VTabLog::commit(tab={vtab[].name})")


def _rollback(vtab: MutExternalPointer[VTabLog]) raises:
    """XRollback.

    Args:
        vtab: The table.
    """
    print(t"VTabLog::rollback(tab={vtab[].name})")


def load_module(mut conn: Connection) raises SlightError:
    """Registers the `vtablog` module on `conn`.

    Args:
        conn: The connection to register it on.

    Raises:
        SqliteError: If the module cannot be registered.
        FunctionUnavailableError: If the loaded libsqlite3 does not provide `sqlite3_create_module_v2`.
    """
    conn.create_update_module[
        _connect,
        _best_index,
        _open,
        _filter,
        _next,
        _eof,
        _column,
        _rowid,
        _delete,
        _insert,
        _update,
        create_fn=_create,
        destroy_fn=_destroy,
        begin_fn=_begin,
        sync_fn=_sync,
        commit_fn=_commit,
        rollback_fn=_rollback,
    ]("vtablog")
