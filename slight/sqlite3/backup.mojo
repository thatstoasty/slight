"""Online backup: copying one database into another."""
from slight.sqlite3.api import sqlite
from slight.sqlite3.db import sqlite3_connection
from slight.sqlite3.types import SQLITE_LINK_STATIC, MutExternalPointer
from std.ffi import c_char, c_int, external_call


struct sqlite3_backup(Movable):
    """Online Backup Object.

    The sqlite3_backup object records state information about an ongoing
    online backup operation.

    The sqlite3_backup object is created by a call to `sqlite3_backup_init()` and is destroyed by a call to
    `sqlite3_backup_finish()`."""

    pass


def sqlite3_backup_init(
    pDest: MutPointer[sqlite3_connection, _],
    zDestName: ImmPointer[c_char, _],
    pSource: MutPointer[sqlite3_connection, _],
    zSourceName: ImmPointer[c_char, _],
) -> Optional[MutExternalPointer[sqlite3_backup]]:
    """Initialize A Backup Operation.

    This routine initializes a backup operation to copy the contents of
    one database into another. The backup can proceed incrementally using
    sqlite3_backup_step(). This is useful for creating backups without
    blocking the database for extended periods.

    Args:
        pDest: Destination database connection.
        zDestName: Name of destination database schema (e.g., "main").
        pSource: Source database connection.
        zSourceName: Name of source database schema.

    Returns:
        Backup handle, or None on error.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_backup_init", Optional[MutExternalPointer[sqlite3_backup]]](
            pDest,
            zDestName,
            pSource,
            zSourceName,
        )
    else:
        return sqlite()._sqlite3_backup_init(
            pDest,
            zDestName,
            pSource,
            zSourceName,
        )


def sqlite3_backup_step(p: MutPointer[sqlite3_backup, _], nPage: c_int) -> c_int:
    """Copy Up To nPage Pages.

    This routine copies up to nPage pages from the source database to the
    destination database. If nPage is negative, all remaining pages are
    copied. This routine can be called repeatedly to perform the backup
    incrementally.

    Args:
        p: Backup handle.
        nPage: Number of pages to copy (negative for all remaining).

    Returns:
        SQLITE_OK if complete, SQLITE_DONE if more to do, or error code.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_backup_step", c_int](p, nPage)
    else:
        return sqlite()._sqlite3_backup_step(p, nPage)


def sqlite3_backup_finish(p: MutPointer[sqlite3_backup, _]) -> c_int:
    """Finish A Backup Operation.

    This routine finishes a backup operation and releases all resources
    associated with the backup handle. This routine should be called even
    if the backup fails.

    Args:
        p: Backup handle.

    Returns:
        SQLITE_OK on success, or an error code on failure.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_backup_finish", c_int](p)
    else:
        return sqlite()._sqlite3_backup_finish(p)


def sqlite3_backup_remaining(p: MutPointer[sqlite3_backup, _]) -> c_int:
    """Get Number Of Remaining Pages.

    This routine returns the number of pages still to be backed up at the
    conclusion of the most recent sqlite3_backup_step(). This can be used
    to track backup progress.

    Args:
        p: Backup handle.

    Returns:
        Number of pages remaining to backup.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_backup_remaining", c_int](p)
    else:
        return sqlite()._sqlite3_backup_remaining(p)


def sqlite3_backup_pagecount(p: MutPointer[sqlite3_backup, _]) -> c_int:
    """Get Total Number Of Pages.

    This routine returns the total number of pages in the source database
    at the conclusion of the most recent sqlite3_backup_step(). This can
    be used together with sqlite3_backup_remaining() to calculate backup
    progress.

    Args:
        p: Backup handle.

    Returns:
        Total number of pages in source database.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_backup_pagecount", c_int](p)
    else:
        return sqlite()._sqlite3_backup_pagecount(p)
