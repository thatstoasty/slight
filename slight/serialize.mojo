"""Serializing a database to bytes and loading one back.

Defines the flags passed to `sqlite3_serialize` and `sqlite3_deserialize`. See
`Connection.serialize`, `Connection.unsafe_serialize_no_copy` and
`Connection.deserialize`.
"""
from slight.ffi.types import (
    SQLITE_DESERIALIZE_FREEONCLOSE,
    SQLITE_DESERIALIZE_READONLY,
    SQLITE_DESERIALIZE_RESIZEABLE,
    SQLITE_SERIALIZE_NOCOPY,
    MutExternalPointer,
)
from std.ffi import CStringSpan, c_uchar, c_uint

from slight.ffi import sqlite3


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
