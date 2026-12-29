"""SQLite DB Connection."""
from slight.authorizer import AuthorizerFn
from slight.backup import Backup, BackupProgressFn
from slight.blob import Blob
from slight.busy import BusyHandlerFn
from slight.cache import StatementCache
from slight.checkpoint import CheckpointMode
from slight.collation import CollationCompareFn, CollationNeededFn
from slight.column import ColumnMetadata
from slight.config import DbConfig
from slight.error import (
    MultipleStatementError,
    NoStatementError,
    PrepareError,
    QueryReturnedNoRowsError,
    SlightError,
    SQLInputError,
    SqliteCallError,
    SqliteError,
)
from slight.file_control import DatabaseFile
from slight.flags import OpenFlag, PrepFlag
from slight.functions import (
    AggregateFinalUDF,
    AggregateInitUDF,
    AggregateState,
    AggregateStepUDF,
    FunctionFlags,
    ScalarUDF,
    WindowAggregateInverseUDF,
    WindowAggregateValueUDF,
    _is_typed_function,
    _reject_function,
    _typed_final,
    _typed_init,
    _typed_scalar0,
    _typed_scalar1,
    _typed_scalar2,
    _typed_scalar3,
    _typed_scalar4,
    _typed_scalar5,
    _typed_scalar6,
    _typed_scalar7,
    _typed_scalar8,
    _typed_step1,
    _typed_step2,
    _typed_step3,
    _typed_step4,
    _typed_step5,
    _typed_step6,
    _typed_step7,
    _typed_step8,
    _typed_value,
)
from slight.hooks import CommitHookFn, PreupdateHookFn, RollbackHookFn, UpdateHookFn, WalHookFn
from slight.inner_connection import InnerConnection
from slight.limits import Limit
from slight.load_extension import ExtensionLoadGuard
from slight.params import _assert_params
from slight.pragma import Sql
from slight.progress import ProgressHandlerFn
from slight.raw_statement import RawStatement
from slight.result import SqliteResult
from slight.row import Int, RowTransformError, RowTransformFn  # RowIndex extension for Int
from slight.session import ApplyFlags, ChangeSet, ConflictHandlerFn, Session, TableFilterFn, _ApplyContext
from slight.sqlite3.blob import sqlite3_blob, sqlite3_blob_open
from slight.sqlite3.db import (
    sqlite3_connection,
    sqlite3_get_clientdata,
    sqlite3_set_clientdata,
    sqlite3_set_errmsg,
    sqlite3_table_column_metadata,
)
from slight.sqlite3.statement import sqlite3_finalize, sqlite3_stmt
from slight.sqlite3.types import (
    _NULL_PTR,
    CFunctionPointer,
    FunctionUnavailableError,
    ImmExternalPointer,
    MutExternalPointer,
)
from slight.sqlite3.value import ResultDestructorFn
from slight.sqlite_buffer import SqliteMallocBuffer
from slight.statement import Statement
from slight.trace import TraceEventCodes, TraceFn
from slight.transaction import Savepoint, Transaction, TransactionBehavior, TransactionState
from slight.types.from_sql import FromSQL
from slight.types.pointer import _box_value, _free_moved_box
from slight.types.to_sql import ToSQL
from slight.util import CopyDestructible, MoveDestructible, _str_span_to_string
from std.ffi import c_char, c_int, c_uchar
from std.pathlib import Path

from slight.experimental import Cursor
from slight.vtab import (
    VTabBestIndexFn,
    VTabColumnFn,
    VTabConnectFn,
    VTabDeleteFn,
    VTabDestroyFn,
    VTabEofFn,
    VTabFilterFn,
    VTabInsertFn,
    VTabNextFn,
    VTabOpenFn,
    VTabRowidFn,
    VTabTransactionFn,
    VTabUpdateFn,
    no_destroy,
    no_transaction,
)


struct Connection(Movable):
    """A connection to a SQLite database."""

    var db: InnerConnection
    """The inner SQLite connection."""
    var cache: StatementCache
    """Idle statements kept for reuse by `prepare_cached()`."""
    var _session_count: Int
    """How many `Session`s are recording this connection. They share its pre-update hook."""
    var _preupdate_hook_registered: Bool
    """Whether `register_preupdate_hook()` installed a hook, which sessions would replace."""
    var _transaction_behavior: TransactionBehavior
    """What `transaction()` uses when it isn't given a behavior."""

    @staticmethod
    def open(
        out connection: Self,
        path: Path,
        flags: OpenFlag = OpenFlag(),
        *,
        vfs: Optional[String] = None,
    ) raises:
        """Open a new connection to a SQLite database. If a database does not exist
        at the path, one is created.

        ```mojo
        from slight import Connection

        def main() raises:
            var conn = Connection.open("my.db")
            # Use the connection...
            ...
        ```

        ## Flags:

        `Connection.open(path)` opens the connection with the following default flags:
        `SQLITE_OPEN_READ_WRITE`, `SQLITE_OPEN_CREATE`, and `SQLITE_OPEN_URI`.

        These flags have the following effects:

        - Open the database for both reading or writing.
        - Create the database if one does not exist at the path.
        - Allow the filename to be interpreted as a URI (see <https://www.sqlite.org/uri.html#uri_filenames_in_sqlite>
          for details).

        Args:
            path: The path to the SQLite database file.
            flags: The flags to use when opening the database.
            vfs: The name of the VFS (OS interface) to use, e.g. `"unix-dotfile"` for dot-file
                locking; None uses the default VFS. Raises if no VFS has that name.

        Returns:
            The newly created connection.

        Raises:
            Will return an `Error` if the underlying SQLite open call fails.
        """
        connection = Self(InnerConnection(String(path), flags, vfs.copy()))

    @staticmethod
    def open_in_memory(
        out connection: Self,
        flags: OpenFlag = OpenFlag(),
        *,
        vfs: Optional[String] = None,
    ) raises:
        """Open a new connection to an in-memory SQLite database.

        In-memory databases are temporary and are destroyed when the connection
        is closed. They are useful for testing, temporary data processing, or
        when you need a fast database that doesn't persist to disk.

        Args:
            flags: The flags to use when opening the database. Defaults to
                   `SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_URI`.
            vfs: The name of the VFS to use; None uses the default VFS.

        Returns:
            The newly created in-memory connection.

        Raises:
            Error: If the underlying SQLite open call fails.
        """
        connection = Self(InnerConnection(":memory:", flags, vfs.copy()))

    @staticmethod
    def unsafe_borrow(db: MutExternalPointer[sqlite3_connection]) -> Self:
        """Wrap a connection that something else opened and will close.

        Destroying or closing the result leaves the connection open. What was registered through it, such as
        functions, collations and virtual table modules, stays registered until the owner closes the connection.

        `init_extension` uses this for the connection an extension is loaded into. It's also how to use the
        connection from `Context.context_db_handle()`, or in an entry point registered with
        `register_auto_extension`.

        Args:
            db: The connection. It must stay open for as long as the result is used, and be from the same copy of
                SQLite that slight calls.

        Returns:
            The wrapped connection.
        """
        return Self(InnerConnection(unsafe_borrowed=db))

    def __init__(out self, var conn: InnerConnection):
        """Initialize a new connection with the given inner connection.

        Args:
            conn: The inner connection to wrap.
        """
        self.db = conn^
        self.cache = StatementCache()
        self._session_count = 0
        self._preupdate_hook_registered = False
        self._transaction_behavior = TransactionBehavior.deferred

    def __init__(out self, var path: String) raises:
        """Initialize a new connection with the given path to a SQLite database.

        Args:
            path: The path to the SQLite database file.

        Raises:
            Will raise an `Error` if the underlying SQLite open call fails.
        """
        self = Connection.open(path)

    def __deinit__(deinit self):
        """Closes the connection when it is deleted."""
        _ = self^.close()

    def __enter__(var self) -> Self:
        """Enter the context manager.

        Returns:
            The connection itself.
        """
        return self^

    def unsafe_ptr[
        origin: Origin, address_space: AddressSpace, //
    ](ref[origin, address_space] self) -> Pointer[sqlite3_connection, origin, address_space=address_space]:
        """Retrieves a pointer to the underlying memory.

        Parameters:
            origin: The origin of the `InnerConnection`.
            address_space: The `AddressSpace` of the `InnerConnection`.

        Returns:
            The pointer to the underlying memory.
        """
        return self.db.unsafe_ptr().unsafe_origin_cast[origin]()

    def raise_if_error(self, code: SqliteResult) raises SqliteError:
        """Raises if the SQLite error code is not `SQLITE_OK`.

        Args:
            code: The SQLite error code.

        Raises:
            Error: If the SQLite error code is not `SQLITE_OK`.
        """
        self.db.raise_if_error(code)

    def error_code(self) -> SqliteResult:
        """Returns the primary result code of the most recent failed call on this connection.

        Errors raised by slight are plain `Error`s whose message includes the code, e.g.
        `sqlite3 Error (19, SQLITE_CONSTRAINT_UNIQUE): UNIQUE constraint failed: t.x`. To branch on
        the code instead, check it in the `except` block, before making any other call on this
        connection (a later call replaces it):

        ```mojo
        from slight import Connection
        from slight.result import SqliteResult

        def main() raises:
            var db = Connection.open_in_memory()
            db.execute_batch("CREATE TABLE t(x INTEGER UNIQUE); INSERT INTO t VALUES (1);")
            try:
                _ = db.execute("INSERT INTO t VALUES (1)")
            except e:
                if db.error_code() == SqliteResult.CONSTRAINT:
                    print("duplicate:", db.extended_error_code().name())
        ```

        Returns:
            The primary result code, e.g. `SqliteResult.CONSTRAINT`.
        """
        return self.db.error_code()

    def extended_error_code(self) -> SqliteResult:
        """Returns the extended result code of the most recent failed call on this connection.

        Extended codes refine the primary code, e.g. `SQLITE_CONSTRAINT_UNIQUE` or
        `SQLITE_CONSTRAINT_NOTNULL` rather than just `SQLITE_CONSTRAINT`. Use
        `SqliteResult.primary()` to get the primary code back. See `error_code()` for when the
        value is meaningful.

        Returns:
            The extended result code, e.g. `SqliteResult.CONSTRAINT_UNIQUE`.
        """
        return self.db.extended_error_code()

    def error_msg(self, code: SqliteResult) -> Optional[String]:
        """Checks for the error message set in sqlite3, or what the description of the provided code is.

        Args:
            code: The SQLite error code.

        Returns:
            An optional string containing the error message, or None if not found.
        """
        return self.db.error_msg(code).map(_str_span_to_string[origin_of(self.db)])

    def decode_error(self, code: SqliteResult) -> SqliteError:
        """Return an error if the SQLite error code is not `SQLITE_OK`.

        Args:
            code: The SQLite error code.

        Returns:
            SqliteError: If the SQLite error code is not `SQLITE_OK`.
        """
        return self.db.decode_error(code)

    def close(deinit self) -> SqliteResult:
        """Closes the SQLite connection, consuming the wrapper.

        Cached statements are finalized first, since SQLite refuses to close a
        connection that still has unfinalized statements.

        A connection from `unsafe_borrow()` isn't closed: only the wrapper is destroyed.

        Returns:
            SQLite's result code: `SqliteResult.OK`, or `SqliteResult.BUSY` if a statement, BLOB
            handle or backup on this connection is still open.
        """
        self.cache^.finalize()
        return self.db^.close()

    def is_autocommit(self) -> Bool:
        """Returns whether the connection is in auto-commit mode.

        Returns:
            True if the connection is in auto-commit mode, False otherwise.
        """
        return self.db.is_autocommit()

    def is_busy(self) -> Bool:
        """Returns whether the connection is currently executing a statement.

        Returns:
            True if the connection is busy, False otherwise.
        """
        return self.db.is_busy()

    def interrupt(mut self):
        """Interrupts the longest-running query currently executing on this
        connection, causing it to abort at its earliest opportunity.

        It is safe to call this from a different thread than the one running
        the query. Do not call it on a connection that is or might be closed
        before this call returns.
        """
        self.db.interrupt()

    def is_interrupted(self) raises FunctionUnavailableError -> Bool:
        """Returns whether an interrupt is currently pending on this connection.

        Returns:
            True if `interrupt()` has been called and the interrupt is still
            pending, False otherwise.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not provide `sqlite3_is_interrupted`.
        """
        return self.db.is_interrupted()

    def changes(self) -> Int64:
        """Returns the number of rows that were changed, inserted, or deleted
        by the most recent SQL statement.

        Returns:
            The number of rows changed by the last operation.
        """
        return self.db.changes()

    def total_changes(self) -> Int64:
        """Returns the total number of rows that were changed, inserted, or deleted
        since the database connection was opened.

        Returns:
            The total number of rows changed since the connection was opened.
        """
        return self.db.total_changes()

    def _prepare_raw(mut self, mut sql: String, flags: PrepFlag) raises PrepareError -> RawStatement:
        """Compiles exactly one SQL statement.

        Args:
            sql: The SQL statement to prepare.
            flags: The preparation flags to use.

        Returns:
            The compiled statement.

        Raises:
            SQLInputError: If the SQL doesn't compile and SQLite reports where (e.g. a syntax error).
            SqliteError: If the underlying SQLite prepare call fails otherwise.
            NoStatementError: If the SQL string contains no statement.
            MultipleStatementError: If multiple statements are found in the SQL string.
        """
        var prepared: Tuple[Optional[MutExternalPointer[sqlite3_stmt]], UInt]
        try:
            prepared = self.db.prepare(sql, flags)
        except e:
            guard case .some(offset) = self.db.error_offset() else:
                raise e^
            raise SQLInputError(e.copy(), e.message.or_else(String(e.code)), sql.copy(), offset)

        var maybe_stmt = prepared[0]
        guard case .some(stmt) = maybe_stmt else:
            raise NoStatementError()

        # If there is trailing SQL after the first statement that contains a valid SQL statement, raise an error.
        # Neither statement has an owner yet, so finalize them by hand on every error path.
        var tail = prepared[1]
        if tail > 0:
            var tail_stmt: Optional[MutExternalPointer[sqlite3_stmt]]
            try:
                var tail_sql = String(sql[byte = Int(tail) :])
                tail_stmt = self.db.prepare(tail_sql, flags)[0]
            except e:
                _ = sqlite3_finalize(stmt)
                raise e^

            if tail_stmt:
                _ = sqlite3_finalize(tail_stmt.value())
                _ = sqlite3_finalize(stmt)
                raise MultipleStatementError()

        return RawStatement(stmt)

    def prepare(
        mut self, sql: String, flags: PrepFlag = PrepFlag.NONE
    ) raises PrepareError -> Statement[origin_of(self)]:
        """Prepares a SQL statement for execution.

        Args:
            sql: The SQL statement to prepare.
            flags: The preparation flags to use.

        Returns:
            The prepared statement.

        Raises:
            SqliteError: If the underlying SQLite prepare call fails.
            NoStatementError: If multiple statements are found in the SQL string.
            MultipleStatementError: If multiple statements are found in the SQL string.
        """
        var sql_copy = sql.copy()
        return Statement[origin_of(self)](Pointer(to=self), self._prepare_raw(sql_copy, flags))

    def prepare_cached(mut self, sql: String) raises PrepareError -> Statement[origin_of(self)]:
        """Prepares a SQL statement, reusing a previously compiled one for the same SQL if available.

        The connection keeps a small least-recently-used cache of compiled statements, keyed
        by the SQL text with surrounding whitespace removed. When the returned `Statement` is
        dropped, it is reset, its bindings are cleared, and it goes back into the cache instead
        of being finalized. Use this for SQL that runs repeatedly to skip recompiling it.

        ```mojo
        from slight import Connection

        def main() raises:
            var db = Connection.open_in_memory()
            db.execute_batch("CREATE TABLE t(x INTEGER)")
            for i in range(3):
                var stmt = db.prepare_cached("INSERT INTO t(x) VALUES (?)")
                _ = stmt.execute((i,))
        ```

        Statements are compiled with `PrepFlag.PREPARE_PERSISTENT`, which tells SQLite they will be
        kept and reused. Call `Statement.discard()` to finalize a cached statement instead of
        returning it to the cache.

        Args:
            sql: The SQL statement to prepare.

        Returns:
            The prepared statement.

        Raises:
            SqliteError: If the underlying SQLite prepare call fails.
            NoStatementError: If the SQL string contains no statement.
            MultipleStatementError: If multiple statements are found in the SQL string.
        """
        var trimmed = sql.strip()
        var index = self.cache.find(trimmed)
        if index:
            var cached_stmt, cached_key = self.cache.take(index.value())
            return Statement[origin_of(self)](Pointer(to=self), cached_stmt^, cached_key^)
        var key = String(trimmed)
        var stmt = self._prepare_raw(key, PrepFlag.PREPARE_PERSISTENT)
        return Statement[origin_of(self)](Pointer(to=self), stmt^, key^)

    def set_prepared_statement_cache_capacity(mut self, capacity: Int):
        """Sets how many idle statements `prepare_cached()` keeps.

        The default is 16. Lowering the capacity finalizes the least recently used statements
        over the new limit. A capacity of zero disables caching: statements from `prepare_cached()`
        are then finalized when dropped.

        Args:
            capacity: The maximum number of cached statements.
        """
        self.cache.set_capacity(capacity)

    def flush_prepared_statement_cache(mut self):
        """Finalizes every idle statement in the `prepare_cached()` cache.

        Statements currently in use are not affected; they return to the cache when dropped.
        """
        self.cache.flush()

    def prepared_statement_cache_len(self) -> Int:
        """Returns the number of idle statements in the `prepare_cached()` cache.

        Returns:
            The number of cached statements.
        """
        return len(self.cache)

    def cursor[P: AnyType, //](mut self, sql: String, params: P = ()) raises SlightError -> Cursor[origin_of(self)]:
        """Prepares `sql` and returns a `Cursor` that runs it.

        **Experimental.**

        See `Cursor` for how it differs from `Statement.query()`.

        Parameters:
            P: The type of the parameters to bind. Must conform to the `Params` trait or be an iterable of `ToSQL` values.

        Args:
            sql: A single SQL statement.
            params: Parameters to bind to the statement.

        Returns:
            A cursor positioned on the first row, or past the end if there are none.

        Raises:
            SqliteError: If preparing or stepping the statement fails.
            InvalidParameterCountError: If the number of parameters given doesn't match the statement.
        """
        return Cursor(self.prepare(sql), params)

    def execute[P: AnyType](mut self, var sql: String, params: P = ()) raises SlightError -> Int64:
        """Executes a SQL statement with the given parameters.

        Parameters:
            P: The type of the parameters to bind. Must conform to the `Params` trait (e.g., a tuple or a list) or be an iterable of `ToSQL` values.

        Args:
            sql: The SQL statement to execute.
            params: The parameters to bind to the SQL statement. Must conform to the `Params` trait (e.g., a tuple or a list) or be an iterable of `ToSQL` values.

        Returns:
            The number of rows affected by the statement.

        Raises:
            SqliteError: If the underlying SQLite prepare call fails.
            NoStatementError: If multiple statements are found in the SQL string.
            MultipleStatementError: If multiple statements are found in the SQL string.
        """
        _assert_params[P]()
        var stmt = self.prepare(sql)
        try:
            return stmt.execute(params)
        finally:
            _ = stmt^.finalize()

    def execute_batch[*Ts: Writable](mut self, *sql: *Ts) raises SqliteError:
        """Executes a batch of SQL statements.

        Parameters:
            Ts: The types of the SQL pieces, which are written together into one string.

        Args:
            sql: The batch of SQL statements to execute.

        Raises:
            SqliteError: If the underlying SQLite call fails while preparing the statement.
        """
        var current_sql = String(*sql)
        while current_sql.byte_length() > 0:
            var stmt, tail = self.db.prepare(current_sql, PrepFlag.NONE)
            if stmt:
                var s = Statement(Pointer(to=self), RawStatement(stmt.take()))
                if s.step():
                    pass  # some pragmas return results

            if tail == 0 or Int(tail) >= current_sql.byte_length():
                break

            var sql_tail = String(current_sql[byte = Int(tail) :])
            current_sql = sql_tail^

    def path(self) -> Optional[Path]:
        """Returns the file path of the database.

        Returns:
            The file path of the database, or None if the database is in-memory.
        """
        return self.db.path()

    def db_config(mut self, option: DbConfig) raises SqliteError -> Bool:
        """Returns whether an on/off connection option is enabled.

        Args:
            option: The option, e.g. `DbConfig.DEFENSIVE`.

        Returns:
            True if the option is on.

        Raises:
            SqliteError: If the loaded libsqlite3 doesn't know the option.
        """
        var result, is_enabled = self.db.db_config(option, c_int(-1))
        self.raise_if_error(result)
        return is_enabled

    def set_db_config(mut self, option: DbConfig, enabled: Bool) raises SqliteError -> Bool:
        """Turns an on/off connection option on or off.

        Some options (e.g. `ENABLE_FKEY`) can't change inside a transaction, and some (e.g.
        `ENABLE_LOAD_EXTENSION`) are best set right after opening; check the return value.

        Args:
            option: The option, e.g. `DbConfig.DEFENSIVE`.
            enabled: Whether to turn it on.

        Returns:
            Whether the option is on after the call.

        Raises:
            SqliteError: If the loaded libsqlite3 doesn't know the option.
        """
        var result, is_enabled = self.db.db_config(option, c_int(1) if enabled else c_int(0))
        self.raise_if_error(result)
        return is_enabled

    def transaction_state(self, var db_name: Optional[String] = None) raises SqliteCallError -> TransactionState:
        """Returns whether a database has no transaction, a read transaction, or a write transaction open.

        Args:
            db_name: A database name such as `main`, or None (the default) for the highest state
                across all attached databases.

        Returns:
            The transaction state.

        Raises:
            SqliteError: If `db_name` is not an attached database.
            FunctionUnavailableError: If the loaded libsqlite3 does not provide `sqlite3_txn_state`.
        """
        guard case .some(state) = self.db.transaction_state(db_name) else:
            # `sqlite3_txn_state` returns -1 for an unknown schema without setting an error message.
            raise SqliteError(SqliteResult.ERROR, String("unknown database ", db_name.value()))
        return state

    def is_read_only(self, var db_name: String = "main") raises -> Bool:
        """Returns whether an attached database was opened read-only.

        Args:
            db_name: The database name, `main` by default.

        Returns:
            True if the database is read-only.

        Raises:
            Error: If `db_name` is not an attached database.
        """
        return self.db.is_database_read_only(db_name)

    def db_name(mut self, index: UInt) -> Optional[String]:
        """Returns the name of an attached database: 0 is `main`, 1 is `temp`, then each `ATTACH`.

        Args:
            index: The database index.

        Returns:
            The name, or None past the last database.
        """
        return self.db.db_name(index)

    def release_memory(mut self) raises SqliteError:
        """Frees as much of this connection's cache memory as possible, e.g. under memory pressure.

        Raises:
            SqliteError: If SQLite fails.
        """
        self.raise_if_error(self.db.release_memory())

    def cache_flush(mut self) raises SqliteCallError:
        """Writes dirty pages from this connection's cache to disk, without committing.

        Useful in a long write transaction to bound memory use. If a page is locked by another
        connection, SQLite skips it and reports `SQLITE_BUSY` after flushing the rest.

        Raises:
            SqliteError: If writing fails, or `SQLITE_BUSY` as described above.
            FunctionUnavailableError: If the loaded libsqlite3 does not provide `sqlite3_db_cacheflush`.
        """
        self.raise_if_error(self.db.cache_flush())

    def last_insert_row_id(self) -> Int64:
        """Returns the row ID of the last inserted row.

        Returns:
            The row ID of the last inserted row.
        """
        return self.db.last_insert_row_id()

    def one_column[T: Movable, P: AnyType](mut self, var sql: String, params: P = ()) raises SlightError -> T:
        """Fetches a single column from the first row of the result set.

        This is a convenience method for queries that return a single scalar
        value (e.g., `SELECT count(*) FROM users`), avoiding the need to
        define a transform function.

        Parameters:
            T: The type to retrieve the value as. Must conform to `FromSQL`.
            P: The type of the parameters to bind. Must conform to the `Params` trait (e.g., a tuple or a list) or be an iterable of `ToSQL` values.

        Args:
            sql: The SQL query to execute.
            params: The parameters to bind to the SQL query. Must conform to the `Params` trait (e.g., a tuple or a list) or be an iterable of `ToSQL` values.

        Returns:
            The value of the first column in the first row of the result set.

        Raises:
            SqliteError: If the query fails or no rows are returned.
            QueryReturnedNoRowsError: If the query returned no rows.
        """
        comptime assert conforms_to(
            T, FromSQL
        ), t"`T` must conform to the `FromSQL` trait. {reflect[T].name()} does not implement `FromSQL`."
        _assert_params[P]()

        var stmt = self.prepare(sql, PrepFlag.NONE)
        var rows = stmt.query(params)
        guard case .some(row) = rows.next() else:
            raise QueryReturnedNoRowsError()
        return row.get[T](0)

    def one_row[
        T: Movable & Deinitable,
        F: RowTransformFn[T],
        P: AnyType,
        //,
    ](mut self, var sql: String, var transform: F, params: P = ()) raises SlightError -> T:
        """Executes a SQL query and returns a single row.

        Parameters:
            T: The type to transform the row into.
            F: The type of the transform function.
            P: The type of the parameters to bind. Must conform to the `Params` trait (e.g., a tuple or a list) or be an iterable of `ToSQL` values.

        Args:
            sql: The SQL query to execute.
            transform: A function (or capturing closure) that takes a `Row` and returns the desired type.
            params: The parameters to bind to the SQL query. Must conform to the `Params` trait (e.g., a tuple or a list) or be an iterable of `ToSQL` values.

        Returns:
            The single row returned by the query.

        Raises:
            * PrepareError
                * SqliteError: If the query fails.
                * NoStatementError: If multiple statements are found in the SQL string.
                * MultipleStatementError: If multiple statements are found in the SQL string.
            * QueryError
                * QueryReturnedNoRowsError: If the query returned no rows.
                * QueryReturnedMoreThanOneRowError: If the query returned more than one row.
        """
        _assert_params[P]()
        var stmt = self.prepare(sql)
        return stmt.one_row(transform^, params)

    def one_row[P: AnyType, //, T: MoveDestructible](mut self, var sql: String, params: P = ()) raises SlightError -> T:
        """Executes a SQL query and returns its single row, converted to `T`.

        If `T` implements `FromSQL`, the query must return one column, which is converted to `T`. Otherwise `T` must be
        a struct, and each field is read from the column with the same name, ignoring case. The query must return
        exactly one column per field.

        ```mojo
        from slight import Connection

        struct User(Movable):
            var id: Int
            var name: String

        def main() raises:
            var db = Connection.open_in_memory()
            var user = db.one_row[User]("SELECT 1 AS id, ?1 AS name", ["Alice"])
            print(user.id, user.name)  # 1 Alice
        ```

        Parameters:
            P: The type of the parameters to bind. Must conform to the `Params` trait (e.g., a tuple or a list) or be an iterable of `ToSQL` values.
            T: The type to convert the row into: a type that implements `FromSQL`, or a struct whose fields do.

        Args:
            sql: The SQL query to execute.
            params: The parameters to bind to the SQL query. Must conform to the `Params` trait (e.g., a tuple or a list) or be an iterable of `ToSQL` values.

        Returns:
            The single row returned by the query.

        Raises:
            PrepareError: If the SQL can't be compiled, or isn't exactly one statement.
            QueryReturnedNoRowsError: If the query returned no rows.
            QueryReturnedMoreThanOneRowError: If the query returned more than one row.
            RowTransformError: If the columns don't match `T`.
            ColumnConversionError: If a column's value can't be converted.
        """
        _assert_params[P]()
        var stmt = self.prepare(sql)
        return stmt.one_row[T](params)

    def _first_row[
        T: Movable, F: RowTransformFn[T], //
    ](mut self, var sql: String, var transform: F) raises SlightError -> T:
        """Executes a SQL query and returns its first row, ignoring any others.

        Used by the pragma helpers, which like rusqlite's take the first row of the pragma's result.

        Parameters:
            T: The type to transform the row into.
            F: The type of the transform function.

        Args:
            sql: The SQL query to execute.
            transform: A function (or capturing closure) that takes a `Row` and returns the desired type.

        Returns:
            The first row returned by the query.

        Raises:
            SqliteError: If the query fails.
            QueryReturnedNoRowsError: If the query returned no rows.
        """
        var stmt = self.prepare(sql)
        var rows = stmt.query(transform^, ())
        if not rows._advance():
            raise QueryReturnedNoRowsError()
        return rows._current()

    def maybe_one_row[
        T: Movable,
        F: RowTransformFn[T],
        P: AnyType,
        //,
    ](mut self, var sql: String, var transform: F, params: P = ()) raises SlightError -> Optional[T]:
        """Executes a SQL query and returns a single row, or None if no rows are returned.

        Parameters:
            T: The type to transform the row into.
            F: The type of the transform function.
            P: The type of the parameters to bind. Must conform to the `Params` trait (e.g., a tuple or a list) or be an iterable of `ToSQL` values.

        Args:
            sql: The SQL query to execute.
            transform: A function (or capturing closure) that takes a `Row` and returns the desired type.
            params: The parameters to bind to the SQL query. Must conform to the `Params` trait (e.g., a tuple or a list) or be an iterable of `ToSQL` values.

        Returns:
            The single row returned by the query, or None if the query returned no rows.

        Raises:
            SqliteError: If the underlying sqlite prepare call fails.
            NoStatementError: If multiple statements are found in the SQL string.
            MultipleStatementError: If multiple statements are found in the SQL string.
        """
        _assert_params[P]()
        var stmt = self.prepare(sql)
        var rows = stmt.query(transform^, params)
        return rows.next()

    def column_exists(
        mut self,
        table: String,
        column: String,
        db: Optional[String] = None,
    ) raises SqliteCallError -> Bool:
        """Check if `table`.`column` exists.

        Args:
            table: The name of the table.
            column: The name of the column.
            db: The database name (main, temp, ATTACH name), or None to search all databases.

        Returns:
            True if the column exists, False otherwise.

        Raises:
            SqliteError: If the underlying SQLite call fails.
            FunctionUnavailableError: If the loaded libsqlite3 does not provide `sqlite3_table_column_metadata`.
        """
        return self.exists(table=table, db=db, column=column)

    def table_exists(
        mut self,
        table: String,
        db: Optional[String] = None,
    ) raises SqliteCallError -> Bool:
        """Check if `table` exists.

        Args:
            table: The name of the table.
            db: The database name (main, temp, ATTACH name), or None to search all databases.

        Returns:
            True if the table exists, False otherwise.

        Raises:
            SqliteError: If the underlying SQLite call fails.
            FunctionUnavailableError: If the loaded libsqlite3 does not provide `sqlite3_table_column_metadata`.
        """
        return self.exists(table=table, db=db)

    def column_metadata(
        mut self,
        var table: String,
        var column: String,
        var db: Optional[String] = None,
    ) raises SqliteCallError -> ColumnMetadata:
        """Extract metadata of column at specified index.

        Args:
            table: The name of the table.
            column: The name of the column.
            db: The database name (main, temp, ATTACH name), or None to search all databases.

        Returns:
            `ColumnMetadata` containing:
            - declared data type (Optional[String])
            - name of default collation sequence (Optional[String])
            - True if column has a NOT NULL constraint
            - True if column is part of the PRIMARY KEY
            - True if column is AUTOINCREMENT

        Raises:
            SqliteError: If the underlying SQLite call fails.
            FunctionUnavailableError: If the loaded libsqlite3 does not provide `sqlite3_table_column_metadata`.
        """
        var not_null: c_int = 0
        var primary_key: c_int = 0
        var auto_inc: c_int = 0
        var dt_ptr: Optional[ImmExternalPointer[c_char]] = None
        var coll_seq_ptr: Optional[ImmExternalPointer[c_char]] = None

        self.raise_if_error(
            sqlite3_table_column_metadata(
                self.unsafe_ptr(),
                Optional(db.value().as_c_string_span().ptr()) if db else None,
                table.as_c_string_span().ptr(),
                column.as_c_string_span().ptr(),
                Pointer(to=dt_ptr),
                Pointer(to=coll_seq_ptr),
                Pointer(to=not_null),
                Pointer(to=primary_key),
                Pointer(to=auto_inc),
            )
        )

        var data_type = String(unsafe_from_utf8_ptr=dt_ptr.value()) if dt_ptr else Optional[String](None)
        var coll_seq = String(unsafe_from_utf8_ptr=coll_seq_ptr.value()) if coll_seq_ptr else Optional[String](None)
        return ColumnMetadata(
            data_type=data_type^,
            collation_sequence=coll_seq^,
            not_null=not_null.value() != 0,
            primary_key=primary_key.value() != 0,
            auto_increment=auto_inc.value() != 0,
        )

    def exists(
        mut self,
        var table: String,
        var db: Optional[String] = None,
        var column: Optional[String] = None,
    ) raises SqliteCallError -> Bool:
        """Check if a table or column exists.

        Args:
            table: The name of the table.
            db: The database name (main, temp, ATTACH name), or None to search all databases.
            column: The name of the column, or None to check only table existence.

        Returns:
            True if the table/column exists, False otherwise.

        Raises:
            SqliteError: If the underlying SQLite call fails with an unexpected error.
            FunctionUnavailableError: If the loaded libsqlite3 does not provide `sqlite3_table_column_metadata`.
        """
        # Only the result code matters here; the string outputs are discarded and the flags skipped.
        var not_null: c_int = 0
        var primary_key: c_int = 0
        var auto_inc: c_int = 0
        var dt_ptr: Optional[ImmExternalPointer[c_char]] = None
        var coll_seq_ptr: Optional[ImmExternalPointer[c_char]] = None
        var r = sqlite3_table_column_metadata(
            self.unsafe_ptr(),
            Optional(db.value().as_c_string_span().ptr()) if db else None,
            table.as_c_string_span().ptr(),
            Optional(column.value().as_c_string_span().ptr()) if column else None,
            Pointer(to=dt_ptr),
            Pointer(to=coll_seq_ptr),
            Pointer(to=not_null),
            Pointer(to=primary_key),
            Pointer(to=auto_inc),
        )

        if r == SqliteResult.OK:
            return True
        elif r == SqliteResult.ERROR:
            return False
        else:
            raise self.decode_error(r)

    def transaction(
        mut self, behavior: Optional[TransactionBehavior] = None
    ) raises SlightError -> Transaction[origin_of(self)]:
        """Begin a new transaction with the default behavior (DEFERRED).

        Used in a `with` block, it is committed when the block ends normally and rolled back if the
        block raises. Otherwise it is rolled back when dropped, unless you call `commit()`.

        Args:
            behavior: The transaction behavior (DEFERRED, IMMEDIATE, or EXCLUSIVE).

        Returns:
            A new Transaction object.

        Raises:
            SqliteError: If the transaction can't begin.

        #### Example:

        ```mojo
        from slight import Connection

        def perform_queries(mut conn: Connection) raises:
            with conn.transaction() as tx:
                _ = tx.execute("INSERT INTO users (name) VALUES (?)", ["Alice"])
                _ = tx.execute("INSERT INTO users (name) VALUES (?)", ["Bob"])
        ```
        """
        return Transaction(Pointer(to=self), behavior.or_else(self._transaction_behavior))

    def set_transaction_behavior(mut self, behavior: TransactionBehavior):
        """Sets the behavior `transaction()` uses when it isn't given one.

        For example, `immediate` makes every transaction take the write lock up front, which
        avoids `SQLITE_BUSY` part way through a write transaction when other connections write too.

        Args:
            behavior: The new default; `deferred` until this is called.
        """
        self._transaction_behavior = behavior

    def set_errmsg(mut self, code: SqliteResult, var message: Optional[String] = None) raises SqliteCallError:
        """Sets the connection's error code and message (`sqlite3_set_errmsg`).

        Lets code that works on the raw handle, e.g. a callback, leave an error for the caller
        to find with `error_code()` and the connection's error message.

        Args:
            code: The result code to report.
            message: The message, or None for the default message of `code`.

        Raises:
            SqliteError: If SQLite rejects the call.
            FunctionUnavailableError: If the loaded libsqlite3 does not provide `sqlite3_set_errmsg` (3.51+).
        """
        var rc = sqlite3_set_errmsg(
            self.unsafe_ptr(),
            code.value,
            Optional(message.value().as_c_string_span().ptr().unsafe_mut_cast[False]()) if message else None,
        )
        if rc != SqliteResult.OK:
            raise SqliteError(rc, "sqlite3_set_errmsg failed")

    def set_client_data[T: Movable & Deinitable](mut self, var name: String, var value: T) raises SqliteCallError:
        """Stores `value` on the connection under `name` (`sqlite3_set_clientdata`).

        The connection owns the value: it is destroyed when replaced, removed, or when the
        connection closes. Read it back with `unsafe_client_data[T](name)`.

        Parameters:
            T: The value's type.

        Args:
            name: The key.
            value: The value.

        Raises:
            SqliteError: If SQLite can't store it (out of memory; the value is destroyed).
            FunctionUnavailableError: If the loaded libsqlite3 does not provide `sqlite3_set_clientdata` (3.44+).
        """
        # From here SQLite owns the box: it calls the destructor even if storing fails.
        var rc: SqliteResult = sqlite3_set_clientdata(
            self.unsafe_ptr(),
            name.as_c_string_span().ptr(),
            _box_value(value^),
            CFunctionPointer[ResultDestructorFn](_free_moved_box[T]),
        )
        if rc != SqliteResult.OK:
            raise SqliteError(rc, String("could not store client data ", name))

    def remove_client_data(mut self, var name: String) raises SqliteCallError:
        """Removes and destroys the value stored under `name`, if any.

        Args:
            name: The key.

        Raises:
            SqliteError: If SQLite rejects the call.
            FunctionUnavailableError: If the loaded libsqlite3 does not provide `sqlite3_set_clientdata` (3.44+).
        """
        var rc: SqliteResult = sqlite3_set_clientdata(self.unsafe_ptr(), name.as_c_string_span().ptr(), _NULL_PTR, None)
        if rc != SqliteResult.OK:
            raise SqliteError(rc, String("could not remove client data ", name))

    def unsafe_client_data[
        T: AnyType
    ](mut self, var name: String) raises FunctionUnavailableError -> Optional[MutExternalPointer[T]]:
        """Returns a pointer to the value stored under `name` with `set_client_data`.

        Unsafe: `T` must be the type it was stored as, and the pointer is only valid until the
        value is replaced or removed, or the connection closes.

        Parameters:
            T: The type the value was stored as.

        Args:
            name: The key.

        Returns:
            The pointer, or None if nothing is stored under `name`.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not provide `sqlite3_get_clientdata` (3.44+).
        """
        guard case .some(data) = sqlite3_get_clientdata(self.unsafe_ptr(), name.as_c_string_span().ptr()) else:
            return None
        return data.unsafe_bitcast[T]()

    def savepoint(mut self, name: Optional[String] = None) raises SlightError -> Savepoint[origin_of(self)]:
        """Begin a new savepoint.

        Used in a `with` block, it is committed when the block ends normally and rolled back if the
        block raises. Otherwise it is rolled back when dropped, unless you call `commit()`.

        Args:
            name: The name of the savepoint. If None, an unnamed savepoint is created.

        Returns:
            A new Savepoint object.

        Raises:
            SqliteError: If the underlying SQLite call fails.

        #### Example:

        ```mojo
        from slight import Connection

        def perform_queries(mut conn: Connection) raises:
            with conn.savepoint() as sp:
                _ = sp.execute("INSERT INTO users (name) VALUES (?)", ["Alice"])
                _ = sp.execute("INSERT INTO users (name) VALUES (?)", ["Bob"])
        ```
        """
        if name:
            return Savepoint[origin_of(self)](Pointer(to=self), name.value())
        else:
            return Savepoint[origin_of(self)](Pointer(to=self))

    def pragma_query_value[
        T: Movable,
        F: RowTransformFn[T],
        //,
    ](mut self, pragma: String, var transform: F, schema: Optional[String] = None) raises SlightError -> T:
        """Query the current value of a pragma.

        Some pragmas will return multiple rows/values which cannot be retrieved
        with this method. Use `pragma_query()` for those cases.

        Prefer [PRAGMA function](https://sqlite.org/pragma.html#pragfunc) introduced in SQLite 3.20:
        `SELECT user_version FROM pragma_user_version;`

        Parameters:
            T: The return type.
            F: The type of the transform function.

        Args:
            pragma: The name of the pragma.
            transform: A function (or capturing closure) that takes a `Row` and returns the desired type.
            schema: Optional schema name (e.g., "main", "temp").

        Returns:
            The value returned by the pragma.

        Raises:
            SqliteError: If the query fails or no rows are returned.
            QueryReturnedNoRowsError: If the query returned no rows.
            InvalidPragmaKeywordError: If the pragma name is invalid.

        #### Example:

        ```mojo
        from slight import Connection, Row

        def get_int(r: Row) raises SqliteError -> Int:
            return r.get[Int](0)

        def main() raises:
            var db = Connection.open_in_memory()
            var user_version = db.pragma_query_value[get_int]("user_version")
            print(user_version)
        ```
        """
        var query = Sql()
        query.push_pragma(pragma, schema)
        return self._first_row(String(query), transform^)

    def pragma_query[
        F: RowTransformFn[NoneType], //
    ](mut self, schema: Optional[String], pragma: String, var callback: F) raises SlightError:
        """Query the current rows/values of a pragma.

        Prefer [PRAGMA function](https://sqlite.org/pragma.html#pragfunc) introduced in SQLite 3.20:
        `SELECT * FROM pragma_collation_list;`

        Parameters:
            F: The type of the callback.

        Args:
            schema: Optional schema name (e.g., "main", "temp").
            pragma: The name of the pragma.
            callback: A function (or capturing closure) called with each row.

        Raises:
            SqliteError: If any underlying SQLite calls fail.
            RowTransformError: If `callback` raises.
            InvalidPragmaKeywordError: If an invalid pragma keyword is provided.
            NoStatementError: If multiple statements are found in the SQL string.
            MultipleStatementError: If multiple statements are found in the SQL string.

        #### Example:

        ```mojo
        from slight import Connection, Row

        def print_collation(r: Row) raises:
            var name = r.get[String](1)
            print(name)

        def main() raises:
            var db = Connection.open_in_memory()
            db.pragma_query(None, "collation_list", print_collation)
        ```
        """
        var query = Sql()
        query.push_pragma(pragma, schema)
        var stmt = self.prepare(String(query))
        var rows = stmt.query(())
        for row in rows:
            try:
                callback(row)
            except e:
                raise SlightError(RowTransformError(e^))
        rows.raise_if_error()

    def pragma[
        T: AnyType, F: RowTransformFn[NoneType], //
    ](mut self, pragma: StringSpan, value: T, var callback: F, schema: Optional[String] = None) raises SlightError:
        """Query the current value(s) of a pragma associated with a value.

        This method can be used with query-only pragmas which need an argument
        (e.g., `table_info('one_tbl')`) or pragmas which return value(s)
        (e.g., `integrity_check`).

        Prefer [PRAGMA function](https://sqlite.org/pragma.html#pragfunc) introduced in SQLite 3.20:
        `SELECT * FROM pragma_table_info(?1);`

        Parameters:
            T: The type of the value argument. Must conform to `ToSQL`.
            F: The type of the callback.

        Args:
            pragma: The name of the pragma.
            value: The value argument for the pragma.
            callback: A function (or capturing closure) called with each row.
            schema: Optional schema name (e.g., "main", "temp").

        Raises:
            SqliteError: If any underlying SQLite calls fail.
            RowTransformError: If `callback` raises.
            InvalidPragmaKeywordError: If an invalid pragma keyword is provided.
            InvalidPragmaValueError: If an invalid pragma value is provided.
            NoStatementError: If multiple statements are found in the SQL string.
            MultipleStatementError: If multiple statements are found in the SQL string.

        #### Example:

        ```mojo
        from slight import Connection, Row

        def print_column(r: Row) raises:
            var col = r.get[String](1)
            print(col)

        def main() raises:
            var db = Connection.open_in_memory()
            db.pragma("table_info", "sqlite_master", print_column)
        ```
        """
        comptime assert conforms_to(
            T, ToSQL
        ), t"`value` must conform to `ToSQL` trait. {reflect[T].name()} does not conform to `ToSQL`."

        var sql = Sql()
        sql.push_pragma(pragma, schema)
        # The argument may be either in parentheses or separated by an equal sign
        sql.open_brace()
        sql.push_value(value)
        sql.close_brace()
        var stmt = self.prepare(String(sql))
        var rows = stmt.query(())

        for row in rows:
            try:
                callback(row)
            except e:
                raise SlightError(RowTransformError(e^))
        rows.raise_if_error()

    def pragma_update[
        T: AnyType, //
    ](mut self, pragma: StringSpan, value: T, schema: Optional[String] = None) raises SlightError:
        """Set a new value to a pragma.

        Some pragmas will return the updated value which cannot be retrieved
        with this method. Use `pragma_update_and_check()` for those cases.

        Parameters;
            T: The type of the value argument. Must conform to the `ToSQL` trait.

        Args:
            pragma: The name of the pragma.
            value: The new value for the pragma. Must conform to `ToSQL`.
            schema: Optional schema name (e.g., "main", "temp").

        Raises:
            SqliteError: If any underlying SQLite calls fail.
            InvalidPragmaKeywordError: If an invalid pragma keyword is provided.
            InvalidPragmaValueError: If an invalid pragma value is provided.
            NoStatementError: If multiple statements are found in the SQL string.
            MultipleStatementError: If multiple statements are found in the SQL string.

        #### Example:

        ```mojo
        from slight import Connection

        def main() raises:
            var db = Connection.open_in_memory()
            db.pragma_update("user_version", 1)
        ```
        """
        var sql = Sql()
        sql.push_pragma(pragma, schema)
        # The argument may be either in parentheses or separated by an equal sign
        sql.push_equal_sign()
        sql.push_value(value)
        self.execute_batch(String(sql))

    def pragma_update_and_check[
        T: Movable, F: RowTransformFn[T], V: AnyType, //
    ](
        mut self, pragma: StringSpan, value: V, var transform: F, schema: Optional[String] = None
    ) raises SlightError -> T:
        """Set a new value to a pragma and return the updated value.

        Only a few pragmas automatically return the updated value.

        Parameters:
            T: The return type.
            F: The type of the transform function.
            V: The type of the value argument. Must conform to the `ToSQL` trait.

        Args:
            pragma: The name of the pragma.
            value: The new value for the pragma. Must conform to `ToSQL`.
            transform: A function (or capturing closure) that takes a `Row` and returns the desired type.
            schema: Optional schema name (e.g., "main", "temp").

        Returns:
            The value returned by the pragma after update.

        Raises:
            SqliteError: If any underlying SQLite calls fail.
            InvalidPragmaKeywordError: If an invalid pragma keyword is provided.
            InvalidPragmaValueError: If an invalid pragma value is provided.
            NoStatementError: If multiple statements are found in the SQL string.
            MultipleStatementError: If multiple statements are found in the SQL string.

        #### Example:

        ```mojo
        from slight import Connection, Row

        def get_string(r: Row) raises SqliteError -> String:
            return r.get[String](0)

        def main() raises:
            var db = Connection.open_in_memory()
            var mode = db.pragma_update_and_check[get_string](
                "journal_mode", "OFF"
            )
            print(mode)
        ```
        """
        comptime assert conforms_to(
            V, ToSQL
        ), t"`value` must conform to `ToSQL` trait. {reflect[V].name()} does not conform to `ToSQL`."

        var sql = Sql()
        sql.push_pragma(pragma, schema)
        # The argument may be either in parentheses or separated by an equal sign
        sql.push_equal_sign()
        sql.push_value(value)
        return self._first_row(String(sql), transform^)

    # TODO: V should be constrained to ToSQL.
    def create_scalar_function[
        P: MoveDestructible, V: MoveDestructible, //, x_func: ScalarUDF[V]
    ](
        mut self,
        var fn_name: String,
        n_arg: Int,
        var user_data: P,
        flags: FunctionFlags = FunctionFlags.UTF8 | FunctionFlags.DETERMINISTIC,
    ) raises SqliteError:
        """Attach a user-defined scalar function to a database connection.

        The function will remain available until the connection is closed or
        until it is explicitly removed via `remove_function`.

        For scalar functions, only `x_func` is used. The xStep and xFinal
        callbacks are set to NULL internally, as required by SQLite.

        Parameters:
            P: The type of the application data to pass to the callback. Must be Movable and Deinitable.
            V: The return type of the scalar function. Must conform to `ToSQL`.
            x_func: The scalar function callback implementation.

        Args:
            fn_name: Name of the SQL function to create.
            n_arg: Number of arguments the function accepts (-1 for variable number).
            user_data: Data that is passed to the callback when the function is called. Can be used to store context or state for the function. Ownership moves to SQLite, which frees it when the function is removed or replaced, or the connection is closed; pass `value.copy()` to keep your own copy, or an `ArcPointer` to share state.
            flags: Function flags (encoding, determinism, etc.). Defaults to UTF-8 encoding and deterministic behavior.

        Raises:
            Error: If the function could not be attached to the connection.
        """
        # For scalar functions, SQLite requires xFunc to be non-NULL and
        # xStep/xFinal to be NULL. We call the raw C API directly to pass
        # NULL for the unused callbacks.
        var result = self.db.create_scalar_function[x_func](fn_name, n_arg, flags, user_data^)
        self.raise_if_error(result)

    # TODO: When extensions work, switch to ToSQL
    def create_scalar_function[
        V: MoveDestructible, //, x_func: ScalarUDF[V]
    ](
        mut self,
        var fn_name: String,
        n_arg: Int,
        flags: FunctionFlags = FunctionFlags.UTF8 | FunctionFlags.DETERMINISTIC,
    ) raises SqliteError:
        """Attach a user-defined scalar function to a database connection.

        The function will remain available until the connection is closed or
        until it is explicitly removed via `remove_function`.

        For scalar functions, only `x_func` is used. The xStep and xFinal
        callbacks are set to NULL internally, as required by SQLite.

        Parameters:
            V: The return type of the scalar function. Must conform to `ToSQL`.
            x_func: The scalar function callback implementation.

        Args:
            fn_name: Name of the SQL function to create.
            n_arg: Number of arguments the function accepts (-1 for variable number).
            flags: Function flags (encoding, determinism, etc.).

        Raises:
            SqliteError: If the function could not be attached to the connection.
        """
        # For scalar functions, SQLite requires xFunc to be non-NULL and
        # xStep/xFinal to be NULL. We call the raw C API directly to pass
        # NULL for the unused callbacks.
        comptime assert conforms_to(
            V, ToSQL
        ), t"Return type V must conform to `ToSQL` trait. {reflect[V].name()} does not conform to `ToSQL`."

        var result = self.db.create_scalar_function[x_func](fn_name, n_arg, flags)
        self.raise_if_error(result)

    # BEGIN GENERATED by scripts/generate_typed_functions.py

    def create_scalar_function[
        R: MoveDestructible,
        //,
        func: def() raises thin -> R,
    ](
        mut self,
        var fn_name: String,
        *,
        flags: FunctionFlags = FunctionFlags.UTF8 | FunctionFlags.DETERMINISTIC,
    ) raises SqliteError:
        """Registers a Mojo function that takes no arguments as an SQL function.

        See the overload for a function with 1 argument for how arguments, NULLs and errors are handled.

        Parameters:
            R: The type of the result.
            func: The function to register.

        Args:
            fn_name: Name of the SQL function to create.
            flags: Function flags. The default says that `func` always returns the same result for the same
                arguments; leave out `DETERMINISTIC` if it doesn't.

        Raises:
            SqliteError: If the function could not be attached to the connection.
        """
        comptime if _is_typed_function[R]():
            self.create_scalar_function[_typed_scalar0[func]](fn_name^, 0, flags)
        else:
            _reject_function[R]()

    def create_scalar_function[
        A1: MoveDestructible,
        R: MoveDestructible,
        //,
        func: def(A1) raises thin -> R,
    ](
        mut self,
        var fn_name: String,
        *,
        flags: FunctionFlags = FunctionFlags.UTF8 | FunctionFlags.DETERMINISTIC,
    ) raises SqliteError:
        """Registers a Mojo function that takes 1 argument as an SQL function.

        The argument count and types come from `func`. Arguments can be any type that implements `FromSQL`, and the
        result any type that implements `ToSQL`. Functions with up to 8 arguments are supported.

        If an argument is NULL, the result is NULL and `func` isn't called, unless that argument is an `Optional`
        or a `Value`, which receive the NULL. Return an empty `Optional` for a NULL result. If `func` raises or an
        argument has the wrong type, the query fails with that error.

        Registering the same name with another number of arguments adds an overload. For a variable number of
        arguments, or to use `Context`, pass `n_arg` and a function that takes a `Context`.

        ```mojo
        from slight import Connection

        def halve(x: Float64) -> Float64:
            return x / 2

        def main() raises:
            var db = Connection.open_in_memory()
            db.create_scalar_function[halve]("halve")
            print(db.one_column[Float64]("SELECT halve(10.0)"))  # 5.0
        ```

        Parameters:
            A1: The type of the first argument.
            R: The type of the result.
            func: The function to register.

        Args:
            fn_name: Name of the SQL function to create.
            flags: Function flags. The default says that `func` always returns the same result for the same
                arguments; leave out `DETERMINISTIC` if it doesn't.

        Raises:
            SqliteError: If the function could not be attached to the connection.
        """
        comptime if _is_typed_function[R, A1]():
            self.create_scalar_function[_typed_scalar1[func]](fn_name^, 1, flags)
        else:
            _reject_function[R, A1]()

    def create_scalar_function[
        A1: MoveDestructible,
        A2: MoveDestructible,
        R: MoveDestructible,
        //,
        func: def(A1, A2) raises thin -> R,
    ](
        mut self,
        var fn_name: String,
        *,
        flags: FunctionFlags = FunctionFlags.UTF8 | FunctionFlags.DETERMINISTIC,
    ) raises SqliteError:
        """Registers a Mojo function that takes 2 arguments as an SQL function.

        See the overload for a function with 1 argument for how arguments, NULLs and errors are handled.

        Parameters:
            A1: The type of the first argument.
            A2: The type of the second argument.
            R: The type of the result.
            func: The function to register.

        Args:
            fn_name: Name of the SQL function to create.
            flags: Function flags. The default says that `func` always returns the same result for the same
                arguments; leave out `DETERMINISTIC` if it doesn't.

        Raises:
            SqliteError: If the function could not be attached to the connection.
        """
        comptime if _is_typed_function[R, A1, A2]():
            self.create_scalar_function[_typed_scalar2[func]](fn_name^, 2, flags)
        else:
            _reject_function[R, A1, A2]()

    def create_scalar_function[
        A1: MoveDestructible,
        A2: MoveDestructible,
        A3: MoveDestructible,
        R: MoveDestructible,
        //,
        func: def(A1, A2, A3) raises thin -> R,
    ](
        mut self,
        var fn_name: String,
        *,
        flags: FunctionFlags = FunctionFlags.UTF8 | FunctionFlags.DETERMINISTIC,
    ) raises SqliteError:
        """Registers a Mojo function that takes 3 arguments as an SQL function.

        See the overload for a function with 1 argument for how arguments, NULLs and errors are handled.

        Parameters:
            A1: The type of the first argument.
            A2: The type of the second argument.
            A3: The type of the third argument.
            R: The type of the result.
            func: The function to register.

        Args:
            fn_name: Name of the SQL function to create.
            flags: Function flags. The default says that `func` always returns the same result for the same
                arguments; leave out `DETERMINISTIC` if it doesn't.

        Raises:
            SqliteError: If the function could not be attached to the connection.
        """
        comptime if _is_typed_function[R, A1, A2, A3]():
            self.create_scalar_function[_typed_scalar3[func]](fn_name^, 3, flags)
        else:
            _reject_function[R, A1, A2, A3]()

    def create_scalar_function[
        A1: MoveDestructible,
        A2: MoveDestructible,
        A3: MoveDestructible,
        A4: MoveDestructible,
        R: MoveDestructible,
        //,
        func: def(A1, A2, A3, A4) raises thin -> R,
    ](
        mut self,
        var fn_name: String,
        *,
        flags: FunctionFlags = FunctionFlags.UTF8 | FunctionFlags.DETERMINISTIC,
    ) raises SqliteError:
        """Registers a Mojo function that takes 4 arguments as an SQL function.

        See the overload for a function with 1 argument for how arguments, NULLs and errors are handled.

        Parameters:
            A1: The type of the first argument.
            A2: The type of the second argument.
            A3: The type of the third argument.
            A4: The type of the fourth argument.
            R: The type of the result.
            func: The function to register.

        Args:
            fn_name: Name of the SQL function to create.
            flags: Function flags. The default says that `func` always returns the same result for the same
                arguments; leave out `DETERMINISTIC` if it doesn't.

        Raises:
            SqliteError: If the function could not be attached to the connection.
        """
        comptime if _is_typed_function[R, A1, A2, A3, A4]():
            self.create_scalar_function[_typed_scalar4[func]](fn_name^, 4, flags)
        else:
            _reject_function[R, A1, A2, A3, A4]()

    def create_scalar_function[
        A1: MoveDestructible,
        A2: MoveDestructible,
        A3: MoveDestructible,
        A4: MoveDestructible,
        A5: MoveDestructible,
        R: MoveDestructible,
        //,
        func: def(A1, A2, A3, A4, A5) raises thin -> R,
    ](
        mut self,
        var fn_name: String,
        *,
        flags: FunctionFlags = FunctionFlags.UTF8 | FunctionFlags.DETERMINISTIC,
    ) raises SqliteError:
        """Registers a Mojo function that takes 5 arguments as an SQL function.

        See the overload for a function with 1 argument for how arguments, NULLs and errors are handled.

        Parameters:
            A1: The type of the first argument.
            A2: The type of the second argument.
            A3: The type of the third argument.
            A4: The type of the fourth argument.
            A5: The type of the fifth argument.
            R: The type of the result.
            func: The function to register.

        Args:
            fn_name: Name of the SQL function to create.
            flags: Function flags. The default says that `func` always returns the same result for the same
                arguments; leave out `DETERMINISTIC` if it doesn't.

        Raises:
            SqliteError: If the function could not be attached to the connection.
        """
        comptime if _is_typed_function[R, A1, A2, A3, A4, A5]():
            self.create_scalar_function[_typed_scalar5[func]](fn_name^, 5, flags)
        else:
            _reject_function[R, A1, A2, A3, A4, A5]()

    def create_scalar_function[
        A1: MoveDestructible,
        A2: MoveDestructible,
        A3: MoveDestructible,
        A4: MoveDestructible,
        A5: MoveDestructible,
        A6: MoveDestructible,
        R: MoveDestructible,
        //,
        func: def(A1, A2, A3, A4, A5, A6) raises thin -> R,
    ](
        mut self,
        var fn_name: String,
        *,
        flags: FunctionFlags = FunctionFlags.UTF8 | FunctionFlags.DETERMINISTIC,
    ) raises SqliteError:
        """Registers a Mojo function that takes 6 arguments as an SQL function.

        See the overload for a function with 1 argument for how arguments, NULLs and errors are handled.

        Parameters:
            A1: The type of the first argument.
            A2: The type of the second argument.
            A3: The type of the third argument.
            A4: The type of the fourth argument.
            A5: The type of the fifth argument.
            A6: The type of the sixth argument.
            R: The type of the result.
            func: The function to register.

        Args:
            fn_name: Name of the SQL function to create.
            flags: Function flags. The default says that `func` always returns the same result for the same
                arguments; leave out `DETERMINISTIC` if it doesn't.

        Raises:
            SqliteError: If the function could not be attached to the connection.
        """
        comptime if _is_typed_function[R, A1, A2, A3, A4, A5, A6]():
            self.create_scalar_function[_typed_scalar6[func]](fn_name^, 6, flags)
        else:
            _reject_function[R, A1, A2, A3, A4, A5, A6]()

    def create_scalar_function[
        A1: MoveDestructible,
        A2: MoveDestructible,
        A3: MoveDestructible,
        A4: MoveDestructible,
        A5: MoveDestructible,
        A6: MoveDestructible,
        A7: MoveDestructible,
        R: MoveDestructible,
        //,
        func: def(A1, A2, A3, A4, A5, A6, A7) raises thin -> R,
    ](
        mut self,
        var fn_name: String,
        *,
        flags: FunctionFlags = FunctionFlags.UTF8 | FunctionFlags.DETERMINISTIC,
    ) raises SqliteError:
        """Registers a Mojo function that takes 7 arguments as an SQL function.

        See the overload for a function with 1 argument for how arguments, NULLs and errors are handled.

        Parameters:
            A1: The type of the first argument.
            A2: The type of the second argument.
            A3: The type of the third argument.
            A4: The type of the fourth argument.
            A5: The type of the fifth argument.
            A6: The type of the sixth argument.
            A7: The type of the seventh argument.
            R: The type of the result.
            func: The function to register.

        Args:
            fn_name: Name of the SQL function to create.
            flags: Function flags. The default says that `func` always returns the same result for the same
                arguments; leave out `DETERMINISTIC` if it doesn't.

        Raises:
            SqliteError: If the function could not be attached to the connection.
        """
        comptime if _is_typed_function[R, A1, A2, A3, A4, A5, A6, A7]():
            self.create_scalar_function[_typed_scalar7[func]](fn_name^, 7, flags)
        else:
            _reject_function[R, A1, A2, A3, A4, A5, A6, A7]()

    def create_scalar_function[
        A1: MoveDestructible,
        A2: MoveDestructible,
        A3: MoveDestructible,
        A4: MoveDestructible,
        A5: MoveDestructible,
        A6: MoveDestructible,
        A7: MoveDestructible,
        A8: MoveDestructible,
        R: MoveDestructible,
        //,
        func: def(A1, A2, A3, A4, A5, A6, A7, A8) raises thin -> R,
    ](
        mut self,
        var fn_name: String,
        *,
        flags: FunctionFlags = FunctionFlags.UTF8 | FunctionFlags.DETERMINISTIC,
    ) raises SqliteError:
        """Registers a Mojo function that takes 8 arguments as an SQL function.

        See the overload for a function with 1 argument for how arguments, NULLs and errors are handled.

        Parameters:
            A1: The type of the first argument.
            A2: The type of the second argument.
            A3: The type of the third argument.
            A4: The type of the fourth argument.
            A5: The type of the fifth argument.
            A6: The type of the sixth argument.
            A7: The type of the seventh argument.
            A8: The type of the eighth argument.
            R: The type of the result.
            func: The function to register.

        Args:
            fn_name: Name of the SQL function to create.
            flags: Function flags. The default says that `func` always returns the same result for the same
                arguments; leave out `DETERMINISTIC` if it doesn't.

        Raises:
            SqliteError: If the function could not be attached to the connection.
        """
        comptime if _is_typed_function[R, A1, A2, A3, A4, A5, A6, A7, A8]():
            self.create_scalar_function[_typed_scalar8[func]](fn_name^, 8, flags)
        else:
            _reject_function[R, A1, A2, A3, A4, A5, A6, A7, A8]()

    def create_aggregate_function[
        S: AggregateState,
        A1: MoveDestructible,
        //,
        step: def(mut S, A1) raises thin -> None,
    ](
        mut self,
        var fn_name: String,
        *,
        flags: FunctionFlags = FunctionFlags.UTF8 | FunctionFlags.DETERMINISTIC,
    ) raises SqliteError:
        """Registers an aggregate function that takes 1 argument, from a state type and its functions.

        The type of `step`'s first argument is the state: each group gets a new one, `step` updates it for each row,
        and its `finalize` returns the result. The argument count and types come from the rest of `step`'s arguments.
        They can be any type that implements `FromSQL`, and the result any type that implements `ToSQL`. Up to 8
        arguments are supported, besides the state.

        If an argument is NULL, the row is skipped, unless that argument is an `Optional` or a `Value`, which receive
        the NULL. If no rows were aggregated, `finalize` is called on a new state. If a function raises or an argument
        has the wrong type, the query fails with that error.

        Registering the same name with another number of arguments adds an overload. For a variable number of
        arguments, or to use `Context`, pass `n_arg` and functions that take a `Context`.

        ```mojo
        from slight import AggregateState, Connection

        struct Longest(AggregateState):
            comptime Result = Int
            var length: Int

            def __init__(out self):
                self.length = 0

            def step(mut self, text: String):
                self.length = max(self.length, text.byte_length())

            def finalize(self) -> Int:
                return self.length

        def main() raises:
            var db = Connection.open_in_memory()
            db.create_aggregate_function[Longest.step]("longest")
            print(db.one_column[Int]("SELECT longest(value) FROM json_each('[\"a\", \"abc\"]')"))  # 3
        ```

        Parameters:
            S: The type of the state.
            A1: The type of the first argument.
            step: The function that adds a row to the state.

        Args:
            fn_name: Name of the SQL function to create.
            flags: Function flags. The default says that the function always returns the same result for the same
                rows; leave out `DETERMINISTIC` if it doesn't.

        Raises:
            SqliteError: If the function could not be attached to the connection.
        """
        comptime if _is_typed_function[S.Result, A1]():
            self.create_aggregate_function[_typed_init[S], _typed_step1[step], _typed_final[S]](fn_name^, 1, flags)
        else:
            _reject_function[S.Result, A1]()

    def create_aggregate_function[
        S: AggregateState,
        A1: MoveDestructible,
        A2: MoveDestructible,
        //,
        step: def(mut S, A1, A2) raises thin -> None,
    ](
        mut self,
        var fn_name: String,
        *,
        flags: FunctionFlags = FunctionFlags.UTF8 | FunctionFlags.DETERMINISTIC,
    ) raises SqliteError:
        """Registers an aggregate function that takes 2 arguments, from a state type and its functions.

        See the overload for a function with 1 argument for how the state, arguments, NULLs and errors are handled.

        Parameters:
            S: The type of the state.
            A1: The type of the first argument.
            A2: The type of the second argument.
            step: The function that adds a row to the state.

        Args:
            fn_name: Name of the SQL function to create.
            flags: Function flags. The default says that the function always returns the same result for the same
                rows; leave out `DETERMINISTIC` if it doesn't.

        Raises:
            SqliteError: If the function could not be attached to the connection.
        """
        comptime if _is_typed_function[S.Result, A1, A2]():
            self.create_aggregate_function[_typed_init[S], _typed_step2[step], _typed_final[S]](fn_name^, 2, flags)
        else:
            _reject_function[S.Result, A1, A2]()

    def create_aggregate_function[
        S: AggregateState,
        A1: MoveDestructible,
        A2: MoveDestructible,
        A3: MoveDestructible,
        //,
        step: def(mut S, A1, A2, A3) raises thin -> None,
    ](
        mut self,
        var fn_name: String,
        *,
        flags: FunctionFlags = FunctionFlags.UTF8 | FunctionFlags.DETERMINISTIC,
    ) raises SqliteError:
        """Registers an aggregate function that takes 3 arguments, from a state type and its functions.

        See the overload for a function with 1 argument for how the state, arguments, NULLs and errors are handled.

        Parameters:
            S: The type of the state.
            A1: The type of the first argument.
            A2: The type of the second argument.
            A3: The type of the third argument.
            step: The function that adds a row to the state.

        Args:
            fn_name: Name of the SQL function to create.
            flags: Function flags. The default says that the function always returns the same result for the same
                rows; leave out `DETERMINISTIC` if it doesn't.

        Raises:
            SqliteError: If the function could not be attached to the connection.
        """
        comptime if _is_typed_function[S.Result, A1, A2, A3]():
            self.create_aggregate_function[_typed_init[S], _typed_step3[step], _typed_final[S]](fn_name^, 3, flags)
        else:
            _reject_function[S.Result, A1, A2, A3]()

    def create_aggregate_function[
        S: AggregateState,
        A1: MoveDestructible,
        A2: MoveDestructible,
        A3: MoveDestructible,
        A4: MoveDestructible,
        //,
        step: def(mut S, A1, A2, A3, A4) raises thin -> None,
    ](
        mut self,
        var fn_name: String,
        *,
        flags: FunctionFlags = FunctionFlags.UTF8 | FunctionFlags.DETERMINISTIC,
    ) raises SqliteError:
        """Registers an aggregate function that takes 4 arguments, from a state type and its functions.

        See the overload for a function with 1 argument for how the state, arguments, NULLs and errors are handled.

        Parameters:
            S: The type of the state.
            A1: The type of the first argument.
            A2: The type of the second argument.
            A3: The type of the third argument.
            A4: The type of the fourth argument.
            step: The function that adds a row to the state.

        Args:
            fn_name: Name of the SQL function to create.
            flags: Function flags. The default says that the function always returns the same result for the same
                rows; leave out `DETERMINISTIC` if it doesn't.

        Raises:
            SqliteError: If the function could not be attached to the connection.
        """
        comptime if _is_typed_function[S.Result, A1, A2, A3, A4]():
            self.create_aggregate_function[_typed_init[S], _typed_step4[step], _typed_final[S]](fn_name^, 4, flags)
        else:
            _reject_function[S.Result, A1, A2, A3, A4]()

    def create_aggregate_function[
        S: AggregateState,
        A1: MoveDestructible,
        A2: MoveDestructible,
        A3: MoveDestructible,
        A4: MoveDestructible,
        A5: MoveDestructible,
        //,
        step: def(mut S, A1, A2, A3, A4, A5) raises thin -> None,
    ](
        mut self,
        var fn_name: String,
        *,
        flags: FunctionFlags = FunctionFlags.UTF8 | FunctionFlags.DETERMINISTIC,
    ) raises SqliteError:
        """Registers an aggregate function that takes 5 arguments, from a state type and its functions.

        See the overload for a function with 1 argument for how the state, arguments, NULLs and errors are handled.

        Parameters:
            S: The type of the state.
            A1: The type of the first argument.
            A2: The type of the second argument.
            A3: The type of the third argument.
            A4: The type of the fourth argument.
            A5: The type of the fifth argument.
            step: The function that adds a row to the state.

        Args:
            fn_name: Name of the SQL function to create.
            flags: Function flags. The default says that the function always returns the same result for the same
                rows; leave out `DETERMINISTIC` if it doesn't.

        Raises:
            SqliteError: If the function could not be attached to the connection.
        """
        comptime if _is_typed_function[S.Result, A1, A2, A3, A4, A5]():
            self.create_aggregate_function[_typed_init[S], _typed_step5[step], _typed_final[S]](fn_name^, 5, flags)
        else:
            _reject_function[S.Result, A1, A2, A3, A4, A5]()

    def create_aggregate_function[
        S: AggregateState,
        A1: MoveDestructible,
        A2: MoveDestructible,
        A3: MoveDestructible,
        A4: MoveDestructible,
        A5: MoveDestructible,
        A6: MoveDestructible,
        //,
        step: def(mut S, A1, A2, A3, A4, A5, A6) raises thin -> None,
    ](
        mut self,
        var fn_name: String,
        *,
        flags: FunctionFlags = FunctionFlags.UTF8 | FunctionFlags.DETERMINISTIC,
    ) raises SqliteError:
        """Registers an aggregate function that takes 6 arguments, from a state type and its functions.

        See the overload for a function with 1 argument for how the state, arguments, NULLs and errors are handled.

        Parameters:
            S: The type of the state.
            A1: The type of the first argument.
            A2: The type of the second argument.
            A3: The type of the third argument.
            A4: The type of the fourth argument.
            A5: The type of the fifth argument.
            A6: The type of the sixth argument.
            step: The function that adds a row to the state.

        Args:
            fn_name: Name of the SQL function to create.
            flags: Function flags. The default says that the function always returns the same result for the same
                rows; leave out `DETERMINISTIC` if it doesn't.

        Raises:
            SqliteError: If the function could not be attached to the connection.
        """
        comptime if _is_typed_function[S.Result, A1, A2, A3, A4, A5, A6]():
            self.create_aggregate_function[_typed_init[S], _typed_step6[step], _typed_final[S]](fn_name^, 6, flags)
        else:
            _reject_function[S.Result, A1, A2, A3, A4, A5, A6]()

    def create_aggregate_function[
        S: AggregateState,
        A1: MoveDestructible,
        A2: MoveDestructible,
        A3: MoveDestructible,
        A4: MoveDestructible,
        A5: MoveDestructible,
        A6: MoveDestructible,
        A7: MoveDestructible,
        //,
        step: def(mut S, A1, A2, A3, A4, A5, A6, A7) raises thin -> None,
    ](
        mut self,
        var fn_name: String,
        *,
        flags: FunctionFlags = FunctionFlags.UTF8 | FunctionFlags.DETERMINISTIC,
    ) raises SqliteError:
        """Registers an aggregate function that takes 7 arguments, from a state type and its functions.

        See the overload for a function with 1 argument for how the state, arguments, NULLs and errors are handled.

        Parameters:
            S: The type of the state.
            A1: The type of the first argument.
            A2: The type of the second argument.
            A3: The type of the third argument.
            A4: The type of the fourth argument.
            A5: The type of the fifth argument.
            A6: The type of the sixth argument.
            A7: The type of the seventh argument.
            step: The function that adds a row to the state.

        Args:
            fn_name: Name of the SQL function to create.
            flags: Function flags. The default says that the function always returns the same result for the same
                rows; leave out `DETERMINISTIC` if it doesn't.

        Raises:
            SqliteError: If the function could not be attached to the connection.
        """
        comptime if _is_typed_function[S.Result, A1, A2, A3, A4, A5, A6, A7]():
            self.create_aggregate_function[_typed_init[S], _typed_step7[step], _typed_final[S]](fn_name^, 7, flags)
        else:
            _reject_function[S.Result, A1, A2, A3, A4, A5, A6, A7]()

    def create_aggregate_function[
        S: AggregateState,
        A1: MoveDestructible,
        A2: MoveDestructible,
        A3: MoveDestructible,
        A4: MoveDestructible,
        A5: MoveDestructible,
        A6: MoveDestructible,
        A7: MoveDestructible,
        A8: MoveDestructible,
        //,
        step: def(mut S, A1, A2, A3, A4, A5, A6, A7, A8) raises thin -> None,
    ](
        mut self,
        var fn_name: String,
        *,
        flags: FunctionFlags = FunctionFlags.UTF8 | FunctionFlags.DETERMINISTIC,
    ) raises SqliteError:
        """Registers an aggregate function that takes 8 arguments, from a state type and its functions.

        See the overload for a function with 1 argument for how the state, arguments, NULLs and errors are handled.

        Parameters:
            S: The type of the state.
            A1: The type of the first argument.
            A2: The type of the second argument.
            A3: The type of the third argument.
            A4: The type of the fourth argument.
            A5: The type of the fifth argument.
            A6: The type of the sixth argument.
            A7: The type of the seventh argument.
            A8: The type of the eighth argument.
            step: The function that adds a row to the state.

        Args:
            fn_name: Name of the SQL function to create.
            flags: Function flags. The default says that the function always returns the same result for the same
                rows; leave out `DETERMINISTIC` if it doesn't.

        Raises:
            SqliteError: If the function could not be attached to the connection.
        """
        comptime if _is_typed_function[S.Result, A1, A2, A3, A4, A5, A6, A7, A8]():
            self.create_aggregate_function[_typed_init[S], _typed_step8[step], _typed_final[S]](fn_name^, 8, flags)
        else:
            _reject_function[S.Result, A1, A2, A3, A4, A5, A6, A7, A8]()

    def create_window_function[
        S: AggregateState & Copyable,
        A1: MoveDestructible,
        //,
        step: def(mut S, A1) raises thin -> None,
        inverse: def(mut S, A1) raises thin -> None,
    ](
        mut self,
        var fn_name: String,
        *,
        flags: FunctionFlags = FunctionFlags.UTF8 | FunctionFlags.DETERMINISTIC,
    ) raises SlightError:
        """Registers a window function that takes 1 argument, from a state type and its functions.

        This is like registering an aggregate function from `step`, which the result can also be used as, with an
        `inverse` that undoes `step` for a row that leaves the window. SQLite passes it the same arguments, and it is
        also skipped for a row with a NULL argument. `finalize` is called for every row of the result, on a copy of
        the state.

        ```mojo
        from slight import AggregateState, Connection

        struct Sum(AggregateState, Copyable):
            comptime Result = Int
            var total: Int

            def __init__(out self):
                self.total = 0

            def step(mut self, x: Int):
                self.total += x

            def inverse(mut self, x: Int):
                self.total -= x

            def finalize(self) -> Int:
                return self.total

        def main() raises:
            var db = Connection.open_in_memory()
            db.create_window_function[Sum.step, Sum.inverse]("my_sum")
            var stmt = db.prepare(
                "SELECT my_sum(value) OVER (ORDER BY value ROWS 1 PRECEDING) FROM json_each('[1, 2, 3]')"
            )
            for row in stmt.query():
                print(row.get[Int](0))  # 1, 3, 5
        ```

        Parameters:
            S: The type of the state.
            A1: The type of the first argument.
            step: The function that adds a row to the state.
            inverse: The function that removes a row from the state.

        Args:
            fn_name: Name of the SQL function to create.
            flags: Function flags. The default says that the function always returns the same result for the same
                rows; leave out `DETERMINISTIC` if it doesn't.

        Raises:
            SqliteError: If the function could not be attached to the connection.
            FunctionUnavailableError: If the loaded libsqlite3 does not provide `sqlite3_create_window_function`.
        """
        comptime if _is_typed_function[S.Result, A1]():
            self.create_window_function[
                _typed_init[S], _typed_step1[step], _typed_final[S], _typed_value[S], _typed_step1[inverse]
            ](fn_name^, 1, flags)
        else:
            _reject_function[S.Result, A1]()

    def create_window_function[
        S: AggregateState & Copyable,
        A1: MoveDestructible,
        A2: MoveDestructible,
        //,
        step: def(mut S, A1, A2) raises thin -> None,
        inverse: def(mut S, A1, A2) raises thin -> None,
    ](
        mut self,
        var fn_name: String,
        *,
        flags: FunctionFlags = FunctionFlags.UTF8 | FunctionFlags.DETERMINISTIC,
    ) raises SlightError:
        """Registers a window function that takes 2 arguments, from a state type and its functions.

        See the overload for a function with 1 argument for how the state, arguments, NULLs and errors are handled.

        Parameters:
            S: The type of the state.
            A1: The type of the first argument.
            A2: The type of the second argument.
            step: The function that adds a row to the state.
            inverse: The function that removes a row from the state.

        Args:
            fn_name: Name of the SQL function to create.
            flags: Function flags. The default says that the function always returns the same result for the same
                rows; leave out `DETERMINISTIC` if it doesn't.

        Raises:
            SqliteError: If the function could not be attached to the connection.
            FunctionUnavailableError: If the loaded libsqlite3 does not provide `sqlite3_create_window_function`.
        """
        comptime if _is_typed_function[S.Result, A1, A2]():
            self.create_window_function[
                _typed_init[S], _typed_step2[step], _typed_final[S], _typed_value[S], _typed_step2[inverse]
            ](fn_name^, 2, flags)
        else:
            _reject_function[S.Result, A1, A2]()

    def create_window_function[
        S: AggregateState & Copyable,
        A1: MoveDestructible,
        A2: MoveDestructible,
        A3: MoveDestructible,
        //,
        step: def(mut S, A1, A2, A3) raises thin -> None,
        inverse: def(mut S, A1, A2, A3) raises thin -> None,
    ](
        mut self,
        var fn_name: String,
        *,
        flags: FunctionFlags = FunctionFlags.UTF8 | FunctionFlags.DETERMINISTIC,
    ) raises SlightError:
        """Registers a window function that takes 3 arguments, from a state type and its functions.

        See the overload for a function with 1 argument for how the state, arguments, NULLs and errors are handled.

        Parameters:
            S: The type of the state.
            A1: The type of the first argument.
            A2: The type of the second argument.
            A3: The type of the third argument.
            step: The function that adds a row to the state.
            inverse: The function that removes a row from the state.

        Args:
            fn_name: Name of the SQL function to create.
            flags: Function flags. The default says that the function always returns the same result for the same
                rows; leave out `DETERMINISTIC` if it doesn't.

        Raises:
            SqliteError: If the function could not be attached to the connection.
            FunctionUnavailableError: If the loaded libsqlite3 does not provide `sqlite3_create_window_function`.
        """
        comptime if _is_typed_function[S.Result, A1, A2, A3]():
            self.create_window_function[
                _typed_init[S], _typed_step3[step], _typed_final[S], _typed_value[S], _typed_step3[inverse]
            ](fn_name^, 3, flags)
        else:
            _reject_function[S.Result, A1, A2, A3]()

    def create_window_function[
        S: AggregateState & Copyable,
        A1: MoveDestructible,
        A2: MoveDestructible,
        A3: MoveDestructible,
        A4: MoveDestructible,
        //,
        step: def(mut S, A1, A2, A3, A4) raises thin -> None,
        inverse: def(mut S, A1, A2, A3, A4) raises thin -> None,
    ](
        mut self,
        var fn_name: String,
        *,
        flags: FunctionFlags = FunctionFlags.UTF8 | FunctionFlags.DETERMINISTIC,
    ) raises SlightError:
        """Registers a window function that takes 4 arguments, from a state type and its functions.

        See the overload for a function with 1 argument for how the state, arguments, NULLs and errors are handled.

        Parameters:
            S: The type of the state.
            A1: The type of the first argument.
            A2: The type of the second argument.
            A3: The type of the third argument.
            A4: The type of the fourth argument.
            step: The function that adds a row to the state.
            inverse: The function that removes a row from the state.

        Args:
            fn_name: Name of the SQL function to create.
            flags: Function flags. The default says that the function always returns the same result for the same
                rows; leave out `DETERMINISTIC` if it doesn't.

        Raises:
            SqliteError: If the function could not be attached to the connection.
            FunctionUnavailableError: If the loaded libsqlite3 does not provide `sqlite3_create_window_function`.
        """
        comptime if _is_typed_function[S.Result, A1, A2, A3, A4]():
            self.create_window_function[
                _typed_init[S], _typed_step4[step], _typed_final[S], _typed_value[S], _typed_step4[inverse]
            ](fn_name^, 4, flags)
        else:
            _reject_function[S.Result, A1, A2, A3, A4]()

    def create_window_function[
        S: AggregateState & Copyable,
        A1: MoveDestructible,
        A2: MoveDestructible,
        A3: MoveDestructible,
        A4: MoveDestructible,
        A5: MoveDestructible,
        //,
        step: def(mut S, A1, A2, A3, A4, A5) raises thin -> None,
        inverse: def(mut S, A1, A2, A3, A4, A5) raises thin -> None,
    ](
        mut self,
        var fn_name: String,
        *,
        flags: FunctionFlags = FunctionFlags.UTF8 | FunctionFlags.DETERMINISTIC,
    ) raises SlightError:
        """Registers a window function that takes 5 arguments, from a state type and its functions.

        See the overload for a function with 1 argument for how the state, arguments, NULLs and errors are handled.

        Parameters:
            S: The type of the state.
            A1: The type of the first argument.
            A2: The type of the second argument.
            A3: The type of the third argument.
            A4: The type of the fourth argument.
            A5: The type of the fifth argument.
            step: The function that adds a row to the state.
            inverse: The function that removes a row from the state.

        Args:
            fn_name: Name of the SQL function to create.
            flags: Function flags. The default says that the function always returns the same result for the same
                rows; leave out `DETERMINISTIC` if it doesn't.

        Raises:
            SqliteError: If the function could not be attached to the connection.
            FunctionUnavailableError: If the loaded libsqlite3 does not provide `sqlite3_create_window_function`.
        """
        comptime if _is_typed_function[S.Result, A1, A2, A3, A4, A5]():
            self.create_window_function[
                _typed_init[S], _typed_step5[step], _typed_final[S], _typed_value[S], _typed_step5[inverse]
            ](fn_name^, 5, flags)
        else:
            _reject_function[S.Result, A1, A2, A3, A4, A5]()

    def create_window_function[
        S: AggregateState & Copyable,
        A1: MoveDestructible,
        A2: MoveDestructible,
        A3: MoveDestructible,
        A4: MoveDestructible,
        A5: MoveDestructible,
        A6: MoveDestructible,
        //,
        step: def(mut S, A1, A2, A3, A4, A5, A6) raises thin -> None,
        inverse: def(mut S, A1, A2, A3, A4, A5, A6) raises thin -> None,
    ](
        mut self,
        var fn_name: String,
        *,
        flags: FunctionFlags = FunctionFlags.UTF8 | FunctionFlags.DETERMINISTIC,
    ) raises SlightError:
        """Registers a window function that takes 6 arguments, from a state type and its functions.

        See the overload for a function with 1 argument for how the state, arguments, NULLs and errors are handled.

        Parameters:
            S: The type of the state.
            A1: The type of the first argument.
            A2: The type of the second argument.
            A3: The type of the third argument.
            A4: The type of the fourth argument.
            A5: The type of the fifth argument.
            A6: The type of the sixth argument.
            step: The function that adds a row to the state.
            inverse: The function that removes a row from the state.

        Args:
            fn_name: Name of the SQL function to create.
            flags: Function flags. The default says that the function always returns the same result for the same
                rows; leave out `DETERMINISTIC` if it doesn't.

        Raises:
            SqliteError: If the function could not be attached to the connection.
            FunctionUnavailableError: If the loaded libsqlite3 does not provide `sqlite3_create_window_function`.
        """
        comptime if _is_typed_function[S.Result, A1, A2, A3, A4, A5, A6]():
            self.create_window_function[
                _typed_init[S], _typed_step6[step], _typed_final[S], _typed_value[S], _typed_step6[inverse]
            ](fn_name^, 6, flags)
        else:
            _reject_function[S.Result, A1, A2, A3, A4, A5, A6]()

    def create_window_function[
        S: AggregateState & Copyable,
        A1: MoveDestructible,
        A2: MoveDestructible,
        A3: MoveDestructible,
        A4: MoveDestructible,
        A5: MoveDestructible,
        A6: MoveDestructible,
        A7: MoveDestructible,
        //,
        step: def(mut S, A1, A2, A3, A4, A5, A6, A7) raises thin -> None,
        inverse: def(mut S, A1, A2, A3, A4, A5, A6, A7) raises thin -> None,
    ](
        mut self,
        var fn_name: String,
        *,
        flags: FunctionFlags = FunctionFlags.UTF8 | FunctionFlags.DETERMINISTIC,
    ) raises SlightError:
        """Registers a window function that takes 7 arguments, from a state type and its functions.

        See the overload for a function with 1 argument for how the state, arguments, NULLs and errors are handled.

        Parameters:
            S: The type of the state.
            A1: The type of the first argument.
            A2: The type of the second argument.
            A3: The type of the third argument.
            A4: The type of the fourth argument.
            A5: The type of the fifth argument.
            A6: The type of the sixth argument.
            A7: The type of the seventh argument.
            step: The function that adds a row to the state.
            inverse: The function that removes a row from the state.

        Args:
            fn_name: Name of the SQL function to create.
            flags: Function flags. The default says that the function always returns the same result for the same
                rows; leave out `DETERMINISTIC` if it doesn't.

        Raises:
            SqliteError: If the function could not be attached to the connection.
            FunctionUnavailableError: If the loaded libsqlite3 does not provide `sqlite3_create_window_function`.
        """
        comptime if _is_typed_function[S.Result, A1, A2, A3, A4, A5, A6, A7]():
            self.create_window_function[
                _typed_init[S], _typed_step7[step], _typed_final[S], _typed_value[S], _typed_step7[inverse]
            ](fn_name^, 7, flags)
        else:
            _reject_function[S.Result, A1, A2, A3, A4, A5, A6, A7]()

    def create_window_function[
        S: AggregateState & Copyable,
        A1: MoveDestructible,
        A2: MoveDestructible,
        A3: MoveDestructible,
        A4: MoveDestructible,
        A5: MoveDestructible,
        A6: MoveDestructible,
        A7: MoveDestructible,
        A8: MoveDestructible,
        //,
        step: def(mut S, A1, A2, A3, A4, A5, A6, A7, A8) raises thin -> None,
        inverse: def(mut S, A1, A2, A3, A4, A5, A6, A7, A8) raises thin -> None,
    ](
        mut self,
        var fn_name: String,
        *,
        flags: FunctionFlags = FunctionFlags.UTF8 | FunctionFlags.DETERMINISTIC,
    ) raises SlightError:
        """Registers a window function that takes 8 arguments, from a state type and its functions.

        See the overload for a function with 1 argument for how the state, arguments, NULLs and errors are handled.

        Parameters:
            S: The type of the state.
            A1: The type of the first argument.
            A2: The type of the second argument.
            A3: The type of the third argument.
            A4: The type of the fourth argument.
            A5: The type of the fifth argument.
            A6: The type of the sixth argument.
            A7: The type of the seventh argument.
            A8: The type of the eighth argument.
            step: The function that adds a row to the state.
            inverse: The function that removes a row from the state.

        Args:
            fn_name: Name of the SQL function to create.
            flags: Function flags. The default says that the function always returns the same result for the same
                rows; leave out `DETERMINISTIC` if it doesn't.

        Raises:
            SqliteError: If the function could not be attached to the connection.
            FunctionUnavailableError: If the loaded libsqlite3 does not provide `sqlite3_create_window_function`.
        """
        comptime if _is_typed_function[S.Result, A1, A2, A3, A4, A5, A6, A7, A8]():
            self.create_window_function[
                _typed_init[S], _typed_step8[step], _typed_final[S], _typed_value[S], _typed_step8[inverse]
            ](fn_name^, 8, flags)
        else:
            _reject_function[S.Result, A1, A2, A3, A4, A5, A6, A7, A8]()

    # END GENERATED

    def create_aggregate_function[
        A: MoveDestructible,
        T: MoveDestructible,
        P: MoveDestructible,
        //,
        init_fn: AggregateInitUDF[A],
        step_fn: AggregateStepUDF[A],
        final_fn: AggregateFinalUDF[A, T],
    ](
        mut self,
        var fn_name: String,
        n_arg: Int,
        var user_data: P,
        flags: FunctionFlags = FunctionFlags.UTF8 | FunctionFlags.DETERMINISTIC,
    ) raises SqliteError:
        """Attach a user-defined aggregate function to a database connection.

        Aggregate functions process multiple rows and produce a single result.
        The `x_step` callback is called once per row, and `x_final` is called
        once at the end to produce the result.

        Use `FunctionContext.aggregate_context()` inside the callbacks to manage
        per-group state.

        Parameters:
            A: The type of the aggregate state. Must be Movable.
            T: The return type of the aggregate function. Must conform to `ToSQL`.
            P: The type of the application data to pass to the callbacks.
            init_fn: The callback to initialize the aggregate state for a new group.
            step_fn: The callback to update the aggregate state for each row in the group.
            final_fn: The callback to compute the final result from the aggregate state.

        Args:
            fn_name: Name of the SQL aggregate function to create.
            n_arg: Number of arguments (-1 for variable number).
            user_data: Data that is passed to the callbacks when the function is called. Can be used to store context or state for the function. Ownership moves to SQLite, which frees it when the function is removed or replaced, or the connection is closed; pass `value.copy()` to keep your own copy, or an `ArcPointer` to share state.
            flags: Function flags.

        Raises:
            SqliteError: If the function could not be attached to the connection.
        """
        # For aggregate functions, SQLite requires xFunc to be NULL and
        # xStep/xFinal to be non-NULL.
        comptime assert conforms_to(
            T, ToSQL
        ), t"Return type T must conform to `ToSQL` trait. {reflect[T].name()} does not conform to `ToSQL`."

        var result = self.db.create_aggregate_function[init_fn, step_fn, final_fn](fn_name, n_arg, flags, user_data^)
        self.raise_if_error(result)

    def create_aggregate_function[
        A: MoveDestructible,
        T: MoveDestructible,
        //,
        init_fn: AggregateInitUDF[A],
        step_fn: AggregateStepUDF[A],
        final_fn: AggregateFinalUDF[A, T],
    ](
        mut self,
        var fn_name: String,
        n_arg: Int,
        flags: FunctionFlags = FunctionFlags.UTF8 | FunctionFlags.DETERMINISTIC,
    ) raises SqliteError:
        """Attach a user-defined aggregate function to a database connection.

        Aggregate functions process multiple rows and produce a single result.
        The `x_step` callback is called once per row, and `x_final` is called
        once at the end to produce the result.

        Use `FunctionContext.aggregate_context()` inside the callbacks to manage
        per-group state.

        Parameters:
            A: The type of the aggregate state. Must be Movable.
            T: The return type of the aggregate function. Must conform to `ToSQL`.
            init_fn: The callback to initialize the aggregate state for a new group.
            step_fn: The callback to update the aggregate state for each row in the group.
            final_fn: The callback to compute the final result from the aggregate state.

        Args:
            fn_name: Name of the SQL aggregate function to create.
            n_arg: Number of arguments (-1 for variable number).
            flags: Function flags.

        Raises:
            Error: If the function could not be attached to the connection.
        """
        # For aggregate functions, SQLite requires xFunc to be NULL and
        # xStep/xFinal to be non-NULL.
        comptime assert conforms_to(
            T, ToSQL
        ), t"Return type T must conform to `ToSQL` trait. {reflect[T].name()} does not conform to `ToSQL`."

        var result = self.db.create_aggregate_function[init_fn, step_fn, final_fn](fn_name, n_arg, flags)
        self.raise_if_error(result)

    def create_window_function[
        A: CopyDestructible,
        T: MoveDestructible,
        P: MoveDestructible,
        //,
        init_fn: AggregateInitUDF[A],
        step_fn: AggregateStepUDF[A],
        final_fn: AggregateFinalUDF[A, T],
        value_fn: WindowAggregateValueUDF[A, T],
        inverse_fn: WindowAggregateInverseUDF[A],
    ](
        mut self,
        var fn_name: String,
        n_arg: Int,
        var user_data: P,
        flags: FunctionFlags = FunctionFlags.UTF8 | FunctionFlags.DETERMINISTIC,
    ) raises SlightError:
        """Attach a user-defined aggregate window function to a database connection.

        Window functions operate over a sliding window of rows. In addition to
        the `x_step` and `x_final` callbacks (like aggregate functions), they require
        `x_value` (to return the current aggregate value without finalizing) and
        `x_inverse` (to remove a row leaving the window frame).

        See https://sqlite.org/windowfunctions.html#udfwinfunc for more information.

        Parameters:
            A: The type of the aggregate state. Must be Movable.
            T: The return type of the aggregate function. Must conform to `ToSQL`.
            P: The type of the application data to pass to the callbacks.
            init_fn: The callback to initialize the aggregate state for a new group.
            step_fn: The callback to update the aggregate state for each row in the group.
            final_fn: The callback to compute the final result from the aggregate state.
            value_fn: The callback to compute the current aggregate value without finalizing.
            inverse_fn: The callback to update the aggregate state when a row leaves the window frame.

        Args:
            fn_name: Name of the SQL aggregate function to create.
            n_arg: Number of arguments (-1 for variable number).
            user_data: Data that is passed to the callbacks when the function is called. Can be used to store context or state for the function. Ownership moves to SQLite, which frees it when the function is removed or replaced, or the connection is closed; pass `value.copy()` to keep your own copy, or an `ArcPointer` to share state.
            flags: Function flags.

        Raises:
            SqliteError: If the function could not be attached to the connection.
            FunctionUnavailableError: If the loaded libsqlite3 does not provide `sqlite3_create_window_function`.
        """
        comptime assert conforms_to(
            T, ToSQL
        ), t"Return type T must conform to `ToSQL` trait. {reflect[T].name()} does not conform to `ToSQL`."

        var result = self.db.create_window_function[init_fn, step_fn, final_fn, value_fn, inverse_fn](
            fn_name,
            n_arg,
            flags,
            user_data^,
        )
        self.raise_if_error(result)

    def create_window_function[
        A: CopyDestructible,
        T: MoveDestructible,
        //,
        init_fn: AggregateInitUDF[A],
        step_fn: AggregateStepUDF[A],
        final_fn: AggregateFinalUDF[A, T],
        value_fn: WindowAggregateValueUDF[A, T],
        inverse_fn: WindowAggregateInverseUDF[A],
    ](
        mut self,
        var fn_name: String,
        n_arg: Int,
        flags: FunctionFlags = FunctionFlags.UTF8 | FunctionFlags.DETERMINISTIC,
    ) raises SlightError:
        """Attach a user-defined aggregate window function to a database connection.

        Window functions operate over a sliding window of rows. In addition to
        the `x_step` and `x_final` callbacks (like aggregate functions), they require
        `x_value` (to return the current aggregate value without finalizing) and
        `x_inverse` (to remove a row leaving the window frame).

        See https://sqlite.org/windowfunctions.html#udfwinfunc for more information.

        Parameters:
            A: The type of the aggregate state. Must be Movable.
            T: The return type of the aggregate function. Must conform to `ToSQL`.
            init_fn: The callback to initialize the aggregate state for a new group.
            step_fn: The callback to update the aggregate state for each row in the group.
            final_fn: The callback to compute the final result from the aggregate state.
            value_fn: The callback to compute the current aggregate value without finalizing.
            inverse_fn: The callback to update the aggregate state when a row leaves the window frame.

        Args:
            fn_name: Name of the SQL aggregate function to create.
            n_arg: Number of arguments (-1 for variable number).
            flags: Function flags.

        Raises:
            SqliteError: If the function could not be attached to the connection.
            FunctionUnavailableError: If the loaded libsqlite3 does not provide `sqlite3_create_window_function`.
        """
        comptime assert conforms_to(
            T, ToSQL
        ), t"Return type T must conform to `ToSQL` trait. {reflect[T].name()} does not conform to `ToSQL`."

        var result = self.db.create_window_function[init_fn, step_fn, final_fn, value_fn, inverse_fn](
            fn_name, n_arg, flags
        )
        self.raise_if_error(result)

    def create_module[
        T: MoveDestructible,
        C: MoveDestructible,
        connect_fn: VTabConnectFn[T],
        best_index_fn: VTabBestIndexFn[T],
        open_fn: VTabOpenFn[T, C],
        filter_fn: VTabFilterFn[C],
        next_fn: VTabNextFn[C],
        eof_fn: VTabEofFn[C],
        column_fn: VTabColumnFn[C],
        rowid_fn: VTabRowidFn[C],
        eponymous_only: Bool = False,
    ](mut self, var module_name: String) raises SqliteCallError:
        """Register a read-only virtual table module with this connection.

        After registering, the module can be used with
        `CREATE VIRTUAL TABLE … USING module_name(…)` or as a table-valued
        function (e.g. `SELECT * FROM module_name(…)`).

        The module lifetime is tied to the database connection. The internal
        `sqlite3_module` allocation is owned by the connection and freed once
        the connection has been closed and the module unregistered.

        Parameters:
            T: The user-provided virtual table state type.
            C: The user-provided cursor state type.
            connect_fn: Called for xCreate / xConnect.
            best_index_fn: Called for xBestIndex.
            open_fn: Called for xOpen to create a new cursor.
            filter_fn: Called for xFilter to begin a scan.
            next_fn: Called for xNext to advance the cursor.
            eof_fn: Called for xEof to check for end-of-rows.
            column_fn: Called for xColumn to retrieve a column value.
            rowid_fn: Called for xRowid to retrieve the current rowid.
            eponymous_only: Register a table-valued function only (`SELECT * FROM module_name(...)`),
                rejecting `CREATE VIRTUAL TABLE ... USING module_name`.

        Args:
            module_name: Name to register the virtual table module under.

        Raises:
            SqliteError: If the module could not be registered.
            FunctionUnavailableError: If the loaded libsqlite3 does not provide `sqlite3_create_module_v2`.
        """
        var result = self.db.create_module[
            T,
            C,
            connect_fn,
            best_index_fn,
            open_fn,
            filter_fn,
            next_fn,
            eof_fn,
            column_fn,
            rowid_fn,
            eponymous_only,
        ](module_name)
        self.raise_if_error(result)

    def create_update_module[
        T: MoveDestructible,
        C: MoveDestructible,
        //,
        connect_fn: VTabConnectFn[T],
        best_index_fn: VTabBestIndexFn[T],
        open_fn: VTabOpenFn[T, C],
        filter_fn: VTabFilterFn[C],
        next_fn: VTabNextFn[C],
        eof_fn: VTabEofFn[C],
        column_fn: VTabColumnFn[C],
        rowid_fn: VTabRowidFn[C],
        delete_fn: VTabDeleteFn[T],
        insert_fn: VTabInsertFn[T],
        update_fn: VTabUpdateFn[T],
        create_fn: VTabConnectFn[T] = connect_fn,
        destroy_fn: VTabDestroyFn[T] = no_destroy[T],
        begin_fn: VTabTransactionFn[T] = no_transaction[T],
        sync_fn: VTabTransactionFn[T] = no_transaction[T],
        commit_fn: VTabTransactionFn[T] = no_transaction[T],
        rollback_fn: VTabTransactionFn[T] = no_transaction[T],
    ](mut self, var module_name: String) raises SqliteCallError:
        """Register a writable virtual table module with this connection.

        Like `create_module`, plus callbacks for INSERT, UPDATE and DELETE (SQLite's xUpdate),
        `DROP TABLE` (xDestroy) and transactions. Tables are made with
        `CREATE VIRTUAL TABLE name USING module_name(...)`; a writable module can't be used
        as a table-valued function. See `slight.vtab.vtablog` for a complete example.

        Raising from a callback fails the statement with the raised error's message.

        Parameters:
            T: The user-provided virtual table state type.
            C: The user-provided cursor state type.
            connect_fn: Called for xConnect, when an existing table is opened.
            best_index_fn: Called for xBestIndex.
            open_fn: Called for xOpen to create a new cursor.
            filter_fn: Called for xFilter to begin a scan.
            next_fn: Called for xNext to advance the cursor.
            eof_fn: Called for xEof to check for end-of-rows.
            column_fn: Called for xColumn to retrieve a column value.
            rowid_fn: Called for xRowid to retrieve the current rowid.
            delete_fn: Called for a DELETE; gets the rowid.
            insert_fn: Called for an INSERT; returns the new row's rowid.
            update_fn: Called for an UPDATE.
            create_fn: Called for xCreate, on `CREATE VIRTUAL TABLE`; `connect_fn` by default.
            destroy_fn: Called for xDestroy, on `DROP TABLE`; does nothing by default.
            begin_fn: Called for xBegin; does nothing by default.
            sync_fn: Called for xSync; does nothing by default.
            commit_fn: Called for xCommit; does nothing by default.
            rollback_fn: Called for xRollback; does nothing by default.

        Args:
            module_name: Name to register the virtual table module under.

        Raises:
            SqliteError: If the module could not be registered.
            FunctionUnavailableError: If the loaded libsqlite3 does not provide `sqlite3_create_module_v2`.
        """
        var result = self.db.create_update_module[
            connect_fn,
            best_index_fn,
            open_fn,
            filter_fn,
            next_fn,
            eof_fn,
            column_fn,
            rowid_fn,
            delete_fn,
            insert_fn,
            update_fn,
            create_fn,
            destroy_fn,
            begin_fn,
            sync_fn,
            commit_fn,
            rollback_fn,
        ](module_name)
        self.raise_if_error(result)

    def remove_function(mut self, fn_name: StringSpan, n_arg: Int) raises SqliteError:
        """Remove a user-defined function from a database connection.

        `fn_name` and `n_arg` should match the name and number of arguments
        given to `create_scalar_function`, `create_aggregate_function`, or
        `create_window_function`.

        Args:
            fn_name: Name of the SQL function to remove.
            n_arg: Number of arguments the function was registered with.

        Raises:
            Error: If the function could not be removed.
        """
        # To delete a function, pass NULL for all callbacks and pApp,
        # with UTF8 encoding.
        var func_name = String(fn_name)
        self.raise_if_error(self.db.remove_function(func_name, n_arg))

    def busy_timeout(mut self, ms: Int) raises SqliteError:
        """Set a busy handler that sleeps for a specified amount of time when a
        table is locked.

        The handler will sleep multiple times until at least `ms` milliseconds
        of sleeping have accumulated. Calling this with an argument equal to
        zero turns off all busy handlers.

        There can only be a single busy handler for a particular database
        connection at any given moment. If another busy handler was defined
        (using `busy_handler`) prior to calling this routine, that other busy
        handler is cleared.

        New connections have no busy timeout: until one is set, a locked table
        fails immediately with `SQLITE_BUSY`.

        Args:
            ms: Maximum time to wait in milliseconds. Pass 0 to disable.

        Raises:
            Error: If the underlying SQLite call fails.
        """
        self.raise_if_error(self.db.busy_timeout(c_int(ms)))

    def register_busy_handler(mut self, callback: BusyHandlerFn) raises SqliteError:
        """Register a callback to handle `SQLITE_BUSY` errors.

        If `callback` is `None`, then `SQLITE_BUSY` is returned immediately
        upon encountering the lock. The argument to the busy handler callback
        is the number of times that the busy handler has been invoked
        previously for the same locking event. If the busy callback returns
        `False`, then no additional attempts are made to access the database
        and `SQLITE_BUSY` is returned to the application. If the callback
        returns `True`, then another attempt is made to access the database
        and the cycle repeats.

        There can only be a single busy handler defined for each database
        connection. Setting a new busy handler clears any previously set
        handler. Note that calling `busy_timeout()` or evaluating
        `PRAGMA busy_timeout=N` will change the busy handler and thus clear
        any previously set busy handler.

        New connections have no busy handler or busy timeout.

        Args:
            callback: Busy handler callback function.

        Raises:
            SqliteError: If the underlying SQLite call fails.
        """
        self.raise_if_error(self.db.busy_handler(callback))

    def clear_busy_handler(mut self) raises SqliteError:
        """Clear the busy handler, if any.

        Raises:
            SqliteError: If the underlying SQLite call fails.
        """
        self.raise_if_error(self.db.clear_busy_handler())

    def limit(self, limit: Limit) raises Error -> Int32:
        """Returns the current value of a run-time `Limit`.

        Args:
            limit: The limit category to query.

        Returns:
            The current value of the limit.

        Raises:
            Error: If the limit category is invalid.
        """
        var rc = self.db.limit(limit)
        if rc < 0:
            # TODO: Replace this with a slight error
            raise Error(t"{limit} is invalid")
        return rc

    def set_limit(mut self, limit: Limit, new_val: Int32) raises Error -> Int32:
        """Changes a run-time `Limit`, returning the prior value.

        Args:
            limit: The limit category to change.
            new_val: The new value for the limit. Must be non-negative.

        Returns:
            The previous value of the limit.

        Raises:
            SqliteError: If `new_val` is negative or the limit category is invalid.
        """
        if new_val < 0:
            # TODO: Replace this with a slight error
            raise Error(t"{new_val} is invalid")
        var rc = self.db.set_limit(limit, new_val)
        if rc < 0:
            # TODO: Replace this with a slight error
            raise Error(t"{limit} is invalid")
        return rc

    def register_trace_function(mut self, mask: TraceEventCodes, trace_fn: TraceFn) raises SqliteError:
        """Register a trace callback.

        The callback will be invoked for each trace event whose type is
        selected by `mask`. Use `clear_trace_function` to disable tracing.

        There can only be a single tracer per connection. Setting a new tracer
        replaces the previous one.

        Args:
            mask: Bitmask of `TraceEventCodes` to monitor.
            trace_fn: A `TraceFn` callback.

        Raises:
            SqliteError: If the underlying SQLite call fails.
        """
        self.raise_if_error(self.db.trace_v2(mask, trace_fn))

    def clear_trace_function(mut self) raises SqliteError:
        """Clear the trace callback, if any.

        Raises:
            Error: If the underlying SQLite call fails.
        """
        self.raise_if_error(self.db.clear_trace_v2())

    def register_commit_hook(mut self, callback: CommitHookFn):
        """Register a callback invoked whenever a transaction is committed.

        There can only be a single commit hook per connection. Registering a
        new one replaces the previous one. Use `clear_commit_hook` to
        unregister it.

        Note: Returning `True` from `callback` converts the commit into a
        rollback (SQLite semantics: a non-zero return aborts the commit).

        Args:
            callback: A `def() -> Bool` callback. `True` vetoes the commit.
        """
        self.db.register_commit_hook(callback)

    def clear_commit_hook(mut self):
        """Unregister the commit hook, if any."""
        self.db.clear_commit_hook()

    def register_wal_hook(mut self, callback: WalHookFn) raises FunctionUnavailableError:
        """Register a callback invoked after each commit to a database in WAL mode.

        The callback gets a `Wal` with the database name and the number of pages in the
        write-ahead log, and can call `Wal.checkpoint()`, e.g. to checkpoint on your own
        schedule. There is one WAL hook per connection, and SQLite's automatic checkpointing
        (`PRAGMA wal_autocheckpoint`) is implemented as one, so registering a hook replaces it.

        Args:
            callback: A `def(mut Wal) raises` callback. Raising makes the committing statement
                report an error, though the commit itself stands.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not provide `sqlite3_wal_hook`.
        """
        self.db.register_wal_hook(callback)

    def clear_wal_hook(mut self) raises FunctionUnavailableError:
        """Unregister the WAL hook. Automatic checkpointing stays off until `PRAGMA wal_autocheckpoint` is set again.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not provide `sqlite3_wal_hook`.
        """
        self.db.clear_wal_hook()

    def register_rollback_hook(mut self, callback: RollbackHookFn):
        """Register a callback invoked whenever a transaction is rolled back.

        There can only be a single rollback hook per connection. Registering
        a new one replaces the previous one. Use `clear_rollback_hook` to
        unregister it.

        Args:
            callback: A `def()` callback.
        """
        self.db.register_rollback_hook(callback)

    def clear_rollback_hook(mut self):
        """Unregister the rollback hook, if any."""
        self.db.clear_rollback_hook()

    def register_update_hook(mut self, callback: UpdateHookFn):
        """Register a callback invoked whenever a row is inserted, updated,
        or deleted in a rowid table.

        There can only be a single update hook per connection. Registering a
        new one replaces the previous one. Use `clear_update_hook` to
        unregister it.

        Args:
            callback: A `def(UpdateOperation, String, String, Int64)`
                callback receiving the operation type, database name, table
                name, and rowid of the affected row.
        """
        self.db.register_update_hook(callback)

    def clear_update_hook(mut self):
        """Unregister the update hook, if any."""
        self.db.clear_update_hook()

    def file(mut self, var db_name: String = "main") -> DatabaseFile[origin_of(self)]:
        """Returns file-level controls for a database: data version, persistent WAL, chunk size, and so on.

        Args:
            db_name: The database, `main` by default.

        Returns:
            A view that borrows this connection.
        """
        return DatabaseFile[origin_of(self)](Pointer(to=self), db_name^)

    def session(mut self, var db_name: String = "main") raises SlightError -> Session[origin_of(self)]:
        """Creates a `Session` that records changes to this connection's tables.

        Attach the tables to record with `Session.attach()`, make changes, then collect them with
        `Session.changeset()` or `Session.patchset()`.

        Args:
            db_name: The attached database to record, e.g. `main`.

        Returns:
            The new session.

        Raises:
            SqliteError: If a pre-update hook is registered (sessions need the hook themselves),
                or SQLite fails.
            FunctionUnavailableError: If the loaded libsqlite3 was built without the session extension.
        """
        return Session[origin_of(self)](Pointer(to=self), db_name^)

    def apply(
        mut self,
        changeset: ChangeSet,
        conflict: ConflictHandlerFn,
        *,
        filter: Optional[TableFilterFn] = None,
        flags: ApplyFlags = ApplyFlags(),
    ) raises SlightError:
        """Applies a changeset (or patchset) to this connection's database.

        Changes are applied inside a savepoint, so if the apply fails or is aborted, none of them
        are kept. When a change conflicts with the database, `conflict` decides what happens.

        Args:
            changeset: The changes to apply.
            conflict: Called for each conflicting change; returns whether to omit it, replace the
                existing row, or abort the apply. If it raises, the apply is aborted and the error
                is re-raised here.
            filter: If given, only tables it accepts are changed.
            flags: Options such as `ApplyFlags.INVERT` to undo the changeset instead.

        Raises:
            SqliteError: If the changeset is corrupt, SQLite fails, or a conflict handler returns
                `ConflictAction.abort` (`SQLITE_ABORT`).
            FunctionUnavailableError: If the loaded libsqlite3 was built without the session extension.
        """
        var ctx = _ApplyContext(conflict, filter)
        var rc = self.db.apply_changeset(changeset.as_bytes(), Pointer(to=ctx).unsafe_bitcast[NoneType](), flags.value)
        if ctx.error:
            raise ctx.error.take()
        self.raise_if_error(rc)

    def register_preupdate_hook(mut self, callback: PreupdateHookFn) raises SqliteCallError:
        """Register a callback invoked just before each row is inserted, updated, or deleted.

        Unlike the update hook, the pre-update hook also fires for WITHOUT ROWID tables, and the
        callback can read the row's values before and after the change through the
        `PreupdateCase` it receives:

        ```mojo
        from slight import Connection
        from slight.hooks import PreupdateCase, UpdateOperation

        def audit(op: UpdateOperation, db: String, table: String, change: PreupdateCase) -> NoneType:
            try:
                if op == UpdateOperation.update:
                    print(table, change.old_value(1), "->", change.new_value(1))
            except e:
                print("could not read the change:", e)
            return None

        def main() raises:
            var conn = Connection.open_in_memory()
            conn.execute_batch("CREATE TABLE t(id INTEGER PRIMARY KEY, name TEXT); INSERT INTO t VALUES (1, 'a');")
            conn.register_preupdate_hook(audit)
            _ = conn.execute("UPDATE t SET name = 'b' WHERE id = 1")
        ```

        There can only be a single pre-update hook per connection. Registering a new one replaces
        the previous one. Use `clear_preupdate_hook` to unregister it.

        The callback must not modify the database. Sessions (`Connection.session()`) use the same
        hook internally, so a connection can't have both: this raises while a session exists, and
        `session()` raises while a hook is registered.

        Args:
            callback: A `def(UpdateOperation, String, String, PreupdateCase)` callback receiving
                the operation type, database name, table name, and the change itself.

        Raises:
            SqliteError: If a `Session` is recording this connection, since it needs the hook.
            FunctionUnavailableError: If the loaded libsqlite3 was built without `SQLITE_ENABLE_PREUPDATE_HOOK`.
        """
        if self._session_count > 0:
            raise SqliteError(
                SqliteResult.MISUSE,
                "cannot register a pre-update hook while a session is recording this connection",
            )
        self.db.register_preupdate_hook(callback)
        self._preupdate_hook_registered = True

    def clear_preupdate_hook(mut self) raises FunctionUnavailableError:
        """Unregister the pre-update hook, if any.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 was built without `SQLITE_ENABLE_PREUPDATE_HOOK`.
        """
        self.db.clear_preupdate_hook()
        self._preupdate_hook_registered = False

    def create_collation(
        mut self, var name: String, compare: CollationCompareFn, flags: FunctionFlags = FunctionFlags.UTF8
    ) raises SqliteError:
        """Define a new collating sequence for use in `ORDER BY`, `COLLATE`, indexes, etc.

        Args:
            name: Name of the collating sequence (as referenced by `COLLATE name` in SQL).
            compare: A `def(Span[Byte], Span[Byte]) -> Int` comparator,
                analogous to C's `strcmp`: negative if the left operand
                sorts before the right, zero if equal, positive if the left
                operand sorts after the right.
            flags: Text encoding flags. Defaults to UTF-8.

        Raises:
            SqliteError: If the collation could not be registered.
        """
        self.raise_if_error(self.db.create_collation(name, c_int(flags.value), compare))

    def set_collation_needed(mut self, callback: CollationNeededFn) raises SqliteError:
        """Register a callback that defines collations on demand.

        SQLite calls it the first time a statement uses a collation name that isn't registered,
        e.g. `ORDER BY name COLLATE nocase_unicode`. Register it there with
        `CollationNeeded.create_collation`; otherwise preparing fails with "no such collation sequence".

        Args:
            callback: A `def(mut CollationNeeded) raises` callback.

        Raises:
            SqliteError: If SQLite rejects the registration.
        """
        self.raise_if_error(self.db.set_collation_needed(callback))

    def clear_collation_needed(mut self) raises SqliteError:
        """Unregister the collation-needed callback.

        Raises:
            SqliteError: If SQLite rejects the call.
        """
        self.raise_if_error(self.db.clear_collation_needed())

    def remove_collation(mut self, name: String, flags: FunctionFlags = FunctionFlags.UTF8) raises SqliteError:
        """Remove a previously registered collating sequence.

        Args:
            name: Name of the collating sequence to remove.
            flags: Text encoding flags that were used to register it.
                Defaults to UTF-8.

        Raises:
            SqliteError: If the collation could not be removed.
        """
        var name_copy = name
        self.raise_if_error(self.db.remove_collation(name_copy, c_int(flags.value)))

    def register_progress_handler(mut self, n_ops: Int, callback: ProgressHandlerFn) raises FunctionUnavailableError:
        """Register a callback invoked approximately every `n_ops` virtual
        machine instructions during query execution.

        Note: Returning `True` from `callback` INTERRUPTS (aborts) the
        currently running query.

        There can only be a single progress handler per connection.
        Registering a new one replaces the previous one. Use
        `clear_progress_handler` to unregister it.

        Args:
            n_ops: Approximate number of VM instructions between invocations.
            callback: A `def() -> Bool` callback. `True` interrupts the running query.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not provide `sqlite3_progress_handler`.
        """
        self.db.register_progress_handler(n_ops, callback)

    def clear_progress_handler(mut self):
        """Unregister the progress handler, if any."""
        self.db.clear_progress_handler()

    def register_authorizer(mut self, callback: AuthorizerFn) raises SqliteCallError:
        """Register an authorizer callback invoked during statement
        preparation for each action requiring authorization.

        There can only be a single authorizer per connection. Registering a
        new one replaces the previous one. Use `clear_authorizer` to
        unregister it. Registering (or clearing) an authorizer invalidates
        all previously prepared statements.

        Args:
            callback: A callback receiving an `AuthAction` and up to four subject arguments, returning an
                `AuthResult` (`OK`, `DENY`, or `IGNORE`).

        Raises:
            SqliteError: If the authorizer could not be registered.
            FunctionUnavailableError: If the loaded libsqlite3 does not provide `sqlite3_set_authorizer`.
        """
        self.raise_if_error(self.db.register_authorizer(callback))

    def clear_authorizer(mut self) raises SqliteError:
        """Unregister the authorizer callback, if any.

        Raises:
            Error: If the underlying SQLite call fails.
        """
        self.raise_if_error(self.db.clear_authorizer())

    def log(mut self, err_code: Int32, mut msg: String):
        """Write a message to the SQLite error log.

        Args:
            err_code: An SQLite error code to associate with the message.
            msg: The log message text.
        """
        self.db.log(err_code, msg)

    def enable_extension_loading(mut self) raises SqliteCallError -> ExtensionLoadGuard[origin_of(self)]:
        """Enable extension loading for this connection.

        Returns:
            An `ExtensionLoadGuard` which will require explicitly disabling extension loading.

        Raises:
            SqliteError: If the underlying SQLite call fails.
            FunctionUnavailableError: If the loaded libsqlite3 does not provide `sqlite3_enable_load_extension`.
        """
        self.raise_if_error(self.db.set_extension_loading(enable=True))
        return ExtensionLoadGuard[origin_of(self)](Pointer(to=self))

    def disable_extension_loading(mut self) raises SqliteCallError:
        """Disable extension loading for this connection.

        Raises:
            SqliteError: If the underlying SQLite call fails.
            FunctionUnavailableError: If the loaded libsqlite3 does not provide `sqlite3_enable_load_extension`.
        """
        self.raise_if_error(self.db.set_extension_loading(enable=False))

    def load_extension(mut self, dylib_path: String, entry_point: Optional[String] = None) raises SqliteCallError:
        """Load an SQLite extension library.

        Extension loading must first be enabled via `enable_extension_loading()`.

        Args:
            dylib_path: File path to the shared library containing the extension.
            entry_point: Name of the entry point function. If None, SQLite uses
                the default entry point.

        Raises:
            SqliteError: If the extension cannot be loaded.
            FunctionUnavailableError: If the loaded libsqlite3 does not provide `sqlite3_load_extension`.
        """
        self.db.load_extension(dylib_path, entry_point)

    def serialize(mut self, var schema: String = "main") raises SqliteCallError -> SqliteMallocBuffer[c_uchar]:
        """Serializes a database into an in-memory byte buffer in the standard
        SQLite file format.

        This can be used to copy or back up a database, including an in-memory one
        (e.g. one created with `Connection.open_in_memory()`) that has no file on disk to copy.

        ```mojo
        from slight import Connection

        def main() raises:
            var db = Connection.open_in_memory()
            db.execute_batch("CREATE TABLE x AS SELECT 'data'")
            var data = db.serialize()

            var copy = Connection.open_in_memory()
            copy.deserialize(data.as_bytes())
        ```

        Args:
            schema: Name of the database schema to serialize (e.g. "main").

        Returns:
            A copy of the serialized database, allocated by SQLite and freed when the
            returned buffer is destroyed. Use `len()` for its size and `as_bytes()` to read it.

        Raises:
            SqliteError: If serialization fails (e.g. out of memory, or `schema` does not exist).
            FunctionUnavailableError: If the loaded libsqlite3 does not provide `sqlite3_serialize`.
        """
        return self.db.serialize_copy(schema)

    def unsafe_serialize_no_copy(
        mut self, var schema: String = "main"
    ) -> Optional[Span[Byte, ImmOrigin(origin_of(self))]]:
        """Returns a view of SQLite's own buffer for the database, without copying it.

        This only works for a database whose content is a single in-memory buffer, in
        practice one loaded with `deserialize()`. For any other database (a file, or a
        plain `Connection.open_in_memory()`), SQLite would have to copy, so this returns
        None; use `serialize()` instead.

        **Unsafe: the compiler cannot check this.** The span points into memory SQLite
        manages. Any write to the database may move or resize that memory, and
        `deserialize()` or closing the connection frees it. Drop the span before doing
        any of those. Its origin only stops it from outliving this connection.

        ```mojo
        from slight import Connection

        def main() raises:
            var src = Connection.open_in_memory()
            src.execute_batch("CREATE TABLE x AS SELECT 'data'")
            var data = src.serialize()

            var db = Connection.open_in_memory()
            db.deserialize(data.as_bytes())
            var view = db.unsafe_serialize_no_copy()
            if view:
                print(len(view.value()))  # Read it before the next write.
        ```

        Args:
            schema: Name of the database schema to serialize (e.g. "main").

        Returns:
            A read-only view of the database's bytes, or None if SQLite would have to
            make a copy (or `schema` does not exist).
        """
        guard case .some(buf) = self.db.unsafe_serialize_no_copy(schema) else:
            return None
        return Span(
            unsafe_ptr=buf.unsafe_ptr().unsafe_mut_cast[False]().unsafe_origin_cast[ImmOrigin(origin_of(self))](),
            length=len(buf),
        )

    def deserialize(
        mut self, data: Span[Byte, _], var schema: String = "main", *, read_only: Bool = False
    ) raises SqliteCallError:
        """Deserializes a database from an in-memory byte buffer, replacing the
        current contents of the given schema.

        The buffer must be in the standard SQLite file format, such as one
        produced by `serialize()`. `data` is copied into memory owned by SQLite,
        so it can be released as soon as this returns.

        Args:
            data: The serialized database, in the standard SQLite file format.
            schema: Name of the database schema to deserialize into (e.g. "main").
            read_only: If True, the deserialized database is treated as read-only.
                If False, SQLite is allowed to grow the buffer as the database expands.

        Raises:
            SqliteError: If the buffer cannot be allocated, or if deserialization fails.
            FunctionUnavailableError: If the loaded libsqlite3 does not provide `sqlite3_deserialize`.
        """
        self.db.deserialize(data, schema, read_only=read_only)

    def is_locked(self, rc: SqliteResult) -> Bool:
        """Check whether a result code indicates shared-cache lock contention.

        Args:
            rc: The result code returned by a recent SQLite API call.

        Returns:
            True if the error is SQLITE_LOCKED due to shared-cache contention.
        """
        return self.db.is_locked(rc)

    def wait_for_unlock_notify(mut self) -> SqliteResult:
        """Block until an unlock-notify callback fires, then return SQLITE_OK.

        Should only be called after a `SQLITE_LOCKED` result in shared-cache mode.
        If registering the notification would cause deadlock, returns SQLITE_LOCKED
        immediately; the caller should roll back the current transaction.

        Returns:
            SQLITE_OK when the lock is released, or an error code.
        """
        return self.db.wait_for_unlock_notify()

    def wal_checkpoint(mut self, var schema: Optional[String] = None) raises SqliteCallError:
        """Checkpoints the write-ahead log using the default (passive) mode.

        This is equivalent to `wal_checkpoint_v2(CheckpointMode.passive, schema)`
        but does not report the number of log/checkpointed frames.

        Args:
            schema: Name of the database schema to checkpoint (e.g. "main").
                If None, all attached databases are checkpointed.

        Raises:
            SqliteError: If the underlying SQLite call fails.
            FunctionUnavailableError: If the loaded libsqlite3 does not provide `sqlite3_wal_checkpoint`.
        """
        self.db.wal_checkpoint(schema)

    def wal_checkpoint_v2(
        mut self, mode: CheckpointMode, var schema: Optional[String] = None
    ) raises SqliteCallError -> Tuple[Int, Int]:
        """Checkpoints the write-ahead log with additional control over the
        checkpoint operation.

        Args:
            mode: The checkpoint mode (PASSIVE, FULL, RESTART, or TRUNCATE).
            schema: Name of the database schema to checkpoint (e.g. "main").
                If None, all attached databases are checkpointed.

        Returns:
            A tuple `(log_frames, checkpointed_frames)` containing the total
            number of frames in the WAL log, and the number of frames that
            were checkpointed.

        Raises:
            SqliteError: If the underlying SQLite call fails.
            FunctionUnavailableError: If the loaded libsqlite3 does not provide `sqlite3_wal_checkpoint_v2`.

        ```mojo
        from slight import Connection
        from slight.checkpoint import CheckpointMode

        def checkpoint_wal(mut conn: Connection) raises:
            var log_frames, checkpointed_frames = conn.wal_checkpoint_v2(CheckpointMode.full)
        ```
        """
        return self.db.wal_checkpoint_v2(mode, schema)

    def backup(
        mut self, mut dest: Connection, var dest_schema: String = "main", var source_schema: String = "main"
    ) raises SqliteError -> Backup[origin_of(dest), origin_of(self)]:
        """Creates a handle for an incremental online backup, copying this
        connection's database into `dest`.

        Use this when you want fine-grained control over the backup (e.g. to
        copy a fixed number of pages at a time). For the common one-shot case
        of copying the entire database in a single call, use `backup_to()`
        instead.

        Args:
            dest: A pointer to the destination connection.
            dest_schema: Name of the destination database schema (e.g. "main").
            source_schema: Name of the source database schema (e.g. "main").

        Returns:
            A new `Backup` handle.

        Raises:
            Error: If the backup operation could not be initialized.
        """
        return Backup[origin_of(dest), origin_of(self)](Pointer(to=dest), Pointer(to=self), dest_schema, source_schema)

    def backup_to(
        mut self, mut dest: Connection, var dest_schema: String = "main", var source_schema: String = "main"
    ) raises SqliteError:
        """Performs a full online backup of this connection's database into
        `dest`, running to completion in a single call.

        This is a convenience wrapper that initializes a `Backup`, steps it
        to completion, and finishes it.

        ```mojo
        from slight import Connection

        def copy_database(mut source: Connection, mut dest: Connection) raises:
            source.backup_to(dest)
        ```

        Args:
            dest: The destination connection.
            dest_schema: Name of the destination database schema (e.g. "main").
            source_schema: Name of the source database schema (e.g. "main").

        Raises:
            Error: If the backup could not be initialized, or if it fails while copying pages.
        """
        var backup = Backup[origin_of(dest), origin_of(self)](
            Pointer(to=dest), Pointer(to=self), dest_schema, source_schema
        )
        try:
            while backup.step(-1):
                pass
        finally:
            backup^.finish()

    def backup_to_file(
        mut self,
        path: Path,
        source_schema: String = "main",
        progress: Optional[BackupProgressFn] = None,
    ) raises:
        """Copies database `source_schema` into the file at `path`, replacing what's there.

        Runs a `Backup` with `run_to_completion()`: 100 pages per step with a 250 ms pause in
        between, so the connection stays usable by others while it copies.

        ```mojo
        from slight import Connection

        def save(mut db: Connection) raises:
            db.backup_to_file("snapshot.db")
        ```

        Args:
            path: The file to write. It's created if it doesn't exist.
            source_schema: The database to copy, e.g. `main`.
            progress: Called after each step.

        Raises:
            SqliteError: If the file can't be opened or the copy fails.
            Error: Whatever `progress` raises.
        """
        var dest = Connection.open(path)
        var backup = Backup[origin_of(dest), origin_of(self)](Pointer(to=dest), Pointer(to=self), "main", source_schema)
        try:
            backup.run_to_completion(progress=progress)
        finally:
            backup^.finish()

    def restore_from_file(
        mut self,
        path: Path,
        dest_schema: String = "main",
        progress: Optional[BackupProgressFn] = None,
    ) raises:
        """Replaces database `dest_schema` with the contents of the database file at `path`.

        The opposite of `backup_to_file`. Other connections to this database see the new
        contents once it finishes.

        Args:
            path: The database file to read.
            dest_schema: The database to overwrite, e.g. `main`.
            progress: Called after each step.

        Raises:
            SqliteError: If the file can't be opened or the copy fails.
            Error: Whatever `progress` raises.
        """
        var source = Connection.open(path, OpenFlag.READ_ONLY)
        var backup = Backup[origin_of(self), origin_of(source)](
            Pointer(to=self), Pointer(to=source), dest_schema, "main"
        )
        try:
            backup.run_to_completion(progress=progress)
        finally:
            backup^.finish()

    def blob_open[
        read_only: Bool = False
    ](
        mut self, var table: String, var column: String, row_id: Int64, *, var schema: String = "main"
    ) raises SqliteCallError -> Blob[origin_of(self), read_only]:
        """Opens a BLOB for incremental I/O.

        This is more efficient than loading an entire large BLOB value into
        memory when only part of it needs to be read or written.

        Parameters:
            read_only: If True, opens the BLOB for reading only. If False,
                opens the BLOB for reading and writing.

        Args:
            table: Name of the table containing the BLOB.
            column: Name of the column containing the BLOB.
            row_id: Row ID of the row containing the BLOB.
            schema: Name of the database schema containing the table
                (e.g. "main").

        Returns:
            A new `Blob` handle.

        Raises:
            SqliteError: If the BLOB could not be opened.
            FunctionUnavailableError: If the loaded libsqlite3 does not provide `sqlite3_blob_open`.
        """
        var ppBlob: Optional[MutExternalPointer[sqlite3_blob]] = None
        var flags: c_int = 0 if read_only else 1
        var ppBlob_ptr = Pointer(to=ppBlob)
        var rc = sqlite3_blob_open(
            self.unsafe_ptr(),
            schema.as_c_string_span().ptr(),
            table.as_c_string_span().ptr(),
            column.as_c_string_span().ptr(),
            row_id,
            flags,
            ppBlob_ptr,
        )
        if rc != SqliteResult.OK:
            raise self.decode_error(rc)

        guard case .some(blob) = ppBlob else:
            raise SqliteError(rc, "Sqlite returned a null blob.")
        return Blob[origin_of(self), read_only=read_only](Pointer(to=self), blob)
