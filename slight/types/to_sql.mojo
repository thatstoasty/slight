"""ToSQL trait and implementations for converting Mojo types to SQLite values.

This module provides the ToSQL trait which allows converting Mojo types
into SQLite-compatible values for binding to prepared statements.
"""
from slight.types import value
from slight.types.value_ref import ValueRef
from slight.types.value import Value
from slight.types.array import ValueArray, ARRAY_POINTER_TYPE
from slight.types.pointer import PointerRef
from slight.types.int128 import INT128_SIGN_BIT, to_be_bytes
from slight.error import IntegralValueOutOfRangeError
from std.sys import size_of


__union ToSQLError(Copyable, Writable):
    """Error available for the implementors of the `ToSql` trait."""

    case out_of_range()
    """Error when an integral value does not fit in a SQLite INTEGER (Int64)."""
    case error(Error)
    """The underlying error explaining why the value could not be converted."""


__union ToSQLOutput[ref_origin: ImmOrigin](Movable):
    """What a `ToSQL` implementation returns: either a borrow or an owned value.

    Return a `ValueRef` when the SQL representation already exists in memory —
    the bytes of a `String`, the elements of a `List[Byte]`, or a scalar — so no
    allocation is needed.

    Return a `Value` when the representation must be *computed* and therefore
    has nowhere to be borrowed from: a date formatted as ISO text, a UUID, an
    enum rendered as a string. Returning a `ValueRef` view of a local temporary
    in those cases would dangle, and the compiler rejects it.

    Both convert implicitly, so `to_sql` can return either one directly. To read
    an output, `match` on it: `case .borrowed(value_ref):`, `case .owned(value):`
    or `case .pointer(pointer_ref):`.

    The third case, `pointer`, passes a Mojo value through SQLite's pointer-passing
    interface (see `PointerRef`), e.g. a `ValueArray` for the `rarray` table-valued
    function. It is not an ordinary SQL value: SQL sees it as NULL, and only code
    asking for its type tag can read it.

    Parameters:
        ref_origin: The origin of the borrowed value, when borrowing.
    """

    case borrowed(ValueRef[Self.ref_origin])
    """A value borrowed from memory that outlives the output."""
    case owned(Value)
    """A value computed by `to_sql`, which owns its buffers."""
    case pointer(PointerRef[Self.ref_origin])
    """A borrowed Mojo value, passed as a typed pointer."""

    @implicit
    def __init__(out self, value: ValueRef[Self.ref_origin]):
        """Initialize from a borrowed value.

        Args:
            value: The borrowed value.
        """
        self = Self.borrowed(value)

    @implicit
    def __init__(out self, var value: Value):
        """Initialize from an owned value.

        Args:
            value: The owned value.
        """
        self = Self.owned(value^)

    @implicit
    def __init__(out self, value: PointerRef[Self.ref_origin]):
        """Initialize from a borrowed value to pass as a pointer.

        Args:
            value: The pointer reference.
        """
        self = Self.pointer(value)


trait ToSQL(Movable):
    """A trait for types that can be converted into SQLite values.

    Types implementing this trait can be used as parameters in SQL queries.
    The conversion may fail, raising an error if the type cannot be properly
    represented as a SQLite value.
    """

    # TODO: How can I enforce an immutable origin here? If I don't use ref, then
    # it complains that self might be a register_passable type.
    def to_sql[ref_origin: ImmOrigin, //](ref[ref_origin] self) raises ToSQLError -> ToSQLOutput[ref_origin]:
        """Convert this value into something bindable to SQL.

        Return a `ValueRef` when the SQL representation already exists in
        memory, or a `Value` when it has to be computed and therefore has no
        buffer to borrow from.

        Returns:
            A `ToSQLOutput` containing the SQLite-compatible value.

        Raises:
            ToSQLError: If the value cannot be converted to a SQLite-compatible value.
        """
        ...


# TODO: Probably need to handle the interior origin of the Optional correctly here.
__extension Optional(ToSQL):
    def to_sql[ref_origin: ImmOrigin, //](ref[ref_origin] self) raises ToSQLError -> ToSQLOutput[ref_origin]:
        """Convert an Optional value to a SQL parameter, handling None as NULL.

        Returns:
            A ValueRef containing the SQLite-compatible value.
        """
        comptime assert conforms_to(Self.T, ToSQL), String(
            "Optional can only be used with types that implement `ToSQL`. ",
            reflect[Self.T].name(),
            " does not implement `ToSQL`.",
        )
        if not self:
            return ValueRef[ref_origin].null()

        # Delegate to the wrapped value. A borrowed result is re-origined onto
        # `self` (the payload lives inside it), while an owned inner value
        # passes straight through instead of being dropped.
        var inner = self.value().to_sql()
        match inner:
            case .owned(value):
                return value.copy()
            case .borrowed(value_ref):
                return value_ref.unsafe_origin_cast[ref_origin]()
            case .pointer(pointer_ref):
                return pointer_ref.unsafe_origin_cast[ref_origin]()


__extension ValueArray(ToSQL):
    def to_sql[ref_origin: ImmOrigin, //](ref[ref_origin] self) -> ToSQLOutput[ref_origin]:
        """Bind the array as a pointer for `rarray(?)`. The values are shared, not copied.

        Returns:
            A pointer output tagged `rarray`.
        """
        return PointerRef[ref_origin].to(self, ARRAY_POINTER_TYPE)


__extension Bool(ToSQL):
    def to_sql[ref_origin: ImmOrigin, //](ref[ref_origin] self) -> ToSQLOutput[ref_origin]:
        """Convert a Bool to a SQL parameter (as INTEGER 0 or 1).

        Returns:
            A ValueRef containing the SQLite-compatible value.
        """
        return ValueRef[ref_origin].integer(Int64(self))


# TODO: Once where clauses supported on extension, use where to assert SIMD is scalar for conformance
__extension SIMD(ToSQL):
    def to_sql[ref_origin: ImmOrigin, //](ref[ref_origin] self) raises ToSQLError -> ToSQLOutput[ref_origin]:
        """Convert a SIMD scalar to a SQL parameter.

        Floating point dtypes, including `bfloat16` and the 8-bit formats, are widened
        losslessly to `Float64` and bound as REAL. `float4_e2m1fn`, `float6_e2m3fn`,
        `float6_e3m2fn` and `float8_e3m4` are rejected at compile time because Mojo
        can't convert them to `Float64` on CPU yet. Note that SQLite stores a NaN
        REAL as NULL. Other integral dtypes and `bool` are bound as INTEGER, which SQLite
        stores as a signed 64-bit value. `Int128` and `UInt128` are always bound as a
        16-byte BLOB that sorts in numeric order, in rusqlite's `i128_blob` format (see
        `slight.types.int128`).

        Returns:
            A ValueRef containing the SQLite-compatible value, or an owned BLOB for
            `Int128` and `UInt128`.

        Raises:
            ToSQLError: If an `Int256`, `UInt256`, or unsigned 64-bit integer does not
                fit in an Int64.
        """
        comptime assert Self.length == 1, "Only SIMD vectors of size 1 can be converted to SQL parameters"

        var v = self._refine[self.dtype, 1]()
        comptime match Self.dtype:
            case .float16 | .bfloat16 | .float32 | .float64 | .float8_e4m3fn | .float8_e4m3fnuz | .float8_e5m2 | .float8_e5m2fnuz | .float8_e8m0fnu:
                return ValueRef[ref_origin].real(Float64(v))
            case .float4_e2m1fn | .float6_e2m3fn | .float6_e3m2fn | .float8_e3m4:
                # The compiler can't lower these to f64 (or f32) on CPU yet: "conversion from 'f8e3m4' to 'f64' is
                # not implemented". Fail here with a clear message instead of an LLVM lowering error.
                comptime assert False, String(
                    "SIMD dtype ",
                    Self.dtype,
                    " can't be converted to SQL: Mojo can't convert it to Float64 on CPU yet.",
                )
            case .bool | .int8 | .int16 | .int32 | .int64 | .int | .uint8 | .uint16 | .uint32:
                return ValueRef[ref_origin].integer(Int64(v))
            case .int128:
                return Value.blob(to_be_bytes(v.cast[DType.uint128]() ^ INT128_SIGN_BIT))
            case .uint128:
                return Value.blob(to_be_bytes(v.cast[DType.uint128]()))
            case .uint | .uint64 | .uint256:
                # `uint` is 64-bit on 64-bit targets. A value above Int64.max would wrap negative.
                comptime if size_of[Self]() >= size_of[Int64]():
                    if v > Scalar[Self.dtype](Int64.max):
                        raise ToSQLError.out_of_range()
                return ValueRef[ref_origin].integer(Int64(v))
            case .int256:
                # `Int64(v)` would silently truncate values outside the Int64 range.
                if v > Scalar[Self.dtype](Int64.max) or v < Scalar[Self.dtype](Int64.min):
                    raise ToSQLError.out_of_range()
                return ValueRef[ref_origin].integer(Int64(v))
            case _:
                comptime assert False, String("Unsupported SIMD dtype for ToSQL: ", Self.dtype)


__extension String(ToSQL):
    def to_sql[ref_origin: ImmOrigin, //](ref[ref_origin] self) -> ToSQLOutput[ref_origin]:
        """Convert a String to a SQL parameter.

        Returns:
            A ValueRef containing the SQLite-compatible value.
        """
        var s = StringSpan(self)
        # TODO: Rebinding origin is probably unsafe here.
        return ValueRef[ref_origin].text(rebind[StringSpan[ref_origin]](s))


__extension NoneType(ToSQL):
    def to_sql[ref_origin: ImmOrigin, //](ref[ref_origin] self) -> ToSQLOutput[ref_origin]:
        """Convert None to a SQL NULL parameter.

        Returns:
            A ValueRef containing the SQLite-compatible value.
        """
        return ValueRef[ref_origin].null()


__extension List(ToSQL):
    def to_sql[ref_origin: ImmOrigin, //](ref[ref_origin] self) -> ToSQLOutput[ref_origin]:
        """Convert Bytes to a SQL Blob parameter.

        Returns:
            A ValueRef containing the SQLite-compatible value.
        """
        comptime assert Self.T == Byte, String(
            t"List can only be used with Byte type for `ToSQL`. {reflect[Self.T].name()} is not Byte."
        )
        var bytes = Span(rebind[List[Byte]](self))
        # TODO: Rebinding origin is probably unsafe here.
        return ValueRef[ref_origin].blob(rebind[Span[Byte, ref_origin]](bytes))


__extension Span(ToSQL):
    def to_sql[ref_origin: ImmOrigin, //](ref[ref_origin] self) -> ToSQLOutput[ref_origin]:
        """Convert Bytes to a SQL Blob parameter.

        Returns:
            A ValueRef containing the SQLite-compatible value.
        """
        comptime assert Self.T == Byte, String(
            t"Span can only be used with Byte type for `ToSQL`. {reflect[Self.T].name()} is not Byte."
        )
        # TODO: Rebinding origin is probably unsafe here.
        var bytes = rebind[Span[Byte, ref_origin]](self)
        return ValueRef[ref_origin].blob(Span(unsafe_ptr=bytes.unsafe_ptr(), length=len(bytes)))
