from harness import run_suite
from slight.bind import BindIndex  # Brings the BindIndex extensions (`.bind_idx()`) for Int and String into scope.
from slight.connection import Connection
from slight.row import Row
from slight.types.to_sql import ToSQL, ToSQLOutput
from slight.types.value import Value
from std.testing import TestSuite, assert_equal, assert_not_equal, assert_raises, assert_true


def test_bind_index_with_int() raises:
    """Test BindIndex with Int type for positional parameter indexing."""
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE test (id INTEGER, name TEXT)")

    var stmt = db.prepare("INSERT INTO test (id, name) VALUES (?1, ?2)")

    # Test that Int.bind_idx returns the correct index
    var index1: Int = 1
    var index2: Int = 2

    assert_equal(index1.bind_idx(stmt), UInt(1))
    assert_equal(index2.bind_idx(stmt), UInt(2))

    # Test with actual execution to verify it works end-to-end
    _ = stmt.execute((42, "test_value"))

    def get_id(r: Row) raises -> Int:
        return r.get[Int](0)

    var result = db.one_row("SELECT id FROM test WHERE name = 'test_value'", get_id)
    assert_equal(result, 42)


def test_bind_index_with_string() raises:
    """Test BindIndex with String type for named parameter indexing."""
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE test (id INTEGER, name TEXT)")

    var stmt = db.prepare("INSERT INTO test (id, name) VALUES (:id, :name)")

    # Test that String.bind_idx returns the correct index for valid parameter names
    var param_id = ":id"
    var param_name = ":name"

    var id_index = param_id.bind_idx(stmt)
    var name_index = param_name.bind_idx(stmt)

    # Indices should be valid (non-zero, 1-based)
    assert_true(id_index > 0)
    assert_true(name_index > 0)
    assert_not_equal(id_index, name_index)

    # Test with actual execution using named parameters
    _ = stmt.execute({":id": "123", ":name": "hello"})

    def get_name(r: Row) raises -> String:
        return r.get[String](1)

    var result = db.one_row("SELECT * FROM test WHERE id = 123", get_name)
    assert_equal(result, "hello")


def test_bind_index_with_string_invalid_name() raises:
    """Test BindIndex with String type raises error for invalid parameter name."""
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE test (id INTEGER)")

    var stmt = db.prepare("INSERT INTO test (id) VALUES (:id)")

    var invalid_param = ":nonexistent"

    with assert_raises(contains="invalid parameter name"):
        _ = invalid_param.bind_idx(stmt)


def test_bind_index_with_string_slice() raises:
    """Test BindIndex with StringSpan type for named parameter indexing."""
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE test (value INTEGER, label TEXT)")

    var stmt = db.prepare("INSERT INTO test (value, label) VALUES (:value, :label)")

    # Test that StringSpan.bind_idx returns the correct index for valid parameter names
    var param_value = ":value"
    var param_label = ":label"

    var value_index = StringSpan(param_value).bind_idx(stmt)
    var label_index = StringSpan(param_label).bind_idx(stmt)

    # Indices should be valid (non-zero, 1-based)
    assert_true(value_index > 0)
    assert_true(label_index > 0)
    assert_not_equal(value_index, label_index)


def test_bind_index_with_string_slice_invalid_name() raises:
    """Test BindIndex with StringSpan type raises error for invalid parameter name."""
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE test (id INTEGER)")

    var stmt = db.prepare("INSERT INTO test (id) VALUES (:id)")

    var invalid_param = ":missing"

    with assert_raises(contains="invalid parameter name"):
        _ = StringSpan(invalid_param).bind_idx(stmt)


def test_bind_index_with_different_param_prefixes() raises:
    """Test BindIndex with different SQLite parameter prefixes (:, @, $)."""
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE test (a INTEGER, b INTEGER, c INTEGER)")

    # SQLite supports different parameter prefixes
    var stmt = db.prepare("INSERT INTO test (a, b, c) VALUES (:a, @b, $c)")

    var param_a = ":a"
    var param_b = "@b"
    var param_c = "$c"

    var a_index = param_a.bind_idx(stmt)
    var b_index = param_b.bind_idx(stmt)
    var c_index = param_c.bind_idx(stmt)

    # All should have valid indices
    assert_true(a_index > 0)
    assert_true(b_index > 0)
    assert_true(c_index > 0)

    # All indices should be different
    assert_not_equal(a_index, b_index)
    assert_not_equal(b_index, c_index)
    assert_not_equal(a_index, c_index)


def test_bind_index_int_zero_and_negative() raises:
    """Test BindIndex with Int for edge cases like zero and large values."""
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE test (id INTEGER)")

    var stmt = db.prepare("INSERT INTO test (id) VALUES (?1)")

    # Test zero index (SQLite uses 1-based indexing, 0 is typically invalid)
    var index_zero: Int = 0
    assert_equal(index_zero.bind_idx(stmt), UInt(0))

    # Test larger index
    var index_large: Int = 100
    assert_equal(index_large.bind_idx(stmt), UInt(100))


def test_bind_index_string_vs_string_slice_consistency() raises:
    """Test that String and StringSpan return consistent indices for the same parameter."""
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE test (x INTEGER, y TEXT)")

    var stmt = db.prepare("SELECT * FROM test WHERE x = :x AND y = :y")
    var param_x= ":x"
    var param_y = ":y"

    # Both should return the same index for the same parameter name
    assert_equal(param_x.bind_idx(stmt), StringSpan(param_x).bind_idx(stmt))
    assert_equal(param_y.bind_idx(stmt), StringSpan(param_y).bind_idx(stmt))


# ===----------------------------------------------------------------------=== #
# Owned `Value` output: a ToSQL type whose representation must be computed
# ===----------------------------------------------------------------------=== #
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
        elif self.kind == 3:
            return Value.text(String("computed"))
        return Value.blob([Byte(1), Byte(2)])



def test_bind_owned_value() raises:
    """A `ToSQL` type returning an owned `Value` binds every storage class."""
    var db = Connection.open_in_memory()
    comptime sql = "SELECT typeof(?1) || ':' || quote(?1)"
    assert_equal(db.one_column[String](sql, (Computed(0),)), "null:NULL")
    assert_equal(db.one_column[String](sql, (Computed(1),)), "integer:42")
    assert_equal(db.one_column[String](sql, (Computed(2),)), "real:1.5")
    assert_equal(db.one_column[String](sql, (Computed(3),)), "text:'computed'")
    assert_equal(db.one_column[String](sql, (Computed(4),)), "blob:X'0102'")


def main() raises:
    run_suite(TestSuite.discover_tests[__functions_in_module()]())
    # var suite = TestSuite()
    # suite.test[test_insert_bytes]()
    # suite^.run()
