"""`FromSQL` trait: SQLite → Mojo type conversion for reading columns."""
import emberjson
from slight.enums import DataType
from slight.types.int128 import INT128_BLOB_SIZE, INT128_SIGN_BIT, from_be_bytes
from slight.types.to_sql import _JSONText
from slight.types.value_ref import ValueRef
from std.builtin.rebind import downcast
from std.collections import Counter, Deque, LinkedList, Set
from std.hash import HasherBuilder
from std.math import isinf
from std.memory import ArcPointer, OwnedPointer, forget_deinit
from std.sys import size_of
from std.utils.numerics import inf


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


union FromSQLError(Copyable, Writable):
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


trait _WrapsFromSQL:
    """Implemented by `Optional` and pointers, which read whatever the type inside them reads."""

    @staticmethod
    def _inner_reads_json_text() -> Bool:
        """Returns whether the wrapped type reads JSON text.

        Returns:
            True if it does.
        """
        ...


trait _ReadsNull:
    """Implemented by types that have a value for NULL, so a typed SQL function is called with it."""

    pass


def _reads_json_text[T: AnyType]() -> Bool:
    """Returns whether `T` reads JSON text, so an element of a JSON array must be passed to it unparsed.

    Parameters:
        T: The type.

    Returns:
        True if it does.
    """
    comptime if conforms_to(T, _JSONText):
        return True
    elif conforms_to(T, _WrapsFromSQL):
        return T._inner_reads_json_text()
    else:
        return False


__extension Optional(FromSQL, _ReadsNull, _WrapsFromSQL):
    @staticmethod
    def _inner_reads_json_text() -> Bool:
        """Returns whether the wrapped type reads JSON text.

        Returns:
            True if it does.
        """
        return _reads_json_text[Self.T]()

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


__extension NoneType(FromSQL, _ReadsNull):
    def __init__(out self, value: ValueRef):
        """Initializes the type from a SQL value.

        Args:
            value: The SQL value to construct the type from.
        """
        self = None


__extension SIMD(FromSQL, _WrapsFromSQL):
    @staticmethod
    def _inner_reads_json_text() -> Bool:
        """Returns whether this is a vector read from a JSON array, rather than a scalar or a BLOB.

        Returns:
            True if it is.
        """
        return Self.length > 1 and Self.dtype != DType.uint8

    def __init__(out self, value: ValueRef) raises FromSQLError:
        """Initializes the type from a SQL value.

        Args:
            value: The SQL value to construct the type from.

        `Int128` and `UInt128` read the 16-byte BLOB they're stored as (see `slight.types.int128`),
        or widen an INTEGER. `Int256` and `UInt256` widen an INTEGER.

        A vector reads what `ToSQL` writes for it: a BLOB of `length` bytes for `uint8`, and a JSON array
        of `length` elements in TEXT for any other dtype.

        Raises:
            FromSQLError.invalid_type: If the value cannot be converted to the type.
            FromSQLError.out_of_range: If the value cannot be stored in the provided type.
            FromSQLError.other: If a number is too large for the float type, or an 8-bit float type can't hold it.
            FromSQLError.invalid_blob_size: If an `Int128` or `UInt128` BLOB isn't 16 bytes, or a `uint8` vector's
                BLOB isn't `length` bytes.
        """
        comptime if Self.length > 1:
            self = Self(0)
            comptime if Self.dtype == DType.uint8:
                var bytes = value.unsafe_as_blob()
                if len(bytes) != Self.length:
                    raise FromSQLError.invalid_blob_size(
                        InvalidBlobSizeError(expected_size=UInt(Self.length), blob_size=UInt(len(bytes)))
                    )
                for i in range(Self.length):
                    self[i] = Scalar[Self.dtype](bytes[i])
            else:
                comptime assert (
                    Self.dtype != DType.int128 and Self.dtype != DType.uint128
                ), "A SIMD vector of 128-bit integers can't be read from SQL: they are BLOBs, which JSON can't hold."
                var tokens = _json_array_tokens(value.unsafe_as_string_span(), length=Self.length)
                for i in range(Self.length):
                    self[i] = _from_json_token[Scalar[Self.dtype]](StringSpan(unsafe_from_utf8=tokens[i]._data))
            return

        comptime float_types = [DType.float16, DType.bfloat16, DType.float32, DType.float64]
        comptime small_float_types = [
            DType.float8_e4m3fn,
            DType.float8_e4m3fnuz,
            DType.float8_e5m2,
            DType.float8_e5m2fnuz,
            DType.float8_e8m0fnu,
        ]
        comptime int_types = [
            DType.int,
            DType.int8,
            DType.int16,
            DType.int32,
            DType.int64,
            DType.int128,
            DType.int256,
            DType.uint,
            DType.uint8,
            DType.uint16,
            DType.uint32,
            DType.uint64,
            DType.uint128,
            DType.uint256,
        ]
        comptime assert (
            Self.dtype in int_types
            or Self.dtype in float_types
            or Self.dtype in small_float_types
            or Self.dtype == DType.bool
        ), (
            t"To construct a SIMD type from a ValueRef, it must be bool or one of the int or float dtypes. Received:"
            t" {Self.dtype}"
        )

        comptime if Self.dtype in float_types:
            var v = value.as_float64()
            self = Scalar[Self.dtype](v)
            # Too large a number becomes an infinity. Checking the result, rather than comparing with the largest
            # finite value, accepts a number just above it that rounds down to it.
            comptime if Self.dtype != DType.float64:
                if isinf(self) and not isinf(v):
                    raise FromSQLError.other(Error(t"{v} does not fit in {Self.dtype}"))
        elif Self.dtype in small_float_types:
            # Casting to these types clamps to the largest finite value, so check that the value fits first.
            var v = value.as_float64()
            comptime if Self.dtype == DType.float8_e5m2:
                # The only one of them with infinities.
                if isinf(v):
                    self = inf[Self.dtype]() if v > 0 else -inf[Self.dtype]()
                    return
            var fits: Bool
            comptime if Self.dtype == DType.float8_e8m0fnu:
                # Holds only the powers of two up to 2^127, for which there is no `max_finite`.
                fits = 0 < v <= 2.0**127
            else:
                fits = abs(v) <= Float64(Scalar[Self.dtype].max_finite)
            if not fits:
                raise FromSQLError.other(Error(t"{v} does not fit in {Self.dtype}"))
            self = Scalar[Self.dtype](v)
        elif Self.dtype == DType.bool:
            self = rebind[Scalar[Self.dtype]](Scalar[DType.bool](value.as_int64() != 0))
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


def _from_json_token[T: Movable](token: StringSpan) raises FromSQLError -> T:
    """Converts one element of a JSON array, by giving `T` the SQL value SQLite's `json_each` would.

    `true` and `false` are 1 and 0, and an array or object is its own JSON text. A number too large for
    an INTEGER is a REAL, and one too large for a REAL, such as the `9e999` that `ToSQL` writes, an infinity.
    Types that are stored as JSON get the element's JSON text whatever it is.

    Parameters:
        T: The type to convert to. It must own its data, since the SQL value doesn't outlive this call.

    Args:
        token: The element's JSON text. emberjson has checked it, except for what is inside an array or object.

    Returns:
        The converted element.

    Raises:
        FromSQLError: If the element can't be converted to `T`.
    """
    comptime assert conforms_to(T, FromSQL), String(t"{reflect[T].name()} does not implement `FromSQL`.")
    comptime if _reads_json_text[T]():
        # For a wrapper, `null` is the wrapper's: it makes an `Optional` empty.
        if conforms_to(T, _JSONText) or token != "null":
            return downcast[T, FromSQL](ValueRef.text(token))

    if token == "null":
        return downcast[T, FromSQL](ValueRef[ImmStaticOrigin].null())
    if token == "true" or token == "false":
        return downcast[T, FromSQL](ValueRef[ImmStaticOrigin].integer(Int64(token == "true")))
    if token.startswith("[") or token.startswith("{"):
        return downcast[T, FromSQL](ValueRef.text(token))
    if token.startswith('"'):
        var text: String
        try:
            text = emberjson.from_json[String](token)
        except e:
            raise FromSQLError.other(Error(e))
        return downcast[T, FromSQL](ValueRef.text(StringSpan(text)))

    if "." not in token and "e" not in token and "E" not in token:
        var integer = emberjson.try_from_json[Int64](token)
        if integer:
            return downcast[T, FromSQL](ValueRef[ImmStaticOrigin].integer(integer.value()))
    # The token is a valid number, so emberjson only rejects it for being too large.
    var infinity = -inf[DType.float64]() if token.startswith("-") else inf[DType.float64]()
    var real = emberjson.try_from_json[Float64](token).or_else(infinity)
    return downcast[T, FromSQL](ValueRef[ImmStaticOrigin].real(real))


def _json_array_tokens(text: StringSpan) raises FromSQLError -> List[emberjson.LazyValue[ImmOrigin(text.origin)]]:
    """Splits a JSON array into its elements' JSON text.

    `LazyValue` leaves the elements unparsed: parsing the numbers would reject infinities.

    Args:
        text: The JSON text.

    Returns:
        The elements, which borrow from `text`.

    Raises:
        FromSQLError.other: If the text is not a JSON array.
    """
    try:
        return emberjson.from_json[List[emberjson.LazyValue[ImmOrigin(text.origin)]]](text)
    except e:
        raise FromSQLError.other(Error(e))


def _json_array_tokens(
    text: StringSpan, *, length: Int
) raises FromSQLError -> List[emberjson.LazyValue[ImmOrigin(text.origin)]]:
    """Splits a JSON array that must have `length` elements into its elements' JSON text.

    Args:
        text: The JSON text.
        length: The number of elements there must be.

    Returns:
        The elements, which borrow from `text`.

    Raises:
        FromSQLError.other: If the text is not a JSON array, or has another number of elements.
    """
    var tokens = _json_array_tokens(text)
    if len(tokens) != length:
        raise FromSQLError.other(Error(t"expected a JSON array of {length} elements, got {len(tokens)}"))
    return tokens^


def _from_json_array[T: Movable & Deinitable](text: StringSpan) raises FromSQLError -> List[T]:
    """Converts each element of a JSON array to `T`.

    Parameters:
        T: The element type.

    Args:
        text: The JSON text.

    Returns:
        The converted elements.

    Raises:
        FromSQLError: If the text is not a JSON array, or an element can't be converted.
    """
    var tokens = _json_array_tokens(text)
    var items = List[T](capacity=len(tokens))
    for token in tokens:
        items.append(_from_json_token[T](StringSpan(unsafe_from_utf8=token._data)))
    return items^


def _from_json_key[K: Movable](key: String) raises FromSQLError -> K:
    """Converts the key of a JSON object, reversing how `ToSQL` writes keys.

    JSON keys are always strings. A type that reads TEXT gets the key as it is. Any other type was
    written as its JSON in quotes, `"1"` for the key 1, so it gets the value of that JSON.

    Parameters:
        K: The key type.

    Args:
        key: The key, unescaped.

    Returns:
        The converted key.

    Raises:
        FromSQLError: If the key can't be converted to `K`.
    """
    comptime assert conforms_to(K, FromSQL), String(t"{reflect[K].name()} does not implement `FromSQL`.")
    comptime if not _reads_json_text[K]():
        try:
            return downcast[K, FromSQL](ValueRef.text(StringSpan(key)))
        except e:
            # Only a type that doesn't read TEXT at all may have been written as something else.
            match e:
                case .invalid_type(_):
                    pass
                case _:
                    raise e^
    # Check that the key is one JSON value, as `_from_json_token` needs.
    var token: emberjson.LazyValue[origin_of(key)]
    try:
        token = emberjson.from_json[emberjson.LazyValue[origin_of(key)]](StringSpan(key))
    except:
        raise FromSQLError.other(Error(t"the JSON key {repr(key)} can't be converted to {reflect[K].name()}"))
    return _from_json_token[K](StringSpan(unsafe_from_utf8=token._data))


def _json_object_tokens(
    text: StringSpan,
) raises FromSQLError -> Dict[String, emberjson.LazyValue[ImmOrigin(text.origin)]]:
    """Splits a JSON object into its unescaped keys and its values' JSON text.

    Args:
        text: The JSON text.

    Returns:
        The entries, whose values borrow from `text`.

    Raises:
        FromSQLError.other: If the text is not a JSON object, or repeats a key.
    """
    try:
        return emberjson.from_json[Dict[String, emberjson.LazyValue[ImmOrigin(text.origin)]]](text)
    except e:
        raise FromSQLError.other(Error(e))


__extension List(FromSQL):
    def __init__(out self, value: ValueRef) raises FromSQLError:
        """Reads bytes from a BLOB, and any other element type from a JSON array in TEXT.

        Each element is converted by its own `FromSQL`, so this reads what `ToSQL` writes for a list.

        Args:
            value: The SQL value to construct the type from.

        Raises:
            FromSQLError.invalid_type: If the value is not a BLOB, for bytes, or TEXT, for other types.
            FromSQLError.other: If the text is not a JSON array.
            FromSQLError: If an element cannot be converted.
        """
        comptime if Self.T == Byte:
            self = rebind_var[List[Self.T]](List[Byte](value.unsafe_as_blob()))
        else:
            comptime assert conforms_to(Self.T, FromSQL), String(
                t"The element type of `List` must conform to `FromSQL`. {reflect[Self.T].name()} does not."
            )
            comptime assert conforms_to(Self.T, Deinitable), String(
                t"The element type of `List` must be `Deinitable`. {reflect[Self.T].name()} is not."
            )
            self = rebind_var[List[Self.T]](_from_json_array[Self.T](value.unsafe_as_string_span()))


__extension Array(FromSQL):
    def __init__(out self, value: ValueRef) raises FromSQLError:
        """Reads bytes from a BLOB, e.g. a UUID or a hash, and any other element type from a JSON array in TEXT.

        There must be exactly `length` elements.

        Args:
            value: The SQL value to construct the type from.

        Raises:
            FromSQLError.invalid_type: If the value is not a BLOB, for bytes, or TEXT, for other types.
            FromSQLError.invalid_blob_size: If the BLOB has another length.
            FromSQLError.other: If the text is not a JSON array of `length` elements.
            FromSQLError: If an element cannot be converted.
        """
        comptime if Self.T == Byte:
            var bytes = value.unsafe_as_blob()
            if len(bytes) != Self.length:
                raise FromSQLError.invalid_blob_size(
                    InvalidBlobSizeError(expected_size=UInt(Self.length), blob_size=UInt(len(bytes)))
                )
            var array = Array[Byte, Self.length](fill=0)
            for i in range(Self.length):
                array[i] = bytes[i]
            # `Array` is only movable if its elements are, which the compiler can't tell from `T == Byte`.
            comptime assert conforms_to(Self.T, Movable)
            self = rebind_var[Array[Self.T, Self.length]](array^)
        else:
            comptime assert conforms_to(Self.T, FromSQL), String(
                t"The element type of `Array` must conform to `FromSQL`. {reflect[Self.T].name()} does not."
            )
            comptime assert conforms_to(Self.T, Movable & Deinitable), String(
                t"The element type of `Array` must be `Movable` and `Deinitable`. {reflect[Self.T].name()} is not."
            )
            var tokens = _json_array_tokens(value.unsafe_as_string_span(), length=Self.length)
            comptime ET = downcast[Self.T, Movable & Deinitable]
            # Convert every element before touching `array`, so an error can't leave it partly initialized.
            var items = List[ET](capacity=Self.length)
            for token in tokens:
                items.append(_from_json_token[ET](StringSpan(unsafe_from_utf8=token._data)))
            var array = Array[ET, Self.length](uninitialized=True)
            for i in reversed(range(Self.length)):
                array.unsafe_ptr().unsafe_offset(i).unsafe_write(items.pop())
            self = rebind_var[Self](array^)


__extension Deque(FromSQL):
    def __init__(out self, value: ValueRef) raises FromSQLError:
        """Reads the elements from a JSON array in TEXT, converting each by its own `FromSQL`.

        Args:
            value: The SQL value to construct the type from.

        Raises:
            FromSQLError.invalid_type: If the value is not TEXT.
            FromSQLError.other: If the text is not a JSON array.
            FromSQLError: If an element cannot be converted.
        """
        comptime assert conforms_to(Self.ElementType, FromSQL), String(
            t"The element type of `Deque` must conform to `FromSQL`. {reflect[Self.ElementType].name()} does not."
        )
        comptime assert conforms_to(Self.ElementType, Deinitable), String(
            t"The element type of `Deque` must be `Deinitable`. {reflect[Self.ElementType].name()} is not."
        )
        var items = _from_json_array[Self.ElementType](value.unsafe_as_string_span())
        self = Self(capacity=len(items))
        for var item in items^:
            self.append(item^)


__extension LinkedList(FromSQL):
    def __init__(out self, value: ValueRef) raises FromSQLError:
        """Reads the elements from a JSON array in TEXT, converting each by its own `FromSQL`.

        Args:
            value: The SQL value to construct the type from.

        Raises:
            FromSQLError.invalid_type: If the value is not TEXT.
            FromSQLError.other: If the text is not a JSON array.
            FromSQLError: If an element cannot be converted.
        """
        comptime assert conforms_to(Self.ElementType, FromSQL), String(
            t"The element type of `LinkedList` must conform to `FromSQL`. {reflect[Self.ElementType].name()} does not."
        )
        comptime assert conforms_to(Self.ElementType, Deinitable), String(
            t"The element type of `LinkedList` must be `Deinitable`. {reflect[Self.ElementType].name()} is not."
        )
        var items = _from_json_array[Self.ElementType](value.unsafe_as_string_span())
        self = Self()
        for var item in items^:
            self.append(item^)


__extension Set(FromSQL):
    def __init__(out self, value: ValueRef) raises FromSQLError:
        """Reads the elements from a JSON array in TEXT, converting each by its own `FromSQL`. Repeated elements are
        kept once.

        Args:
            value: The SQL value to construct the type from.

        Raises:
            FromSQLError.invalid_type: If the value is not TEXT.
            FromSQLError.other: If the text is not a JSON array.
            FromSQLError: If an element cannot be converted.
        """
        comptime assert conforms_to(Self.T, FromSQL), String(
            t"The element type of `Set` must conform to `FromSQL`. {reflect[Self.T].name()} does not."
        )
        comptime assert conforms_to(Self.T, Deinitable), String(
            t"The element type of `Set` must be `Deinitable`. {reflect[Self.T].name()} is not."
        )
        comptime assert conforms_to(Self.S, Defaultable), "The hasher of `Set` must be `Defaultable`."
        var items = _from_json_array[Self.T](value.unsafe_as_string_span())
        self = Self()
        for var item in items^:
            self.add(item^)


__extension Tuple(FromSQL):
    def __init__(out self, value: ValueRef) raises FromSQLError:
        """Reads the elements from a JSON array in TEXT, converting each by its own `FromSQL`.

        Args:
            value: The SQL value to construct the type from.

        Raises:
            FromSQLError.invalid_type: If the value is not TEXT.
            FromSQLError.other: If the text is not a JSON array with as many elements as the tuple.
            FromSQLError: If an element cannot be converted.
        """
        comptime for i in range(Self.Ts.length):
            comptime AT = Self.Ts[i]
            comptime assert conforms_to(AT, FromSQL), String(
                t"The element types of `Tuple` must conform to `FromSQL`. {reflect[AT].name()} does not."
            )
            comptime assert conforms_to(AT, Movable & Deinitable), String(
                t"The element types of `Tuple` must be `Movable` and `Deinitable`. {reflect[AT].name()} is not."
            )

        var tokens = _json_array_tokens(value.unsafe_as_string_span(), length=Self.Ts.length)
        # A tuple can't be built one element at a time, so write the elements into uninitialized storage for one.
        # Until they are all there, only the first `count` may be destroyed.
        var storage = Array[Self, 1](uninitialized=True)
        var count = 0
        try:
            comptime for i in range(Self.Ts.length):
                comptime AT = downcast[Self.Ts[i], Movable & Deinitable]
                var element = _from_json_token[AT](StringSpan(unsafe_from_utf8=tokens[i]._data))
                Pointer(to=rebind[AT](storage.unsafe_ptr()[][i])).unsafe_write(element^)
                count += 1
        except e:
            comptime for i in range(Self.Ts.length):
                comptime AT = downcast[Self.Ts[i], Movable & Deinitable]
                if i < count:
                    Pointer(to=rebind[AT](storage.unsafe_ptr()[][i])).unsafe_deinit_pointee()
            forget_deinit(storage^)
            raise e^
        comptime assert conforms_to(Self, Movable)
        self = storage.unsafe_ptr().unsafe_take_pointee()
        forget_deinit(storage^)


__extension Dict(FromSQL):
    def __init__(out self, value: ValueRef) raises FromSQLError:
        """Reads the entries from a JSON object in TEXT, converting each key and value by its own `FromSQL`.

        Keys of a type that doesn't read TEXT are converted from the JSON inside the string: the key `"1"`
        is 1 for an `Int`.

        Args:
            value: The SQL value to construct the type from.

        Raises:
            FromSQLError.invalid_type: If the value is not TEXT.
            FromSQLError.other: If the text is not a JSON object, or repeats a key.
            FromSQLError: If a key or value cannot be converted.
        """
        comptime assert conforms_to(Self.K, FromSQL), String(
            t"The key type of `Dict` must conform to `FromSQL`. {reflect[Self.K].name()} does not."
        )
        comptime assert conforms_to(Self.V, FromSQL), String(
            t"The value type of `Dict` must conform to `FromSQL`. {reflect[Self.V].name()} does not."
        )
        comptime assert conforms_to(Self.K, Deinitable) and conforms_to(Self.V, Deinitable), String(
            t"The key and value types of `Dict` must be `Deinitable`."
        )
        comptime assert conforms_to(
            Self.S, Defaultable & Movable & Deinitable
        ), "The hasher of `Dict` must be `Defaultable`, `Movable` and `Deinitable`."
        comptime KT = downcast[Self.K, KeyElement & Deinitable]
        comptime VT = downcast[Self.V, Movable & Deinitable]
        comptime ST = downcast[Self.S, HasherBuilder & Defaultable & Movable & Deinitable]

        var result = Dict[KT, VT, ST]()
        for entry in _json_object_tokens(value.unsafe_as_string_span()).items():
            var key = _from_json_key[KT](entry.key)
            result[key^] = _from_json_token[VT](StringSpan(unsafe_from_utf8=entry.value._data))
        self = rebind_var[Self](result^)


__extension Counter(FromSQL):
    def __init__(out self, value: ValueRef) raises FromSQLError:
        """Reads the counts from a JSON object in TEXT, converting each key as for a `Dict`.

        Args:
            value: The SQL value to construct the type from.

        Raises:
            FromSQLError.invalid_type: If the value is not TEXT.
            FromSQLError.other: If the text is not a JSON object, or repeats a key.
            FromSQLError: If a key cannot be converted, or a count is not an INTEGER.
        """
        comptime assert conforms_to(Self.V, FromSQL), String(
            t"The value type of `Counter` must conform to `FromSQL`. {reflect[Self.V].name()} does not."
        )
        comptime assert conforms_to(
            Self.S, Defaultable & Movable & Deinitable
        ), "The hasher of `Counter` must be `Defaultable`, `Movable` and `Deinitable`."
        comptime ST = downcast[Self.S, HasherBuilder & Defaultable & Movable & Deinitable]

        var result = Counter[Self.V, ST]()
        for entry in _json_object_tokens(value.unsafe_as_string_span()).items():
            var key = _from_json_key[Self.V](entry.key)
            result[key] = _from_json_token[Int](StringSpan(unsafe_from_utf8=entry.value._data))
        self = rebind_var[Self](result^)


__extension Codepoint(FromSQL):
    def __init__(out self, value: ValueRef) raises FromSQLError:
        """Reads a codepoint from its number.

        Args:
            value: The SQL value to construct the type from.

        Raises:
            FromSQLError.invalid_type: If the value is not an INTEGER.
            FromSQLError.out_of_range: If the number is not a Unicode scalar value.
        """
        var v = value.as_int64()
        # Check before narrowing to 32 bits, which would wrap.
        if v < 0 or v > 0x10FFFF:
            raise FromSQLError.out_of_range(v)
        guard case .some(codepoint) = Codepoint.from_u32(UInt32(v)) else:
            raise FromSQLError.out_of_range(v)
        self = codepoint


__extension OwnedPointer(FromSQL, _WrapsFromSQL):
    @staticmethod
    def _inner_reads_json_text() -> Bool:
        """Returns whether the pointed-to type reads JSON text.

        Returns:
            True if it does.
        """
        return _reads_json_text[Self.T]()

    def __init__(out self, value: ValueRef) raises FromSQLError:
        """Reads the pointed-to type into a new allocation.

        Args:
            value: The SQL value to construct the type from.

        Raises:
            FromSQLError: If the value cannot be converted to the pointed-to type.
        """
        comptime assert conforms_to(Self.T, FromSQL), String(
            t"The internal type of `OwnedPointer` must conform to `FromSQL`. {reflect[Self.T].name()} does not."
        )
        var inner = downcast[Self.T, FromSQL](value)
        self = Self(rebind_var[Self.T](inner^))


__extension ArcPointer(FromSQL, _WrapsFromSQL):
    @staticmethod
    def _inner_reads_json_text() -> Bool:
        """Returns whether the pointed-to type reads JSON text.

        Returns:
            True if it does.
        """
        return _reads_json_text[Self.T]()

    def __init__(out self, value: ValueRef) raises FromSQLError:
        """Reads the pointed-to type into a new allocation.

        Args:
            value: The SQL value to construct the type from.

        Raises:
            FromSQLError: If the value cannot be converted to the pointed-to type.
        """
        comptime assert conforms_to(Self.T, FromSQL), String(
            t"The internal type of `ArcPointer` must conform to `FromSQL`. {reflect[Self.T].name()} does not."
        )
        var inner = downcast[Self.T, FromSQL](value)
        self = Self(rebind_var[Self.T](inner^))
