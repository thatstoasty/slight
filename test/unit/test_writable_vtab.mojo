"""Tests for writable virtual tables (`Connection.create_update_module`).

`Mem` is a small in-memory table with a `name` and a `score` column. It implements every
writable callback, so each test checks one of them through plain SQL.
"""

from harness import run_suite
from slight.connection import Connection
from slight.context import Context
from slight.sqlite3.types import MutExternalPointer
from slight.sqlite3.value import sqlite3_value
from slight.sqlite3.vtab import sqlite3_index_info
from std.ffi import c_int
from std.testing import TestSuite, assert_equal, assert_raises, assert_true

from slight.vtab import ConflictMode, UpdateArgs
from slight.vtab.vtab import VTabConnection, VTabConnectResult


@fieldwise_init
struct _Row(Copyable):
    var id: Int64
    var name: String
    var score: Int64


struct Mem(Movable):
    var rows: List[_Row]
    var next_id: Int64
    var snapshot: Optional[List[_Row]]
    var snapshot_next_id: Int64
    var protected: Bool

    def __init__(out self, protected: Bool):
        self.rows = []
        self.next_id = 1
        self.snapshot = None
        self.snapshot_next_id = 1
        self.protected = protected

    def find(self, rowid: Int64) raises -> Int:
        for i in range(len(self.rows)):
            if self.rows[i].id == rowid:
                return i
        raise Error(t"no row {rowid}")

    def find_name(self, name: String) -> Optional[Int]:
        for i in range(len(self.rows)):
            if self.rows[i].name == name:
                return i
        return None


struct MemCursor(Movable):
    var tab: MutExternalPointer[Mem]
    var i: Int

    def __init__(out self, tab: MutExternalPointer[Mem]):
        self.tab = tab
        self.i = 0


def _connect[
    origin: ImmOrigin, //
](
    db: VTabConnection,
    aux: MutExternalPointer[NoneType],
    module_name: String,
    database_name: String,
    table_name: String,
    args: Span[String, origin],
) raises -> VTabConnectResult[Mem]:
    var protected = False
    for arg in args:
        if arg == "protected":
            protected = True
        else:
            raise Error(t"unknown argument '{arg}'")
    return VTabConnectResult[Mem](schema="CREATE TABLE x(name TEXT, score INTEGER)", vtab=Mem(protected))


def _best_index(vtab: MutExternalPointer[Mem], info: MutExternalPointer[sqlite3_index_info]) raises -> Bool:
    return True


def _open(vtab: MutExternalPointer[Mem]) raises -> MemCursor:
    return MemCursor(vtab)


def _filter(
    cursor: MutExternalPointer[MemCursor],
    idx_num: c_int,
    idx_str: Optional[StringSpan[ImmUntrackedOrigin]],
    argv: MutExternalPointer[MutExternalPointer[sqlite3_value]],
    argc: c_int,
) raises:
    cursor[].i = 0


def _next(cursor: MutExternalPointer[MemCursor]) raises:
    cursor[].i += 1


def _eof(cursor: MutExternalPointer[MemCursor]) -> Bool:
    return cursor[].i >= len(cursor[].tab[].rows)


def _column(cursor: MutExternalPointer[MemCursor], mut ctx: Context, col: c_int) raises:
    if ctx.no_change():
        return  # The UPDATE doesn't change this column; xUpdate sees it as `no_change`.
    ref row = cursor[].tab[].rows[cursor[].i]
    if col == 0:
        ctx.result_text(row.name.copy())
    else:
        ctx.result_int64(row.score)


def _rowid(cursor: MutExternalPointer[MemCursor]) raises -> Int64:
    return cursor[].tab[].rows[cursor[].i].id


def _delete(vtab: MutExternalPointer[Mem], args: UpdateArgs) raises:
    assert_equal(len(args), 1)
    _ = vtab[].rows.pop(vtab[].find(args.int64(0)))


def _insert(vtab: MutExternalPointer[Mem], args: UpdateArgs) raises -> Int64:
    var name = args.get[String](2)
    if name == "":
        raise Error("name must not be empty")
    var existing = vtab[].find_name(name)
    if existing:
        var mode = args.on_conflict()
        if mode == ConflictMode.ignore:
            return vtab[].rows[existing.value()].id
        if mode != ConflictMode.replace:
            raise Error(t"duplicate name '{name}'")
        _ = vtab[].rows.pop(existing.value())
    var id = vtab[].next_id if args.is_null(1) else args.int64(1)
    vtab[].next_id = max(vtab[].next_id, id + 1)
    vtab[].rows.append(_Row(id, name, args.get[Int64](3)))
    return id


def _update(vtab: MutExternalPointer[Mem], args: UpdateArgs) raises:
    var i = vtab[].find(args.int64(0))
    if not args.no_change(3) and args.int64(3) < 0:
        raise Error("score must not be negative")
    vtab[].rows[i].id = args.int64(1)
    # An unchanged column arrives as NULL with `no_change` set: keep the stored value.
    if not args.no_change(2):
        vtab[].rows[i].name = String(args.get_ref(2).unsafe_as_string_span())
    if not args.no_change(3):
        vtab[].rows[i].score = args.int64(3)


def _destroy(vtab: MutExternalPointer[Mem]) raises:
    if vtab[].protected:
        raise Error("table is protected")


def _begin(vtab: MutExternalPointer[Mem]) raises:
    vtab[].snapshot = vtab[].rows.copy()
    vtab[].snapshot_next_id = vtab[].next_id


def _commit(vtab: MutExternalPointer[Mem]) raises:
    vtab[].snapshot = None


def _rollback(vtab: MutExternalPointer[Mem]) raises:
    if vtab[].snapshot:
        vtab[].rows = vtab[].snapshot.take()
        vtab[].next_id = vtab[].snapshot_next_id


def _db() raises -> Connection:
    var db = Connection.open_in_memory()
    db.create_update_module[
        _connect,
        _best_index,
        _open,
        _filter,
        _next,
        _eof,
        _column,
        _rowid,
        _delete,
        _insert,
        _update,
        destroy_fn=_destroy,
        begin_fn=_begin,
        commit_fn=_commit,
        rollback_fn=_rollback,
    ]("mem")
    db.execute_batch("CREATE VIRTUAL TABLE t USING mem")
    return db^


def _contents(mut db: Connection) raises -> String:
    var stmt = db.prepare("SELECT coalesce(group_concat(rowid || ':' || name || ':' || score, ' '), '') FROM t")
    return stmt.one_column[String]()


def test_insert() raises:
    var db = _db()
    db.execute_batch("INSERT INTO t (name, score) VALUES ('ann', 1), ('bob', 2)")
    assert_equal(db.last_insert_row_id(), 2)
    db.execute_batch("INSERT INTO t (rowid, name, score) VALUES (10, 'cat', 3)")
    assert_equal(db.last_insert_row_id(), 10)
    assert_equal(_contents(db), "1:ann:1 2:bob:2 10:cat:3")


def test_update_keeps_unchanged_columns() raises:
    var db = _db()
    db.execute_batch("INSERT INTO t (name, score) VALUES ('ann', 1), ('bob', 2)")
    db.execute_batch("UPDATE t SET score = score + 10 WHERE name = 'bob'")
    db.execute_batch("UPDATE t SET name = 'ANN' WHERE rowid = 1")
    assert_equal(_contents(db), "1:ANN:1 2:bob:12")


def test_update_rowid() raises:
    var db = _db()
    db.execute_batch("INSERT INTO t (name, score) VALUES ('ann', 1)")
    db.execute_batch("UPDATE t SET rowid = 7")
    assert_equal(_contents(db), "7:ann:1")


def test_delete() raises:
    var db = _db()
    db.execute_batch("INSERT INTO t (name, score) VALUES ('ann', 1), ('bob', 2), ('cat', 3)")
    db.execute_batch("DELETE FROM t WHERE score < 3")
    assert_equal(_contents(db), "3:cat:3")


def test_on_conflict() raises:
    var db = _db()
    db.execute_batch("INSERT INTO t (name, score) VALUES ('ann', 1)")
    with assert_raises(contains="duplicate name 'ann'"):
        db.execute_batch("INSERT INTO t (name, score) VALUES ('ann', 2)")
    db.execute_batch("INSERT OR IGNORE INTO t (name, score) VALUES ('ann', 3)")
    assert_equal(_contents(db), "1:ann:1")
    db.execute_batch("INSERT OR REPLACE INTO t (name, score) VALUES ('ann', 4)")
    assert_equal(_contents(db), "2:ann:4")


def test_callback_error_message() raises:
    var db = _db()
    with assert_raises(contains="name must not be empty"):
        db.execute_batch("INSERT INTO t (name, score) VALUES ('', 1)")
    db.execute_batch("INSERT INTO t (name, score) VALUES ('ann', 1)")
    with assert_raises(contains="score must not be negative"):
        db.execute_batch("UPDATE t SET score = -1")
    assert_equal(_contents(db), "1:ann:1")


def test_create_error_message() raises:
    var db = _db()
    with assert_raises(contains="unknown argument 'bogus'"):
        db.execute_batch("CREATE VIRTUAL TABLE u USING mem(bogus)")


def test_rollback_restores_rows() raises:
    var db = _db()
    db.execute_batch("INSERT INTO t (name, score) VALUES ('ann', 1)")
    db.execute_batch("BEGIN; INSERT INTO t (name, score) VALUES ('bob', 2); DELETE FROM t WHERE name = 'ann';")
    assert_equal(_contents(db), "2:bob:2")
    db.execute_batch("ROLLBACK")
    assert_equal(_contents(db), "1:ann:1")
    db.execute_batch("BEGIN; INSERT INTO t (name, score) VALUES ('bob', 2); COMMIT;")
    assert_equal(_contents(db), "1:ann:1 2:bob:2")


def test_destroy() raises:
    var db = _db()
    db.execute_batch("CREATE VIRTUAL TABLE p USING mem(protected)")
    db.execute_batch("INSERT INTO p (name, score) VALUES ('ann', 1)")
    # SQLite doesn't report xDestroy's message, only that the DROP failed; the table survives.
    with assert_raises():
        db.execute_batch("DROP TABLE p")
    var stmt = db.prepare("SELECT name FROM p")
    assert_equal(stmt.one_column[String](), "ann")
    db.execute_batch("DROP TABLE t")
    with assert_raises(contains="no such table"):
        _ = db.prepare("SELECT * FROM t")


# A WITHOUT ROWID table keyed by `name`: xUpdate's first two arguments are names, not rowids.
def _kv_connect[
    origin: ImmOrigin, //
](
    db: VTabConnection,
    aux: MutExternalPointer[NoneType],
    module_name: String,
    database_name: String,
    table_name: String,
    args: Span[String, origin],
) raises -> VTabConnectResult[Mem]:
    return VTabConnectResult[Mem](
        schema="CREATE TABLE x(name TEXT PRIMARY KEY NOT NULL, score INTEGER) WITHOUT ROWID", vtab=Mem(False)
    )


def _kv_delete(vtab: MutExternalPointer[Mem], args: UpdateArgs) raises:
    _ = vtab[].rows.pop(vtab[].find_name(args.get[String](0)).value())


def _kv_insert(vtab: MutExternalPointer[Mem], args: UpdateArgs) raises -> Int64:
    assert_true(args.is_null(1))  # No rowid: the key is only in its column.
    vtab[].rows.append(_Row(0, args.get[String](2), args.get[Int64](3)))
    return 0  # Ignored for WITHOUT ROWID tables.


def _kv_update(vtab: MutExternalPointer[Mem], args: UpdateArgs) raises:
    var i = vtab[].find_name(args.get[String](0)).value()
    if not args.no_change(1):  # The key is flagged unchanged, like a column, when the UPDATE keeps it.
        vtab[].rows[i].name = args.get[String](1)
    if not args.no_change(3):
        vtab[].rows[i].score = args.get[Int64](3)


def test_without_rowid() raises:
    var db = Connection.open_in_memory()
    db.create_update_module[
        _kv_connect, _best_index, _open, _filter, _next, _eof, _column, _rowid, _kv_delete, _kv_insert, _kv_update
    ]("kv")
    db.execute_batch("CREATE VIRTUAL TABLE kv_t USING kv")
    db.execute_batch("INSERT INTO kv_t VALUES ('ann', 1), ('bob', 2), ('cat', 3)")
    db.execute_batch("UPDATE kv_t SET score = 20 WHERE name = 'bob'")
    db.execute_batch("UPDATE kv_t SET name = 'ANN' WHERE name = 'ann'")
    db.execute_batch("DELETE FROM kv_t WHERE name = 'cat'")
    var stmt = db.prepare("SELECT group_concat(name || ':' || score, ' ') FROM kv_t")
    assert_equal(stmt.one_column[String](), "ANN:1 bob:20")


def test_writable_module_is_not_eponymous() raises:
    var db = _db()
    with assert_raises(contains="no such table: mem"):
        _ = db.prepare("SELECT * FROM mem")


def _reject_rows(tab: MutExternalPointer[Mem]) raises:
    if len(tab[].rows) > 0:
        raise Error("sync_fn ran")


def test_sync_fn_runs_without_begin_fn() raises:
    # SQLite only calls xSync for a write if xBegin is set too, so xBegin can't be left NULL.
    var db = Connection.open_in_memory()
    db.create_update_module[
        _connect,
        _best_index,
        _open,
        _filter,
        _next,
        _eof,
        _column,
        _rowid,
        _delete,
        _insert,
        _update,
        sync_fn=_reject_rows,
    ]("mem")
    db.execute_batch("CREATE VIRTUAL TABLE t USING mem")
    with assert_raises(contains="sync_fn ran"):
        db.execute_batch("INSERT INTO t(name, score) VALUES ('a', 1)")


def test_table_cannot_be_renamed() raises:
    var db = _db()
    with assert_raises(contains="readonly"):
        db.execute_batch("ALTER TABLE t RENAME TO t2")


def main() raises:
    run_suite(TestSuite.discover_tests[__functions_in_module()]())
