from slight.ffi.types import MutExternalPointer, sqlite3_context, sqlite3_value
from slight.functions import Context, FunctionFlags
from std.ffi import c_int
from std.math import sqrt

from slight import Connection, Row


def halve(ctx: Context) raises -> Float64:
    return ctx.get_double(0) / 2.0


def halve_user_data(ctx: Context) raises -> Float64:
    var user_data = ctx.user_data()
    var addend = user_data.value().unsafe_bitcast[Float64]()[] if user_data else 0.0
    return (ctx.get_double(0) / 2.0) + addend


def mojo_sqrt(ctx: Context) raises -> Float64:
    return sqrt(ctx.get_double(0))

def main() raises:
    var conn = Connection.open_in_memory()
    conn.create_scalar_function[halve](
        "halve",
        n_arg=1,
    )

    def get_result(row: Row) raises -> Float64:
        return row.get[Float64](0)

    print("Result:", conn.one_row("SELECT halve(10.0)", get_result))

    conn.create_scalar_function[halve_user_data](
        "halve_user_data",
        n_arg=1,
        user_data=5.5
    )

    print("Result:", conn.one_row("SELECT halve_user_data(10.0)", get_result))

    conn.create_scalar_function[mojo_sqrt](
        "mojo_sqrt",
        n_arg=1,
    )

    print("Result:", conn.one_row("SELECT mojo_sqrt(15.0)", get_result))
