"""Benchmarks for the csvtab virtual table module.

Measures the cost of:
- Full table scan   — stream every row from a 1 000-row CSV file.
- COUNT(*) query    — same scan aggregated through SQLite.
- connect overhead  — connection setup + virtual-table creation per iteration.

Run from the workspace root::

    pixi run mojo -D ASSERT=all -I . benchmarks/bench_csvtab.mojo
"""

from std import pathlib
from std.benchmark import Bench, BenchConfig, Bencher, BenchId, BenchMetric, ThroughputMeasure
from slight.connection import Connection
from slight.flags import PrepFlag
from slight.vtab.csvtab import load_module


@fieldwise_init
struct CSVTabBenchContext[origin: ImmOrigin]:
    var csv_path: String
    var file_bytes: Int
    var connection: Pointer[Connection, Self.origin]


# ===----------------------------------------------------------------------=== #
# Benchmark functions
# ===----------------------------------------------------------------------=== #


def bench_csvtab_full_scan[origin: ImmOrigin](mut b: Bencher, mut context: CSVTabBenchContext[origin]) raises:
    """Full table scan: iterate every row from the CSV virtual table.

    The harness creates one in-memory connection and CSV virtual table before
timing. Each iteration prepares the query and scans the same external CSV
file; connection and virtual-table creation are excluded.
    """
    @always_inline
    def do() raises {mut context}:
        var stmt = context.connection[].prepare("SELECT id, name, value, category FROM t", PrepFlag.NONE)
        for _ in stmt.query():
            pass

    b.iter[do]()


def bench_csvtab_count[origin: ImmOrigin](mut b: Bencher, mut context: CSVTabBenchContext[origin]) raises:
    """COUNT(*) query: full scan aggregated through SQLite.

    The harness reuses the pre-created connection and virtual table. Each
    iteration prepares and executes COUNT(*) against the same CSV file.
    """

    @always_inline
    def do() raises {mut context}:
        var stmt = context.connection[].prepare("SELECT COUNT(*) FROM t", PrepFlag.NONE)
        for _ in stmt.query():
            pass

    b.iter[do]()


def bench_csvtab_filter[origin: ImmOrigin](mut b: Bencher, mut context: CSVTabBenchContext[origin]) raises:
    """Filtered scan: WHERE clause that passes roughly half the rows.

    The harness reuses the pre-created connection and virtual table. Each
    iteration prepares and executes the filtered scan against the same CSV.
    """

    @always_inline
    def do() raises {mut context}:
        var stmt = context.connection[].prepare(
            "SELECT id, name FROM t WHERE CAST(value AS INTEGER) > 498", PrepFlag.NONE
        )
        for _ in stmt.query():
            pass

    b.iter[do]()


def bench_csvtab_create_and_drop[origin: ImmOrigin](mut b: Bencher, mut context: CSVTabBenchContext[origin]) raises:
    """CREATE VIRTUAL TABLE and drop it."""

    @always_inline
    @always_inline
    def do() raises {mut context}:
        context.connection[].execute_batch(
            t"""CREATE VIRTUAL TABLE t2 USING csv(filename='{context.csv_path}', header=yes);
            DROP TABLE IF EXISTS t2;"""
        )

    b.iter[do]()
