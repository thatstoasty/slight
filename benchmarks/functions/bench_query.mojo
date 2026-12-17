"""Benchmarks for row iteration and row-to-struct mapping.

Measures the cost of:
- Raw row scan        — `stmt.query()` iterating rows and reading columns by index.
- Closure mapping     — `stmt.query(transform)` mapping each row via an explicit function.
- Struct reflection   — `stmt.query[T]()` mapping each row via struct reflection.
- one_row             — single-row convenience path on `Connection`.

`run.mojo` opens one in-memory connection per module, creates the table(s)
these benchmarks use, and passes a pointer to it as the benchmark input. Only
the work inside each `do()` closure is timed; opening the connection and
creating the tables are not.
Here that is table `t` (id, name, value) with 200 rows. Each iteration
prepares its statement, so prepare cost is included in every timing; compare
against `bench_query_raw_rows` to see what each mapping strategy adds.

These functions have no `main`; `benchmarks/run.mojo` registers and runs them.
From the workspace root::

    pixi run benchmarks
"""

from slight.connection import Connection
from slight.flags import PrepFlag
from slight.row import Row
from slight.sqlite3.types import MutExternalPointer
from std.benchmark import Bencher


@fieldwise_init
struct QueryRow(Copyable, Defaultable, Writable):
    var id: Int
    var name: String
    var value: Float64

    def __init__(out self):
        self.id = 0
        self.name = ""
        self.value = 0.0


def _to_query_row(row: Row) raises -> QueryRow:
    return QueryRow(
        id=row.get[Int](0),
        name=row.get[String](1),
        value=row.get[Float64](2),
    )


# ===----------------------------------------------------------------------=== #
# Benchmark functions
# ===----------------------------------------------------------------------=== #


def bench_query_raw_rows(mut b: Bencher, conn: MutExternalPointer[Connection]) raises:
    """Iterate all 200 rows via `stmt.query()`, reading columns by index."""

    def do() raises {imm conn}:
        var stmt = conn[].prepare("SELECT id, name, value FROM t", PrepFlag.NONE)
        for row in stmt.query():
            _ = row.get[Int](0)
            _ = row.get[String](1)
            _ = row.get[Float64](2)

    b.iter(do)


def bench_query_mapped(mut b: Bencher, conn: MutExternalPointer[Connection]) raises:
    """Map all 200 rows into `QueryRow` via an explicit function (`query[transform]`)."""

    def do() raises {imm conn}:
        var stmt = conn[].prepare("SELECT id, name, value FROM t", PrepFlag.NONE)
        for _ in stmt.query(_to_query_row):
            pass

    b.iter(do)


def bench_query_typed_reflection(mut b: Bencher, conn: MutExternalPointer[Connection]) raises:
    """Map all 200 rows into `QueryRow` via struct reflection (`query[T]`)."""

    def do() raises {imm conn}:
        var stmt = conn[].prepare("SELECT id, name, value FROM t", PrepFlag.NONE)
        for _ in stmt.query[QueryRow]():
            pass

    b.iter(do)


def bench_one_row(mut b: Bencher, conn: MutExternalPointer[Connection]) raises:
    """Fetch one row by id via `Connection.one_row`."""

    def do() raises {imm conn}:
        _ = conn[].one_row("SELECT id, name, value FROM t WHERE id = 100", _to_query_row)

    b.iter(do)
