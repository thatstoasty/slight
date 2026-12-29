"""Flag option enums."""
from slight.sqlite3.flag import (
    SQLITE_OPEN_AUTOPROXY,
    SQLITE_OPEN_CREATE,
    SQLITE_OPEN_DELETEONCLOSE,
    SQLITE_OPEN_EXCLUSIVE,
    SQLITE_OPEN_EXRESCODE,
    SQLITE_OPEN_FULLMUTEX,
    SQLITE_OPEN_MAIN_DB,
    SQLITE_OPEN_MAIN_JOURNAL,
    SQLITE_OPEN_MEMORY,
    SQLITE_OPEN_NOFOLLOW,
    SQLITE_OPEN_NOMUTEX,
    SQLITE_OPEN_PRIVATECACHE,
    SQLITE_OPEN_READONLY,
    SQLITE_OPEN_READWRITE,
    SQLITE_OPEN_SHAREDCACHE,
    SQLITE_OPEN_SUBJOURNAL,
    SQLITE_OPEN_SUPER_JOURNAL,
    SQLITE_OPEN_TEMP_DB,
    SQLITE_OPEN_TEMP_JOURNAL,
    SQLITE_OPEN_TRANSIENT_DB,
    SQLITE_OPEN_URI,
    SQLITE_OPEN_WAL,
)


@fieldwise_init
struct PrepFlag(TrivialRegisterPassable, Writable):
    """Flags for preparing a SQLite statement."""

    var value: UInt32
    """The integer value of the flags."""
    comptime none = Self(0x00)
    """No flags enabled."""
    comptime prepare_persistent = Self(0x01)
    """A hint to the query planner that the prepared statement will be retained for a long time and probably reused many times."""
    comptime prepare_no_vtab = Self(0x04)
    """Causes the SQL compiler to return an error (error code SQLITE_ERROR) if the statement uses any virtual tables."""
    comptime prepare_dont_log = Self(0x10)
    """Prevents SQL compiler errors from being sent to the error log."""

    def __or__(self, other: Self) -> Self:
        """Combines two PrepFlags using a bitwise OR operation.

        This allows multiple flags to be set at once when preparing a SQLite statement.

        Args:
            other: The second PrepFlag to combine with the first.

        Returns:
            A new PrepFlag that is the result of combining the two flags with a bitwise OR operation.
        """
        return Self(self.value | other.value)


@fieldwise_init
struct OpenFlag(TrivialRegisterPassable, Writable):
    """Flags for opening a SQLite database connection.

    Defaults to READ_WRITE | CREATE | URI.
    """

    var value: Int32
    """The integer value of the flags."""

    comptime read_only = Self(SQLITE_OPEN_READONLY)
    """Open the database in read-only mode. The database must already exist."""
    comptime create = Self(SQLITE_OPEN_CREATE)
    """Create the database file if it does not already exist."""
    comptime read_write = Self(SQLITE_OPEN_READWRITE)
    """Open the database for reading and writing. The database must already exist."""
    comptime uri = Self(SQLITE_OPEN_URI)
    """The filename is interpreted as a URI. This allows additional query parameters to be appended to the filename."""
    comptime memory = Self(SQLITE_OPEN_MEMORY)
    """Open an in-memory database. This is a private, temporary database that is not saved
    to disk and is automatically deleted when the connection is closed."""
    comptime delete_on_close = Self(SQLITE_OPEN_DELETEONCLOSE)
    """The database is deleted when the connection is closed."""
    comptime exclusive = Self(SQLITE_OPEN_EXCLUSIVE)
    """The database is opened in exclusive mode. This means that no other connections can be made
    to the database while this connection is open."""
    comptime autoproxy = Self(SQLITE_OPEN_AUTOPROXY)
    """The database connection will automatically use a proxy if one is available."""
    comptime main_db = Self(SQLITE_OPEN_MAIN_DB)
    """The database is the main database. This is the default."""
    comptime temp_db = Self(SQLITE_OPEN_TEMP_DB)
    """The database is a temporary database."""
    comptime transient_db = Self(SQLITE_OPEN_TRANSIENT_DB)
    """The database is a transient database."""
    comptime main_journal = Self(SQLITE_OPEN_MAIN_JOURNAL)
    """The database is the main journal."""
    comptime temp_journal = Self(SQLITE_OPEN_TEMP_JOURNAL)
    """The database is a temporary journal."""
    comptime subjournal = Self(SQLITE_OPEN_SUBJOURNAL)
    """The database is a sub-journal."""
    comptime super_journal = Self(SQLITE_OPEN_SUPER_JOURNAL)
    """The database is a super-journal."""
    comptime no_mutex = Self(SQLITE_OPEN_NOMUTEX)
    """The database connection will not use mutexes. This is unsafe and should only be used
    if the application ensures that no two threads will ever use the same database connection at the same
    time."""
    comptime full_mutex = Self(SQLITE_OPEN_FULLMUTEX)
    """The database connection will use full mutexes. This is the default."""
    comptime shared_cache = Self(SQLITE_OPEN_SHAREDCACHE)
    """The database connection will use a shared cache."""
    comptime private_cache = Self(SQLITE_OPEN_PRIVATECACHE)
    """The database connection will use a private cache."""
    comptime wal = Self(SQLITE_OPEN_WAL)
    """The database connection will use Write-Ahead Logging (WAL) mode."""
    comptime no_follow = Self(SQLITE_OPEN_NOFOLLOW)
    """The database connection will not follow symbolic links when opening the database file."""
    comptime exrescode = Self(SQLITE_OPEN_EXRESCODE)
    """The extended result codes will be enabled for this database connection."""

    # Default flags
    def __init__(out self):
        """Constructor with the default flags for opening a SQLite database connection.

        Returns:
            A flag with the default flags set (`read_write` | `create` | `uri`).
        """
        self.value = Self.read_write.value | Self.create.value | Self.uri.value

    def __or__(self, other: Self) -> Self:
        """Combines two OpenFlags using a bitwise OR operation.

        This allows multiple flags to be set at once when opening a SQLite database connection.

        Args:
            other: The second OpenFlag to combine with the first.

        Returns:
            A new OpenFlag that is the result of combining the two flags with a bitwise OR operation.
        """
        return Self(self.value | other.value)
