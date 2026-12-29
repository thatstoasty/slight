"""Authorizer callback.

This module provides the Mojo-facing callback type, action/result enums,
and C-ABI trampoline used to bridge a user-defined Mojo function to the
SQLite `sqlite3_set_authorizer()` API.

The primary entry points are `Connection.register_authorizer()` and
`Connection.clear_authorizer()`.

See:
- https://www.sqlite.org/c3ref/set_authorizer.html
- https://www.sqlite.org/c3ref/c_alter_table.html
"""

from slight.sqlite3.types import ImmExternalPointer, ImmExternalStringSpan, MutExternalPointer
from std.ffi import CStringSpan, c_char, c_int


# ── Authorizer action codes ─────────────────────────────────────────────


@fieldwise_init
struct AuthAction(Equatable, TrivialRegisterPassable, Writable):
    """Action codes passed to the authorizer callback, describing the kind
    of access being checked during statement preparation.

    The meaning of the callback's subject arguments depends on the action; see
    https://www.sqlite.org/c3ref/c_alter_table.html. Codes added by newer
    SQLite versions can still be matched by comparing `.value` directly.
    """

    var value: Int32
    """Internal enum value."""

    comptime create_index = Self(1)
    """`SQLITE_CREATE_INDEX`: An index is being created."""
    comptime create_table = Self(2)
    """`SQLITE_CREATE_TABLE`: A table is being created."""
    comptime create_temp_index = Self(3)
    """`SQLITE_CREATE_TEMP_INDEX`: An index on a temporary table is being created."""
    comptime create_temp_table = Self(4)
    """`SQLITE_CREATE_TEMP_TABLE`: A temporary table is being created."""
    comptime create_temp_trigger = Self(5)
    """`SQLITE_CREATE_TEMP_TRIGGER`: A temporary trigger is being created."""
    comptime create_temp_view = Self(6)
    """`SQLITE_CREATE_TEMP_VIEW`: A temporary view is being created."""
    comptime create_trigger = Self(7)
    """`SQLITE_CREATE_TRIGGER`: A trigger is being created."""
    comptime create_view = Self(8)
    """`SQLITE_CREATE_VIEW`: A view is being created."""
    comptime delete = Self(9)
    """`SQLITE_DELETE`: A `DELETE` statement is being prepared."""
    comptime drop_index = Self(10)
    """`SQLITE_DROP_INDEX`: An index is being dropped."""
    comptime drop_table = Self(11)
    """`SQLITE_DROP_TABLE`: A table is being dropped."""
    comptime drop_temp_index = Self(12)
    """`SQLITE_DROP_TEMP_INDEX`: An index on a temporary table is being dropped."""
    comptime drop_temp_table = Self(13)
    """`SQLITE_DROP_TEMP_TABLE`: A temporary table is being dropped."""
    comptime drop_temp_trigger = Self(14)
    """`SQLITE_DROP_TEMP_TRIGGER`: A temporary trigger is being dropped."""
    comptime drop_temp_view = Self(15)
    """`SQLITE_DROP_TEMP_VIEW`: A temporary view is being dropped."""
    comptime drop_trigger = Self(16)
    """`SQLITE_DROP_TRIGGER`: A trigger is being dropped."""
    comptime drop_view = Self(17)
    """`SQLITE_DROP_VIEW`: A view is being dropped."""
    comptime insert = Self(18)
    """`SQLITE_INSERT`: An `INSERT` statement is being prepared."""
    comptime pragma = Self(19)
    """`SQLITE_PRAGMA`: A `PRAGMA` statement is being prepared."""
    comptime read = Self(20)
    """`SQLITE_READ`: A column is being read."""
    comptime select = Self(21)
    """`SQLITE_SELECT`: A `SELECT` statement is being prepared."""
    comptime transaction = Self(22)
    """`SQLITE_TRANSACTION`: A transaction operation is being prepared."""
    comptime update = Self(23)
    """`SQLITE_UPDATE`: An `UPDATE` statement is being prepared."""
    comptime attach = Self(24)
    """`SQLITE_ATTACH`: A database is being attached."""
    comptime detach = Self(25)
    """`SQLITE_DETACH`: A database is being detached."""
    comptime alter_table = Self(26)
    """`SQLITE_ALTER_TABLE`: A table is being altered."""
    comptime reindex = Self(27)
    """`SQLITE_REINDEX`: An index is being rebuilt."""
    comptime analyze = Self(28)
    """`SQLITE_ANALYZE`: A table is being analyzed."""
    comptime create_vtable = Self(29)
    """`SQLITE_CREATE_VTABLE`: A virtual table is being created."""
    comptime drop_vtable = Self(30)
    """`SQLITE_DROP_VTABLE`: A virtual table is being dropped."""
    comptime function = Self(31)
    """`SQLITE_FUNCTION`: A function is being invoked."""
    comptime savepoint = Self(32)
    """`SQLITE_SAVEPOINT`: A savepoint operation is being prepared."""
    comptime recursive = Self(33)
    """`SQLITE_RECURSIVE`: A recursive query is being prepared."""


# ── Authorizer result codes ─────────────────────────────────────────────


@fieldwise_init
struct AuthResult(Equatable, TrivialRegisterPassable, Writable):
    """Result codes returned by an authorizer callback."""

    var value: Int32
    """Internal enum value."""

    comptime ok = Self(0)
    """`SQLITE_OK`: Allow the action."""
    comptime deny = Self(1)
    """`SQLITE_DENY`: Abort the SQL statement with an error."""
    comptime ignore = Self(2)
    """`SQLITE_IGNORE`: Disallow the specific action but allow the SQL
    statement to continue (e.g. treat a denied column read as NULL)."""


# ── Callback type ────────────────────────────────────────────────────────


comptime AuthorizerFn = def(
    AuthAction,
    Optional[ImmExternalStringSpan],
    Optional[ImmExternalStringSpan],
    Optional[ImmExternalStringSpan],
    Optional[ImmExternalStringSpan],
) thin -> AuthResult
"""User-provided authorizer callback type for `Connection.register_authorizer()`.

Invoked during statement preparation for each action that requires
authorization. Receives the action code and up to two subject arguments,
the database name, and (for triggers/views) the name of the trigger or
view responsible for the access — any of which may be `None` depending on
the action. Returns an `AuthResult` deciding whether to allow, deny, or
ignore the action.
"""


# ── C-compatible callback ────────────────────────────────────────────────


def _to_string_span(ptr: Optional[ImmExternalPointer[c_char]]) -> Optional[ImmExternalStringSpan]:
    """Decode a possibly-NULL `const char*` into an `Optional[StringSpan]`.

    Args:
        ptr: The pointer to decode.

    Returns:
        `None` if `ptr` is NULL, otherwise the decoded `StringSpan`.
    """
    guard case .some(p) = ptr else:
        return None
    return StringSpan(unsafe_from_utf8=CStringSpan(unsafe_from_ptr=p))


def _authorizer_callback(
    ctx: MutExternalPointer[NoneType],
    action: c_int,
    arg1: Optional[ImmExternalPointer[c_char]],
    arg2: Optional[ImmExternalPointer[c_char]],
    db_name: Optional[ImmExternalPointer[c_char]],
    trigger_or_view: Optional[ImmExternalPointer[c_char]],
) abi("C") -> c_int:
    """C-compatible callback for `sqlite3_set_authorizer`.

    Reconstructs the user's `AuthorizerFn` from the `ctx` void pointer,
    decodes the (possibly-NULL) string arguments, and invokes it.

    Args:
        ctx: Void pointer whose address value IS the `AuthorizerFn` pointer.
        action: The action code being authorized.
        arg1: First subject argument (meaning depends on `action`), or NULL.
        arg2: Second subject argument (meaning depends on `action`), or NULL.
        db_name: Name of the database being accessed, or NULL.
        trigger_or_view: Name of the trigger or view responsible for the
            access, or NULL if the access is a direct result of top-level SQL.

    Returns:
        One of `AuthResult.ok`, `AuthResult.deny`, or `AuthResult.ignore`.
    """
    # `clear_authorizer` fully unregisters via `sqlite3_set_authorizer(db, NULL,
    # NULL)`, so SQLite never invokes this trampoline once cleared; `ctx` is
    # always a live callback.
    var fn_as_int = Int(ctx)
    var callback = Pointer(to=fn_as_int).unsafe_bitcast[AuthorizerFn]()[]
    var result = callback(
        AuthAction(action),
        _to_string_span(arg1),
        _to_string_span(arg2),
        _to_string_span(db_name),
        _to_string_span(trigger_or_view),
    )
    return result.value
