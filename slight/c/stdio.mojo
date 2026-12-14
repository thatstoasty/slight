"""Thin wrappers around the C standard I/O functions needed for CSV streaming.

``FILE *`` handles are represented as ``Int`` (an opaque integer-sized value).
String path and mode arguments use ``ImmPointer[c_char, origin]`` so
that LLVM sees typed pointer arguments to the external call — this prevents
dead-store elimination of the string buffers in AOT-compiled code.

The caller is responsible for:
- Keeping the path/mode strings alive across the ``fopen`` call.
- Checking that ``fopen`` returns a non-zero value before use.
- Calling ``fclose`` exactly once per successfully opened handle.
"""

from std.ffi import c_char, c_int, external_call


comptime CPointer[T: AnyType, origin: Origin] = Optional[Pointer[T, origin]]
"""A nullable pointer type matching C's `T *` (POSIX `NULL` is `None`).

Parameters:
    T: The pointee type.
    origin: The origin of the pointee.
"""
# SEEK_* constants (POSIX)
comptime SEEK_SET: c_int = c_int(0)
"""Seek from the beginning of the file."""
comptime SEEK_CUR: c_int = c_int(1)
"""Seek from the current file position."""
comptime SEEK_END: c_int = c_int(2)
"""Seek from the end of the file."""


def fopen[
    path_origin: ImmOrigin, mode_origin: ImmOrigin, //
](
    path: ImmPointer[c_char, path_origin],
    mode: ImmPointer[c_char, mode_origin],
) -> CPointer[
    NoneType, MutUntrackedOrigin
]:
    """Open a file and return an opaque ``FILE *`` handle.

    Args:
        path: Immable pointer to a null-terminated file path string.
        mode: Immable pointer to a null-terminated mode string (e.g. ``"r"``).

    Returns:
        Opaque ``FILE *`` pointer on success, None on failure.
    """
    return external_call["fopen", CPointer[NoneType, MutUntrackedOrigin]](path, mode)


def fclose(fp: CPointer[NoneType, MutUntrackedOrigin]) -> c_int:
    """Close a ``FILE *`` handle.

    Args:
        fp: Handle previously returned by ``fopen``.

    Returns:
        0 on success, ``EOF`` on error.
    """
    return external_call["fclose", c_int](fp)


def fseek(fp: CPointer[NoneType, MutUntrackedOrigin], offset: Int, whence: c_int) -> c_int:
    """Reposition the file-position indicator.

    Args:
        fp: Open file handle.
        offset: Byte offset relative to ``whence``.
        whence: One of ``SEEK_SET``, ``SEEK_CUR``, or ``SEEK_END``.

    Returns:
        0 on success, non-zero on error.
    """
    return external_call["fseek", c_int](fp, offset, whence)


def ftell(fp: CPointer[NoneType, MutUntrackedOrigin]) -> Int:
    """Return the current file-position indicator.

    Args:
        fp: Open file handle.

    Returns:
        Current byte offset from the beginning of the file, or -1 on error.
    """
    return external_call["ftell", Int](fp)


def fread[
    origin: MutOrigin, //
](buf: MutPointer[NoneType, origin], size: Int, count: Int, fp: CPointer[NoneType, MutUntrackedOrigin]) -> Int:
    """Read up to ``count`` elements of ``size`` bytes each from ``fp``.

    Args:
        buf: Opaque pointer to the destination buffer.
        size: Size of each element in bytes.
        count: Maximum number of elements to read.
        fp: Open file handle.

    Returns:
        Number of elements successfully read (may be less than ``count`` at EOF
        or on error).
    """
    return external_call["fread", Int](buf, size, count, fp)


def fgetc(fp: CPointer[NoneType, MutUntrackedOrigin]) -> Optional[Byte]:
    """Read one byte from an open file handle.

    Args:
        fp: Open file handle.

    Returns:
        The byte value (0-255), or -1 at end-of-file / on error.
    """
    var ret = external_call["fgetc", c_int](fp)
    if ret < c_int(0):
        return None
    return Byte(ret)


def feof(fp: CPointer[NoneType, MutUntrackedOrigin]) -> c_int:
    """Test the end-of-file indicator.

    Args:
        fp: Open file handle.

    Returns:
        Non-zero if the end-of-file indicator is set, 0 otherwise.
    """
    return external_call["feof", c_int](fp)
