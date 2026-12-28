"""Defining collating sequences."""
from slight.sqlite3.api import sqlite
from slight.sqlite3.db import sqlite3_connection
from slight.sqlite3.types import SQLITE_LINK_STATIC, CFunctionPointer, ImmExternalPointer, MutExternalPointer
from slight.sqlite3.value import ResultDestructorFn
from std.ffi import c_char, c_int, external_call


comptime CollationCompareCallbackFn = def(
    MutExternalPointer[NoneType],
    c_int,
    ImmExternalPointer[NoneType],
    c_int,
    ImmExternalPointer[NoneType],
) abi("C") thin -> c_int
"""Callback type for SQLite collation compare callbacks."""
comptime CollationNeededCallbackFn = def(
    MutExternalPointer[NoneType],
    MutExternalPointer[sqlite3_connection],
    c_int,
    ImmExternalPointer[c_char],
) abi("C") thin
"""Callback type for SQLite unknown collation needed callbacks."""


def sqlite3_create_collation_v2(
    db: MutPointer[sqlite3_connection, _],
    zName: ImmPointer[c_char, _],
    eTextRep: c_int,
    pArg: Optional[MutPointer[NoneType, _]],
    xCompare: Optional[CFunctionPointer[CollationCompareCallbackFn]],
    destructor_callback: ResultDestructorFn,
) -> c_int:
    """Define New Collating Sequences.

    This routine adds, removes, or modifies a collating sequence. The
    collating sequence is named by zName and must be specified using UTF-8,
    UTF-16LE, or UTF-16BE encoding. The eTextRep parameter specifies the
    encoding and determines which strings the comparison function will receive.

    The xCompare callback performs the actual comparison. The destructor_callback callback
    is invoked when the collating sequence is deleted, allowing cleanup of
    any resources.

    Args:
        db: Database connection handle.
        zName: Name of the collating sequence.
        eTextRep: Text encoding (SQLITE_UTF8, SQLITE_UTF16LE, or SQLITE_UTF16BE).
        pArg: User data pointer passed to xCompare callback.
        xCompare: Comparison function callback.
        destructor_callback: Destructor for pArg when collation is deleted.

    Returns:
        SQLITE_OK on success, or an error code on failure.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_create_collation_v2", c_int](
            db,
            zName,
            eTextRep,
            pArg,
            xCompare,
            destructor_callback,
        )
    else:
        return sqlite()._sqlite3_create_collation_v2(
            db,
            zName,
            eTextRep,
            pArg,
            xCompare,
            destructor_callback,
        )


def sqlite3_collation_needed(
    db: MutPointer[sqlite3_connection, _],
    pArg: Optional[MutPointer[NoneType, _]],
    callback: Optional[CFunctionPointer[CollationNeededCallbackFn]],
) -> c_int:
    """Collation Needed Callbacks.

    This routine registers a callback function that is invoked whenever an
    unknown collating sequence is encountered. The callback can then create
    the required collating sequence using sqlite3_create_collation(). This
    allows applications to provide collating sequences on demand rather than
    pre-registering all possible collations.

    Args:
        db: Database connection handle.
        pArg: User data pointer passed to callback.
        callback: Function to call when an unknown collation is needed.

    Returns:
        SQLITE_OK on success, or an error code on failure.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_collation_needed", c_int](db, pArg, callback)
    else:
        return sqlite()._sqlite3_collation_needed(db, pArg, callback)
