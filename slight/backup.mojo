"""Online Backup API.

This module defines the `Backup` struct, a handle for performing an online
backup of one database connection into another using SQLite's incremental
backup API.

See the official documentation for more information:
- https://www.sqlite.org/backup.html
- https://www.sqlite.org/c3ref/backup_finish.html
"""

from slight.connection import Connection
from slight.error import SqliteError
from slight.result import SqliteResult
from slight.sqlite3.backup import sqlite3_backup
from slight.sqlite3.types import MutExternalPointer
from std.time import sleep


@fieldwise_init
struct Progress(Equatable, ImplicitlyCopyable, Writable):
    """How far a backup has got, passed to a `BackupProgressFn`."""

    var remaining: Int
    """Pages still to copy."""
    var page_count: Int
    """Pages in the source database."""


comptime BackupProgressFn = def(Progress) thin raises -> None
"""Called after each step of `Backup.run_to_completion()` with the backup's progress.

Raising stops the backup, which `run_to_completion` then re-raises.
"""


struct Backup[dest_origin: MutOrigin, source_origin: MutOrigin](
    not Deinitable else "You must call `.finish()` to finish the backup before the `Backup` is destroyed.", Movable
):
    """A handle to an in-progress online backup operation, copying the
    contents of one database connection into another.

    Parameters:
        dest_origin: The mutable origin of the destination connection.
        source_origin: The mutable origin of the source connection.

    #### Note:

    The `Backup` owns the underlying `sqlite3_backup*` and finishes it
    automatically when it goes out of scope. Use `.finish()` to finish the
    backup explicitly and observe any error that occurs while doing so.

    #### Example:

    ```mojo
    from slight import Connection

    def perform_backup(mut source: Connection, mut dest: Connection) raises:
        var backup = source.backup(dest)
        try:
            while backup.step(5):
                pass
        finally:
            backup^.finish()
    ```
    """

    var dest: Pointer[Connection, Self.dest_origin]
    """A pointer to the destination connection."""
    var source: Pointer[Connection, Self.source_origin]
    """A pointer to the source connection."""
    var handle: MutExternalPointer[sqlite3_backup]
    """The underlying backup handle."""

    def __init__(
        out self,
        dest: Pointer[Connection, Self.dest_origin],
        source: Pointer[Connection, Self.source_origin],
        var dest_schema: String = "main",
        var source_schema: String = "main",
    ) raises SqliteError:
        """Initializes a new backup operation.

        Args:
            dest: A pointer to the destination connection.
            source: A pointer to the source connection.
            dest_schema: Name of the destination database schema (e.g. "main").
            source_schema: Name of the source database schema (e.g. "main").

        Raises:
            Error: If the backup operation could not be initialized.
        """
        self.dest = dest
        self.source = source
        self.handle = source[].db.backup_init(dest[].db, dest_schema, source_schema)

    def step(mut self, n_pages: Int = -1) raises SqliteError -> Bool:
        """Copies up to `n_pages` pages from the source database to the
        destination database.

        Args:
            n_pages: The number of pages to copy, or -1 to copy all remaining
                pages in a single call.

        Returns:
            True if more pages remain to be copied, False if the backup is
            complete.

        Raises:
            SqliteError: If the underlying SQLite call fails.
        """
        var rc = self.source[].db.backup_step(self.handle, n_pages)
        if rc == SqliteResult.DONE:
            return False
        elif rc == SqliteResult.OK:
            return True
        else:
            raise self.dest[].decode_error(rc)

    def remaining(self) -> Int:
        """Returns the number of pages still to be backed up.

        Returns:
            The number of pages remaining to be copied, as of the most
            recent call to `step()`.
        """
        return Int(self.source[].db.backup_remaining(self.handle))

    def page_count(self) -> Int:
        """Returns the total number of pages in the source database.

        Returns:
            The total number of pages in the source database, as of the most
            recent call to `step()`.
        """
        return Int(self.source[].db.backup_page_count(self.handle))

    def progress(self) -> Progress:
        """Returns the backup's progress as of the most recent `step()`.

        Returns:
            The pages remaining and the source's page count.
        """
        return Progress(self.remaining(), self.page_count())

    def run_to_completion(
        mut self,
        pages_per_step: Int = 100,
        pause_ms: Int = 250,
        progress: Optional[BackupProgressFn] = None,
    ) raises:
        """Copies the whole database, `pages_per_step` pages at a time.

        Between steps it sleeps for `pause_ms` milliseconds so other connections can use the
        source database, and it waits and retries the same way while the source or destination
        is busy or locked. A write to the source from another connection restarts the copy.
        The backup still needs `finish()` afterwards.

        Args:
            pages_per_step: Pages to copy per step; -1 copies everything in one step.
            pause_ms: Milliseconds to sleep between steps and before retrying.
            progress: Called after each step that copied pages.

        Raises:
            SqliteError: If a step fails other than by the database being busy or locked.
            Error: Whatever `progress` raises.
        """
        while True:
            var rc = self.source[].db.backup_step(self.handle, pages_per_step)
            var primary = rc.primary()
            if rc == SqliteResult.DONE:
                if progress:
                    progress.value()(self.progress())
                return
            elif rc == SqliteResult.OK:
                if progress:
                    progress.value()(self.progress())
            elif primary != SqliteResult.BUSY and primary != SqliteResult.LOCKED:
                raise self.dest[].decode_error(rc)
            if pause_ms > 0:
                sleep(Float64(pause_ms) / 1000.0)

    def finish(deinit self) raises SqliteError:
        """Finishes the backup operation and releases the backup handle.

        Raises:
            SqliteError: If the underlying SQLite call fails.
        """
        var rc = self.source[].db.backup_finish(self.handle)
        self.dest[].raise_if_error(rc)
