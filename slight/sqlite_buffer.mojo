"""SQLite String Wrapper."""
from slight.sqlite3.memory import sqlite3_free, sqlite3_malloc64
from slight.sqlite3.types import MutExternalPointer
from std.ffi import CStringSpan, c_char, c_int, c_uchar


@fieldwise_init
struct SqliteMallocString(Writable):
    """A string we are in charge of freeing that's allocated on the SQLite heap.

    Automatically calls `sqlite3_free` when deleted."""

    var ptr: MutExternalPointer[c_char]
    """A pointer to the C string allocated by SQLite."""

    def __deinit__(deinit self):
        """Frees the C string using `sqlite3_free` when the `SqliteMallocString` is deleted."""
        sqlite3_free(self.ptr.unsafe_bitcast[NoneType]())

    def unsafe_ptr[
        origin: Origin, address_space: AddressSpace, //
    ](ref[origin, address_space] self) -> Pointer[c_char, origin, address_space=address_space]:
        """Retrieves a pointer to the underlying memory.

        Parameters:
            origin: The origin of the `SqliteMallocString`.
            address_space: The `AddressSpace` of the `SqliteMallocString`.

        Returns:
            The pointer to the underlying memory.
        """
        return (
            self.ptr.unsafe_mut_cast[origin.mut]()
            .unsafe_origin_cast[origin]()
            .unsafe_address_space_cast[address_space]()
        )

    def as_string_span(self) -> CStringSpan[origin_of(self)]:
        """Returns the C string to a `CStringSpan`.

        Returns:
            A `CStringSpan` representing the C string.
        """
        return CStringSpan(unsafe_from_ptr=self.unsafe_ptr())

    def write_to[W: Writer, //](self, mut writer: W):
        """Writes the string's contents to `writer`.

        Parameters:
            W: The type of the writer.

        Args:
            writer: The writer to write to.
        """
        writer.write(self.as_string_span())


def _sqlite_str_to_string(s: SqliteMallocString) -> String:
    """Convert a SqliteMallocString to a String.

    Args:
        s: The String to convert.

    Returns:
        A newly allocated String copy of the SqliteMallocString.
    """
    return String(s)


def _sqlite_buffer(message: String) -> Optional[MutExternalPointer[c_char]]:
    """Copies `message` into memory from `sqlite3_malloc`, which SQLite frees after reporting it.

    Args:
        message: The text.

    Returns:
        The NUL-terminated copy, or None if allocation failed.
    """
    var bytes = message.as_bytes()
    var n = len(bytes)
    var mem = sqlite3_malloc64(UInt64(n + 1))
    if not mem:
        return None
    var dst = mem.value().unsafe_bitcast[UInt8]()
    for i in range(n):
        dst[unsafe_offset=i] = bytes[i]
    dst[unsafe_offset=n] = 0
    return dst.unsafe_bitcast[c_char]()


@fieldwise_init
struct SqliteMallocBuffer[T: AnyType](Movable, Sized):
    """A buffer we are in charge of freeing that's allocated on the SQLite heap.

    Automatically calls `sqlite3_free` when deleted.

    Parameters:
        T: The type of the buffer's elements, e.g. `c_uchar` for bytes.
    """

    var buf: Span[Self.T, MutUntrackedOrigin]
    """A pointer to the C buffer allocated by SQLite."""

    def __init__(out self, ptr: MutExternalPointer[Self.T], length: c_int):
        """Wraps a buffer allocated by SQLite.

        Args:
            ptr: A pointer to the buffer allocated by SQLite.
            length: The length of the buffer.
        """
        self.buf = Span(unsafe_ptr=ptr, length=Int(length))

    def __deinit__(deinit self):
        """Frees the buffer using `sqlite3_free` when the `SqliteMallocBuffer` is deleted.

        An empty buffer owns nothing: an empty `Span` holds a dangling (non-NULL) pointer, not one
        from `sqlite3_malloc`, so it is not freed. SQLite never allocates a zero-byte buffer
        (`sqlite3_malloc(0)` returns NULL).
        """
        if len(self.buf) == 0:
            return
        sqlite3_free(self.buf.unsafe_ptr().unsafe_bitcast[NoneType]())

    def __len__(self) -> Int:
        """Returns the size of the buffer in bytes.

        Returns:
            The number of bytes in the buffer.
        """
        return len(self.buf)

    def unsafe_ptr[
        origin: Origin, address_space: AddressSpace, //
    ](ref[origin, address_space] self) -> Pointer[Self.T, origin, address_space=address_space]:
        """Retrieves a pointer to the underlying memory.

        Parameters:
            origin: The origin of the `SqliteMallocString`.
            address_space: The `AddressSpace` of the `SqliteMallocString`.

        Returns:
            The pointer to the underlying memory.
        """
        return (
            self.buf.unsafe_ptr()
            .unsafe_mut_cast[origin.mut]()
            .unsafe_origin_cast[origin]()
            .unsafe_address_space_cast[address_space]()
        )

    def as_bytes[origin: Origin, //](ref[origin] self) -> Span[c_uchar, origin] where Self.T == c_uchar:
        """Returns the buffer's bytes, e.g. to save or send it.

        Returns:
            A view of the bytes.
        """
        return Span(
            unsafe_ptr=self.unsafe_ptr().unsafe_bitcast[c_uchar](),
            length=len(self.buf),
        )
