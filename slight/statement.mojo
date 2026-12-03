"""SQLite statment wrapper."""
from std.os import abort
from std.sys import stderr
from std.utils import Variant
from std.ffi import c_char, CStringSpan
from slight.c.raw_bindings import sqlite3_stmt, FunctionUnavailableError
from slight.c.types import MutExternalPointer, ResultDestructorFn
from slight.sqlite_string import SqliteMallocString, _sqlite_str_to_string
from slight.connection import Connection
from slight.params import List, Params
from slight.raw_statement import RawStatement
from slight.trace import StatementStatus
from slight.result import SqliteResult
from slight.row import MappedRows, Row, Rows, TypedRows, RowTransformFn
from slight.types.from_sql import FromSQL
from slight.types.to_sql import ToSQL, ToSQLOutput, ToSQLError
from slight.types import value, value_ref
from slight.types.value_ref import ValueRef
from slight.util import as_byte, MoveDestructible
from slight.enums import DataType, DestructorHint, StatementIsExplain
from slight.error import (
    SqliteError,
    SlightError,
    StatementChangedRowsError,
    ExecuteReturnedResultsError,
    QueryReturnedNoRowsError,
)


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


def eq_ignore_ascii_case(a: ImmSpan[Byte, ...], b: ImmSpan[Byte, ...]) -> Bool:
    """Compares two StringSlices for equality, ignoring ASCII case differences.

    Args:
        a: The first byte slice to compare.
        b: The second byte slice to compare.

    Returns:
        True if the byte slices are equal (case-insensitive), False otherwise.
    """
    if len(a) != len(b):
        return False

    for i in range(0, len(a)):
        var ac = a[i]
        var bc = b[i]

        if ac >= as_byte["A"]() and ac <= as_byte["Z"]():
            ac = ac + 32  # Convert to lowercase

        if bc >= as_byte["A"]() and bc <= as_byte["Z"]():
            bc = bc + 32  # Convert to lowercase

        if ac != bc:
            return False

    return True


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

    def __init__(out self, connection: Pointer[Connection, Self.conn], var stmt: RawStatement):
        """Initializes a new Statement with the given connection and raw statement pointer.

        Args:
            connection: A pointer to the SQLite connection.
            stmt: The prepared SQLite statement.
        """
        self.connection = connection
        self.stmt = stmt^

    # TODO: When should statements be finalized? Also we shouldn't be absorbing the error.
    def __deinit__(deinit self):
        """Destructor that automatically finalizes the statement.

        Note: This currently absorbs any errors that occur during finalization.
        """
        try:
            self^.finalize()
        except e:
            print("Error finalizing statement:", e, file=stderr)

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

    def unsafe_column_text(self, idx: UInt) raises -> StringSpan[origin_of(self)]:
        """Returns the value of the specified column as a borrowed text string.

        **Unsafe: the returned span borrows memory owned by SQLite.** SQLite
        invalidates the underlying pointer on the *next* `step()`, `reset()` or
        `finalize()` of this statement, and also when a different type accessor
        is called for the same column. Reading the span afterwards is a
        use-after-free, and the compiler will not catch it — the statement
        origin used here is wider than the true "until the next step" bound.

        Prefer `Row.get[String]()`, which returns an owned copy.

        Args:
            idx: The index of the column to retrieve.

        Returns:
            The value of the specified column as a StringSpan borrowing SQLite memory.

        Raises:
            Error: If the column contains NULL data.
        """
        var text = self.stmt.unsafe_column_text(idx)
        return StringSpan(
            unsafe_from_utf8=Span(
                unsafe_ptr=text.unsafe_ptr().unsafe_origin_cast[origin_of(self)](), length=text.byte_length()
            )
        )

    def unsafe_column_blob(self, idx: UInt) raises -> Span[Byte, origin_of(self)]:
        """Returns the value of the specified column as borrowed binary data.

        **Unsafe: the returned span borrows memory owned by SQLite.** See
        `unsafe_column_text` for the full invalidation rules — the same ones
        apply here. Prefer `Row.get[List[Byte]]()` for an owned copy.

        Args:
            idx: The index of the column to retrieve.

        Returns:
            The value of the specified column as a Span of bytes borrowing SQLite memory.

        Raises:
            Error: If the column contains NULL data or has negative length.
        """
        var blob = self.stmt.unsafe_column_blob(idx)
        return Span(unsafe_ptr=blob.unsafe_ptr().unsafe_origin_cast[origin_of(self)](), length=len(blob))

    def value_ref(self, col: UInt) -> ValueRef[origin_of(self)]:
        """Returns a reference to the value in the specified column of the current row.

        `sqlite3` behavior can be found here: https://sqlite.org/c3ref/column_blob.html

        Args:
            col: The column index (0-based).

        Returns:
            A ValueRef containing the column's value with its appropriate type.
        """
        # TODO: Generally need to handle nulls here, for now we're kind of asserting that
        # data requested via this function is not null.
        comptime ValueRefT = ValueRef[origin_of(self)]
        match self.column_type(col):
            case .null:
                return ValueRefT.null()
            case .integer:
                return ValueRefT.integer(self.stmt.column_int64(col))
            case .float:
                return ValueRefT.real(self.stmt.column_double(col))
            case .text:
                # We should generally be fine and not hit the case where column_text or blob return None.
                # If the column is nullable, the data type will be NULL.
                try:
                    return ValueRefT.text(self.unsafe_column_text(col))
                except e:
                    abort(String(e))
            case .blob:
                try:
                    return ValueRefT.blob(self.unsafe_column_blob(col))
                except e:
                    abort(String(e))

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
        if r == SqliteResult.ROW:
            return True
        elif r == SqliteResult.DONE:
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

        if r == SqliteResult.DONE:
            self.connection[].raise_if_error(rr)
            return self.connection[].changes()
        elif r == SqliteResult.ROW:
            raise ExecuteReturnedResultsError()
        else:
            raise self.connection[].decode_error(r)

    def execute[P: AnyType](mut self, params: P = ()) raises SlightError -> Int64:
        """Executes the statement with the given parameters and returns the number of affected rows.

        This method is intended for statements that don't return rows (INSERT, UPDATE, DELETE).
        For SELECT statements, use query() instead.

        Parameters:
            P: The type of the parameters to bind. Must conform to the `Params` trait (e.g., a tuple or a list of parameters).

        Args:
            params: Parameters to bind to the statement. Must conform to the `Params` trait (e.g., a tuple or a list of parameters).

        Returns:
            The number of database rows that were changed, inserted, or deleted.

        Raises:
            QueryReturnedRowsError: If the statement returns rows (use `query()` for SELECT statements).
            SqliteError: If any other error occurs during sqlite execution.
            BindParameterError: If the parameters failed to bind to the sql statement.
        """
        comptime assert conforms_to(
            P, Params
        ), t"`params` must conform to the `Params` trait. {reflect[P].name()} does not implement `Params`."
        # Binding to a statement that has been stepped but not reset fails with SQLITE_MISUSE.
        # The result is ignored: it repeats the error of the previous step, which was already reported.
        _ = self.stmt.reset()
        params.bind(self)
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
        return self.stmt.bind_parameter_index(name^)

    def bind_parameter[T: AnyType](mut self, parameter: T, index: UInt) raises SlightError:
        """Binds a parameter to a specific position in the statement.

        Parameters:
            T: The type of the parameter to bind. Must conform to `ToSQL`.

        Args:
            parameter: The parameter value to bind. Must conform to `ToSQL`.
            index: The position where to bind the parameter.

        Raises:
            SqliteError: If the sqlite function execution fails.
            ToSQLError: If converting the parameter to a sqlite value fails.
            BindParameterError: If binding the parameter to the statement fails.
        """
        comptime assert conforms_to(
            T, ToSQL
        ), t"`parameter` must conform to `ToSQL` trait. {reflect[T].name()} does not implement `ToSQL`."
        var output = parameter.to_sql()

        if output.isa[value.Value]():
            # The value was computed by `to_sql` and owns its buffers. Binding
            # is transient, so SQLite copies before `owned` is dropped here.
            match output[value.Value]:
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
            return

        comptime param_origin = origin_of(parameter)
        match output[ValueRef[param_origin]]:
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

    def bind_parameter_count(self) -> Int32:
        """Returns the number of parameters in the prepared statement.

        Returns:
            The number of SQL parameters (?, ?NNN, :VVV, @VVV, $VVV) in the statement.
        """
        return self.stmt.bind_parameter_count()

    def query[P: AnyType, //](mut self, params: P = ()) raises SlightError -> Rows[Self.conn, origin_of(self)]:
        """Executes the statement as a query and returns an iterator over the result rows.

        This method is intended for SELECT statements that return data.
        For non-SELECT statements, use execute() instead.

        Parameters:
            P: The type of the parameters to bind. Must conform to the `Params` trait (e.g., a tuple or a list of parameters).

        Args:
            params: Parameters to bind to the statement. Must conform to the `Params` trait (e.g., a tuple or a list of parameters).

        Returns:
            A Rows iterator for iterating over the query results.

        Raises:
            SqliteError: If any other error occurs during sqlite execution.
            BindParameterError: If the parameters failed to bind to the sql statement.
        """
        comptime assert conforms_to(
            P, Params
        ), t"`params` must conform to the `Params` trait. {reflect[P].name()} does not implement `Params`."
        # `Rows` resets the statement when it is destroyed, but reset here too in case the
        # statement was stepped manually. The result repeats the previous step's error, if any.
        _ = self.stmt.reset()
        params.bind(self)
        return Rows(Pointer(to=self))

    def query[
        T: Movable,
        P: AnyType,
        //,
        transform: RowTransformFn[T],
    ](mut self, params: P = ()) raises SlightError -> MappedRows[transform[Self.conn, origin_of(self)]]:
        """Executes the query and returns a mapped iterator that transforms each row.

        This method applies a transformation function to each row returned by the query,
        allowing you to convert database rows into custom types.

        Parameters:
            T: The type that each row will be transformed into.
            P: The type of the parameters to bind. Must conform to the `Params` trait (e.g., a tuple or a list of parameters).
            transform: A function that takes a Row and returns a value of type T.

        Args:
            params: Parameters to bind to the statement. Must conform to the `Params` trait (e.g., a tuple or a list of parameters).

        Returns:
            A MappedRows iterator that yields transformed values of type T.

        Raises:
            SqliteError: If any other error occurs during sqlite execution.
            BindParameterError: If the parameters failed to bind to the sql statement.
        """
        comptime assert conforms_to(
            P, Params
        ), t"`params` must conform to the `Params` trait. {reflect[P].name()} does not implement `Params`."
        return MappedRows[transform[Self.conn, origin_of(self)]](self.query(params))

    def query[
        P: AnyType,
        //,
        T: MoveDestructible,
    ](mut self, params: P = ()) raises SlightError -> TypedRows[Self.conn, origin_of(self), T]:
        """Executes the query and returns a mapped iterator that transforms each row.

        This method applies a transformation function to each row returned by the query,
        allowing you to convert database rows into custom types.

        Parameters:
            P: The type of the parameters to bind. Must conform to the `Params` trait (e.g., a tuple or a list of parameters).
            T: The type that each row will be transformed into.

        Args:
            params: Parameters to bind to the statement. Must conform to the `Params` trait (e.g., a tuple or a list of parameters).

        Returns:
            A MappedRows iterator that yields transformed values of type T.

        Raises:
            SqliteError: If any other error occurs during sqlite execution.
            BindParameterError: If the parameters failed to bind to the sql statement.
        """
        comptime assert conforms_to(
            P, Params
        ), t"`params` must conform to the `Params` trait. {reflect[P].name()} does not implement `Params`."
        return TypedRows[Self.conn, origin_of(self), T](self.query(params))

    def exists[P: AnyType](mut self, params: P = ()) raises SlightError -> Bool:
        """Checks if the query returns at least one row.

        This is a convenience method that executes the query and returns True
        if any rows are found, False otherwise. It's more efficient than
        counting all rows when you only need to know if results exist.

        Parameters:
            P: The type of the parameters to bind. Must conform to the `Params` trait (e.g., a tuple or a list of parameters).

        Args:
            params: Parameters to bind to the statement. Must conform to the `Params` trait (e.g., a tuple or a list of parameters).

        Returns:
            True if the query returns at least one row, False otherwise.

        Raises:
            SqliteError: If any other error occurs during sqlite execution.
            BindParameterError: If the parameters failed to bind to the sql statement.
        """
        comptime assert conforms_to(
            P, Params
        ), t"`params` must conform to the `Params` trait. {reflect[P].name()} does not implement `Params`."
        var rows = self.query(params)
        if rows.next():
            return True
        return False

    def one_row[
        T: Movable, P: AnyType, //, transform: RowTransformFn[T]
    ](mut self, params: P = ()) raises SlightError -> T:
        """Executes a SQL query and returns a single row.

        Parameters:
            T: The type that the single row will be transformed into.
            P: The type of the parameters to bind. Must conform to the `Params` trait (e.g., a tuple or a list of parameters).
            transform: A function that takes a Row and returns a value of type T.

        Args:
            params: The parameters to bind to the SQL query. Must conform to the `Params` trait (e.g., a tuple or a list of parameters).

        Returns:
            The single row returned by the query.

        Raises:
            QueryReturnedNoRowsError: Query returned no rows.
            QueryReturnedMoreThanOneRowError: Query did not return exactly one row.
            SqliteError: If any other error occurs during sqlite execution.
            BindParameterError: If the parameters failed to bind to the sql statement.
        """
        comptime assert conforms_to(
            P, Params
        ), t"`params` must conform to the `Params` trait. {reflect[P].name()} does not implement `Params`."
        var rows = self.query[transform](params)
        if not rows._advance():
            raise QueryReturnedNoRowsError()
        return rows._current()

    def maybe_one_row[
        T: Movable, P: AnyType, //, transform: RowTransformFn[T]
    ](mut self, params: P = ()) raises SlightError -> Optional[T]:
        """Executes a SQL query and returns a single row, or None if no rows are returned.

        Parameters:
            T: The type that the single row will be transformed into.
            P: The type of the parameters to bind. Must conform to the `Params` trait (e.g., a tuple or a list of parameters).
            transform: A function that takes a Row and returns a value of type T.

        Args:
            params: The parameters to bind to the SQL query. Must conform to the `Params` trait (e.g., a tuple or a list of parameters).

        Returns:
            The single row returned by the query, or None if the query returned no rows.

        Raises:
            QueryReturnedNoRowsError: Query returned no rows.
            QueryReturnedMoreThanOneRowError: Query did not return exactly one row.
            SqliteError: If any other error occurs during sqlite execution.
            BindParameterError: If the parameters failed to bind to the sql statement.
        """
        comptime assert conforms_to(
            P, Params
        ), t"`params` must conform to the `Params` trait. {reflect[P].name()} does not implement `Params`."
        var rows = self.query[transform](params)
        return rows.next()

    def one_column[T: Movable, P: AnyType](mut self, params: P = ()) raises -> T:
        """Fetches a single column from the first row of the result set.

        This is a convenience method for queries that return a single scalar
        value (e.g., `SELECT count(*) FROM users`), avoiding the need to
        define a transform function.

        Parameters:
            T: The type to retrieve the value as. Must conform to `FromSQL`.
            P: The type of the parameters to bind. Must conform to the `Params` trait (e.g., a tuple or a list of parameters).

        Args:
            params: The parameters to bind to the SQL query. Must conform to the `Params` trait (e.g., a tuple or a list of parameters).

        Returns:
            The value of the first column in the first row of the result set.

        Raises:
            QueryReturnedNoRowsError: Query returned no rows.
            QueryReturnedMoreThanOneRowError: Query did not return exactly one row.
            SqliteError: If any other error occurs during sqlite execution.
            BindParameterError: If the parameters failed to bind to the sql statement.
        """
        comptime assert conforms_to(
            T, FromSQL
        ), t"`T` must conform to the `FromSQL` trait. {reflect[T].name()} does not implement `FromSQL`."
        comptime assert conforms_to(
            P, Params
        ), t"`params` must conform to the `Params` trait. {reflect[P].name()} does not implement `Params`."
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

    def column_index(self, name: StringSpan) raises SlightError -> UInt:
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
            P: The type of the parameters to bind. Must conform to the `Params` trait (e.g., a tuple or a list of parameters).

        Args:
            params: Parameters to bind to the statement. Must conform to the `Params` trait (e.g., a tuple or a list of parameters).

        Returns:
            The last inserted row ID.

        Raises:
            SqliteError: Uf any error occurs during sqlite execution.
            StatementChangedRowsError: If the number of affected rows is not exactly one.
        """
        comptime assert conforms_to(
            P, Params
        ), t"`params` must conform to the `Params` trait. {reflect[P].name()} does not implement `Params`."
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

    def get_status(self, status: StatementStatus) -> Int32:
        """Returns the current value of a status counter for this statement.

        Counters accumulate across executions of the statement; the counter is
        left unchanged by this call. Use `reset_status` to read and reset it.

        ```mojo
        from slight import Connection
        from slight.trace import StatementStatus

        def main() raises:
            var conn = Connection.open_in_memory()
            var stmt = conn.prepare("SELECT 1")
            _ = stmt.step()
            print(stmt.get_status(StatementStatus.VM_STEP))
        ```

        Args:
            status: Which counter to read.

        Returns:
            The current value of the requested counter.
        """
        return self.stmt.get_status(status)

    def reset_status(mut self, status: StatementStatus) -> Int32:
        """Returns the current value of a status counter, then resets it to zero.

        Args:
            status: Which counter to read and reset.

        Returns:
            The value of the counter before it was reset.
        """
        return self.stmt.reset_status(status)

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
