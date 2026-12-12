from slight.pragma import Sql, is_identifier
from std.testing import TestSuite, assert_equal, assert_false, assert_not_equal, assert_raises, assert_true

from slight import Connection, Row
from slight.types.to_sql import ToSQL, ToSQLOutput
from slight.types.value import Value


def test_pragma_query_value() raises:
    """Test querying a single value from a pragma."""
    var db = Connection.open_in_memory()
    
    def get_int(r: Row) raises -> Int:
        return r.get[Int](0)
    
    var user_version = db.pragma_query_value("user_version", get_int)
    assert_equal(user_version, 0)


def test_pragma_query_no_schema() raises:
    """Test querying pragma without schema name."""
    var db = Connection.open_in_memory()
    var user_version: Int = -1

    def set_version(r: Row) raises {mut user_version}:
        user_version = r.get[Int](0)

    db.pragma_query(None, "user_version", set_version)
    assert_equal(user_version, 0)


def test_pragma_query_with_schema() raises:
    """Test querying pragma with schema name."""
    var db = Connection.open_in_memory()
    var user_version: Int = -1

    def set_version(r: Row) raises {mut user_version}:
        user_version = r.get[Int](0)

    db.pragma_query("main", "user_version", set_version)
    assert_equal(user_version, 0)


def test_pragma() raises:
    """Test pragma with argument (table_info)."""
    var db = Connection.open_in_memory()
    var columns = List[String]()

    def collect_column(r: Row) raises {mut columns}:
        columns.append(r.get[String](1))

    db.pragma("table_info", "sqlite_master", collect_column)
    assert_equal(len(columns), 5)


def test_pragma_callback_error_is_wrapped() raises:
    """An error raised by the callback surfaces as a `RowTransformError`."""
    var db = Connection.open_in_memory()

    def fail(r: Row) raises:
        raise Error("boom")

    with assert_raises(contains="boom"):
        db.pragma_query(None, "user_version", fail)


def test_pragma_func() raises:
    """Test using PRAGMA function syntax."""
    var db = Connection.open_in_memory()
    var table_info = db.prepare("SELECT * FROM pragma_table_info(?1)")
    var columns = List[String]()
    
    var rows = table_info.query(["sqlite_master"])
    for row in rows:
        var column = row.get[String](1)
        columns.append(column)
    
    assert_equal(len(columns), 5)


def test_pragma_update() raises:
    """Test updating a pragma value."""
    var db = Connection.open_in_memory()
    db.pragma_update("user_version", 1)
    
    # Verify the update worked
    def get_int(r: Row) raises -> Int:
        return r.get[Int](0)
    
    var user_version = db.pragma_query_value("user_version", get_int)
    assert_equal(user_version, 1)


def test_pragma_update_and_check() raises:
    """Test updating a pragma and checking the returned value."""
    var db = Connection.open_in_memory()
    
    def get_string(r: Row) raises -> String:
        return r.get[String](0)
    
    var journal_mode = db.pragma_update_and_check(
        "journal_mode", "OFF"
    , get_string)
    # Result may be "off" or "memory" depending on SQLite version and build
    assert_true(
        journal_mode == "off" or journal_mode == "memory",
        String(t"Unexpected journal mode: {journal_mode}")
    )
    
    # Second call to ensure consistency
    var mode2 = db.pragma_update_and_check(
        "journal_mode", "OFF"
    , get_string)
    assert_true(
        mode2 == "off" or mode2 == "memory",
        String(t"Unexpected journal mode: {mode2}")
    )


def test_is_identifier() raises:
    """Test identifier validation."""
    assert_true(is_identifier("full"))
    assert_true(is_identifier("r2d2"))
    assert_false(is_identifier("sp ce"))
    assert_false(is_identifier("semi;colon"))
    assert_false(is_identifier(""))


def test_double_quote() raises:
    """Test double quote escaping in schema names."""
    var sql = Sql()
    sql.push_schema("schema\";--")
    var result = String(sql)
    assert_equal(result, "\"schema\"\";--\"")


def test_wrap_and_escape() raises:
    """Test string literal escaping."""
    var sql = Sql()
    sql.push_string_literal("value'; --")
    var result = String(sql)
    assert_equal(result, "'value''; --'")


def test_locking_mode() raises:
    """Test setting locking mode pragma."""
    var db = Connection.open_in_memory()
    # TODO: Pragma returns a result set sometimes which causes execute_batch to throw
    db.pragma_update("locking_mode", "exclusive")
    
    # Verify it was set
    def get_string(r: Row) raises -> String:
        return r.get[String](0)
    
    var mode = db.pragma_query_value("locking_mode", get_string)
    assert_equal(mode, "exclusive")


def test_sql_builder_keyword() raises:
    """Test SQL builder keyword validation."""
    var sql = Sql()
    
    # Valid keyword should work
    sql.push_keyword("PRAGMA")
    assert_equal(String(sql), "PRAGMA")
    
    # Invalid keyword should raise
    var sql2 = Sql()
    with assert_raises(contains="InvalidPragmaKeywordError"):
        sql2.push_keyword("INVALID KEYWORD")
    
    # Empty keyword should raise
    var sql3 = Sql()
    with assert_raises(contains="InvalidPragmaKeywordError"):
        sql3.push_keyword("")


def test_sql_builder_pragma() raises:
    """Test building PRAGMA statements."""
    var sql = Sql()
    sql.push_pragma("user_version")
    assert_equal(String(sql), "PRAGMA user_version")
    
    # With schema name
    var sql2 = Sql()
    sql2.push_pragma("user_version", "main")
    assert_equal(String(sql2), "PRAGMA main.user_version")


def test_sql_builder_value() raises:
    """Test pushing different value types."""
    var sql = Sql()
    sql.push_int(42)
    assert_equal(String(sql), "42")
    
    var sql2 = Sql()
    sql2.push_real(3.14)
    var result = String(sql2)
    assert_true(result.startswith("3.14"))
    
    var sql3 = Sql()
    sql3.push_string_literal("hello")
    assert_equal(String(sql3), "'hello'")


def test_sql_builder_complete_statement() raises:
    """Test building a complete PRAGMA statement with value."""
    var sql = Sql()
    sql.push_pragma("user_version")
    sql.push_equal_sign()
    sql.push_int(5)
    assert_equal(String(sql), "PRAGMA user_version=5")


def test_identifier_edge_cases() raises:
    """Test edge cases for identifier validation."""
    # Valid identifiers
    assert_true(is_identifier("_underscore"))
    assert_true(is_identifier("UPPERCASE"))
    assert_true(is_identifier("lowercase"))
    assert_true(is_identifier("Mixed_Case123"))
    assert_true(is_identifier("a$1"))  # `$` may continue an identifier
    # Non-ASCII characters are multi-byte in UTF-8 but valid anywhere in an identifier.
    assert_true(is_identifier("café"))
    assert_true(is_identifier("über"))
    assert_true(is_identifier("日本"))

    # Invalid identifiers
    assert_false(is_identifier("123start"))  # Can't start with digit
    assert_false(is_identifier("has space"))
    assert_false(is_identifier("has-dash"))
    assert_false(is_identifier("has.dot"))
    assert_false(is_identifier("$start"))  # `$` can't start one


# def test_pragma_with_int_value() raises:
#     """Test pragma with integer parameter."""
#     var db = Connection.open_in_memory()
#     var columns = List[String]()
    
#     def collect_column(r: Row) raises:
#         var column = r.get[String](1)
#         columns.append(column)
    
#     # Create a test table first
#     db.execute_batch("CREATE TABLE test (id INTEGER, name TEXT)")
    
#     # Query table info using pragma with string parameter
#     db.pragma[collect_column](None, "table_info", "test")
#     assert_equal(len(columns), 2)


@fieldwise_init
struct Computed(Copyable, Movable):
    """Returns an owned `Value` of the storage class selected by `kind`."""

    var kind: Int


__extension Computed(ToSQL):
    def to_sql[ref_origin: ImmOrigin, //](ref[ref_origin] self) -> ToSQLOutput[ref_origin]:
        if self.kind == 0:
            return Value()
        elif self.kind == 1:
            return Value.integer(42)
        elif self.kind == 2:
            return Value.real(1.5)
        return Value.text(String("it's"))


def test_sql_builder_owned_value() raises:
    """Owned `Value` pragma values render as literals; NULL is rejected."""
    var int_sql = Sql()
    int_sql.push_value(Computed(1))
    assert_equal(String(int_sql), "42")

    var real_sql = Sql()
    real_sql.push_value(Computed(2))
    assert_equal(String(real_sql), "1.5")

    var text_sql = Sql()
    text_sql.push_value(Computed(3))
    assert_equal(String(text_sql), "'it''s'")

    var null_sql = Sql()
    with assert_raises(contains="InvalidPragmaValueError"):
        null_sql.push_value(Computed(0))

    var db = Connection.open_in_memory()
    db.pragma_update("user_version", Computed(1))

    def get_int(r: Row) raises -> Int:
        return r.get[Int](0)

    assert_equal(db.pragma_query_value("user_version", get_int), 42)


def main() raises:
    TestSuite.discover_tests[__functions_in_module()]().run()
