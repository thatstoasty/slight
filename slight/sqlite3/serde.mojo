"""Serializing a database to bytes and back."""
from slight.sqlite3.api import sqlite
from slight.sqlite3.db import sqlite3_connection
from slight.sqlite3.types import SQLITE_LINK_STATIC, FunctionUnavailableError, MutExternalPointer
from std.ffi import c_char, c_int, c_uchar, c_uint, external_call


comptime SQLITE_SERIALIZE_NOCOPY: c_uint = 0x0001
"""SQLITE Serialize Flag: Return a pointer to the database's own in-memory buffer
instead of a fresh copy. Only succeeds if the database is already entirely
in-memory and contiguous the caller must not free the returned pointer."""
comptime SQLITE_DESERIALIZE_FREEONCLOSE: c_uint = 0x0001
"""SQLITE Deserialize Flag: SQLite will call `sqlite3_free()` on the supplied
buffer when the database connection closes."""
comptime SQLITE_DESERIALIZE_RESIZEABLE: c_uint = 0x0002
"""SQLITE Deserialize Flag: Allow SQLite to grow the buffer using
`sqlite3_realloc64()` if the database needs to expand."""
comptime SQLITE_DESERIALIZE_READONLY: c_uint = 0x0004
"""SQLITE Deserialize Flag: Treat the deserialized database as read-only."""


def sqlite3_serialize(
    db: MutPointer[sqlite3_connection, _],
    zSchema: ImmPointer[c_char, _],
    piSize: MutPointer[Int64, _],
    mFlags: c_uint,
) raises FunctionUnavailableError -> Optional[MutExternalPointer[c_uchar]]:
    """Serialize A Database.

    This routine returns a pointer to memory that is a serialization of
    the database. The serialization is a copy of the database in the
    standard SQLite file format. The size of the serialization is written
    to *piSize. The caller is responsible for freeing the memory using
    sqlite3_free().

    This interface is only available if SQLite is compiled with the
    SQLITE_ENABLE_DESERIALIZE preprocessor symbol defined.

    Args:
        db: Database connection handle.
        zSchema: Name of database schema to serialize (e.g., "main").
        piSize: OUT: Size of the serialization in bytes.
        mFlags: Flags controlling serialization behavior.

    Returns:
        Pointer to serialized database, or None on error.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_serialize`.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_serialize", Optional[MutExternalPointer[c_uchar]]](db, zSchema, piSize, mFlags)
    else:
        guard case .some(func) = sqlite()._sqlite3_serialize else:
            raise FunctionUnavailableError("sqlite3_serialize")
        return func(db, zSchema, piSize, mFlags)


def sqlite3_deserialize(
    db: MutPointer[sqlite3_connection, _],
    zSchema: ImmPointer[c_char, _],
    pData: MutPointer[c_uchar, _],
    szDb: Int64,
    szBuf: Int64,
    mFlags: c_uint,
) raises FunctionUnavailableError -> c_int:
    """Deserialize A Database.

    This routine causes a database connection to disconnect from database
    zSchema and then reopen zSchema as an in-memory database based on the
    serialization contained in pData. The serialization must be in the
    standard SQLite database file format.

    This interface is only available if SQLite is compiled with the
    SQLITE_ENABLE_DESERIALIZE preprocessor symbol defined.

    Args:
        db: Database connection handle.
        zSchema: Name of database schema to deserialize (e.g., "main").
        pData: Pointer to serialized database data.
        szDb: Size of the database in bytes.
        szBuf: Size of the buffer in bytes (>= szDb).
        mFlags: Flags controlling deserialization behavior.

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_deserialize`.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_deserialize", c_int](db, zSchema, pData, szDb, szBuf, mFlags)
    else:
        guard case .some(func) = sqlite()._sqlite3_deserialize else:
            raise FunctionUnavailableError("sqlite3_deserialize")
        return func(db, zSchema, pData, szDb, szBuf, mFlags)
