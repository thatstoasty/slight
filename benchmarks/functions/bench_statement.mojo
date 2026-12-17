"""Benchmarks for the prepare/bind/step cycle on `Statement`.

Measures the cost of:
- Prepare           — compiling a SQL statement, no execution.
- Prepare cached    — `prepare_cached` of the same SQL, which reuses the compiled statement.
- Cached bind       — `prepare_cached` + binding a `Tuple` + step, next to `Positional bind`.
- Positional bind   — prepare + binding a `Tuple` (?1, ?2, ?3) + step.
- Named bind        — prepare + binding a `Dict` (:name) + step.
- Reset + rebind    — prepare once, then reset+rebind+step 20 times, to show
  the per-execution cost once the prepare cost is spread out.

`run.mojo` opens one in-memory connection per module, creates the table(s)
these benchmarks use, and passes a pointer to it as the benchmark input. Only
the work inside each `do()` closure is timed; opening the connection and
creating the tables are not.
Here that is the empty table `t` (id, name, value); the binding benchmarks
insert into it, so it grows across iterations.

These functions have no `main`; `benchmarks/run.mojo` registers and runs them.
From the workspace root::

    pixi run benchmarks
"""

from slight.connection import Connection
from slight.flags import PrepFlag
from slight.sqlite3.types import MutExternalPointer
from std.benchmark import Bencher


# ===----------------------------------------------------------------------=== #
# Benchmark functions
# ===----------------------------------------------------------------------=== #


def bench_prepare(mut b: Bencher, conn: MutExternalPointer[Connection]) raises:
    """Cost of `Connection.prepare`, with no binding or stepping."""

    def do() raises {imm conn}:
        var stmt = conn[].prepare("SELECT id, name, value FROM t WHERE id = ?1", PrepFlag.NONE)
        _ = stmt

    b.iter(do)


def bench_prepare_cached(mut b: Bencher, conn: MutExternalPointer[Connection]) raises:
    """Cost of `Connection.prepare_cached` on a cache hit, with no binding or stepping."""

    def do() raises {imm conn}:
        var stmt = conn[].prepare_cached("SELECT id, name, value FROM t WHERE id = ?1")
        _ = stmt

    b.iter(do)


def bench_bind_positional_cached(mut b: Bencher, conn: MutExternalPointer[Connection]) raises:
    """`bench_bind_positional` with `prepare_cached` instead of `prepare`."""

    def do() raises {imm conn}:
        var stmt = conn[].prepare_cached("INSERT INTO t (id, name, value) VALUES (?1, ?2, ?3)")
        for _ in stmt.query((1, "row", 1.5)):
            pass

    b.iter(do)


def bench_bind_positional(mut b: Bencher, conn: MutExternalPointer[Connection]) raises:
    """Bind a heterogeneous `Tuple` to `?1`/`?2`/`?3` and step once."""

    def do() raises {imm conn}:
        var stmt = conn[].prepare(
            "INSERT INTO t (id, name, value) VALUES (?1, ?2, ?3)", PrepFlag.NONE
        )
        for _ in stmt.query((1, "row", 1.5)):
            pass

    b.iter(do)


def bench_bind_named(mut b: Bencher, conn: MutExternalPointer[Connection]) raises:
    """Bind a `Dict` of `:name` parameters and step once."""

    def do() raises {imm conn}:
        var stmt = conn[].prepare(
            "INSERT INTO t (id, name, value) VALUES (:id, :name, :value)", PrepFlag.NONE
        )
        for _ in stmt.query({":id": "1", ":name": "row", ":value": "1.5"}):
            pass

    b.iter(do)


def bench_reset_and_rebind(mut b: Bencher, conn: MutExternalPointer[Connection]) raises:
    """Prepare once, then reset+rebind+step 20 times: the amortized
    re-execution cost, next to the prepare cost measured by `bench_prepare`."""

    def do() raises {imm conn}:
        var stmt = conn[].prepare(
            "INSERT INTO t (id, name, value) VALUES (?1, ?2, ?3)", PrepFlag.NONE
        )
        for i in range(20):
            stmt.reset()
            for _ in stmt.query((i, "row", Float64(i))):
                pass

    b.iter(do)
