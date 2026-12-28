"""File lock levels, file control opcodes and `sqlite3_file_control()`."""
from slight.sqlite3.api import sqlite
from slight.sqlite3.db import sqlite3_connection
from slight.sqlite3.types import SQLITE_LINK_STATIC
from std.ffi import c_char, c_int, external_call


# File Lock
comptime SQLITE_LOCK_NONE: c_int = 0
"""SQLITE File Lock Level: No lock held (xUnlock only)."""
comptime SQLITE_LOCK_SHARED: c_int = 1
"""SQLITE File Lock Level: Shared lock: the file may be read but not written."""
comptime SQLITE_LOCK_RESERVED: c_int = 2
"""SQLITE File Lock Level: Reserved lock: the holder plans to write; other connections may still read (xLock only)."""
comptime SQLITE_LOCK_PENDING: c_int = 3
"""SQLITE File Lock Level: Pending lock: waiting for readers to finish before taking an exclusive lock (xLock only)."""
comptime SQLITE_LOCK_EXCLUSIVE: c_int = 4
"""SQLITE File Lock Level: Exclusive lock: required to write to the file (xLock only)."""

# File Control
comptime SQLITE_FCNTL_LOCKSTATE: c_int = 1
"""SQLITE File Control Opcode: Writes the current lock level of the file into an int (debugging only)."""
comptime SQLITE_FCNTL_GET_LOCKPROXYFILE: c_int = 2
"""SQLITE File Control Opcode: Gets the lock proxy file path (macOS proxy locking)."""
comptime SQLITE_FCNTL_SET_LOCKPROXYFILE: c_int = 3
"""SQLITE File Control Opcode: Sets the lock proxy file path (macOS proxy locking)."""
comptime SQLITE_FCNTL_LAST_ERRNO: c_int = 4
"""SQLITE File Control Opcode: Gets the last errno value from the underlying OS for this file."""
comptime SQLITE_FCNTL_SIZE_HINT: c_int = 5
"""SQLITE File Control Opcode: Hints the VFS about the expected final size of the file."""
comptime SQLITE_FCNTL_CHUNK_SIZE: c_int = 6
"""SQLITE File Control Opcode: Sets the chunk size by which the VFS grows and shrinks the file."""
comptime SQLITE_FCNTL_FILE_POINTER: c_int = 7
"""SQLITE File Control Opcode: Gets the sqlite3_file object for the main database file."""
comptime SQLITE_FCNTL_SYNC_OMITTED: c_int = 8
"""SQLITE File Control Opcode: No longer used."""
comptime SQLITE_FCNTL_WIN32_AV_RETRY: c_int = 9
"""SQLITE File Control Opcode: Configures the Windows VFS retry count and delay for antivirus-induced file errors."""
comptime SQLITE_FCNTL_PERSIST_WAL: c_int = 10
"""SQLITE File Control Opcode: Gets or sets whether the WAL and shared-memory files persist after the last connection closes."""
comptime SQLITE_FCNTL_OVERWRITE: c_int = 11
"""SQLITE File Control Opcode: Sent before a VACUUM-like operation will overwrite the entire database file."""
comptime SQLITE_FCNTL_VFSNAME: c_int = 12
"""SQLITE File Control Opcode: Gets the names of the VFS and any shims stacked on it."""
comptime SQLITE_FCNTL_POWERSAFE_OVERWRITE: c_int = 13
"""SQLITE File Control Opcode: Gets or sets the powersafe-overwrite flag for the file."""
comptime SQLITE_FCNTL_PRAGMA: c_int = 14
"""SQLITE File Control Opcode: Sent for each PRAGMA statement so the VFS can implement or override pragmas."""
comptime SQLITE_FCNTL_BUSYHANDLER: c_int = 15
"""SQLITE File Control Opcode: Gives the VFS the connection's busy handler so it can call it while waiting."""
comptime SQLITE_FCNTL_TEMPFILENAME: c_int = 16
"""SQLITE File Control Opcode: Asks the VFS to generate a temporary filename."""
comptime SQLITE_FCNTL_MMAP_SIZE: c_int = 18
"""SQLITE File Control Opcode: Gets or sets the maximum memory-mapped I/O size for the file."""
comptime SQLITE_FCNTL_TRACE: c_int = 19
"""SQLITE File Control Opcode: Sends a trace message to VFS shims that log activity."""
comptime SQLITE_FCNTL_HAS_MOVED: c_int = 20
"""SQLITE File Control Opcode: Reports whether the database file has been renamed or deleted since it was opened."""
comptime SQLITE_FCNTL_SYNC: c_int = 21
"""SQLITE File Control Opcode: Sent before xSync on the database file so the VFS can act at sync time."""
comptime SQLITE_FCNTL_COMMIT_PHASETWO: c_int = 22
"""SQLITE File Control Opcode: Sent after a transaction is committed, before locks are released."""
comptime SQLITE_FCNTL_WIN32_SET_HANDLE: c_int = 23
"""SQLITE File Control Opcode: Sets the Windows file handle used by the Windows VFS (testing only)."""
comptime SQLITE_FCNTL_WAL_BLOCK: c_int = 24
"""SQLITE File Control Opcode: Hints that the VFS should block on the next WAL lock; applications should not use it."""
comptime SQLITE_FCNTL_ZIPVFS: c_int = 25
"""SQLITE File Control Opcode: Used internally by the ZIPVFS extension."""
comptime SQLITE_FCNTL_RBU: c_int = 26
"""SQLITE File Control Opcode: Used internally by the RBU extension."""
comptime SQLITE_FCNTL_VFS_POINTER: c_int = 27
"""SQLITE File Control Opcode: Gets the top-level sqlite3_vfs object for the file."""
comptime SQLITE_FCNTL_JOURNAL_POINTER: c_int = 28
"""SQLITE File Control Opcode: Gets the sqlite3_file object for the rollback journal or WAL file."""
comptime SQLITE_FCNTL_WIN32_GET_HANDLE: c_int = 29
"""SQLITE File Control Opcode: Gets the Windows file handle used by the Windows VFS."""
comptime SQLITE_FCNTL_PDB: c_int = 30
"""SQLITE File Control Opcode: Used internally by SQLite."""
comptime SQLITE_FCNTL_BEGIN_ATOMIC_WRITE: c_int = 31
"""SQLITE File Control Opcode: Starts a batch-atomic write on a file that supports SQLITE_IOCAP_BATCH_ATOMIC."""
comptime SQLITE_FCNTL_COMMIT_ATOMIC_WRITE: c_int = 32
"""SQLITE File Control Opcode: Commits the writes made since SQLITE_FCNTL_BEGIN_ATOMIC_WRITE."""
comptime SQLITE_FCNTL_ROLLBACK_ATOMIC_WRITE: c_int = 33
"""SQLITE File Control Opcode: Discards the writes made since SQLITE_FCNTL_BEGIN_ATOMIC_WRITE."""
comptime SQLITE_FCNTL_LOCK_TIMEOUT: c_int = 34
"""SQLITE File Control Opcode: Sets the timeout in milliseconds for blocking lock requests."""
comptime SQLITE_FCNTL_DATA_VERSION: c_int = 35
"""SQLITE File Control Opcode: Gets a counter that changes whenever the database file content changes."""
comptime SQLITE_FCNTL_SIZE_LIMIT: c_int = 36
"""SQLITE File Control Opcode: Gets or sets the maximum size of an in-memory (memdb) database."""
comptime SQLITE_FCNTL_CKPT_DONE: c_int = 37
"""SQLITE File Control Opcode: Sent after a checkpoint has finished writing pages to the database file."""
comptime SQLITE_FCNTL_RESERVE_BYTES: c_int = 38
"""SQLITE File Control Opcode: Gets or sets the number of reserved bytes at the end of each page."""
comptime SQLITE_FCNTL_CKPT_START: c_int = 39
"""SQLITE File Control Opcode: Sent when a checkpoint is about to start writing pages to the database file."""
comptime SQLITE_FCNTL_EXTERNAL_READER: c_int = 40
"""SQLITE File Control Opcode: Reports whether a connection in another process holds a read lock on a WAL database."""
comptime SQLITE_FCNTL_CKSM_FILE: c_int = 41
"""SQLITE File Control Opcode: Used internally by the checksum VFS shim."""
comptime SQLITE_FCNTL_RESET_CACHE: c_int = 42
"""SQLITE File Control Opcode: Purges the in-memory page cache if no transaction is open and the database is not a temp db."""
comptime SQLITE_GET_LOCKPROXYFILE: c_int = 2
"""SQLITE File Control Opcode: Deprecated alias for SQLITE_FCNTL_GET_LOCKPROXYFILE."""
comptime SQLITE_SET_LOCKPROXYFILE: c_int = 3
"""SQLITE File Control Opcode: Deprecated alias for SQLITE_FCNTL_SET_LOCKPROXYFILE."""
comptime SQLITE_LAST_ERRNO: c_int = 4
"""SQLITE File Control Opcode: Deprecated alias for SQLITE_FCNTL_LAST_ERRNO."""


def sqlite3_file_control(
    db: MutPointer[sqlite3_connection, _],
    zDbName: ImmPointer[c_char, _],
    op: c_int,
    pArg: MutPointer[NoneType, _],
) -> c_int:
    """Low-Level Control Of Database Files.

    This routine provides a low-level interface to the VFS layer for
    performing file control operations. The op parameter specifies which
    operation to perform, and pArg is a pointer to operation-specific data.
    Common operations include SQLITE_FCNTL_LOCKSTATE, SQLITE_FCNTL_PERSIST_WAL,
    and SQLITE_FCNTL_CHUNK_SIZE.

    Args:
        db: Database connection handle.
        zDbName: Name of the database schema.
        op: Operation code.
        pArg: Operation-specific data pointer.

    Returns:
        SQLITE_OK on success, SQLITE_NOTFOUND if unknown op, or error code.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_file_control", c_int](db, zDbName, op, pArg)
    else:
        return sqlite()._sqlite3_file_control(db, zDbName, op, pArg)
