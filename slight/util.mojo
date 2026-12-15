"""Helper utilities."""
from slight.sqlite3.types import ImmExternalPointer, MutExternalPointer
from slight.sqlite_buffer import SqliteMallocString
from std.ffi import CStringSpan, c_char, c_int, c_uchar
from std.memory.alloc import unsafe_alloc
from std.pathlib import Path


comptime CopyDestructible = Copyable & Deinitable
"""Trait alias for types that are both `Copyable` and `Deinitable`."""
comptime MoveDestructible = Movable & Deinitable
"""Trait alias for types that are both `Movable` and `Deinitable`."""


def as_byte[char: StringSpan]() -> Byte:
    """Convert a single-character StringSpan to a Byte.

    Parameters:
        char: A StringSpan that must contain exactly one character.

    Returns:
        The Byte representation of the single character.
    """
    comptime assert char.byte_length() == 1, "Expected a single-character StringSpan for Byte conversion"
    return char.as_bytes()[0]


def _ptr_move[T: MoveDestructible](var data: T) -> MutExternalPointer[T]:
    """Moves the value onto the heap and returns an owning mutable external pointer.

    This is used to hand application data to SQLite when creating user-defined functions.
    The heap value is destroyed and freed by the destructor callback SQLite calls when the
    function is removed or replaced, or the connection is closed, so its lifetime is not
    subject to Mojo's ASAP destruction.

    Parameters:
        T: The type of the value being moved.

    Args:
        data: The value to move onto the heap.

    Returns:
        A mutable external pointer that owns the moved value.
    """
    var ptr = unsafe_alloc[T](count=1)
    ptr.unsafe_write(data^)
    return ptr


def _str_span_to_path(var s: CStringSpan[ImmUntrackedOrigin]) -> Path:
    """Convert a String to a Path.

    Args:
        s: The String to convert.

    Returns:
        A Path representing the input String.
    """
    return Path(StringSpan(unsafe_from_utf8=s))


def _c_char_ptr_to_path(var ptr: ImmExternalPointer[c_char]) -> Path:
    """Convert a String to a Path.

    Args:
        ptr: The pointer to convert.

    Returns:
        A Path representing the input String.
    """
    return Path(StringSpan(unsafe_from_utf8=CStringSpan(unsafe_from_ptr=ptr)))


def _c_char_ptr_to_string_span(var ptr: ImmExternalPointer[c_char]) -> CStringSpan[ImmUntrackedOrigin]:
    return CStringSpan(unsafe_from_ptr=ptr)


def _string_to_c_char_ptr(var s: String) -> ImmPointer[c_char, ImmOrigin(s._InteriorOrigin[origin_of(s)])]:
    return s.as_c_string_span().ptr()


def _str_span_to_string[origin: ImmOrigin](s: CStringSpan[origin]) -> String:
    """Convert a StringSpan to a String.

    Args:
        s: The String to convert.

    Returns:
        A newly allocated String copy of the StringSpan.
    """
    return String(s)


# These helpers take `ref[o]` rather than `mut` because a `mut` argument's origin can't be returned when the
# type might be register-passable. Each pointer is cast up from the payload's field origin to the whole
# Optional's origin `o`, which is a broader borrow and therefore safe.


def _opt_ptr[o: MutOrigin, //](ref[o] opt: Optional[String]) -> Optional[ImmPointer[c_char, ImmOrigin(o)]]:
    if opt:
        return opt.unsafe_value().as_c_string_span().ptr().unsafe_mut_cast[False]().unsafe_origin_cast[ImmOrigin(o)]()
    return None


def _opt_value[o: MutOrigin, //](ref[o] opt: Optional[String]) -> Optional[CStringSpan[ImmOrigin(o)]]:
    var ptr = _opt_ptr(opt)
    if ptr:
        return CStringSpan(unsafe_from_ptr=ptr.unsafe_value())
    return None


def _opt_int_to_ptr[o: MutOrigin, //](ref[o] x: Optional[c_int]) -> Optional[MutPointer[c_int, o]]:
    if x:
        return Pointer(to=x.unsafe_value()).unsafe_origin_cast[o]()
    return None


def _sized_text(ptr: ImmExternalPointer[c_uchar], n: c_int) -> StringSpan[ImmUntrackedOrigin]:
    """Views `n` bytes of SQLite-owned UTF-8 text, NUL bytes included."""
    return StringSpan(unsafe_from_utf8=Span(unsafe_ptr=ptr.unsafe_bitcast[Byte](), length=Int(max(n, 0))))


def _ptr_to_sqlite_malloc_string(var ptr: MutExternalPointer[c_char]) -> SqliteMallocString:
    return SqliteMallocString(ptr)
