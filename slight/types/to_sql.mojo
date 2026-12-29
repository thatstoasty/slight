"""ToSQL trait and implementations for converting Mojo types to SQLite values.

This module provides the ToSQL trait which allows converting Mojo types
into SQLite-compatible values for binding to prepared statements.
"""
from emberjson.utils import write_escaped_string
from slight.types.int128 import INT128_SIGN_BIT, to_be_bytes
from slight.types.pointer import PointerRef
from slight.types.value import Value
from slight.types.value_ref import ValueRef
from std.builtin._stubs import __MLIRType
from std.collections import Counter, Deque, LinkedList, Set
from std.math import isinf, isnan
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
__extension Optional(ToSQL, _MaybeJSONText):
    def _holds_json_text(self) -> Bool:
        """Returns whether the wrapped value renders JSON.

        Returns:
            True if there is a value and its text is JSON.
        """
        guard case .some(inner) = self else:
            return False
        return _is_json_text(inner)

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
__extension SIMD(ToSQL, _MaybeJSONText):
    def _holds_json_text(self) -> Bool:
        """Returns whether this is a vector bound as a JSON array, rather than a scalar or a BLOB.

        Returns:
            True if the text is JSON.
        """
        return Self.length > 1 and Self.dtype != DType.uint8

    def to_sql[ref_origin: ImmOrigin, //](ref[ref_origin] self) raises ToSQLError -> ToSQLOutput[ref_origin]:
        """Convert a SIMD scalar or vector to a SQL parameter.

        A vector is one value, like an `Array` of the same elements: `uint8` lanes are bound
        as a BLOB, and any other dtype as a JSON array in TEXT. Vectors of `Int128` and
        `UInt128` are rejected at compile time, because JSON can't hold their BLOBs. The rest
        of this describes scalars, and the lanes of a JSON array.

        Floating point dtypes, including `bfloat16` and the 8-bit formats, are widened
        losslessly to `Float64` and bound as REAL. `float4_e2m1fn`, `float6_e2m3fn`,
        `float6_e3m2fn` and `float8_e3m4` are rejected at compile time because Mojo
        can't convert them to `Float64` on CPU yet. Note that SQLite stores a NaN
        REAL as NULL. Other integral dtypes and `bool` are bound as INTEGER, which SQLite
        stores as a signed 64-bit value. `Int128` and `UInt128` are always bound as a
        16-byte BLOB that sorts in numeric order, in rusqlite's `i128_blob` format (see
        `slight.types.int128`).

        Returns:
            A ValueRef containing the SQLite-compatible value, or an owned value for vectors,
            `Int128` and `UInt128`.

        Raises:
            ToSQLError: If an `Int256`, `UInt256`, or unsigned 64-bit integer does not
                fit in an Int64.
        """
        comptime if Self.length > 1:
            comptime if Self.dtype == DType.uint8:
                var bytes = List[Byte](capacity=Self.length)
                for i in range(Self.length):
                    bytes.append(Byte(self[i]))
                return Value.blob(bytes^)
            else:
                comptime assert (
                    Self.dtype != DType.int128 and Self.dtype != DType.uint128
                ), "A SIMD vector of 128-bit integers can't be converted to SQL: they are BLOBs, which JSON can't hold."
                var json = _JSONWriter()
                for i in range(Self.length):
                    json.write_json_item(self[i])
                return Value.text(json^.finish())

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


# A bare `None` in a tuple or array literal, as in `(None, 1)`, keeps the literal's own type instead of becoming a
# `NoneType`. The standard library only exposes that type through this private wrapper of raw MLIR types.
__extension __MLIRType(ToSQL):
    def to_sql[ref_origin: ImmOrigin, //](ref[ref_origin] self) -> ToSQLOutput[ref_origin]:
        """Convert a bare `None` to a SQL NULL parameter. Other raw MLIR types are rejected at compile time.

        Returns:
            A ValueRef containing the SQLite-compatible value.
        """
        comptime assert Self == type_of(None), "`None` is the only raw MLIR type that can be converted to SQL."
        return ValueRef[ref_origin].null()


trait _JSONText:
    """Marks collections whose `to_sql` renders TEXT that is already JSON.

    Nested in another collection, that text is embedded as-is instead of being quoted
    again as a JSON string.
    """

    ...


trait _MaybeJSONText:
    """Implemented by `Optional`, `Variant` and pointers, whose TEXT is JSON only if the value they hold renders JSON.
    """

    def _holds_json_text(self) -> Bool:
        """Returns whether TEXT from this value's `to_sql` is already JSON.

        Returns:
            True if the text is JSON.
        """
        ...


def _is_json_text[T: AnyType, //](value: T) -> Bool:
    """Returns whether TEXT from `value.to_sql()` is already JSON.

    Parameters:
        T: The value's type.

    Args:
        value: The value.

    Returns:
        True if the text is JSON, False if it is an ordinary string.
    """
    comptime if conforms_to(T, _JSONText):
        return True
    elif conforms_to(T, _MaybeJSONText):
        return value._holds_json_text()
    else:
        return False


def _pointee_to_sql[T: AnyType, //, ref_origin: ImmOrigin](pointee: T) raises ToSQLError -> ToSQLOutput[ref_origin]:
    """Converts the value a pointer points to, borrowing from the pointer.

    Parameters:
        T: The pointee's type.
        ref_origin: The origin of the pointer, which must keep `pointee` alive.

    Args:
        pointee: The value pointed to.

    Returns:
        The pointee's own output.

    Raises:
        ToSQLError: If the pointee can't be converted.
    """
    comptime assert conforms_to(T, ToSQL), String(
        t"The type a pointer points to must conform to `ToSQL`. {reflect[T].name()} does not."
    )
    match pointee.to_sql():
        case .owned(value):
            return value.copy()
        case .borrowed(value_ref):
            return value_ref.unsafe_origin_cast[ref_origin]()
        case .pointer(pointer_ref):
            return pointer_ref.unsafe_origin_cast[ref_origin]()


struct _JSONWriter(Equatable, Writable):
    var buffer: String

    var is_object: Bool

    def __init__(out self, *, is_object: Bool = False):
        self.buffer = "{" if is_object else "["
        self.is_object = is_object

    def finish(deinit self) -> String:
        self.buffer.write("}" if self.is_object else "]")
        return self.buffer^

    def write_items_to_value[
        T: AnyType, origin: ImmOrigin, address_space: AddressSpace, //
    ](deinit self, items: Span[T, origin, address_space=address_space]) raises ToSQLError -> Value where (
        address_space == .generic
    ):
        """Appends `items` to the JSON array being built in `json`, as the SQLite value `to_sql` gives.

        NaN is written as `null`, since SQLite stores it as NULL, and infinities as `9e999`,
        as SQLite's own JSON functions do.

        Parameters:
            T: The item's type.

        Args:
            items: The items to append.

        Returns:
            The json string as an owned sqlite Value enum.

        Raises:
            ToSQLError: If the item can't be converted, or converts to a BLOB or a pointer,
                which JSON can't hold.
        """
        for item in items:
            self.write_json_item(item)
        return Value.text(self^.finish())

    def write_json_item[T: AnyType, //](mut self, item: T) raises ToSQLError:
        """Appends `item` to the JSON array being built in `json`, as the SQLite value `to_sql` gives.

        NaN is written as `null`, since SQLite stores it as NULL, and infinities as `9e999`,
        as SQLite's own JSON functions do.

        Parameters:
            T: The item's type.

        Args:
            item: The item to append.

        Raises:
            ToSQLError: If the item can't be converted, or converts to a BLOB or a pointer,
                which JSON can't hold.
        """
        if self.buffer.byte_length() > 1:
            self.buffer.write(",")
        self.write_json_value(item)

    def write_json_value[T: AnyType, //](mut self, item: T) raises ToSQLError:
        """Appends `item` as the SQLite value `to_sql` gives, with no separator before it.

        Parameters:
            T: The item's type.

        Args:
            item: The item to append.

        Raises:
            ToSQLError: If the item can't be converted, or converts to a BLOB or a pointer,
                which JSON can't hold.
        """
        comptime assert conforms_to(T, ToSQL), String(t"{reflect[T].name()} does not implement `ToSQL`.")

        match item.to_sql():
            case .owned(value):
                match value:
                    case .null():
                        self.buffer.write("null")
                    case .integer(v):
                        self.buffer.write(v)
                    case .real(v):
                        self.write_json_real(v)
                    case .text(v):
                        self.write_json_text(StringSpan(v), is_json=_is_json_text(item))
                    case .blob(_):
                        raise ToSQLError.error(Error("JSON cannot hold BLOB values"))
            case .borrowed(value_ref):
                match value_ref:
                    case .null():
                        self.buffer.write("null")
                    case .integer(v):
                        self.buffer.write(v)
                    case .real(v):
                        self.write_json_real(v)
                    case .text(v):
                        self.write_json_text(v, is_json=_is_json_text(item))
                    case .blob(_):
                        raise ToSQLError.error(Error("JSON cannot hold BLOB values"))
            case .pointer(_):
                raise ToSQLError.error(Error("JSON cannot hold pointer values"))

    def write_json_entry[K: AnyType, V: AnyType, //](mut self, key: K, value: V) raises ToSQLError:
        """Appends a key and its value to the JSON object being built.

        JSON keys must be strings, so a key that isn't TEXT is written as its JSON in quotes,
        as emberjson does: the key 1 becomes `"1"`.

        Parameters:
            K: The key's type.
            V: The value's type.

        Args:
            key: The key.
            value: The value.

        Raises:
            ToSQLError: If the key or value can't be converted, or converts to a BLOB or a
                pointer, which JSON can't hold.
        """
        if self.buffer.byte_length() > 1:
            self.buffer.write(",")

        var rendered = Self()
        rendered.buffer = String()
        rendered.write_json_value(key)
        if rendered.buffer.startswith('"'):
            self.buffer.write(rendered.buffer)
        else:
            write_escaped_string(rendered.buffer, self.buffer)
        self.buffer.write(":")
        self.write_json_value(value)

    def write_json_real(mut self, value: Float64):
        """Appends a REAL to `json`. JSON has no literal for NaN or the infinities.

        Args:
            value: The value to write.
        """
        if isnan(value):
            self.buffer.write("null")
        elif isinf(value):
            self.buffer.write("9e999" if value > 0 else "-9e999")
        else:
            self.buffer.write(value)

    def write_json_text(mut self, text: StringSpan, *, is_json: Bool):
        """Appends TEXT to `json`: as-is if it is already JSON, else quoted and escaped.

        Args:
            text: The text to write.
            is_json: Whether `text` is already JSON.
        """
        if is_json:
            self.buffer.write(text)
        else:
            write_escaped_string(text, self.buffer)


#######################
##### Collections #####
#######################
__extension List(ToSQL, _JSONText):
    def to_sql[ref_origin: ImmOrigin, //](ref[ref_origin] self) raises ToSQLError -> ToSQLOutput[ref_origin]:
        """Convert Bytes to a SQL Blob parameter, and any other element type to a JSON array as TEXT.

        Elements must implement `ToSQL`. Each is written as the SQLite value it converts to, so
        a `Bool` becomes 0 or 1.

        Returns:
            A borrowed BLOB for Bytes, otherwise an owned TEXT value.

        Raises:
            ToSQLError: If conversion to list of sqlite3 values failed.
        """
        comptime if Self.T == Byte:
            # TODO: Rebinding origin is probably unsafe here.
            var bytes = rebind[Span[Byte, ref_origin]](Span(self))
            return ValueRef.blob(bytes)
        else:
            comptime assert conforms_to(Self.T, ToSQL), String(
                t"The element type of `List` must conform to `ToSQL`. {reflect[Self.T].name()} does not."
            )
            var json = _JSONWriter()
            return json^.write_items_to_value(self)


__extension Span(ToSQL, _JSONText):
    def to_sql[ref_origin: ImmOrigin, //](ref[ref_origin] self) raises ToSQLError -> ToSQLOutput[ref_origin]:
        """Convert Bytes to a SQL Blob parameter, and any other element type to a JSON array as TEXT.

        Elements must implement `ToSQL`. Each is written as the SQLite value it converts to, so
        a `Bool` becomes 0 or 1.

        Returns:
            A borrowed BLOB for Bytes, otherwise an owned TEXT value.

        Raises:
            ToSQLError: If conversion to list of sqlite3 values failed.
        """
        comptime if Self.T == Byte:
            # TODO: Rebinding origin is probably unsafe here.
            var bytes = rebind[Span[Byte, ref_origin]](self)
            return ValueRef.blob(bytes)
        else:
            comptime assert conforms_to(Self.T, ToSQL), String(
                t"The element type of `Span` must conform to `ToSQL`. {reflect[Self.T].name()} does not."
            )
            comptime assert Self.address_space == .generic, "Only spans in the generic address space can be bound."
            var json = _JSONWriter()
            return json^.write_items_to_value(self)


__extension Array(ToSQL, _JSONText):
    def to_sql[ref_origin: ImmOrigin, //](ref[ref_origin] self) raises ToSQLError -> ToSQLOutput[ref_origin]:
        comptime if Self.T == Byte:
            # TODO: Rebinding origin is probably unsafe here.
            var bytes = Span(rebind[Array[Byte, Self.length]](self))
            return ValueRef.blob(bytes)
        else:
            comptime assert conforms_to(Self.T, ToSQL), String(
                t"The element type of `Array` must conform to `ToSQL`. {reflect[Self.T].name()} does not."
            )
            var json = _JSONWriter()
            return json^.write_items_to_value(self)


__extension Deque(ToSQL, _JSONText):
    def to_sql[ref_origin: ImmOrigin, //](ref[ref_origin] self) raises ToSQLError -> ToSQLOutput[ref_origin]:
        comptime assert conforms_to(Self.ElementType, ToSQL), String(
            t"The element type of `Deque` must conform to `ToSQL`. {reflect[Self.ElementType].name()} does not."
        )

        var json = _JSONWriter()
        for item in self:
            json.write_json_item(item)
        return Value.text(json^.finish())


__extension LinkedList(ToSQL, _JSONText):
    def to_sql[ref_origin: ImmOrigin, //](ref[ref_origin] self) raises ToSQLError -> ToSQLOutput[ref_origin]:
        comptime assert conforms_to(Self.ElementType, ToSQL), String(
            t"The element type of `LinkedList` must conform to `ToSQL`. {reflect[Self.ElementType].name()} does not."
        )

        var json = _JSONWriter()
        for item in self:
            json.write_json_item(item)
        return Value.text(json^.finish())


__extension Set(ToSQL, _JSONText):
    def to_sql[ref_origin: ImmOrigin, //](ref[ref_origin] self) raises ToSQLError -> ToSQLOutput[ref_origin]:
        comptime assert conforms_to(Self.T, ToSQL), String(
            t"The element type of `Set` must conform to `ToSQL`. {reflect[Self.T].name()} does not."
        )

        var json = _JSONWriter()
        for item in self:
            json.write_json_item(item)
        return Value.text(json^.finish())


__extension Tuple(ToSQL, _JSONText):
    def to_sql[ref_origin: ImmOrigin, //](ref[ref_origin] self) raises ToSQLError -> ToSQLOutput[ref_origin]:
        """Convert a Tuple to a JSON array as TEXT.

        Elements must implement `ToSQL`. Each is written as the SQLite value it converts to.

        Returns:
            An owned TEXT value.

        Raises:
            ToSQLError: If an element can't be converted, or can't be represented in JSON.
        """
        comptime for i in range(Self.Ts.length):
            comptime AT = Self.Ts[i]
            comptime assert conforms_to(AT, ToSQL), String(
                t"The element types of `Tuple` must conform to `ToSQL`. {reflect[AT].name()} does not."
            )

        var json = _JSONWriter()
        comptime for i in range(Self.Ts.length):
            json.write_json_item(self[i])
        return Value.text(json^.finish())


__extension Variant(ToSQL, _MaybeJSONText):
    def _holds_json_text(self) -> Bool:
        """Returns whether the text is JSON, which depends on the active value.

        Returns:
            True if the text is JSON.
        """
        comptime for i in range(Self.Ts.length):
            comptime AT = Self.Ts[i]
            if self.isa[AT]():
                return _is_json_text(self[AT])
        return False

    def to_sql[ref_origin: ImmOrigin, //](ref[ref_origin] self) raises ToSQLError -> ToSQLOutput[ref_origin]:
        """Convert the active value of a Variant to a SQL parameter.

        Every type must implement `ToSQL`. The active value is bound as itself, so a
        `Variant[Int, String]` binds as an INTEGER or TEXT.

        Returns:
            The active value's output.

        Raises:
            ToSQLError: If the value can't be converted.
        """
        comptime for i in range(Self.Ts.length):
            comptime AT = Self.Ts[i]
            comptime assert conforms_to(AT, ToSQL), String(
                t"The types of `Variant` must conform to `ToSQL`. {reflect[AT].name()} does not."
            )
            if self.isa[AT]():
                match self[AT].to_sql():
                    case .owned(value):
                        return value.copy()
                    case .borrowed(value_ref):
                        return value_ref.unsafe_origin_cast[ref_origin]()
                    case .pointer(pointer_ref):
                        return pointer_ref.unsafe_origin_cast[ref_origin]()

        raise ToSQLError.error("unreachable: a Variant always holds one of its types")


__extension Codepoint(ToSQL):
    def to_sql[ref_origin: ImmOrigin, //](ref[ref_origin] self) raises ToSQLError -> ToSQLOutput[ref_origin]:
        return Value.integer(Int64(self.to_u32()))


####################
##### Mappings #####
####################
__extension Dict(ToSQL, _JSONText):
    def to_sql[ref_origin: ImmOrigin, //](ref[ref_origin] self) raises ToSQLError -> ToSQLOutput[ref_origin]:
        """Convert a Dict to a JSON object as TEXT.

        Keys and values must implement `ToSQL`. Each is written as the SQLite value it converts to.

        Returns:
            An owned TEXT value.

        Raises:
            ToSQLError: If a key or value can't be converted, or can't be represented in JSON.
        """
        comptime assert conforms_to(Self.K, ToSQL), String(
            t"The key type of `Dict` must conform to `ToSQL`. {reflect[Self.K].name()} does not."
        )
        comptime assert conforms_to(Self.V, ToSQL), String(
            t"The value type of `Dict` must conform to `ToSQL`. {reflect[Self.V].name()} does not."
        )

        var json = _JSONWriter(is_object=True)
        for entry in self.items():
            json.write_json_entry(entry.key, entry.value)
        return Value.text(json^.finish())


__extension Counter(ToSQL, _JSONText):
    def to_sql[ref_origin: ImmOrigin, //](ref[ref_origin] self) raises ToSQLError -> ToSQLOutput[ref_origin]:
        """Convert a Counter to a JSON object of counts as TEXT.

        The counted type must implement `ToSQL`. Each key is written as the SQLite value it
        converts to.

        Returns:
            An owned TEXT value.

        Raises:
            ToSQLError: If a key can't be converted, or can't be represented in JSON.
        """
        comptime assert conforms_to(Self.V, ToSQL), String(
            t"The value type of `Counter` must conform to `ToSQL`. {reflect[Self.V].name()} does not."
        )

        var json = _JSONWriter(is_object=True)
        for entry in self.items():
            json.write_json_entry(entry.key, entry.value)
        return Value.text(json^.finish())


####################
##### Pointers #####
####################
__extension Pointer(ToSQL, _MaybeJSONText):
    def _holds_json_text(self) -> Bool:
        """Returns whether the text of the value pointed to is JSON.

        Returns:
            True if the text is JSON.
        """
        comptime assert Self.address_space == .generic, "Only pointers in the generic address space can be bound."
        return _is_json_text(rebind[Pointer[Self.T, Self.origin]](self)[])

    def to_sql[ref_origin: ImmOrigin, //](ref[ref_origin] self) raises ToSQLError -> ToSQLOutput[ref_origin]:
        """Convert the value pointed to to a SQL parameter.

        That value must implement `ToSQL`. It is bound as itself, so a `Pointer` to an `Int` binds
        as an INTEGER.

        Returns:
            The pointee's output.

        Raises:
            ToSQLError: If the value can't be converted.
        """
        comptime assert Self.address_space == .generic, "Only pointers in the generic address space can be bound."
        return _pointee_to_sql[ref_origin](rebind[Pointer[Self.T, Self.origin]](self)[])


__extension OwnedPointer(ToSQL, _MaybeJSONText):
    def _holds_json_text(self) -> Bool:
        """Returns whether the text of the value pointed to is JSON.

        Returns:
            True if the text is JSON.
        """
        return _is_json_text(self[])

    def to_sql[ref_origin: ImmOrigin, //](ref[ref_origin] self) raises ToSQLError -> ToSQLOutput[ref_origin]:
        """Convert the value pointed to to a SQL parameter.

        That value must implement `ToSQL`. It is bound as itself, so an `OwnedPointer` to an `Int` binds
        as an INTEGER.

        Returns:
            The pointee's output.

        Raises:
            ToSQLError: If the value can't be converted.
        """
        return _pointee_to_sql[ref_origin](self[])


__extension ArcPointer(ToSQL, _MaybeJSONText):
    def _holds_json_text(self) -> Bool:
        """Returns whether the text of the value pointed to is JSON.

        Returns:
            True if the text is JSON.
        """
        return _is_json_text(self[])

    def to_sql[ref_origin: ImmOrigin, //](ref[ref_origin] self) raises ToSQLError -> ToSQLOutput[ref_origin]:
        """Convert the value pointed to to a SQL parameter.

        That value must implement `ToSQL`. It is bound as itself, so an `ArcPointer` to an `Int` binds
        as an INTEGER.

        Returns:
            The pointee's output.

        Raises:
            ToSQLError: If the value can't be converted.
        """
        return _pointee_to_sql[ref_origin](self[])
