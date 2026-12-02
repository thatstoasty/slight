"""Runtime limits."""
from slight.connection import Connection
from slight.error import SlightError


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
