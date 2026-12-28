"""Commit, rollback, update, pre-update and WAL hooks, and WAL checkpoints."""
from slight.sqlite3.api import sqlite
from slight.sqlite3.db import sqlite3_connection
from slight.sqlite3.types import SQLITE_LINK_STATIC, CFunctionPointer, FunctionUnavailableError, MutExternalPointer
from slight.sqlite3.value import sqlite3_value
from std.ffi import c_char, c_int, external_call


comptime SQLITE_CHECKPOINT_PASSIVE: c_int = 0
"""SQLITE Checkpoint Mode: Checkpoint as many frames as possible without waiting for readers or writers."""
comptime SQLITE_CHECKPOINT_FULL: c_int = 1
"""SQLITE Checkpoint Mode: Wait for writers, then checkpoint every frame."""
comptime SQLITE_CHECKPOINT_RESTART: c_int = 2
"""SQLITE Checkpoint Mode: Like FULL, but also wait for readers so the next writer restarts the WAL."""
comptime SQLITE_CHECKPOINT_TRUNCATE: c_int = 3
"""SQLITE Checkpoint Mode: Like RESTART, but also truncate the WAL file to zero bytes."""

comptime WALHookCallbackFn = def(
    MutExternalPointer[NoneType],
    MutExternalPointer[sqlite3_connection],
    MutExternalPointer[c_char],
    c_int,
) abi("C") thin -> c_int
"""Callback type for SQLite WAL hook callbacks."""
comptime UpdateHookCallbackFn = def(
    MutExternalPointer[NoneType],
    c_int,
    MutExternalPointer[c_char],
    MutExternalPointer[c_char],
    Int64,
) thin
"""Callback type for SQLite update hook callbacks."""
comptime PreupdateHookCallbackFn = def(
    MutExternalPointer[NoneType],
    MutExternalPointer[sqlite3_connection],
    c_int,
    MutExternalPointer[c_char],
    MutExternalPointer[c_char],
    Int64,
    Int64,
) abi("C") thin
"""Callback type for SQLite pre-update hook callbacks.

Receives the user data pointer, the connection, the operation code, the database name, the
table name, the rowid of the row before the change, and the rowid after the change.
"""

comptime CommitHookCallbackFn = def(MutExternalPointer[NoneType]) abi("C") thin -> c_int
"""Callback type for SQLite commit hook callbacks."""
comptime RollbackHookCallbackFn = def(MutExternalPointer[NoneType]) abi("C") thin
"""Callback type for SQLite rollback hook callbacks."""


def sqlite3_update_hook(
    db: MutPointer[sqlite3_connection, _],
    xCallback: Optional[CFunctionPointer[UpdateHookCallbackFn]],
    pArg: Optional[MutPointer[NoneType, _]],
):
    """Data Change Notification Callbacks.

    This routine registers a callback function with the database connection
    that is invoked whenever a row is updated, inserted, or deleted in a
    rowid table. The callback is invoked before the change is committed.
    The callback receives the operation type (INSERT, UPDATE, or DELETE),
    database name, table name, and rowid of the affected row.

    Passing `None` for `xCallback` unregisters any existing update hook.

    Args:
        db: Database connection handle.
        xCallback: Callback function to invoke on data changes, or `None` to clear.
        pArg: User data pointer passed to callback, or `None`.
    """
    comptime if SQLITE_LINK_STATIC:
        external_call["sqlite3_update_hook", NoneType](db, xCallback, pArg)
    else:
        sqlite()._sqlite3_update_hook(db, xCallback, pArg)


def sqlite3_preupdate_hook(
    db: MutPointer[sqlite3_connection, _],
    xPreUpdate: Optional[CFunctionPointer[PreupdateHookCallbackFn]],
    pArg: Optional[MutPointer[NoneType, _]],
) raises FunctionUnavailableError:
    """The pre-update hook.

    Registers a callback that is invoked before each row is inserted, updated, or deleted,
    in rowid and WITHOUT ROWID tables alike. Only available when SQLite is compiled with
    `SQLITE_ENABLE_PREUPDATE_HOOK`. Passing `None` for `xPreUpdate` unregisters the hook.

    Args:
        db: Database connection handle.
        xPreUpdate: Callback invoked before each change, or `None` to clear.
        pArg: User data pointer passed to the callback, or `None`.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_preupdate_hook`.
    """
    comptime if SQLITE_LINK_STATIC:
        _ = external_call["sqlite3_preupdate_hook", Optional[MutExternalPointer[NoneType]]](db, xPreUpdate, pArg)
    else:
        guard case .some(func) = sqlite()._sqlite3_preupdate_hook else:
            raise FunctionUnavailableError("sqlite3_preupdate_hook")
        _ = func(db, xPreUpdate, pArg)


def sqlite3_preupdate_old(
    db: MutPointer[sqlite3_connection, _],
    iCol: c_int,
    ppValue: MutPointer[MutPointer[sqlite3_value, _], _],
) raises FunctionUnavailableError -> c_int:
    """Reads a column of the row as it was before the change, from inside a pre-update callback.

    Only valid for SQLITE_UPDATE and SQLITE_DELETE changes.

    Args:
        db: Database connection handle.
        iCol: The column index.
        ppValue: OUT: The column value.

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_preupdate_old`.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_preupdate_old", c_int](db, iCol, ppValue)
    else:
        guard case .some(func) = sqlite()._sqlite3_preupdate_old else:
            raise FunctionUnavailableError("sqlite3_preupdate_old")
        return func(db, iCol, ppValue)


def sqlite3_preupdate_new(
    db: MutPointer[sqlite3_connection, _],
    iCol: c_int,
    ppValue: MutPointer[MutPointer[sqlite3_value, _], _],
) raises FunctionUnavailableError -> c_int:
    """Reads a column of the row as it will be after the change, from inside a pre-update callback.

    Only valid for SQLITE_INSERT and SQLITE_UPDATE changes.

    Args:
        db: Database connection handle.
        iCol: The column index.
        ppValue: OUT: The column value.

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_preupdate_new`.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_preupdate_new", c_int](db, iCol, ppValue)
    else:
        guard case .some(func) = sqlite()._sqlite3_preupdate_new else:
            raise FunctionUnavailableError("sqlite3_preupdate_new")
        return func(db, iCol, ppValue)


def sqlite3_preupdate_count(db: MutPointer[sqlite3_connection, _]) raises FunctionUnavailableError -> c_int:
    """Returns the number of columns in the row being changed, from inside a pre-update callback.

    Args:
        db: Database connection handle.

    Returns:
        The number of columns.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_preupdate_count`.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_preupdate_count", c_int](db)
    else:
        guard case .some(func) = sqlite()._sqlite3_preupdate_count else:
            raise FunctionUnavailableError("sqlite3_preupdate_count")
        return func(db)


def sqlite3_preupdate_depth(db: MutPointer[sqlite3_connection, _]) raises FunctionUnavailableError -> c_int:
    """Returns the trigger depth of the change, from inside a pre-update callback.

    0 for a change made directly by a statement, 1 for a change made by a trigger it fired,
    and so on.

    Args:
        db: Database connection handle.

    Returns:
        The trigger depth.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_preupdate_depth`.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_preupdate_depth", c_int](db)
    else:
        guard case .some(func) = sqlite()._sqlite3_preupdate_depth else:
            raise FunctionUnavailableError("sqlite3_preupdate_depth")
        return func(db)


def sqlite3_preupdate_blobwrite(db: MutPointer[sqlite3_connection, _]) raises FunctionUnavailableError -> c_int:
    """Returns the column being written by `sqlite3_blob_write()`, from inside a pre-update callback.

    Args:
        db: Database connection handle.

    Returns:
        The index of the column being written, or -1 if the change was not made through
        `sqlite3_blob_write()`.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_preupdate_blobwrite`.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_preupdate_blobwrite", c_int](db)
    else:
        guard case .some(func) = sqlite()._sqlite3_preupdate_blobwrite else:
            raise FunctionUnavailableError("sqlite3_preupdate_blobwrite")
        return func(db)


def sqlite3_commit_hook(
    db: MutPointer[sqlite3_connection, _],
    xCallback: Optional[CFunctionPointer[CommitHookCallbackFn]],
    pArg: Optional[MutPointer[NoneType, _]],
) -> Optional[MutExternalPointer[NoneType]]:
    """Commit And Rollback Notification Callbacks.

    This routine registers a callback function to be invoked whenever a
    transaction is committed. The callback can return non-zero to convert
    the commit into a rollback. This is useful for implementing custom
    constraints or synchronization logic.

    Passing `None` for `xCallback` unregisters any existing commit hook.

    Args:
        db: Database connection handle.
        xCallback: Callback function invoked before commit, or `None` to clear.
        pArg: User data pointer passed to callback, or `None`.

    Returns:
        Previously registered user data pointer or None if no previous callback was registered.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_commit_hook", Optional[MutExternalPointer[NoneType]]](db, xCallback, pArg)
    else:
        return sqlite()._sqlite3_commit_hook(db, xCallback, pArg)


def sqlite3_rollback_hook(
    db: MutPointer[sqlite3_connection, _],
    xCallback: Optional[CFunctionPointer[RollbackHookCallbackFn]],
    pArg: Optional[MutPointer[NoneType, _]],
) -> Optional[MutExternalPointer[NoneType]]:
    """Commit And Rollback Notification Callbacks.

    This routine registers a callback function to be invoked whenever a
    transaction is rolled back. The callback is invoked after the rollback
    has completed. This is useful for cleanup or logging purposes.

    Passing `None` for `xCallback` unregisters any existing rollback hook.

    Args:
        db: Database connection handle.
        xCallback: Callback function invoked after rollback, or `None` to clear.
        pArg: User data pointer passed to callback, or `None`.

    Returns:
        Previously registered user data pointer or None if no previous callback was registered.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_rollback_hook", Optional[MutExternalPointer[NoneType]]](db, xCallback, pArg)
    else:
        return sqlite()._sqlite3_rollback_hook(db, xCallback, pArg)


def sqlite3_wal_hook(
    db: MutPointer[sqlite3_connection, _],
    xCallback: Optional[CFunctionPointer[WALHookCallbackFn]],
    pArg: Optional[MutPointer[NoneType, _]],
) raises FunctionUnavailableError -> Optional[MutExternalPointer[NoneType]]:
    """Write-Ahead Log Commit Hook.

    This routine registers a callback function that is invoked each time
    data is committed to a write-ahead log (WAL). The callback can be
    used to trigger checkpoints or other actions when the WAL reaches
    a certain size.

    Args:
        db: Database connection handle.
        xCallback: Callback function invoked on WAL commits.
        pArg: User data pointer passed to callback.

    Returns:
        Previously registered user data pointer or None if no previous callback was registered.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_wal_hook`.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_wal_hook", Optional[MutExternalPointer[NoneType]]](db, xCallback, pArg)
    else:
        guard case .some(func) = sqlite()._sqlite3_wal_hook else:
            raise FunctionUnavailableError("sqlite3_wal_hook")
        return func(db, xCallback, pArg)


def sqlite3_wal_autocheckpoint(
    db: MutPointer[sqlite3_connection, _], N: c_int
) raises FunctionUnavailableError -> c_int:
    """Configure Automatic Checkpointing.

    This routine configures automatic checkpointing of the write-ahead log.
    A checkpoint is automatically invoked after N frames have been written
    to the WAL. Setting N to 0 or a negative value disables automatic
    checkpointing.

    Args:
        db: Database connection handle.
        N: Number of WAL frames before automatic checkpoint (0 to disable).

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_wal_autocheckpoint`.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_wal_autocheckpoint", c_int](db, N)
    else:
        guard case .some(func) = sqlite()._sqlite3_wal_autocheckpoint else:
            raise FunctionUnavailableError("sqlite3_wal_autocheckpoint")
        return func(db, N)


def sqlite3_wal_checkpoint(
    db: MutPointer[sqlite3_connection, _], zDb: Optional[ImmPointer[c_char, _]]
) raises FunctionUnavailableError -> c_int:
    """Checkpoint A Database.

    This routine runs a checkpoint operation on database zDb. A checkpoint
    transfers data from the write-ahead log back into the main database
    file. This is equivalent to calling sqlite3_wal_checkpoint_v2() with
    SQLITE_CHECKPOINT_PASSIVE mode.

    Args:
        db: Database connection handle.
        zDb: Name of the database schema to checkpoint (NULL for all).

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_wal_checkpoint`.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_wal_checkpoint", c_int](db, zDb)
    else:
        guard case .some(func) = sqlite()._sqlite3_wal_checkpoint else:
            raise FunctionUnavailableError("sqlite3_wal_checkpoint")
        return func(db, zDb)


def sqlite3_wal_checkpoint_v2(
    db: MutPointer[sqlite3_connection, _],
    zDb: Optional[ImmPointer[c_char, _]],
    eMode: c_int,
    pnLog: MutPointer[c_int, _],
    pnCkpt: MutPointer[c_int, _],
) raises FunctionUnavailableError -> c_int:
    """Checkpoint A Database (Version 2).

    This routine runs a checkpoint operation on database zDb with more
    control over the checkpoint behavior. The eMode parameter specifies
    the checkpoint mode:
    - SQLITE_CHECKPOINT_PASSIVE: Do as much as possible without blocking
    - SQLITE_CHECKPOINT_FULL: Block until checkpoint is complete
    - SQLITE_CHECKPOINT_RESTART: Like FULL, also reset the WAL
    - SQLITE_CHECKPOINT_TRUNCATE: Like RESTART, also truncate the WAL

    The pnLog and pnCkpt parameters receive the total number of frames
    in the WAL and the number of frames checkpointed, respectively.

    Args:
        db: Database connection handle.
        zDb: Name of the database schema to checkpoint (NULL for all).
        eMode: Checkpoint mode (PASSIVE, FULL, RESTART, or TRUNCATE).
        pnLog: OUT: Total frames in WAL after checkpoint (or None).
        pnCkpt: OUT: Frames checkpointed (or None).

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_wal_checkpoint_v2`.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_wal_checkpoint_v2", c_int](
            db,
            zDb,
            eMode,
            pnLog,
            pnCkpt,
        )
    else:
        guard case .some(func) = sqlite()._sqlite3_wal_checkpoint_v2 else:
            raise FunctionUnavailableError("sqlite3_wal_checkpoint_v2")
        return func(
            db,
            zDb,
            eMode,
            pnLog,
            pnCkpt,
        )
