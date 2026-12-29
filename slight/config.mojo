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


enum DbConfig(Equatable, ImplicitlyCopyable, Writable):
    """An on/off connection option, read with `Connection.db_config` and set with `Connection.set_db_config`.

    Several of these have no `PRAGMA` equivalent (e.g. `defensive`, `dqs_dml`). Options newer
    than the loaded libsqlite3 fail with an error. See https://www.sqlite.org/c3ref/c_dbconfig_defensive.html.
    Each case corresponds to a `SQLITE_DBCONFIG_*` constant; see `code()`.
    """

    case enable_fkey
    """Enforce foreign key constraints (like `PRAGMA foreign_keys`)."""
    case enable_trigger
    """Run triggers."""
    case enable_view
    """Allow querying views."""
    case enable_fts3_tokenizer
    """Allow the two-argument `fts3_tokenizer()` function."""
    case enable_load_extension
    """Allow loading extensions through the C API (not the SQL `load_extension()` function)."""
    case no_ckpt_on_close
    """Skip the checkpoint (and WAL file removal) when the last connection closes."""
    case enable_qpsg
    """Enable the query planner stability guarantee."""
    case trigger_eqp
    """Include triggers in `EXPLAIN QUERY PLAN` output."""
    case reset_database
    """Turn on, `VACUUM`, then turn off, to reset a database to empty (e.g. to recover a corrupt one)."""
    case defensive
    """Refuse SQL that could corrupt the database file (e.g. writes to `sqlite_schema`)."""
    case writable_schema
    """Allow writes to `sqlite_schema` (like `PRAGMA writable_schema`)."""
    case legacy_alter_table
    """Use the legacy `ALTER TABLE RENAME` behaviour (like `PRAGMA legacy_alter_table`)."""
    case dqs_dml
    """Accept double-quoted string literals in DML statements (legacy behaviour)."""
    case dqs_ddl
    """Accept double-quoted string literals in DDL statements (legacy behaviour)."""
    case legacy_file_format
    """Create new databases in the legacy file format (like `PRAGMA legacy_file_format`)."""
    case trusted_schema
    """Trust functions and virtual tables used from views and triggers (like `PRAGMA trusted_schema`)."""
    case stmt_scanstatus
    """Collect `sqlite3_stmt_scanstatus()` statistics."""
    case reverse_scanorder
    """Scan tables and indexes in reverse order (like `PRAGMA reverse_unordered_selects`)."""
    case enable_attach_create
    """Let `ATTACH` create a database file that doesn't exist yet."""
    case enable_attach_write
    """Let `ATTACH` open databases read-write (off makes them read-only)."""
    case enable_comments
    """Allow comments in SQL text."""

    def code(self) -> Int32:
        """Returns the raw `SQLITE_DBCONFIG_*` code.

        Returns:
            The integer code SQLite uses for this option.
        """
        match self:
            case .enable_fkey:
                return SQLITE_DBCONFIG_ENABLE_FKEY
            case .enable_trigger:
                return SQLITE_DBCONFIG_ENABLE_TRIGGER
            case .enable_view:
                return SQLITE_DBCONFIG_ENABLE_VIEW
            case .enable_fts3_tokenizer:
                return SQLITE_DBCONFIG_ENABLE_FTS3_TOKENIZER
            case .enable_load_extension:
                return SQLITE_DBCONFIG_ENABLE_LOAD_EXTENSION
            case .no_ckpt_on_close:
                return SQLITE_DBCONFIG_NO_CKPT_ON_CLOSE
            case .enable_qpsg:
                return SQLITE_DBCONFIG_ENABLE_QPSG
            case .trigger_eqp:
                return SQLITE_DBCONFIG_TRIGGER_EQP
            case .reset_database:
                return SQLITE_DBCONFIG_RESET_DATABASE
            case .defensive:
                return SQLITE_DBCONFIG_DEFENSIVE
            case .writable_schema:
                return SQLITE_DBCONFIG_WRITABLE_SCHEMA
            case .legacy_alter_table:
                return SQLITE_DBCONFIG_LEGACY_ALTER_TABLE
            case .dqs_dml:
                return SQLITE_DBCONFIG_DQS_DML
            case .dqs_ddl:
                return SQLITE_DBCONFIG_DQS_DDL
            case .legacy_file_format:
                return SQLITE_DBCONFIG_LEGACY_FILE_FORMAT
            case .trusted_schema:
                return SQLITE_DBCONFIG_TRUSTED_SCHEMA
            case .stmt_scanstatus:
                return SQLITE_DBCONFIG_STMT_SCANSTATUS
            case .reverse_scanorder:
                return SQLITE_DBCONFIG_REVERSE_SCANORDER
            case .enable_attach_create:
                return SQLITE_DBCONFIG_ENABLE_ATTACH_CREATE
            case .enable_attach_write:
                return SQLITE_DBCONFIG_ENABLE_ATTACH_WRITE
            case .enable_comments:
                return SQLITE_DBCONFIG_ENABLE_COMMENTS

    def write_to(self, mut writer: Some[Writer]):
        """Writes the raw option code.

        Args:
            writer: The writer to write to.
        """
        writer.write("DbConfig(", self.code(), ")")
