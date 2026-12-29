from slight.functions import Context
from std.math import sqrt

from slight import Connection, Row


def initials(first: String, last: Optional[String]) -> String:
    """A plain Mojo function. Only `last` can be NULL: if `first` is, the result is NULL."""
    var result = String(first[byte=:1])
    if last:
        result += last.value()[byte=:1]
    return result


# Functions that take a `Context` read the arguments themselves, and can use user data.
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

    # The number of arguments and their types come from the function.
    conn.create_scalar_function[initials]("initials")
    print("Result:", conn.one_column[String]("SELECT initials('Ada', 'Lovelace')"))
    print("Result:", conn.one_column[String]("SELECT initials('Ada', NULL)"))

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
