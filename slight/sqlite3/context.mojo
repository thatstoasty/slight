from slight.sqlite3.api import SqliteLibrary, sqlite
from slight.sqlite3.db import sqlite3_connection
from slight.sqlite3.types import SQLITE_LINK_STATIC, FunctionUnavailableError, MutExternalPointer
from slight.sqlite3.value import ResultDestructorFn, sqlite3_value
from std.ffi import c_char, c_int, c_uchar, c_uint, external_call


struct sqlite3_context(Movable):
    """SQL Function Context Object.

    The context in which an SQL function executes is stored in an
    sqlite3_context object.  ^A pointer to an sqlite3_context object
    is always first parameter to `application-defined SQL functions`.
    The application-defined SQL function implementation will pass this
    pointer through into calls to `sqlite3_result_int | sqlite3_result()`,
    `sqlite3_aggregate_context()`, `sqlite3_user_data()`,
    `sqlite3_context_db_handle()`, `sqlite3_get_auxdata()`,
    and/or `sqlite3_set_auxdata()`."""

    pass


def sqlite3_aggregate_count(ctx: MutPointer[sqlite3_context, _]) raises FunctionUnavailableError -> c_int:
    """Number Of Rows In An Aggregate Context (Deprecated).

    This function returns the number of times that the step function of
    an aggregate has been called. This function is deprecated and may
    be removed in a future release of SQLite.

    Args:
        ctx: SQL function context.

    Returns:
        Number of times the aggregate step function has been called.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_aggregate_count`.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_aggregate_count", c_int](ctx)
    else:
        guard case .some(func) = sqlite()._sqlite3_aggregate_count else:
            raise FunctionUnavailableError("sqlite3_aggregate_count")
        return func(ctx)


def sqlite3_aggregate_context(
    ctx: MutPointer[sqlite3_context, _],
    nBytes: c_int,
    lib: SqliteLibrary = SqliteLibrary(),
) -> Optional[MutExternalPointer[NoneType]]:
    """Aggregate Function Context.

    This routine returns a pointer to memory that is unique to the aggregate
    SQL function currently being executed. On the first call, SQLite allocates
    nBytes of memory, zeroes it out, and returns a pointer to it. On subsequent
    calls, the same pointer is returned. This memory is automatically freed
    when the aggregate function finishes.

    This routine is used by aggregate functions to maintain state information
    across multiple invocations of the step function.

    Args:
        ctx: SQL function context pointer.
        nBytes: Number of bytes of memory to allocate on first call.
        lib: The loaded library, if the caller has it, to skip the global lookup.

    Returns:
        Pointer to aggregate context memory, or None if allocation fails.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_aggregate_context", Optional[MutExternalPointer[NoneType]]](ctx, nBytes)
    else:
        return lib.get()._sqlite3_aggregate_context(ctx, nBytes)


def sqlite3_user_data(
    ctx: ImmPointer[sqlite3_context, _], lib: SqliteLibrary = SqliteLibrary()
) -> Optional[MutExternalPointer[NoneType]]:
    """User Data For Functions.

    This routine returns a copy of the pointer that was the pUserData parameter
    (the 5th parameter) of the sqlite3_create_function() or
    sqlite3_create_function16() routine that originally registered the
    application defined function.

    This routine can be used to retrieve user-specific data that was passed
    when the SQL function was created.

    Args:
        ctx: SQL function context pointer.
        lib: The loaded library, if the caller has it, to skip the global lookup.

    Returns:
        User data pointer that was passed during function creation, or None if no user data was set.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_user_data", Optional[MutExternalPointer[NoneType]]](ctx)
    else:
        return lib.get()._sqlite3_user_data(ctx)


def sqlite3_context_db_handle(ctx: MutPointer[sqlite3_context, _]) -> Optional[MutExternalPointer[sqlite3_connection]]:
    """Database Connection For Functions.

    This routine returns a copy of the pointer to the database connection
    (the 1st parameter) of the `sqlite3_create_function` or
    `sqlite3_create_function16` routine that originally registered the
    application defined function.

    Args:
        ctx: SQL function context pointer.

    Returns:
        Database connection handle or None if the context is invalid.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_context_db_handle", Optional[MutExternalPointer[sqlite3_connection]]](ctx)
    else:
        return sqlite()._sqlite3_context_db_handle(ctx)


def sqlite3_get_auxdata(ctx: ImmPointer[sqlite3_context, _], N: c_int) -> Optional[MutExternalPointer[NoneType]]:
    """Function Auxiliary Data.

    This routine returns a pointer to metadata that was previously saved
    by sqlite3_set_auxdata() for the N-th argument of the function. If no
    metadata has been set for that argument, this routine returns NULL.

    Auxiliary data is useful for caching information between multiple
    invocations of the same SQL function within a single statement.

    Args:
        ctx: SQL function context pointer.
        N: Argument index (0-based).

    Returns:
        Auxiliary data pointer, or None if none was set.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_get_auxdata", Optional[MutExternalPointer[NoneType]]](ctx, N)
    else:
        return sqlite()._sqlite3_get_auxdata(ctx, N)


def sqlite3_set_auxdata(
    ctx: MutPointer[sqlite3_context, _],
    N: c_int,
    data: MutPointer[NoneType, _],
    destructor_callback: ResultDestructorFn,
):
    """Function Auxiliary Data.

    This routine saves metadata (auxiliary data) for the N-th argument of
    the SQL function. The metadata can be retrieved later using
    sqlite3_get_auxdata(). The destructor_callback callback is invoked when the
    metadata is no longer needed.

    This is useful for caching expensive computations or parsed data
    structures that can be reused across multiple function calls.

    Args:
        ctx: SQL function context pointer.
        N: Argument index (0-based).
        data: Pointer to auxiliary data to save.
        destructor_callback: Function to call when data should be freed.
    """
    comptime if SQLITE_LINK_STATIC:
        external_call["sqlite3_set_auxdata", NoneType](ctx, N, data, destructor_callback)
    else:
        sqlite()._sqlite3_set_auxdata(ctx, N, data, destructor_callback)


def sqlite3_result_blob64(
    ctx: MutPointer[sqlite3_context, _],
    value: ImmPointer[NoneType, _],
    n: UInt64,
    destructor_callback: ResultDestructorFn,
    lib: SqliteLibrary = SqliteLibrary(),
):
    """Setting The Result Of An SQL Function - BLOB (64-bit).

    This routine sets the result of an application-defined SQL function to
    be a BLOB value. The size is specified as a 64-bit value, allowing for
    very large BLOBs. The destructor_callback callback is invoked to dispose of the
    BLOB after SQLite is done with it.

    Args:
        ctx: SQL function context pointer.
        value: Pointer to BLOB data.
        n: Size of BLOB in bytes (64-bit).
        destructor_callback: Function to call when SQLite is done with the BLOB.
        lib: The loaded library, if the caller has it, to skip the global lookup.
    """
    comptime if SQLITE_LINK_STATIC:
        external_call["sqlite3_result_blob64", NoneType](ctx, value, n, destructor_callback)
    else:
        lib.get()._sqlite3_result_blob64(ctx, value, n, destructor_callback)


def sqlite3_result_double(ctx: MutPointer[sqlite3_context, _], value: Float64, lib: SqliteLibrary = SqliteLibrary()):
    """Setting The Result Of An SQL Function - REAL.

    This routine sets the result of an application-defined SQL function to
    be a floating point value.

    Args:
        ctx: SQL function context pointer.
        value: The floating point value to return.
        lib: The loaded library, if the caller has it, to skip the global lookup.
    """
    comptime if SQLITE_LINK_STATIC:
        external_call["sqlite3_result_double", NoneType](ctx, value)
    else:
        lib.get()._sqlite3_result_double(ctx, value)


def sqlite3_result_error(
    ctx: MutPointer[sqlite3_context, _], msg: ImmPointer[c_char, _], n: c_int, lib: SqliteLibrary = SqliteLibrary()
):
    """Setting The Result Of An SQL Function - Error.

    This routine causes the SQL function to terminate with an error. The
    error message is copied into memory obtained from sqlite3_malloc() so
    the original error message string can be deallocated after this routine
    returns.

    Args:
        ctx: SQL function context pointer.
        msg: Error message text (UTF-8).
        n: Length of error message in bytes, or -1 for None-terminated.
        lib: The loaded library, if the caller has it, to skip the global lookup.
    """
    comptime if SQLITE_LINK_STATIC:
        external_call["sqlite3_result_error", NoneType](ctx, msg, n)
    else:
        lib.get()._sqlite3_result_error(ctx, msg, n)


def sqlite3_result_error_toobig(ctx: MutPointer[sqlite3_context, _]):
    """Setting The Result Of An SQL Function - SQLITE_TOOBIG Error.

    This routine causes the SQL function to terminate with the error code
    SQLITE_TOOBIG, indicating that a string or BLOB is too large.

    Args:
        ctx: SQL function context pointer.
    """
    comptime if SQLITE_LINK_STATIC:
        external_call["sqlite3_result_error_toobig", NoneType](ctx)
    else:
        sqlite()._sqlite3_result_error_toobig(ctx)


def sqlite3_result_error_nomem(ctx: MutPointer[sqlite3_context, _]):
    """Setting The Result Of An SQL Function - SQLITE_NOMEM Error.

    This routine causes the SQL function to terminate with the error code
    SQLITE_NOMEM, indicating an out-of-memory condition.

    Args:
        ctx: SQL function context pointer.
    """
    comptime if SQLITE_LINK_STATIC:
        external_call["sqlite3_result_error_nomem", NoneType](ctx)
    else:
        sqlite()._sqlite3_result_error_nomem(ctx)


def sqlite3_result_error_code(ctx: MutPointer[sqlite3_context, _], code: c_int):
    """Setting The Result Of An SQL Function - Error Code.

    This routine changes the error code returned by the SQL function. By
    default, functions return SQLITE_ERROR, but this can be changed to any
    valid error code using this function.

    Args:
        ctx: SQL function context pointer.
        code: Error code to return (e.g., SQLITE_CONSTRAINT, SQLITE_BUSY).
    """
    comptime if SQLITE_LINK_STATIC:
        external_call["sqlite3_result_error_code", NoneType](ctx, code)
    else:
        sqlite()._sqlite3_result_error_code(ctx, code)


def sqlite3_result_int64(ctx: MutPointer[sqlite3_context, _], value: Int64, lib: SqliteLibrary = SqliteLibrary()):
    """Setting The Result Of An SQL Function - INTEGER (64-bit).

    This routine sets the result of an application-defined SQL function to
    be a 64-bit signed integer value.

    Args:
        ctx: SQL function context pointer.
        value: The 64-bit integer value to return.
        lib: The loaded library, if the caller has it, to skip the global lookup.
    """
    comptime if SQLITE_LINK_STATIC:
        external_call["sqlite3_result_int64", NoneType](ctx, value)
    else:
        lib.get()._sqlite3_result_int64(ctx, value)


def sqlite3_result_null(ctx: MutPointer[sqlite3_context, _], lib: SqliteLibrary = SqliteLibrary()):
    """Setting The Result Of An SQL Function - NULL.

    This routine sets the result of an application-defined SQL function to
    be NULL.

    Args:
        ctx: SQL function context pointer.
        lib: The loaded library, if the caller has it, to skip the global lookup.
    """
    comptime if SQLITE_LINK_STATIC:
        external_call["sqlite3_result_null", NoneType](ctx)
    else:
        lib.get()._sqlite3_result_null(ctx)


def sqlite3_result_text64(
    ctx: MutPointer[sqlite3_context, _],
    value: ImmPointer[c_char, _],
    n: UInt64,
    encoding: c_uchar,
    destructor_callback: ResultDestructorFn,
    lib: SqliteLibrary = SqliteLibrary(),
):
    """Setting The Result Of An SQL Function - TEXT (64-bit).

    This routine sets the result of an application-defined SQL function to
    be a text value. The text size is specified as a 64-bit value, allowing
    for very large text strings. The encoding parameter specifies the text
    encoding (UTF-8 or UTF-16). The destructor_callback callback is invoked to
    dispose of the text after SQLite is done with it.

    Params:
        destructor_callback: Function to call when SQLite is done with the text.

    Args:
        ctx: SQL function context pointer.
        value: Pointer to text data.
        n: Length of text in bytes (64-bit).
        encoding: Text encoding (SQLITE_UTF8 or SQLITE_UTF16).
        destructor_callback: Function to call when SQLite is done with the text.
        lib: The loaded library, if the caller has it, to skip the global lookup.
    """
    comptime if SQLITE_LINK_STATIC:
        external_call["sqlite3_result_text64", NoneType](ctx, value, n, destructor_callback, encoding)
    else:
        lib.get()._sqlite3_result_text64(ctx, value, n, destructor_callback, encoding)


def sqlite3_result_value(
    ctx: MutPointer[sqlite3_context, _], value: MutPointer[sqlite3_value, _], lib: SqliteLibrary = SqliteLibrary()
):
    """Setting The Result Of An SQL Function - Value Copy.

    This routine sets the result of an application-defined SQL function to
    be a copy of the value object passed as the second argument. This is
    useful for passing through values from arguments to results without
    type conversion.

    Args:
        ctx: SQL function context pointer.
        value: Value object to copy as the result.
        lib: The loaded library, if the caller has it, to skip the global lookup.
    """
    comptime if SQLITE_LINK_STATIC:
        external_call["sqlite3_result_value", NoneType](ctx, value)
    else:
        lib.get()._sqlite3_result_value(ctx, value)


def sqlite3_result_pointer(
    ctx: MutPointer[sqlite3_context, _],
    ptr: MutPointer[NoneType, _],
    typeStr: ImmPointer[c_char, _],
    destructor_callback: ResultDestructorFn,
) raises FunctionUnavailableError:
    """Setting The Result Of An SQL Function - Pointer.

    This routine sets the result of an application-defined SQL function to
    be a pointer value. The pointer is tagged with a type string for type
    safety. The destructor_callback callback is invoked to dispose of the pointer
    after SQLite is done with it.

    Args:
        ctx: SQL function context pointer.
        ptr: Pointer value to return.
        typeStr: Type identifier string for type safety.
        destructor_callback: Function to call when SQLite is done with the pointer.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_result_pointer`.
    """
    comptime if SQLITE_LINK_STATIC:
        external_call["sqlite3_result_pointer", NoneType](
            ctx,
            ptr,
            typeStr,
            destructor_callback,
        )
    else:
        guard case .some(func) = sqlite()._sqlite3_result_pointer else:
            raise FunctionUnavailableError("sqlite3_result_pointer")
        func(
            ctx,
            ptr,
            typeStr,
            destructor_callback,
        )


def sqlite3_result_zeroblob(ctx: MutPointer[sqlite3_context, _], n: c_int):
    """Setting The Result Of An SQL Function - Zeroblob.

    This routine sets the result of an application-defined SQL function to
    be a BLOB filled with zeros. The BLOB can later be opened and written
    to using the incremental BLOB I/O routines.

    Args:
        ctx: SQL function context pointer.
        n: Size of the zeroblob in bytes.
    """
    comptime if SQLITE_LINK_STATIC:
        external_call["sqlite3_result_zeroblob", NoneType](ctx, n)
    else:
        sqlite()._sqlite3_result_zeroblob(ctx, n)


def sqlite3_result_subtype(ctx: MutPointer[sqlite3_context, _], subtype: c_uint) raises FunctionUnavailableError:
    """Setting The Subtype Of An SQL Function Result.

    This routine sets the subtype of the result value of an application-defined
    SQL function. The subtype information can be used to pass a limited amount
    of context from one SQL function to another.

    Args:
        ctx: SQL function context pointer.
        subtype: Subtype value to set (application-defined).

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_result_subtype`.
    """
    comptime if SQLITE_LINK_STATIC:
        external_call["sqlite3_result_subtype", NoneType](ctx, subtype)
    else:
        guard case .some(func) = sqlite()._sqlite3_result_subtype else:
            raise FunctionUnavailableError("sqlite3_result_subtype")
        func(ctx, subtype)
