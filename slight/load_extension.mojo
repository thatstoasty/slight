"""Runtime limits."""
from slight.connection import Connection
from slight.error import SlightError, SqliteError
from slight.result import SqliteResult
from slight.sqlite3.extension import (
    ExtensionEntrypointCallbackFn,
    sqlite3_auto_extension,
    sqlite3_cancel_auto_extension,
    sqlite3_reset_auto_extension,
)


@fieldwise_init
struct ExtensionLoadGuard[conn: MutOrigin](
    not Deinitable else "You must call `disable_extension_loading` to explicitly destroy this guard."
):
    """Temporarily enables extension loading on a connection, and provides a guard to disable it.

    Parameters:
        conn: The origin of the connection this guard is enabling extension loading on.
    """

    var connection: Pointer[Connection, Self.conn]
    """Pointer to a SQLite connection."""

    def disable_extension_loading(deinit self) raises SlightError:
        """Disables extension loading on the associated connection.

        This MUST be called at some point to disable extension loading.

        Raises:
            SqliteError: If disabling extension loading fails.
            FunctionUnavailableError: If the loaded libsqlite3 does not provide `sqlite3_enable_load_extension`.
        """
        self.connection[].disable_extension_loading()


def register_auto_extension(entry_point: ExtensionEntrypointCallbackFn) raises SlightError:
    """Runs `entry_point` on every database connection opened from now on, in this process.

    `entry_point` is a C-ABI extension entry point,
    `def(db, pz_err_msg, api) abi("C") -> c_int`. Returning an error code makes opening the
    connection fail. Registering the same entry point again has no effect. This is process-wide:
    it applies to connections opened anywhere, so undo it with `cancel_auto_extension` or
    `reset_auto_extension`.

    Args:
        entry_point: The extension entry point.

    Raises:
        SqliteError: If SQLite can't register it (e.g. out of memory).
    """
    var rc = sqlite3_auto_extension(entry_point)
    if rc != SqliteResult.OK:
        raise SqliteError(rc, String("sqlite3_auto_extension failed"))


def cancel_auto_extension(entry_point: ExtensionEntrypointCallbackFn) -> Bool:
    """Stops running an entry point registered with `register_auto_extension` on new connections.

    Args:
        entry_point: The entry point that was registered.

    Returns:
        True if it was registered.
    """
    return sqlite3_cancel_auto_extension(entry_point) == 1


def reset_auto_extension():
    """Unregisters every entry point registered with `register_auto_extension`."""
    _ = sqlite3_reset_auto_extension()
