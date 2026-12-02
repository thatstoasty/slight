"""ToSQL trait and implementations for converting Mojo types to SQLite values.

This module provides the ToSQL trait which allows converting Mojo types
into SQLite-compatible values for binding to prepared statements.
"""
from slight.types import value
from slight.types.value_ref import ValueRef
from slight.types.value import Value
from std.utils.variant import Variant
from std.sys import size_of


@fieldwise_init
struct ToSQLError(Copyable, Writable):
    """Error available for the implementors of the [`ToSql`](crate::types::ToSql) trait."""

    var error: Error
    """The underlying error explaining why the value could not be converted."""


struct ToSQLOutput[origin: ImmOrigin](Movable):
    """What a `ToSQL` implementation returns: either a borrow or an owned value.

    Return a `ValueRef` when the SQL representation already exists in memory —
    the bytes of a `String`, the elements of a `List[Byte]`, or a scalar — so no
    allocation is needed.

    Return a `Value` when the representation must be *computed* and therefore
    has nowhere to be borrowed from: a date formatted as ISO text, a UUID, an
    enum rendered as a string. Returning a `ValueRef` view of a local temporary
    in those cases would dangle, and the compiler rejects it.

    Parameters:
        origin: The origin of the borrowed value, when borrowing.
    """

    comptime _type = Variant[ValueRef[Self.origin], Value]
    var value: Self._type
    """The borrowed-or-owned payload."""

    @implicit
    def __init__(out self, value: ValueRef[Self.origin]):
        """Initialize from a borrowed value.

        Args:
            value: The borrowed value.
        """
        self.value = value

    @implicit
    def __init__(out self, var value: Value):
        """Initialize from an owned value.

        Args:
            value: The owned value.
        """
        self.value = value^

    def isa[T: Movable](self) -> Bool:
        """Check which arm this output holds.

        Parameters:
            T: The arm to test for.

        Returns:
            True if the output holds a `T`.
        """
        return self.value.isa[T]()

    def __getitem_param__[T: Movable](self) -> ref[origin_of(self.value)._get_owned_interior["value"]] T:
        """Access the payload as a `T`.

        Parameters:
            T: The arm to read.

        Returns:
            A reference to the payload.
        """
        return self.value[T]


trait ToSQL(Movable):
    """A trait for types that can be converted into SQLite values.

    Types implementing this trait can be used as parameters in SQL queries.
    The conversion may fail, raising an error if the type cannot be properly
    represented as a SQLite value.
    """

    # TODO: How can I enforce an immutable origin here? If I don't use ref, then
    # it complains that self might be a register_passable type.
    def to_sql(ref self) raises ToSQLError -> ToSQLOutput[origin_of(self)]:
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
    def to_sql(ref self) raises ToSQLError -> ToSQLOutput[origin_of(self)]:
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
            return ValueRef[origin_of(self)].null()

        # Delegate to the wrapped value. A borrowed result is re-origined onto
        # `self` (the payload lives inside it), while an owned inner value
        # passes straight through instead of being dropped.
        var inner = self.value().to_sql()
        if inner.isa[Value]():
            return inner[Value].copy()

        comptime inner_origin = origin_of(self.value())
        return inner[ValueRef[inner_origin]].unsafe_origin_cast[origin_of(self)]()


__extension Bool(ToSQL):
    def to_sql(ref self) -> ToSQLOutput[origin_of(self)]:
        """Convert a Bool to a SQL parameter (as INTEGER 0 or 1).

        Returns:
            A ValueRef containing the SQLite-compatible value.
        """
        return ValueRef[origin_of(self)].integer(Int64(self))


# TODO: Once where clauses supported on extension, use where to assert SIMD is scalar for conformance
__extension SIMD(ToSQL):
    def to_sql(ref self) raises ToSQLError -> ToSQLOutput[origin_of(self)]:
        """Convert a SIMD scalar to a SQL parameter.

        Floating point dtypes, including `bfloat16` and the 8-bit formats, are widened
        losslessly to `Float64` and bound as REAL. `float4_e2m1fn`, `float6_e2m3fn`,
        `float6_e3m2fn` and `float8_e3m4` are rejected at compile time because Mojo
        can't convert them to `Float64` on CPU yet. Note that SQLite stores a NaN
        REAL as NULL. Integral dtypes and `bool` are bound as INTEGER, which SQLite
        stores as a signed 64-bit value.

        Returns:
            A ValueRef containing the SQLite-compatible value.

        Raises:
            ToSQLError: If an integer wider than 64 bits, or an unsigned
                64-bit integer, does not fit in an Int64.
        """
        comptime assert Self.length == 1, "Only SIMD vectors of size 1 can be converted to SQL parameters"

        var v = self._refine[self.dtype, 1]()
        comptime match Self.dtype:
            case .float16 | .bfloat16 | .float32 | .float64 | .float8_e4m3fn | .float8_e4m3fnuz | .float8_e5m2 | .float8_e5m2fnuz | .float8_e8m0fnu:
                return ValueRef[origin_of(self)].real(Float64(v))
            case .float4_e2m1fn | .float6_e2m3fn | .float6_e3m2fn | .float8_e3m4:
                # The compiler can't lower these to f64 (or f32) on CPU yet: "conversion from 'f8e3m4' to 'f64' is
                # not implemented". Fail here with a clear message instead of an LLVM lowering error.
                comptime assert False, String(
                    "SIMD dtype ",
                    Self.dtype,
                    " can't be converted to SQL: Mojo can't convert it to Float64 on CPU yet.",
                )
            case .bool | .int8 | .int16 | .int32 | .int64 | .int | .uint8 | .uint16 | .uint32:
                return ValueRef[origin_of(self)].integer(Int64(v))
            case .uint | .uint64 | .uint128 | .uint256:
                # `uint` is 64-bit on 64-bit targets. A value above Int64.max would wrap negative.
                comptime if size_of[Self]() >= size_of[Int64]():
                    if v > Scalar[Self.dtype](Int64.max):
                        raise ToSQLError(
                            Error(t"IntegralValueOutOfRange: {v} does not fit in a SQLite INTEGER (Int64)")
                        )
                return ValueRef[origin_of(self)].integer(Int64(v))
            case .int128 | .int256:
                # `Int64(v)` would silently truncate values outside the Int64 range.
                if v > Scalar[Self.dtype](Int64.max) or v < Scalar[Self.dtype](Int64.min):
                    raise ToSQLError(Error(t"IntegralValueOutOfRange: {v} does not fit in a SQLite INTEGER (Int64)"))
                return ValueRef[origin_of(self)].integer(Int64(v))
            case _:
                comptime assert False, String("Unsupported SIMD dtype for ToSQL: ", Self.dtype)


__extension String(ToSQL):
    def to_sql(ref self) -> ToSQLOutput[origin_of(self)]:
        """Convert a String to a SQL parameter.

        Returns:
            A ValueRef containing the SQLite-compatible value.
        """
        return ValueRef[origin_of(self)].text(self)


__extension NoneType(ToSQL):
    def to_sql(ref self) -> ToSQLOutput[origin_of(self)]:
        """Convert None to a SQL NULL parameter.

        Returns:
            A ValueRef containing the SQLite-compatible value.
        """
        return ValueRef[origin_of(self)].null()


__extension List(ToSQL):
    def to_sql(ref self) -> ToSQLOutput[origin_of(self)]:
        """Convert Bytes to a SQL Blob parameter.

        Returns:
            A ValueRef containing the SQLite-compatible value.
        """
        comptime assert Self.T == Byte, String(
            t"List can only be used with Byte type for `ToSQL`. {reflect[Self.T].name()} is not Byte."
        )
        return ValueRef[origin_of(self)].blob(Span(rebind[List[Byte]](self)))


__extension Span(ToSQL):
    def to_sql(ref self) -> ToSQLOutput[origin_of(self)]:
        """Convert Bytes to a SQL Blob parameter.

        Returns:
            A ValueRef containing the SQLite-compatible value.
        """
        comptime assert Self.T == Byte, String(
            t"Span can only be used with Byte type for `ToSQL`. {reflect[Self.T].name()} is not Byte."
        )
        var bytes = rebind[Span[Byte, self.origin]](self)
        return ValueRef[origin_of(self)].blob(
            Span(
                unsafe_ptr=bytes.unsafe_ptr().unsafe_mut_cast[False]().unsafe_origin_cast[origin_of(self)](),
                length=len(bytes),
            )
        )
