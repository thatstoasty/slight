"""Benchmarks for row iteration and row-to-struct mapping.

Measures the cost of:
- Raw row scan        — `stmt.query()` iterating rows and reading columns by index.
- Closure mapping      — `stmt.query[transform]()` mapping each row via an explicit closure.
- Struct reflection     — `stmt.query[T]()` mapping each row via struct reflection.
- one_row              — single-row convenience path on `Connection`.

The harness creates and populates a fixed 200-row table before timing. Each
iteration prepares a fresh statement against that unchanged table. Thus the
measurements include statement preparation and row traversal/mapping, but
exclude connection, schema, and data setup. The one-row case uses the same
fixed dataset.

Run from the workspace root::

    pixi run mojo -D ASSERT=all -I . benchmarks/functions/bench_query.mojo
"""

from std.benchmark import Bencher
from slight.connection import Connection
from slight.flags import PrepFlag
from slight.row import Row

comptime ROW_COUNT = 200


@fieldwise_init
struct QueryRow(Copyable, Defaultable, Writable):
    var id: Int
    var name: String
    var value: Float64

    def __init__(out self):
        self.id = 0
        self.name = ""
        self.value = 0.0

def _build_insert_sql[count: Int]() -> String:
    var sql = ""
    comptime for i in range(count):
        sql.write(t"INSERT INTO t (id, name, value) VALUES ({i}, 'row', {i});")
    return sql^

def _make_populated_connection() raises -> Connection:
    var conn = Connection.open_in_memory()
    conn.execute_batch("CREATE TABLE t (id INTEGER, name TEXT, value REAL)")
    comptime sql = _build_insert_sql[ROW_COUNT]()
    conn.execute_batch(sql)
    return conn^


def _to_query_row(row: Row) raises -> QueryRow:
    return QueryRow(
        id=row.get[Int](0),
        name=row.get[String](1),
        value=row.get[Float64](2),
    )

# ===----------------------------------------------------------------------=== #
# Benchmark functions
# ===----------------------------------------------------------------------=== #


def bench_query_raw_rows(mut b: Bencher, mut conn: Connection) raises:
    """Iterate the harness's pre-populated 200-row table via `stmt.query()`,
    reading columns by index. Statement preparation and row traversal are timed;
    connection, schema, and data setup are excluded."""

    @always_inline
    def do() raises {mut conn}:
        var stmt = conn.prepare("SELECT id, name, value FROM t", PrepFlag.NONE)
        for row in stmt.query():
            _ = row.get[Int](0)
            _ = row.get[String](1)
            _ = row.get[Float64](2)

    b.iter(do)


def bench_query_mapped(mut b: Bencher, mut conn: Connection) raises:
    """Map the harness's pre-populated 200-row table into `QueryRow` via an
    explicit closure. Statement preparation and mapping are timed; connection,
    schema, and data setup are excluded."""

    @always_inline
    def do() raises {mut conn}:
        var stmt = conn.prepare("SELECT id, name, value FROM t", PrepFlag.NONE)
        for _ in stmt.query[_to_query_row]():
            pass

    b.iter(do)


def bench_query_typed_reflection(mut b: Bencher, mut conn: Connection) raises:
    """Map the harness's pre-populated 200-row table into `QueryRow` via struct
    reflection (`query[T]`). Statement preparation and mapping are timed;
    connection, schema, and data setup are excluded."""

    @always_inline
    def do() raises {mut conn}:
        var stmt = conn.prepare("SELECT id, name, value FROM t", PrepFlag.NONE)
        for _ in stmt.query[QueryRow]():
            pass

    b.iter(do)


def bench_one_row(mut b: Bencher, mut conn: Connection) raises:
    """Fetch one row from the harness's pre-populated 200-row table via
    `Connection.one_row`. Query preparation and retrieval are timed; connection,
    schema, and data setup are excluded."""

    @always_inline
    def do() raises {mut conn}:
        _ = conn.one_row[_to_query_row]("SELECT id, name, value FROM t WHERE id = 100")

    b.iter(do)
