"""Tests for the pre-update hook."""

from slight.connection import Connection
from slight.ffi.types import MutExternalPointer
from slight.hooks import PreupdateCase, UpdateOperation
from std.ffi import _get_global
from std.memory.alloc import unsafe_alloc
from std.testing import TestSuite, assert_equal, assert_false, assert_true

from slight.ffi import sqlite3


# ===----------------------------------------------------------------------=== #
# Global observation state
#
# Hook callbacks carry no captured state, so they record what they see in a
# process-global struct (same mechanism as `test_hooks.mojo`).
# ===----------------------------------------------------------------------=== #
struct _Event(Copyable):
    var op: UpdateOperation
    var db: String
    var table: String
    var column_count: Int
    var depth: Int
    var old_rowid: Optional[Int64]
    var new_rowid: Optional[Int64]
    var blob_write_column: Optional[Int]
    var old_values: List[String]
    """Each old column value, or `"<error>"` if reading it raised."""
    var new_values: List[String]
    """Each new column value, or `"<error>"` if reading it raised."""
    var out_of_range_raised: Bool

    def __init__(out self, op: UpdateOperation, db: String, table: String, change: PreupdateCase):
        self.op = op
        self.db = db
        self.table = table
        self.column_count = change.column_count()
        self.depth = change.depth()
        self.old_rowid = change.old_rowid()
        self.new_rowid = change.new_rowid()
        self.blob_write_column = change.blob_write_column()
        self.old_values = List[String]()
        self.new_values = List[String]()
        for i in range(self.column_count):
            try:
                self.old_values.append(String(change.old_value(i)))
            except:
                self.old_values.append("<error>")
            try:
                self.new_values.append(String(change.new_value(i)))
            except:
                self.new_values.append("<error>")
        self.out_of_range_raised = False
        try:
            _ = change.new_value(self.column_count)
        except:
            self.out_of_range_raised = True


struct _State:
    var events: List[_Event]
    var other_calls: Int

    def __init__(out self):
        self.events = List[_Event]()
        self.other_calls = 0


def _init_state() -> Optional[MutExternalPointer[NoneType]]:
    var ptr = unsafe_alloc[_State](1)
    ptr.unsafe_write(_State())
    return ptr.unsafe_bitcast[NoneType]()


def _destroy_state(state: Optional[MutExternalPointer[NoneType]]):
    if state:
        state.value().unsafe_bitcast[_State]().unsafe_free()


def _state() -> MutExternalPointer[_State]:
    return _get_global["test_preupdate_hook_state", _init_state, _destroy_state]().value().unsafe_bitcast[_State]()


def _reset():
    _state()[].events.clear()
    _state()[].other_calls = 0


def _record(op: UpdateOperation, db: String, table: String, change: PreupdateCase) -> NoneType:
    _state()[].events.append(_Event(op, db, table, change))
    return None


def _count_only(op: UpdateOperation, db: String, table: String, change: PreupdateCase) -> NoneType:
    _state()[].other_calls += 1
    return None


# ===----------------------------------------------------------------------=== #
# Tests
# ===----------------------------------------------------------------------=== #


def test_preupdate_functions_available() raises:
    for name in [
        "sqlite3_preupdate_hook",
        "sqlite3_preupdate_old",
        "sqlite3_preupdate_new",
        "sqlite3_preupdate_count",
        "sqlite3_preupdate_depth",
        "sqlite3_preupdate_blobwrite",
    ]:
        assert_true(sqlite3.sqlite3_has_function(name), name)


def test_insert_update_delete() raises:
    _reset()
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE t(id INTEGER PRIMARY KEY, name TEXT, score REAL)")
    db.register_preupdate_hook(_record)

    _ = db.execute("INSERT INTO t VALUES (1, 'alice', 1.5)")
    _ = db.execute("UPDATE t SET name = 'bob' WHERE id = 1")
    _ = db.execute("DELETE FROM t WHERE id = 1")

    ref events = _state()[].events
    assert_equal(len(events), 3)

    ref ins = events[0]
    assert_true(ins.op == UpdateOperation.insert)
    assert_equal(ins.db, "main")
    assert_equal(ins.table, "t")
    assert_equal(ins.column_count, 3)
    assert_equal(ins.depth, 0)
    assert_false(Bool(ins.old_rowid))
    assert_equal(ins.new_rowid.value(), 1)
    assert_equal(ins.old_values, ["<error>", "<error>", "<error>"])
    assert_equal(ins.new_values, ["1", "alice", "1.5"])
    assert_true(ins.out_of_range_raised)

    ref upd = events[1]
    assert_true(upd.op == UpdateOperation.update)
    assert_equal(upd.old_rowid.value(), 1)
    assert_equal(upd.new_rowid.value(), 1)
    assert_equal(upd.old_values, ["1", "alice", "1.5"])
    assert_equal(upd.new_values, ["1", "bob", "1.5"])

    ref dele = events[2]
    assert_true(dele.op == UpdateOperation.delete)
    assert_equal(dele.old_rowid.value(), 1)
    assert_false(Bool(dele.new_rowid))
    assert_equal(dele.old_values, ["1", "bob", "1.5"])
    assert_equal(dele.new_values, ["<error>", "<error>", "<error>"])
    assert_false(Bool(dele.blob_write_column))


def test_update_changing_rowid() raises:
    _reset()
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE t(id INTEGER PRIMARY KEY, name TEXT); INSERT INTO t VALUES (1, 'a');")
    db.register_preupdate_hook(_record)

    _ = db.execute("UPDATE t SET id = 7 WHERE id = 1")
    ref events = _state()[].events
    assert_equal(len(events), 1)
    assert_true(events[0].op == UpdateOperation.update)
    assert_equal(events[0].old_rowid.value(), 1)
    assert_equal(events[0].new_rowid.value(), 7)


def test_without_rowid_table() raises:
    _reset()
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE kv(k TEXT PRIMARY KEY, v INTEGER) WITHOUT ROWID")
    db.register_preupdate_hook(_record)

    _ = db.execute("INSERT INTO kv VALUES ('x', 10)")
    _ = db.execute("UPDATE kv SET v = 11 WHERE k = 'x'")

    ref events = _state()[].events
    assert_equal(len(events), 2)
    assert_equal(events[0].table, "kv")
    assert_equal(events[0].new_values, ["x", "10"])
    assert_equal(events[1].old_values, ["x", "10"])
    assert_equal(events[1].new_values, ["x", "11"])


def test_trigger_depth() raises:
    _reset()
    var db = Connection.open_in_memory()
    db.execute_batch(
        """
        CREATE TABLE t(id INTEGER PRIMARY KEY, name TEXT);
        CREATE TABLE log(msg TEXT);
        CREATE TRIGGER t_ins AFTER INSERT ON t BEGIN INSERT INTO log VALUES (new.name); END;
        """
    )
    db.register_preupdate_hook(_record)

    _ = db.execute("INSERT INTO t VALUES (1, 'hello')")
    ref events = _state()[].events
    assert_equal(len(events), 2)
    assert_equal(events[0].table, "t")
    assert_equal(events[0].depth, 0)
    assert_equal(events[1].table, "log")
    assert_equal(events[1].depth, 1)
    assert_equal(events[1].new_values, ["hello"])


def test_blob_write_column() raises:
    _reset()
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE b(id INTEGER PRIMARY KEY, data BLOB); INSERT INTO b VALUES (1, zeroblob(4));")
    db.register_preupdate_hook(_record)

    var blob = db.blob_open("b", "data", 1)
    var bytes: List[Byte] = [1, 2]
    try:
        blob.write(Span(bytes))
    finally:
        blob^.close()

    ref events = _state()[].events
    assert_equal(len(events), 1)
    # SQLite reports an incremental BLOB write as a delete: the new row is not available yet.
    assert_true(events[0].op == UpdateOperation.delete)
    assert_equal(events[0].blob_write_column.value(), 1)
    assert_equal(events[0].old_values[0], "1")


def test_replace_and_clear() raises:
    _reset()
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE t(x INTEGER)")

    db.register_preupdate_hook(_record)
    _ = db.execute("INSERT INTO t VALUES (1)")
    assert_equal(len(_state()[].events), 1)

    # Registering a new hook replaces the old one.
    db.register_preupdate_hook(_count_only)
    _ = db.execute("INSERT INTO t VALUES (2)")
    assert_equal(len(_state()[].events), 1)
    assert_equal(_state()[].other_calls, 1)

    db.clear_preupdate_hook()
    _ = db.execute("INSERT INTO t VALUES (3)")
    assert_equal(len(_state()[].events), 1)
    assert_equal(_state()[].other_calls, 1)


def test_attached_database_name() raises:
    _reset()
    var db = Connection.open_in_memory()
    db.execute_batch("ATTACH DATABASE ':memory:' AS aux; CREATE TABLE aux.t(x INTEGER);")
    db.register_preupdate_hook(_record)

    _ = db.execute("INSERT INTO aux.t VALUES (1)")
    ref events = _state()[].events
    assert_equal(len(events), 1)
    assert_equal(events[0].db, "aux")
    assert_equal(events[0].table, "t")


def main() raises:
    TestSuite.discover_tests[__functions_in_module()]().run()
