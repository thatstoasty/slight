"""Tests for statement and connection introspection: parameter names, column declared types and
sources, `db_config`, transaction state, attached databases, memory, and the library version."""

from harness import run_suite
from slight.config import DbConfig
from slight.connection import Connection
from slight.error import SlightError
from slight.result import SqliteResult
from slight.sqlite3.types import MutExternalPointer
from slight.transaction import TransactionBehavior, TransactionState
from slight.version import version, version_number
from std import tempfile
from std.pathlib import Path
from std.testing import TestSuite, assert_equal, assert_false, assert_raises, assert_true


def _db() raises -> Connection:
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE users (id INTEGER PRIMARY KEY, name VARCHAR(20), score REAL)")
    return db^


def test_parameter_name() raises:
    var db = _db()
    var stmt = db.prepare("SELECT * FROM users WHERE id = :id OR name = @name OR score = ?5 OR 1 = ?")
    assert_equal(stmt.parameter_name(1).value(), ":id")
    assert_equal(stmt.parameter_name(2).value(), "@name")
    assert_equal(stmt.parameter_name(5).value(), "?5")
    assert_true(stmt.parameter_name(3) is None)  # The gap before ?5 is unnamed.
    assert_true(stmt.parameter_name(6) is None)  # A plain `?` has no name.
    assert_true(stmt.parameter_name(99) is None)


def test_column_decltype() raises:
    var db = _db()
    var stmt = db.prepare("SELECT name, score AS s, count(*) FROM users")
    assert_equal(stmt.column_decltype(0).value(), "VARCHAR(20)")
    assert_equal(stmt.column_decltype(1).value(), "REAL")
    assert_true(stmt.column_decltype(2) is None)
    with assert_raises(contains="column"):
        _ = stmt.column_decltype(3)


def test_column_source() raises:
    var db = _db()
    var stmt = db.prepare("SELECT u.name AS who, 1 + 1 FROM users AS u")
    var source = stmt.column_source(0).value().copy()
    assert_equal(source.database, "main")
    assert_equal(source.table, "users")
    assert_equal(source.column, "name")  # The table column, not the `who` alias.
    assert_true(stmt.column_source(1) is None)


def test_db_config_foreign_keys() raises:
    var db = _db()
    db.execute_batch("CREATE TABLE posts (user_id INTEGER REFERENCES users(id))")
    assert_false(db.db_config(DbConfig.ENABLE_FKEY))
    db.execute_batch("INSERT INTO posts VALUES (42)")  # Not enforced yet.

    assert_true(db.set_db_config(DbConfig.ENABLE_FKEY, True))
    assert_true(db.db_config(DbConfig.ENABLE_FKEY))
    with assert_raises(contains="FOREIGN KEY"):
        db.execute_batch("INSERT INTO posts VALUES (43)")


def test_db_config_defensive() raises:
    var db = _db()
    db.execute_batch("PRAGMA writable_schema = ON")
    db.execute_batch("UPDATE sqlite_schema SET sql = sql")  # Allowed without defensive mode.
    assert_true(db.set_db_config(DbConfig.DEFENSIVE, True))
    # Defensive mode blocks direct writes to the schema table, even with writable_schema on.
    with assert_raises():
        db.execute_batch("UPDATE sqlite_schema SET sql = sql")
    assert_false(db.set_db_config(DbConfig.DEFENSIVE, False))


def test_db_config_unknown_option_raises() raises:
    var db = _db()
    with assert_raises():
        _ = db.db_config(DbConfig(9999))


def test_transaction_state() raises:
    var db = _db()
    assert_equal(db.transaction_state(), TransactionState.none)
    db.execute_batch("BEGIN; SELECT * FROM users;")
    assert_equal(db.transaction_state(), TransactionState.read)
    db.execute_batch("INSERT INTO users (name) VALUES ('ann')")
    assert_equal(db.transaction_state(String("main")), TransactionState.write)
    assert_equal(db.transaction_state(String("temp")), TransactionState.none)
    db.execute_batch("COMMIT")
    assert_equal(db.transaction_state(), TransactionState.none)
    with assert_raises(contains="unknown database"):
        _ = db.transaction_state(String("nope"))


def test_attached_databases() raises:
    var db = _db()
    db.execute_batch("ATTACH ':memory:' AS aux")
    assert_equal(db.db_name(0).value(), "main")
    assert_equal(db.db_name(1).value(), "temp")
    assert_equal(db.db_name(2).value(), "aux")
    assert_true(db.db_name(3) is None)
    assert_true(db.db_name(-1) is None)
    assert_false(db.is_read_only())
    assert_false(db.is_read_only("aux"))
    with assert_raises():
        _ = db.is_read_only("nope")


def test_memory_management() raises:
    var db = _db()
    db.execute_batch("INSERT INTO users (name) VALUES ('ann'), ('bob')")
    db.release_memory()
    db.execute_batch("BEGIN; INSERT INTO users (name) VALUES ('cat');")
    db.cache_flush()
    db.execute_batch("COMMIT")
    var stmt = db.prepare("SELECT count(*) FROM users")
    assert_equal(stmt.one_column[Int](), 3)


def test_version() raises:
    var v = version()
    var parts = v.split(".")
    assert_equal(len(parts), 3)
    var n = version_number()
    assert_equal(n, Int(parts[0]) * 1_000_000 + Int(parts[1]) * 1000 + Int(parts[2]))
    assert_true(n >= 3_000_000)



def _prepare_error(mut db: Connection, sql: String) -> Optional[SlightError]:
    try:
        _ = db.prepare(sql)
    except e:
        return SlightError(e^)
    return None


def test_sql_input_error_offset() raises:
    var db = _db()
    for sql, offset in [("SELCT 1", 0), ("SELECT nope FROM users", 7)]:
        var error = _prepare_error(db, sql)
        assert_true(Bool(error), "prepared invalid SQL")
        match error.value():
            case .prepare(.sql_input(err)):
                assert_equal(err.offset, offset)
                assert_equal(err.sql, sql)
                assert_true("syntax error" in err.msg or "no such column" in err.msg)
            case _:
                raise Error(t"expected an SQLInputError, got {error.value()}")
    # SQLite gives no position for an unknown table, so that stays a plain SqliteError.
    with assert_raises(contains="no such table"):
        _ = db.prepare("SELECT * FROM missing")


def test_open_with_vfs() raises:
    with tempfile.TemporaryDirectory() as tmp:
        var db = Connection.open(Path(tmp) / "dotfile.db", vfs=String("unix-dotfile"))
        db.execute_batch("CREATE TABLE t (x); INSERT INTO t VALUES (1);")
        var stmt = db.prepare("SELECT count(*) FROM t")
        assert_equal(stmt.one_column[Int](), 1)
    _ = Connection.open_in_memory(vfs=String("memdb"))
    with assert_raises(contains="no such vfs: nope"):
        _ = Connection.open_in_memory(vfs=String("nope"))


def test_set_errmsg() raises:
    var db = _db()
    db.set_errmsg(SqliteResult.BUSY, String("custom message"))
    assert_equal(db.db.error_code(), SqliteResult.BUSY)
    assert_equal(db.error_msg(SqliteResult.BUSY).value(), "custom message")


struct _Tracked(Movable):
    var value: Int
    var drops: MutExternalPointer[Int]

    def __init__(out self, value: Int, drops: MutExternalPointer[Int]):
        self.value = value
        self.drops = drops

    def __deinit__(deinit self):
        self.drops[] += 1


def test_client_data() raises:
    var drops = 0
    var drops_ptr = MutExternalPointer[Int](unsafe_from_address=Int(Pointer(to=drops)))
    var db = _db()
    assert_false(Bool(db.unsafe_client_data[_Tracked]("k")))
    db.set_client_data("k", _Tracked(1, drops_ptr))
    assert_equal(db.unsafe_client_data[_Tracked]("k").value()[].value, 1)
    db.set_client_data("k", _Tracked(2, drops_ptr))  # Replacing destroys the old value.
    assert_equal(drops, 1)
    assert_equal(db.unsafe_client_data[_Tracked]("k").value()[].value, 2)
    db.remove_client_data("k")
    assert_equal(drops, 2)
    assert_false(Bool(db.unsafe_client_data[_Tracked]("k")))
    db.set_client_data("other", _Tracked(3, drops_ptr))
    _ = db^.close()  # Closing destroys what's left.
    assert_equal(drops, 3)


def test_default_transaction_behavior() raises:
    var db = _db()
    var deferred = db.transaction()
    # A deferred transaction holds no lock until it touches the database.
    assert_equal(db.transaction_state(), TransactionState.none)
    deferred.commit()
    db.set_transaction_behavior(TransactionBehavior.immediate)
    var immediate = db.transaction()
    assert_equal(db.transaction_state(), TransactionState.write)
    immediate.commit()


def main() raises:
    run_suite(TestSuite.discover_tests[__functions_in_module()]())
