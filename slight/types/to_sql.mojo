"""ToSQL trait and implementations for converting Mojo types to SQLite values.

This module provides the ToSQL trait which allows converting Mojo types
into SQLite-compatible values for binding to prepared statements.
"""
import emberjson
from slight.types.int128 import INT128_SIGN_BIT, to_be_bytes
from slight.types.pointer import PointerRef
from slight.types.value import Value
from slight.types.value_ref import ValueRef
from std.collections import Counter, Deque, LinkedList, Set
from std.memory import ArcPointer, OwnedPointer
from std.sys import size_of
from std.utils import Variant

from slight.types import value


union ToSQLError(Copyable, Writable):
    """Error available for the implementors of the `ToSql` trait."""

    case out_of_range()
    """Error when an integral value does not fit in a SQLite INTEGER (Int64)."""
    case error(Error)
    """The underlying error explaining why the value could not be converted."""


union ToSQLOutput[ref_origin: ImmOrigin](Movable):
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
        guard case .some(inner) = self else:
            return ValueRef[ref_origin].null()

        # Delegate to the wrapped value. A borrowed result is re-origined onto
        # `self` (the payload lives inside it), while an owned inner value
        # passes straight through instead of being dropped.
        match inner.to_sql():
            case .owned(value):
                return value.copy()
            case .borrowed(value_ref):
                return value_ref.unsafe_origin_cast[ref_origin]()
            case .pointer(pointer_ref):
                return pointer_ref.unsafe_origin_cast[ref_origin]()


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


__extension IntLiteral(ToSQL):
    def to_sql[ref_origin: ImmOrigin, //](ref[ref_origin] self) -> ToSQLOutput[ref_origin]:
        """Convert a IntLiteral to a SQL parameter.

        Returns:
            A ValueRef containing the SQLite-compatible value.
        """
        return Value.integer(Int64(self))


__extension FloatLiteral(ToSQL):
    def to_sql[ref_origin: ImmOrigin, //](ref[ref_origin] self) -> ToSQLOutput[ref_origin]:
        """Convert a IntLiteral to a SQL parameter.

        Returns:
            A ValueRef containing the SQLite-compatible value.
        """
        return Value.real(Float64(self))


__extension String(ToSQL):
    def to_sql[ref_origin: ImmOrigin, //](ref[ref_origin] self) -> ToSQLOutput[ref_origin]:
        """Convert a String to a SQL parameter.

        Returns:
            A ValueRef containing the SQLite-compatible value.
        """
        var s = StringSpan(self)
        # TODO: Rebinding origin is probably unsafe here.
        return ValueRef[ref_origin].text(rebind[StringSpan[ref_origin]](s))


__extension StringSpan(ToSQL):
    def to_sql[ref_origin: ImmOrigin, //](ref[ref_origin] self) -> ToSQLOutput[ref_origin]:
        """Convert a String to a SQL parameter.

        Returns:
            A ValueRef containing the SQLite-compatible value.
        """
        # TODO: Rebinding origin is probably unsafe here.
        return ValueRef[ref_origin].text(rebind[StringSpan[ref_origin]](self))


__extension NoneType(ToSQL):
    def to_sql[ref_origin: ImmOrigin, //](ref[ref_origin] self) -> ToSQLOutput[ref_origin]:
        """Convert None to a SQL NULL parameter.

        Returns:
            A ValueRef containing the SQLite-compatible value.
        """
        return ValueRef[ref_origin].null()


#######################
##### Collections #####
#######################
__extension List(ToSQL):
    def to_sql[ref_origin: ImmOrigin, //](ref[ref_origin] self) raises ToSQLError -> ToSQLOutput[ref_origin]:
        """Convert Bytes to a SQL Blob parameter.

        Returns:
            A ValueRef containing the SQLite-compatible value.

        Raises:
            ToSQLError: If conversion to list of sqlite3 values failed.
        """
        comptime if Self.T == Byte:
            # TODO: Rebinding origin is probably unsafe here.
            var bytes = rebind[Span[Byte, ref_origin]](Span(self))
            return ValueRef.blob(bytes)
        elif conforms_to(Self.T, ToSQL):
            ...
        else:
            var vals: String
            try:
                vals = emberjson.to_json(self)
            except e:
                raise ToSQLError.error(Error(e))

            match vals.to_sql():
                case .owned(value):
                    return value.copy()
                case .borrowed(value_ref):
                    return value_ref.unsafe_origin_cast[ref_origin]()
                case .pointer(pointer_ref):
                    return pointer_ref.unsafe_origin_cast[ref_origin]()


__extension Span(ToSQL):
    def to_sql[ref_origin: ImmOrigin, //](ref[ref_origin] self) raises ToSQLError -> ToSQLOutput[ref_origin]:
        """Convert Bytes to a SQL Blob parameter.

        Returns:
            A ValueRef containing the SQLite-compatible value.

        Raises:
            ToSQLError: If conversion to list of sqlite3 values failed.
        """
        comptime if Self.T == Byte:
            # TODO: Rebinding origin is probably unsafe here.
            var bytes = rebind[Span[Byte, ref_origin]](self)
            return ValueRef.blob(bytes)
        elif conforms_to(Self.T, ToSQL):
            ...
        else:
            var vals: String
            try:
                vals = emberjson.to_json(self)
            except e:
                raise ToSQLError.error(Error(e))

            match vals.to_sql():
                case .owned(value):
                    return value.copy()
                case .borrowed(value_ref):
                    return value_ref.unsafe_origin_cast[ref_origin]()
                case .pointer(pointer_ref):
                    return pointer_ref.unsafe_origin_cast[ref_origin]()


__extension Array(ToSQL):
    def to_sql[ref_origin: ImmOrigin, //](ref[ref_origin] self) raises ToSQLError -> ToSQLOutput[ref_origin]:
        comptime if Self.T == Byte:
            # TODO: Rebinding origin is probably unsafe here.
            var bytes = Span(rebind[Array[Byte, Self.length]](self))
            return ValueRef.blob(bytes)
        elif conforms_to(Self.T, ToSQL):
            ...
        else:
            comptime assert conforms_to(Self.T, ToSQL), String(
                t"The collection type of `List` must conform to `ToSQL`. {reflect[Self.T].name()} does not."
            )

            var vals: String
            try:
                vals = emberjson.to_json(self)
            except e:
                raise ToSQLError.error(Error(e))

            match vals.to_sql():
                case .owned(value):
                    return value.copy()
                case .borrowed(value_ref):
                    return value_ref.unsafe_origin_cast[ref_origin]()
                case .pointer(pointer_ref):
                    return pointer_ref.unsafe_origin_cast[ref_origin]()


__extension Deque(ToSQL):
    def to_sql[ref_origin: ImmOrigin, //](ref[ref_origin] self) raises ToSQLError -> ToSQLOutput[ref_origin]:
        comptime if conforms_to(Self.ElementType, ToSQL):
            ...
        else:
            var vals: String
            try:
                vals = emberjson.to_json(self)
            except e:
                raise ToSQLError.error(Error(e))

            match vals.to_sql():
                case .owned(value):
                    return value.copy()
                case .borrowed(value_ref):
                    return value_ref.unsafe_origin_cast[ref_origin]()
                case .pointer(pointer_ref):
                    return pointer_ref.unsafe_origin_cast[ref_origin]()


__extension LinkedList(ToSQL):
    def to_sql[ref_origin: ImmOrigin, //](ref[ref_origin] self) raises ToSQLError -> ToSQLOutput[ref_origin]:
        comptime if conforms_to(Self.ElementType, ToSQL):
            ...
        else:
            var vals: String
            try:
                vals = emberjson.to_json(self)
            except e:
                raise ToSQLError.error(Error(e))

            match vals.to_sql():
                case .owned(value):
                    return value.copy()
                case .borrowed(value_ref):
                    return value_ref.unsafe_origin_cast[ref_origin]()
                case .pointer(pointer_ref):
                    return pointer_ref.unsafe_origin_cast[ref_origin]()


__extension Set(ToSQL):
    def to_sql[ref_origin: ImmOrigin, //](ref[ref_origin] self) raises ToSQLError -> ToSQLOutput[ref_origin]:
        comptime if conforms_to(Self.T, ToSQL):
            ...
        else:
            var vals: String
            try:
                vals = emberjson.to_json(self)
            except e:
                raise ToSQLError.error(Error(e))

            match vals.to_sql():
                case .owned(value):
                    return value.copy()
                case .borrowed(value_ref):
                    return value_ref.unsafe_origin_cast[ref_origin]()
                case .pointer(pointer_ref):
                    return pointer_ref.unsafe_origin_cast[ref_origin]()


__extension Tuple(ToSQL):
    def to_sql[ref_origin: ImmOrigin, //](ref[ref_origin] self) raises ToSQLError -> ToSQLOutput[ref_origin]:
        comptime for i in range(Self.Ts.length):
            comptime AT = Self.Ts[i]
            comptime assert conforms_to(AT, ToSQL), String(
                t"The collection types of `Tuple` must conform to `ToSQL`. {reflect[AT].name()} does not."
            )

        var vals: String
        try:
            vals = emberjson.to_json(self)
        except e:
            raise ToSQLError.error(Error(e))

        match vals.to_sql():
            case .owned(value):
                return value.copy()
            case .borrowed(value_ref):
                return value_ref.unsafe_origin_cast[ref_origin]()
            case .pointer(pointer_ref):
                return pointer_ref.unsafe_origin_cast[ref_origin]()


__extension Variant(ToSQL):
    def to_sql[ref_origin: ImmOrigin, //](ref[ref_origin] self) raises ToSQLError -> ToSQLOutput[ref_origin]:
        comptime for i in range(Self.Ts.length):
            comptime AT = Self.Ts[i]
            if self.isa[AT]():
                comptime assert conforms_to(AT, ToSQL), String(
                    "Variant can only be used with types that implement `ToSQL`. ",
                    reflect[AT].name(),
                    " does not implement `ToSQL`.",
                )
                match self[AT].to_sql():
                    case .owned(value):
                        return value.copy()
                    case .borrowed(value_ref):
                        return value_ref.unsafe_origin_cast[ref_origin]()
                    case .pointer(pointer_ref):
                        return pointer_ref.unsafe_origin_cast[ref_origin]()

        comptime assert False, t"Variant, {reflect[Self].name()}, somehow had no types."


__extension Codepoint(ToSQL):
    def to_sql[ref_origin: ImmOrigin, //](ref[ref_origin] self) raises ToSQLError -> ToSQLOutput[ref_origin]:
        return Value.integer(Int64(self.to_u32()))


####################
##### Mappings #####
####################
__extension Dict(ToSQL):
    def to_sql[ref_origin: ImmOrigin, //](ref[ref_origin] self) raises ToSQLError -> ToSQLOutput[ref_origin]:
        comptime assert conforms_to(Self.K, ToSQL), String(
            t"The key type of `Dict` must conform to `ToSQL`. {reflect[Self.K].name()} does not."
        )
        comptime assert conforms_to(Self.V, ToSQL), String(
            t"The value type of `Dict` must conform to `ToSQL`. {reflect[Self.V].name()} does not."
        )

        var vals: String
        try:
            vals = emberjson.to_json(self)
        except e:
            raise ToSQLError.error(Error(e))

        match vals.to_sql():
            case .owned(value):
                return value.copy()
            case .borrowed(value_ref):
                return value_ref.unsafe_origin_cast[ref_origin]()
            case .pointer(pointer_ref):
                return pointer_ref.unsafe_origin_cast[ref_origin]()


__extension Counter(ToSQL):
    def to_sql[ref_origin: ImmOrigin, //](ref[ref_origin] self) raises ToSQLError -> ToSQLOutput[ref_origin]:
        comptime assert conforms_to(Self.V, ToSQL), String(
            t"The value type of `Counter` must conform to `ToSQL`. {reflect[Self.V].name()} does not."
        )

        var vals: String
        try:
            vals = emberjson.to_json(self)
        except e:
            raise ToSQLError.error(Error(e))

        match vals.to_sql():
            case .owned(value):
                return value.copy()
            case .borrowed(value_ref):
                return value_ref.unsafe_origin_cast[ref_origin]()
            case .pointer(pointer_ref):
                return pointer_ref.unsafe_origin_cast[ref_origin]()


####################
##### Pointers #####
####################
__extension Pointer(ToSQL):
    def to_sql[ref_origin: ImmOrigin, //](ref[ref_origin] self) raises ToSQLError -> ToSQLOutput[ref_origin]:
        comptime assert conforms_to(Self.T, ToSQL), String(
            t"The internal type of `Pointer` must conform to `ToSQL`. {reflect[Self.T].name()} does not."
        )

        var vals: String
        try:
            vals = emberjson.to_json(self)
        except e:
            raise ToSQLError.error(Error(e))

        match vals.to_sql():
            case .owned(value):
                return value.copy()
            case .borrowed(value_ref):
                return value_ref.unsafe_origin_cast[ref_origin]()
            case .pointer(pointer_ref):
                return pointer_ref.unsafe_origin_cast[ref_origin]()


__extension OwnedPointer(ToSQL):
    def to_sql[ref_origin: ImmOrigin, //](ref[ref_origin] self) raises ToSQLError -> ToSQLOutput[ref_origin]:
        comptime assert conforms_to(Self.T, ToSQL), String(
            t"The internal type of `OwnedPointer` must conform to `ToSQL`. {reflect[Self.T].name()} does not."
        )

        var vals: String
        try:
            vals = emberjson.to_json(self)
        except e:
            raise ToSQLError.error(Error(e))

        match vals.to_sql():
            case .owned(value):
                return value.copy()
            case .borrowed(value_ref):
                return value_ref.unsafe_origin_cast[ref_origin]()
            case .pointer(pointer_ref):
                return pointer_ref.unsafe_origin_cast[ref_origin]()


__extension ArcPointer(ToSQL):
    def to_sql[ref_origin: ImmOrigin, //](ref[ref_origin] self) raises ToSQLError -> ToSQLOutput[ref_origin]:
        comptime assert conforms_to(Self.T, ToSQL), String(
            t"The internal type of `ArcPointer` must conform to `ToSQL`. {reflect[Self.T].name()} does not."
        )

        var vals: String
        try:
            vals = emberjson.to_json(self)
        except e:
            raise ToSQLError.error(Error(e))

        match vals.to_sql():
            case .owned(value):
                return value.copy()
            case .borrowed(value_ref):
                return value_ref.unsafe_origin_cast[ref_origin]()
            case .pointer(pointer_ref):
                return pointer_ref.unsafe_origin_cast[ref_origin]()
