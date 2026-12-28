"""The session extension: recording, combining and applying changesets."""
from slight.sqlite3.api import sqlite
from slight.sqlite3.db import sqlite3_connection
from slight.sqlite3.types import (
    SQLITE_LINK_STATIC,
    CFunctionPointer,
    FunctionUnavailableError,
    ImmExternalPointer,
    MutExternalPointer,
)
from slight.sqlite3.value import sqlite3_value
from std.ffi import c_char, c_int, c_uchar, external_call


comptime SQLITE_SESSION_OBJCONFIG_SIZE: c_int = 1
"""SQLITE Session Object Config: Enables or disables sqlite3session_changeset_size() for the session."""
comptime SQLITE_SESSION_OBJCONFIG_ROWID: c_int = 2
"""SQLITE Session Object Config: Records changes to tables without an explicit PRIMARY KEY using their rowid."""

comptime SQLITE_CHANGESETSTART_INVERT: c_int = 2
"""SQLITE ChangeSet Start Flag: Iterate the changeset as if it had been inverted."""
comptime SQLITE_CHANGESETAPPLY_NOSAVEPOINT: c_int = 1
"""SQLITE ChangeSet Apply Flag: Do not wrap the apply in a savepoint."""
comptime SQLITE_CHANGESETAPPLY_INVERT: c_int = 2
"""SQLITE ChangeSet Apply Flag: Apply the inverse of the changeset."""
comptime SQLITE_CHANGESETAPPLY_IGNORENOOP: c_int = 4
"""SQLITE ChangeSet Apply Flag: Ignore changes that would have no effect."""
comptime SQLITE_CHANGESETAPPLY_FKNOACTION: c_int = 8
"""SQLITE ChangeSet Apply Flag: Treat all foreign key actions as NO ACTION while applying."""
comptime SQLITE_CHANGESET_DATA: c_int = 1
"""SQLITE ChangeSet Conflict Type: The row exists but its values do not match the change's expected original values."""
comptime SQLITE_CHANGESET_NOTFOUND: c_int = 2
"""SQLITE ChangeSet Conflict Type: The row to update or delete does not exist."""
comptime SQLITE_CHANGESET_CONFLICT: c_int = 3
"""SQLITE ChangeSet Conflict Type: An insert would create a row whose primary key already exists."""
comptime SQLITE_CHANGESET_CONSTRAINT: c_int = 4
"""SQLITE ChangeSet Conflict Type: Applying the change would violate a constraint other than the primary key."""
comptime SQLITE_CHANGESET_FOREIGN_KEY: c_int = 5
"""SQLITE ChangeSet Conflict Type: Applying the changeset left foreign key constraint violations."""
comptime SQLITE_CHANGESET_OMIT: c_int = 0
"""SQLITE ChangeSet Conflict Resolution: Skip the conflicting change."""
comptime SQLITE_CHANGESET_REPLACE: c_int = 1
"""SQLITE ChangeSet Conflict Resolution: Replace the existing row with the change."""
comptime SQLITE_CHANGESET_ABORT: c_int = 2
"""SQLITE ChangeSet Conflict Resolution: Abort the apply and roll back any changes made so far."""

comptime SQLITE_SESSION_CONFIG_STRMSIZE: c_int = 1
"""SQLITE Session Config: Sets the chunk size used by the streaming changeset APIs."""


struct sqlite3_session(Movable):
    """A Session Object.

    Records changes made to the tables of a database so they can be packaged as a changeset or
    patchset. Created by `sqlite3session_create()` and destroyed by `sqlite3session_delete()`.
    """

    pass


struct sqlite3_changeset_iter(Movable):
    """An Iterator Over A ChangeSet.

    Created by `sqlite3changeset_start_v2()` and destroyed by `sqlite3changeset_finalize()`.
    Also passed to the conflict handler of `sqlite3changeset_apply_v2()`, which must not finalize it.
    """

    pass


struct sqlite3_changegroup(Movable):
    """A ChangeGroup Object.

    Combines several changesets into one. Created by `sqlite3changegroup_new()` and destroyed by
    `sqlite3changegroup_delete()`.
    """

    pass


comptime SessionTableFilterCallbackFn = def(MutExternalPointer[NoneType], ImmExternalPointer[c_char]) abi(
    "C"
) thin -> c_int
"""Callback type for session table filters and the table filter of `sqlite3changeset_apply_v2()`.

Receives the context pointer and a table name; returns non-zero to include the table.
"""
comptime ChangeSetConflictCallbackFn = def(
    MutExternalPointer[NoneType], c_int, MutExternalPointer[sqlite3_changeset_iter]
) abi("C") thin -> c_int
"""Callback type for the conflict handler of `sqlite3changeset_apply_v2()`.

Receives the context pointer, an `SQLITE_CHANGESET_*` conflict type, and an iterator positioned
on the conflicting change; returns `SQLITE_CHANGESET_OMIT`, `_REPLACE`, or `_ABORT`.
"""


def sqlite3session_create(
    db: MutPointer[sqlite3_connection, _],
    zDb: ImmPointer[c_char, _],
    ppSession: MutPointer[Optional[MutPointer[sqlite3_session, _]], _],
) raises FunctionUnavailableError -> c_int:
    """Create a new session object attached to database `zDb` of a connection.

    Args:
        db: Database connection.
        zDb: Name of the attached database, e.g. `main`.
        ppSession: OUT: The new session object.

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3session_create`.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3session_create", c_int](db, zDb, ppSession)
    else:
        guard case .some(func) = sqlite()._sqlite3session_create else:
            raise FunctionUnavailableError("sqlite3session_create")
        return func(db, zDb, ppSession)


def sqlite3session_delete(
    pSession: MutPointer[sqlite3_session, _],
) raises FunctionUnavailableError:
    """Delete a session object.

    Args:
        pSession: The session object.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3session_delete`.
    """
    comptime if SQLITE_LINK_STATIC:
        _ = external_call["sqlite3session_delete", NoneType](pSession)
    else:
        guard case .some(func) = sqlite()._sqlite3session_delete else:
            raise FunctionUnavailableError("sqlite3session_delete")
        _ = func(pSession)


def sqlite3session_attach(
    pSession: MutPointer[sqlite3_session, _],
    zTab: Optional[ImmPointer[c_char, _]],
) raises FunctionUnavailableError -> c_int:
    """Attach a table to a session, or every table when `zTab` is NULL.

    Args:
        pSession: The session object.
        zTab: Table name, or NULL for all tables.

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3session_attach`.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3session_attach", c_int](pSession, zTab)
    else:
        guard case .some(func) = sqlite()._sqlite3session_attach else:
            raise FunctionUnavailableError("sqlite3session_attach")
        return func(pSession, zTab)


def sqlite3session_enable(
    pSession: MutPointer[sqlite3_session, _],
    bEnable: c_int,
) raises FunctionUnavailableError -> c_int:
    """Enable or disable a session (negative `bEnable` queries).

    Args:
        pSession: The session object.
        bEnable: 1 to enable, 0 to disable, negative to query.

    Returns:
        The session's enabled state after the call.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3session_enable`.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3session_enable", c_int](pSession, bEnable)
    else:
        guard case .some(func) = sqlite()._sqlite3session_enable else:
            raise FunctionUnavailableError("sqlite3session_enable")
        return func(pSession, bEnable)


def sqlite3session_indirect(
    pSession: MutPointer[sqlite3_session, _],
    bIndirect: c_int,
) raises FunctionUnavailableError -> c_int:
    """Set or query a session's indirect flag (negative `bIndirect` queries).

    Args:
        pSession: The session object.
        bIndirect: 1 to set, 0 to clear, negative to query.

    Returns:
        The session's indirect flag after the call.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3session_indirect`.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3session_indirect", c_int](pSession, bIndirect)
    else:
        guard case .some(func) = sqlite()._sqlite3session_indirect else:
            raise FunctionUnavailableError("sqlite3session_indirect")
        return func(pSession, bIndirect)


def sqlite3session_isempty(
    pSession: MutPointer[sqlite3_session, _],
) raises FunctionUnavailableError -> c_int:
    """Test whether a session has recorded any changes.

    Args:
        pSession: The session object.

    Returns:
        Non-zero if the session has recorded no changes.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3session_isempty`.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3session_isempty", c_int](pSession)
    else:
        guard case .some(func) = sqlite()._sqlite3session_isempty else:
            raise FunctionUnavailableError("sqlite3session_isempty")
        return func(pSession)


def sqlite3session_changeset(
    pSession: MutPointer[sqlite3_session, _],
    pnChangeSet: MutPointer[c_int, _],
    ppChangeSet: MutPointer[Optional[MutPointer[NoneType, _]], _],
) raises FunctionUnavailableError -> c_int:
    """Generate a changeset from a session.

    Args:
        pSession: The session object.
        pnChangeSet: OUT: Size of the changeset in bytes.
        ppChangeSet: OUT: The changeset, allocated with `sqlite3_malloc`.

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3session_changeset`.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3session_changeset", c_int](pSession, pnChangeSet, ppChangeSet)
    else:
        guard case .some(func) = sqlite()._sqlite3session_changeset else:
            raise FunctionUnavailableError("sqlite3session_changeset")
        return func(pSession, pnChangeSet, ppChangeSet)


def sqlite3session_patchset(
    pSession: MutPointer[sqlite3_session, _],
    pnPatchset: MutPointer[c_int, _],
    ppPatchset: MutPointer[Optional[MutPointer[NoneType, _]], _],
) raises FunctionUnavailableError -> c_int:
    """Generate a patchset from a session.

    Args:
        pSession: The session object.
        pnPatchset: OUT: Size of the patchset in bytes.
        ppPatchset: OUT: The patchset, allocated with `sqlite3_malloc`.

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3session_patchset`.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3session_patchset", c_int](pSession, pnPatchset, ppPatchset)
    else:
        guard case .some(func) = sqlite()._sqlite3session_patchset else:
            raise FunctionUnavailableError("sqlite3session_patchset")
        return func(pSession, pnPatchset, ppPatchset)


def sqlite3session_diff(
    pSession: MutPointer[sqlite3_session, _],
    zFromDb: ImmPointer[c_char, _],
    zTbl: ImmPointer[c_char, _],
    pzErrMsg: MutPointer[Optional[MutPointer[c_char, _]], _],
) raises FunctionUnavailableError -> c_int:
    """Load the differences between a table and the same table in another attached database into a session.

    Args:
        pSession: The session object.
        zFromDb: Name of the database to compare against.
        zTbl: Name of the table.
        pzErrMsg: OUT: Error message allocated with `sqlite3_malloc`, if any.

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3session_diff`.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3session_diff", c_int](pSession, zFromDb, zTbl, pzErrMsg)
    else:
        guard case .some(func) = sqlite()._sqlite3session_diff else:
            raise FunctionUnavailableError("sqlite3session_diff")
        return func(pSession, zFromDb, zTbl, pzErrMsg)


def sqlite3session_table_filter(
    pSession: MutPointer[sqlite3_session, _],
    xFilter: Optional[CFunctionPointer[SessionTableFilterCallbackFn]],
    pCtx: Optional[MutPointer[NoneType, _]],
) raises FunctionUnavailableError:
    """Set a table filter on a session.

    Args:
        pSession: The session object.
        xFilter: Filter callback, or NULL to clear.
        pCtx: Context pointer passed to the filter.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3session_table_filter`.
    """
    comptime if SQLITE_LINK_STATIC:
        _ = external_call["sqlite3session_table_filter", NoneType](pSession, xFilter, pCtx)
    else:
        guard case .some(func) = sqlite()._sqlite3session_table_filter else:
            raise FunctionUnavailableError("sqlite3session_table_filter")
        _ = func(pSession, xFilter, pCtx)


def sqlite3session_object_config(
    pSession: MutPointer[sqlite3_session, _],
    op: c_int,
    pArg: MutPointer[c_int, _],
) raises FunctionUnavailableError -> c_int:
    """Configure a session object.

    Args:
        pSession: The session object.
        op: An `SQLITE_SESSION_OBJCONFIG_*` option.
        pArg: IN/OUT: The value to set (negative queries); receives the current value.

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3session_object_config`.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3session_object_config", c_int](pSession, op, pArg)
    else:
        guard case .some(func) = sqlite()._sqlite3session_object_config else:
            raise FunctionUnavailableError("sqlite3session_object_config")
        return func(pSession, op, pArg)


def sqlite3session_changeset_size(
    pSession: MutPointer[sqlite3_session, _],
) raises FunctionUnavailableError -> Int64:
    """Return the size of the changeset a session would produce.

    Args:
        pSession: The session object.

    Returns:
        The size in bytes, or 0 if size tracking is disabled.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3session_changeset_size`.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3session_changeset_size", Int64](pSession)
    else:
        guard case .some(func) = sqlite()._sqlite3session_changeset_size else:
            raise FunctionUnavailableError("sqlite3session_changeset_size")
        return func(pSession)


def sqlite3session_memory_used(
    pSession: MutPointer[sqlite3_session, _],
) raises FunctionUnavailableError -> Int64:
    """Return the heap memory used by a session.

    Args:
        pSession: The session object.

    Returns:
        The number of bytes used.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3session_memory_used`.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3session_memory_used", Int64](pSession)
    else:
        guard case .some(func) = sqlite()._sqlite3session_memory_used else:
            raise FunctionUnavailableError("sqlite3session_memory_used")
        return func(pSession)


def sqlite3changeset_start_v2(
    pp: MutPointer[Optional[MutPointer[sqlite3_changeset_iter, _]], _],
    nChangeSet: c_int,
    pChangeSet: MutPointer[NoneType, _],
    flags: c_int,
) raises FunctionUnavailableError -> c_int:
    """Create an iterator over a changeset.

    Args:
        pp: OUT: The new iterator.
        nChangeSet: Size of the changeset in bytes.
        pChangeSet: The changeset.
        flags: `SQLITE_CHANGESETSTART_*` flags.

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3changeset_start_v2`.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3changeset_start_v2", c_int](pp, nChangeSet, pChangeSet, flags)
    else:
        guard case .some(func) = sqlite()._sqlite3changeset_start_v2 else:
            raise FunctionUnavailableError("sqlite3changeset_start_v2")
        return func(pp, nChangeSet, pChangeSet, flags)


def sqlite3changeset_next(
    pIter: MutPointer[sqlite3_changeset_iter, _],
) raises FunctionUnavailableError -> c_int:
    """Advance a changeset iterator.

    Args:
        pIter: The changeset iterator.

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3changeset_next`.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3changeset_next", c_int](pIter)
    else:
        guard case .some(func) = sqlite()._sqlite3changeset_next else:
            raise FunctionUnavailableError("sqlite3changeset_next")
        return func(pIter)


def sqlite3changeset_op(
    pIter: MutPointer[sqlite3_changeset_iter, _],
    pzTab: MutPointer[Optional[MutPointer[c_char, _]], _],
    pnCol: MutPointer[c_int, _],
    pOp: MutPointer[c_int, _],
    pbIndirect: MutPointer[c_int, _],
) raises FunctionUnavailableError -> c_int:
    """Read the current change's table, column count, operation, and indirect flag.

    Args:
        pIter: The changeset iterator.
        pzTab: OUT: Table name.
        pnCol: OUT: Number of columns.
        pOp: OUT: SQLITE_INSERT, SQLITE_UPDATE, or SQLITE_DELETE.
        pbIndirect: OUT: Non-zero for an indirect change.

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3changeset_op`.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3changeset_op", c_int](pIter, pzTab, pnCol, pOp, pbIndirect)
    else:
        guard case .some(func) = sqlite()._sqlite3changeset_op else:
            raise FunctionUnavailableError("sqlite3changeset_op")
        return func(pIter, pzTab, pnCol, pOp, pbIndirect)


def sqlite3changeset_pk(
    pIter: MutPointer[sqlite3_changeset_iter, _],
    pabPK: MutPointer[Optional[MutPointer[c_uchar, _]], _],
    pnCol: MutPointer[c_int, _],
) raises FunctionUnavailableError -> c_int:
    """Read which columns of the current change's table form its primary key.

    Args:
        pIter: The changeset iterator.
        pabPK: OUT: One flag per column, non-zero for primary key columns.
        pnCol: OUT: Number of columns.

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3changeset_pk`.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3changeset_pk", c_int](pIter, pabPK, pnCol)
    else:
        guard case .some(func) = sqlite()._sqlite3changeset_pk else:
            raise FunctionUnavailableError("sqlite3changeset_pk")
        return func(pIter, pabPK, pnCol)


def sqlite3changeset_old(
    pIter: MutPointer[sqlite3_changeset_iter, _],
    iVal: c_int,
    ppValue: MutPointer[Optional[MutPointer[sqlite3_value, _]], _],
) raises FunctionUnavailableError -> c_int:
    """Read a column value of the row before the change.

    Args:
        pIter: The changeset iterator.
        iVal: Column index.
        ppValue: OUT: The value, or NULL if it is not part of the change.

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3changeset_old`.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3changeset_old", c_int](pIter, iVal, ppValue)
    else:
        guard case .some(func) = sqlite()._sqlite3changeset_old else:
            raise FunctionUnavailableError("sqlite3changeset_old")
        return func(pIter, iVal, ppValue)


def sqlite3changeset_new(
    pIter: MutPointer[sqlite3_changeset_iter, _],
    iVal: c_int,
    ppValue: MutPointer[Optional[MutPointer[sqlite3_value, _]], _],
) raises FunctionUnavailableError -> c_int:
    """Read a column value of the row after the change.

    Args:
        pIter: The changeset iterator.
        iVal: Column index.
        ppValue: OUT: The value, or NULL if it is not part of the change.

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3changeset_new`.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3changeset_new", c_int](pIter, iVal, ppValue)
    else:
        guard case .some(func) = sqlite()._sqlite3changeset_new else:
            raise FunctionUnavailableError("sqlite3changeset_new")
        return func(pIter, iVal, ppValue)


def sqlite3changeset_conflict(
    pIter: MutPointer[sqlite3_changeset_iter, _],
    iVal: c_int,
    ppValue: MutPointer[Optional[MutPointer[sqlite3_value, _]], _],
) raises FunctionUnavailableError -> c_int:
    """Read a column value of the conflicting row in the database, from inside a conflict handler.

    Args:
        pIter: The changeset iterator.
        iVal: Column index.
        ppValue: OUT: The value, or NULL if it is not part of the change.

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3changeset_conflict`.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3changeset_conflict", c_int](pIter, iVal, ppValue)
    else:
        guard case .some(func) = sqlite()._sqlite3changeset_conflict else:
            raise FunctionUnavailableError("sqlite3changeset_conflict")
        return func(pIter, iVal, ppValue)


def sqlite3changeset_fk_conflicts(
    pIter: MutPointer[sqlite3_changeset_iter, _],
    pnOut: MutPointer[c_int, _],
) raises FunctionUnavailableError -> c_int:
    """Read the number of foreign key violations, from inside a SQLITE_CHANGESET_FOREIGN_KEY conflict handler.

    Args:
        pIter: The changeset iterator.
        pnOut: OUT: Number of violations.

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3changeset_fk_conflicts`.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3changeset_fk_conflicts", c_int](pIter, pnOut)
    else:
        guard case .some(func) = sqlite()._sqlite3changeset_fk_conflicts else:
            raise FunctionUnavailableError("sqlite3changeset_fk_conflicts")
        return func(pIter, pnOut)


def sqlite3changeset_finalize(
    pIter: MutPointer[sqlite3_changeset_iter, _],
) raises FunctionUnavailableError -> c_int:
    """Finalize a changeset iterator.

    Args:
        pIter: The changeset iterator.

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3changeset_finalize`.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3changeset_finalize", c_int](pIter)
    else:
        guard case .some(func) = sqlite()._sqlite3changeset_finalize else:
            raise FunctionUnavailableError("sqlite3changeset_finalize")
        return func(pIter)


def sqlite3changeset_invert(
    nIn: c_int,
    pIn: ImmPointer[NoneType, _],
    pnOut: MutPointer[c_int, _],
    ppOut: MutPointer[Optional[MutPointer[NoneType, _]], _],
) raises FunctionUnavailableError -> c_int:
    """Invert a changeset.

    Args:
        nIn: Size of the input changeset in bytes.
        pIn: The input changeset.
        pnOut: OUT: Size of the inverted changeset.
        ppOut: OUT: The inverted changeset, allocated with `sqlite3_malloc`.

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3changeset_invert`.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3changeset_invert", c_int](nIn, pIn, pnOut, ppOut)
    else:
        guard case .some(func) = sqlite()._sqlite3changeset_invert else:
            raise FunctionUnavailableError("sqlite3changeset_invert")
        return func(nIn, pIn, pnOut, ppOut)


def sqlite3changeset_concat(
    nA: c_int,
    pA: MutPointer[NoneType, _],
    nB: c_int,
    pB: MutPointer[NoneType, _],
    pnOut: MutPointer[c_int, _],
    ppOut: MutPointer[Optional[MutPointer[NoneType, _]], _],
) raises FunctionUnavailableError -> c_int:
    """Concatenate two changesets.

    Args:
        nA: Size of the first changeset.
        pA: The first changeset.
        nB: Size of the second changeset.
        pB: The second changeset.
        pnOut: OUT: Size of the result.
        ppOut: OUT: The result, allocated with `sqlite3_malloc`.

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3changeset_concat`.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3changeset_concat", c_int](nA, pA, nB, pB, pnOut, ppOut)
    else:
        guard case .some(func) = sqlite()._sqlite3changeset_concat else:
            raise FunctionUnavailableError("sqlite3changeset_concat")
        return func(nA, pA, nB, pB, pnOut, ppOut)


def sqlite3changegroup_new(
    pp: MutPointer[Optional[MutPointer[sqlite3_changegroup, _]], _],
) raises FunctionUnavailableError -> c_int:
    """Create a new changegroup.

    Args:
        pp: OUT: The new changegroup.

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3changegroup_new`.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3changegroup_new", c_int](pp)
    else:
        guard case .some(func) = sqlite()._sqlite3changegroup_new else:
            raise FunctionUnavailableError("sqlite3changegroup_new")
        return func(pp)


def sqlite3changegroup_add(
    pGrp: MutPointer[sqlite3_changegroup, _],
    nData: c_int,
    pData: MutPointer[NoneType, _],
) raises FunctionUnavailableError -> c_int:
    """Add a changeset to a changegroup.

    Args:
        pGrp: The changegroup.
        nData: Size of the changeset in bytes.
        pData: The changeset.

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3changegroup_add`.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3changegroup_add", c_int](pGrp, nData, pData)
    else:
        guard case .some(func) = sqlite()._sqlite3changegroup_add else:
            raise FunctionUnavailableError("sqlite3changegroup_add")
        return func(pGrp, nData, pData)


def sqlite3changegroup_output(
    pGrp: MutPointer[sqlite3_changegroup, _],
    pnData: MutPointer[c_int, _],
    ppData: MutPointer[Optional[MutPointer[NoneType, _]], _],
) raises FunctionUnavailableError -> c_int:
    """Produce a changeset from a changegroup.

    Args:
        pGrp: The changegroup.
        pnData: OUT: Size of the changeset.
        ppData: OUT: The changeset, allocated with `sqlite3_malloc`.

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3changegroup_output`.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3changegroup_output", c_int](pGrp, pnData, ppData)
    else:
        guard case .some(func) = sqlite()._sqlite3changegroup_output else:
            raise FunctionUnavailableError("sqlite3changegroup_output")
        return func(pGrp, pnData, ppData)


def sqlite3changegroup_delete(
    pGrp: MutPointer[sqlite3_changegroup, _],
) raises FunctionUnavailableError:
    """Delete a changegroup.

    Args:
        pGrp: The changegroup.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3changegroup_delete`.
    """
    comptime if SQLITE_LINK_STATIC:
        _ = external_call["sqlite3changegroup_delete", NoneType](pGrp)
    else:
        guard case .some(func) = sqlite()._sqlite3changegroup_delete else:
            raise FunctionUnavailableError("sqlite3changegroup_delete")
        _ = func(pGrp)


def sqlite3changeset_apply_v2(
    db: MutPointer[sqlite3_connection, _],
    nChangeSet: c_int,
    pChangeSet: ImmPointer[NoneType, _],
    xFilter: Optional[CFunctionPointer[SessionTableFilterCallbackFn]],
    xConflict: Optional[CFunctionPointer[ChangeSetConflictCallbackFn]],
    pCtx: Optional[MutPointer[NoneType, _]],
    ppRebase: Optional[MutPointer[NoneType, _]],
    pnRebase: Optional[MutPointer[NoneType, _]],
    flags: c_int,
) raises FunctionUnavailableError -> c_int:
    """Apply a changeset to a database.

    Args:
        db: Database connection.
        nChangeSet: Size of the changeset in bytes.
        pChangeSet: The changeset.
        xFilter: Table filter callback, or NULL for all tables.
        xConflict: Conflict handler.
        pCtx: Context pointer passed to both callbacks.
        ppRebase: OUT: Rebase buffer, or NULL to not collect one.
        pnRebase: OUT: Rebase buffer size, or NULL.
        flags: `SQLITE_CHANGESETAPPLY_*` flags.

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3changeset_apply_v2`.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3changeset_apply_v2", c_int](
            db, nChangeSet, pChangeSet, xFilter, xConflict, pCtx, ppRebase, pnRebase, flags
        )
    else:
        guard case .some(func) = sqlite()._sqlite3changeset_apply_v2 else:
            raise FunctionUnavailableError("sqlite3changeset_apply_v2")
        return func(db, nChangeSet, pChangeSet, xFilter, xConflict, pCtx, ppRebase, pnRebase, flags)
