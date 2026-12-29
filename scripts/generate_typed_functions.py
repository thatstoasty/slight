"""Generates the overloads that register plain Mojo functions as SQL functions, one per number of arguments.

Mojo can't infer the types of a variable number of function arguments, so each count needs its own overload.
Rewrites the marked regions of slight/functions.mojo and slight/connection.mojo. Run `pixi run format` afterwards.

Usage: python3 scripts/generate_typed_functions.py
"""

from pathlib import Path

MAX_ARGS = 8
SLIGHT = Path(__file__).resolve().parent.parent / "slight"
ORDINALS = ["first", "second", "third", "fourth", "fifth", "sixth", "seventh", "eighth"]

SCALAR_DOC = """\
        The argument count and types come from `func`. Arguments can be any type that implements `FromSQL`, and the
        result any type that implements `ToSQL`. Functions with up to 8 arguments are supported.

        If an argument is NULL, the result is NULL and `func` isn't called, unless that argument is an `Optional`
        or a `Value`, which receive the NULL. Return an empty `Optional` for a NULL result. If `func` raises or an
        argument has the wrong type, the query fails with that error.

        Registering the same name with another number of arguments adds an overload. For a variable number of
        arguments, or to use `Context`, pass `n_arg` and a function that takes a `Context`.

        ```mojo
        from slight import Connection

        def halve(x: Float64) -> Float64:
            return x / 2

        def main() raises:
            var db = Connection.open_in_memory()
            db.create_scalar_function[halve]("halve")
            print(db.one_column[Float64]("SELECT halve(10.0)"))  # 5.0
        ```
"""


AGGREGATE_DOC = """\
        The type of `step`'s first argument is the state: each group gets a new one, `step` updates it for each row,
        and its `finalize` returns the result. The argument count and types come from the rest of `step`'s arguments.
        They can be any type that implements `FromSQL`, and the result any type that implements `ToSQL`. Up to 8
        arguments are supported, besides the state.

        If an argument is NULL, the row is skipped, unless that argument is an `Optional` or a `Value`, which receive
        the NULL. If no rows were aggregated, `finalize` is called on a new state. If a function raises or an argument
        has the wrong type, the query fails with that error.

        Registering the same name with another number of arguments adds an overload. For a variable number of
        arguments, or to use `Context`, pass `n_arg` and functions that take a `Context`.

        ```mojo
        from slight import AggregateState, Connection

        struct Longest(AggregateState):
            comptime Result = Int
            var length: Int

            def __init__(out self):
                self.length = 0

            def step(mut self, text: String):
                self.length = max(self.length, text.byte_length())

            def finalize(self) -> Int:
                return self.length

        def main() raises:
            var db = Connection.open_in_memory()
            db.create_aggregate_function[Longest.step]("longest")
            print(db.one_column[Int]("SELECT longest(value) FROM json_each('[\\"a\\", \\"abc\\"]')"))  # 3
        ```
"""

WINDOW_DOC = """\
        This is like registering an aggregate function from `step`, which the result can also be used as, with an
        `inverse` that undoes `step` for a row that leaves the window. SQLite passes it the same arguments, and it is
        also skipped for a row with a NULL argument. `finalize` is called for every row of the result, on a copy of
        the state.

        ```mojo
        from slight import AggregateState, Connection

        struct Sum(AggregateState, Copyable):
            comptime Result = Int
            var total: Int

            def __init__(out self):
                self.total = 0

            def step(mut self, x: Int):
                self.total += x

            def inverse(mut self, x: Int):
                self.total -= x

            def finalize(self) -> Int:
                return self.total

        def main() raises:
            var db = Connection.open_in_memory()
            db.create_window_function[Sum.step, Sum.inverse]("my_sum")
            var stmt = db.prepare(
                "SELECT my_sum(value) OVER (ORDER BY value ROWS 1 PRECEDING) FROM json_each('[1, 2, 3]')"
            )
            for row in stmt.query():
                print(row.get[Int](0))  # 1, 3, 5
        ```
"""


def types(n: int) -> list[str]:
    return [f"A{i}" for i in range(1, n + 1)]


def type_params(names: list[str], indent: str) -> str:
    return "".join(f"{indent}{t}: MoveDestructible,\n" for t in names)


def argument_docs(n: int) -> str:
    return "".join(f"        A{i + 1}: The type of the {ORDINALS[i]} argument.\n" for i in range(n))


def type_docs(n: int) -> str:
    return argument_docs(n) + "        R: The type of the result.\n"


def scalar_adapter(n: int) -> str:
    values = "".join(f"    var v{i} = ctx.get_raw({i - 1})\n" for i in range(1, n + 1))
    skip = " or ".join(f"_skips_null[A{i}](v{i})" for i in range(1, n + 1))
    skip = f"    if {skip}:\n        return None\n" if n else ""
    call = ", ".join(f"_argument[A{i}](v{i}, {i})" for i in range(1, n + 1))
    return f'''def _typed_scalar{n}[
{type_params([*types(n), "R"], "    ")}    //,
    func: def({", ".join(types(n))}) raises thin -> R,
](mut ctx: Context) raises -> Optional[R]:
    """Calls `func` with the arguments of an SQL function call, converted to their Mojo types.

    Parameters:
{type_docs(n)}        func: The function to call.

    Args:
        ctx: The SQLite context for the function call.

    Returns:
        The function's result, or None if an argument that can't be NULL is.
    """
{values}{skip}    return func({call})
'''


def scalar_method(n: int) -> str:
    count = "no arguments" if n == 0 else "1 argument" if n == 1 else f"{n} arguments"
    doc = SCALAR_DOC if n == 1 else "        See the overload for a function with 1 argument for how arguments, NULLs and errors are handled.\n"
    docs = "".join("    " + line + "\n" for line in type_docs(n).splitlines())
    return f'''    def create_scalar_function[
{type_params([*types(n), "R"], "        ")}        //,
        func: def({", ".join(types(n))}) raises thin -> R,
    ](
        mut self,
        var fn_name: String,
        *,
        flags: FunctionFlags = FunctionFlags.UTF8 | FunctionFlags.DETERMINISTIC,
    ) raises SqliteError:
        """Registers a Mojo function that takes {count} as an SQL function.

{doc}
        Parameters:
{docs}            func: The function to register.

        Args:
            fn_name: Name of the SQL function to create.
            flags: Function flags. The default says that `func` always returns the same result for the same
                arguments; leave out `DETERMINISTIC` if it doesn't.

        Raises:
            SqliteError: If the function could not be attached to the connection.
        """
        comptime if _is_typed_function[{", ".join(["R", *types(n)])}]():
            self.create_scalar_function[_typed_scalar{n}[func]](fn_name^, {n}, flags)
        else:
            _reject_function[{", ".join(["R", *types(n)])}]()
'''


def step_adapter(n: int) -> str:
    values = "".join(f"    var v{i} = ctx.get_raw({i - 1})\n" for i in range(1, n + 1))
    skip = " or ".join(f"_skips_null[A{i}](v{i})" for i in range(1, n + 1))
    call = ", ".join(f"_argument[A{i}](v{i}, {i})" for i in range(1, n + 1))
    return f'''def _typed_step{n}[
    S: AggregateState,
{type_params(types(n), "    ")}    //,
    func: def(mut S, {", ".join(types(n))}) raises thin -> None,
](mut ctx: Context, mut state: S) raises:
    """Calls `func` with the state and arguments of an SQL aggregate or window function, converted to their Mojo types.

    Does nothing if an argument that can't be NULL is.

    Parameters:
        S: The type of the state.
{argument_docs(n)}        func: The step or inverse function to call.

    Args:
        ctx: The SQLite context for the function call.
        state: The state of the group or window.
    """
{values}    if {skip}:
        return
    func(state, {call})
'''


def aggregate_method(n: int, window: bool) -> str:
    arguments = "1 argument" if n == 1 else f"{n} arguments"
    kind = "window" if window else "aggregate"
    article = "a" if window else "an"
    function = f"def(mut S, {', '.join(types(n))}) raises thin -> None"
    parameters = f"        step: {function},\n"
    parameter_docs = "            step: The function that adds a row to the state.\n"
    callbacks = f"_typed_init[S], _typed_step{n}[step], _typed_final[S]"
    raises = "            SqliteError: If the function could not be attached to the connection.\n"
    if window:
        parameters += f"        inverse: {function},\n"
        parameter_docs += "            inverse: The function that removes a row from the state.\n"
        callbacks += f", _typed_value[S], _typed_step{n}[inverse]"
        raises += (
            "            FunctionUnavailableError: If the loaded libsqlite3 does not provide"
            " `sqlite3_create_window_function`.\n"
        )
    doc = (WINDOW_DOC if window else AGGREGATE_DOC) if n == 1 else (
        "        See the overload for a function with 1 argument for how the state, arguments, NULLs and errors are"
        " handled.\n"
    )
    docs = "".join("    " + line + "\n" for line in argument_docs(n).splitlines())
    check = ", ".join(["S.Result", *types(n)])
    return f'''    def create_{kind}_function[
        S: AggregateState{" & Copyable" if window else ""},
{type_params(types(n), "        ")}        //,
{parameters}    ](
        mut self,
        var fn_name: String,
        *,
        flags: FunctionFlags = FunctionFlags.UTF8 | FunctionFlags.DETERMINISTIC,
    ) raises {"SlightError" if window else "SqliteError"}:
        """Registers {article} {kind} function that takes {arguments}, from a state type and its functions.

{doc}
        Parameters:
            S: The type of the state.
{docs}{parameter_docs}
        Args:
            fn_name: Name of the SQL function to create.
            flags: Function flags. The default says that the function always returns the same result for the same
                rows; leave out `DETERMINISTIC` if it doesn't.

        Raises:
{raises}        """
        comptime if _is_typed_function[{check}]():
            self.create_{kind}_function[{callbacks}](fn_name^, {n}, flags)
        else:
            _reject_function[{check}]()
'''


def replace_region(path: Path, code: str, indent: str = "") -> None:
    begin = f"{indent}# BEGIN GENERATED by scripts/generate_typed_functions.py\n"
    end = f"{indent}# END GENERATED\n"
    text = path.read_text()
    head, rest = text.split(begin)
    path.write_text(head + begin + code + end + rest.split(end, 1)[1])


if __name__ == "__main__":
    # A function that takes no arguments is only useful as a scalar one.
    scalar, aggregate = range(MAX_ARGS + 1), range(1, MAX_ARGS + 1)
    adapters = [*map(scalar_adapter, scalar), *map(step_adapter, aggregate)]
    methods = [
        *map(scalar_method, scalar),
        *(aggregate_method(n, window=False) for n in aggregate),
        *(aggregate_method(n, window=True) for n in aggregate),
    ]
    replace_region(SLIGHT / "functions.mojo", "\n\n" + "\n\n".join(adapters) + "\n\n")
    replace_region(SLIGHT / "connection.mojo", "\n" + "\n".join(methods) + "\n", "    ")
