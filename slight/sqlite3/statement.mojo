from slight.sqlite3.api import SqliteLibrary, sqlite
from slight.sqlite3.db import sqlite3_connection
from slight.sqlite3.types import SQLITE_LINK_STATIC, FunctionUnavailableError, ImmExternalPointer, MutExternalPointer
from slight.sqlite3.value import ResultDestructorFn, sqlite3_value
from std.ffi import c_char, c_int, c_uchar, c_uint, external_call


struct sqlite3_stmt(Movable):
    """Prepared Statement Object.

    An instance of this object represents a single SQL statement that
    has been compiled into binary form and is ready to be evaluated.
    Think of each SQL statement as a separate computer program.  The
    original SQL text is source code.  A prepared statement object
    is the compiled object code.  All SQL must be converted into a
    prepared statement before it can be run.
    The life-cycle of a prepared statement object usually goes like this:

    1. Create the prepared statement object using `sqlite3_prepare_v2()`.
    2. Bind values to `parameters` using the `sqlite3_bind_()` interfaces.
    3. Run the SQL by calling `sqlite3_step()` one or more times.
    4. Reset the prepared statement using `sqlite3_reset()` then go back
        to step 2.  Do this zero or more times.
    5. Destroy the object using `sqlite3_finalize()`.
    """

    pass


def sqlite3_prepare_v2[
    tail_origin1: ImmOrigin,
    //,
](
    db: MutPointer[sqlite3_connection, _],
    zSql: ImmPointer[c_char, _],
    nByte: c_int,
    ppStmt: MutPointer[Optional[MutPointer[sqlite3_stmt, _]], _],
    pzTail: MutPointer[ImmPointer[c_char, tail_origin1], _],
) -> c_int:
    """Compile an SQL statement into a prepared statement object (Version 2).

    This function compiles SQL text into a prepared statement object that
    can be executed using sqlite3_step() and other prepared statement APIs.
    This is the recommended version for most applications, as it provides
    better error handling and performance compared to the original
    sqlite3_prepare() function.

    Args:
        db: Database connection handle.
        zSql: UTF-8 encoded SQL statement text.
        nByte: Maximum length of zSql in bytes (or -1 for None-terminated).
        ppStmt: OUT: Compiled prepared statement object.
        pzTail: OUT: Pointer to unused portion of zSql (or None).

    Returns:
        SQLITE_OK on success, or an error code on failure.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_prepare_v2", c_int](db, zSql, nByte, ppStmt, pzTail)
    else:
        return sqlite()._sqlite3_prepare_v2(db, zSql, nByte, ppStmt, pzTail)


def sqlite3_prepare_v3(
    db: MutPointer[sqlite3_connection, _],
    zSql: ImmPointer[c_char, _],
    nByte: c_int,
    prepFlags: c_uint,
    ppStmt: MutPointer[Optional[MutPointer[sqlite3_stmt, _]], _],
    pzTail: MutPointer[ImmPointer[c_char, _], _],
    lib: SqliteLibrary = SqliteLibrary(),
) -> c_int:
    """Compile an SQL statement into a prepared statement object (Version 3).

    This function is similar to sqlite3_prepare_v2() but adds a prepFlags
    parameter that provides additional control over the prepared statement.
    Flags can be used to enable or disable certain optimizations or behaviors.

    Common flags include:
    - SQLITE_PREPARE_PERSISTENT: Prepared statement is likely to be retained
        for a long time and should be optimized accordingly.
    - SQLITE_PREPARE_NORMALIZE: Return normalized SQL text.
    - SQLITE_PREPARE_NO_VTAB: Do not invoke virtual table xConnect methods.

    Args:
        db: Database connection handle.
        zSql: UTF-8 encoded SQL statement text.
        nByte: Maximum length of zSql in bytes (or -1 for None-terminated).
        prepFlags: Flags controlling statement preparation.
        ppStmt: OUT: Compiled prepared statement object.
        pzTail: OUT: Pointer to unused portion of zSql (or None).
        lib: The loaded library, if the caller has it, to skip the global lookup.

    Returns:
        SQLITE_OK on success, or an error code on failure.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_prepare_v3", c_int](db, zSql, nByte, prepFlags, ppStmt, pzTail)
    else:
        return lib.get()._sqlite3_prepare_v3(db, zSql, nByte, prepFlags, ppStmt, pzTail)


def sqlite3_sql(pStmt: ImmPointer[sqlite3_stmt, _]) -> Optional[ImmExternalPointer[c_char]]:
    """Retrieve the SQL text of a prepared statement.

    Returns a pointer to a copy of the UTF-8 SQL text used to create the
    prepared statement if that statement was compiled using sqlite3_prepare_v2()
    or its variants.

    Args:
        pStmt: Pointer to the prepared statement.

    Returns:
        Pointer to the SQL text used to create the statement.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_sql", Optional[ImmExternalPointer[c_char]]](pStmt)
    else:
        return sqlite()._sqlite3_sql(pStmt)


def sqlite3_expanded_sql(pStmt: ImmPointer[sqlite3_stmt, _]) -> Optional[MutExternalPointer[c_char]]:
    """Retrieve SQL with bound parameters expanded.

    Returns a pointer to a UTF-8 string containing the SQL text of the
    prepared statement with bound parameters expanded inline. This is useful
    for debugging and logging purposes.

    Args:
        pStmt: Pointer to the prepared statement.

    Returns:
        Pointer to the expanded SQL text, or None if out of memory.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_expanded_sql", Optional[MutExternalPointer[c_char]]](pStmt)
    else:
        return sqlite()._sqlite3_expanded_sql(pStmt)


def sqlite3_stmt_readonly(pStmt: ImmPointer[sqlite3_stmt, _]) -> c_int:
    """Determine if a prepared statement is read-only.

    Returns true (non-zero) if and only if the prepared statement makes
    no direct changes to the content of the database file. Note that
    application-defined SQL functions or virtual tables might change
    the database indirectly as a side effect.

    Args:
        pStmt: Pointer to the prepared statement.

    Returns:
        Non-zero if the statement is read-only, zero if it writes.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_stmt_readonly", c_int](pStmt)
    else:
        return sqlite()._sqlite3_stmt_readonly(pStmt)


def sqlite3_stmt_isexplain(pStmt: ImmPointer[sqlite3_stmt, _]) raises FunctionUnavailableError -> c_int:
    """Query The EXPLAIN Setting For A Prepared Statement.

    This routine returns 0 if the prepared statement is a normal statement,
    1 if it is an EXPLAIN statement, or 2 if it is an EXPLAIN QUERY PLAN
    statement. This information can be useful for logging and debugging purposes.

    Args:
        pStmt: Pointer to the prepared statement.

    Returns:
        0 for normal statement, 1 for EXPLAIN, 2 for EXPLAIN QUERY PLAN.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_stmt_isexplain`.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_stmt_isexplain", c_int](pStmt)
    else:
        guard case .some(func) = sqlite()._sqlite3_stmt_isexplain else:
            raise FunctionUnavailableError("sqlite3_stmt_isexplain")
        return func(pStmt)


def sqlite3_stmt_busy(pStmt: Optional[MutPointer[sqlite3_stmt, _]]) -> c_int:
    """Determine If A Prepared Statement Has Been Reset.

    This interface returns true (non-zero) if the prepared statement has
    been stepped at least once using sqlite3_step() but has neither run
    to completion (returned SQLITE_DONE from sqlite3_step()) nor been
    reset using sqlite3_reset(). Returns false (zero) otherwise.

    Args:
        pStmt: Pointer to the prepared statement.

    Returns:
        Non-zero if the statement is busy, zero otherwise.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_stmt_busy", c_int](pStmt)
    else:
        return sqlite()._sqlite3_stmt_busy(pStmt)


def sqlite3_bind_blob64(
    pStmt: MutPointer[sqlite3_stmt, _],
    idx: c_int,
    value: ImmPointer[NoneType, _],
    n: UInt64,
    destructor_callback: ResultDestructorFn,
    lib: SqliteLibrary = SqliteLibrary(),
) -> c_int:
    """Binding Values To Prepared Statements - BLOB (64-bit).

    This routine binds a BLOB value to a parameter in a prepared statement.
    The BLOB size is specified as a 64-bit value, allowing for very large
    BLOBs. The destructor_callback callback is invoked to dispose of the BLOB after
    SQLite is done with it.

    Args:
        pStmt: Prepared statement.
        idx: Index of the parameter (1-based).
        value: Pointer to BLOB data.
        n: Size of BLOB in bytes (64-bit).
        destructor_callback: Function to call when SQLite is done with the BLOB.
        lib: The loaded library, if the caller has it, to skip the global lookup.

    Returns:
        SQLITE_OK on success, or an error code on failure.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_bind_blob64", c_int](pStmt, idx, value, n, destructor_callback)
    else:
        return lib.get()._sqlite3_bind_blob64(pStmt, idx, value, n, destructor_callback)


def sqlite3_bind_double(
    pStmt: MutPointer[sqlite3_stmt, _], idx: c_int, value: Float64, lib: SqliteLibrary = SqliteLibrary()
) -> c_int:
    """Binding Values To Prepared Statements - REAL.

    This routine binds a floating point value to a parameter in a prepared statement.
    The parameter is identified by its index (1-based).

    Args:
        pStmt: Prepared statement.
        idx: Index of the parameter (1-based).
        value: The floating point value to bind.
        lib: The loaded library, if the caller has it, to skip the global lookup.

    Returns:
        SQLITE_OK on success, or an error code on failure.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_bind_double", c_int](pStmt, idx, value)
    else:
        return lib.get()._sqlite3_bind_double(pStmt, idx, value)


def sqlite3_bind_int64(
    pStmt: MutPointer[sqlite3_stmt, _], idx: c_int, value: Int64, lib: SqliteLibrary = SqliteLibrary()
) -> c_int:
    """Binding Values To Prepared Statements - INTEGER (64-bit).

    This routine binds a 64-bit signed integer value to a parameter in a
    prepared statement. The parameter is identified by its index (1-based).

    Args:
        pStmt: Prepared statement.
        idx: Index of the parameter (1-based).
        value: The 64-bit integer value to bind.
        lib: The loaded library, if the caller has it, to skip the global lookup.

    Returns:
        SQLITE_OK on success, or an error code on failure.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_bind_int64", c_int](pStmt, idx, value)
    else:
        return lib.get()._sqlite3_bind_int64(pStmt, idx, value)


def sqlite3_bind_null(pStmt: MutPointer[sqlite3_stmt, _], idx: c_int, lib: SqliteLibrary = SqliteLibrary()) -> c_int:
    """Binding Values To Prepared Statements - NULL.

    This routine binds a NULL value to a parameter in a prepared statement.
    The parameter is identified by its index (1-based).

    Args:
        pStmt: Prepared statement.
        idx: Index of the parameter (1-based).
        lib: The loaded library, if the caller has it, to skip the global lookup.

    Returns:
        SQLITE_OK on success, or an error code on failure.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_bind_null", c_int](pStmt, idx)
    else:
        return lib.get()._sqlite3_bind_null(pStmt, idx)


def sqlite3_bind_text64(
    pStmt: MutPointer[sqlite3_stmt, _],
    idx: c_int,
    value: ImmPointer[c_char, _],
    n: UInt64,
    encoding: c_uchar,
    destructor_callback: ResultDestructorFn,
    lib: SqliteLibrary = SqliteLibrary(),
) -> c_int:
    """Binding Values To Prepared Statements - TEXT (64-bit).

    This routine binds a text value to a parameter in a prepared statement.
    The text size is specified as a 64-bit value, allowing for very large
    text strings. The encoding parameter specifies the text encoding (UTF-8
    or UTF-16). The destructor_callback callback is invoked to dispose of the text
    after SQLite is done with it.

    Args:
        pStmt: Prepared statement.
        idx: Index of the parameter (1-based).
        value: Pointer to text data.
        n: Length of text in bytes (64-bit).
        encoding: Text encoding (SQLITE_UTF8 or SQLITE_UTF16).
        destructor_callback: Function to call when SQLite is done with the text.
        lib: The loaded library, if the caller has it, to skip the global lookup.

    Returns:
        SQLITE_OK on success, or an error code on failure.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_bind_text64", c_int](pStmt, idx, value, n, destructor_callback, encoding)
    else:
        return lib.get()._sqlite3_bind_text64(pStmt, idx, value, n, destructor_callback, encoding)


def sqlite3_bind_pointer(
    pStmt: MutPointer[sqlite3_stmt, _],
    idx: c_int,
    value: MutPointer[NoneType, _],
    typeStr: ImmPointer[c_char, _],
    destructor_callback: ResultDestructorFn,
) raises FunctionUnavailableError -> c_int:
    """Binding Values To Prepared Statements - Pointer.

    This routine binds a pointer value to a parameter in a prepared statement.
    The pointer is tagged with a type string for type safety. The destructor_callback
    callback is invoked to dispose of the pointer after SQLite is done with it.
    This is useful for passing application-specific data structures through
    SQL functions.

    Args:
        pStmt: Prepared statement.
        idx: Index of the parameter (1-based).
        value: Pointer value to bind.
        typeStr: Type identifier string for type safety.
        destructor_callback: Function to call when SQLite is done with the pointer.

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_bind_pointer`.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_bind_pointer", c_int](
            pStmt,
            idx,
            value,
            typeStr,
            destructor_callback,
        )
    else:
        guard case .some(func) = sqlite()._sqlite3_bind_pointer else:
            raise FunctionUnavailableError("sqlite3_bind_pointer")
        return func(
            pStmt,
            idx,
            value,
            typeStr,
            destructor_callback,
        )


def sqlite3_bind_zeroblob(pStmt: MutPointer[sqlite3_stmt, _], idx: c_int, n: c_int) -> c_int:
    """Binding Values To Prepared Statements - Zeroblob.

    This routine binds a BLOB filled with zeros to a parameter in a prepared
    statement. The BLOB can later be opened and written to using the
    incremental BLOB I/O routines. This is more efficient than binding a
    zero-filled BLOB directly.

    Args:
        pStmt: Prepared statement.
        idx: Index of the parameter (1-based).
        n: Size of the zeroblob in bytes.

    Returns:
        SQLITE_OK on success, or an error code on failure.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_bind_zeroblob", c_int](pStmt, idx, n)
    else:
        return sqlite()._sqlite3_bind_zeroblob(pStmt, idx, n)


def sqlite3_bind_parameter_count(pStmt: ImmPointer[sqlite3_stmt, _], lib: SqliteLibrary = SqliteLibrary()) -> c_int:
    """Return the number of parameters in a prepared statement.

    This function returns the number of SQL parameters in the prepared
    statement. SQL parameters are tokens such as "?" or ":name" or "$var"
    that are used to substitute values at runtime.

    Args:
        pStmt: Pointer to the prepared statement.
        lib: The loaded library, if the caller has it, to skip the global lookup.

    Returns:
        The number of SQL parameters in the prepared statement.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_bind_parameter_count", c_int](pStmt)
    else:
        return lib.get()._sqlite3_bind_parameter_count(pStmt)


def sqlite3_bind_parameter_name(pStmt: MutPointer[sqlite3_stmt, _], idx: c_int) -> Optional[ImmExternalPointer[c_char]]:
    """Name Of A Host Parameter.

    This routine returns a pointer to the name of the N-th SQL parameter
    in the prepared statement. SQL parameters of the form "?NNN" or ":AAA"
    or "@AAA" or "$AAA" have a name which is the string "?NNN" or ":AAA"
    or "@AAA" or "$AAA" respectively. Parameters of the form "?" without
    a following integer have no name and this routine returns None.

    Args:
        pStmt: Pointer to the prepared statement.
        idx: Index of the parameter (1-based).

    Returns:
        Pointer to parameter name, or None if no name or invalid index.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_bind_parameter_name", Optional[ImmExternalPointer[c_char]]](pStmt, idx)
    else:
        return sqlite()._sqlite3_bind_parameter_name(pStmt, idx)


def sqlite3_bind_parameter_index(
    pStmt: ImmPointer[sqlite3_stmt, _], zName: ImmPointer[c_char, _], lib: SqliteLibrary = SqliteLibrary()
) -> c_int:
    """Index Of A Parameter With A Given Name.

    This routine returns the index of an SQL parameter given its name.
    The index value returned is suitable for use as the second argument
    to sqlite3_bind_*(). A zero is returned if no matching parameter is found.

    Args:
        pStmt: Pointer to the prepared statement.
        zName: Name of the parameter to find.
        lib: The loaded library, if the caller has it, to skip the global lookup.

    Returns:
        Index of the parameter (1-based), or 0 if not found.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_bind_parameter_index", c_int](pStmt, zName)
    else:
        return lib.get()._sqlite3_bind_parameter_index(pStmt, zName)


def sqlite3_clear_bindings(pStmt: MutPointer[sqlite3_stmt, _], lib: SqliteLibrary = SqliteLibrary()) -> c_int:
    """Reset All Bindings On A Prepared Statement.

    Contrary to the intuition of many, sqlite3_reset() does not reset
    the bindings on a prepared statement. This routine resets all
    parameters to NULL.

    Args:
        pStmt: Prepared statement.
        lib: The loaded library, if the caller has it, to skip the global lookup.

    Returns:
        SQLITE_OK on success, or an error code on failure.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_clear_bindings", c_int](pStmt)
    else:
        return lib.get()._sqlite3_clear_bindings(pStmt)


def sqlite3_column_count(pStmt: ImmPointer[sqlite3_stmt, _], lib: SqliteLibrary = SqliteLibrary()) -> c_int:
    """Return the number of columns in a result set.

    This function returns the number of columns in the result set returned
    by the prepared statement. This value does not change from one execution
    of the prepared statement to the next.

    Args:
        pStmt: Pointer to the prepared statement.
        lib: The loaded library, if the caller has it, to skip the global lookup.

    Returns:
        The number of columns in the result set.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_column_count", c_int](pStmt)
    else:
        return lib.get()._sqlite3_column_count(pStmt)


def sqlite3_column_name(
    pStmt: ImmPointer[sqlite3_stmt, _], N: c_int, lib: SqliteLibrary = SqliteLibrary()
) -> Optional[ImmExternalPointer[c_char]]:
    """Column Names In A Result Set.

    This routine returns the name assigned to a particular column in the
    result set of a SELECT statement. The name of a column is either the
    value assigned by the "AS" clause, or the name of the column in the
    table if no AS clause is used.

    Args:
        pStmt: Pointer to the prepared statement.
        N: Index of the column (0-based).
        lib: The loaded library, if the caller has it, to skip the global lookup.

    Returns:
        Pointer to the column name.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_column_name", Optional[ImmExternalPointer[c_char]]](pStmt, N)
    else:
        return lib.get()._sqlite3_column_name(pStmt, N)


def sqlite3_column_database_name(
    pStmt: Optional[MutPointer[sqlite3_stmt, _]], idx: c_int
) raises FunctionUnavailableError -> Optional[ImmExternalPointer[c_char]]:
    """Source Of Data In A Query Result.

    This routine returns the name of the database that is the origin of a
    particular result column in a SELECT statement. This routine requires
    that SQLite be compiled with the SQLITE_ENABLE_COLUMN_METADATA
    preprocessor symbol.

    Args:
        pStmt: Pointer to the prepared statement.
        idx: Index of the column (0-based).

    Returns:
        Pointer to the database name.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_column_database_name`.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_column_database_name", Optional[ImmExternalPointer[c_char]]](pStmt, idx)
    else:
        guard case .some(func) = sqlite()._sqlite3_column_database_name else:
            raise FunctionUnavailableError("sqlite3_column_database_name")
        return func(pStmt, idx)


def sqlite3_column_table_name(
    pStmt: Optional[MutPointer[sqlite3_stmt, _]], idx: c_int
) raises FunctionUnavailableError -> Optional[ImmExternalPointer[c_char]]:
    """Source Of Data In A Query Result.

    This routine returns the name of the table that is the origin of a
    particular result column in a SELECT statement. This routine requires
    that SQLite be compiled with the SQLITE_ENABLE_COLUMN_METADATA
    preprocessor symbol.

    If the Nth column returned by the statement is an expression or subquery
    and is not a column value, then the function returns None.

    Args:
        pStmt: Pointer to the prepared statement.
        idx: Index of the column (0-based).

    Returns:
        Pointer to the table name or None if the column is an expression or subquery.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_column_table_name`.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_column_table_name", Optional[ImmExternalPointer[c_char]]](pStmt, idx)
    else:
        guard case .some(func) = sqlite()._sqlite3_column_table_name else:
            raise FunctionUnavailableError("sqlite3_column_table_name")
        return func(pStmt, idx)


def sqlite3_column_origin_name(
    pStmt: Optional[MutPointer[sqlite3_stmt, _]], idx: c_int
) raises FunctionUnavailableError -> Optional[ImmExternalPointer[c_char]]:
    """Source Of Data In A Query Result.

    This routine returns the name of the table column that is the origin
    of a particular result column in a SELECT statement. This routine
    requires that SQLite be compiled with the SQLITE_ENABLE_COLUMN_METADATA
    preprocessor symbol.

    If the Nth column returned by the statement is an expression or subquery
    and is not a column value, then the function returns None.

    Args:
        pStmt: Pointer to the prepared statement.
        idx: Index of the column (0-based).

    Returns:
        Pointer to the origin column name or None if the column is an expression or subquery.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_column_origin_name`.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_column_origin_name", Optional[ImmExternalPointer[c_char]]](pStmt, idx)
    else:
        guard case .some(func) = sqlite()._sqlite3_column_origin_name else:
            raise FunctionUnavailableError("sqlite3_column_origin_name")
        return func(pStmt, idx)


def sqlite3_column_decltype(
    pStmt: MutPointer[sqlite3_stmt, _], idx: c_int
) raises FunctionUnavailableError -> Optional[ImmExternalPointer[c_char]]:
    """Declared Datatype Of A Query Result.

    This routine returns the declared datatype of a result column. The
    returned string is UTF-8 encoded and is the datatype declaration as
    it appears in the CREATE TABLE statement. For example, in the database
    schema "CREATE TABLE t1(c1 VARIANT)", the declared type of column c1
    is "VARIANT". If the Nth column of the result set is an expression or subquery,
    then a NULL pointer is returned. The returned string is always UTF-8 encoded.

    Args:
        pStmt: Pointer to the prepared statement.
        idx: Index of the column (0-based).

    Returns:
        Pointer to the declared datatype string, or None if the column is an expression or subquery.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_column_decltype`.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_column_decltype", Optional[ImmExternalPointer[c_char]]](pStmt, idx)
    else:
        guard case .some(func) = sqlite()._sqlite3_column_decltype else:
            raise FunctionUnavailableError("sqlite3_column_decltype")
        return func(pStmt, idx)


def sqlite3_step(pStmt: MutPointer[sqlite3_stmt, _], lib: SqliteLibrary = SqliteLibrary()) -> c_int:
    """Execute a prepared statement.

    This function is used to evaluate a prepared statement that has been
    previously prepared with sqlite3_prepare_v2() or one of its variants.

    The statement is executed until a row of data is ready, a call to
    sqlite3_finalize() is made, or an error occurs. When a row is ready,
    this function returns SQLITE_ROW. When the statement has been completely
    executed or an error occurs, it returns SQLITE_DONE or an error code.

    Args:
        pStmt: Pointer to the prepared statement to execute.
        lib: The loaded library, if the caller has it, to skip the global lookup.

    Returns:
        SQLITE_ROW if a row is ready, SQLITE_DONE if execution is complete,
        or an error code if an error occurred.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_step", c_int](pStmt)
    else:
        return lib.get()._sqlite3_step(pStmt)


def sqlite3_column_blob(
    pStmt: ImmPointer[sqlite3_stmt, _], iCol: c_int, lib: SqliteLibrary = SqliteLibrary()
) -> Optional[ImmExternalPointer[NoneType]]:
    """Result Values From A Query - BLOB.

    These routines return information about a single column of the current
    result row of a query. This routine returns the value of the specified
    column as a BLOB (Binary Large OBject).

    Args:
        pStmt: Prepared statement being evaluated.
        iCol: Index of the column (leftmost column is 0).
        lib: The loaded library, if the caller has it, to skip the global lookup.

    Returns:
        Pointer to the BLOB data, or None if the column is NULL.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_column_blob", Optional[ImmExternalPointer[NoneType]]](pStmt, iCol)
    else:
        return lib.get()._sqlite3_column_blob(pStmt, iCol)


def sqlite3_column_double(
    pStmt: ImmPointer[sqlite3_stmt, _], iCol: c_int, lib: SqliteLibrary = SqliteLibrary()
) -> Float64:
    """Result Values From A Query - REAL.

    This routine returns the value of the specified column as a floating
    point number (double precision). If the column contains a NULL value
    or cannot be converted to a floating point number, it returns 0.0.

    Args:
        pStmt: Prepared statement being evaluated.
        iCol: Index of the column (leftmost column is 0).
        lib: The loaded library, if the caller has it, to skip the global lookup.

    Returns:
        The column value as a double precision floating point number.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_column_double", Float64](pStmt, iCol)
    else:
        return lib.get()._sqlite3_column_double(pStmt, iCol)


def sqlite3_column_int64(
    pStmt: ImmPointer[sqlite3_stmt, _], iCol: c_int, lib: SqliteLibrary = SqliteLibrary()
) -> Int64:
    """Result Values From A Query - INTEGER (64-bit).

    This routine returns the value of the specified column as a 64-bit
    signed integer. If the column contains a NULL value or cannot be
    converted to an integer, it returns 0.

    Args:
        pStmt: Prepared statement being evaluated.
        iCol: Index of the column (leftmost column is 0).
        lib: The loaded library, if the caller has it, to skip the global lookup.

    Returns:
        The column value as a 64-bit signed integer.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_column_int64", Int64](pStmt, iCol)
    else:
        return lib.get()._sqlite3_column_int64(pStmt, iCol)


def sqlite3_column_text(
    pStmt: ImmPointer[sqlite3_stmt, _], iCol: c_int, lib: SqliteLibrary = SqliteLibrary()
) -> Optional[ImmExternalPointer[c_uchar]]:
    """Retrieve column data as UTF-8 text.

    This function returns the value of the specified column as a UTF-8
    encoded string. The column is specified by its index (0-based) in
    the result set.

    Args:
        pStmt: Pointer to the prepared statement.
        iCol: Index of the column (0-based).
        lib: The loaded library, if the caller has it, to skip the global lookup.

    Returns:
        Pointer to the UTF-8 encoded text value of the column.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_column_text", Optional[ImmExternalPointer[c_uchar]]](pStmt, iCol)
    else:
        return lib.get()._sqlite3_column_text(pStmt, iCol)


def sqlite3_column_value(
    pStmt: Optional[MutPointer[sqlite3_stmt, _]], iCol: c_int
) -> Optional[MutExternalPointer[sqlite3_value]]:
    """Result Values From A Query - Unprotected sqlite3_value.

    This routine returns the sqlite3_value object for the specified column.
    The returned value is unprotected, meaning it is only valid until the
    next call to sqlite3_step() or sqlite3_reset(). Use sqlite3_value_*()
    functions to extract information from the returned value.

    Args:
        pStmt: Prepared statement being evaluated.
        iCol: Index of the column (leftmost column is 0).

    Returns:
        Pointer to the sqlite3_value object for the column or None if the column is out of range or an OOM error occurs.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_column_value", Optional[MutExternalPointer[sqlite3_value]]](pStmt, iCol)
    else:
        return sqlite()._sqlite3_column_value(pStmt, iCol)


def sqlite3_column_bytes(
    pStmt: ImmPointer[sqlite3_stmt, _], iCol: c_int, lib: SqliteLibrary = SqliteLibrary()
) -> c_int:
    """Size Of A BLOB Or TEXT Result In Bytes.

    This routine returns the number of bytes in a BLOB or TEXT result.
    For BLOBs, this is the exact size. For TEXT, this is the number of
    bytes in the UTF-8 encoding. This routine must be called after
    sqlite3_column_blob() or sqlite3_column_text().

    Args:
        pStmt: Prepared statement being evaluated.
        iCol: Index of the column (leftmost column is 0).
        lib: The loaded library, if the caller has it, to skip the global lookup.

    Returns:
        Number of bytes in the BLOB or TEXT value or 0 if the column is NULL.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_column_bytes", c_int](pStmt, iCol)
    else:
        return lib.get()._sqlite3_column_bytes(pStmt, iCol)


def sqlite3_column_type(pStmt: ImmPointer[sqlite3_stmt, _], iCol: c_int, lib: SqliteLibrary = SqliteLibrary()) -> c_int:
    """Datatype Code For The Initial Data Type Of A Result Column.

    This routine returns one of SQLITE_INTEGER, SQLITE_FLOAT, SQLITE_TEXT,
    SQLITE_BLOB, or SQLITE_NULL, indicating the datatype of the result
    column. The return value is only meaningful if no automatic type
    conversions have been performed.

    Args:
        pStmt: Prepared statement being evaluated.
        iCol: Index of the column (leftmost column is 0).
        lib: The loaded library, if the caller has it, to skip the global lookup.

    Returns:
        Datatype code (SQLITE_INTEGER, SQLITE_FLOAT, SQLITE_TEXT, SQLITE_BLOB, or SQLITE_NULL).
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_column_type", c_int](pStmt, iCol)
    else:
        return lib.get()._sqlite3_column_type(pStmt, iCol)


def sqlite3_finalize(pStmt: MutPointer[sqlite3_stmt, _], lib: SqliteLibrary = SqliteLibrary()) -> c_int:
    """Finalize a prepared statement.

    This function is used to delete a prepared statement. If the most recent
    evaluation of the statement was successful, then sqlite3_finalize() returns
    SQLITE_OK. If the most recent evaluation failed, then sqlite3_finalize()
    returns the appropriate error code.

    Args:
        pStmt: Pointer to the prepared statement to finalize.
        lib: The loaded library, if the caller has it, to skip the global lookup.

    Returns:
        SQLITE_OK on success, or an error code if the statement failed.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_finalize", c_int](pStmt)
    else:
        return lib.get()._sqlite3_finalize(pStmt)


def sqlite3_reset(pStmt: MutPointer[sqlite3_stmt, _], lib: SqliteLibrary = SqliteLibrary()) -> c_int:
    """Reset a prepared statement.

    This function resets a prepared statement back to its initial state,
    ready to be re-executed. Any SQL statement variables that had values
    bound to them using the sqlite3_bind_*() functions retain their values.
    Use sqlite3_clear_bindings() to reset the bindings.

    Args:
        pStmt: Pointer to the prepared statement to reset.
        lib: The loaded library, if the caller has it, to skip the global lookup.

    Returns:
        SQLITE_OK on success, or an error code if an error occurred during
        the most recent evaluation of the statement.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_reset", c_int](pStmt)
    else:
        return lib.get()._sqlite3_reset(pStmt)


def sqlite3_expired(pStmt: Optional[MutPointer[sqlite3_stmt, _]]) raises FunctionUnavailableError -> c_int:
    """Determine If A Prepared Statement Is Expired (Deprecated).

    This function was used to determine if a prepared statement had been
    expired and needed to be reprepared. It is deprecated and always
    returns 0.

    Args:
        pStmt: Prepared statement handle.

    Returns:
        Always returns 0.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_expired`.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_expired", c_int](pStmt)
    else:
        guard case .some(func) = sqlite()._sqlite3_expired else:
            raise FunctionUnavailableError("sqlite3_expired")
        return func(pStmt)


def sqlite3_transfer_bindings(
    fromStmt: Optional[MutPointer[sqlite3_stmt, _]], toStmt: Optional[MutPointer[sqlite3_stmt, _]]
) raises FunctionUnavailableError -> c_int:
    """Transfer Bindings From One Statement To Another (Deprecated).

    This function was used to transfer bindings from one prepared statement
    to another. It is deprecated and may be removed in a future release.

    Args:
        fromStmt: Source statement handle.
        toStmt: Destination statement handle.

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_transfer_bindings`.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_transfer_bindings", c_int](fromStmt, toStmt)
    else:
        guard case .some(func) = sqlite()._sqlite3_transfer_bindings else:
            raise FunctionUnavailableError("sqlite3_transfer_bindings")
        return func(fromStmt, toStmt)


def sqlite3_stmt_status(pStmt: ImmPointer[sqlite3_stmt, _], op: c_int, resetFlg: c_int) -> c_int:
    """Prepared Statement Status.

    This routine is used to retrieve runtime status information about a
    prepared statement. The op parameter determines which status counter to
    retrieve. Common counters include:
    - SQLITE_STMTSTATUS_FULLSCAN_STEP: Number of fullscan steps
    - SQLITE_STMTSTATUS_SORT: Number of sort operations
    - SQLITE_STMTSTATUS_AUTOINDEX: Number of automatic indexes created
    - SQLITE_STMTSTATUS_VM_STEP: Number of virtual machine steps

    Args:
        pStmt: Pointer to the prepared statement.
        op: Status counter to retrieve.
        resetFlg: If non-zero, reset the counter after reading.

    Returns:
        Current value of the requested status counter.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_stmt_status", c_int](pStmt, op, resetFlg)
    else:
        return sqlite()._sqlite3_stmt_status(pStmt, op, resetFlg)


def sqlite3_db_handle(pStmt: Optional[MutPointer[sqlite3_stmt, _]]) -> Optional[MutExternalPointer[sqlite3_connection]]:
    """Find The Database Handle Of A Prepared Statement.

    This routine returns the database connection pointer that was used to
    create the prepared statement using sqlite3_prepare_v2() or its variants.

    Args:
        pStmt: Pointer to the prepared statement.

    Returns:
        Database connection handle that owns the statement, or None if the statement is invalid.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_db_handle", Optional[MutExternalPointer[sqlite3_connection]]](pStmt)
    else:
        return sqlite()._sqlite3_db_handle(pStmt)
