"""Tests for how `SlightError` groups errors, and for the `sqlite_error()` / `code()` helpers."""

from harness import run_suite
from slight.connection import Connection
from slight.error import BindError, ColumnError, PrepareError, SlightError, SqliteCallError
from slight.result import SqliteResult
from slight.row import Row
from slight.statement import Statement
from std.testing import TestSuite, assert_equal, assert_false, assert_true


def _db() raises -> Connection:
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE t(x INTEGER UNIQUE, y TEXT); INSERT INTO t VALUES (1, 'a');")
    return db^


def _get_int(row: Row) raises -> Int:
    return row.get[Int](0)


def _prepare_error(mut db: Connection, sql: String) -> Optional[PrepareError]:
    try:
        _ = db.prepare(sql)
    except e:
        return e^
    return None


def _execute_error[P: AnyType](mut db: Connection, sql: String, params: P = ()) -> Optional[SlightError]:
    try:
        _ = db.execute(sql, params)
    except e:
        return e^
    return None


def _one_row_error(mut db: Connection, sql: String) -> Optional[SlightError]:
    try:
        _ = db.one_row(sql, _get_int)
    except e:
        return e^
    return None


def _statement_one_row_error(mut db: Connection, sql: String) -> Optional[SlightError]:
    try:
        var stmt = db.prepare(sql)
        _ = stmt.one_row(_get_int)
    except e:
        return e^
    return None


def _get_error[I: AnyType](row: Row, idx: I) -> Optional[ColumnError]:
    try:
        _ = row.get[Int](idx)
    except e:
        return e^
    return None


def test_prepare_errors_are_grouped() raises:
    var db = _db()
    var error = _prepare_error(db, "SELCT 1")
    assert_true(Bool(error), "prepared invalid SQL")
    match error.value():
        case .sql_input(input):
            assert_equal(input.offset, 0)
        case _:
            raise Error(t"expected PrepareError.sql_input, got {error.value()}")
    assert_equal(error.value().sqlite_error().value().code, SqliteResult.ERROR)

    # SQLite reports no offset for an unknown table, so it stays a plain SQLite error.
    error = _prepare_error(db, "SELECT * FROM missing")
    assert_true(Bool(error), "prepared SQL for a missing table")
    match error.value():
        case .sqlite(_):
            pass
        case _:
            raise Error(t"expected PrepareError.sqlite, got {error.value()}")


def test_nested_match_through_slight_error() raises:
    var db = _db()
    var error = _execute_error(db, "SELCT 1")
    assert_true(Bool(error), "executed invalid SQL")
    match error.value():
        case .prepare(.sql_input(input)):
            assert_equal(input.sql, "SELCT 1")
        case _:
            raise Error(t"expected SlightError.prepare(.sql_input), got {error.value()}")


def test_code_finds_constraint_violation() raises:
    var db = _db()
    var error = _execute_error(db, "INSERT INTO t VALUES (1, 'b')")
    assert_true(Bool(error), "inserted a duplicate")
    assert_equal(error.value().code().value(), SqliteResult.CONSTRAINT_UNIQUE)
    assert_true(Bool(error.value().sqlite_error()))


def test_bind_errors_are_grouped() raises:
    var db = _db()
    var error = _execute_error(db, "INSERT INTO t VALUES (?1, ?2)", [Int64(2)])
    assert_true(Bool(error), "bound too few parameters")
    match error.value():
        case .bind(.parameter_count(count)):
            assert_equal(count.given, 1)
            assert_equal(count.expected, 2)
        case _:
            raise Error(t"expected SlightError.bind(.parameter_count), got {error.value()}")
    # slight detected this itself, so there is no SQLite error behind it.
    assert_false(Bool(error.value().code()))


def test_row_get_raises_column_error() raises:
    var db = _db()
    var stmt = db.prepare("SELECT x FROM t")
    var rows = stmt.query()
    var row = rows.next().value()
    var error = _get_error(row, 5)
    assert_true(Bool(error), "read a missing column")
    match error.value():
        case .invalid_index(index):
            assert_equal(index.index, 5)
        case _:
            raise Error(t"expected ColumnError.invalid_index, got {error.value()}")
    error = _get_error(row, "nope")
    assert_true(Bool(error), "read a missing column name")
    match error.value():
        case .invalid_name(_):
            pass
        case _:
            raise Error(t"expected ColumnError.invalid_name, got {error.value()}")


def test_no_rows_is_a_query_error() raises:
    var db = _db()
    var error = _one_row_error(db, "SELECT x FROM t WHERE x = 99")
    assert_true(Bool(error), "returned a row")
    match error.value():
        case .query(.no_rows(_)):
            pass
        case _:
            raise Error(t"expected SlightError.query(.no_rows), got {error.value()}")



def test_more_than_one_row_is_a_query_error() raises:
    var db = _db()
    _ = db.execute("INSERT INTO t VALUES (2, 'b')")
    var error = _one_row_error(db, "SELECT x FROM t")
    assert_true(Bool(error), "returned only the first row")
    match error.value():
        case .query(.more_than_one_row(_)):
            pass
        case _:
            raise Error(t"expected SlightError.query(.more_than_one_row), got {error.value()}")

    # Exactly one row is still fine, from the connection and from a statement.
    assert_equal(db.one_row("SELECT x FROM t WHERE x = 2", _get_int), 2)
    error = _statement_one_row_error(db, "SELECT x FROM t ORDER BY x")
    assert_true(Bool(error), "Statement.one_row returned only the first row")
    match error.value():
        case .query(.more_than_one_row(_)):
            pass
        case _:
            raise Error(t"expected SlightError.query(.more_than_one_row), got {error.value()}")


def _column_metadata_error(mut db: Connection) -> Optional[SqliteCallError]:
    try:
        _ = db.column_metadata("missing", "x")
    except e:
        return e^
    return None


def _query_error(mut stmt: Statement) -> Optional[BindError]:
    try:
        _ = stmt.query([Int64(1), Int64(2)])
    except e:
        return e^
    return None


def test_sqlite_call_error_unwraps_into_slight_error() raises:
    var db = _db()
    var error = _column_metadata_error(db)
    assert_true(Bool(error), "read metadata for a missing table")
    match error.value():
        case .sqlite(e):
            assert_equal(e.code, SqliteResult.ERROR)
        case _:
            raise Error(t"expected SqliteCallError.sqlite, got {error.value()}")
    # No extra level: it becomes `SlightError.sqlite`, the same as any other SQLite error.
    var slight = SlightError(error.value().copy())
    match slight:
        case .sqlite(_):
            pass
        case _:
            raise Error(t"expected SlightError.sqlite, got {slight}")
    assert_equal(slight.code().value(), SqliteResult.ERROR)


def test_statement_query_raises_bind_error() raises:
    var db = _db()
    var stmt = db.prepare("SELECT ?1")
    var error = _query_error(stmt)
    assert_true(Bool(error), "bound too many parameters")
    match error.value():
        case .parameter_count(count):
            assert_equal(count.given, 2)
        case _:
            raise Error(t"expected BindError.parameter_count, got {error.value()}")


def main() raises:
    run_suite(TestSuite.discover_tests[__functions_in_module()]())
