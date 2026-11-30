"""Error handling."""
from std.pathlib import Path
from std.ffi import c_int, CStringSpan

from slight.api import sqlite_ffi
from slight.c.types import MutExternalPointer, sqlite3_connection
from slight.result import SqliteResult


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
        raise SqliteError(
            code=_get_detailed_error_code(db, code),
            message=_get_error_msg(db, code)
        )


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
    return SqliteError(
        code=_get_detailed_error_code(db, code),
        message=_get_error_msg(db, code)
    )


@fieldwise_init
struct SqliteError:
    var code: SqliteResult
    var message: Optional[String]

    def __init__(out self, code: SqliteResult, message: Optional[CStringSpan[_]]):
        self.code = code
        self.message = String(message.value()) if message else None


@fieldwise_init
struct SqliteSingleThreadedMode:
    """Error reported when attempting to open a connection when SQLite was configured to allow single-threaded use only."""
    pass

# @fieldwise_init
# struct FromSqlConversionFailure(UInt, Type, Box<dyn error::Error + Send + Sync + 'static>):
#     """Error when the value of a particular column is requested, but it cannot be converted to the requested Mojo type."""

@fieldwise_init
struct IntegralValueOutOfRange():
    """Error when SQLite gives us an integral value outside the range
    of the requested type (e.g., trying to get the value 1000 into a `u8`).
    The associated `UInt` is the column index, and the associated `Int64` is the value returned by SQLite.
    """

    var index: UInt
    var sqlite_value: Int64

# @fieldwise_init
# struct Utf8Error(UInt, str::Utf8Error):
#     """Error converting a string to UTF-8."""
#     pass

@fieldwise_init
struct NulError():
    """Error converting a string to a C-compatible string because it contained an embedded nul."""
    pass

@fieldwise_init
struct InvalidParameterName():
    """Error when using SQL named parameters and passing a parameter name not present in the SQL."""

    var name: String

@fieldwise_init
struct InvalidPath():
    """Error converting a file path to a string."""

    var path: Path

@fieldwise_init
struct ExecuteReturnedResults:
    """Error returned when an [`execute`](crate::Connection::execute) call returns rows."""

    pass
@fieldwise_init
struct QueryReturnedNoRows:
    """Error when a query that was expected to return at least one row (e.g., for [`queryrow`](crate::Connection::queryrow)) did not return any."""

    pass

@fieldwise_init
struct QueryReturnedMoreThanOneRow:
    """Error when a query that was expected to return only one row (e.g., for [`queryone`](crate::Connection::queryone)) did return more than one."""

    pass

@fieldwise_init
struct InvalidColumnIndex():
    """Error when the value of a particular column is requested, but the index is out of range for the statement."""

    var index: UInt

@fieldwise_init
struct InvalidColumnName():
    """Error when the value of a named column is requested, but no column matches the name for the statement."""

    var name: String

# @fieldwise_init
# struct InvalidColumnType():
#     """Error when the value of a particular column is requested,
#     but the type of the result in that column cannot be converted to the requested Mojo type.
#     """
#     var index: UInt
#     var name: String
#     var type: Type

@fieldwise_init
struct StatementChangedRows():
    """Error when a query that was expected to insert one row did not insert any or insert many."""

    var row_count: UInt

# @fieldwise_init
# struct InvalidParameterType():
#     """Error returned by: - [`functions::Context::get`](crate::functions::Context::get)
#     when the function argument cannot be converted to the requested type. - or [`vtab::Values::get`](crate::vtab::Values::get)
#     when the filter argument cannot be converted to the requested type.
#     """

#     var index: UInt
#     var type: Type

# @fieldwise_init
# struct UserFunctionError():
#     """An error case available for implementors of custom
#     user functions (e.g., [`create_scalar_function`](crate::Connection::create_scalar_function)).
#     """

#     var x: Box<dyn error::Error + Send + Sync + 'static>

@fieldwise_init
struct ToSQLConversionError(Movable, Writable):
    """Error available for the implementors of the [`ToSql`](crate::types::ToSql) trait."""

    var error: Error

@fieldwise_init
struct Empty:
    """Empty or comment only SQL."""
    
    pass

@fieldwise_init
struct InvalidQuery:
    """Error when the SQL is not a `SELECT`, is not read-only."""
    
    pass

@fieldwise_init
struct ModuleError():
    """An error case available for implementors of custom modules (e.g., [`create_module`](crate::Connection::create_module))."""

    var module_name: String

@fieldwise_init
struct UnwindingPanic:
    """An unwinding panic occurs in a UDF (user-defined function)."""

    pass

@fieldwise_init
struct GetAuxWrongTypeError:
    """An error returned when [`Context::get_aux`](crate::functions::Context::get_aux) attempts
    to retrieve data of a different type than what had been stored using [`Context::set_aux`](crate::functions::Context::set_aux).
    """

    pass

@fieldwise_init
struct MultipleStatementError:
    """Error when the SQL contains multiple statements."""
    pass

@fieldwise_init
struct InvalidParameterCount():
    """Error when the number of bound parameters does not match the number of parameters in the query.
    The first `UInt` is how many parameters were given, the 2nd is how many were expected.
    """

    var given: UInt
    var expected: UInt

@fieldwise_init
struct BlobSizeError:
    """Returned from various functions in the Blob IO positional API.
    For example, [`Blob::raw_read_at_exact`](crate::blob::Blob::raw_read_at_exact)
    will return it if the blob has insufficient data.
    """

    pass

@fieldwise_init
struct SqlInputError:
    """Error referencing a specific token in the input SQL."""

    var error: Error
    """Error code."""
    var msg: String
    """Error message."""
    var sql: String
    """SQL input."""
    var offset: c_int
    """Byte offset of the start of invalid token."""


# @fieldwise_init
# struct InitError():
#     """Loadable extension initialization error."""

#     var error: InitError

@fieldwise_init
struct InvalidDatabaseIndex():
    """Error when the schema of a particular database is requested, but the index is out of range."""

    var index: UInt


# enum SlightError():
#     case sqlite_failure(Error, Optional[String])
#     """An error from an underlying SQLite call."""

#     case sqlite_single_threaded_mode
#     """Error reported when attempting to open a connection when SQLite was configured to allow single-threaded use only."""

#     case from_sql_conversion_failure(UInt, Type, Box<dyn error::Error + Send + Sync + 'static>)
#     """Error when the value of a particular column is requested, but it cannot be converted to the requested Mojo type."""

#     case integral_value_out_of_range(UInt, Int64)
#     """Error when SQLite gives us an integral value outside the range
#     of the requested type (e.g., trying to get the value 1000 into a `u8`).
#     The associated `UInt` is the column index, and the associated `Int64` is the value returned by SQLite."""

#     case utf8_error(UInt, str::Utf8Error)
#     """Error converting a string to UTF-8."""

#     case nul_error(NulError)
#     """Error converting a string to a C-compatible string because it contained an embedded nul."""

#     case invalid_parameter_name(String)
#     """Error when using SQL named parameters and passing a parameter name not present in the SQL."""

#     case invalid_path(PathBuf)
#     """Error converting a file path to a string."""

#     case execute_returned_results
#     """Error returned when an [`execute`](crate::Connection::execute) call returns rows."""

#     case query_returned_no_rows
#     """Error when a query that was expected to return at least one row (e.g., for [`query_row`](crate::Connection::query_row)) did not return any."""

#     case query_returned_more_than_one_row
#     """Error when a query that was expected to return only one row (e.g., for [`query_one`](crate::Connection::query_one)) did return more than one."""

#     case invalid_column_index(UInt)
#     """Error when the value of a particular column is requested, but the index is out of range for the statement."""

#     case invalid_column_name(String)
#     """Error when the value of a named column is requested, but no column matches the name for the statement."""

#     case invalid_column_type(UInt, String, Type)
#     """Error when the value of a particular column is requested, but the type of the result in that column cannot be converted to the requested Mojo type."""
    
#     case statement_changed_rows(UInt)
#     """Error when a query that was expected to insert one row did not insert any or insert many."""

#     case invalid_parameter_type(UInt, Type)
#     """Error returned by: - [`functions::Context::get`](crate::functions::Context::get) when the function argument cannot be converted to the requested type. - or [`vtab::Values::get`](crate::vtab::Values::get) when the filter argument cannot be converted to the requested type."""

#     case user_function_error(Box<dyn error::Error + Send + Sync + 'static>)
#     """An error case available for implementors of custom user functions (e.g., [`create_scalar_function`](crate::Connection::create_scalar_function))."""

#     case to_sql_conversion_failure(Box<dyn error::Error + Send + Sync + 'static>)
#     """Error available for the implementors of the [`ToSql`](crate::types::ToSql) trait."""

#     case empty
#     """Empty or comment only SQL"""

#     case invalid_query
#     """Error when the SQL is not a `SELECT`, is not read-only."""

#     case module_error(String)
#     """An error case available for implementors of custom modules (e.g., [`create_module`](crate::Connection::create_module))."""

#     case unwinding_panic
#     """An unwinding panic occurs in a UDF (user-defined function)."""

#     case get_aux_wrong_type
#     """An error returned when [`Context::get_aux`](crate::functions::Context::get_aux) attempts to retrieve data of a different type than what had been stored using [`Context::set_aux`](crate::functions::Context::set_aux)."""

#     case multiple_statement
#     """Error when the SQL contains multiple statements."""

#     case invalid_parameter_count(UInt, UInt)
#     """Error when the number of bound parameters does not match the number of parameters in the query. The first `UInt` is how many parameters were given, the 2nd is how many were expected."""

#     case blob_size_error
#     """Returned from various functions in the Blob IO positional API. For example, [`Blob::raw_read_at_exact`](crate::blob::Blob::raw_read_at_exact) will return it if the blob has insufficient data."""

#     # case sql_input_error {
#     #     """error code
#     #     error: ffi::Error,
#     #     """error message
#     #     msg: String,
#     #     """SQL input
#     #     sql: String,
#     #     """byte offset of the start of invalid token
#     #     offset: c_int,
#     # }
#     # """Error referencing a specific token in the input SQL"""

#     case init_error(ffi::InitError)
#     """Loadable extension initialization error"""

#     case invalid_database_index(UInt)
#     """Error when the schema of a particular database is requested, but the index is out of range."""