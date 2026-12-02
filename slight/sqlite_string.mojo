"""SQLite String Wrapper."""
from slight.c.types import MutExternalPointer
from slight.api import sqlite_ffi
from std.ffi import c_char, CStringSpan


@fieldwise_init
struct SqliteMallocString(Writable):
    """A string we are in charge of freeing that's allocated on the SQLite heap.

    Automatically calls `sqlite3_free` when deleted."""

    var ptr: MutExternalPointer[c_char]
    """A pointer to the C string allocated by SQLite."""

    def __deinit__(deinit self):
        """Frees the C string using `sqlite3_free` when the `SqliteMallocString` is deleted."""
        sqlite_ffi()[].free(self.ptr.unsafe_bitcast[NoneType]())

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
