from harness import run_suite
from slight.authorizer import AuthAction, AuthResult
from slight.connection import Connection
from slight.sqlite3.types import ImmExternalStringSpan
from slight.transaction import DeleteBehavior, TransactionBehavior
from std.testing import TestSuite, assert_equal, assert_false, assert_raises, assert_true

from slight import SIMD, Bool, Int, Row, String


def assert_current_sum(x: Int, mut conn: Connection) raises:
    """Assert that the sum of all values in foo equals x."""
    def get_int(r: Row) raises -> Int:
        return r.get[Int](0)

    var result = conn.one_row("SELECT SUM(x) FROM foo", get_int)
    assert_equal(result, x)


def test_drop() raises:
    """Test default rollback and commit behaviors using drop behavior."""
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE foo (x INTEGER)")

    # Test 1: Default behavior is rollback
    var tx = db.transaction()
    tx.execute_batch("INSERT INTO foo VALUES(1)")
    tx^.finish()

    # Test 2: Explicit commit via delete_behavior
    tx = db.transaction()
    tx.execute_batch("INSERT INTO foo VALUES(2)")
    tx.delete_behavior = DeleteBehavior.COMMIT
    tx^.finish()

    # Test 3: Verify only the committed transaction persisted
    def get_sum(r: Row) raises -> Int:
        return r.get[Int](0)

    tx = db.transaction()
    var sum = tx.one_row("SELECT SUM(x) FROM foo", get_sum)
    assert_equal(sum, 2)
    tx^.finish()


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
        tx.delete_behavior = DeleteBehavior.COMMIT

        # First savepoint level
        with tx.savepoint() as sp:
            sp.execute_batch("INSERT INTO foo VALUES(2)")
            assert_current_sum(3, sp.conn[])
            # sp will roll back by default

            # Second savepoint level
            var sp2 = sp.savepoint()
            sp2.conn[].execute_batch("INSERT INTO foo VALUES(4)")
            assert_current_sum(7, sp2.conn[])
            # sp2 will roll back by default

            # Third savepoint level
            var sp3 = sp2.savepoint()
            sp3.conn[].execute_batch("INSERT INTO foo VALUES(8)")
            assert_current_sum(15, sp3.conn[])
            sp3.commit()
            # sp3 committed, but will be erased by sp2 rollback
            sp3^.finish()

            assert_current_sum(15, sp2.conn[])
            sp2^.finish()  # rollback

            assert_current_sum(3, sp.conn[])
            # sp scope ends and rolls back

        assert_current_sum(1, tx.conn[])
        # tx scope ends and commits

    assert_current_sum(1, db)


def test_ignore_delete_behavior() raises:
    """Test IGNORE drop behavior which leaves savepoint active."""
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE foo (x INTEGER)")

    with db.transaction() as tx:
        with tx.savepoint() as sp:
            _ = sp.execute("INSERT INTO foo VALUES(?1)", [1])
            sp.rollback()
            _ = sp.execute("INSERT INTO foo VALUES(?1)", [2])

            with sp.savepoint() as sp2:
                sp2.delete_behavior = DeleteBehavior.IGNORE
                _ = sp2.conn[].execute("INSERT INTO foo VALUES(?1)", [4])
                # IGNORE means the savepoint stays active

            assert_current_sum(6, sp.conn[])
            sp.commit()
        assert_current_sum(6, tx.conn[])


def test_savepoint_delete_behavior_releases() raises:
    """Test that savepoints with COMMIT/ROLLBACK drop behaviors properly release."""
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE foo (x INTEGER)")

    # Test COMMIT drop behavior
    with db.savepoint() as sp:
        sp.delete_behavior = DeleteBehavior.COMMIT
    assert_true(db.is_autocommit())

    # Test ROLLBACK drop behavior
    with db.savepoint() as sp2:
        sp2.delete_behavior = DeleteBehavior.ROLLBACK
    assert_true(db.is_autocommit())


def test_savepoint_names() raises:
    """Test savepoints with custom names."""
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE foo (x INTEGER)")

    with db.savepoint("my_sp") as sp:
        _ = sp.execute("INSERT INTO foo VALUES(?1)", [1])
        assert_current_sum(1, sp.conn[])

        # Nested savepoint with same name
        with sp.savepoint("my_sp") as sp2:
            sp2.delete_behavior = DeleteBehavior.COMMIT
            _ = sp2.conn[].execute("INSERT INTO foo VALUES(?1)", [2])
            assert_current_sum(3, sp2.conn[])
            sp2.rollback()
            assert_current_sum(1, sp2.conn[])
            _ = sp2.conn[].execute("INSERT INTO foo VALUES(?1)", [4])
            # commit

        assert_current_sum(5, sp.conn[])
        sp.rollback()

        # Another nested savepoint with IGNORE
        with sp.savepoint("my_sp") as sp3:
            sp3.delete_behavior = DeleteBehavior.IGNORE
            _ = sp3.conn[].execute("INSERT INTO foo VALUES(?1)", [8])
            # ignore

        assert_current_sum(8, sp.conn[])
        sp.commit()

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

        # Roll back and release on drop, nested in a savepoint with the same name.
        var outer = db.savepoint(String(name))
        with outer.savepoint(String(name)) as inner:
            inner.execute_batch("INSERT INTO foo VALUES(4)")
        assert_current_sum(1, db)
        outer.commit()
        assert_true(db.is_autocommit())


def main() raises:
    run_suite(TestSuite.discover_tests[__functions_in_module()]())
