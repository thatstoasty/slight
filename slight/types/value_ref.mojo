"""`ValueRef` — a borrowed reference to a SQLite value.

Used for scalar/aggregate function arguments and other places that read a
SQLite-owned value without copying it.
"""
from slight.enums import DataType
from slight.sqlite3.api import SqliteLibrary
from slight.sqlite3.types import MutExternalPointer
from slight.sqlite3.value import (
    sqlite3_value,
    sqlite3_value_blob,
    sqlite3_value_bytes,
    sqlite3_value_double,
    sqlite3_value_int64,
    sqlite3_value_text,
    sqlite3_value_type,
)
from slight.types.from_sql import FromSQLError, InvalidTypeError
from slight.util import _sized_text


union ValueRef[stmt: ImmOrigin](ImplicitlyCopyable, Writable):
    """A non-owning dynamic type value. Typically, the memory backing this value is owned by SQLite.

    Parameters:
        stmt: The origin of the statement that owns the value memory.
    """

    case null()
    """A SQL NULL value."""
    case integer(Int64)
    """A SQL INTEGER value. SQLite stores all integers as 64-bit signed values."""
    case real(Float64)
    """A SQL REAL value. SQLite stores all reals as double-precision floats."""
    case text(StringSpan[Self.stmt])
    """A SQL TEXT value, borrowing memory owned by the statement."""
    case blob(Span[Byte, Self.stmt])
    """A SQL BLOB value, borrowing memory owned by the statement."""

    def __init__(out self, value: MutExternalPointer[sqlite3_value], *, lib: SqliteLibrary = SqliteLibrary()):
        """Reads a `ValueRef` from a raw `sqlite3_value` pointer.

        This reads the type and value from the raw `sqlite3_value` pointer.
        Blob and Text types reference SQLite owned data and may be invalidated.

        Args:
            value: A pointer to the sqlite3_value representing the SQL value.
            lib: The loaded library, if the caller has it, to skip the global lookup.
        """
        match DataType(sqlite3_value_type(value, lib=lib)):
            case .null:
                self = Self.null()
            case .integer:
                self = Self.integer(sqlite3_value_int64(value, lib=lib))
            case .float:
                self = Self.real(sqlite3_value_double(value, lib=lib))
            case .text:
                guard case .some(ptr) = sqlite3_value_text(value, lib=lib) else:
                    self = Self.null()
                    return
                var n = sqlite3_value_bytes(value, lib=lib)
                self = ValueRef[ImmUntrackedOrigin].text(_sized_text(ptr, n)).unsafe_origin_cast[Self.stmt]()
            case .blob:
                guard case .some(ptr) = sqlite3_value_blob(value, lib=lib) else:
                    # SQLite returns a NULL pointer for a zero-length BLOB too; only the type tells them apart.
                    match DataType(sqlite3_value_type(value, lib=lib)):
                        case DataType.blob:
                            self = (
                                ValueRef[ImmUntrackedOrigin]
                                .blob(Span[Byte, ImmUntrackedOrigin]())
                                .unsafe_origin_cast[Self.stmt]()
                            )
                            return
                        case _:
                            self = Self.null()
                            return

                var bytes = Span(unsafe_ptr=ptr.unsafe_bitcast[Byte](), length=Int(sqlite3_value_bytes(value, lib=lib)))
                self = ValueRef[ImmUntrackedOrigin].blob(bytes).unsafe_origin_cast[Self.stmt]()

    def unsafe_origin_cast[target: ImmOrigin](self) -> ValueRef[target]:
        """Re-labels the origin of the borrowed TEXT or BLOB memory.

        **Unsafe: the compiler cannot check this.** The caller must guarantee the
        memory stays valid for as long as `target` is live. NULL, INTEGER and REAL
        values hold no borrowed memory and are copied as-is.

        Parameters:
            target: The origin to attach to the borrowed memory.

        Returns:
            The same value, borrowing from `target`.
        """
        match self:
            case .null():
                return ValueRef[target].null()
            case .integer(value):
                return ValueRef[target].integer(value)
            case .real(value):
                return ValueRef[target].real(value)
            case .text(value):
                return ValueRef[target].text(
                    StringSpan(
                        unsafe_from_utf8=Span(
                            unsafe_ptr=value.unsafe_ptr().unsafe_origin_cast[target](), length=value.byte_length()
                        )
                    )
                )
            case .blob(value):
                return ValueRef[target].blob(
                    Span(unsafe_ptr=value.unsafe_ptr().unsafe_origin_cast[target](), length=len(value))
                )

    def data_type(self) -> DataType:
        """Returns the SQLite storage class of this value.

        Returns:
            The value's `DataType`.
        """
        match self:
            case .null():
                return DataType.null
            case .integer(_):
                return DataType.integer
            case .real(_):
                return DataType.float
            case .text(_):
                return DataType.text
            case .blob(_):
                return DataType.blob

    def type_name(self) -> StaticString:
        """Returns the SQLite storage class of this value.

        Returns:
            One of `NULL`, `INTEGER`, `REAL`, `TEXT` or `BLOB`.
        """
        return self.data_type().name()

    def write_to(self, mut writer: Some[Writer]):
        """Write the string representation of the SQL value to the given writer.

        This method provides a way to serialize the SQL value into a human-readable
        format, suitable for logging or debugging purposes.

        Args:
            writer: The writer to which the string representation will be written.
        """
        match self:
            case .null():
                writer.write("NULL")
            case .integer(value):
                writer.write(value)
            case .real(value):
                writer.write(value)
            case .text(value):
                writer.write(value)
            case .blob(value):
                # TODO: Improve blob representation
                writer.write("BLOB(", len(value), " bytes)")

    def unsafe_as_string_span(self) raises FromSQLError -> StringSpan[Self.stmt]:
        """Convert the SQL value to a borrowed string slice.

        **Unsafe: the returned span borrows memory owned by SQLite.** It is
        only valid for the current row — SQLite invalidates the pointer on the
        next `step()`, `reset()` or `finalize()` of the statement, and on a
        type conversion of the same column. The compiler will not catch misuse:
        the origin here is the statement's, which is wider than the real bound.

        Copy into an owned `String` before advancing the statement.

        Returns:
            A StringSpan borrowing SQLite memory for the current row.

        Raises:
            FromSQLError.invalid_type: If the value is not of type TEXT.
        """
        match self:
            case .text(value):
                return value
            case _:
                raise FromSQLError.invalid_type(InvalidTypeError(self.data_type(), "TEXT"))

    def unsafe_as_string_span_or_null(self) raises FromSQLError -> Optional[StringSpan[Self.stmt]]:
        """Convert the SQL value to a borrowed string slice, or None if NULL.

        **Unsafe: the returned span borrows memory owned by SQLite.** See
        `unsafe_as_string_span` for the full invalidation rules — the same
        ones apply here.

        Returns:
            A StringSpan borrowing SQLite memory, or None if the value is NULL.

        Raises:
            FromSQLError.invalid_type: If the value is not of type TEXT or NULL.
        """
        match self:
            case .text(value):
                return value
            case .null():
                return None
            case _:
                raise FromSQLError.invalid_type(InvalidTypeError(self.data_type(), "TEXT or NULL"))

    def as_int64(self) raises FromSQLError -> Int64:
        """Convert the SQL value to its Int64 representation.

        This method provides a way to get the integer representation
        of the stored SQL value, if it is of type INTEGER.

        Returns:
            An Int64 representing the SQL value.

        Raises:
            FromSQLError.invalid_type: If the value is not of type INTEGER.
        """
        match self:
            case .integer(value):
                return value
            case _:
                raise FromSQLError.invalid_type(InvalidTypeError(self.data_type(), "INTEGER"))

    def as_int64_or_null(self) raises FromSQLError -> Optional[Int64]:
        """Convert the SQL value to its Int64 representation.

        This method provides a way to get the integer representation
        of the stored SQL value, if it is of type INTEGER.

        Returns:
            An Int64 representing the SQL value, or None if the value is NULL.

        Raises:
            FromSQLError.invalid_type: If the value is not of type INTEGER or NULL.
        """
        match self:
            case .integer(value):
                return value
            case .null():
                return None
            case _:
                raise FromSQLError.invalid_type(InvalidTypeError(self.data_type(), "INTEGER or NULL"))

    def as_float64(self) raises FromSQLError -> Float64:
        """Convert the SQL value to its Float64 representation.

        REAL values are returned as-is. INTEGER values are converted, since SQLite
        freely returns integers for numeric expressions (e.g. `sum()` over an INTEGER
        column, or a REAL-affinity column holding a whole number).

        Returns:
            A Float64 representing the SQL value.

        Raises:
            FromSQLError.invalid_type: If the value is not of type REAL or INTEGER.
        """
        match self:
            case .real(value):
                return value
            case .integer(value):
                return Float64(value)
            case _:
                raise FromSQLError.invalid_type(InvalidTypeError(self.data_type(), "REAL or INTEGER"))

    def as_float64_or_null(self) raises FromSQLError -> Optional[Float64]:
        """Convert the SQL value to its Float64 representation.

        REAL values are returned as-is and INTEGER values are converted; see `as_float64()`.

        Returns:
            A Float64 representing the SQL value, or None if the value is NULL.

        Raises:
            FromSQLError.invalid_type: If the value is not of type REAL, INTEGER or NULL.
        """
        match self:
            case .real(value):
                return value
            case .integer(value):
                return Float64(value)
            case .null():
                return None
            case _:
                raise FromSQLError.invalid_type(InvalidTypeError(self.data_type(), "REAL, INTEGER or NULL"))

    def unsafe_as_blob(self) raises FromSQLError -> Span[Byte, Self.stmt]:
        """Convert the SQL value to its BLOB representation.

        **Unsafe: the returned span borrows memory owned by SQLite.** It is
        only valid for the current row — SQLite invalidates the pointer on the
        next `step()`, `reset()` or `finalize()` of the statement, and on a
        type conversion of the same column. The compiler will not catch misuse.
        Prefer `Row.get[List[Byte]]()` for an owned copy.

        This method provides a way to get the binary data representation
        of the stored SQL value, if it is of type BLOB.

        Returns:
            A Span of Bytes representing the SQL value.

        Raises:
            FromSQLError.invalid_type: If the value is not of type BLOB.
        """
        match self:
            case .blob(value):
                return value
            case _:
                raise FromSQLError.invalid_type(InvalidTypeError(self.data_type(), "BLOB"))

    def unsafe_as_blob_or_null(self) raises FromSQLError -> Optional[Span[Byte, Self.stmt]]:
        """Convert the SQL value to its BLOB representation.

        **Unsafe: the returned span borrows memory owned by SQLite.** It is
        only valid for the current row — SQLite invalidates the pointer on the
        next `step()`, `reset()` or `finalize()` of the statement, and on a
        type conversion of the same column. The compiler will not catch misuse.
        Prefer `Row.get[List[Byte]]()` for an owned copy.

        This method provides a way to get the binary data representation
        of the stored SQL value, if it is of type BLOB.

        Returns:
            A Span of Bytes representing the SQL value, or None if the value is NULL.

        Raises:
            FromSQLError.invalid_type: If the value is not of type BLOB or NULL.
        """
        match self:
            case .blob(value):
                return value
            case .null():
                return None
            case _:
                raise FromSQLError.invalid_type(InvalidTypeError(self.data_type(), "BLOB or NULL"))

    def unsafe_as_bytes(self) raises FromSQLError -> Span[Byte, Self.stmt]:
        """Convert the SQL value to a byte representation.

        **Unsafe: the returned span borrows memory owned by SQLite.** It is
        only valid for the current row — SQLite invalidates the pointer on the
        next `step()`, `reset()` or `finalize()` of the statement, and on a
        type conversion of the same column. The compiler will not catch misuse.
        Prefer `Row.get[List[Byte]]()` for an owned copy.

        This method provides a way to get byte data for either BLOB or TEXT SQL values.

        Returns:
            A Span of Bytes representing the SQL value.

        Raises:
            FromSQLError.invalid_type: If the value is not of type BLOB or TEXT.
        """
        match self:
            case .blob(value):
                return value
            case .text(value):
                return value.as_bytes()
            case _:
                raise FromSQLError.invalid_type(InvalidTypeError(self.data_type(), "BLOB or TEXT"))

    def unsafe_as_bytes_or_null(self) raises FromSQLError -> Optional[Span[Byte, Self.stmt]]:
        """Convert the SQL value to a byte representation.

        **Unsafe: the returned span borrows memory owned by SQLite.** It is
        only valid for the current row — SQLite invalidates the pointer on the
        next `step()`, `reset()` or `finalize()` of the statement, and on a
        type conversion of the same column. The compiler will not catch misuse.
        Prefer `Row.get[List[Byte]]()` for an owned copy.

        This method provides a way to get byte data for either BLOB or TEXT SQL values.

        Returns:
            A Span of Bytes representing the SQL value, or None if the value is NULL.

        Raises:
            FromSQLError.invalid_type: If the value is not of type BLOB, TEXT, or NULL.
        """
        match self:
            case .blob(value):
                return value
            case .text(value):
                return value.as_bytes()
            case .null():
                return None
            case _:
                raise FromSQLError.invalid_type(InvalidTypeError(self.data_type(), "BLOB, TEXT, or NULL"))
