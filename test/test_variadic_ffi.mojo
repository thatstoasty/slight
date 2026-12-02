"""Tests for the SQLite calls that pass variadic C arguments.

`_DLCallable` only makes fixed-argument calls, so slight lays out variadic
arguments itself (see `_VARIADIC_ARGS_ON_STACK` in `slight/c/raw_bindings.mojo`).
These tests check that the arguments arrive where SQLite reads them.
"""
from std.ffi import _get_global, c_char, c_int
from std.memory.alloc import unsafe_alloc
from std.testing import TestSuite, assert_equal, assert_raises, assert_true

from slight.c.types import (
    ImmExternalPointer,
    ImmExternalStringSlice,
    MutExternalPointer,
    sqlite3_index_info,
    sqlite3_value,
)
from slight.connection import Connection
from slight.trace import clear_config_log, config_log, log
from slight.vtab.vtab import (
    VTabBestIndexFn,
    VTabColumnFn,
    VTabConfig,
    VTabConnectFn,
    VTabConnection,
    VTabConnectResult,
    VTabEofFn,
    VTabFilterFn,
    VTabNextFn,
    VTabOpenFn,
    VTabRowidFn,
)
from slight.context import Context


# ===----------------------------------------------------------------------=== #
# sqlite3_config(SQLITE_CONFIG_LOG, ...) and sqlite3_log
# ===----------------------------------------------------------------------=== #


def _init_logged() -> Optional[MutExternalPointer[NoneType]]:
    var ptr = unsafe_alloc[List[String]](count=1)
    ptr.unsafe_write(List[String]())
    return ptr.unsafe_bitcast[NoneType]()


def _destroy_logged(ptr: Optional[MutExternalPointer[NoneType]]):
    if ptr:
        var list = ptr.value().unsafe_bitcast[List[String]]()
        list.unsafe_deinit_pointee()
        list.unsafe_free()


def _logged() -> MutExternalPointer[List[String]]:
    """The messages `_collect_log` received. `LogFn` carries no state, so they go in a process global."""
    return _get_global["slight_test_variadic_ffi_log", _init_logged, _destroy_logged]().value().unsafe_bitcast[
        List[String]
    ]()


def _collect_log(err_code: Int32, msg: ImmExternalStringSlice):
    _logged()[].append(String(t"{err_code}: {msg}"))


def check_log_passes_message_verbatim() raises:
    """`log` must not let SQLite read `%` sequences in the message as directives."""
    # With the message used as the format, `%s` and `%n` would read arguments
    # that were never passed, and `%%` would collapse to `%`.
    var msg = String("100%% done: %s %d %n")
    log(Int32(1), msg)
    assert_equal(len(_logged()[]), 1)
    assert_equal(_logged()[][0], "1: 100%% done: %s %d %n")


def check_sqlite_errors_are_logged() raises:
    """SQLite's own errors reach the callback too."""
    var db = Connection.open_in_memory()
    with assert_raises():
        _ = db.prepare("SELECT * FROM missing_table")
    var found = False
    for line in _logged()[]:
        if "no such table: missing_table" in line:
            found = True
    assert_true(found, "SQLite did not log the prepare error")


def check_clear_config_log_stops_logging() raises:
    """`clear_config_log` turns the log off; since SQLite 3.42 that works after initialization too."""
    clear_config_log()
    var before = len(_logged()[])
    var msg = String("not delivered")
    log(Int32(1), msg)
    assert_equal(len(_logged()[]), before)


# ===----------------------------------------------------------------------=== #
# sqlite3_vtab_config(db, SQLITE_VTAB_CONSTRAINT_SUPPORT, X)
# ===----------------------------------------------------------------------=== #


@fieldwise_init
struct ConfigVTab(Movable):
    var placeholder: Int


@fieldwise_init
struct ConfigCursor(Movable):
    var row: Int


def config_connect[origin: ImmOrigin, //](
    db: VTabConnection,
    aux: MutExternalPointer[NoneType],
    module_name: String,
    database_name: String,
    table_name: String,
    argv: Span[String, origin],
) raises -> VTabConnectResult[ConfigVTab]:
    # Each call raises if sqlite3_vtab_config does not return SQLITE_OK.
    var conn = VTabConnection(db.db)
    conn.set_constraint_support(False)
    conn.set_constraint_support(True)
    conn.config(VTabConfig.CONSTRAINT_SUPPORT)
    conn.config(VTabConfig.INNOCUOUS)
    return VTabConnectResult[ConfigVTab](schema="CREATE TABLE x(value INTEGER)", vtab=ConfigVTab(0))


def config_best_index(
    vtab: MutExternalPointer[ConfigVTab],
    index_info: MutExternalPointer[sqlite3_index_info],
) raises -> Bool:
    return False


def config_open(vtab: MutExternalPointer[ConfigVTab]) raises -> ConfigCursor:
    return ConfigCursor(0)


def config_filter(
    cursor: MutExternalPointer[ConfigCursor],
    idx_num: c_int,
    idx_str: Optional[StringSpan[ImmUntrackedOrigin]],
    argv: MutExternalPointer[MutExternalPointer[sqlite3_value]],
    argc: c_int,
) raises:
    cursor[].row = 0


def config_next(cursor: MutExternalPointer[ConfigCursor]) raises:
    cursor[].row += 1


def config_eof(cursor: MutExternalPointer[ConfigCursor]) -> Bool:
    return cursor[].row >= 1


def config_column(cursor: MutExternalPointer[ConfigCursor], mut ctx: Context, i: c_int) raises:
    ctx.result_int64(Int64(cursor[].row))


def config_rowid(cursor: MutExternalPointer[ConfigCursor]) raises -> Int64:
    return Int64(cursor[].row)


def test_vtab_config_constraint_support() raises:
    var db = Connection.open_in_memory()
    db.create_module[
        ConfigVTab,
        ConfigCursor,
        config_connect,
        config_best_index,
        config_open,
        config_filter,
        config_next,
        config_eof,
        config_column,
        config_rowid,
    ]("config_vtab")
    db.execute_batch("CREATE VIRTUAL TABLE t USING config_vtab()")
    var stmt = db.prepare("SELECT value FROM t")
    var rows = 0
    for row in stmt.query():
        assert_equal(row.get[Int](0), 0)
        rows += 1
    assert_equal(rows, 1)


def main() raises:
    # These run in order, outside the suite, since the log callback is process-wide.
    config_log(_collect_log)
    check_log_passes_message_verbatim()
    check_sqlite_errors_are_logged()
    check_clear_config_log_stops_logging()
    TestSuite.discover_tests[__functions_in_module()]().run()
