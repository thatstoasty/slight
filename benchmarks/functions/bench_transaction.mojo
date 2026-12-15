"""Benchmarks for transactions and savepoints.

Measures the cost of:
- Commit       — 50 inserts wrapped in a transaction, committed.
- Rollback     — 50 inserts wrapped in a transaction, rolled back.
- Savepoint    — a savepoint nested in a transaction around a single insert, both committed.

`run.mojo` opens one in-memory connection per module, creates the table(s)
these benchmarks use, and passes a pointer to it as the benchmark input. Only
the work inside each `do()` closure is timed; opening the connection and
creating the tables are not.
Here that is table `t` (id); committed inserts accumulate in it across
iterations. Compare `bench_transaction_commit` with `bench_execute_batch` (50 vs
100 statements) to see the overhead of explicit transaction control against a
single `execute_batch` call.

These functions have no `main`; `benchmarks/run.mojo` registers and runs them.
From the workspace root::

    pixi run benchmarks
"""

from slight.connection import Connection
from slight.sqlite3.types import MutExternalPointer
from std.benchmark import Bencher


comptime INSERT_COUNT = 50

# ===----------------------------------------------------------------------=== #
# Benchmark functions
# ===----------------------------------------------------------------------=== #


def bench_transaction_commit(mut b: Bencher, conn: MutExternalPointer[Connection]) raises:
    """50 inserts wrapped in a transaction, committed at the end."""

    def do() raises {imm conn}:
        with conn[].transaction() as tx:
            for i in range(INSERT_COUNT):
                _ = tx.execute("INSERT INTO t (id) VALUES (?1)", (i,))
            tx.commit()

    b.iter(do)


def bench_transaction_rollback(mut b: Bencher, conn: MutExternalPointer[Connection]) raises:
    """50 inserts wrapped in a transaction, rolled back at the end (the
    default behavior on scope exit without an explicit commit)."""

    def do() raises {imm conn}:
        with conn[].transaction() as tx:
            for i in range(INSERT_COUNT):
                _ = tx.execute("INSERT INTO t (id) VALUES (?1)", (i,))
            # No commit -- implicit rollback on scope exit.

    b.iter(do)


def bench_savepoint_nested(mut b: Bencher, conn: MutExternalPointer[Connection]) raises:
    """A single savepoint nested inside a transaction, with both committed."""

    def do() raises {imm conn}:
        with conn[].transaction() as tx:
            with tx.savepoint() as sp:
                _ = sp.execute("INSERT INTO t (id) VALUES (?1)", (1,))
                sp.commit()
            tx.commit()

    b.iter(do)
