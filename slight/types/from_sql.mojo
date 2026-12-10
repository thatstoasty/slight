"""`FromSQL` trait: SQLite → Mojo type conversion for reading columns."""
from slight.enums import DataType
from slight.types.value_ref import ValueRef
from slight.types.int128 import INT128_BLOB_SIZE, INT128_SIGN_BIT, from_be_bytes
from std.builtin.rebind import downcast
from std.sys import size_of


@fieldwise_init
struct InvalidBlobSizeError(Copyable, Writable):
    """A BLOB value's length does not match the fixed size of the requested Mojo type."""

    var expected_size: UInt
    """The expected size of the blob."""
    var blob_size: UInt
    """The actual size of the blob that was returned."""


@fieldwise_init
struct InvalidTypeError(Copyable, Writable):
    """A SQLite value's storage class cannot be converted to the requested Mojo type."""

    var actual: DataType
    """The storage class of the value that was read."""
    var expected: StaticString
    """The storage classes the conversion accepts, e.g. `"INTEGER"` or `"REAL or INTEGER"`."""

    def write_to(self, mut writer: Some[Writer]):
        """Writes a description of the mismatch, e.g. `value is TEXT, expected INTEGER`.

        Args:
            writer: The writer to write to.
        """
        writer.write("value is ", self.actual.name(), ", expected ", self.expected)


__union FromSQLError(Copyable, Writable):
    """Why a SQLite value could not be converted to the requested Mojo type.

    Raised by `FromSQL` initializers and the `ValueRef.as_*` accessors. It carries
    no column information: `Row.get` wraps it in a `ColumnConversionError` that does.
    """

    case invalid_type(InvalidTypeError)
    """Error when an sqlite value is requested, but the type of the result
    cannot be converted to the requested Mojo type."""

    case out_of_range(Int64)
    """Error when the i64 value returned by SQLite cannot be stored into the requested type."""

    case utf8_error(Error)
    """Error converting a string to UTF-8."""

    case invalid_blob_size(InvalidBlobSizeError)
    """Error when the blob result returned by SQLite cannot be stored into the
    requested type due to a size mismatch."""

    case other(Error)
    """An error case available for implementors of the [`FromSql`] trait."""


trait FromSQL(Movable):
    """A trait for types that can be constructed from a SQL value."""

    def __init__(out self, value: ValueRef) raises FromSQLError:
        """Initializes the type from a SQL value.

        Args:
            value: The SQL value to construct the type from.

        Raises:
            FromSQLError: If the value cannot be converted to the type.
        """
        ...


__extension Optional(FromSQL):
    def __init__(out self, value: ValueRef) raises FromSQLError:
        """Initializes the type from a SQL value.

        Args:
            value: The SQL value to construct the type from.

        Raises:
            FromSQLError.invalid_type: If the value cannot be converted to the type.
        """
        # Assert T conforms to FromSQL at compile time.
        # Then that enables us to safely downcast the value to T and call its FromSQL initializer.
        # We rely on the that initializer to properly construct itself from the sqlite value.
        comptime assert conforms_to(Self.T, FromSQL), String(
            "Optional can only be used with types that implement `FromSQL`. ",
            reflect[Self.T].name(),
            " does not implement `FromSQL`.",
        )
        match value:
            case .null():
                self = None
            case _:
                self = downcast[Self.T, FromSQL](value)


__extension String(FromSQL):
    def __init__(out self, value: ValueRef) raises FromSQLError:
        """Initializes the type from a SQL value.

        Args:
            value: The SQL value to construct the type from.

        Raises:
            FromSQLError.invalid_type: If the value cannot be converted to the type.
        """
        self = Self(value.unsafe_as_string_span())


__extension Bool(FromSQL):
    def __init__(out self, value: ValueRef) raises FromSQLError:
        """Initializes the type from a SQL value.

        Args:
            value: The SQL value to construct the type from.

        Raises:
            FromSQLError.invalid_type: If the value cannot be converted to the type.
        """
        # SQLite has no boolean storage class: any non-zero INTEGER is true.
        self = value.as_int64() != 0


__extension NoneType(FromSQL):
    def __init__(out self, value: ValueRef):
        """Initializes the type from a SQL value.

        Args:
            value: The SQL value to construct the type from.
        """
        self = None


__extension SIMD(FromSQL):
    def __init__(out self, value: ValueRef) raises FromSQLError:
        """Initializes the type from a SQL value.

        Args:
            value: The SQL value to construct the type from.

        `Int128` and `UInt128` read the 16-byte BLOB they're stored as (see `slight.types.int128`),
        or widen an INTEGER.

        Raises:
            FromSQLError.invalid_type: If the value cannot be converted to the type.
            FromSQLError.out_of_range: If the value cannot be stored in the provided type.
            FromSQLError.invalid_blob_size: If an `Int128` or `UInt128` BLOB isn't 16 bytes.
        """
        comptime assert Self.length == 1, "Only SIMD vectors of size 1 can be constructed from SQL parameters"
        comptime float_types = [DType.float16, DType.float32, DType.float64]
        comptime int_types = [
            DType.int,
            DType.int8,
            DType.int16,
            DType.int32,
            DType.int64,
            DType.int128,
            DType.uint,
            DType.uint8,
            DType.uint16,
            DType.uint32,
            DType.uint64,
            DType.uint128,
        ]
        comptime assert Self.dtype in int_types or Self.dtype in float_types, (
            t"To construct a SIMD type from a ValueRef, it must be one of the int or float dtypes. Received:"
            t" {Self.dtype}"
        )

        comptime if Self.dtype in float_types:
            self = Scalar[Self.dtype](value.as_float64())
        elif Self.dtype in int_types:
            comptime if Self.dtype == DType.int128 or Self.dtype == DType.uint128:
                var data_type = value.data_type()
                if data_type == DataType.blob:
                    var bytes = value.unsafe_as_blob()
                    if len(bytes) != INT128_BLOB_SIZE:
                        raise FromSQLError.invalid_blob_size(
                            InvalidBlobSizeError(expected_size=UInt(INT128_BLOB_SIZE), blob_size=UInt(len(bytes)))
                        )
                    var bits = from_be_bytes(bytes)
                    comptime if Self.dtype == DType.int128:
                        bits ^= INT128_SIGN_BIT
                    self = Scalar[Self.dtype](bits.cast[Self.dtype]())
                    return
                if data_type != DataType.integer:
                    raise FromSQLError.invalid_type(InvalidTypeError(data_type, "BLOB or INTEGER"))
            var v = value.as_int64()
            # Reject values that don't fit instead of silently wrapping (e.g. 300 as UInt8 -> 44).
            comptime if Self.dtype.is_unsigned():
                var fits = v >= 0
                comptime if size_of[Self]() < size_of[Int64]():
                    fits = fits and v <= Int64(Scalar[Self.dtype].max)
                if not fits:
                    raise FromSQLError.out_of_range(v)
            else:
                comptime if size_of[Self]() < size_of[Int64]():
                    if v < Int64(Scalar[Self.dtype].min) or v > Int64(Scalar[Self.dtype].max):
                        raise FromSQLError.out_of_range(v)
            self = Scalar[Self.dtype](v)
        else:
            raise FromSQLError.invalid_type(InvalidTypeError(value.data_type(), "INTEGER or REAL"))


__extension List(FromSQL):
    def __init__(out self, value: ValueRef) raises FromSQLError:
        """Initializes the type from a SQL value.

        Args:
            value: The SQL value to construct the type from.

        Raises:
            FromSQLError.invalid_type: If the value cannot be converted to the type.
        """
        comptime assert Self.T == Byte, String(
            t"List can only be used with Byte type for `FromSQL`. {reflect[Self.T].name()} is not Byte."
        )
        self = rebind_var[List[Self.T]](List[Byte](value.unsafe_as_blob()))
