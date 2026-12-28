"""Tests that clearing a callback passes SQLite a NULL function pointer, for every callback that can be cleared.

Each test checks that the callback runs, that it stops once cleared, and that it can be registered again. The WAL
hook, which needs a file, is in `test_wal_hook.mojo`, and the error log, which is process-wide, in
`test_variadic_ffi.mojo`.
"""

from harness import run_suite
from slight.authorizer import AuthAction, AuthResult
from slight.collation import CollationNeeded
from slight.connection import Connection
from slight.context import Context
from slight.hooks import PreupdateCase, UpdateOperation
from slight.sqlite3.db import sqlite3_get_clientdata, sqlite3_set_clientdata
from slight.sqlite3.result import SQLITE_OK
from slight.sqlite3.types import ImmExternalStringSpan, MutExternalPointer
from slight.trace import TraceEvent, TraceEventCodes
from std.ffi import _get_global
from std.memory.alloc import unsafe_alloc
from std.testing import TestSuite, assert_equal, assert_false, assert_raises, assert_true


# Callbacks can't capture anything, so they count their calls in a process-wide global.
def _init_calls() -> Optional[MutExternalPointer[NoneType]]:
    var ptr = unsafe_alloc[Int](1)
    ptr.unsafe_write(0)
    return ptr.unsafe_bitcast[NoneType]()


def _destroy_calls(calls: Optional[MutExternalPointer[NoneType]]):
    if calls:
        calls.value().unsafe_bitcast[Int]().unsafe_free()


def _calls() -> MutExternalPointer[Int]:
    return _get_global["test_clear_callbacks_calls", _init_calls, _destroy_calls]().value().unsafe_bitcast[Int]()


def _take_calls() -> Int:
    """Returns the number of calls since the last time, and resets it."""
    var calls = _calls()[]
    _calls()[] = 0
    return calls


def _db() raises -> Connection:
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE t (id INTEGER PRIMARY KEY, x INTEGER)")
    _ = _take_calls()
    return db^


comptime INSERT = "INSERT INTO t (x) VALUES (1)"


def _on_commit() -> Bool:
    _calls()[] += 1
    return False


def test_commit_hook() raises:
    var db = _db()
    db.register_commit_hook(_on_commit)
    db.execute_batch(INSERT)
    assert_equal(_take_calls(), 1)
    db.clear_commit_hook()
    db.execute_batch(INSERT)
    assert_equal(_take_calls(), 0)
    db.register_commit_hook(_on_commit)
    db.execute_batch(INSERT)
    assert_equal(_take_calls(), 1)


def _on_rollback() -> NoneType:
    _calls()[] += 1
    return NoneType()


def test_rollback_hook() raises:
    var db = _db()
    db.register_rollback_hook(_on_rollback)
    db.execute_batch("BEGIN; INSERT INTO t (x) VALUES (1); ROLLBACK")
    assert_equal(_take_calls(), 1)
    db.clear_rollback_hook()
    db.execute_batch("BEGIN; INSERT INTO t (x) VALUES (1); ROLLBACK")
    assert_equal(_take_calls(), 0)
    db.register_rollback_hook(_on_rollback)
    db.execute_batch("BEGIN; INSERT INTO t (x) VALUES (1); ROLLBACK")
    assert_equal(_take_calls(), 1)


def _on_update(op: UpdateOperation, db_name: String, table: String, rowid: Int64) -> NoneType:
    _calls()[] += 1
    return NoneType()


def test_update_hook() raises:
    var db = _db()
    db.register_update_hook(_on_update)
    db.execute_batch(INSERT)
    assert_equal(_take_calls(), 1)
    db.clear_update_hook()
    db.execute_batch(INSERT)
    assert_equal(_take_calls(), 0)
    db.register_update_hook(_on_update)
    db.execute_batch(INSERT)
    assert_equal(_take_calls(), 1)


def _on_preupdate(op: UpdateOperation, db_name: String, table: String, change: PreupdateCase) -> NoneType:
    _calls()[] += 1
    return NoneType()


def test_preupdate_hook() raises:
    var db = _db()
    db.register_preupdate_hook(_on_preupdate)
    db.execute_batch(INSERT)
    assert_equal(_take_calls(), 1)
    db.clear_preupdate_hook()
    db.execute_batch(INSERT)
    assert_equal(_take_calls(), 0)
    db.register_preupdate_hook(_on_preupdate)
    db.execute_batch(INSERT)
    assert_equal(_take_calls(), 1)


def _on_trace(event: TraceEvent) -> NoneType:
    _calls()[] += 1
    return NoneType()


def test_trace() raises:
    var db = _db()
    db.register_trace_function(TraceEventCodes.STMT, _on_trace)
    db.execute_batch(INSERT)
    assert_equal(_take_calls(), 1)
    db.clear_trace_function()
    db.execute_batch(INSERT)
    assert_equal(_take_calls(), 0)
    db.register_trace_function(TraceEventCodes.STMT, _on_trace)
    db.execute_batch(INSERT)
    assert_equal(_take_calls(), 1)


def _on_progress() -> Bool:
    _calls()[] += 1
    return False


def test_progress_handler() raises:
    var db = _db()
    db.register_progress_handler(1, _on_progress)
    db.execute_batch(INSERT)
    assert_true(_take_calls() > 0)
    db.clear_progress_handler()
    db.execute_batch(INSERT)
    assert_equal(_take_calls(), 0)
    db.register_progress_handler(1, _on_progress)
    db.execute_batch(INSERT)
    assert_true(_take_calls() > 0)


def _authorize(
    action: AuthAction,
    arg1: Optional[ImmExternalStringSpan],
    arg2: Optional[ImmExternalStringSpan],
    db_name: Optional[ImmExternalStringSpan],
    trigger: Optional[ImmExternalStringSpan],
) -> AuthResult:
    _calls()[] += 1
    return AuthResult.OK


def test_authorizer() raises:
    var db = _db()
    db.register_authorizer(_authorize)
    db.execute_batch(INSERT)
    assert_true(_take_calls() > 0)
    db.clear_authorizer()
    db.execute_batch(INSERT)
    assert_equal(_take_calls(), 0)
    db.register_authorizer(_authorize)
    db.execute_batch(INSERT)
    assert_true(_take_calls() > 0)


def _compare(left: Span[Byte, ImmUntrackedOrigin], right: Span[Byte, ImmUntrackedOrigin]) -> Int:
    _calls()[] += 1
    return 0


def test_collation() raises:
    var db = _db()
    for _ in range(2):  # The second time registers it again after removing it.
        db.create_collation("mine", _compare)
        assert_equal(db.one_column[Int64]("SELECT 'a' = 'b' COLLATE mine"), 1)
        assert_equal(_take_calls(), 1)
        db.remove_collation("mine")
        with assert_raises(contains="no such collation sequence: mine"):
            _ = db.prepare("SELECT 'a' = 'b' COLLATE mine")


def _on_collation_needed(mut request: CollationNeeded) raises:
    _calls()[] += 1


def test_collation_needed() raises:
    var db = _db()
    for _ in range(2):
        db.set_collation_needed(_on_collation_needed)
        with assert_raises(contains="no such collation sequence"):
            _ = db.prepare("SELECT 'a' = 'b' COLLATE mine")
        assert_true(_take_calls() > 0)
        db.clear_collation_needed()
        with assert_raises(contains="no such collation sequence"):
            _ = db.prepare("SELECT 'a' = 'b' COLLATE mine")
        assert_equal(_take_calls(), 0)


def _only_t(table: String) -> Bool:
    return table == "t"


def test_session_table_filter() raises:
    var db = _db()
    db.execute_batch("CREATE TABLE other (id INTEGER PRIMARY KEY)")
    var session = db.session()
    session.set_table_filter(_only_t)
    session.attach()
    _ = db.execute("INSERT INTO other VALUES (1)")
    assert_equal(len(session.changeset()), 0)

    var unfiltered = db.session()
    unfiltered.set_table_filter(_only_t)
    unfiltered.clear_table_filter()
    unfiltered.attach()
    _ = db.execute("INSERT INTO other VALUES (2)")
    assert_true(len(unfiltered.changeset()) > 0)


def _double(mut ctx: Context) raises -> Int64:
    return ctx.get_int64(0) * 2


def _init(mut ctx: Context) raises -> Int64:
    return 0


def _step(mut ctx: Context, mut total: Int64) raises:
    total += ctx.get_int64(0)


def _inverse(mut ctx: Context, mut total: Int64) raises:
    total -= ctx.get_int64(0)


def _value(total: Optional[Int64]) raises -> Optional[Int64]:
    return total.copy()


def _final(mut ctx: Context, total: Int64) raises -> Optional[Int64]:
    return total


def test_functions() raises:
    var db = _db()
    for _ in range(2):
        db.create_scalar_function[_double]("f", n_arg=1)
        assert_equal(db.one_column[Int64]("SELECT f(2)"), 4)
        db.remove_function("f", n_arg=1)
        with assert_raises(contains="no such function: f"):
            _ = db.prepare("SELECT f(2)")

        db.create_aggregate_function[_init, _step, _final]("f", n_arg=1)
        assert_equal(db.one_column[Int64]("SELECT f(value) FROM json_each('[1, 2]')"), 3)
        db.remove_function("f", n_arg=1)
        with assert_raises(contains="no such function: f"):
            _ = db.prepare("SELECT f(2)")

        db.create_window_function[_init, _step, _final, _value, _inverse]("f", n_arg=1)
        assert_equal(db.one_column[Int64]("SELECT f(value) OVER () FROM json_each('[1, 2]')"), 3)
        db.remove_function("f", n_arg=1)
        with assert_raises(contains="no such function: f"):
            _ = db.prepare("SELECT f(2)")


def test_client_data_without_a_destructor() raises:
    # SQLite calls a destructor that isn't NULL when the data is replaced, removed or the connection closes, so this
    # crashes if `None` isn't passed as NULL.
    var db = _db()
    var name = String("k")
    var data = 1
    var ptr = MutExternalPointer[NoneType](unsafe_from_address=Int(Pointer(to=data)))
    for _ in range(3):
        assert_equal(sqlite3_set_clientdata(db.db.db, name.as_c_string_span().ptr(), ptr, None), SQLITE_OK)
    assert_true(Bool(sqlite3_get_clientdata(db.db.db, name.as_c_string_span().ptr())))
    db.remove_client_data("k")
    assert_false(Bool(sqlite3_get_clientdata(db.db.db, name.as_c_string_span().ptr())))
    assert_equal(data, 1)


def main() raises:
    run_suite(TestSuite.discover_tests[__functions_in_module()]())
