"""Benchmarks for the prepare/bind/step cycle on `Statement`.

Measures the cost of:
- Prepare           — connect + create table + compiling a SQL statement, no execution.
- Positional bind    — connect + create table + prepare + binding a `Tuple` (?1, ?2, ?3) + step.
- Named bind         — connect + create table + prepare + binding a `Dict` (:name) + step.
- Reset + rebind     — prepare once, then reset+rebind+step 20 times in a row,
  using stable-key replacement writes to keep the table bounded.

The harness supplies a connection created outside the timed closure. Each
iteration prepares its own statement; write cases use a stable primary key
and `INSERT OR REPLACE` so repeated samples do not grow the table. Preparation,
binding, and stepping are timed; connection and schema setup are not.

Run from the workspace root::

    pixi run mojo -D ASSERT=all -I . benchmarks/functions/bench_statement.mojo
"""

from std.benchmark import Bencher
from slight.connection import Connection
from slight.flags import PrepFlag

# ===----------------------------------------------------------------------=== #
# Benchmark functions
# ===----------------------------------------------------------------------=== #


def bench_prepare(mut b: Bencher, mut conn: Connection) raises:
    """Cost of `Connection.prepare`, with no binding or stepping."""

    @always_inline
    def do() raises {mut conn}:
        var stmt = conn.prepare("SELECT id, name, value FROM t WHERE id = ?1", PrepFlag.NONE)
        _ = stmt

    b.iter(do)


def bench_bind_positional(mut b: Bencher, mut conn: Connection) raises:
    """Bind a heterogeneous `Tuple` to `?1`/`?2`/`?3` and step once."""

    @always_inline
    def do() raises {mut conn}:
        var stmt = conn.prepare(
            "INSERT OR REPLACE INTO t (id, name, value) VALUES (?1, ?2, ?3)", PrepFlag.NONE
        )
        for _ in stmt.query((1, "row", 1.5)):
            pass

    b.iter(do)


def bench_bind_named(mut b: Bencher, mut conn: Connection) raises:
    """Bind a `Dict` of `:name` parameters and step once."""

    @always_inline
    def do() raises {mut conn}:
        var stmt = conn.prepare(
            "INSERT OR REPLACE INTO t (id, name, value) VALUES (:id, :name, :value)", PrepFlag.NONE
        )
        for _ in stmt.query({":id": "1", ":name": "row", ":value": "1.5"}):
            pass

    b.iter(do)


def bench_reset_and_rebind(mut b: Bencher, mut conn: Connection) raises:
    """Prepare once, then reset+rebind+step 20 times -- the amortized
    re-execution cost, separate from the one-time prepare cost measured by
    `bench_prepare`."""

    @always_inline
    def do() raises {mut conn}:
        var stmt = conn.prepare(
            "INSERT OR REPLACE INTO t (id, name, value) VALUES (?1, ?2, ?3)", PrepFlag.NONE
        )
        for i in range(20):
            stmt.reset()
            for _ in stmt.query((i, "row", Float64(i))):
                pass

    b.iter(do)
