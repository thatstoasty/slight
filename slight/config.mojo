"""Per-connection options set with `sqlite3_db_config`: see `Connection.db_config`."""

from slight.sqlite3.config import (
    SQLITE_DBCONFIG_DEFENSIVE,
    SQLITE_DBCONFIG_DQS_DDL,
    SQLITE_DBCONFIG_DQS_DML,
    SQLITE_DBCONFIG_ENABLE_ATTACH_CREATE,
    SQLITE_DBCONFIG_ENABLE_ATTACH_WRITE,
    SQLITE_DBCONFIG_ENABLE_COMMENTS,
    SQLITE_DBCONFIG_ENABLE_FKEY,
    SQLITE_DBCONFIG_ENABLE_FTS3_TOKENIZER,
    SQLITE_DBCONFIG_ENABLE_LOAD_EXTENSION,
    SQLITE_DBCONFIG_ENABLE_QPSG,
    SQLITE_DBCONFIG_ENABLE_TRIGGER,
    SQLITE_DBCONFIG_ENABLE_VIEW,
    SQLITE_DBCONFIG_LEGACY_ALTER_TABLE,
    SQLITE_DBCONFIG_LEGACY_FILE_FORMAT,
    SQLITE_DBCONFIG_NO_CKPT_ON_CLOSE,
    SQLITE_DBCONFIG_RESET_DATABASE,
    SQLITE_DBCONFIG_REVERSE_SCANORDER,
    SQLITE_DBCONFIG_STMT_SCANSTATUS,
    SQLITE_DBCONFIG_TRIGGER_EQP,
    SQLITE_DBCONFIG_TRUSTED_SCHEMA,
    SQLITE_DBCONFIG_WRITABLE_SCHEMA,
)
from std.ffi import c_int


@fieldwise_init
struct DbConfig(Equatable, ImplicitlyCopyable, TrivialRegisterPassable, Writable):
    """An on/off connection option, read with `Connection.db_config` and set with `Connection.set_db_config`.

    Several of these have no `PRAGMA` equivalent (e.g. `DEFENSIVE`, `DQS_DML`). Options newer
    than the loaded libsqlite3 fail with an error. See https://www.sqlite.org/c3ref/c_dbconfig_defensive.html.
    """

    var value: c_int
    """The raw `SQLITE_DBCONFIG_*` code."""

    comptime ENABLE_FKEY = Self(SQLITE_DBCONFIG_ENABLE_FKEY)
    """Enforce foreign key constraints (like `PRAGMA foreign_keys`)."""
    comptime ENABLE_TRIGGER = Self(SQLITE_DBCONFIG_ENABLE_TRIGGER)
    """Run triggers."""
    comptime ENABLE_VIEW = Self(SQLITE_DBCONFIG_ENABLE_VIEW)
    """Allow querying views."""
    comptime ENABLE_FTS3_TOKENIZER = Self(SQLITE_DBCONFIG_ENABLE_FTS3_TOKENIZER)
    """Allow the two-argument `fts3_tokenizer()` function."""
    comptime ENABLE_LOAD_EXTENSION = Self(SQLITE_DBCONFIG_ENABLE_LOAD_EXTENSION)
    """Allow loading extensions through the C API (not the SQL `load_extension()` function)."""
    comptime NO_CKPT_ON_CLOSE = Self(SQLITE_DBCONFIG_NO_CKPT_ON_CLOSE)
    """Skip the checkpoint (and WAL file removal) when the last connection closes."""
    comptime ENABLE_QPSG = Self(SQLITE_DBCONFIG_ENABLE_QPSG)
    """Enable the query planner stability guarantee."""
    comptime TRIGGER_EQP = Self(SQLITE_DBCONFIG_TRIGGER_EQP)
    """Include triggers in `EXPLAIN QUERY PLAN` output."""
    comptime RESET_DATABASE = Self(SQLITE_DBCONFIG_RESET_DATABASE)
    """Turn on, `VACUUM`, then turn off, to reset a database to empty (e.g. to recover a corrupt one)."""
    comptime DEFENSIVE = Self(SQLITE_DBCONFIG_DEFENSIVE)
    """Refuse SQL that could corrupt the database file (e.g. writes to `sqlite_schema`)."""
    comptime WRITABLE_SCHEMA = Self(SQLITE_DBCONFIG_WRITABLE_SCHEMA)
    """Allow writes to `sqlite_schema` (like `PRAGMA writable_schema`)."""
    comptime LEGACY_ALTER_TABLE = Self(SQLITE_DBCONFIG_LEGACY_ALTER_TABLE)
    """Use the legacy `ALTER TABLE RENAME` behaviour (like `PRAGMA legacy_alter_table`)."""
    comptime DQS_DML = Self(SQLITE_DBCONFIG_DQS_DML)
    """Accept double-quoted string literals in DML statements (legacy behaviour)."""
    comptime DQS_DDL = Self(SQLITE_DBCONFIG_DQS_DDL)
    """Accept double-quoted string literals in DDL statements (legacy behaviour)."""
    comptime LEGACY_FILE_FORMAT = Self(SQLITE_DBCONFIG_LEGACY_FILE_FORMAT)
    """Create new databases in the legacy file format (like `PRAGMA legacy_file_format`)."""
    comptime TRUSTED_SCHEMA = Self(SQLITE_DBCONFIG_TRUSTED_SCHEMA)
    """Trust functions and virtual tables used from views and triggers (like `PRAGMA trusted_schema`)."""
    comptime STMT_SCANSTATUS = Self(SQLITE_DBCONFIG_STMT_SCANSTATUS)
    """Collect `sqlite3_stmt_scanstatus()` statistics."""
    comptime REVERSE_SCANORDER = Self(SQLITE_DBCONFIG_REVERSE_SCANORDER)
    """Scan tables and indexes in reverse order (like `PRAGMA reverse_unordered_selects`)."""
    comptime ENABLE_ATTACH_CREATE = Self(SQLITE_DBCONFIG_ENABLE_ATTACH_CREATE)
    """Let `ATTACH` create a database file that doesn't exist yet."""
    comptime ENABLE_ATTACH_WRITE = Self(SQLITE_DBCONFIG_ENABLE_ATTACH_WRITE)
    """Let `ATTACH` open databases read-write (off makes them read-only)."""
    comptime ENABLE_COMMENTS = Self(SQLITE_DBCONFIG_ENABLE_COMMENTS)
    """Allow comments in SQL text."""

    def write_to(self, mut writer: Some[Writer]):
        """Writes the raw option code.

        Args:
            writer: The writer to write to.
        """
        writer.write("DbConfig(", self.value, ")")
