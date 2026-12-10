"""Tests for the session extension."""

from std.ffi import _get_global
from std.memory.alloc import unsafe_alloc
from slight.api import sqlite_ffi
from slight.c.types import MutExternalPointer
from slight.connection import Connection
from slight.error import SlightError, SqliteError
from slight.hooks import PreupdateCase, UpdateOperation
from slight.result import SqliteResult
from slight.session import (
    ApplyFlags,
    ChangeGroup,
    ChangeSet,
    ChangeSetChange,
    ChangeSetItem,
    ConflictAction,
    ConflictType,
)
from slight.types.value import Value
from slight.types.value_ref import ValueRef
from std.testing import TestSuite, assert_equal, assert_false, assert_raises, assert_true


# ===----------------------------------------------------------------------=== #
# Helpers
# ===----------------------------------------------------------------------=== #


comptime SCHEMA = "CREATE TABLE t(id INTEGER PRIMARY KEY, name TEXT, score INTEGER)"


def _db() raises -> Connection:
    var db = Connection.open_in_memory()
    db.execute_batch(SCHEMA)
    return db^


def _str[T: Writable & Copyable](value: Optional[T]) -> String:
    if not value:
        return "-"
    return String(value.value())


def _rows(mut db: Connection) raises -> String:
    """Returns every row of `t` as `id:name:score` lines, ordered by id."""
    var out = String()
    var stmt = db.prepare("SELECT id, name, score FROM t ORDER BY id")
    for row in stmt.query():
        out += String(row.get[Int](0), ":", row.get[String](1), ":", row.get[Int](2), ";")
    return out^


def _describe(changeset: ChangeSet) raises -> List[String]:
    """Describes each change as `OP table old|new` with every column's values."""
    var out = List[String]()
    var it = changeset.iter()
    while it.next():
        var item = it.item()
        var op = item.operation()
        var old = String()
        var new = String()
        for i in range(op.column_count):
            if op.code != UpdateOperation.insert:
                old += _str(item.old_value(i)) + ","
            if op.code != UpdateOperation.delete:
                new += _str(item.new_value(i)) + ","
        out.append(String(op.code, " ", op.table_name, " ", old, "|", new))
    return out^


# Conflict handlers carry no captured state, so they record what they see in a process-global struct.
struct _State:
    var conflicts: List[String]

    def __init__(out self):
        self.conflicts = List[String]()


def _init_state() -> Optional[MutExternalPointer[NoneType]]:
    var ptr = unsafe_alloc[_State](1)
    ptr.unsafe_write(_State())
    return ptr.unsafe_bitcast[NoneType]()


def _destroy_state(state: Optional[MutExternalPointer[NoneType]]):
    if state:
        state.value().unsafe_bitcast[_State]().unsafe_free()


def _state() -> MutExternalPointer[_State]:
    return _get_global["test_session_state", _init_state, _destroy_state]().value().unsafe_bitcast[_State]()


def _record(kind: ConflictType, item: ChangeSetItem) raises SlightError:
    var entry = String(kind)
    if kind == ConflictType.data or kind == ConflictType.conflict:
        entry += String(" existing=", _str(item.conflict_value(1)))
    _state()[].conflicts.append(entry^)


def _omit(kind: ConflictType, item: ChangeSetItem) raises SlightError -> ConflictAction:
    _record(kind, item)
    return ConflictAction.omit


def _replace(kind: ConflictType, item: ChangeSetItem) raises SlightError -> ConflictAction:
    _record(kind, item)
    if kind == ConflictType.data or kind == ConflictType.conflict:
        return ConflictAction.replace
    return ConflictAction.omit


def _abort(kind: ConflictType, item: ChangeSetItem) raises SlightError -> ConflictAction:
    _record(kind, item)
    return ConflictAction.abort


def _raise(kind: ConflictType, item: ChangeSetItem) raises SlightError -> ConflictAction:
    raise SqliteError(SqliteResult.ERROR, String("handler refused ", kind))


def _only_t(table: String) -> Bool:
    return table == "t"


def _noop_hook(op: UpdateOperation, db: String, table: String, change: PreupdateCase) -> NoneType:
    return None


# ===----------------------------------------------------------------------=== #
# Recording
# ===----------------------------------------------------------------------=== #


def test_session_functions_available() raises:
    for name in ["sqlite3session_create", "sqlite3changeset_start_v2", "sqlite3changeset_apply_v2", "sqlite3changegroup_new"]:
        assert_true(sqlite_ffi()[].has_function(name), name)


def test_records_insert_update_delete() raises:
    var db = _db()
    _ = db.execute("INSERT INTO t VALUES (1, 'keep', 10), (2, 'gone', 20)")
    var session = db.session()
    session.attach("t")
    assert_true(session.is_empty())

    _ = db.execute("INSERT INTO t VALUES (3, 'new', 30)")
    _ = db.execute("UPDATE t SET score = 11 WHERE id = 1")
    _ = db.execute("DELETE FROM t WHERE id = 2")
    assert_false(session.is_empty())
    assert_true(session.memory_used() > 0)

    var changes = _describe(session.changeset())
    assert_equal(len(changes), 3)
    # An update records the primary key and the changed columns; unchanged ones have no value.
    assert_true(String("SQLITE_INSERT t |3,new,30,") in changes)
    assert_true(String("SQLITE_UPDATE t 1,-,10,|-,-,11,") in changes)
    assert_true(String("SQLITE_DELETE t 2,gone,20,|") in changes)


def test_operation_and_primary_key() raises:
    var db = _db()
    var session = db.session()
    session.attach()
    _ = db.execute("INSERT INTO t VALUES (1, 'a', 1)")

    var changeset = session.changeset()
    var it = changeset.iter()
    assert_true(it.next())
    var op = it.item().operation()
    assert_equal(op.table_name, "t")
    assert_equal(op.column_count, 3)
    assert_true(op.code == UpdateOperation.insert)
    assert_false(op.indirect)
    assert_equal(it.item().primary_key(), [True, False, False])
    with assert_raises():
        _ = it.item().old_value(0)  # Inserts have no old values.
    with assert_raises():
        _ = it.item().new_value(3)  # Out of range.
    assert_false(it.next())
    it^.finalize()


def test_tables_without_primary_key() raises:
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE nopk(x INTEGER)")

    var session = db.session()
    session.attach()
    _ = db.execute("INSERT INTO nopk VALUES (1)")
    assert_true(session.is_empty())
    _ = session^

    var rowid_session = db.session()
    rowid_session.set_rowid_tables(True)
    rowid_session.attach()
    _ = db.execute("INSERT INTO nopk VALUES (2)")
    assert_false(rowid_session.is_empty())


def test_enable_and_indirect() raises:
    var db = _db()
    var session = db.session()
    session.attach()
    assert_true(session.is_enabled())

    session.set_enabled(False)
    assert_false(session.is_enabled())
    _ = db.execute("INSERT INTO t VALUES (1, 'skipped', 1)")
    assert_true(session.is_empty())

    session.set_enabled(True)
    session.set_indirect(True)
    assert_true(session.is_indirect())
    _ = db.execute("INSERT INTO t VALUES (2, 'recorded', 2)")

    var changeset = session.changeset()
    var it = changeset.iter()
    assert_true(it.next())
    assert_true(it.item().operation().indirect)
    assert_false(it.next())


def test_table_filter_and_size_tracking() raises:
    var db = _db()
    db.execute_batch("CREATE TABLE other(id INTEGER PRIMARY KEY)")
    var session = db.session()
    session.set_size_tracking(True)
    session.set_table_filter(_only_t)
    session.attach()
    _ = db.execute("INSERT INTO t VALUES (1, 'a', 1)")
    _ = db.execute("INSERT INTO other VALUES (1)")

    var changeset = session.changeset()
    assert_equal(len(_describe(changeset)), 1)
    assert_equal(Int(session.changeset_size()), len(changeset))


def test_patchset_is_smaller_and_cannot_be_inverted() raises:
    var db = _db()
    _ = db.execute("INSERT INTO t VALUES (1, 'a long name to make the difference visible', 1)")
    var session = db.session()
    session.attach()
    _ = db.execute("DELETE FROM t WHERE id = 1")

    var changeset = session.changeset()
    var patchset = session.patchset()
    assert_true(len(patchset) < len(changeset))
    with assert_raises():
        _ = patchset.invert()


def test_diff() raises:
    var db = _db()
    db.execute_batch(
        """
        ATTACH DATABASE ':memory:' AS old;
        CREATE TABLE old.t(id INTEGER PRIMARY KEY, name TEXT, score INTEGER);
        INSERT INTO old.t VALUES (1, 'a', 1), (2, 'b', 2);
        INSERT INTO main.t VALUES (1, 'a', 100), (3, 'c', 3);
        """
    )
    var session = db.session()
    session.attach("t")
    session.diff("old", "t")
    var changes = _describe(session.changeset())
    assert_equal(len(changes), 3)  # Update row 1, delete row 2, insert row 3.

    # Tables whose schemas differ can't be compared; SQLite's message is reported.
    db.execute_batch("CREATE TABLE old.u(id INTEGER PRIMARY KEY, a); CREATE TABLE main.u(id INTEGER PRIMARY KEY, b, c);")
    session.attach("u")
    with assert_raises(contains="schemas"):
        session.diff("old", "u")


# ===----------------------------------------------------------------------=== #
# Applying
# ===----------------------------------------------------------------------=== #


def _record_changes(mut db: Connection) raises -> ChangeSet:
    """Records an insert, an update, and a delete on `db`, which must hold rows 1 and 2."""
    var session = db.session()
    session.attach()
    _ = db.execute("INSERT INTO t VALUES (3, 'c', 3)")
    _ = db.execute("UPDATE t SET name = 'A' WHERE id = 1")
    _ = db.execute("DELETE FROM t WHERE id = 2")
    return session.changeset()


def test_apply_replicates_changes() raises:
    _state()[].conflicts.clear()
    var source = _db()
    var replica = _db()
    _ = source.execute("INSERT INTO t VALUES (1, 'a', 1), (2, 'b', 2)")
    _ = replica.execute("INSERT INTO t VALUES (1, 'a', 1), (2, 'b', 2)")

    var changeset = _record_changes(source)
    replica.apply(changeset, _abort)
    assert_equal(_rows(replica), _rows(source))
    assert_equal(len(_state()[].conflicts), 0)

    # Round-trips through raw bytes, e.g. after being saved or sent.
    var copy = ChangeSet(List[Byte](changeset.as_bytes()))
    assert_equal(len(copy), len(changeset))
    replica.apply(copy, _omit, flags=ApplyFlags.INVERT)
    assert_equal(_rows(replica), "1:a:1;2:b:2;")


def test_invert_undoes_changes() raises:
    var db = _db()
    _ = db.execute("INSERT INTO t VALUES (1, 'a', 1), (2, 'b', 2)")
    var changeset = _record_changes(db)
    assert_equal(_rows(db), "1:A:1;3:c:3;")

    db.apply(changeset.invert(), _abort)
    assert_equal(_rows(db), "1:a:1;2:b:2;")


def test_conflicts_omit_and_replace() raises:
    var source = _db()
    var session = source.session()
    session.attach()
    _ = source.execute("INSERT INTO t VALUES (1, 'from-source', 1)")
    var changeset = session.changeset()
    _ = session^

    var replica = _db()
    _ = replica.execute("INSERT INTO t VALUES (1, 'existing', 9)")

    _state()[].conflicts.clear()
    replica.apply(changeset, _omit)
    assert_equal(_state()[].conflicts, ["SQLITE_CHANGESET_CONFLICT existing=existing"])
    assert_equal(_rows(replica), "1:existing:9;")

    _state()[].conflicts.clear()
    replica.apply(changeset, _replace)
    assert_equal(len(_state()[].conflicts), 1)
    assert_equal(_rows(replica), "1:from-source:1;")


def test_conflicts_not_found_and_data() raises:
    var source = _db()
    _ = source.execute("INSERT INTO t VALUES (1, 'a', 1), (2, 'b', 2)")
    var session = source.session()
    session.attach()
    _ = source.execute("UPDATE t SET score = 10 WHERE id = 1")
    _ = source.execute("UPDATE t SET score = 20 WHERE id = 2")
    var changeset = session.changeset()
    _ = session^

    var replica = _db()
    _ = replica.execute("INSERT INTO t VALUES (1, 'changed', 5)")  # Row 2 is missing; row 1 differs.

    _state()[].conflicts.clear()
    replica.apply(changeset, _omit)
    var conflicts = _state()[].conflicts.copy()
    assert_equal(len(conflicts), 2)
    assert_true(String("SQLITE_CHANGESET_DATA existing=changed") in conflicts)
    assert_true(String("SQLITE_CHANGESET_NOTFOUND") in conflicts)


def test_abort_rolls_back() raises:
    var source = _db()
    var session = source.session()
    session.attach()
    _ = source.execute("INSERT INTO t VALUES (1, 'one', 1), (2, 'two', 2)")
    var changeset = session.changeset()
    _ = session^

    var replica = _db()
    _ = replica.execute("INSERT INTO t VALUES (2, 'existing', 0)")

    _state()[].conflicts.clear()
    with assert_raises():
        replica.apply(changeset, _abort)
    assert_equal(_rows(replica), "2:existing:0;")  # Row 1 was rolled back too.


def test_handler_error_propagates() raises:
    var source = _db()
    var session = source.session()
    session.attach()
    _ = source.execute("INSERT INTO t VALUES (1, 'one', 1)")
    var changeset = session.changeset()
    _ = session^

    var replica = _db()
    _ = replica.execute("INSERT INTO t VALUES (1, 'existing', 0)")
    with assert_raises(contains="handler refused SQLITE_CHANGESET_CONFLICT"):
        replica.apply(changeset, _raise)
    assert_equal(_rows(replica), "1:existing:0;")


def test_apply_filter() raises:
    var source = _db()
    source.execute_batch("CREATE TABLE other(id INTEGER PRIMARY KEY)")
    var session = source.session()
    session.attach()
    _ = source.execute("INSERT INTO t VALUES (1, 'a', 1)")
    _ = source.execute("INSERT INTO other VALUES (1)")
    var changeset = session.changeset()
    _ = session^

    var replica = _db()
    replica.execute_batch("CREATE TABLE other(id INTEGER PRIMARY KEY)")
    replica.apply(changeset, _abort, filter=_only_t)
    assert_equal(_rows(replica), "1:a:1;")
    var stmt = replica.prepare("SELECT count(*) FROM other")
    assert_equal(stmt.one_column[Int](), 0)


# ===----------------------------------------------------------------------=== #
# Combining
# ===----------------------------------------------------------------------=== #


def test_concat_and_changegroup() raises:
    var db = _db()
    var first: ChangeSet
    var second: ChangeSet
    var session = db.session()
    session.attach()
    _ = db.execute("INSERT INTO t VALUES (1, 'a', 1)")
    first = session.changeset()
    _ = session^

    var session2 = db.session()
    session2.attach()
    _ = db.execute("INSERT INTO t VALUES (2, 'b', 2)")
    _ = db.execute("DELETE FROM t WHERE id = 1")
    second = session2.changeset()
    _ = session2^

    var concatenated = ChangeSet.concat(first, second)
    var group = ChangeGroup()
    group.add(first)
    group.add(second)
    var grouped = group.output()

    # The insert and delete of row 1 cancel out, leaving only the insert of row 2.
    assert_equal(_describe(concatenated), ["SQLITE_INSERT t |2,b,2,"])
    assert_equal(_describe(grouped), ["SQLITE_INSERT t |2,b,2,"])

    var replica = _db()
    replica.apply(grouped, _abort)
    assert_equal(_rows(replica), "2:b:2;")


# ===----------------------------------------------------------------------=== #
# Pre-update hook interaction
# ===----------------------------------------------------------------------=== #


def test_session_and_preupdate_hook_are_exclusive() raises:
    var db = _db()
    db.register_preupdate_hook(_noop_hook)
    with assert_raises(contains="clear_preupdate_hook"):
        _ = db.session()
    db.clear_preupdate_hook()

    var session = db.session()
    with assert_raises(contains="session is recording"):
        db.register_preupdate_hook(_noop_hook)
    session.attach()
    _ = session^

    # Once the session is gone, the hook can be registered again.
    db.register_preupdate_hook(_noop_hook)
    db.clear_preupdate_hook()



# ===----------------------------------------------------------------------=== #
# Empty output and iteration
# ===----------------------------------------------------------------------=== #


def _text(value: Optional[Value]) -> String:
    return String(value.value()) if value else "-"


def test_empty_results_are_empty_changesets() raises:
    # SQLite leaves the output buffer NULL when there is nothing to write; that's an empty
    # changeset, not an error.
    var db = _db()
    var session = db.session()
    session.attach()
    var changeset = session.changeset()
    assert_equal(len(changeset), 0)
    assert_equal(len(changeset.as_bytes()), 0)
    assert_equal(len(session.patchset()), 0)
    _ = session^
    assert_equal(len(changeset.invert()), 0)
    assert_equal(len(ChangeSet.concat(changeset, changeset)), 0)
    var group = ChangeGroup()
    assert_equal(len(group.output()), 0)
    group.add(changeset)
    assert_equal(len(group.output()), 0)
    assert_equal(len(ChangeSet(List[Byte]())), 0)


def test_for_loop_copies_each_change() raises:
    var db = _db()
    _ = db.execute("INSERT INTO t VALUES (1, 'a', 1), (2, 'b', 2)")
    var changeset = _record_changes(db)

    var kept = List[ChangeSetChange]()
    for change in changeset:
        kept.append(change.copy())
    assert_equal(len(kept), 3)

    # Read after the loop, once SQLite's iterator is gone.
    var by_op = Dict[String, Int]()
    for i in range(len(kept)):
        by_op[String(kept[i].code)] = i
        assert_equal(kept[i].table_name, "t")
        assert_equal(kept[i].column_count(), 3)
        assert_equal(len(kept[i].primary_key), 3)
        assert_true(kept[i].primary_key[0])
        assert_false(kept[i].primary_key[1])
        assert_false(kept[i].indirect)

    ref insert = kept[by_op["SQLITE_INSERT"]]
    assert_equal(len(insert.old_values), 0)
    assert_equal(_text(insert.new_values[0]) + _text(insert.new_values[1]), "3c")

    ref update = kept[by_op["SQLITE_UPDATE"]]
    # The key and the changed column are recorded; the unchanged score isn't.
    assert_equal(_text(update.old_values[0]) + _text(update.old_values[1]) + _text(update.old_values[2]), "1a-")
    assert_equal(_text(update.new_values[1]) + _text(update.new_values[2]), "A-")

    ref delete = kept[by_op["SQLITE_DELETE"]]
    assert_equal(len(delete.new_values), 0)
    assert_equal(_text(delete.old_values[1]), "b")


def test_named_iterator_loop_and_invert() raises:
    var db = _db()
    _ = db.execute("INSERT INTO t VALUES (1, 'a', 1), (2, 'b', 2)")
    var changeset = _record_changes(db)
    var it = changeset.iter(invert=True)
    var codes = List[String]()
    for change in it:
        codes.append(String(change.code))
    it.raise_if_error()
    # Inverted: the insert becomes a delete and the delete an insert.
    assert_equal(len(codes), 3)
    assert_true(String("SQLITE_DELETE") in codes)
    assert_true(String("SQLITE_INSERT") in codes)
    assert_true(String("SQLITE_UPDATE") in codes)


def test_item_to_owned_matches_loop() raises:
    var db = _db()
    _ = db.execute("INSERT INTO t VALUES (1, 'a', 1), (2, 'b', 2)")
    var changeset = _record_changes(db)
    var it = changeset.iter()
    var count = 0
    while it.next():
        var owned = it.item().to_owned()
        assert_equal(owned.code, it.item().operation().code)
        count += 1
    assert_equal(count, 3)


def test_corrupt_changeset_ends_loop_with_error() raises:
    var db = _db()
    _ = db.execute("INSERT INTO t VALUES (1, 'a', 1), (2, 'b', 2)")
    var bytes = List[Byte](_record_changes(db).as_bytes())
    var truncated = ChangeSet(Span(bytes)[: len(bytes) - 3])
    var count = 0
    for _ in truncated:
        count += 1
    assert_true(count < 3)

    var it = truncated.iter()
    for _ in it:
        pass
    with assert_raises(contains="SQLITE_CORRUPT"):
        it.raise_if_error()


def test_operation_before_next_raises_misuse() raises:
    var db = _db()
    _ = db.execute("INSERT INTO t VALUES (1, 'a', 1)")
    var changeset = _record_changes(db)
    var it = changeset.iter()
    # Not on a change yet, so there's no table name to report.
    with assert_raises(contains="SQLITE_MISUSE"):
        _ = it.item().operation()
    assert_true(it.next())
    assert_equal(it.item().operation().table_name, "t")

    # An empty changeset never reaches a change.
    var empty = ChangeSet(Span[Byte, MutUntrackedOrigin]())
    var empty_it = empty.iter()
    assert_false(empty_it.next())
    with assert_raises(contains="SQLITE_MISUSE"):
        _ = empty_it.item().operation()


def main() raises:
    TestSuite.discover_tests[__functions_in_module()]().run()
