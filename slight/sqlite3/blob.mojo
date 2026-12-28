"""Incremental BLOB I/O: reading and writing part of a BLOB."""
from slight.sqlite3.api import sqlite
from slight.sqlite3.db import sqlite3_connection
from slight.sqlite3.types import SQLITE_LINK_STATIC, FunctionUnavailableError
from std.ffi import c_char, c_int, external_call


struct sqlite3_blob(Movable):
    """A Handle To An Open BLOB.

    An instance of this object represents an open BLOB on which
    `sqlite3_blob_open | incremental BLOB I/O` can be performed.

    * Objects of this type are created by `sqlite3_blob_open()`
    and destroyed by `sqlite3_blob_close()`.
    * The `sqlite3_blob_read()` and `sqlite3_blob_write()` interfaces
    can be used to read or write small subsections of the BLOB.
    * The `sqlite3_blob_bytes()` interface returns the size of the BLOB in bytes."""

    pass


def sqlite3_blob_open(
    db: MutPointer[sqlite3_connection, _],
    zDb: ImmPointer[c_char, _],
    zTable: ImmPointer[c_char, _],
    zColumn: ImmPointer[c_char, _],
    iRow: Int64,
    flags: c_int,
    ppBlob: MutPointer[Optional[MutPointer[sqlite3_blob, _]], _],
) raises FunctionUnavailableError -> c_int:
    """Open A BLOB For Incremental I/O.

    This routine opens a handle to a BLOB located in row iRow, column
    zColumn, table zTable in database zDb. The BLOB can then be read
    or written using the incremental I/O routines. This is more efficient
    than loading the entire BLOB into memory at once.

    The flags parameter can be SQLITE_OPEN_READONLY to open the BLOB for
    reading only, or SQLITE_OPEN_READWRITE to open it for reading and writing.

    Args:
        db: Database connection handle.
        zDb: Name of the database containing the BLOB.
        zTable: Name of the table containing the BLOB.
        zColumn: Name of the column containing the BLOB.
        iRow: Row ID of the row containing the BLOB.
        flags: Open flags (SQLITE_OPEN_READONLY or SQLITE_OPEN_READWRITE).
        ppBlob: OUT: BLOB handle.

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_blob_open`.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_blob_open", c_int](
            db,
            zDb,
            zTable,
            zColumn,
            iRow,
            flags,
            ppBlob,
        )
    else:
        guard case .some(func) = sqlite()._sqlite3_blob_open else:
            raise FunctionUnavailableError("sqlite3_blob_open")
        return func(
            db,
            zDb,
            zTable,
            zColumn,
            iRow,
            flags,
            ppBlob,
        )


def sqlite3_blob_reopen(pBlob: MutPointer[sqlite3_blob, _], iRow: Int64) raises FunctionUnavailableError -> c_int:
    """Move A BLOB Handle To A New Row.

    This routine moves an existing BLOB handle so that it points to a
    different row of the same database table. This is faster than closing
    and reopening the BLOB handle. The new row must contain a BLOB or
    TEXT value in the same column.

    Args:
        pBlob: BLOB handle to reposition.
        iRow: Row ID of the new row.

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_blob_reopen`.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_blob_reopen", c_int](pBlob, iRow)
    else:
        guard case .some(func) = sqlite()._sqlite3_blob_reopen else:
            raise FunctionUnavailableError("sqlite3_blob_reopen")
        return func(pBlob, iRow)


def sqlite3_blob_close(pBlob: MutPointer[sqlite3_blob, _]) raises FunctionUnavailableError -> c_int:
    """Close A BLOB Handle.

    This routine closes a BLOB handle that was previously opened by
    sqlite3_blob_open(). Closing a BLOB handle commits any changes that
    were made to the BLOB using sqlite3_blob_write().

    Args:
        pBlob: BLOB handle to close.

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_blob_close`.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_blob_close", c_int](pBlob)
    else:
        guard case .some(func) = sqlite()._sqlite3_blob_close else:
            raise FunctionUnavailableError("sqlite3_blob_close")
        return func(pBlob)


def sqlite3_blob_bytes(pBlob: ImmPointer[sqlite3_blob, _]) raises FunctionUnavailableError -> c_int:
    """Return The Size Of An Open BLOB.

    This routine returns the size in bytes of the BLOB accessible via
    the successfully opened BLOB handle. The size of the BLOB cannot
    change as long as the BLOB handle remains open.

    Args:
        pBlob: BLOB handle.

    Returns:
        Size of the BLOB in bytes.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_blob_bytes`.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_blob_bytes", c_int](pBlob)
    else:
        guard case .some(func) = sqlite()._sqlite3_blob_bytes else:
            raise FunctionUnavailableError("sqlite3_blob_bytes")
        return func(pBlob)


def sqlite3_blob_read(
    pBlob: ImmPointer[sqlite3_blob, _], Z: MutPointer[NoneType, _], N: c_int, iOffset: c_int
) raises FunctionUnavailableError -> c_int:
    """Read Data From A BLOB Incrementally.

    This routine reads N bytes of data from the BLOB into buffer Z,
    starting at offset iOffset within the BLOB. This is useful for
    reading large BLOBs in chunks rather than loading the entire BLOB
    into memory.

    Args:
        pBlob: BLOB handle.
        Z: Buffer to read data into.
        N: Number of bytes to read.
        iOffset: Offset within the BLOB to start reading.

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_blob_read`.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_blob_read", c_int](pBlob, Z, N, iOffset)
    else:
        guard case .some(func) = sqlite()._sqlite3_blob_read else:
            raise FunctionUnavailableError("sqlite3_blob_read")
        return func(pBlob, Z, N, iOffset)


def sqlite3_blob_write(
    pBlob: MutPointer[sqlite3_blob, _], z: ImmPointer[NoneType, _], n: c_int, iOffset: c_int
) raises FunctionUnavailableError -> c_int:
    """Write Data Into A BLOB Incrementally.

    This routine writes n bytes of data from buffer z into the BLOB,
    starting at offset iOffset within the BLOB. This is useful for
    writing large BLOBs in chunks. The BLOB handle must have been opened
    with the SQLITE_OPEN_READWRITE flag.

    Args:
        pBlob: BLOB handle.
        z: Buffer containing data to write.
        n: Number of bytes to write.
        iOffset: Offset within the BLOB to start writing.

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_blob_write`.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_blob_write", c_int](pBlob, z, n, iOffset)
    else:
        guard case .some(func) = sqlite()._sqlite3_blob_write else:
            raise FunctionUnavailableError("sqlite3_blob_write")
        return func(pBlob, z, n, iOffset)
