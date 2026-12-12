"""Benchmarks for `Connection.execute` / `execute_batch` and connection setup.

Measures the cost of:
- Connecting     — bare in-memory connection open, no table.
- Single write    — one stable-key `INSERT OR REPLACE` on a reused connection.
- Batch write    — 100 stable-key `INSERT OR REPLACE` statements on a reused connection.

Connection creation is measured independently. The write benchmarks reuse a
prepared database connection supplied by the harness; their table uses a
stable integer primary key and `INSERT OR REPLACE`, preventing row-count and
B-tree growth across iterations. These measurements therefore represent
replace-on-conflict writes, not fresh-row insertion. Setup is outside the
timed closure.

Run from the workspace root::

    pixi run mojo -D ASSERT=all -I . benchmarks/functions/bench_execute.mojo
"""

from std.benchmark import Bencher
from slight.connection import Connection

# ===----------------------------------------------------------------------=== #
# Benchmark functions
# ===----------------------------------------------------------------------=== #


def bench_connect_overhead(mut b: Bencher) raises:
    """Bare connection open, used as a baseline to subtract from the other
    benchmarks in this module."""

    @always_inline
    def do() raises:
        var conn = Connection.open_in_memory()
        conn^.close()

    b.iter(do)


def bench_execute_single_insert(mut b: Bencher, mut conn: Connection) raises:
    """One stable-key `INSERT OR REPLACE`."""

    @always_inline
    def do() raises {mut conn}:
        _ = conn.execute(
            "INSERT OR REPLACE INTO t (id, name, value) VALUES (?1, ?2, ?3)",
            (1, "row", 1.5),
        )

    b.iter(do)

def _build_insert_sql[count: Int]() -> String:
    var sql = ""
    comptime for i in range(count):
        sql.write(t"INSERT OR REPLACE INTO t (id, name, value) VALUES ({i}, 'row', {i});")
    return sql^

def bench_execute_batch(mut b: Bencher, mut conn: Connection) raises:
    """`execute_batch` with 100 stable-key `INSERT OR REPLACE` statements."""
    comptime sql = _build_insert_sql[100]()

    @always_inline
    def do() raises {mut conn}:
        conn.execute_batch(sql)

    b.iter(do)
