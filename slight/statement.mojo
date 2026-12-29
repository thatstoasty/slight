"""SQLite statment wrapper."""
from slight.column import ColumnSource
from slight.connection import Connection
from slight.enums import DataType, DestructorHint, StatementIsExplain
from slight.error import (
    BindError,
    ColumnError,
    ExecuteReturnedResultsError,
    QueryReturnedMoreThanOneRowError,
    QueryReturnedNoRowsError,
    SlightError,
    SqliteError,
    StatementChangedRowsError,
)
from slight.params import List, _assert_params, _bind_params
from slight.raw_statement import RawStatement
from slight.result import SqliteResult
from slight.row import MappedRows, Rows, RowTransformError, RowTransformFn, TypedRows
from slight.sqlite3.types import FunctionUnavailableError
from slight.sqlite_buffer import _sqlite_str_to_string
from slight.trace import StatementStatus
from slight.types.from_sql import FromSQL
from slight.types.pointer import PointerRef
from slight.types.to_sql import ToSQL
from slight.types.value_ref import ValueRef
from slight.util import MoveDestructible, as_byte
from std.ffi import CStringSpan

from slight.experimental import Cursor
from slight.types import value, value_ref


@fieldwise_init
struct InvalidColumnIndexError(Copyable, Writable):
    """An error type for a column index that is out of range for the result set."""

    var index: Int
    """The column index that was requested."""
    var column_count: Int
    """The number of columns in the result set."""

    def write_to(self, mut writer: Some[Writer]):
        """Writes the error message to the provided writer.

        Args:
            writer: A mutable reference to a Writer where the error message will be written.
        """
        writer.write(
            t"InvalidColumnIndexError: column index {self.index} is out of range for a result with"
            t" {self.column_count} column(s)."
        )


@fieldwise_init
struct InvalidColumnNameError(Copyable, Writable):
    """An error type for invalid column name indexing."""

    var column: String
    """The name of the column that was attempted to be accessed."""

    def write_to(self, mut writer: Some[Writer]):
        """Writes the error message to the provided writer.

        Args:
            writer: A mutable reference to a Writer where the error message will be written.
        """
        writer.write(t"InvalidColumnNameError: Name provided does not match any column. Column name: {self.column}")


@always_inline
def _eq_byte_ignore_ascii_case(x: Byte, y: Byte) -> Bool:
    """Compares two bytes for equality, ignoring ASCII case.

    Args:
        x: The first byte.
        y: The second byte.

    Returns:
        True if the bytes are equal, or are the upper and lower case of the same ASCII letter.
    """
    var diff = x ^ y
    if diff == 0:
        return True
    # A letter and its other case differ only in bit 0x20. `(x | 0x20) - ord("a")` wraps
    # around for anything below "a", so one unsigned compare checks for a letter.
    return diff == 0x20 and (x | 0x20) - as_byte["a"]() < 26


@always_inline
def _to_ascii_lower[width: Int](v: SIMD[DType.uint8, width]) -> SIMD[DType.uint8, width]:
    """Lowercases the ASCII letters in a vector of bytes, leaving every other byte unchanged.

    Parameters:
        width: The number of bytes in the vector.

    Args:
        v: The bytes to lowercase.

    Returns:
        The bytes with "A" to "Z" replaced by "a" to "z".
    """
    # Bytes below "A" wrap around to large values, so one unsigned compare finds "A" to "Z".
    var is_upper = (v - as_byte["A"]()).lt(26)
    return v | is_upper.select(SIMD[DType.uint8, width](0x20), SIMD[DType.uint8, width](0))


@always_inline
def _eq_chunk_ignore_ascii_case[width: Int](a: ImmSpan[Byte, ...], b: ImmSpan[Byte, ...], offset: Int) -> Bool:
    """Compares `width` bytes of `a` and `b` starting at `offset`, ignoring ASCII case.

    Parameters:
        width: The number of bytes to compare.

    Args:
        a: The first span. It must have at least `offset + width` bytes.
        b: The second span. It must have at least `offset + width` bytes.
        offset: Where the bytes to compare start.

    Returns:
        True if the bytes are equal, ignoring ASCII case.
    """
    var va = _to_ascii_lower(a.unsafe_ptr().unsafe_load[width=width](offset))
    var vb = _to_ascii_lower(b.unsafe_ptr().unsafe_load[width=width](offset))
    return va == vb


def eq_ignore_ascii_case(a: ImmSpan[Byte, ...], b: ImmSpan[Byte, ...]) -> Bool:
    """Compares two byte spans for equality, ignoring ASCII case differences.

    Only the ASCII letters "A" to "Z" and "a" to "z" are matched regardless of
    case; every other byte, including non-ASCII ones, must match exactly.

    Spans of 4 bytes or more are compared a vector at a time. The last vector
    is aligned to the end of the span, overlapping bytes already compared,
    so there is no byte-by-byte tail.

    Args:
        a: The first byte span to compare.
        b: The second byte span to compare.

    Returns:
        True if the byte spans are equal, ignoring ASCII case, and False otherwise.
    """
    var n = len(a)
    if n != len(b):
        return False

    var pa = a.unsafe_ptr()
    var pb = b.unsafe_ptr()
    if n < 4:
        for i in range(n):
            if not _eq_byte_ignore_ascii_case(pa[unsafe_offset=i], pb[unsafe_offset=i]):
                return False
        return True
    if n < 8:
        return _eq_chunk_ignore_ascii_case[4](a, b, 0) and _eq_chunk_ignore_ascii_case[4](a, b, n - 4)
    if n < 16:
        return _eq_chunk_ignore_ascii_case[8](a, b, 0) and _eq_chunk_ignore_ascii_case[8](a, b, n - 8)

    var i = 0
    while i + 16 <= n:
        if not _eq_chunk_ignore_ascii_case[16](a, b, i):
            return False
        i += 16
    return i == n or _eq_chunk_ignore_ascii_case[16](a, b, n - 16)


struct Statement[conn: MutOrigin](Movable):
    """A prepared SQL statement that can be executed multiple times with different parameters.

    This struct wraps a SQLite prepared statement and provides methods for binding parameters,
    executing queries, and retrieving results. It automatically manages the lifecycle of the
    underlying SQLite statement.

    Parameters:
        conn: The origin of the connection that created this statement, used for lifetime management.
    """

    var connection: Pointer[Connection, Self.conn]
    """A pointer to the SQLite connection that created this statement."""
    var stmt: RawStatement
    """The raw SQLite statement wrapper."""
    var cache_key: Optional[String]
    """The key this statement is cached under, if it came from `Connection.prepare_cached()`.

    When set, dropping the statement returns it to the connection's statement cache
    instead of finalizing it.
    """

    def __init__(
        out self,
        connection: Pointer[Connection, Self.conn],
        var stmt: RawStatement,
        var cache_key: Optional[String] = None,
    ):
        """Initializes a new Statement with the given connection and raw statement pointer.

        Args:
            connection: A pointer to the SQLite connection.
            stmt: The prepared SQLite statement.
            cache_key: The statement cache key, if the statement came from `Connection.prepare_cached()`.
        """
        self.connection = connection
        self.stmt = stmt^
        self.cache_key = cache_key^

    def __deinit__(deinit self):
        """Destructor that finalizes the statement, or returns it to the connection's
        statement cache if it came from `Connection.prepare_cached()`.

        Note: This currently absorbs any errors that occur during finalization.
        If you want to handle errors, call `finalize()` explicitly before the statement goes out of scope.
        """
        if self.cache_key:
            # The statement holds a mutable borrow of the connection for its whole lifetime,
            # so writing to the connection's cache through it does not alias any other access.
            self.connection[].cache.put(self.cache_key.take(), self.stmt^)
            return
        _ = self.stmt^.finalize()

    def discard(deinit self):
        """Finalizes the statement without returning it to the statement cache.

        For a statement from `Connection.prepare_cached()`, use this when the statement
        will not be needed again, so it does not take up a cache slot. For any other
        statement it is the same as dropping it.
        """
        _ = self.stmt^.finalize()

    def __repr__(self) -> String:
        """Returns a string representation of the statement for debugging purposes.

        Returns:
            A string representation of the statement.
        """
        guard case .some(sql) = self.sql() else:
            return "Statement(<no SQL>)"
        return String(t"Statement({sql})")

    def column_count(self) -> UInt:
        """Returns the number of columns in the result set.

        Returns:
            The number of columns that will be returned by this statement.
        """
        return UInt(self.stmt.column_count())

    def column_type(self, col: UInt) -> DataType:
        """Returns the data type of the specified column.

        Args:
            col: The column index (0-based).

        Returns:
            The data type of the column as a DataType enum.
        """
        return DataType(self.stmt.column_type(col))

    def value_ref(self, col: UInt) raises SqliteError -> ValueRef[origin_of(self)]:
        """Returns a reference to the value in the specified column of the current row.

        `sqlite3` behavior can be found here: https://sqlite.org/c3ref/column_blob.html

        Args:
            col: The column index (0-based).

        Returns:
            A ValueRef containing the column's value with its appropriate type.

        Raises:
            SqliteError: If SQLite fails to produce the text or blob data for the column. SQLite
                documents this only for running out of memory, e.g. while converting UTF-16 text.
        """
        comptime ValueRefT = ValueRef[origin_of(self)]
        match self.column_type(col):
            case .null:
                return ValueRefT.null()
            case .integer:
                return ValueRefT.integer(self.stmt.column_int64(col))
            case .float:
                return ValueRefT.real(self.stmt.column_double(col))
            case .text:
                return ValueRefT.text(self.stmt._unsafe_column_text(col))
            case .blob:
                return ValueRefT.blob(self.stmt._unsafe_column_blob(col))

    def finalize(deinit self) raises SqliteError:
        """Finalizes the statement and releases its resources.

        After calling this method, the statement should not be used again.

        Raises:
            SqliteError: If the finalization fails.
        """
        self.connection[].raise_if_error(self.stmt^.finalize())

    def step(mut self) raises SqliteError -> Bool:
        """Executes the statement and advances to the next row.

        Returns:
            True if a row is available, False if execution is complete.

        Raises:
            SqliteError: If an error occurs during statement execution.
        """
        var r = self.stmt.step()
        if r == SqliteResult.row:
            return True
        elif r == SqliteResult.done:
            return False
        else:
            raise self.connection[].decode_error(r)

    def reset(mut self) raises SqliteError:
        """Resets the statement to its initial state for re-execution.

        This allows the statement to be executed again with the same or different
        bound parameter values.

        Raises:
            SqliteError: If the reset operation fails.
        """
        self.connection[].raise_if_error(self.stmt.reset())

    def _execute(mut self) raises SlightError -> Int64:
        """Executes the statement.

        This is a private function meant to be called by the public execute methods, which handle parameter binding.
        This method is intended for statements that don't return rows (INSERT, UPDATE, DELETE).
        For SELECT statements, use `query()` instead.

        Returns:
            The number of database rows that were changed, inserted, or deleted.

        Raises:
            QueryReturnedRowsError: If the statement returns rows (use `query()` for SELECT statements).
            SqliteError: If any other error occurs during sqlite execution.
        """
        # TODO: check update
        var r = self.stmt.step()
        var rr = self.stmt.reset()

        if r == SqliteResult.done:
            self.connection[].raise_if_error(rr)
            return self.connection[].changes()
        elif r == SqliteResult.row:
            raise ExecuteReturnedResultsError()
        else:
            raise self.connection[].decode_error(r)

    def execute[P: AnyType](mut self, params: P = ()) raises SlightError -> Int64:
        """Executes the statement with the given parameters and returns the number of affected rows.

        This method is intended for statements that don't return rows (INSERT, UPDATE, DELETE).
        For SELECT statements, use query() instead.

        Parameters:
            P: The type of the parameters to bind. Must conform to the `Params` trait (e.g., a tuple or a list) or be an iterable of `ToSQL` values.

        Args:
            params: Parameters to bind to the statement. Must conform to the `Params` trait (e.g., a tuple or a list) or be an iterable of `ToSQL` values.

        Returns:
            The number of database rows that were changed, inserted, or deleted.

        Raises:
            QueryReturnedRowsError: If the statement returns rows (use `query()` for SELECT statements).
            SqliteError: If any other error occurs during sqlite execution.
            InvalidParameterCountError: If the number of parameters given doesn't match the statement.
        """
        # Binding to a statement that has been stepped but not reset fails with SQLITE_MISUSE.
        # The result is ignored: it repeats the error of the previous step, which was already reported.
        _ = self.stmt.reset()
        _bind_params(params, self)
        return self._execute()

    def bind_null(mut self, index: UInt) raises SqliteError:
        """Binds a NULL value to the specified parameter.

        Args:
            index: The 1-based index of the parameter to bind.

        Raises:
            SqliteError: If the sqlite function execution fails.
        """
        self.connection[].raise_if_error(self.stmt.bind_null(index))

    def bind_int64(mut self, index: UInt, value: Int64) raises SqliteError:
        """Binds a 64-bit integer value to the specified parameter.

        Args:
            index: The 1-based index of the parameter to bind.
            value: The integer value to bind.

        Raises:
            SqliteError: If the sqlite function execution fails.
        """
        self.connection[].raise_if_error(self.stmt.bind_int64(index, value))

    def bind_double(mut self, index: UInt, value: Float64) raises SqliteError:
        """Binds a double-precision float value to the specified parameter.

        Args:
            index: The 1-based index of the parameter to bind.
            value: The float value to bind.

        Raises:
            SqliteError: If the sqlite function execution fails.
        """
        self.connection[].raise_if_error(self.stmt.bind_double(index, value))

    def bind_text[origin: ImmOrigin, //](mut self, index: UInt, value: StringSpan[origin]) raises SqliteError:
        """Binds a text string value to the specified parameter.

        The text is borrowed rather than copied on the Mojo side; SQLite is
        given a pointer and an explicit byte count, so `value` need not be
        NUL-terminated. A transient destructor is used, so SQLite takes its own
        copy and `value` may be freed as soon as this returns.

        Parameters:
            origin: The origin of the borrowed text.

        Args:
            index: The 1-based index of the parameter to bind.
            value: The string value to bind. Need not be NUL-terminated.

        Raises:
            SqliteError: If the sqlite function execution fails.
        """
        # Enforce transient destructor so sqlite copies the data.
        self.connection[].raise_if_error(self.stmt.bind_text(index, value, DestructorHint.transient.destructor()))

    def bind_blob[origin: ImmOrigin, //](mut self, index: UInt, value: ImmSpan[Byte, origin]) raises SqliteError:
        """Binds a blob value to the specified parameter.

        Args:
            index: The 1-based index of the parameter to bind.
            value: The blob value to bind.

        Raises:
            SqliteError: If the sqlite function execution fails.
        """
        # Enforce transient destructor so sqlite copies the data.
        self.connection[].raise_if_error(self.stmt.bind_blob(index, value, DestructorHint.transient.destructor()))

    def parameter_index(self, var name: String) -> Optional[UInt]:
        """Returns the index of the parameter with the specified name.

        Args:
            name: The name of the parameter (e.g., ":param", "@param", "$param").

        Returns:
            The 1-based index of the parameter.
        """
        return self.stmt.bind_parameter_index(name)

    def bind_parameter[T: AnyType](mut self, parameter: T, index: UInt) raises BindError:
        """Binds a parameter to a specific position in the statement.

        Parameters:
            T: The type of the parameter to bind. Must conform to `ToSQL`.

        Args:
            parameter: The parameter value to bind. Must conform to `ToSQL`.
            index: The position where to bind the parameter.

        Raises:
            SqliteError: If the sqlite function execution fails.
            ToSQLError: If converting the parameter to a sqlite value fails.
        """
        comptime assert conforms_to(
            T, ToSQL
        ), t"`parameter` must conform to `ToSQL` trait. {reflect[T].name()} does not implement `ToSQL`."
        match parameter.to_sql():
            case .owned(owned):
                # The value was computed by `to_sql` and owns its buffers. Binding
                # is transient, so SQLite copies before `owned` is dropped here.
                match owned:
                    case .null():
                        self.bind_null(index)
                    case .text(value):
                        self.bind_text(index, value)
                    case .integer(value):
                        self.bind_int64(index, value)
                    case .real(value):
                        self.bind_double(index, value)
                    case .blob(value):
                        self.bind_blob(index, Span(value))
            case .pointer(pointer_ref):
                self.bind_pointer(index, pointer_ref)
            case .borrowed(borrowed):
                match borrowed:
                    case .null():
                        self.bind_null(index)
                    case .text(value):
                        self.bind_text(index, value)
                    case .integer(value):
                        self.bind_int64(index, value)
                    case .real(value):
                        self.bind_double(index, value)
                    case .blob(value):
                        self.bind_blob(index, value)

    def bind_pointer(mut self, index: UInt, value: PointerRef) raises BindError:
        """Binds a Mojo value as a typed pointer (SQLite's pointer-passing interface).

        A copy of the value is boxed and handed to SQLite, which frees it when the parameter is
        rebound or cleared, or the statement is finalized. SQL sees the parameter as NULL.

        Args:
            index: The 1-based index of the parameter to bind.
            value: The value to bind, from `PointerRef.to`.

        Raises:
            SqliteError: If the sqlite function execution fails.
            FunctionUnavailableError: If the loaded libsqlite3 does not provide `sqlite3_bind_pointer`.
        """
        # SQLite owns the box from here on, and frees it even when binding fails.
        var result = self.stmt.bind_pointer(index, value._into_raw(), value.type_name, value._destructor)
        self.connection[].raise_if_error(result)

    def bind_parameter_count(self) -> Int32:
        """Returns the number of parameters in the prepared statement.

        Returns:
            The number of SQL parameters (?, ?NNN, :VVV, @VVV, $VVV) in the statement.
        """
        return self.stmt.bind_parameter_count()

    def query[P: AnyType, //](mut self, params: P = ()) raises BindError -> Rows[Self.conn, origin_of(self)]:
        """Executes the statement as a query and returns an iterator over the result rows.

        This method is intended for SELECT statements that return data.
        For non-SELECT statements, use execute() instead.

        Parameters:
            P: The type of the parameters to bind. Must conform to the `Params` trait (e.g., a tuple or a list) or be an iterable of `ToSQL` values.

        Args:
            params: Parameters to bind to the statement. Must conform to the `Params` trait (e.g., a tuple or a list) or be an iterable of `ToSQL` values.

        Returns:
            A Rows iterator for iterating over the query results.

        Raises:
            SqliteError: If any other error occurs during sqlite execution.
            InvalidParameterCountError: If the number of parameters given doesn't match the statement.
        """
        # `Rows` resets the statement when it is destroyed, but reset here too in case the
        # statement was stepped manually. The result repeats the previous step's error, if any.
        _ = self.stmt.reset()
        _bind_params(params, self)
        return Rows(Pointer(to=self))

    def query[
        T: Movable,
        F: RowTransformFn[T],
        P: AnyType,
        //,
    ](mut self, var transform: F, params: P = ()) raises BindError -> MappedRows[Self.conn, origin_of(self), T, F]:
        """Executes the query and returns a mapped iterator that transforms each row.

        This method applies a transformation function to each row returned by the query,
        allowing you to convert database rows into custom types.

        Parameters:
            T: The type that each row will be transformed into.
            F: The type of the transform function.
            P: The type of the parameters to bind. Must conform to the `Params` trait (e.g., a tuple or a list) or be an iterable of `ToSQL` values.

        Args:
            transform: A function (or capturing closure) that takes a `Row` and returns a `T`.
            params: Parameters to bind to the statement. Must conform to the `Params` trait (e.g., a tuple or a list) or be an iterable of `ToSQL` values.

        Returns:
            A MappedRows iterator that yields transformed values of type T.

        Raises:
            SqliteError: If any other error occurs during sqlite execution.
            InvalidParameterCountError: If the number of parameters given doesn't match the statement.
        """
        _assert_params[P]()
        return self.query(params).map(transform^)

    def query[
        P: AnyType,
        //,
        T: MoveDestructible,
    ](mut self, params: P = ()) raises BindError -> TypedRows[Self.conn, origin_of(self), T]:
        """Executes the query and returns an iterator that converts each row to `T`.

        If `T` implements `FromSQL`, the query must return one column, which is converted to `T`. Otherwise `T` must be
        a struct, and each field is read from the column with the same name, ignoring case. If the columns don't match
        `T`, reading the first row raises a `RowTransformError`.

        ```mojo
        from slight import Connection

        def main() raises:
            var db = Connection.open_in_memory()
            var stmt = db.prepare("SELECT 1 UNION ALL SELECT 2")
            var numbers = stmt.query[Int]().collect()
            print(len(numbers))  # 2
        ```

        Parameters:
            P: The type of the parameters to bind. Must conform to the `Params` trait (e.g., a tuple or a list) or be an iterable of `ToSQL` values.
            T: The type to convert each row into: a type that implements `FromSQL`, or a struct whose fields do.

        Args:
            params: Parameters to bind to the statement. Must conform to the `Params` trait (e.g., a tuple or a list) or be an iterable of `ToSQL` values.

        Returns:
            A TypedRows iterator that yields values of type `T`.

        Raises:
            SqliteError: If any other error occurs during sqlite execution.
            InvalidParameterCountError: If the number of parameters given doesn't match the statement.
        """
        _assert_params[P]()
        return TypedRows[Self.conn, origin_of(self), T](self.query(params))

    def cursor[P: AnyType, //](var self, params: P = ()) raises SlightError -> Cursor[Self.conn]:
        """Runs the statement as a query and returns a `Cursor` that owns it.

        **Experimental.**

        See `Cursor` for how it differs from `query()`. Get the statement back
        with `Cursor.into_statement()`.

        Parameters:
            P: The type of the parameters to bind. Must conform to the `Params` trait or be an iterable of `ToSQL` values.

        Args:
            params: Parameters to bind to the statement.

        Returns:
            A cursor positioned on the first row, or past the end if there are none.

        Raises:
            SqliteError: If stepping the statement fails. The statement is finalized.
            InvalidParameterCountError: If the number of parameters given doesn't match the statement.
        """
        return Cursor(self^, params)

    def exists[P: AnyType](mut self, params: P = ()) raises SlightError -> Bool:
        """Checks if the query returns at least one row.

        This is a convenience method that executes the query and returns True
        if any rows are found, False otherwise. It's more efficient than
        counting all rows when you only need to know if results exist.

        Parameters:
            P: The type of the parameters to bind. Must conform to the `Params` trait (e.g., a tuple or a list) or be an iterable of `ToSQL` values.

        Args:
            params: Parameters to bind to the statement. Must conform to the `Params` trait (e.g., a tuple or a list) or be an iterable of `ToSQL` values.

        Returns:
            True if the query returns at least one row, False otherwise.

        Raises:
            SqliteError: If any other error occurs during sqlite execution.
            InvalidParameterCountError: If the number of parameters given doesn't match the statement.
        """
        _assert_params[P]()
        var rows = self.query(params)
        if rows.next():
            return True
        return False

    def one_row[
        T: Movable & Deinitable, F: RowTransformFn[T], P: AnyType, //
    ](mut self, var transform: F, params: P = ()) raises SlightError -> T:
        """Executes a SQL query and returns a single row.

        Parameters:
            T: The type that the single row will be transformed into.
            F: The type of the transform function.
            P: The type of the parameters to bind. Must conform to the `Params` trait (e.g., a tuple or a list) or be an iterable of `ToSQL` values.

        Args:
            transform: A function (or capturing closure) that takes a `Row` and returns a `T`.
            params: The parameters to bind to the SQL query. Must conform to the `Params` trait (e.g., a tuple or a list) or be an iterable of `ToSQL` values.

        Returns:
            The single row returned by the query.

        Raises:
            QueryReturnedNoRowsError: Query returned no rows.
            QueryReturnedMoreThanOneRowError: Query returned more than one row.
            SqliteError: If any other error occurs during sqlite execution.
            InvalidParameterCountError: If the number of parameters given doesn't match the statement.
        """
        _assert_params[P]()
        var rows = self.query(transform^, params)
        if not rows._advance():
            raise QueryReturnedNoRowsError()
        var row = rows._current()
        # Like rusqlite's `query_one`: step once more so a second row is an error, not silently dropped.
        if rows._advance():
            raise QueryReturnedMoreThanOneRowError()
        return row^

    def one_row[P: AnyType, //, T: MoveDestructible](mut self, params: P = ()) raises SlightError -> T:
        """Executes a SQL query and returns its single row, converted to `T`.

        If `T` implements `FromSQL`, the query must return one column, which is converted to `T`. Otherwise `T` must be
        a struct, and each field is read from the column with the same name, as `query[T]()` does.

        Parameters:
            P: The type of the parameters to bind. Must conform to the `Params` trait (e.g., a tuple or a list) or be an iterable of `ToSQL` values.
            T: The type to convert the row into: a type that implements `FromSQL`, or a struct whose fields do.

        Args:
            params: The parameters to bind to the SQL query. Must conform to the `Params` trait (e.g., a tuple or a list) or be an iterable of `ToSQL` values.

        Returns:
            The single row returned by the query.

        Raises:
            QueryReturnedNoRowsError: Query returned no rows.
            QueryReturnedMoreThanOneRowError: Query returned more than one row.
            RowTransformError: If the columns don't match `T`.
            ColumnConversionError: If a column's value can't be converted.
            SqliteError: If any other error occurs during sqlite execution.
            InvalidParameterCountError: If the number of parameters given doesn't match the statement.
        """
        _assert_params[P]()
        comptime if conforms_to(T, FromSQL):
            var rows = self.query(params)
            guard case .some(row) = rows.next() else:
                raise QueryReturnedNoRowsError()

            var column_count = Int(rows.stmt[].column_count())
            if column_count != 1:
                raise RowTransformError(
                    t"Expected one column to convert to '{reflect[T].name()}', but the query returned {column_count}."
                )

            var value = row.get[T](0)
            if rows._step():
                raise QueryReturnedMoreThanOneRowError()
            return value^
        else:
            var rows = self.query[T](params)
            if not rows._advance():
                raise QueryReturnedNoRowsError()

            var value = rows._current()
            if rows._advance():
                raise QueryReturnedMoreThanOneRowError()

            return value^

    def maybe_one_row[
        T: Movable, F: RowTransformFn[T], P: AnyType, //
    ](mut self, var transform: F, params: P = ()) raises SlightError -> Optional[T]:
        """Executes a SQL query and returns a single row, or None if no rows are returned.

        Parameters:
            T: The type that the single row will be transformed into.
            F: The type of the transform function.
            P: The type of the parameters to bind. Must conform to the `Params` trait (e.g., a tuple or a list) or be an iterable of `ToSQL` values.

        Args:
            transform: A function (or capturing closure) that takes a `Row` and returns a `T`.
            params: The parameters to bind to the SQL query. Must conform to the `Params` trait (e.g., a tuple or a list) or be an iterable of `ToSQL` values.

        Returns:
            The single row returned by the query, or None if the query returned no rows.

        Raises:
            QueryReturnedNoRowsError: Query returned no rows.
            SqliteError: If any other error occurs during sqlite execution.
            InvalidParameterCountError: If the number of parameters given doesn't match the statement.
        """
        _assert_params[P]()
        var rows = self.query(transform^, params)
        return rows.next()

    def one_column[T: Movable, P: AnyType](mut self, params: P = ()) raises SlightError -> T:
        """Fetches a single column from the first row of the result set.

        This is a convenience method for queries that return a single scalar
        value (e.g., `SELECT count(*) FROM users`), avoiding the need to
        define a transform function.

        Parameters:
            T: The type to retrieve the value as. Must conform to `FromSQL`.
            P: The type of the parameters to bind. Must conform to the `Params` trait (e.g., a tuple or a list) or be an iterable of `ToSQL` values.

        Args:
            params: The parameters to bind to the SQL query. Must conform to the `Params` trait (e.g., a tuple or a list) or be an iterable of `ToSQL` values.

        Returns:
            The value of the first column in the first row of the result set.

        Raises:
            QueryReturnedNoRowsError: Query returned no rows.
            SqliteError: If any other error occurs during sqlite execution.
            InvalidParameterCountError: If the number of parameters given doesn't match the statement.
        """
        comptime assert conforms_to(
            T, FromSQL
        ), t"`T` must conform to the `FromSQL` trait. {reflect[T].name()} does not implement `FromSQL`."
        _assert_params[P]()
        var rows = self.query(params)
        guard case .some(row) = rows.next() else:
            raise QueryReturnedNoRowsError()
        return row.get[T](0)

    def clear_bindings(mut self) raises SqliteError:
        """Clears all bound parameters from the statement.

        This resets the statement's parameter bindings, allowing you to
        bind new values before re-executing the statement.

        Raises:
            SqliteError: If sqlite function execution fails.
        """
        self.connection[].raise_if_error(self.stmt.clear_bindings())

    def sql(self) -> Optional[StringSpan[origin_of(self.stmt)]]:
        """Returns the original SQL text of the prepared statement.

        Returns:
            The original SQL statement as a StringSpan.
        """
        return self.stmt.sql()

    def expanded_sql(self) -> Optional[String]:
        """Returns the SQL text of the prepared statement with bound parameters expanded.

        Returns:
            The SQL statement with parameter values substituted, or None if SQLite could not
            allocate it or it would exceed `SQLITE_LIMIT_LENGTH`.
        """
        return self.stmt.expanded_sql().map(_sqlite_str_to_string)

    def column_name(self, idx: UInt) raises InvalidColumnIndexError -> String:
        """Returns the name of the column at the specified index.

        The name is copied: SQLite frees its own copy when the statement is
        finalized or automatically re-prepared (for example by `step()` after a
        schema change), so a borrowed view could dangle.

        Args:
            idx: The column index (0-based).

        Returns:
            The name of the column.

        Raises:
            InvalidColumnIndexError: If the column index is out of bounds.
        """
        return String(self._column_name_span(idx))

    def column_decltype(mut self, idx: UInt) raises ColumnError -> Optional[String]:
        """Returns the declared type of a result column, as written in its table's `CREATE TABLE`.

        For example `VARCHAR(20)` for a column declared that way. Expressions (e.g. `count(*)`) and
        columns of views over expressions have no declared type.

        Args:
            idx: The column index (0-based).

        Returns:
            The declared type, or None if the column has none.

        Raises:
            InvalidColumnIndexError: If the column index is out of bounds.
            FunctionUnavailableError: If the loaded libsqlite3 does not provide `sqlite3_column_decltype`.
        """
        self._check_column_index(idx)
        guard case .some(decl) = self.stmt.column_decltype(idx) else:
            return None
        return String(StringSpan(unsafe_from_utf8=decl))

    def column_source(mut self, idx: UInt) raises ColumnError -> Optional[ColumnSource]:
        """Returns the database, table, and column a result column is read from.

        Requires a libsqlite3 built with `SQLITE_ENABLE_COLUMN_METADATA` (pixi's conda build is).

        Args:
            idx: The column index (0-based).

        Returns:
            Where the column comes from, or None for an expression such as `count(*)`.

        Raises:
            InvalidColumnIndexError: If the column index is out of bounds.
            FunctionUnavailableError: If libsqlite3 was built without column metadata support.
        """
        self._check_column_index(idx)
        var source = self.stmt.column_source(idx)
        if not source:
            return None
        ref s = source.value()
        return ColumnSource(
            database=String(StringSpan(unsafe_from_utf8=s[0])),
            table=String(StringSpan(unsafe_from_utf8=s[1])),
            column=String(StringSpan(unsafe_from_utf8=s[2])),
        )

    def _check_column_index(self, idx: UInt) raises InvalidColumnIndexError:
        """Raises if `idx` is not a result column of this statement.

        Args:
            idx: The column index (0-based).

        Raises:
            InvalidColumnIndexError: If the column index is out of bounds.
        """
        if idx >= self.column_count():
            raise InvalidColumnIndexError(Int(idx), Int(self.column_count()))

    def parameter_name(mut self, index: UInt) -> Optional[String]:
        """Returns the name of a parameter, including its prefix: `:id`, `@id`, `$id` or `?3`.

        The reverse of `parameter_index`.

        Args:
            index: The 1-based parameter index.

        Returns:
            The name, or None for a nameless `?` parameter or an index out of range.
        """
        var name = self.stmt.parameter_name(index)
        if not name:
            return None
        return String(StringSpan(unsafe_from_utf8=name.value()))

    def _column_name_span(self, idx: UInt) raises InvalidColumnIndexError -> StringSpan[origin_of(self)]:
        """Borrows the name of the column at `idx` from SQLite.

        Only valid until the statement is stepped, reset, finalized or
        re-prepared; callers must not keep it past the current call.

        Args:
            idx: The column index (0-based).

        Returns:
            The name of the column, borrowing SQLite memory.

        Raises:
            InvalidColumnIndexError: If the column index is out of bounds.
        """
        guard case .some(name) = self.stmt.column_name(idx) else:
            raise InvalidColumnIndexError(Int(idx), Int(self.column_count()))

        return StringSpan(
            unsafe_from_utf8=CStringSpan(unsafe_from_ptr=name.ptr().unsafe_origin_cast[origin_of(self)]())
        )

    def column_index(self, name: StringSpan) raises ColumnError -> UInt:
        """Returns the index of the column with the specified name.

        Args:
            name: The name of the column.

        Returns:
            The column index (0-based).

        Raises:
            InvalidColumnNameError: If no column with the specified name exists.
            InvalidColumnIndexError: If the column index is out of bounds.
        """
        for i in range(self.column_count()):
            # Note: `column_name` is only fallible if `i` is out of bounds,
            # which we've already checked.
            if eq_ignore_ascii_case(name.as_bytes(), self._column_name_span(UInt(i)).as_bytes()):
                return UInt(i)

        raise InvalidColumnNameError(String(name))

    def insert[P: AnyType](mut self, params: P = ()) raises SlightError -> Int64:
        """Executes an INSERT statement and returns the last inserted row ID.

        This is a convenience method for executing INSERT statements that
        return the last inserted row ID. It ensures that exactly one row
        was inserted.

        Parameters:
            P: The type of the parameters to bind. Must conform to the `Params` trait (e.g., a tuple or a list) or be an iterable of `ToSQL` values.

        Args:
            params: Parameters to bind to the statement. Must conform to the `Params` trait (e.g., a tuple or a list) or be an iterable of `ToSQL` values.

        Returns:
            The last inserted row ID.

        Raises:
            SqliteError: Uf any error occurs during sqlite execution.
            StatementChangedRowsError: If the number of affected rows is not exactly one.
        """
        _assert_params[P]()
        var changes = self.execute(params)
        if changes == 1:
            return self.connection[].last_insert_row_id()
        else:
            raise StatementChangedRowsError(UInt(changes))

    def is_explain(self) raises FunctionUnavailableError -> StatementIsExplain:
        """Returns whether the prepared statement is an EXPLAIN statement.

        Returns:
            * 0 if it is an ordinary statement or a NULL pointer.
            * 1 if the prepared statement is an EXPLAIN statement.
            * 2 if the statement is an EXPLAIN QUERY PLAN.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 is missing a C function this needs.
        """
        return self.stmt.is_explain()

    def is_read_only(self) -> Bool:
        """Returns whether the prepared statement is read-only.

        A read-only statement is one that does not modify the database (e.g., SELECT).

        Returns:
            True if the statement is read-only, False otherwise.
        """
        return self.stmt.is_read_only()

    def get_status(self, status: StatementStatus, *, reset: Bool = False) -> Int32:
        """Returns the current value of a status counter for this statement.

        Counters accumulate across executions of the statement. By default this
        call leaves the counter unchanged; pass `reset=True` to read it and
        then set it back to zero.

        ```mojo
        from slight import Connection
        from slight.trace import StatementStatus

        def main() raises:
            var conn = Connection.open_in_memory()
            var stmt = conn.prepare("SELECT 1")
            _ = stmt.step()
            print(stmt.get_status(StatementStatus.vm_step))
            # Read and clear, so the next measurement starts from zero.
            _ = stmt.get_status(StatementStatus.vm_step, reset=True)
        ```

        Args:
            status: Which counter to read.
            reset: If True, the counter is reset to zero after it is read.

        Returns:
            The value of the counter before any reset.
        """
        return self.stmt.get_status(status, reset=reset)

    def column_names(self) raises InvalidColumnIndexError -> List[String]:
        """Get all the column names in the result set of the prepared statement.

        The names are copied, so they stay valid after the statement is
        stepped, re-prepared or finalized. If the schema can change
        concurrently, step the statement once before calling this, so the
        names reflect the schema the statement actually runs against.

        Returns:
            A list of column names.

        Raises:
            InvalidColumnIndexError: If a column index is out of bounds.
        """
        var n = self.column_count()
        var cols = List[String](capacity=Int(n))
        for i in range(n):
            cols.append(self.column_name(i))
        return cols^
