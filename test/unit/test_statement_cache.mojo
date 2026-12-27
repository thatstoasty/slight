from harness import run_suite
from slight.connection import Connection
from std.testing import TestSuite, assert_equal, assert_false, assert_not_equal, assert_raises, assert_true


def test_cache_reuses_statement() raises:
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE foo(x INTEGER)")
    assert_equal(db.prepared_statement_cache_len(), 0)

    var stmt = db.prepare_cached("INSERT INTO foo(x) VALUES (?)")
    _ = stmt.execute((1,))
    var addr = Int(stmt.stmt.stmt)
    assert_equal(db.prepared_statement_cache_len(), 0)  # Checked out, not idle.
    _ = stmt^
    assert_equal(db.prepared_statement_cache_len(), 1)

    # Surrounding whitespace does not change the key.
    var stmt2 = db.prepare_cached("  INSERT INTO foo(x) VALUES (?)\n")
    assert_equal(Int(stmt2.stmt.stmt), addr)
    assert_equal(db.prepared_statement_cache_len(), 0)
    _ = stmt2.execute((2,))
    _ = stmt2^

    var stmt3 = db.prepare_cached("SELECT SUM(x) FROM foo")
    assert_equal(stmt3.one_column[Int](), 3)
    _ = stmt3^
    assert_equal(db.prepared_statement_cache_len(), 2)


def test_cache_key_survives_repeated_hits() raises:
    var db = Connection.open_in_memory()
    # Hits hand the stored key back and forth, so alternate two statements to check that the keys stay paired.
    var a = Int(db.prepare_cached("SELECT 'first statement, too long to store inline'").stmt.stmt)
    var b = Int(db.prepare_cached("SELECT 'second statement, too long to store inline'").stmt.stmt)
    for _ in range(3):
        var first = db.prepare_cached("\tSELECT 'first statement, too long to store inline' ")
        assert_equal(Int(first.stmt.stmt), a)
        assert_equal(first.one_column[String](), "first statement, too long to store inline")
        _ = first^
        var second = db.prepare_cached("SELECT 'second statement, too long to store inline'\n")
        assert_equal(Int(second.stmt.stmt), b)
        assert_equal(second.one_column[String](), "second statement, too long to store inline")
        _ = second^
    assert_equal(db.prepared_statement_cache_len(), 2)


def test_cached_statement_is_reset_and_cleared() raises:
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE foo(x INTEGER); INSERT INTO foo VALUES (1), (2), (3);")

    # Leave a query half-iterated with a bound parameter.
    var stmt = db.prepare_cached("SELECT x FROM foo WHERE x >= ? ORDER BY x")
    _ = stmt.bind_parameter(2, 1)
    assert_true(stmt.step())
    _ = stmt^

    # The reused statement starts from the beginning with no bindings (NULL matches nothing).
    var stmt2 = db.prepare_cached("SELECT x FROM foo WHERE x >= ? ORDER BY x")
    assert_false(stmt2.step())
    _ = stmt2^

    var stmt3 = db.prepare_cached("SELECT x FROM foo WHERE x >= ? ORDER BY x")
    var rows = stmt3.query((1,))
    var count = 0
    for _ in rows:
        count += 1
    assert_equal(count, 3)


def test_same_sql_checked_out_twice() raises:
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE foo(x INTEGER); INSERT INTO foo VALUES (1);")

    var a = db.prepare_cached("SELECT x FROM foo")
    var b = db.prepare_cached("SELECT x FROM foo")
    assert_not_equal(Int(a.stmt.stmt), Int(b.stmt.stmt))
    assert_equal(a.one_column[Int](), 1)
    assert_equal(b.one_column[Int](), 1)
    _ = a^
    _ = b^
    # The second one returned replaces the first.
    assert_equal(db.prepared_statement_cache_len(), 1)


def test_capacity_eviction_and_flush() raises:
    var db = Connection.open_in_memory()
    db.set_prepared_statement_cache_capacity(2)

    _ = db.prepare_cached("SELECT 1")
    _ = db.prepare_cached("SELECT 2")
    _ = db.prepare_cached("SELECT 3")
    assert_equal(db.prepared_statement_cache_len(), 2)

    # "SELECT 1" was least recently used and got evicted; the others are still cached.
    var two = db.prepare_cached("SELECT 2")
    assert_equal(db.prepared_statement_cache_len(), 1)
    _ = two^

    db.set_prepared_statement_cache_capacity(1)
    assert_equal(db.prepared_statement_cache_len(), 1)

    db.flush_prepared_statement_cache()
    assert_equal(db.prepared_statement_cache_len(), 0)

    # Capacity zero disables caching.
    db.set_prepared_statement_cache_capacity(0)
    _ = db.prepare_cached("SELECT 1")
    assert_equal(db.prepared_statement_cache_len(), 0)


def test_discard_and_plain_prepare_are_not_cached() raises:
    var db = Connection.open_in_memory()
    var stmt = db.prepare_cached("SELECT 1")
    stmt^.discard()
    assert_equal(db.prepared_statement_cache_len(), 0)

    _ = db.prepare("SELECT 1")
    assert_equal(db.prepared_statement_cache_len(), 0)


def test_cached_statement_survives_schema_change() raises:
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE foo(x INTEGER); INSERT INTO foo VALUES (1);")
    var stmt = db.prepare_cached("SELECT * FROM foo")
    assert_equal(stmt.column_count(), 1)
    _ = stmt^

    db.execute_batch("ALTER TABLE foo ADD COLUMN y INTEGER")
    var stmt2 = db.prepare_cached("SELECT * FROM foo")
    _ = stmt2.step()
    assert_equal(stmt2.column_count(), 2)


def test_prepare_cached_errors() raises:
    var db = Connection.open_in_memory()
    with assert_raises():
        _ = db.prepare_cached("SELECT 1; SELECT 2")
    with assert_raises():
        _ = db.prepare_cached("   ")
    with assert_raises():
        _ = db.prepare_cached("SELECT * FROM missing")
    assert_equal(db.prepared_statement_cache_len(), 0)


def test_close_with_cached_statements() raises:
    var db = Connection.open_in_memory()
    _ = db.prepare_cached("SELECT 1")
    _ = db.prepare_cached("SELECT 2")
    assert_equal(db.prepared_statement_cache_len(), 2)
    # Closing must finalize the cached statements first, or sqlite3_close fails with SQLITE_BUSY and aborts.
    _ = db^.close()


def main() raises:
    run_suite(TestSuite.discover_tests[__functions_in_module()]())
