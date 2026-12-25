from harness import run_suite
from slight.authorizer import AuthAction, AuthResult
from slight.connection import Connection
from slight.error import SlightError
from slight.sqlite3.types import ImmExternalStringSpan
from slight.transaction import TransactionBehavior
from std.testing import TestSuite, assert_equal, assert_false, assert_raises, assert_true

from slight import SIMD, Bool, Int, Row, String


def assert_current_sum(x: Int, mut conn: Connection) raises:
    """Assert that the sum of all values in foo equals x."""
    def get_int(r: Row) raises -> Int:
        return r.get[Int](0)

    var result = conn.one_row("SELECT SUM(x) FROM foo", get_int)
    assert_equal(result, x)


def _count(mut db: Connection) raises -> Int:
    return db.one_column[Int]("SELECT count(*) FROM foo")


def test_drop_rolls_back() raises:
    """Outside a `with` block, a transaction or savepoint that isn't committed is rolled back."""
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE foo (x INTEGER)")

    var tx = db.transaction()
    tx.execute_batch("INSERT INTO foo VALUES(1)")
    _ = tx^
    assert_true(db.is_autocommit())
    assert_equal(_count(db), 0)

    var sp = db.savepoint()
    sp.execute_batch("INSERT INTO foo VALUES(1)")
    _ = sp^
    assert_true(db.is_autocommit())
    assert_equal(_count(db), 0)

    tx = db.transaction()
    tx.execute_batch("INSERT INTO foo VALUES(2)")
    tx.commit()
    assert_equal(_count(db), 1)


def test_with_commits_on_normal_exit() raises:
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE foo (x INTEGER)")

    with db.transaction() as tx:
        tx.execute_batch("INSERT INTO foo VALUES(1)")
        with tx.savepoint() as sp:
            sp.execute_batch("INSERT INTO foo VALUES(2)")
    assert_true(db.is_autocommit())
    assert_current_sum(3, db)

    with db.savepoint() as sp:
        sp.execute_batch("INSERT INTO foo VALUES(4)")
    assert_true(db.is_autocommit())
    assert_current_sum(7, db)


def _insert_and_return(mut db: Connection, early: Bool) raises -> Int:
    with db.transaction() as tx:
        tx.execute_batch("INSERT INTO foo VALUES(1)")
        with tx.savepoint() as sp:
            sp.execute_batch("INSERT INTO foo VALUES(2)")
            if early:
                return 5
    # Mojo needs a return here even if the block always returns: it assumes `with` can swallow an error.
    return 6


def test_with_commits_on_return_and_break() raises:
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE foo (x INTEGER)")

    assert_equal(_insert_and_return(db, early=True), 5)
    assert_true(db.is_autocommit())
    assert_current_sum(3, db)

    for _ in range(3):
        with db.transaction() as tx:
            tx.execute_batch("INSERT INTO foo VALUES(4)")
            break
    assert_true(db.is_autocommit())
    assert_current_sum(7, db)


def _insert_then_raise(mut db: Connection) raises:
    with db.transaction() as tx:
        tx.execute_batch("INSERT INTO foo VALUES(1)")
        raise Error("from the block")


def _insert_invalid(mut db: Connection) raises SlightError:
    """Checks that a function with a typed error can use a `with` block."""
    with db.transaction() as tx:
        _ = tx.execute("INSERT INTO foo VALUES(?1)", [1])
        _ = tx.execute("INSERT INTO missing VALUES(?1)", [1])


def test_with_rolls_back_on_error() raises:
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE foo (x INTEGER)")

    with assert_raises(contains="from the block"):
        _insert_then_raise(db)
    assert_true(db.is_autocommit())
    assert_equal(_count(db), 0)

    with assert_raises(contains="no such table: missing"):
        _insert_invalid(db)
    assert_true(db.is_autocommit())
    assert_equal(_count(db), 0)


def test_savepoint_error_keeps_outer_changes() raises:
    """An error caught around a savepoint undoes only that savepoint."""
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE foo (x INTEGER)")

    with db.transaction() as tx:
        tx.execute_batch("INSERT INTO foo VALUES(1)")
        with assert_raises(contains="no such table: missing"):
            with tx.savepoint() as sp:
                sp.execute_batch("INSERT INTO foo VALUES(2)")
                sp.execute_batch("INSERT INTO missing VALUES(2)")
        assert_false(db.is_autocommit())
        tx.execute_batch("INSERT INTO foo VALUES(4)")
    assert_true(db.is_autocommit())
    assert_current_sum(5, db)


def _insert_orphan(mut db: Connection, savepoint: Bool) raises:
    if savepoint:
        with db.savepoint() as sp:
            sp.execute_batch("INSERT INTO foo VALUES(1); INSERT INTO child VALUES(99)")
    else:
        with db.transaction() as tx:
            tx.execute_batch("INSERT INTO foo VALUES(1); INSERT INTO child VALUES(99)")


def test_failed_commit_raises_and_rolls_back() raises:
    """A commit that fails when the block ends is reported, and leaves nothing behind."""
    var db = Connection.open_in_memory()
    db.execute_batch("""PRAGMA foreign_keys = ON;
    CREATE TABLE foo (x INTEGER);
    CREATE TABLE parent (id INTEGER PRIMARY KEY);
    CREATE TABLE child (p REFERENCES parent(id) DEFERRABLE INITIALLY DEFERRED);""")

    for savepoint in [False, True]:
        with assert_raises(contains="FOREIGN KEY constraint failed"):
            _insert_orphan(db, savepoint)
        assert_true(db.is_autocommit())
        assert_equal(_count(db), 0)


def test_rollback_in_block() raises:
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE foo (x INTEGER)")

    with db.transaction() as tx:
        tx.execute_batch("INSERT INTO foo VALUES(1)")
        tx.rollback()
    assert_true(db.is_autocommit())
    assert_equal(_count(db), 0)

    # A savepoint stays open after a rollback, so later changes are kept.
    with db.savepoint() as sp:
        sp.execute_batch("INSERT INTO foo VALUES(1)")
        sp.rollback()
        sp.execute_batch("INSERT INTO foo VALUES(2)")
    assert_true(db.is_autocommit())
    assert_current_sum(2, db)


def _continue_after_sqlite_rollback(mut db: Connection) raises:
    with db.transaction() as tx:
        tx.execute_batch("INSERT INTO foo VALUES(2)")
        with assert_raises(contains="UNIQUE constraint failed"):
            tx.execute_batch("INSERT OR ROLLBACK INTO foo VALUES(1)")


def test_commit_after_sqlite_rolled_back_raises() raises:
    """If SQLite itself ended the transaction, leaving the block must not look like a commit."""
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE foo (x INTEGER UNIQUE); INSERT INTO foo VALUES(1)")

    with assert_raises(contains="cannot commit - no transaction is active"):
        _continue_after_sqlite_rollback(db)
    assert_true(db.is_autocommit())
    assert_current_sum(1, db)


def test_explicit_rollback_commit() raises:
    """Test explicit rollback and commit with savepoints."""
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE foo (x INTEGER)")

    with db.transaction() as tx:
        with tx.savepoint() as sp:
            sp.execute_batch("INSERT INTO foo VALUES(1)")
            sp.rollback()
            sp.execute_batch("INSERT INTO foo VALUES(2)")
            sp.commit()
        tx.commit()

    with db.transaction() as tx:
        tx.execute_batch("INSERT INTO foo VALUES(4)")
        tx.commit()

    def get_sum(r: Row) raises -> Int:
        return r.get[Int](0)

    with db.transaction() as tx:
        var sum = tx.one_row("SELECT SUM(x) FROM foo", get_sum)
        assert_equal(sum, 6)


def test_savepoint() raises:
    """Test nested savepoints with various commit/rollback scenarios."""
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE foo (x INTEGER)")

    with db.transaction() as tx:
        tx.execute_batch("INSERT INTO foo VALUES(1)")
        assert_current_sum(1, tx.conn[])

        # First savepoint level
        with tx.savepoint() as sp:
            sp.execute_batch("INSERT INTO foo VALUES(2)")
            assert_current_sum(3, sp.conn[])

            # Second savepoint level, rolled back when dropped
            var sp2 = sp.savepoint()
            sp2.conn[].execute_batch("INSERT INTO foo VALUES(4)")
            assert_current_sum(7, sp2.conn[])

            # Third savepoint level
            var sp3 = sp2.savepoint()
            sp3.conn[].execute_batch("INSERT INTO foo VALUES(8)")
            assert_current_sum(15, sp3.conn[])
            sp3.commit()
            # sp3 committed, but will be erased by sp2 rollback

            assert_current_sum(15, sp2.conn[])
            _ = sp2^

            assert_current_sum(3, sp.conn[])
            sp.rollback()

        assert_current_sum(1, tx.conn[])

    assert_current_sum(1, db)


def test_savepoint_names() raises:
    """Test savepoints with custom names."""
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE foo (x INTEGER)")

    with db.savepoint("my_sp") as sp:
        _ = sp.execute("INSERT INTO foo VALUES(?1)", [1])
        assert_current_sum(1, sp.conn[])

        # Nested savepoint with same name
        with sp.savepoint("my_sp") as sp2:
            _ = sp2.conn[].execute("INSERT INTO foo VALUES(?1)", [2])
            assert_current_sum(3, sp2.conn[])
            sp2.rollback()
            assert_current_sum(1, sp2.conn[])
            _ = sp2.conn[].execute("INSERT INTO foo VALUES(?1)", [4])

        # The inner savepoint is gone, so this rolls back the outer one.
        assert_current_sum(5, sp.conn[])
        sp.rollback()
        _ = sp.execute("INSERT INTO foo VALUES(?1)", [8])

    assert_true(db.is_autocommit())
    assert_current_sum(8, db)


def test_transaction_behavior() raises:
    """Test different transaction behaviors (DEFERRED, IMMEDIATE, EXCLUSIVE)."""
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE foo (x INTEGER)")

    # Test DEFERRED transaction (default)
    with db.transaction(TransactionBehavior.deferred) as tx:
        tx.execute_batch("INSERT INTO foo VALUES(1)")
        tx.commit()

    # Test IMMEDIATE transaction
    with db.transaction(TransactionBehavior.immediate) as tx2:
        tx2.conn[].execute_batch("INSERT INTO foo VALUES(2)")
        tx2.commit()

    # Test EXCLUSIVE transaction
    with db.transaction(TransactionBehavior.exclusive) as tx3:
        tx3.conn[].execute_batch("INSERT INTO foo VALUES(3)")
        tx3.commit()

    def get_sum(r: Row) raises -> Int:
        return r.get[Int](0)

    var sum = db.one_row("SELECT SUM(x) FROM foo", get_sum)
    assert_equal(sum, 6)


def test_rollback_after_commit() raises:
    """Test that rolling back after commit raises an error."""
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE foo (x INTEGER)")

    with db.transaction() as tx:
        tx.execute_batch("INSERT INTO foo VALUES(1)")
        tx.commit()

        # Attempting to rollback after commit should fail
        with assert_raises(contains="cannot rollback - no transaction is active"):
            tx.rollback()


def test_commit_after_commit() raises:
    """Test that committing after commit raises an error."""
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE foo (x INTEGER)")

    with db.transaction() as tx:
        tx.execute_batch("INSERT INTO foo VALUES(1)")
        tx.commit()

        # Attempting to commit again should fail
        with assert_raises(contains="cannot commit - no transaction is active"):
            tx.commit()


def test_savepoint_rollback_after_commit() raises:
    """Test that rolling back a savepoint after commit raises an error."""
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE foo (x INTEGER)")

    with db.transaction() as tx:
        with tx.savepoint() as sp:
            sp.execute_batch("INSERT INTO foo VALUES(1)")
            sp.commit()

            # Attempting to rollback after commit should fail
            with assert_raises(contains="no such savepoint"):
                sp.rollback()


def test_multiple_inserts_in_transaction() raises:
    """Test multiple inserts within a single transaction."""
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE foo (x INTEGER)")

    with db.transaction() as tx:
        comptime for i in range(10):
            _ = tx.execute("INSERT INTO foo VALUES(?1)", [i])
        tx.commit()

    def get_sum(r: Row) raises -> Int:
        return r.get[Int](0)

    var sum = db.one_row("SELECT SUM(x) FROM foo", get_sum)
    assert_equal(sum, 45)  # 0+1+2+...+9 = 45


def test_nested_savepoint_rollback() raises:
    """Test nested savepoint rollback behavior."""
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE foo (x INTEGER)")

    with db.transaction() as tx:
        _ = tx.execute("INSERT INTO foo VALUES(?1)", [1])

        with tx.savepoint() as sp:
            _ = tx.execute("INSERT INTO foo VALUES(?1)", [2])

            with sp.savepoint() as sp2:
                _ = tx.execute("INSERT INTO foo VALUES(?1)", [4])
                sp2.rollback()  # Rolls back the insert of 4

            assert_current_sum(3, sp.conn[])
            sp.commit()

        tx.commit()

    assert_current_sum(3, db)


def test_transaction_and_savepoint_forwarding() raises:
    """Test that Transaction and Savepoint forward Connection-level methods directly."""
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE foo (x INTEGER)")

    def get_int(r: Row) raises -> Int:
        return r.get[Int](0)

    with db.transaction() as tx:
        # execute forwards directly, without needing tx.
        _ = tx.execute("INSERT INTO foo VALUES(?1)", [1])
        tx.execute_batch("INSERT INTO foo VALUES(2)")

        assert_equal(tx.one_row("SELECT SUM(x) FROM foo", get_int), 3)
        assert_equal(tx.one_column[Int]("SELECT SUM(x) FROM foo"), 3)

        var hit = tx.maybe_one_row("SELECT x FROM foo WHERE x = ?1", get_int, [1])
        assert_true(hit)
        assert_equal(hit.value(), 1)

        var miss = tx.maybe_one_row("SELECT x FROM foo WHERE x > 100", get_int)
        assert_false(Bool(miss))

        # NOTE: `prepare` is not forwarded (see slight/transaction.mojo for why);
        # use `tx.prepare(...)` directly.
        var stmt = tx.conn[].prepare("SELECT x FROM foo WHERE x = ?1")
        assert_equal(stmt.one_column[Int]([2]), 2)

        assert_equal(tx.changes(), 1)

        with tx.savepoint() as sp:
            _ = sp.execute("INSERT INTO foo VALUES(?1)", [4])
            assert_equal(sp.one_column[Int]("SELECT SUM(x) FROM foo"), 7)
            assert_equal(sp.last_insert_row_id(), sp.last_insert_row_id())
            sp.commit()

        assert_equal(tx.one_column[Int]("SELECT SUM(x) FROM foo"), 7)
        tx.commit()

    assert_equal(db.one_column[Int]("SELECT SUM(x) FROM foo"), 7)


def test_failed_nested_transaction_keeps_outer() raises:
    """A `transaction()` whose BEGIN fails must not roll back the transaction already open."""
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE foo (x INTEGER)")

    var tx = db.transaction()
    tx.execute_batch("INSERT INTO foo VALUES(1)")
    with assert_raises(contains="cannot start a transaction within a transaction"):
        _ = db.transaction()

    assert_false(db.is_autocommit())
    assert_current_sum(1, db)
    tx.execute_batch("INSERT INTO foo VALUES(2)")
    tx.commit()
    assert_true(db.is_autocommit())
    assert_current_sum(3, db)


def _deny_savepoint_begin(
    action: AuthAction,
    arg1: Optional[ImmExternalStringSpan],
    arg2: Optional[ImmExternalStringSpan],
    db_name: Optional[ImmExternalStringSpan],
    trigger_or_view: Optional[ImmExternalStringSpan],
) -> AuthResult:
    # 32 is SQLITE_SAVEPOINT; arg1 is the operation (BEGIN, RELEASE or ROLLBACK).
    if action.value == 32 and arg1 and arg1.value() == "BEGIN":
        return AuthResult.DENY
    return AuthResult.OK


def test_failed_nested_savepoint_keeps_outer() raises:
    """A `savepoint()` that fails must not roll back an open savepoint with the same name."""
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE foo (x INTEGER)")

    # Both savepoints use the default name.
    var outer = db.savepoint()
    outer.execute_batch("INSERT INTO foo VALUES(1)")
    db.register_authorizer(_deny_savepoint_begin)
    with assert_raises(contains="not authorized"):
        _ = db.savepoint()
    db.clear_authorizer()

    assert_false(db.is_autocommit())
    assert_current_sum(1, db)
    outer.execute_batch("INSERT INTO foo VALUES(2)")
    outer.commit()
    assert_true(db.is_autocommit())
    assert_current_sum(3, db)


def test_savepoint_names_are_quoted() raises:
    """Any savepoint name is one identifier: keywords, spaces, quotes and SQL are not interpreted."""
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE foo (x INTEGER); INSERT INTO foo VALUES(1)")

    for name in ["order", "my sp", 'a"b', "a'b", "", "é", "a; DELETE FROM foo; SAVEPOINT a"]:
        # Commit, after rolling back to the savepoint.
        var sp = db.savepoint(String(name))
        assert_current_sum(1, db)
        sp.execute_batch("INSERT INTO foo VALUES(2)")
        sp.rollback()
        assert_current_sum(1, db)
        sp.commit()
        assert_true(db.is_autocommit())

        # Roll back in a block, nested in a savepoint with the same name.
        var outer = db.savepoint(String(name))
        with outer.savepoint(String(name)) as inner:
            inner.execute_batch("INSERT INTO foo VALUES(4)")
            inner.rollback()
        assert_current_sum(1, db)
        outer.commit()
        assert_true(db.is_autocommit())


def main() raises:
    run_suite(TestSuite.discover_tests[__functions_in_module()]())
