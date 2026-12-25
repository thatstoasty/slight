from slight.sqlite3.api import SqliteLibrary, sqlite
from slight.sqlite3.types import SQLITE_LINK_STATIC, FunctionUnavailableError, ImmExternalPointer, MutExternalPointer
from std.ffi import c_char, c_int, c_uchar, c_uint, external_call


comptime SQLITE_INTEGER: c_int = 1
"""SQLITE Fundamental Datatype: 64-bit signed integer."""
comptime SQLITE_FLOAT: c_int = 2
"""SQLITE Fundamental Datatype: 64-bit IEEE floating point number."""
comptime SQLITE_BLOB: c_int = 4
"""SQLITE Fundamental Datatype: BLOB."""
comptime SQLITE_NULL: c_int = 5
"""SQLITE Fundamental Datatype: NULL."""
comptime SQLITE_TEXT: c_int = 3
"""SQLITE Fundamental Datatype: String."""
comptime SQLITE3_TEXT: c_int = 3
"""SQLITE Fundamental Datatype: String. Same value as SQLITE_TEXT, kept for compatibility with SQLite version 2."""


struct sqlite3_value(Movable):
    """Dynamically Typed Value Object.

    SQLite uses the `sqlite3_value` object to represent all values
    that can be stored in a database table. SQLite uses dynamic typing
    for the values it stores.

    Values stored in `sqlite3_value` objects
    can be integers, floating point values, strings, BLOBs, or NULL.
    An sqlite3_value object may be either "protected" or "unprotected".
    Some interfaces require a protected `sqlite3_value`. Other interfaces
    will accept either a protected or an unprotected `sqlite3_value`.
    Every interface that accepts `sqlite3_value` arguments specifies
    whether or not it requires a protected `sqlite3_value`.  The
    `sqlite3_value_dup()` interface can be used to construct a new
    protected `sqlite3_value` from an unprotected `sqlite3_value`.
    The terms "protected" and "unprotected" refer to whether or not
    a mutex is held.  An internal mutex is held for a protected
    `sqlite3_value` object but no mutex is held for an unprotected
    `sqlite3_value` object. If SQLite is compiled to be single-threaded
    (with `SQLITE_THREADSAFE=0` and with `sqlite3_threadsafe()` returning 0)
    or if SQLite is run in one of reduced mutex modes
    `SQLITE_CONFIG_SINGLETHREAD` or `SQLITE_CONFIG_MULTITHREAD`,
    then there is no distinction between protected and unprotected
    `sqlite3_value` objects and they can be used interchangeably.  However,
    for maximum code portability it is recommended that applications
    still make the distinction between protected and unprotected
    `sqlite3_value` objects even when not strictly required.

    The `sqlite3_value` objects that are passed as parameters into the
    implementation of `application-defined SQL functions` are protected.

    The `sqlite3_value` objects returned by `sqlite3_vtab_rhs_value()`
    are protected.

    The `sqlite3_value` object returned by
    `sqlite3_column_value()` is unprotected.
    Unprotected `sqlite3_value` objects may only be used as arguments
    to `sqlite3_result_value()`, `sqlite3_bind_value()`, and
    `sqlite3_value_dup()`.

    The `sqlite3_value_blob | sqlite3_value_type()` family of
    interfaces require protected `sqlite3_value` objects."""

    pass


comptime ResultDestructorFn = def(Optional[MutExternalPointer[NoneType]]) abi("C") thin
"""Constants Defining Special Destructor Behavior.

These are special values for the destructor that is passed in as the
final argument to routines like `sqlite3_result_blob()`.

If the destructor argument is `SQLITE_STATIC`, it means that the content pointer is constant
and will never change. It does not need to be destroyed. The
`SQLITE_TRANSIENT` value means that the content will likely change in
the near future and that SQLite should make its own private copy of
the content before returning."""


def sqlite3_value_blob(
    value: MutPointer[sqlite3_value, _], lib: SqliteLibrary = SqliteLibrary()
) -> Optional[ImmExternalPointer[NoneType]]:
    """Obtaining SQL Values - BLOB.

    This routine extracts a BLOB value from an sqlite3_value object.
    These routines are used to extract type, size, and content information
    from sqlite3_value objects that are passed as parameters to
    application-defined SQL functions.

    Args:
        value: Pointer to the sqlite3_value object.
        lib: The loaded library, if the caller has it, to skip the global lookup.

    Returns:
        Pointer to the BLOB data or None if the value is not a BLOB or an OOM error occurred.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_value_blob", Optional[ImmExternalPointer[NoneType]]](value)
    else:
        return lib.get()._sqlite3_value_blob(value)


def sqlite3_value_double(value: MutPointer[sqlite3_value, _], lib: SqliteLibrary = SqliteLibrary()) -> Float64:
    """Obtaining SQL Values - REAL.

    This routine extracts a floating point value from an sqlite3_value object.

    Args:
        value: Pointer to the sqlite3_value object.
        lib: The loaded library, if the caller has it, to skip the global lookup.

    Returns:
        The value as a double precision floating point number.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_value_double", Float64](value)
    else:
        return lib.get()._sqlite3_value_double(value)


def sqlite3_value_int64(value: MutPointer[sqlite3_value, _], lib: SqliteLibrary = SqliteLibrary()) -> Int64:
    """Obtaining SQL Values - INTEGER (64-bit).

    This routine extracts a 64-bit signed integer value from an sqlite3_value object.

    Args:
        value: Pointer to the sqlite3_value object.
        lib: The loaded library, if the caller has it, to skip the global lookup.

    Returns:
        The value as a 64-bit signed integer.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_value_int64", Int64](value)
    else:
        return lib.get()._sqlite3_value_int64(value)


def sqlite3_value_pointer(
    value: MutPointer[sqlite3_value, _], typeStr: ImmPointer[c_char, _]
) raises FunctionUnavailableError -> Optional[MutExternalPointer[NoneType]]:
    """Obtaining SQL Values - Pointer.

    This routine extracts a pointer value from an sqlite3_value object.
    The pointer is type-checked using the provided type string. Returns
    NULL if the value is not a pointer or if the type string doesn't match.

    Args:
        value: Pointer to the sqlite3_value object.
        typeStr: Type identifier string for type safety.

    Returns:
        The pointer value, or None if not a matching pointer type.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_value_pointer`.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_value_pointer", Optional[MutExternalPointer[NoneType]]](
            value, typeStr.unsafe_origin_cast[ImmUntrackedOrigin]()
        )
    else:
        guard case .some(func) = sqlite()._sqlite3_value_pointer else:
            raise FunctionUnavailableError("sqlite3_value_pointer")
        return func(value, typeStr.unsafe_origin_cast[ImmUntrackedOrigin]())


def sqlite3_value_text(
    value: MutPointer[sqlite3_value, _], lib: SqliteLibrary = SqliteLibrary()
) -> Optional[ImmExternalPointer[c_uchar]]:
    """Obtaining SQL Values - TEXT.

    This routine extracts a UTF-8 text value from an sqlite3_value object.

    Args:
        value: Pointer to the sqlite3_value object.
        lib: The loaded library, if the caller has it, to skip the global lookup.

    Returns:
        Pointer to the UTF-8 encoded text or None if the value is not text or an OOM error occurred.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_value_text", Optional[ImmExternalPointer[c_uchar]]](value)
    else:
        return lib.get()._sqlite3_value_text(value)


def sqlite3_value_bytes(value: MutPointer[sqlite3_value, _], lib: SqliteLibrary = SqliteLibrary()) -> c_int:
    """Size Of A BLOB Or TEXT Value In Bytes.

    This routine returns the number of bytes in a BLOB or TEXT value.

    Args:
        value: Pointer to the sqlite3_value object.
        lib: The loaded library, if the caller has it, to skip the global lookup.

    Returns:
        Number of bytes in the value.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_value_bytes", c_int](value)
    else:
        return lib.get()._sqlite3_value_bytes(value)


def sqlite3_value_type(value: MutPointer[sqlite3_value, _], lib: SqliteLibrary = SqliteLibrary()) -> c_int:
    """Datatype Code For An sqlite3_value.

    This routine returns one of SQLITE_INTEGER, SQLITE_FLOAT, SQLITE_TEXT,
    SQLITE_BLOB, or SQLITE_NULL, indicating the datatype of the value.

    Args:
        value: Pointer to the sqlite3_value object.
        lib: The loaded library, if the caller has it, to skip the global lookup.

    Returns:
        Datatype code.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_value_type", c_int](value)
    else:
        return lib.get()._sqlite3_value_type(value)


def sqlite3_value_nochange(value: MutPointer[sqlite3_value, _]) raises FunctionUnavailableError -> c_int:
    """Detect Unchanged Columns In An UPDATE.

    This routine returns true if and only if the column corresponding to
    the sqlite3_value is unchanged in an UPDATE operation. This is used
    within update hooks to determine which columns were actually modified.

    Args:
        value: Pointer to the sqlite3_value object.

    Returns:
        Non-zero if the column is unchanged, zero otherwise.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_value_nochange`.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_value_nochange", c_int](value)
    else:
        guard case .some(func) = sqlite()._sqlite3_value_nochange else:
            raise FunctionUnavailableError("sqlite3_value_nochange")
        return func(value)


def sqlite3_value_subtype(value: MutPointer[sqlite3_value, _]) raises FunctionUnavailableError -> c_uint:
    """Finding The Subtype Of SQL Values.

    This routine returns the subtype for an application-defined SQL function
    argument. The subtype information can be used to pass a limited amount
    of context from one SQL function to another.

    Args:
        value: Pointer to the sqlite3_value object.

    Returns:
        The subtype value, or 0 if no subtype is set.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_value_subtype`.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_value_subtype", c_uint](value)
    else:
        guard case .some(func) = sqlite()._sqlite3_value_subtype else:
            raise FunctionUnavailableError("sqlite3_value_subtype")
        return func(value)
