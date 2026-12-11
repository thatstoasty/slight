"""Error handling."""
from std.pathlib import Path
from std.ffi import c_int, CStringSpan

from slight.api import sqlite_ffi
from slight.c.types import MutExternalPointer, sqlite3_connection
from slight.types.from_sql import FromSQLError
from slight.types.to_sql import ToSQLError
from slight.statement import InvalidColumnIndexError, InvalidColumnNameError
from slight.result import SqliteResult
from slight.params import BindParameterError
from slight.bind import BindIndexError
from slight.transaction import TransactionClosedUnexpectedlyError, SavepointClosedUnexpectedlyError
from slight.pragma import InvalidPragmaValueError, InvalidPragmaKeywordError
from slight.c.raw_bindings import FunctionUnavailableError
from slight.row import RowTransformError


def _get_detailed_error_code[
    conn_origin: ImmOrigin, //
](db: ImmPointer[sqlite3_connection, conn_origin], code: SqliteResult) -> SqliteResult:
    """Returns the extended result code for `code` when the connection recorded it.

    SQLite API calls return primary result codes, but the connection keeps the extended code of
    its most recent error (e.g. `SQLITE_CONSTRAINT_UNIQUE` rather than `SQLITE_CONSTRAINT`).

    Args:
        db: The raw sqlite3 database connection pointer.
        code: The result code returned by the failed call.

    Returns:
        The extended code if it belongs to this error, otherwise `code` unchanged.
    """
    if sqlite_ffi()[].errcode(db) == code.value:
        return sqlite_ffi()[].extended_errcode(db)
    return code


def _get_error_msg[
    conn_origin: ImmOrigin, //
](db: ImmPointer[sqlite3_connection, conn_origin], code: SqliteResult) -> Optional[CStringSpan[ImmUntrackedOrigin]]:
    """Checks for the error message set in sqlite3, or what the description of the provided code is.

    Args:
        db: The raw sqlite3 database connection pointer.
        code: The SQLite error code.

    Returns:
        An optional string containing the error message, or None if not found.
    """
    if sqlite_ffi()[].errcode(db) != code:
        return sqlite_ffi()[].errstr(code.value)

    return sqlite_ffi()[].errmsg(db)


def raise_if_error[
    conn_origin: ImmOrigin, //
](db: ImmPointer[sqlite3_connection, conn_origin], code: SqliteResult) raises SqliteError:
    """Raises if the SQLite error code is not `SQLITE_OK`.

    Args:
        db: The raw sqlite3 database connection pointer.
        code: The SQLite error code.

    Raises:
        SqliteError: If the SQLite error code is not `SQLITE_OK`.
    """
    if SqliteResult.OK != code:
        raise SqliteError(code=_get_detailed_error_code(db, code), message=_get_error_msg(db, code))


def decode_error[
    conn_origin: ImmOrigin, //
](db: ImmPointer[sqlite3_connection, conn_origin], code: SqliteResult) -> SqliteError:
    """Returns an Error if the SQLite error code is not `SQLITE_OK`.

    Args:
        db: The raw sqlite3 database connection pointer.
        code: The SQLite error code.

    Returns:
        Error: If the SQLite error code is not `SQLITE_OK`.
    """
    return SqliteError(code=_get_detailed_error_code(db, code), message=_get_error_msg(db, code))


@fieldwise_init
struct SqliteError(Copyable, Writable):
    """An error returned by an underlying SQLite call.

    Carries the (extended, when available) result code and the message SQLite
    recorded for the connection, if any.
    """

    var code: SqliteResult
    """The SQLite result code, extended when the connection recorded one."""
    var message: Optional[String]
    """The error message from `sqlite3_errmsg`, if any."""

    def __init__(out self, code: SqliteResult, message: Optional[CStringSpan[_]]):
        """Creates an error, copying SQLite's message so it outlives the connection's buffer.

        Args:
            code: The SQLite result code.
            message: The message reported by SQLite, if any.
        """
        self.code = code
        self.message = String(message.value()) if message else None


@fieldwise_init
struct SqliteSingleThreadedModeError(Copyable, Writable):
    """Error reported when attempting to open a connection when SQLite was configured to allow single-threaded use only.
    """

    pass


@fieldwise_init
struct IntegralValueOutOfRangeError(Copyable, Writable):
    """Error when SQLite gives us an integral value outside the range
    of the requested type (e.g., trying to get the value 1000 into a `u8`).
    The associated `UInt` is the column index, and the associated `Int64` is the value returned by SQLite.
    """

    var index: UInt
    """The 0-based index of the column."""
    var sqlite_value: Int64
    """The value returned by SQLite."""


@fieldwise_init
struct UTF8Error(Copyable, Writable):
    """Error converting a string to UTF-8."""

    var index: UInt
    """The 0-based index of the column."""
    var error: Error
    """The underlying UTF-8 decoding error."""


@fieldwise_init
struct NulError(Copyable, Writable):
    """Error converting a string to a C-compatible string because it contained an embedded nul."""

    pass


@fieldwise_init
struct InvalidParameterNameError(Copyable, Writable):
    """Error when using SQL named parameters and passing a parameter name not present in the SQL."""

    var name: String
    """The parameter name that was not found."""


@fieldwise_init
struct InvalidPathError(Copyable, Writable):
    """Error converting a file path to a string."""

    var path: Path
    """The path that could not be converted."""


@fieldwise_init
struct ExecuteReturnedResultsError(Copyable, Writable):
    """Error returned when an [`execute`](crate::Connection::execute) call returns rows."""

    pass


@fieldwise_init
struct QueryReturnedNoRowsError(Copyable, Writable):
    """Error when a query that was expected to return at least one row (e.g., for [`queryrow`](crate::Connection::queryrow)) did not return any.
    """

    pass


@fieldwise_init
struct QueryReturnedMoreThanOneRowError(Copyable, Writable):
    """Error when a query that was expected to return only one row (e.g., for [`queryone`](crate::Connection::queryone)) did return more than one.
    """

    pass


@fieldwise_init
struct ColumnConversionError(Copyable, Writable):
    """Error when the value of a particular column is requested, but cannot be converted to the requested Mojo type.

    Wraps the `FromSQLError` from the conversion with the column it came from.
    """

    var index: UInt
    """The 0-based index of the column."""
    var name: Optional[String]
    """The name of the column, if SQLite reports one."""
    var error: FromSQLError
    """Why the conversion failed."""

    def write_to(self, mut writer: Some[Writer]):
        """Writes the column and the conversion error, e.g. `Column 1 ("name"): ...`.

        Args:
            writer: The writer to write to.
        """
        writer.write("Column ", self.index)
        if self.name:
            writer.write(' ("', self.name.value(), '")')
        writer.write(": ", self.error)


@fieldwise_init
struct StatementChangedRowsError(Copyable, Writable):
    """Error when a query that was expected to insert one row did not insert any or insert many."""

    var row_count: UInt
    """The number of rows the statement actually changed."""


@fieldwise_init
struct InvalidParameterTypeError[T: AnyType]():
    """Error returned by: - [`functions::Context::get`](crate::functions::Context::get)
    when the function argument cannot be converted to the requested type. - or [`vtab::Values::get`](crate::vtab::Values::get)
    when the filter argument cannot be converted to the requested type.

    Parameters:
        T: The Mojo type the argument was requested as.
    """

    var index: UInt
    """The 0-based index of the argument."""


@fieldwise_init
struct UserFunctionError(Copyable, Writable):
    """An error case available for implementors of custom
    user functions (e.g., [`create_scalar_function`](crate::Connection::create_scalar_function)).
    """

    var error: Error
    """The error raised by the user function."""


@fieldwise_init
struct EmptyError(Copyable, Writable):
    """Empty or comment only SQL."""

    pass


@fieldwise_init
struct InvalidQueryError(Copyable, Writable):
    """Error when the SQL is not a `SELECT`, is not read-only."""

    pass


@fieldwise_init
struct ModuleError(Copyable, Writable):
    """An error case available for implementors of custom modules (e.g., [`create_module`](crate::Connection::create_module)).
    """

    var module_name: String
    """The name of the module that raised the error."""


@fieldwise_init
struct UnwindingPanicError(Copyable, Writable):
    """An unwinding panic occurs in a UDF (user-defined function)."""

    pass


@fieldwise_init
struct GetAuxWrongTypeError(Copyable, Writable):
    """An error returned when [`Context::get_aux`](crate::functions::Context::get_aux) attempts
    to retrieve data of a different type than what had been stored using [`Context::set_aux`](crate::functions::Context::set_aux).
    """

    pass


@fieldwise_init
struct MultipleStatementError(Copyable, Writable):
    """Error when the SQL contains multiple statements."""

    pass


@fieldwise_init
struct NoStatementError(Copyable, Writable):
    """Error when the SQL contains no statement."""

    pass


@fieldwise_init
struct InvalidParameterCountError(Copyable, Writable):
    """Error when the number of bound parameters does not match the number of parameters in the query.
    The first `UInt` is how many parameters were given, the 2nd is how many were expected.
    """

    var given: UInt
    """The number of parameters that were given."""
    var expected: UInt
    """The number of parameters the statement expects."""


@fieldwise_init
struct BlobSizeError(Copyable, Writable):
    """Returned from various functions in the Blob IO positional API.
    For example, [`Blob::raw_read_at_exact`](crate::blob::Blob::raw_read_at_exact)
    will return it if the blob has insufficient data.
    """

    pass


@fieldwise_init
struct SQLInputError(Copyable, Writable):
    """A statement failed to compile, at a known place in the SQL.

    Raised instead of a plain `SqliteError` when SQLite reports where the problem is
    (`sqlite3_error_offset`), e.g. for a syntax error or an unknown column.
    """

    var error: SqliteError
    """The underlying SQLite error."""
    var msg: String
    """SQLite's error message, e.g. `near "SELCT": syntax error`."""
    var sql: String
    """The SQL that failed to compile."""
    var offset: Int
    """Byte offset into `sql` of the token the error refers to."""

    def write_to(self, mut writer: Some[Writer]):
        """Writes the message, the offset and the SQL from that point on.

        Args:
            writer: The writer to write to.
        """
        writer.write("SQLInputError(", self.msg, " at offset ", self.offset)
        if 0 <= self.offset < self.sql.byte_length():
            writer.write(": ", StringSpan(self.sql)[byte = self.offset :])
        writer.write(")")


# @fieldwise_init
# struct InitError():
#     """Loadable extension initialization error."""

#     var error: InitError


@fieldwise_init
struct InvalidDatabaseIndexError(Copyable, Writable):
    """Error when the schema of a particular database is requested, but the index is out of range."""

    var index: UInt
    """The database index that was requested."""


__union SlightError(Copyable, Writable):
    """Every error the `slight` API can raise.

    Each case wraps a specific error type, and each of those types converts to
    `SlightError` implicitly, so functions that raise `SlightError` can raise or
    propagate any of them directly. Use `match` on the case to handle a specific error.
    """

    case sqlite_error(SqliteError)
    """An error from an underlying SQLite call."""

    case sqlite_single_threaded_mode(SqliteSingleThreadedModeError)
    """Error reported when attempting to open a connection when SQLite was configured to allow single-threaded use only."""

    case from_sql_error(FromSQLError)
    """Error when the value of a particular column is requested, but it cannot be converted to the requested Mojo type."""

    # case integral_value_out_of_range(UInt, Int64)
    # """Error when SQLite gives us an integral value outside the range
    # of the requested type (e.g., trying to get the value 1000 into a `u8`).
    # The associated `UInt` is the column index, and the associated `Int64` is the value returned by SQLite."""

    case utf8_error(UTF8Error)
    """Error converting a string to UTF-8."""

    case nul_error(NulError)
    """Error converting a string to a C-compatible string because it contained an embedded nul."""

    case invalid_parameter_name(InvalidParameterNameError)
    """Error when using SQL named parameters and passing a parameter name not present in the SQL."""

    case invalid_path(InvalidPathError)
    """Error converting a file path to a string."""

    case execute_returned_results(ExecuteReturnedResultsError)
    """Error returned when an [`execute`](crate::Connection::execute) call returns rows."""

    case query_returned_no_rows(QueryReturnedNoRowsError)
    """Error when a query that was expected to return at least one row (e.g., for [`query_row`](crate::Connection::query_row)) did not return any."""

    case query_returned_more_than_one_row(QueryReturnedMoreThanOneRowError)
    """Error when a query that was expected to return only one row (e.g., for [`query_one`](crate::Connection::query_one)) did return more than one."""

    case invalid_column_index(InvalidColumnIndexError)
    """Error when the value of a particular column is requested, but the index is out of range for the statement."""

    case invalid_column_name(InvalidColumnNameError)
    """Error when the value of a named column is requested, but no column matches the name for the statement."""

    case column_conversion(ColumnConversionError)
    """Error when the value of a particular column is requested, but cannot be converted to the requested Mojo type."""

    case statement_changed_rows(StatementChangedRowsError)
    """Error when a query that was expected to insert one row did not insert any or insert many."""

    # case invalid_parameter_type(InvalidParameterTypeError)
    # """Error returned by: - [`functions::Context::get`](crate::functions::Context::get) when the function argument cannot be converted to the requested type. - or [`vtab::Values::get`](crate::vtab::Values::get) when the filter argument cannot be converted to the requested type."""

    case user_function_error(UserFunctionError)
    """An error case available for implementors of custom user functions (e.g., [`create_scalar_function`](crate::Connection::create_scalar_function))."""

    case to_sql_error(ToSQLError)
    """Error available for the implementors of the [`ToSql`](crate::types::ToSql) trait."""

    case empty(EmptyError)
    """Empty or comment only SQL"""

    case invalid_query(InvalidQueryError)
    """Error when the SQL is not a `SELECT`, is not read-only."""

    case module_error(ModuleError)
    """An error case available for implementors of custom modules (e.g., [`create_module`](crate::Connection::create_module))."""

    case unwinding_panic(UnwindingPanicError)
    """An unwinding panic occurs in a UDF (user-defined function)."""

    case get_aux_wrong_type(GetAuxWrongTypeError)
    """An error returned when [`Context::get_aux`](crate::functions::Context::get_aux) attempts to retrieve data of a different type than what had been stored using [`Context::set_aux`](crate::functions::Context::set_aux)."""

    case multiple_statement(MultipleStatementError)
    """Error when the SQL contains multiple statements."""

    case no_statement(NoStatementError)
    """Error when the SQL contains multiple statements."""

    case invalid_parameter_count(InvalidParameterCountError)
    """Error when the number of bound parameters does not match the number of parameters in the query. The first `UInt` is how many parameters were given, the 2nd is how many were expected."""

    case blob_size_error(BlobSizeError)
    """Returned from various functions in the Blob IO positional API. For example, [`Blob::raw_read_at_exact`](crate::blob::Blob::raw_read_at_exact) will return it if the blob has insufficient data."""

    case sql_input_error(SQLInputError)
    """Error referencing a specific token in the input SQL."""

    # case init_error(InitError)
    # """Loadable extension initialization error"""

    case invalid_database_index(InvalidDatabaseIndexError)
    """Error when the schema of a particular database is requested, but the index is out of range."""

    case bind_parameter(BindParameterError)
    """Error when the number of parameters given does not match the number the statement expects."""

    case bind_index(BindIndexError)
    """Error when a named parameter is not present in the statement."""

    case row_transform_error(RowTransformError)
    """Failure during row transformation."""

    case transaction_closed_unexpectedly(TransactionClosedUnexpectedlyError)
    """Error when a `Transaction` with the `PANIC` drop behavior is finished without being committed or rolled back."""

    case savepoint_closed_unexpectedly(SavepointClosedUnexpectedlyError)
    """Error when a `Savepoint` with the `PANIC` drop behavior is finished without being committed or rolled back."""

    case invalid_pragma_value(InvalidPragmaValueError)
    """Error when a pragma value is not a type a pragma can take (INTEGER, REAL or TEXT)."""

    case invalid_pragma_keyword(InvalidPragmaKeywordError)
    """Error when a pragma name is not a valid SQL identifier."""

    case function_unavailable(FunctionUnavailableError)
    """An optional SQLite C API function is missing from the loaded libsqlite3."""

    @implicit
    def __init__(out self, var error: SqliteError):
        """Wraps a `SqliteError`.

        Args:
            error: The error to wrap.
        """
        return Self.sqlite_error(error^)

    @implicit
    def __init__(out self, var error: SQLInputError):
        """Wraps a `SQLInputError`.

        Args:
            error: The error to wrap.
        """
        return Self.sql_input_error(error^)

    @implicit
    def __init__(out self, var error: MultipleStatementError):
        """Wraps a `MultipleStatementError`.

        Args:
            error: The error to wrap.
        """
        return Self.multiple_statement(error^)

    @implicit
    def __init__(out self, var error: NoStatementError):
        """Wraps a `NoStatementError`.

        Args:
            error: The error to wrap.
        """
        return Self.no_statement(error^)

    @implicit
    def __init__(out self, var error: QueryReturnedNoRowsError):
        """Wraps a `QueryReturnedNoRowsError`.

        Args:
            error: The error to wrap.
        """
        return Self.query_returned_no_rows(error^)

    @implicit
    def __init__(out self, var error: QueryReturnedMoreThanOneRowError):
        """Wraps a `QueryReturnedMoreThanOneRowError`.

        Args:
            error: The error to wrap.
        """
        return Self.query_returned_more_than_one_row(error^)

    @implicit
    def __init__(out self, var error: InvalidColumnIndexError):
        """Wraps a `InvalidColumnIndexError`.

        Args:
            error: The error to wrap.
        """
        return Self.invalid_column_index(error^)

    @implicit
    def __init__(out self, var error: InvalidColumnNameError):
        """Wraps a `InvalidColumnNameError`.

        Args:
            error: The error to wrap.
        """
        return Self.invalid_column_name(error^)

    @implicit
    def __init__(out self, var error: StatementChangedRowsError):
        """Wraps a `StatementChangedRowsError`.

        Args:
            error: The error to wrap.
        """
        return Self.statement_changed_rows(error^)

    @implicit
    def __init__(out self, var error: BindParameterError):
        """Wraps a `BindParameterError`.

        Args:
            error: The error to wrap.
        """
        return Self.bind_parameter(error^)

    @implicit
    def __init__(out self, var error: BindIndexError):
        """Wraps a `BindIndexError`.

        Args:
            error: The error to wrap.
        """
        return Self.bind_index(error^)

    @implicit
    def __init__(out self, var error: ExecuteReturnedResultsError):
        """Wraps a `ExecuteReturnedResultsError`.

        Args:
            error: The error to wrap.
        """
        return Self.execute_returned_results(error^)

    @implicit
    def __init__(out self, var error: ToSQLError):
        """Wraps a `ToSQLError`.

        Args:
            error: The error to wrap.
        """
        return Self.to_sql_error(error^)

    @implicit
    def __init__(out self, var error: FromSQLError):
        """Wraps a `FromSQLError`.

        Args:
            error: The error to wrap.
        """
        return Self.from_sql_error(error^)

    @implicit
    def __init__(out self, var error: TransactionClosedUnexpectedlyError):
        """Wraps a `TransactionClosedUnexpectedlyError`.

        Args:
            error: The error to wrap.
        """
        return Self.transaction_closed_unexpectedly(error^)

    @implicit
    def __init__(out self, var error: SavepointClosedUnexpectedlyError):
        """Wraps a `SavepointClosedUnexpectedlyError`.

        Args:
            error: The error to wrap.
        """
        return Self.savepoint_closed_unexpectedly(error^)

    @implicit
    def __init__(out self, var error: InvalidPragmaValueError):
        """Wraps a `InvalidPragmaValueError`.

        Args:
            error: The error to wrap.
        """
        return Self.invalid_pragma_value(error^)

    @implicit
    def __init__(out self, var error: InvalidPragmaKeywordError):
        """Wraps a `InvalidPragmaKeywordError`.

        Args:
            error: The error to wrap.
        """
        return Self.invalid_pragma_keyword(error^)

    @implicit
    def __init__(out self, var error: FunctionUnavailableError):
        """Wraps a missing-function error.

        Args:
            error: The missing-function error.
        """
        return Self.function_unavailable(error^)

    @implicit
    def __init__(out self, var error: ColumnConversionError):
        """Wraps a column conversion error.

        Args:
            error: The column conversion error.
        """
        return Self.column_conversion(error^)

    @implicit
    def __init__(out self, var error: RowTransformError):
        """Wraps a row transformation error.

        Args:
            error: The row transformation error.
        """
        return Self.row_transform_error(error^)
