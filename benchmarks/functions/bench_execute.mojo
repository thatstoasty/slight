"""Benchmarks for `Connection.execute` / `execute_batch` and connection setup.

Measures the cost of:
- Connecting     — opening and closing a bare in-memory connection.
- Single insert  — one `INSERT` through `execute`.
- Batch insert   — `execute_batch` with 100 `INSERT` statements.

`run.mojo` opens one in-memory connection per module, creates the table(s)
these benchmarks use, and passes a pointer to it as the benchmark input. Only
the work inside each `do()` closure is timed; opening the connection and
creating the tables are not.
The inserts accumulate in the shared table `t` (id, name, value) across
iterations. `bench_connect_overhead` opens its own connection on each iteration,
since opening one is what it measures.

These functions have no `main`; `benchmarks/run.mojo` registers and runs them.
From the workspace root::

    pixi run benchmarks
"""

from slight.connection import Connection
from slight.sqlite3.types import MutExternalPointer
from std.benchmark import Bencher


# ===----------------------------------------------------------------------=== #
# Benchmark functions
# ===----------------------------------------------------------------------=== #


def bench_connect_overhead(mut b: Bencher) raises:
    """Open and close a bare in-memory connection, with no table."""

    def do() raises:
        var conn = Connection.open_in_memory()
        _ = conn^.close()

    b.iter(do)


def bench_execute_single_insert(mut b: Bencher, conn: MutExternalPointer[Connection]) raises:
    """One `INSERT` with three bound parameters through `execute`."""

    def do() raises {imm conn}:
        _ = conn[].execute(
            "INSERT INTO t (id, name, value) VALUES (?1, ?2, ?3)",
            (1, "row", 1.5),
        )

    b.iter(do)

def _build_insert_sql[count: Int]() -> String:
    var sql = ""
    comptime for i in range(count):
        sql.write(t"INSERT INTO t (id, name, value) VALUES ({i}, 'row', {i});")
    return sql^

def bench_execute_batch(mut b: Bencher, conn: MutExternalPointer[Connection]) raises:
    """`execute_batch` with 100 `INSERT` statements, built at compile time."""
    comptime sql = _build_insert_sql[100]()

    def do() raises {imm conn}:
        conn[].execute_batch(sql)

    b.iter(do)
