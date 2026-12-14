"""Low-level control of a database file through its VFS (`sqlite3_file_control`).

Get a `DatabaseFile` with `Connection.file("main")`. These operations act on the file itself,
so most fail with `SQLITE_NOTFOUND` for an in-memory database.
See https://www.sqlite.org/c3ref/c_fcntl_begin_atomic_write.html.
"""

from slight.connection import Connection
from slight.error import SlightError, SqliteError
from slight.ffi.types import (
    SQLITE_FCNTL_CHUNK_SIZE,
    SQLITE_FCNTL_DATA_VERSION,
    SQLITE_FCNTL_HAS_MOVED,
    SQLITE_FCNTL_MMAP_SIZE,
    SQLITE_FCNTL_PERSIST_WAL,
    SQLITE_FCNTL_POWERSAFE_OVERWRITE,
    SQLITE_FCNTL_RESERVE_BYTES,
    SQLITE_FCNTL_SIZE_HINT,
    SQLITE_FCNTL_SIZE_LIMIT,
)
from slight.result import SqliteResult
from std.ffi import c_int

from slight.ffi import sqlite3


struct DatabaseFile[conn: MutOrigin]:
    """File-level operations on one database of a connection, from `Connection.file()`.

    Parameters:
        conn: The origin of the connection.
    """

    var connection: Pointer[Connection, Self.conn]
    """The connection."""
    var db_name: String
    """The database these operations apply to, e.g. `main`."""

    def __init__(out self, connection: Pointer[Connection, Self.conn], var db_name: String):
        """Creates the view.

        Args:
            connection: The connection.
            db_name: The database name.
        """
        self.connection = connection
        self.db_name = db_name^

    def _control[T: ImplicitlyCopyable & Deinitable](self, op: c_int, value: T) raises SqliteError -> T:
        """Calls `sqlite3_file_control(db, db_name, op, &value)` and returns `value` afterwards.

        Parameters:
            T: The C type the operation reads and writes.

        Args:
            op: The `SQLITE_FCNTL_*` operation.
            value: The input value.

        Returns:
            The value after the call.

        Raises:
            SqliteError: If the operation fails or the file's VFS doesn't support it (`SQLITE_NOTFOUND`).
        """
        var v = value
        var name = self.db_name.copy()
        self.connection[].raise_if_error(
            sqlite3.sqlite3_file_control(
                self.connection[].db.unsafe_ptr(),
                name.as_c_string_span().ptr(),
                op,
                Pointer(to=v).unsafe_bitcast[NoneType](),
            )
        )
        return v^

    def data_version(self) raises SqliteError -> UInt32:
        """Returns a counter that changes whenever the database file changes.

        Unlike `PRAGMA data_version`, it also changes for this connection's own commits, so
        compare two readings to detect any write, e.g. to invalidate a cache.

        Returns:
            The current data version.

        Raises:
            SqliteError: If the database has no file (e.g. in memory).
        """
        return self._control(SQLITE_FCNTL_DATA_VERSION, UInt32(0))

    def persist_wal(self) raises SqliteError -> Bool:
        """Returns whether the WAL and shared-memory files are kept after the last connection closes.

        Returns:
            True if they are kept.

        Raises:
            SqliteError: If the database has no file.
        """
        return self._control(SQLITE_FCNTL_PERSIST_WAL, c_int(-1)) != 0

    def set_persist_wal(self, enabled: Bool) raises SqliteError:
        """Keeps (or stops keeping) the WAL and shared-memory files after the last connection closes.

        Useful when readers without write access to the directory need the files to exist.

        Args:
            enabled: Whether to keep them.

        Raises:
            SqliteError: If the database has no file.
        """
        _ = self._control(SQLITE_FCNTL_PERSIST_WAL, c_int(1) if enabled else c_int(0))

    def has_moved(self) raises SqliteError -> Bool:
        """Returns whether the database file was renamed or deleted since it was opened.

        Returns:
            True if the open file no longer has its original name.

        Raises:
            SqliteError: If the database has no file.
        """
        return self._control(SQLITE_FCNTL_HAS_MOVED, c_int(0)) != 0

    def set_chunk_size(self, bytes: Int) raises SqliteError:
        """Makes the file grow and shrink in multiples of `bytes`, to reduce fragmentation.

        Args:
            bytes: The chunk size; 0 or less turns chunking off.

        Raises:
            SqliteError: If the database has no file.
        """
        _ = self._control(SQLITE_FCNTL_CHUNK_SIZE, c_int(bytes))

    def set_size_hint(self, bytes: Int) raises SqliteError:
        """Tells the VFS the file will grow to about `bytes`, so it can preallocate space.

        Args:
            bytes: The expected file size.

        Raises:
            SqliteError: If the database has no file.
        """
        _ = self._control(SQLITE_FCNTL_SIZE_HINT, Int64(bytes))

    def reserve_bytes(self) raises SqliteError -> Int:
        """Returns the number of bytes reserved at the end of each page (e.g. for checksums).

        Returns:
            The reserved byte count.

        Raises:
            SqliteError: If the operation fails.
        """
        return Int(self._control(SQLITE_FCNTL_RESERVE_BYTES, c_int(-1)))

    def set_reserve_bytes(self, bytes: Int) raises SqliteError:
        """Sets the bytes reserved at the end of each page. Takes effect on the next `VACUUM`.

        Args:
            bytes: The number of bytes, 0 to 255.

        Raises:
            SqliteError: If the operation fails.
        """
        _ = self._control(SQLITE_FCNTL_RESERVE_BYTES, c_int(bytes))

    def powersafe_overwrite(self) raises SqliteError -> Bool:
        """Returns whether the file is treated as having power-safe overwrite.

        With it, SQLite assumes a power loss can't corrupt bytes near the ones being written,
        so it can skip some padding and syncing. It's on by default on most systems.

        Returns:
            True if power-safe overwrite is on.

        Raises:
            SqliteError: If the database has no file.
        """
        return self._control(SQLITE_FCNTL_POWERSAFE_OVERWRITE, c_int(-1)) != 0

    def set_powersafe_overwrite(self, enabled: Bool) raises SqliteError:
        """Turns power-safe overwrite on or off for this file.

        Args:
            enabled: Whether the storage guarantees power-safe overwrite.

        Raises:
            SqliteError: If the database has no file.
        """
        _ = self._control(SQLITE_FCNTL_POWERSAFE_OVERWRITE, c_int(1) if enabled else c_int(0))

    def mmap_size(self) raises SqliteError -> Int:
        """Returns how many bytes of the file SQLite may memory-map for this connection.

        Returns:
            The limit in bytes; 0 means memory-mapped I/O is off.

        Raises:
            SqliteError: If the database has no file.
        """
        return Int(self._control(SQLITE_FCNTL_MMAP_SIZE, Int64(-1)))

    def set_mmap_size(self, bytes: Int) raises SqliteError -> Int:
        """Sets how many bytes of the file SQLite may memory-map, like `PRAGMA mmap_size` for one file.

        The value is capped at the compile-time maximum (`SQLITE_MAX_MMAP_SIZE`), so read
        `mmap_size()` back to see what took effect.

        Args:
            bytes: The new limit; 0 turns memory-mapped I/O off.

        Returns:
            The previous limit.

        Raises:
            SqliteError: If the database has no file.
        """
        return Int(self._control(SQLITE_FCNTL_MMAP_SIZE, Int64(max(bytes, 0))))

    def size_limit(self) raises SqliteError -> Int:
        """Returns the most bytes an in-memory (`memdb` VFS) database may grow to.

        Only the `memdb` VFS supports it: a database opened with `vfs=String("memdb")` or
        loaded with `Connection.deserialize`.

        Returns:
            The limit in bytes.

        Raises:
            SqliteError: `SQLITE_NOTFOUND` if the database doesn't use the `memdb` VFS.
        """
        return Int(self._control(SQLITE_FCNTL_SIZE_LIMIT, Int64(-1)))

    def set_size_limit(self, bytes: Int) raises SqliteError -> Int:
        """Sets the most bytes an in-memory (`memdb` VFS) database may grow to.

        Writes that would grow it past the limit fail with `SQLITE_FULL`. The limit can't be
        set below the database's current size.

        Args:
            bytes: The new limit.

        Returns:
            The limit now in effect.

        Raises:
            SqliteError: `SQLITE_NOTFOUND` if the database doesn't use the `memdb` VFS.
        """
        return Int(self._control(SQLITE_FCNTL_SIZE_LIMIT, Int64(max(bytes, 0))))
