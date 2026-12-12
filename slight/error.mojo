"""Error handling."""
from std.ffi import c_int, CStringSpan

from slight.api import sqlite_ffi
from slight.c.types import MutExternalPointer, sqlite3_connection
from slight.types.from_sql import FromSQLError
from slight.types.to_sql import ToSQLError
from slight.statement import InvalidColumnIndexError, InvalidColumnNameError
from slight.result import SqliteResult
from slight.params import InvalidParameterCountError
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
struct ExecuteReturnedResultsError(Copyable, Writable):
    """Error returned when an [`execute`](crate::Connection::execute) call returns rows."""

    pass


@fieldwise_init
struct QueryReturnedNoRowsError(Copyable, Writable):
    """Error when a query that was expected to return a row (e.g. `Connection.one_row`) did not return any."""

    pass


@fieldwise_init
struct QueryReturnedMoreThanOneRowError(Copyable, Writable):
    """Error when a query that was expected to return exactly one row (e.g. `Connection.one_row`) returned more."""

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
struct MultipleStatementError(Copyable, Writable):
    """Error when the SQL contains multiple statements."""

    pass


@fieldwise_init
struct NoStatementError(Copyable, Writable):
    """Error when the SQL contains no statement."""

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


__union PrepareError(Copyable, Writable):
    """Why SQL could not be compiled into a statement."""

    case sqlite(SqliteError)
    """SQLite rejected the SQL without saying where."""

    case sql_input(SQLInputError)
    """SQLite rejected the SQL at a known offset, e.g. a syntax error or unknown column."""

    case multiple_statements(MultipleStatementError)
    """The SQL contains more than one statement."""

    case no_statement(NoStatementError)
    """The SQL is empty or only a comment."""

    @implicit
    def __init__(out self, var error: SqliteError):
        """Wraps a `SqliteError`.

        Args:
            error: The error to wrap.
        """
        self = Self.sqlite(error^)

    @implicit
    def __init__(out self, var error: SQLInputError):
        """Wraps a `SQLInputError`.

        Args:
            error: The error to wrap.
        """
        self = Self.sql_input(error^)

    @implicit
    def __init__(out self, var error: MultipleStatementError):
        """Wraps a `MultipleStatementError`.

        Args:
            error: The error to wrap.
        """
        self = Self.multiple_statements(error^)

    @implicit
    def __init__(out self, var error: NoStatementError):
        """Wraps a `NoStatementError`.

        Args:
            error: The error to wrap.
        """
        self = Self.no_statement(error^)

    def sqlite_error(self) -> Optional[SqliteError]:
        """Returns the SQLite error behind this one, if there is one.

        Returns:
            The `SqliteError`, or `None` for an error slight detected itself.
        """
        match self:
            case .sqlite(e):
                return e.copy()
            case .sql_input(e):
                return e.error.copy()
            case _:
                return None


__union BindError(Copyable, Writable):
    """Why parameters could not be bound to a statement."""

    case parameter_count(InvalidParameterCountError)
    """The number of parameters given does not match the number the statement expects."""

    case index(BindIndexError)
    """A parameter index or name is not present in the statement."""

    case to_sql(ToSQLError)
    """A parameter value could not be converted to a SQLite value."""

    case sqlite(SqliteError)
    """SQLite rejected the bind call."""

    case function_unavailable(FunctionUnavailableError)
    """The bind function is missing from the loaded libsqlite3 (e.g. `sqlite3_bind_pointer`)."""

    @implicit
    def __init__(out self, var error: FunctionUnavailableError):
        """Wraps a `FunctionUnavailableError`.

        Args:
            error: The error to wrap.
        """
        self = Self.function_unavailable(error^)

    @implicit
    def __init__(out self, var error: SqliteError):
        """Wraps a `SqliteError`.

        Args:
            error: The error to wrap.
        """
        self = Self.sqlite(error^)

    @implicit
    def __init__(out self, var error: InvalidParameterCountError):
        """Wraps a `InvalidParameterCountError`.

        Args:
            error: The error to wrap.
        """
        self = Self.parameter_count(error^)

    @implicit
    def __init__(out self, var error: BindIndexError):
        """Wraps a `BindIndexError`.

        Args:
            error: The error to wrap.
        """
        self = Self.index(error^)

    @implicit
    def __init__(out self, var error: ToSQLError):
        """Wraps a `ToSQLError`.

        Args:
            error: The error to wrap.
        """
        self = Self.to_sql(error^)

    def sqlite_error(self) -> Optional[SqliteError]:
        """Returns the SQLite error behind this one, if there is one.

        Returns:
            The `SqliteError`, or `None` for an error slight detected itself.
        """
        match self:
            case .sqlite(e):
                return e.copy()
            case _:
                return None


__union ColumnError(Copyable, Writable):
    """Why a result column could not be read."""

    case invalid_index(InvalidColumnIndexError)
    """The column index is out of range for the statement."""

    case invalid_name(InvalidColumnNameError)
    """No column of the statement has the requested name."""

    case conversion(ColumnConversionError)
    """The column value cannot be converted to the requested Mojo type."""

    case sqlite(SqliteError)
    """SQLite failed to produce the column's data, e.g. out of memory."""

    case function_unavailable(FunctionUnavailableError)
    """A column metadata function (e.g. `sqlite3_column_decltype`) is missing from the loaded libsqlite3."""

    @implicit
    def __init__(out self, var error: FunctionUnavailableError):
        """Wraps a `FunctionUnavailableError`.

        Args:
            error: The error to wrap.
        """
        self = Self.function_unavailable(error^)

    @implicit
    def __init__(out self, var error: SqliteError):
        """Wraps a `SqliteError`.

        Args:
            error: The error to wrap.
        """
        self = Self.sqlite(error^)

    @implicit
    def __init__(out self, var error: InvalidColumnIndexError):
        """Wraps a `InvalidColumnIndexError`.

        Args:
            error: The error to wrap.
        """
        self = Self.invalid_index(error^)

    @implicit
    def __init__(out self, var error: InvalidColumnNameError):
        """Wraps a `InvalidColumnNameError`.

        Args:
            error: The error to wrap.
        """
        self = Self.invalid_name(error^)

    @implicit
    def __init__(out self, var error: ColumnConversionError):
        """Wraps a `ColumnConversionError`.

        Args:
            error: The error to wrap.
        """
        self = Self.conversion(error^)

    def sqlite_error(self) -> Optional[SqliteError]:
        """Returns the SQLite error behind this one, if there is one.

        Returns:
            The `SqliteError`, or `None` for an error slight detected itself.
        """
        match self:
            case .sqlite(e):
                return e.copy()
            case _:
                return None


__union QueryError(Copyable, Writable):
    """A query returned a different result than the method expects."""

    case sqlite(SqliteError)
    """SQLite failed to produce the column's data, e.g. out of memory."""

    case no_rows(QueryReturnedNoRowsError)
    """A query expected to return a row returned none."""

    case more_than_one_row(QueryReturnedMoreThanOneRowError)
    """A query expected to return exactly one row returned more."""

    case execute_returned_results(ExecuteReturnedResultsError)
    """`execute` was used for a statement that returns rows."""

    case changed_rows(StatementChangedRowsError)
    """A statement expected to change exactly one row changed none or several."""

    @implicit
    def __init__(out self, var error: SqliteError):
        """Wraps a `SqliteError`.

        Args:
            error: The error to wrap.
        """
        self = Self.sqlite(error^)

    @implicit
    def __init__(out self, var error: QueryReturnedNoRowsError):
        """Wraps a `QueryReturnedNoRowsError`.

        Args:
            error: The error to wrap.
        """
        self = Self.no_rows(error^)

    @implicit
    def __init__(out self, var error: QueryReturnedMoreThanOneRowError):
        """Wraps a `QueryReturnedMoreThanOneRowError`.

        Args:
            error: The error to wrap.
        """
        self = Self.more_than_one_row(error^)

    @implicit
    def __init__(out self, var error: ExecuteReturnedResultsError):
        """Wraps a `ExecuteReturnedResultsError`.

        Args:
            error: The error to wrap.
        """
        self = Self.execute_returned_results(error^)

    @implicit
    def __init__(out self, var error: StatementChangedRowsError):
        """Wraps a `StatementChangedRowsError`.

        Args:
            error: The error to wrap.
        """
        self = Self.changed_rows(error^)


__union TransactionError(Copyable, Writable):
    """A transaction or savepoint was dropped without being committed or rolled back."""

    case transaction_closed(TransactionClosedUnexpectedlyError)
    """A `Transaction` with the `PANIC` drop behavior was finished without being committed or rolled back."""

    case savepoint_closed(SavepointClosedUnexpectedlyError)
    """A `Savepoint` with the `PANIC` drop behavior was finished without being committed or rolled back."""

    @implicit
    def __init__(out self, var error: TransactionClosedUnexpectedlyError):
        """Wraps a `TransactionClosedUnexpectedlyError`.

        Args:
            error: The error to wrap.
        """
        self = Self.transaction_closed(error^)

    @implicit
    def __init__(out self, var error: SavepointClosedUnexpectedlyError):
        """Wraps a `SavepointClosedUnexpectedlyError`.

        Args:
            error: The error to wrap.
        """
        self = Self.savepoint_closed(error^)


__union PragmaError(Copyable, Writable):
    """A pragma name or value is not valid."""

    case invalid_keyword(InvalidPragmaKeywordError)
    """The pragma name is not a valid SQL identifier."""

    case invalid_value(InvalidPragmaValueError)
    """The pragma value is not a type a pragma can take (INTEGER, REAL or TEXT)."""

    @implicit
    def __init__(out self, var error: InvalidPragmaKeywordError):
        """Wraps a `InvalidPragmaKeywordError`.

        Args:
            error: The error to wrap.
        """
        self = Self.invalid_keyword(error^)

    @implicit
    def __init__(out self, var error: InvalidPragmaValueError):
        """Wraps a `InvalidPragmaValueError`.

        Args:
            error: The error to wrap.
        """
        self = Self.invalid_value(error^)


__union SqliteCallError(Copyable, Writable):
    """A call into SQLite failed, or the function isn't in the loaded libsqlite3.

    Raised by methods that wrap a single SQLite C function, most of them optional ones such as
    `sqlite3_serialize` or `sqlite3_wal_checkpoint_v2`. Converting it to `SlightError` unwraps it
    into `SlightError.sqlite` or `SlightError.function_unavailable`.
    """

    case sqlite(SqliteError)
    """The SQLite call returned an error."""

    case function_unavailable(FunctionUnavailableError)
    """The SQLite C function is missing from the loaded libsqlite3."""

    @implicit
    def __init__(out self, var error: SqliteError):
        """Wraps a `SqliteError`.

        Args:
            error: The error to wrap.
        """
        self = Self.sqlite(error^)

    @implicit
    def __init__(out self, var error: FunctionUnavailableError):
        """Wraps a `FunctionUnavailableError`.

        Args:
            error: The error to wrap.
        """
        self = Self.function_unavailable(error^)

    def sqlite_error(self) -> Optional[SqliteError]:
        """Returns the SQLite error, if the call reached SQLite.

        Returns:
            The `SqliteError`, or `None` if the function was unavailable.
        """
        match self:
            case .sqlite(e):
                return e.copy()
            case _:
                return None


__union SlightError(Copyable, Writable):
    """Every error the `slight` API can raise.

    The cases group errors by what failed, and the groups are smaller unions you can match on
    directly: `case .column(.invalid_index(e)):`. Methods that can only fail one way raise the
    group itself, e.g. `Row.get` raises `ColumnError`. Every error type converts to `SlightError`
    implicitly, so a function that raises `SlightError` can raise or propagate any of them.

    To check for a particular SQLite failure wherever it happened, use `sqlite_error()` or
    `code()`: `if e.code() == SqliteResult.CONSTRAINT_UNIQUE:`.
    """

    case sqlite(SqliteError)
    """An error from an underlying SQLite call."""

    case prepare(PrepareError)
    """SQL could not be compiled into a statement."""

    case bind(BindError)
    """Parameters could not be bound to a statement."""

    case column(ColumnError)
    """A result column could not be read."""

    case query(QueryError)
    """A query returned a different result than the method expects."""

    case transform(RowTransformError)
    """A row transform function or callback raised."""

    case transaction(TransactionError)
    """A transaction or savepoint was dropped without being committed or rolled back."""

    case pragma(PragmaError)
    """A pragma name or value is not valid."""

    case from_sql(FromSQLError)
    """A SQLite value could not be converted to the requested Mojo type."""

    case function_unavailable(FunctionUnavailableError)
    """An optional SQLite C API function is missing from the loaded libsqlite3."""

    @implicit
    def __init__(out self, var error: SqliteError):
        """Wraps a `SqliteError`.

        Args:
            error: The error to wrap.
        """
        self = Self.sqlite(error^)

    @implicit
    def __init__(out self, var error: PrepareError):
        """Wraps a `PrepareError`.

        Args:
            error: The error to wrap.
        """
        self = Self.prepare(error^)

    @implicit
    def __init__(out self, var error: SqliteCallError):
        """Unwraps a `SqliteCallError` into the `sqlite` or `function_unavailable` case.

        Args:
            error: The error to unwrap.
        """
        match error:
            case .sqlite(e):
                self = Self.sqlite(e.copy())
            case .function_unavailable(e):
                self = Self.function_unavailable(e.copy())

    @implicit
    def __init__(out self, var error: BindError):
        """Wraps a `BindError`.

        Args:
            error: The error to wrap.
        """
        self = Self.bind(error^)

    @implicit
    def __init__(out self, var error: ColumnError):
        """Wraps a `ColumnError`.

        Args:
            error: The error to wrap.
        """
        self = Self.column(error^)

    @implicit
    def __init__(out self, var error: QueryError):
        """Wraps a `QueryError`.

        Args:
            error: The error to wrap.
        """
        self = Self.query(error^)

    @implicit
    def __init__(out self, var error: RowTransformError):
        """Wraps a `RowTransformError`.

        Args:
            error: The error to wrap.
        """
        self = Self.transform(error^)

    @implicit
    def __init__(out self, var error: TransactionError):
        """Wraps a `TransactionError`.

        Args:
            error: The error to wrap.
        """
        self = Self.transaction(error^)

    @implicit
    def __init__(out self, var error: PragmaError):
        """Wraps a `PragmaError`.

        Args:
            error: The error to wrap.
        """
        self = Self.pragma(error^)

    @implicit
    def __init__(out self, var error: FromSQLError):
        """Wraps a `FromSQLError`.

        Args:
            error: The error to wrap.
        """
        self = Self.from_sql(error^)

    @implicit
    def __init__(out self, var error: FunctionUnavailableError):
        """Wraps a `FunctionUnavailableError`.

        Args:
            error: The error to wrap.
        """
        self = Self.function_unavailable(error^)

    @implicit
    def __init__(out self, var error: SQLInputError):
        """Wraps a `SQLInputError` in its `PrepareError` group.

        Args:
            error: The error to wrap.
        """
        self = Self.prepare(PrepareError(error^))

    @implicit
    def __init__(out self, var error: MultipleStatementError):
        """Wraps a `MultipleStatementError` in its `PrepareError` group.

        Args:
            error: The error to wrap.
        """
        self = Self.prepare(PrepareError(error^))

    @implicit
    def __init__(out self, var error: NoStatementError):
        """Wraps a `NoStatementError` in its `PrepareError` group.

        Args:
            error: The error to wrap.
        """
        self = Self.prepare(PrepareError(error^))

    @implicit
    def __init__(out self, var error: InvalidParameterCountError):
        """Wraps a `InvalidParameterCountError` in its `BindError` group.

        Args:
            error: The error to wrap.
        """
        self = Self.bind(BindError(error^))

    @implicit
    def __init__(out self, var error: BindIndexError):
        """Wraps a `BindIndexError` in its `BindError` group.

        Args:
            error: The error to wrap.
        """
        self = Self.bind(BindError(error^))

    @implicit
    def __init__(out self, var error: ToSQLError):
        """Wraps a `ToSQLError` in its `BindError` group.

        Args:
            error: The error to wrap.
        """
        self = Self.bind(BindError(error^))

    @implicit
    def __init__(out self, var error: InvalidColumnIndexError):
        """Wraps a `InvalidColumnIndexError` in its `ColumnError` group.

        Args:
            error: The error to wrap.
        """
        self = Self.column(ColumnError(error^))

    @implicit
    def __init__(out self, var error: InvalidColumnNameError):
        """Wraps a `InvalidColumnNameError` in its `ColumnError` group.

        Args:
            error: The error to wrap.
        """
        self = Self.column(ColumnError(error^))

    @implicit
    def __init__(out self, var error: ColumnConversionError):
        """Wraps a `ColumnConversionError` in its `ColumnError` group.

        Args:
            error: The error to wrap.
        """
        self = Self.column(ColumnError(error^))

    @implicit
    def __init__(out self, var error: QueryReturnedNoRowsError):
        """Wraps a `QueryReturnedNoRowsError` in its `QueryError` group.

        Args:
            error: The error to wrap.
        """
        self = Self.query(QueryError(error^))

    @implicit
    def __init__(out self, var error: QueryReturnedMoreThanOneRowError):
        """Wraps a `QueryReturnedMoreThanOneRowError` in its `QueryError` group.

        Args:
            error: The error to wrap.
        """
        self = Self.query(QueryError(error^))

    @implicit
    def __init__(out self, var error: ExecuteReturnedResultsError):
        """Wraps a `ExecuteReturnedResultsError` in its `QueryError` group.

        Args:
            error: The error to wrap.
        """
        self = Self.query(QueryError(error^))

    @implicit
    def __init__(out self, var error: StatementChangedRowsError):
        """Wraps a `StatementChangedRowsError` in its `QueryError` group.

        Args:
            error: The error to wrap.
        """
        self = Self.query(QueryError(error^))

    @implicit
    def __init__(out self, var error: TransactionClosedUnexpectedlyError):
        """Wraps a `TransactionClosedUnexpectedlyError` in its `TransactionError` group.

        Args:
            error: The error to wrap.
        """
        self = Self.transaction(TransactionError(error^))

    @implicit
    def __init__(out self, var error: SavepointClosedUnexpectedlyError):
        """Wraps a `SavepointClosedUnexpectedlyError` in its `TransactionError` group.

        Args:
            error: The error to wrap.
        """
        self = Self.transaction(TransactionError(error^))

    @implicit
    def __init__(out self, var error: InvalidPragmaKeywordError):
        """Wraps a `InvalidPragmaKeywordError` in its `PragmaError` group.

        Args:
            error: The error to wrap.
        """
        self = Self.pragma(PragmaError(error^))

    @implicit
    def __init__(out self, var error: InvalidPragmaValueError):
        """Wraps a `InvalidPragmaValueError` in its `PragmaError` group.

        Args:
            error: The error to wrap.
        """
        self = Self.pragma(PragmaError(error^))

    def sqlite_error(self) -> Optional[SqliteError]:
        """Returns the SQLite error behind this one, wherever it is nested.

        Returns:
            The `SqliteError`, or `None` for an error slight detected itself.
        """
        match self:
            case .sqlite(e):
                return e.copy()
            case .prepare(e):
                return e.sqlite_error()
            case .bind(e):
                return e.sqlite_error()
            case .column(e):
                return e.sqlite_error()
            case _:
                return None

    def code(self) -> Optional[SqliteResult]:
        """Returns the SQLite result code behind this error, wherever it is nested.

        Returns:
            The (extended, when available) result code, or `None` for an error slight detected itself.
        """
        var error = self.sqlite_error()
        if not error:
            return None
        return error.value().code
