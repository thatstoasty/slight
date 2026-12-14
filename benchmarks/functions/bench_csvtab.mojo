"""Benchmarks for the csvtab virtual table module.

Measures the cost of:
- Full table scan   — stream every row of the 1 000-row CSV file.
- COUNT(*) query    — the same scan, aggregated through SQLite.
- Filtered scan     — a WHERE clause that passes roughly half the rows.
- Create and drop   — `CREATE VIRTUAL TABLE` on the CSV file, then `DROP TABLE`.

`run.mojo` opens one connection, loads the csvtab module and creates the
virtual table `t` over `benchmarks/data/bench.csv`, then passes it to every
benchmark in a `CSVTabBenchContext`. Only the query, or the create and drop,
is timed; connection and module setup are not.

These functions have no `main`; `benchmarks/run.mojo` registers and runs them.
From the workspace root::

    pixi run benchmarks
"""

from slight.connection import Connection
from slight.ffi.types import MutExternalPointer
from slight.flags import PrepFlag
from slight.vtab.csvtab import load_module
from std import pathlib
from std.benchmark import Bench, BenchConfig, Bencher, BenchId, BenchMetric, ThroughputMeasure


@fieldwise_init
struct CSVTabBenchContext(Copyable):
    var csv_path: String
    var file_bytes: Int
    var connection: MutExternalPointer[Connection]


# ===----------------------------------------------------------------------=== #
# Benchmark functions
# ===----------------------------------------------------------------------=== #


def bench_csvtab_full_scan(mut b: Bencher, context: CSVTabBenchContext) raises:
    """Full table scan: prepare a query over every column and iterate every row of `t`."""
    def do() raises {imm context}:
        var stmt = context.connection[].prepare("SELECT id, name, value, category FROM t", PrepFlag.NONE)
        for _ in stmt.query():
            pass

    b.iter(do)


def bench_csvtab_count(mut b: Bencher, context: CSVTabBenchContext) raises:
    """COUNT(*) query: a full scan of `t`, aggregated through SQLite."""

    def do() raises {imm context}:
        var stmt = context.connection[].prepare("SELECT COUNT(*) FROM t", PrepFlag.NONE)
        for _ in stmt.query():
            pass

    b.iter(do)


def bench_csvtab_filter(mut b: Bencher, context: CSVTabBenchContext) raises:
    """Filtered scan: a WHERE clause on `t` that passes roughly half the rows."""

    def do() raises {imm context}:
        var stmt = context.connection[].prepare(
            "SELECT id, name FROM t WHERE CAST(value AS INTEGER) > 498", PrepFlag.NONE
        )
        for _ in stmt.query():
            pass

    b.iter(do)


def bench_csvtab_create_and_drop(mut b: Bencher, context: CSVTabBenchContext) raises:
    """`CREATE VIRTUAL TABLE` over the CSV file, then drop it: the per-table setup cost."""

    @always_inline
    def do() raises {imm context}:
        context.connection[].execute_batch(
            t"""CREATE VIRTUAL TABLE t2 USING csv(filename='{context.csv_path}', header=yes);
            DROP TABLE IF EXISTS t2;"""
        )

    b.iter(do)
