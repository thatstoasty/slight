"""Helper utilities."""
from std.pathlib import Path
from std.ffi import CStringSpan
from std.memory.alloc import unsafe_alloc
from slight.c.types import MutExternalPointer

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


def _str_span_to_path(var s: CStringSpan[ImmUntrackedOrigin]) -> Optional[Path]:
    """Convert a String to a Path.

    Args:
        s: The String to convert.

    Returns:
        A Path representing the input String.
    """
    return Path(StringSpan(unsafe_from_utf8=s))


def _str_span_to_string[origin: ImmOrigin](s: CStringSpan[origin]) -> String:
    """Convert a StringSpan to a String.

    Args:
        s: The String to convert.

    Returns:
        A newly allocated String copy of the StringSpan.
    """
    return String(s)
