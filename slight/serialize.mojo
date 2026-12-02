"""Serializing a database to bytes and loading one back.

Defines the flags passed to `sqlite3_serialize` and `sqlite3_deserialize`, and
`SqliteMallocBuffer`, which owns a buffer SQLite allocated. See
`Connection.serialize`, `Connection.unsafe_serialize_no_copy` and
`Connection.deserialize`.
"""
from std.ffi import c_uint, c_uchar, CStringSpan

from slight.api import sqlite_ffi
from slight.c.types import (
    MutExternalPointer,
    SQLITE_SERIALIZE_NOCOPY,
    SQLITE_DESERIALIZE_FREEONCLOSE,
    SQLITE_DESERIALIZE_RESIZEABLE,
    SQLITE_DESERIALIZE_READONLY,
)


struct SerializationFlag:
    """Flags for `sqlite3_serialize`."""

    comptime NO_COPY: c_uint = SQLITE_SERIALIZE_NOCOPY
    """SQLITE Serialize Flag: Return a pointer to the database's own in-memory buffer
    instead of a fresh copy. Only succeeds if the database is already entirely
    in-memory and contiguous; the caller must not free the returned pointer."""


struct DeserializationFlag:
    """Flags for `sqlite3_deserialize`. Combine them with `|`."""

    comptime FREE_ON_CLOSE: c_uint = SQLITE_DESERIALIZE_FREEONCLOSE
    """SQLITE Deserialize Flag: SQLite will call `sqlite3_free()` on the supplied
    buffer when the database connection closes."""
    comptime RESIZEABLE: c_uint = SQLITE_DESERIALIZE_RESIZEABLE
    """SQLITE Deserialize Flag: Allow SQLite to grow the buffer using
    `sqlite3_realloc64()` if the database needs to expand."""
    comptime READ_ONLY: c_uint = SQLITE_DESERIALIZE_READONLY
    """SQLITE Deserialize Flag: Treat the deserialized database as read-only."""


@fieldwise_init
struct SqliteMallocBuffer(Movable, Sized):
    """A buffer we are in charge of freeing that's allocated on the SQLite heap.

    Automatically calls `sqlite3_free` when deleted."""

    var buf: Span[c_uchar, MutUntrackedOrigin]
    """A pointer to the C buffer allocated by SQLite."""

    def __deinit__(deinit self):
        """Frees the buffer using `sqlite3_free` when the `SqliteMallocBuffer` is deleted."""
        sqlite_ffi()[].free(self.buf.unsafe_ptr().unsafe_bitcast[NoneType]())

    def __len__(self) -> Int:
        """Returns the size of the buffer in bytes.

        Returns:
            The number of bytes in the buffer.
        """
        return len(self.buf)

    def as_bytes(ref self) -> Span[Byte, ImmOrigin(origin_of(self))]:
        """Returns a read-only view of the buffer that cannot outlive it.

        Returns:
            A span over the buffer's bytes, borrowing from this `SqliteMallocBuffer`.
        """
        return Span(
            unsafe_ptr=self.buf.unsafe_ptr().unsafe_mut_cast[False]().unsafe_origin_cast[ImmOrigin(origin_of(self))](),
            length=len(self.buf),
        )

    def unsafe_ptr[
        origin: Origin, address_space: AddressSpace, //
    ](ref[origin, address_space] self) -> Pointer[c_uchar, origin, address_space=address_space]:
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
