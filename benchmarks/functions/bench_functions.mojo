"""Benchmarks for scalar, aggregate, and window SQL function registration and use.

Measures the cost of:
- Registration   — opening a connection and calling `create_scalar_function[...]`, no invocation.
- Scalar UDF     — register + call a scalar function over 200 rows, taking a `Context` or typed arguments.
- Aggregate UDF  — register + `SELECT my_sum(value) FROM t` over 200 rows, both ways.
- Window UDF     — register + a windowed `OVER (...)` query over 200 rows, both ways.

`run.mojo` opens one in-memory connection per module, creates the table(s)
these benchmarks use, and passes a pointer to it as the benchmark input. Only
the work inside each `do()` closure is timed; opening the connection and
creating the tables are not.
Here that is table `t` (value) with 200 rows. Each iteration re-registers its
function, replacing the previous registration, so registration is part of the
scalar, aggregate and window timings. `bench_udf_registration` opens its own
connection on each iteration, so its timing includes opening one.

These functions have no `main`; `benchmarks/run.mojo` registers and runs them.
From the workspace root::

    pixi run benchmarks
"""

from slight.connection import Connection
from slight.flags import PrepFlag
from slight.functions import AggregateState, Context, FunctionFlags
from slight.sqlite3.types import MutExternalPointer
from std.benchmark import Bencher


def halve(ctx: Context) raises -> Float64:
    return ctx.get_double(0) / 2.0


def halve_typed(x: Float64) -> Float64:
    return x / 2.0


struct Sum(AggregateState, Copyable):
    comptime Result = Int64
    var total: Int64

    def __init__(out self):
        self.total = 0

    def step(mut self, x: Int64):
        self.total += x

    def inverse(mut self, x: Int64):
        self.total -= x

    def finalize(self) -> Int64:
        return self.total


def sum_init(mut ctx: Context) raises -> Int64:
    return 0


def sum_step(mut ctx: Context, mut acc: Int64) raises:
    acc += ctx.get_int64(0)


def sum_finalize(mut ctx: Context, acc: Int64) raises -> Optional[Int64]:
    return acc


def sum_inverse(mut ctx: Context, mut acc: Int64) raises:
    acc -= ctx.get_int64(0)


def sum_value(acc: Optional[Int64]) raises -> Optional[Int64]:
    return acc.copy()


# ===----------------------------------------------------------------------=== #
# Benchmark functions
# ===----------------------------------------------------------------------=== #


def bench_udf_registration(mut b: Bencher) raises:
    """Open a connection and register a scalar function, with no invocation."""

    def do() raises:
        var conn = Connection.open_in_memory()
        conn.create_scalar_function[halve]("halve", n_arg=1)

    b.iter(do)


def bench_scalar_udf(mut b: Bencher, conn: MutExternalPointer[Connection]) raises:
    """Register and call a scalar function over 200 rows."""

    def do() raises {imm conn}:
        conn[].create_scalar_function[halve]("halve", n_arg=1)
        var stmt = conn[].prepare("SELECT halve(value) FROM t", PrepFlag.none)
        for _ in stmt.query():
            pass

    b.iter(do)


def bench_typed_scalar_udf(mut b: Bencher, conn: MutExternalPointer[Connection]) raises:
    """Like `bench_scalar_udf`, with a plain Mojo function instead of one that takes a `Context`."""

    def do() raises {imm conn}:
        conn[].create_scalar_function[halve_typed]("halve_typed")
        var stmt = conn[].prepare("SELECT halve_typed(value) FROM t", PrepFlag.none)
        for _ in stmt.query():
            pass

    b.iter(do)


def bench_aggregate_udf(mut b: Bencher, conn: MutExternalPointer[Connection]) raises:
    """Register `my_sum` and run `SELECT my_sum(value) FROM t` over 200 rows."""

    def do() raises {imm conn}:
        conn[].create_aggregate_function[sum_init, sum_step, sum_finalize](
            "my_sum",
            n_arg=1,
            flags=FunctionFlags.utf8 | FunctionFlags.deterministic,
        )
        var stmt = conn[].prepare("SELECT my_sum(value) FROM t", PrepFlag.none)
        for _ in stmt.query():
            pass

    b.iter(do)


def bench_window_udf(mut b: Bencher, conn: MutExternalPointer[Connection]) raises:
    """Register `my_sum` as a window function and run a windowed `OVER (...)`
    query over 200 rows."""

    def do() raises {imm conn}:
        conn[].create_window_function[sum_init, sum_step, sum_finalize, sum_value, sum_inverse](
            "my_sum",
            n_arg=1,
            flags=FunctionFlags.utf8 | FunctionFlags.deterministic,
        )
        var stmt = conn[].prepare(
            "SELECT value, my_sum(value) OVER (ORDER BY value ROWS BETWEEN 1 PRECEDING AND CURRENT ROW) FROM t",
            PrepFlag.none,
        )
        for _ in stmt.query():
            pass

    b.iter(do)


def bench_typed_aggregate_udf(mut b: Bencher, conn: MutExternalPointer[Connection]) raises:
    """Like `bench_aggregate_udf`, with a state type instead of functions that take a `Context`."""

    def do() raises {imm conn}:
        conn[].create_aggregate_function[Sum.step]("typed_sum")
        var stmt = conn[].prepare("SELECT typed_sum(value) FROM t", PrepFlag.none)
        for _ in stmt.query():
            pass

    b.iter(do)


def bench_typed_window_udf(mut b: Bencher, conn: MutExternalPointer[Connection]) raises:
    """Like `bench_window_udf`, with a state type instead of functions that take a `Context`."""

    def do() raises {imm conn}:
        conn[].create_window_function[Sum.step, Sum.inverse]("typed_sum")
        var stmt = conn[].prepare(
            "SELECT value, typed_sum(value) OVER (ORDER BY value ROWS BETWEEN 1 PRECEDING AND CURRENT ROW) FROM t",
            PrepFlag.none,
        )
        for _ in stmt.query():
            pass

    b.iter(do)
