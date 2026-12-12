from slight.connection import Connection
from slight.enums import DataType
from slight.context import Context
from slight.functions import FunctionFlags
from slight.row import Row
from slight.types.value_ref import ValueRef
from slight.types.to_sql import ToSQL, ToSQLOutput
from slight.types.value import Value
from std.testing import TestSuite, assert_equal, assert_false, assert_not_equal, assert_raises, assert_true


# ===----------------------------------------------------------------------=== #
# Scalar function helpers
# ===----------------------------------------------------------------------=== #


def double_it(mut ctx: Context) raises -> Int64:
    """Return the first argument multiplied by 2."""
    return ctx.get_int64(0) * 2


def add_two(mut ctx: Context) raises -> Float64:
    """Return the sum of the first two arguments as a Float64."""
    return ctx.get_double(0) + ctx.get_double(1)


def greet(mut ctx: Context) raises -> String:
    """Return a greeting string from two text arguments."""
    var name = ctx.get_text(0)
    if not name:
        raise Error("Name cannot be NULL")
    return String(t"Hello, {name.value()}!")


def constant_42(mut ctx: Context) raises -> Int64:
    """Return 42 regardless of arguments (zero-arg function)."""
    return 42


def user_data_adder(mut ctx: Context) raises -> Int64:
    """Add the user_data value (Int64) to the first argument."""
    var user_data = ctx.user_data()
    var offset = user_data.value().unsafe_bitcast[Int64]()[] if user_data else 0
    return ctx.get_int64(0) + offset


struct MoveOnlyPrefix(Movable):
    """User data that is movable but not copyable, and owns heap memory."""

    var prefix: String

    def __init__(out self, var prefix: String):
        self.prefix = prefix^


def prefixed(mut ctx: Context) raises -> String:
    """Prepend the `MoveOnlyPrefix` user data to the first argument."""
    var data = ctx.user_data().value().unsafe_bitcast[MoveOnlyPrefix]()
    var text = ctx.get_text(0)
    return String(t"{data[].prefix}{text.value() if text else StringSpan('')}")


def nullable_double(mut ctx: Context) raises -> Optional[Int64]:
    """Return arg*2 if arg is non-zero, else None (NULL)."""
    var v = ctx.get_int64(0)
    if v == 0:
        return None
    return v * 2


# ===----------------------------------------------------------------------=== #
# Scalar function tests
# ===----------------------------------------------------------------------=== #


def _setup_numbers_table(mut db: Connection) raises:
    """Helper: create a numbers table with values 1-5."""
    db.execute_batch(
        """
        CREATE TABLE numbers (value INTEGER);
        INSERT INTO numbers VALUES (1);
        INSERT INTO numbers VALUES (2);
        INSERT INTO numbers VALUES (3);
        INSERT INTO numbers VALUES (4);
        INSERT INTO numbers VALUES (5);
        """
    )


def test_scalar_int64() raises:
    """Test a scalar function that doubles an integer."""
    var db = Connection.open_in_memory()
    db.create_scalar_function[double_it]("double_it", n_arg=1)

    def get_int(row: Row) raises -> Int64:
        return row.get[Int64](0)

    assert_equal(db.one_row("SELECT double_it(5)", get_int), 10)
    assert_equal(db.one_row("SELECT double_it(-3)", get_int), -6)
    assert_equal(db.one_row("SELECT double_it(0)", get_int), 0)


def test_scalar_float64() raises:
    """Test a scalar function that adds two floats."""
    var db = Connection.open_in_memory()
    db.create_scalar_function[add_two]("add_two", n_arg=2)

    def get_float(row: Row) raises -> Float64:
        return row.get[Float64](0)

    assert_equal(db.one_row("SELECT add_two(1.5, 2.5)", get_float), 4.0)
    assert_equal(db.one_row("SELECT add_two(0.0, 0.0)", get_float), 0.0)


def test_scalar_text() raises:
    """Test a scalar function that returns a greeting string."""
    var db = Connection.open_in_memory()
    db.create_scalar_function[greet]("greet", n_arg=1)

    def get_text(row: Row) raises -> String:
        return row.get[String](0)

    assert_equal(db.one_row("SELECT greet('World')", get_text), "Hello, World!")
    assert_equal(db.one_row("SELECT greet('Mojo')", get_text), "Hello, Mojo!")


def test_scalar_zero_args() raises:
    """Test a scalar function that takes no arguments."""
    var db = Connection.open_in_memory()
    db.create_scalar_function[constant_42]("constant_42", n_arg=0)

    def get_int(row: Row) raises -> Int64:
        return row.get[Int64](0)

    assert_equal(db.one_row("SELECT constant_42()", get_int), 42)


def test_scalar_with_user_data() raises:
    """Test a scalar function that uses user_data."""
    var db = Connection.open_in_memory()
    db.create_scalar_function[user_data_adder](
        "add_offset",
        n_arg=1,
        user_data=Int64(100),
    )

    def get_int(row: Row) raises -> Int64:
        return row.get[Int64](0)

    assert_equal(db.one_row("SELECT add_offset(5)", get_int), 105)
    assert_equal(db.one_row("SELECT add_offset(-50)", get_int), 50)


def test_scalar_with_move_only_user_data() raises:
    """User data only needs to be movable; ownership moves to SQLite, which frees it on replace and close."""
    var db = Connection.open_in_memory()
    var data = MoveOnlyPrefix("hello, ")
    db.create_scalar_function[prefixed]("prefixed", n_arg=1, user_data=data^)

    def get_text(row: Row) raises -> String:
        return row.get[String](0)

    assert_equal(db.one_row("SELECT prefixed('world')", get_text), "hello, world")

    # Re-registering the same name makes SQLite destroy the previous user data.
    db.create_scalar_function[prefixed]("prefixed", n_arg=1, user_data=MoveOnlyPrefix("bye, "))
    assert_equal(db.one_row("SELECT prefixed('world')", get_text), "bye, world")


# CRASHING
# def test_scalar_nullable_result() raises:
#     """Test a scalar function that can return NULL."""
#     var db = Connection.open_in_memory()
#     db.create_scalar_function[nullable_double]("nullable_double", n_arg=1)

#     def get_optional_int(row: Row) raises -> Optional[Int64]:
#         return row.get[Optional[Int64]](0)

#     var result = db.one_row("SELECT nullable_double(3)", get_optional_int)
#     assert_true(result)
#     assert_equal(result.value(), 6)

#     var null_result = db.one_row("SELECT nullable_double(0)", get_optional_int)
#     assert_false(null_result)


def test_scalar_used_in_where_clause() raises:
    """Test a scalar function used inside a WHERE clause."""
    var db = Connection.open_in_memory()
    _setup_numbers_table(db)
    db.create_scalar_function[double_it]("double_it", n_arg=1)

    def get_int(row: Row) raises -> Int64:
        return row.get[Int64](0)

    # double_it(value) > 6 means value > 3, so values 4 and 5 match
    var stmt = db.prepare("SELECT value FROM numbers WHERE double_it(value) > 6 ORDER BY value")
    var results = List[Int64]()
    for row in stmt.query():
        results.append(row.get[Int64](0))

    assert_equal(len(results), 2)
    assert_equal(results[0], 4)
    assert_equal(results[1], 5)


def test_scalar_multiple_functions() raises:
    """Test registering multiple scalar functions on the same connection."""
    var db = Connection.open_in_memory()
    db.create_scalar_function[double_it]("double_it", n_arg=1)
    db.create_scalar_function[constant_42]("constant_42", n_arg=0)

    def get_int(row: Row) raises -> Int64:
        return row.get[Int64](0)

    # Use both in one query
    assert_equal(
        db.one_row("SELECT double_it(constant_42())", get_int),
        84,
    )

def test_remove_function() raises:
    """Test a scalar function that doubles an integer."""
    var db = Connection.open_in_memory()
    db.create_scalar_function[double_it]("double_it", n_arg=1)

    def get_int(row: Row) raises -> Int64:
        return row.get[Int64](0)
    
    db.remove_function("double_it", n_arg=1)
    with assert_raises(contains="no such function: double_it"):
        _ = db.one_row("SELECT double_it(5)", get_int)


def my_concat(mut ctx: Context) raises -> String:
    """Concatenate all string arguments into a single string."""
    var ret = ""
    for idx in range(len(ctx)):
        var arg = ctx.get_text(idx)
        if not arg:
            raise Error("All arguments to my_concat must be non-NULL")
        ret.write(arg.value())
    return ret^


def test_varargs_function() raises:
    """Test a scalar function that accepts a variable number of arguments."""
    var db = Connection.open_in_memory()
    db.create_scalar_function[my_concat]("my_concat", n_arg=-1)

    def get_text(row: Row) raises -> String:
        return row.get[String](0)

    assert_equal(db.one_row("SELECT my_concat()", get_text), "")
    assert_equal(db.one_row("SELECT my_concat('one', 'two')", get_text), "onetwo")
    assert_equal(db.one_row("SELECT my_concat('a', 'b', 'c')", get_text), "abc")


def blob_len(mut ctx: Context) raises -> Int:
    """Return the length of a blob argument, or 0 if NULL."""
    match ctx.get_raw(0):
        case .blob(value):
            return len(value)
        case _:
            return 0


def test_blob() raises:
    """Test a scalar function that returns the byte-length of a BLOB argument."""
    var db = Connection.open_in_memory()
    db.create_scalar_function[blob_len]("test_len", n_arg=1)

    def get_int(row: Row) raises -> Int:
        return row.get[Int](0)

    # X'53514C697465' is the hex encoding of "SQLite" (6 bytes)
    assert_equal(db.one_row("SELECT test_len(X'53514C697465')", get_int), 6)
    # Empty blob
    assert_equal(db.one_row("SELECT test_len(X'')", get_int), 0)
    # NULL
    assert_equal(db.one_row("SELECT test_len(NULL)", get_int), 0)


def blob_len_or_minus_one(mut ctx: Context) raises -> Int:
    """Return the byte length of a blob argument, or -1 if it is NULL."""
    var blob = ctx.get_blob(0)
    if not blob:
        return -1
    return len(blob.value())


def test_empty_blob_argument_is_not_null() raises:
    """An empty BLOB argument is a zero-length blob, not NULL (SQLite returns a NULL pointer for both)."""
    var db = Connection.open_in_memory()
    db.create_scalar_function[blob_len_or_minus_one]("blob_len", n_arg=1)

    def get_int(row: Row) raises -> Int:
        return row.get[Int](0)

    assert_equal(db.one_row("SELECT blob_len(X'0102')", get_int), 2)
    assert_equal(db.one_row("SELECT blob_len(X'')", get_int), 0)
    assert_equal(db.one_row("SELECT blob_len(zeroblob(0))", get_int), 0)
    assert_equal(db.one_row("SELECT blob_len(NULL)", get_int), -1)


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



def computed(mut ctx: Context) raises -> Computed:
    """Return an owned `Value` of the storage class named by the first argument."""
    return Computed(Int(ctx.get_int64(0)))


def test_scalar_owned_value_result() raises:
    """A scalar function result of an owned `Value` sets every storage class."""
    var db = Connection.open_in_memory()
    db.create_scalar_function[computed]("computed", n_arg=1)

    comptime sql = "SELECT typeof(computed(?1)) || ':' || quote(computed(?1))"
    assert_equal(db.one_column[String](sql, (0,)), "null:NULL")
    assert_equal(db.one_column[String](sql, (1,)), "integer:42")
    assert_equal(db.one_column[String](sql, (2,)), "real:1.5")
    assert_equal(db.one_column[String](sql, (3,)), "text:'computed'")
    assert_equal(db.one_column[String](sql, (4,)), "blob:X'0102'")


def arg_type_code(mut ctx: Context) raises -> Int64:
    """Return the `SQLITE_*` datatype code of the first argument, after checking the enum round-trips."""
    var data_type = ctx.get_value_type(0)
    if DataType(data_type.code()) != data_type:
        raise Error("DataType code did not round-trip")
    return Int64(data_type.code())


def test_scalar_value_type() raises:
    """`get_value_type` maps each SQLite datatype to the matching `DataType` case."""
    var db = Connection.open_in_memory()
    db.create_scalar_function[arg_type_code]("arg_type_code", n_arg=1)

    comptime sql = "SELECT arg_type_code(?1)"
    assert_equal(db.one_column[Int64](sql, (Int64(1),)), Int64(DataType.integer.code()))
    assert_equal(db.one_column[Int64](sql, (Float64(1.5),)), Int64(DataType.float.code()))
    assert_equal(db.one_column[Int64](sql, ("a",)), Int64(DataType.text.code()))
    assert_equal(db.one_column[Int64](sql, (List[Byte]([Byte(1)]),)), Int64(DataType.blob.code()))
    assert_equal(db.one_column[Int64]("SELECT arg_type_code(NULL)"), Int64(DataType.null.code()))
    assert_true(DataType.integer == DataType.integer)
    assert_true(DataType.integer != DataType.text)


def _text_byte_length(mut ctx: Context) raises -> Int64:
    var text = ctx.get_text(0)
    if not text:
        raise Error("argument must be TEXT")
    return Int64(text.value().byte_length())


def test_get_text_keeps_embedded_nul() raises:
    """`Context.get_text` is sized by `sqlite3_value_bytes`, so a NUL byte doesn't truncate it."""
    var db = Connection.open_in_memory()
    db.create_scalar_function[_text_byte_length]("text_byte_length", n_arg=1)
    assert_equal(db.one_column[Int]("SELECT text_byte_length('a' || char(0) || 'b')"), 3)



def _typed_args(mut ctx: Context) raises -> String:
    var n = ctx.get[Int](0)
    var s = ctx.get[String](1)
    var maybe = ctx.get[Optional[Float64]](2)
    return String(n * 2, s, maybe.or_else(-1.0))


def test_context_get_typed() raises:
    var db = Connection.open_in_memory()
    db.create_scalar_function[_typed_args]("typed_args", 3)
    var stmt = db.prepare("SELECT typed_args(21, 'x', NULL)")
    assert_equal(stmt.one_column[String](), "42x-1.0")
    with assert_raises(contains="expected INTEGER"):
        var bad = db.prepare("SELECT typed_args(NULL, 'x', 1.5)")
        _ = bad.one_column[String]()


def main() raises:
    TestSuite.discover_tests[__functions_in_module()]().run()
    # var suite = TestSuite()
    # suite.test[test_remove_function]()
    # suite^.run()
