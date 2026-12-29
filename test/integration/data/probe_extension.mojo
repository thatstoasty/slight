"""The extension that test_extension.py builds, under more than one name, and loads."""
from slight.extension import ApiRoutinesPointer, ConnectionPointer, ErrorMessagePointer, init_extension
from slight.sqlite3.types import SQLITE_EXTENSION_NAME
from slight.trace import clear_config_log
from slight.version import version
from slight.vtab.series import load_module
from std.ffi import c_int
from std.sys.defines import is_defined

from slight import AggregateState, Connection, Context


def slight_version(ctx: Context) raises -> String:
    return version()


def repeat(text: String, count: Int) -> String:
    return text * count


struct Product(AggregateState, Copyable):
    comptime Result = Int
    var value: Int

    def __init__(out self):
        self.value = 1

    def step(mut self, x: Int):
        self.value *= x

    def inverse(mut self, x: Int):
        self.value //= x

    def finalize(self) -> Int:
        return self.value


def fail(ctx: Context) raises -> Int64:
    raise Error("failed on purpose")


def sum_init(mut ctx: Context) raises -> Int64:
    return 0


def sum_step(mut ctx: Context, mut acc: Int64) raises:
    acc += ctx.get_int64(0)


def sum_final(mut ctx: Context, acc: Int64) raises -> Int64:
    return acc


def query_length(mut ctx: Context) raises -> Int64:
    """Runs a query on the connection the function was called on."""
    var db = Connection.unsafe_borrow(ctx.context_db_handle().value())
    return db.one_column[Int64]("SELECT count(*) FROM t")


def unavailable(mut ctx: Context) raises -> String:
    """Calls functions that SQLite doesn't give to extensions, and returns the errors."""
    var db = Connection.unsafe_borrow(ctx.context_db_handle().value())
    var errors = String()
    try:
        var loading = db.enable_extension_loading()
        loading^.disable_extension_loading()
    except e:
        errors += String(e)
    try:
        clear_config_log()
    except e:
        errors += String("; ", e)
    return errors


def compare_reversed(left: Span[Byte, ImmUntrackedOrigin], right: Span[Byte, ImmUntrackedOrigin]) -> Int:
    var a = StringSpan(unsafe_from_utf8=left)
    var b = StringSpan(unsafe_from_utf8=right)
    return -1 if a > b else Int(a < b)


def register(mut db: Connection) raises:
    var name = String(SQLITE_EXTENSION_NAME)
    db.create_scalar_function[slight_version](name + "_version", n_arg=0)
    # SQLite calls back into this library to destroy the user data, when the connection closes.
    db.create_scalar_function[slight_version](name + "_user_data", n_arg=0, user_data=name.copy())
    comptime if is_defined["FAIL_TO_REGISTER"]():
        raise Error("can't register ", name)
    db.create_scalar_function[repeat](name + "_repeat")
    db.create_aggregate_function[Product.step](name + "_product")
    db.create_window_function[Product.step, Product.inverse](name + "_window_product")
    db.create_scalar_function[fail](name + "_fail", n_arg=0)
    db.create_scalar_function[query_length](name + "_count", n_arg=0)
    db.create_scalar_function[unavailable](name + "_unavailable", n_arg=0)
    db.create_aggregate_function[sum_init, sum_step, sum_final](name + "_sum", n_arg=1)
    db.create_collation(name + "_reversed", compare_reversed)
    load_module(db)
    # Leaves a statement in the borrowed connection's cache, which must be finalized for the host to close it.
    _ = db.prepare_cached("SELECT 1")


@export
def sqlite3_extension_init(
    db: ConnectionPointer, pz_err_msg: ErrorMessagePointer, api: ApiRoutinesPointer
) abi("C") -> c_int:
    return init_extension[register](db, pz_err_msg, api)
