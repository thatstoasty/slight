"""Incremental BLOB I/O.

This module defines the `Blob` struct, a handle for reading and writing a
BLOB value in a database row incrementally, without loading the entire value
into memory.

See the official documentation for more information:
- https://www.sqlite.org/c3ref/blob_open.html
"""
from slight.connection import Connection
from slight.error import FunctionUnavailableError, SlightError, SqliteError
from slight.result import SqliteResult
from slight.sqlite3.blob import (
    sqlite3_blob,
    sqlite3_blob_bytes,
    sqlite3_blob_close,
    sqlite3_blob_read,
    sqlite3_blob_reopen,
    sqlite3_blob_write,
)
from slight.sqlite3.types import MutExternalPointer
from std.ffi import c_int


def _blob_c_int(value: Int) raises SqliteError -> c_int:
    """Narrows a BLOB length or offset to the `int` SQLite's incremental BLOB API takes.

    Args:
        value: The length or offset.

    Returns:
        `value` as a `c_int`.

    Raises:
        SqliteError: With `SQLITE_TOOBIG` if `value` does not fit, rather than letting it wrap.
    """
    if value > Int(Int32.max):
        raise SqliteError(SqliteResult.TOO_BIG, "BLOB length or offset exceeds the 2^31 - 1 byte limit")
    return c_int(value)


@fieldwise_init
struct Blob[conn_origin: MutOrigin, read_only: Bool = False](
    not Deinitable else "You must call `.close()` to close the BLOB before the `Blob` is destroyed.",
    Movable,
    SizedRaising,
):
    """A handle for incremental BLOB I/O, allowing a BLOB value to be read
    or written in chunks without loading the entire value into memory.

    Parameters:
        conn_origin: The mutable origin of the connection that opened this BLOB.
        read_only: If True, opens the BLOB for reading only. If False, opens the BLOB for reading and writing.

    #### Note:

    The `Blob` owns the underlying `sqlite3_blob*` and closes it
    automatically when it goes out of scope. Use `.close()` to close the
    BLOB explicitly and observe any error that occurs while doing so.

    #### Example:

    ```mojo
    from slight import Connection

    def read_blob(mut conn: Connection) raises:
        var blob = conn.blob_open("images", "data", row_id=1)
        var buf = List[Byte](length=len(blob), fill=0)
        try:
            blob.read(buf)
        finally:
            blob^.close()
    ```
    """

    var _conn: Pointer[Connection, Self.conn_origin]
    """A pointer to the connection that opened this BLOB."""
    var _handle: MutExternalPointer[sqlite3_blob]
    """The underlying BLOB handle."""

    def unsafe_ptr[
        origin: Origin, address_space: AddressSpace, //
    ](ref[origin, address_space] self) -> Pointer[sqlite3_blob, origin, address_space=address_space]:
        """Retrieves a pointer to the underlying memory.

        Parameters:
            origin: The origin of the `SqliteMallocString`.
            address_space: The `AddressSpace` of the `SqliteMallocString`.

        Returns:
            The pointer to the underlying memory.
        """
        return (
            self._handle.unsafe_mut_cast[origin.mut]()
            .unsafe_origin_cast[origin]()
            .unsafe_address_space_cast[address_space]()
        )

    def __len__(self) raises -> Int:
        """Returns the size of the BLOB in bytes.

        Returns:
            The size of the BLOB in bytes.

        Raises:
            Error: If the loaded libsqlite3 does not provide `sqlite3_blob_bytes`.
        """
        # A `Blob` is only created after `sqlite3_blob_open` succeeds, and SQLite compiles the
        # incremental BLOB functions in or out together, so `sqlite3_blob_bytes` is always present.
        try:
            return Int(sqlite3_blob_bytes(self.unsafe_ptr()))
        except FunctionUnavailableError as e:
            raise Error(e)

    def read(self, mut buffer: List[Byte], offset: Int = 0) raises SlightError:
        """Reads data from the BLOB incrementally into `buffer`.

        The number of bytes read is determined by `len(buffer)`.

        Args:
            buffer: The buffer to read data into.
            offset: The offset within the BLOB to start reading from.

        Raises:
            SqliteError: If the underlying SQLite call fails, or with `SQLITE_TOOBIG` if
                `len(buffer)` or `offset` exceeds 2^31 - 1.
            FunctionUnavailableError: If the loaded libsqlite3 does not provide `sqlite3_blob_read`.
        """
        self._conn[].raise_if_error(
            sqlite3_blob_read(
                self.unsafe_ptr(),
                buffer.unsafe_ptr().unsafe_bitcast[NoneType](),
                _blob_c_int(len(buffer)),
                _blob_c_int(offset),
            )
        )

    def read(self, n: Int, offset: Int = 0) raises SlightError -> List[Byte]:
        """Reads `n` bytes of data from the BLOB, starting at `offset`.

        Args:
            n: The number of bytes to read.
            offset: The offset within the BLOB to start reading from.

        Returns:
            The bytes read from the BLOB.

        Raises:
            SqliteError: If the underlying SQLite call fails.
            FunctionUnavailableError: If the loaded libsqlite3 does not provide `sqlite3_blob_read`.
        """
        var buffer = List[Byte](length=n, fill=0)
        self.read(buffer, offset)
        return buffer^

    # Self doesn't need to be Mut since it carries a mutable pointer.
    # But we're altering the blob, so self being borrow immutably is wrong.
    def write[
        origin: ImmOrigin, //
    ](mut self, data: Span[Byte, origin], offset: Int = 0) raises SlightError where not Self.read_only:
        """Writes data into the BLOB incrementally.

        The BLOB must have been opened with `read_only=False`.

        Args:
            data: The bytes to write into the BLOB.
            offset: The offset within the BLOB to start writing at.

        Raises:
            SqliteError: If the underlying SQLite call fails, or with `SQLITE_TOOBIG` if
                `len(data)` or `offset` exceeds 2^31 - 1.
            FunctionUnavailableError: If the loaded libsqlite3 does not provide `sqlite3_blob_write`.
        """
        self._conn[].raise_if_error(
            sqlite3_blob_write(
                self.unsafe_ptr(),
                data.unsafe_ptr().unsafe_bitcast[NoneType](),
                _blob_c_int(len(data)),
                _blob_c_int(offset),
            )
        )

    def reopen(mut self, row_id: Int64) raises SlightError:
        """Moves this BLOB handle to point to a different row of the same
        database table.

        This is faster than closing and reopening the BLOB handle. The new
        row must contain a BLOB or TEXT value in the same column.

        Args:
            row_id: The row ID of the new row.

        Raises:
            SqliteError: If the underlying SQLite call fails.
            FunctionUnavailableError: If the loaded libsqlite3 does not provide `sqlite3_blob_reopen`.
        """
        self._conn[].raise_if_error(sqlite3_blob_reopen(self.unsafe_ptr(), row_id))

    def close(deinit self) raises SlightError:
        """Closes the BLOB handle, committing any changes made via `write()`.

        Raises:
            SqliteError: If the underlying SQLite call fails.
            FunctionUnavailableError: If the loaded libsqlite3 does not provide `sqlite3_blob_close`.
        """
        self._conn[].raise_if_error(sqlite3_blob_close(self.unsafe_ptr()))
