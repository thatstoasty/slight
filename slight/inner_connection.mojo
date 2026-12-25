"""SQLite Inner DB Connection."""
from slight.authorizer import AuthorizerFn, _authorizer_callback
from slight.busy import BusyHandlerFn, _busy_handler_callback
from slight.checkpoint import CheckpointMode
from slight.collation import (
    CollationCompareFn,
    CollationNeededFn,
    _collation_compare_callback,
    _collation_needed_trampoline_ptr,
    _no_op_collation_destructor,
)
from slight.config import DbConfig
from slight.enums import DestructorHint
from slight.error import SqliteCallError, SqliteError, _get_error_msg, decode_error, raise_if_error
from slight.flags import OpenFlag, PrepFlag
from slight.functions import (
    AggregateFinalUDF,
    AggregateInitUDF,
    AggregateStepUDF,
    FunctionFlags,
    ScalarUDF,
    WindowAggregateInverseUDF,
    WindowAggregateValueUDF,
    _call_final_callback,
    _call_inverse_callback,
    _call_scalar_callback,
    _call_step_callback,
    _call_value_callback,
    _typed_destructor,
)
from slight.hooks import (
    CommitHookFn,
    PreupdateHookFn,
    RollbackHookFn,
    UpdateHookFn,
    WalHookFn,
    _commit_hook_trampoline_ptr,
    _preupdate_hook_trampoline_ptr,
    _rollback_hook_trampoline_ptr,
    _update_hook_trampoline_ptr,
    _wal_hook_trampoline_ptr,
)
from slight.limits import Limit
from slight.progress import ProgressHandlerFn, _progress_handler_callback
from slight.result import SqliteResult
from slight.serialize import DeserializationFlag, SerializationFlag
from slight.session import _apply_conflict_trampoline_ptr, _apply_filter_trampoline_ptr
from slight.sqlite3.api import SqliteLibrary
from slight.sqlite3.authorizer import sqlite3_remove_authorizer, sqlite3_set_authorizer
from slight.sqlite3.backup import (
    sqlite3_backup,
    sqlite3_backup_finish,
    sqlite3_backup_init,
    sqlite3_backup_pagecount,
    sqlite3_backup_remaining,
    sqlite3_backup_step,
)
from slight.sqlite3.busy import sqlite3_busy_handler, sqlite3_busy_timeout
from slight.sqlite3.collation import CollationCompareCallbackFn, sqlite3_collation_needed, sqlite3_create_collation_v2
from slight.sqlite3.config import sqlite3_db_config_int
from slight.sqlite3.db import (
    sqlite3_changes64,
    sqlite3_close,
    sqlite3_connection,
    sqlite3_db_cacheflush,
    sqlite3_db_filename,
    sqlite3_db_name,
    sqlite3_db_readonly,
    sqlite3_db_release_memory,
    sqlite3_get_autocommit,
    sqlite3_interrupt,
    sqlite3_is_interrupted,
    sqlite3_last_insert_rowid,
    sqlite3_next_stmt,
    sqlite3_open_v2,
    sqlite3_total_changes64,
    sqlite3_txn_state,
)
from slight.sqlite3.extension import sqlite3_enable_load_extension, sqlite3_load_extension
from slight.sqlite3.hooks import (
    sqlite3_commit_hook,
    sqlite3_preupdate_hook,
    sqlite3_rollback_hook,
    sqlite3_update_hook,
    sqlite3_wal_checkpoint,
    sqlite3_wal_checkpoint_v2,
    sqlite3_wal_hook,
)
from slight.sqlite3.limit import sqlite3_limit
from slight.sqlite3.log import sqlite3_log
from slight.sqlite3.memory import sqlite3_free, sqlite3_malloc64
from slight.sqlite3.progress import sqlite3_progress_handler
from slight.sqlite3.result import (
    SQLITE_LOCKED,
    SQLITE_LOCKED_SHAREDCACHE,
    sqlite3_errcode,
    sqlite3_errmsg,
    sqlite3_error_offset,
    sqlite3_extended_errcode,
)
from slight.sqlite3.serde import sqlite3_deserialize, sqlite3_serialize
from slight.sqlite3.session import sqlite3changeset_apply_v2
from slight.sqlite3.statement import sqlite3_finalize, sqlite3_prepare_v3, sqlite3_stmt, sqlite3_stmt_busy
from slight.sqlite3.trace import sqlite3_trace_v2
from slight.sqlite3.types import (
    _NULL_PTR,
    SQLITE_TXN_READ,
    SQLITE_TXN_WRITE,
    FunctionUnavailableError,
    MutExternalPointer,
)
from slight.sqlite3.udf import (
    sqlite3_create_aggregate_function,
    sqlite3_create_scalar_function,
    sqlite3_create_window_function,
    sqlite3_remove_function,
)
from slight.sqlite3.unlock_notify import sqlite3_unlock_notify
from slight.sqlite3.vtab import sqlite3_create_module_v2, sqlite3_module
from slight.sqlite_buffer import SqliteMallocBuffer
from slight.trace import TraceEventCodes, TraceFn, _trace_v2_callback
from slight.transaction import TransactionState
from slight.types.to_sql import ToSQL
from slight.unlock_notify import _unlock_notify_cb
from slight.util import CopyDestructible, MoveDestructible, _c_char_ptr_to_path, _ptr_move
from std.atomic import Atomic
from std.ffi import CStringSpan, c_char, c_int, c_uchar
from std.memory import unsafe_memcpy
from std.memory.alloc import Allocation, dealloc
from std.pathlib import Path
from std.utils.lock import SpinWaiter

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
    make_read_only_module,
    make_update_module,
    no_destroy,
    no_transaction,
)


def _free_module(var module: Allocation[sqlite3_module]):
    """Free a `sqlite3_module` allocation owned by an `InnerConnection`.

    Args:
        module: The module allocation to free.
    """
    dealloc(module^)


def _leak_module(var module: Allocation[sqlite3_module]):
    """Intentionally retain a module allocation when SQLite refuses close.

    Args:
        module: The module allocation SQLite may still reference.
    """
    _ = module^.unsafe_leak()


@fieldwise_init
struct InnerConnection(
    not Deinitable else "InnerConnection must be explicitly destroyed. Use self.close() to destroy.", Movable
):
    """A connection to a SQLite3 database."""

    var db: MutExternalPointer[sqlite3_connection]
    """A pointer to the underlying sqlite3 connection. This is managed by the InnerConnection and should not be accessed directly."""
    var modules: List[Allocation[sqlite3_module]]
    """Virtual table modules registered on this connection.

    SQLite only borrows the module pointers passed to `sqlite3_create_module_v2`,
    so the allocations are owned here and freed only after SQLite confirms that
    the connection has closed successfully."""
    var _lib: SqliteLibrary
    """The loaded library, kept so that frequent calls skip the global lookup."""

    def __init__(out self, var path: String, flags: OpenFlag, var vfs: Optional[String] = None) raises:
        """Open a SQLite3 database connection with default flags.

        Args:
            path: The file path to the SQLite database.
            flags: The flags to use when opening the database.
            vfs: The name of the VFS to use, or None for the default.

        Returns:
            A new wrapper connection around an open sqlite3 connection.

        Raises:
            Will return an `Error` if the underlying SQLite open call fails.
        """
        var maybe_db: Optional[MutExternalPointer[sqlite3_connection]] = None
        var result = sqlite3_open_v2(
            path.as_c_string_span().ptr(),
            Pointer(to=maybe_db),
            flags.value,
            Optional(vfs.value().as_c_string_span().ptr()) if vfs else None,
        )

        if result != SqliteResult.OK:
            # sqlite3_open_v2 may return an allocated handle even when opening
            # fails. SQLite requires that handle to be closed by the caller.
            var detail = String()
            if case .some(db) = maybe_db:
                # The handle carries the reason, e.g. "no such vfs: x" or "unable to open database file".
                if case .some(msg_ptr) = sqlite3_errmsg(db):
                    detail = String(": ", StringSpan(unsafe_from_utf8=CStringSpan(unsafe_from_ptr=msg_ptr)))
                _ = sqlite3_close(db)
            raise Error(t"Could not open database: {SqliteResult(result)}{detail}")

        guard case .some(db) = maybe_db else:
            raise Error("sqlite3_open_v2 returned SQLITE_OK without a connection handle")
        self.db = db
        self.modules = []
        self._lib = SqliteLibrary.load()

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
        return (
            self.db.unsafe_mut_cast[origin.mut]()
            .unsafe_origin_cast[origin]()
            .unsafe_address_space_cast[address_space]()
        )

    def is_autocommit(self) -> Bool:
        """Returns whether the connection is in auto-commit mode.

        Returns:
            True if the connection is in auto-commit mode, False otherwise.
        """
        return sqlite3_get_autocommit(self.unsafe_ptr()) != 0

    def is_busy(self) -> Bool:
        """Returns whether the connection is currently busy.

        Returns:
            True if the connection is busy, False otherwise.
        """
        var stmt = sqlite3_next_stmt(self.unsafe_ptr(), Optional[MutExternalPointer[sqlite3_stmt]](None))
        while stmt:
            if sqlite3_stmt_busy(stmt.value()):
                return True
            stmt = sqlite3_next_stmt(self.unsafe_ptr(), stmt)
        return False

    def close(deinit self) -> SqliteResult:
        """Closes the SQLite connection, consuming this wrapper.

        If destruction proceeds after SQLITE_BUSY, SQLite still
        owns a live connection; module allocations are intentionally leaked so
        that SQLite cannot dereference freed module memory.

        Returns:
            The SqliteResult code from SQLite.
        """
        var result = sqlite3_close(self.unsafe_ptr())
        debug_assert(
            result == SqliteResult.OK,
            t"sqlite3_close failed (likely {result}): a statement, blob, or backup outlived its connection",
        )

        # If the user performed unsafe operations and left sqlite resources open, SQLite will return SQLITE_BUSY.
        # In that case, we intentionally leak the module allocations to avoid freeing memory that SQLite may still reference.
        if result == SqliteResult.OK:
            self.modules^.deinit_with(_free_module)
        else:
            self.modules^.deinit_with(_leak_module)
        return result

    def interrupt(mut self):
        """Interrupts the longest-running query currently executing on this
        connection, causing it to abort at its earliest opportunity.
        """
        sqlite3_interrupt(self.unsafe_ptr())

    def is_interrupted(self) raises FunctionUnavailableError -> Bool:
        """Returns whether an interrupt is currently pending on this connection.

        Returns:
            True if `interrupt()` has been called and the interrupt is still
            pending, False otherwise.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 is missing a C function this needs.
        """
        return sqlite3_is_interrupted(self.unsafe_ptr()) == 1

    def changes(self) -> Int64:
        """Returns the number of rows changed by the last INSERT, UPDATE, or DELETE statement.

        Returns:
            The number of rows changed.
        """
        return sqlite3_changes64(self.unsafe_ptr(), lib=self._lib)

    def total_changes(self) -> Int64:
        """Returns the total number of changes made to the database.

        Returns:
            The total number of changes.
        """
        return sqlite3_total_changes64(self.unsafe_ptr())

    def last_insert_row_id(self) -> Int64:
        """Returns the row ID of the last inserted row.

        Returns:
            The row ID of the last inserted row.
        """
        return sqlite3_last_insert_rowid(self.unsafe_ptr(), lib=self._lib)

    def prepare(
        mut self, mut sql: String, flags: PrepFlag = PrepFlag.NONE
    ) raises SqliteError -> Tuple[Optional[MutExternalPointer[sqlite3_stmt]], UInt]:
        """Prepares an SQL statement for execution.

        Args:
            sql: The SQL statement to prepare.
            flags: The flags to use when preparing the statement.

        Returns:
            A tuple containing a pointer to the prepared statement and the length of the remaining unused SQL text.

        Raises:
            Will return an `Error` if the underlying SQLite prepare call fails.
        """
        var stmt: Optional[MutExternalPointer[sqlite3_stmt]] = None
        var str = sql.as_c_string_span().ptr()
        var c_tail = Pointer(to=str)

        try:
            self.raise_if_error(
                sqlite3_prepare_v3(
                    self.unsafe_ptr(),
                    str,
                    Int32(sql.byte_length()),
                    flags.value,
                    Pointer(to=stmt),
                    c_tail,
                    lib=self._lib,
                ),
            )
        except e:
            if stmt:
                _ = sqlite3_finalize(stmt.value())
            raise e^

        var tail: UInt = 0
        var tail_len = len(CStringSpan(unsafe_from_ptr=c_tail[]).as_bytes())
        if tail_len > 0:
            var n = sql.byte_length() - tail_len

            # Somehow the remaining tail is negative, or is longer than the original sql. Set to 0.
            if n <= 0 or n >= sql.byte_length():
                tail = 0
            else:
                tail = UInt(n)

        if not stmt:
            return (None, tail)
        return stmt.value(), tail

    def path(self) -> Optional[Path]:
        """Returns the file path of the database.

        Returns:
            The file path of the database, or None if the database is in-memory.
        """
        var db_name = "main"
        return sqlite3_db_filename(self.unsafe_ptr(), db_name.as_c_string_span().ptr()).map(_c_char_ptr_to_path)

    def db_config(mut self, option: DbConfig, value: c_int) -> Tuple[SqliteResult, Bool]:
        """Reads or sets an on/off `sqlite3_db_config` option.

        Args:
            option: The option.
            value: 1 to turn it on, 0 to turn it off, -1 to only read it.

        Returns:
            The result code, and whether the option is on after the call.
        """
        var out = c_int(0)
        var result = sqlite3_db_config_int(self.unsafe_ptr(), option.value, value, Pointer(to=out))
        return (SqliteResult(result), out != 0)

    def transaction_state(
        self, mut db_name: Optional[String]
    ) raises FunctionUnavailableError -> Optional[TransactionState]:
        """Returns the transaction state of a database, or of the connection.

        Args:
            db_name: A database name, or None for the highest state across all databases.

        Returns:
            The state, or None if `db_name` is not an attached database.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not provide `sqlite3_txn_state`.
        """
        var state = sqlite3_txn_state(
            self.unsafe_ptr(), Optional(db_name.value().as_c_string_span().ptr()) if db_name else None
        )
        if state < 0:
            return None
        elif state == SQLITE_TXN_READ:
            return TransactionState.read
        elif state == SQLITE_TXN_WRITE:
            return TransactionState.write
        else:
            return TransactionState.none

    def db_name(mut self, index: UInt) -> Optional[String]:
        """Returns the name of the attached database at `index` (0 is `main`, 1 is `temp`).

        Args:
            index: The database index.

        Returns:
            The name, or None if `index` is out of range.
        """
        guard case .some(name) = sqlite3_db_name(self.unsafe_ptr(), c_int(index)) else:
            return None
        return String(CStringSpan(unsafe_from_ptr=name))

    def release_memory(mut self) -> SqliteResult:
        """Frees as much of the connection's cache memory as possible.

        Returns:
            The result code.
        """
        return sqlite3_db_release_memory(self.unsafe_ptr())

    def cache_flush(mut self) raises FunctionUnavailableError -> SqliteResult:
        """Writes dirty pages in the connection's cache to disk, without committing.

        Returns:
            The result code.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not provide `sqlite3_db_cacheflush`.
        """
        return sqlite3_db_cacheflush(self.unsafe_ptr())

    def is_database_read_only(self, mut database: String) raises -> Bool:
        """Checks if the specified database is opened in read-only mode.

        Args:
            database: The name of the database (e.g., "main", "temp").

        Returns:
            True if the database is read-only, False otherwise.

        Raises:
            Error: If the database name is invalid or if there is an error checking the database mode.
        """
        var state = sqlite3_db_readonly(self.unsafe_ptr(), database.as_c_string_span().ptr())
        if state == 1:
            return True
        elif state == 0:
            return False
        else:
            # TODO: Sqlite should only return -1 here, but I'm not going to handle the scenario where it doesn't
            # The chances that sqlite sends an invalid value is low.
            raise Error(t"The given database name is not valid: {database}")

    def raise_if_error(self, code: SqliteResult) raises SqliteError:
        """Raises if the SQLite error code is not `SQLITE_OK`.

        Args:
            code: The SQLite error code.

        Raises:
            SqliteError: If the SQLite error code is not `SQLITE_OK`.
        """
        raise_if_error(self.unsafe_ptr(), code)

    def error_offset(mut self) -> Optional[Int]:
        """Returns where in the SQL the most recent error happened, if SQLite knows.

        Returns:
            The byte offset into the SQL of the most recently prepared statement, or None.
        """
        try:
            var offset = sqlite3_error_offset(self.unsafe_ptr())
            # -1 means no offset is known; 0 is a real offset (an error at the start of the SQL).
            if offset >= 0:
                return Int(offset)
        except:
            pass  # sqlite3_error_offset is 3.38+.
        return None

    def error_code(self) -> SqliteResult:
        """Returns the primary result code of the most recent failed call on this connection.

        Returns:
            The primary result code, e.g. `SqliteResult.CONSTRAINT`.
        """
        return sqlite3_errcode(self.unsafe_ptr())

    def extended_error_code(self) -> SqliteResult:
        """Returns the extended result code of the most recent failed call on this connection.

        Returns:
            The extended result code, e.g. `SqliteResult.CONSTRAINT_UNIQUE`.
        """
        return sqlite3_extended_errcode(self.unsafe_ptr())

    def error_msg(self, code: SqliteResult) -> Optional[CStringSpan[origin_of(self)]]:
        """Checks for the error message set in sqlite3, or what the description of the provided code is.

        Args:
            code: The SQLite error code.

        Returns:
            An optional string span containing the error message, or None if not found.
        """
        guard case .some(msg) = _get_error_msg(self.unsafe_ptr(), code) else:
            return None

        # We cast origin to make sure it doesn't outlive the life of the connection.
        return CStringSpan(unsafe_from_ptr=msg.ptr().unsafe_origin_cast[origin_of(self)]())

    def decode_error(self, code: SqliteResult) -> SqliteError:
        """Returns a SqliteError for SQLite error codes that are not `SQLITE_OK`.

        Args:
            code: The SQLite error code.

        Returns:
            SqliteError: The decoded SQLite error.
        """
        return decode_error(self.unsafe_ptr(), code)

    # TODO: V should be constrained to ToSQL, but I want to keep extensions private from users for now.
    def create_scalar_function[
        P: MoveDestructible,
        V: MoveDestructible,
        //,
        x_func: ScalarUDF[V],
    ](mut self, mut fn_name: String, n_arg: Int, flags: FunctionFlags, var pApp: P) -> SqliteResult:
        """Attach a user-defined scalar function to a database connection.

        The function will remain available until the connection is closed or
        until it is explicitly removed via `remove_function`.

        For scalar functions, only `x_func` is used. The xStep and xFinal
        callbacks are set to NULL internally, as required by SQLite.

        `pApp` is moved onto the heap and handed to SQLite, which owns it from then on. It is destroyed and freed
        when the function is removed or replaced, or when the connection is closed.

        Parameters:
            P: The type of the application data to be passed to the callback.
            V: The return type of the scalar function, which must conform to `ToSQL`.
            x_func: The scalar function callback implementation.

        Args:
            fn_name: Name of the SQL function to create.
            n_arg: Number of arguments the function accepts (-1 for variable number).
            flags: Function flags (encoding, determinism, etc.).
            pApp: Application data passed to the callback. Ownership moves to SQLite.

        Returns:
            The SqliteResult code from the create function operation.
        """
        comptime assert conforms_to(
            V, ToSQL
        ), t"Return type V must conform to `ToSQL` trait. {reflect[V].name()} does not implement `ToSQL`."

        # Move the data to the heap and pass a pointer to it as pApp.
        # It is destroyed and freed by `_typed_destructor[...]` when the
        # function is removed or replaced, or when the connection is closed.
        var pAppPtr = _ptr_move(pApp^)
        return sqlite3_create_scalar_function(
            self.unsafe_ptr(),
            fn_name.as_c_string_span().ptr(),
            c_int(n_arg),
            flags.value,
            pAppPtr.unsafe_bitcast[NoneType](),
            _call_scalar_callback[x_func],
            _typed_destructor[P],
        )

    def create_scalar_function[
        V: MoveDestructible, //, x_func: ScalarUDF[V]
    ](mut self, mut fn_name: String, n_arg: Int, flags: FunctionFlags,) -> SqliteResult:
        """Attach a user-defined scalar function to a database connection.

        The function will remain available until the connection is closed or
        until it is explicitly removed via `remove_function`.

        For scalar functions, only `x_func` is used. The xStep and xFinal
        callbacks are set to NULL internally, as required by SQLite.

        Parameters:
            V: The return type of the scalar function, which must conform to `ToSQL`.
            x_func: The scalar function callback implementation.

        Args:
            fn_name: Name of the SQL function to create.
            n_arg: Number of arguments the function accepts (-1 for variable number).
            flags: Function flags (encoding, determinism, etc.).

        Returns:
            The SqliteResult code from the create function operation.
        """
        comptime assert conforms_to(
            V, ToSQL
        ), t"Return type V must conform to `ToSQL` trait. {reflect[V].name()} does not implement `ToSQL`."

        return sqlite3_create_scalar_function(
            self.unsafe_ptr(),
            fn_name.as_c_string_span().ptr(),
            c_int(n_arg),
            flags.value,
            _NULL_PTR,
            _call_scalar_callback[x_func],
            None,
        )

    def create_aggregate_function[
        A: MoveDestructible,
        T: MoveDestructible,
        P: MoveDestructible,
        //,
        init_fn: AggregateInitUDF[A],
        step_fn: AggregateStepUDF[A],
        final_fn: AggregateFinalUDF[A, T],
    ](mut self, mut fn_name: String, n_arg: Int, flags: FunctionFlags, var pApp: P) -> SqliteResult:
        """Attach a user-defined aggregate function to a database connection.

        Aggregate functions process multiple rows and produce a single result.
        The `x_step` callback is called once per row, and `x_final` is called
        once at the end to produce the result.

        Use `FunctionContext.aggregate_context()` inside the callbacks to manage
        per-group state.

        Parameters:
            A: The type of the aggregate state.
            T: The return type of the aggregate function. Must conform to `ToSQL`.
            P: The type of the application data to be passed to the callbacks.
            init_fn: The callback to initialize the aggregate state for a new group.
            step_fn: The callback to update the aggregate state for each row in the group.
            final_fn: The callback to compute the final result from the aggregate state.

        Args:
            fn_name: Name of the SQL aggregate function to create.
            n_arg: Number of arguments (-1 for variable number).
            flags: Function flags.
            pApp: Application data passed to the callbacks. Ownership moves to SQLite.

        Returns:
            The SqliteResult code from the create function operation.
        """
        comptime assert conforms_to(
            T, ToSQL
        ), t"Return type T must conform to `ToSQL` trait. {reflect[T].name()} does not implement `ToSQL`."

        # Move the data to the heap and pass a pointer to it as pApp.
        # It is destroyed and freed by `_typed_destructor[...]` when the
        # function is removed or replaced, or when the connection is closed.
        var pAppPtr = _ptr_move(pApp^)
        return sqlite3_create_aggregate_function(
            self.unsafe_ptr(),
            fn_name.as_c_string_span().ptr(),
            c_int(n_arg),
            flags.value,
            pAppPtr.unsafe_bitcast[NoneType](),
            _call_step_callback[init_fn, step_fn],
            _call_final_callback[init_fn, final_fn],
            _typed_destructor[P],
        )

    def create_aggregate_function[
        A: MoveDestructible,
        T: MoveDestructible,
        //,
        init_fn: AggregateInitUDF[A],
        step_fn: AggregateStepUDF[A],
        final_fn: AggregateFinalUDF[A, T],
    ](mut self, mut fn_name: String, n_arg: Int, flags: FunctionFlags,) -> SqliteResult:
        """Attach a user-defined aggregate function to a database connection.

        Aggregate functions process multiple rows and produce a single result.
        The `x_step` callback is called once per row, and `x_final` is called
        once at the end to produce the result.

        Use `FunctionContext.aggregate_context()` inside the callbacks to manage
        per-group state.

        Parameters:
            A: The type of the aggregate state.
            T: The return type of the aggregate function. Must conform to `ToSQL`.
            init_fn: The callback to initialize the aggregate state for a new group.
            step_fn: The callback to update the aggregate state for each row in the group.
            final_fn: The callback to compute the final result from the aggregate state.

        Args:
            fn_name: Name of the SQL aggregate function to create.
            n_arg: Number of arguments (-1 for variable number).
            flags: Function flags.

        Returns:
            The SqliteResult code from the create function operation.
        """
        comptime assert conforms_to(
            T, ToSQL
        ), t"Return type T must conform to `ToSQL` trait. {reflect[T].name()} does not implement `ToSQL`."

        return sqlite3_create_aggregate_function(
            self.unsafe_ptr(),
            fn_name.as_c_string_span().ptr(),
            c_int(n_arg),
            flags.value,
            _NULL_PTR,
            _call_step_callback[init_fn, step_fn],
            _call_final_callback[init_fn, final_fn],
            None,
        )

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
        mut self, mut fn_name: String, n_arg: Int, flags: FunctionFlags, var pApp: P
    ) raises FunctionUnavailableError -> SqliteResult:
        """Attach a user-defined aggregate function to a database connection.

        Aggregate functions process multiple rows and produce a single result.
        The `x_step` callback is called once per row, and `x_final` is called
        once at the end to produce the result.

        Use `FunctionContext.aggregate_context()` inside the callbacks to manage
        per-group state.

        Parameters:
            A: The type of the aggregate state.
            T: The return type of the aggregate function. Must conform to `ToSQL`.
            P: The type of the application data to be passed to the callbacks.
            init_fn: The callback to initialize the aggregate state for a new group.
            step_fn: The callback to update the aggregate state for each row in the group.
            final_fn: The callback to compute the final result from the aggregate state.
            value_fn: The callback to compute the current value of the window function without finalizing (for use in window frames).
            inverse_fn: The callback to update the aggregate state when a row is removed from a window.

        Args:
            fn_name: Name of the SQL aggregate function to create.
            n_arg: Number of arguments (-1 for variable number).
            flags: Function flags.
            pApp: Application data passed to the callbacks. Ownership moves to SQLite.

        Returns:
            The SqliteResult code from the create function operation.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 is missing a C function this needs.
        """
        comptime assert conforms_to(
            T, ToSQL
        ), t"Return type T must conform to `ToSQL` trait. {reflect[T].name()} does not implement `ToSQL`."

        # Move the data to the heap and pass a pointer to it as pApp.
        # It is destroyed and freed by `_typed_destructor[...]` when the
        # function is removed or replaced, or when the connection is closed.
        var pAppPtr = _ptr_move(pApp^)
        try:
            return sqlite3_create_window_function(
                self.unsafe_ptr(),
                fn_name.as_c_string_span().ptr(),
                c_int(n_arg),
                flags.value,
                pAppPtr.unsafe_bitcast[NoneType](),
                _call_step_callback[init_fn, step_fn],
                _call_final_callback[init_fn, final_fn],
                _call_value_callback[value_fn],
                _call_inverse_callback[inverse_fn],
                _typed_destructor[P],
            )
        except FunctionUnavailableError as e:
            # `sqlite3_create_window_function` is unavailable, so SQLite never took ownership of the data.
            # (When SQLite itself rejects the call, it runs `_typed_destructor` on it.)
            _typed_destructor[P](pAppPtr.unsafe_bitcast[NoneType]())
            raise e^

    def create_window_function[
        A: CopyDestructible,
        T: MoveDestructible,
        //,
        init_fn: AggregateInitUDF[A],
        step_fn: AggregateStepUDF[A],
        final_fn: AggregateFinalUDF[A, T],
        value_fn: WindowAggregateValueUDF[A, T],
        inverse_fn: WindowAggregateInverseUDF[A],
    ](mut self, mut fn_name: String, n_arg: Int, flags: FunctionFlags,) raises FunctionUnavailableError -> SqliteResult:
        """Attach a user-defined aggregate function to a database connection.

        Aggregate functions process multiple rows and produce a single result.
        The `x_step` callback is called once per row, and `x_final` is called
        once at the end to produce the result.

        Use `FunctionContext.aggregate_context()` inside the callbacks to manage
        per-group state.

        Parameters:
            A: The type of the aggregate state.
            T: The return type of the aggregate function. Must conform to `ToSQL`.
            init_fn: The callback to initialize the aggregate state for a new group.
            step_fn: The callback to update the aggregate state for each row in the group.
            final_fn: The callback to compute the final result from the aggregate state.
            value_fn: The callback to compute the current value of the window function without finalizing (for use in window frames).
            inverse_fn: The callback to update the aggregate state when a row is removed from a window.

        Args:
            fn_name: Name of the SQL aggregate function to create.
            n_arg: Number of arguments (-1 for variable number).
            flags: Function flags.

        Returns:
            The SqliteResult code from the create function operation.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 is missing a C function this needs.
        """
        comptime assert conforms_to(
            T, ToSQL
        ), t"Return type T must conform to `ToSQL` trait. {reflect[T].name()} does not implement `ToSQL`."

        return sqlite3_create_window_function(
            self.unsafe_ptr(),
            fn_name.as_c_string_span().ptr(),
            c_int(n_arg),
            flags.value,
            _NULL_PTR,
            _call_step_callback[init_fn, step_fn],
            _call_final_callback[init_fn, final_fn],
            _call_value_callback[value_fn],
            _call_inverse_callback[inverse_fn],
            None,
        )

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
    ](mut self, mut module_name: String) raises FunctionUnavailableError -> SqliteResult:
        """Register a read-only virtual table module with this connection.

        Allocates a `sqlite3_module` on the heap, fills in all required and
        stub callbacks, then calls `sqlite3_create_module_v2` to register it.
        SQLite only borrows the module pointer, so the allocation is retained by
        this connection and freed by `close()` after `sqlite3_close` has
        unregistered it.

        Parameters:
            T: The user-provided virtual table state type.
            C: The user-provided cursor state type.
            connect_fn: Called for both xCreate and xConnect.
            best_index_fn: Called for xBestIndex.
            open_fn: Called for xOpen to create a new cursor.
            filter_fn: Called for xFilter to begin a scan.
            next_fn: Called for xNext to advance the cursor.
            eof_fn: Called for xEof to check end-of-rows.
            column_fn: Called for xColumn to retrieve a column value.
            rowid_fn: Called for xRowid to retrieve the rowid.
            eponymous_only: Register a table-valued function only, rejecting `CREATE VIRTUAL TABLE`.

        Args:
            module_name: Name to register the virtual table module under.

        Returns:
            SQLITE_OK on success, or an error code on failure.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 is missing a C function this needs.
        """
        var module = make_read_only_module[
            connect_fn,
            best_index_fn,
            open_fn,
            filter_fn,
            next_fn,
            eof_fn,
            column_fn,
            rowid_fn,
            eponymous_only,
        ]()
        return self._register_module(module_name, module^)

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
    ](mut self, mut module_name: String) raises FunctionUnavailableError -> SqliteResult:
        """Register a writable virtual table module with this connection.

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

        Returns:
            SQLITE_OK on success, or an error code on failure.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 is missing a C function this needs.
        """
        var module = make_update_module[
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
        ]()
        return self._register_module(module_name, module^)

    def _register_module(
        mut self, mut module_name: String, var module: Allocation[sqlite3_module]
    ) raises FunctionUnavailableError -> SqliteResult:
        """Registers `module` and keeps it alive until the connection closes.

        Args:
            module_name: Name to register the module under.
            module: The module.

        Returns:
            SQLITE_OK on success, or an error code on failure.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not provide `sqlite3_create_module_v2`.
        """
        # Register first, then take ownership. The allocation is retained even
        # when registration fails, since SQLite is given a NULL destructor and
        # so never frees it on the error path either.
        var result: SqliteResult
        try:
            result = sqlite3_create_module_v2(
                self.unsafe_ptr(),
                module_name.as_c_string_span().ptr(),
                module.unsafe_ptr(),
                _NULL_PTR,
                DestructorHint.static.destructor(),
            )
        except FunctionUnavailableError as e:
            # `sqlite3_create_module_v2` is unavailable, so SQLite never saw the module.
            dealloc(module^)
            raise e^
        self.modules.append(module^)
        return result

    def remove_function(
        mut self,
        mut fn_name: String,
        n_arg: Int,
    ) -> SqliteResult:
        """Remove a user-defined function from a database connection.

        `fn_name` and `n_arg` should match the name and number of arguments
        given to `create_scalar_function`, `create_aggregate_function`, or
        `create_window_function`.

        Args:
            fn_name: Name of the SQL function to remove.
            n_arg: Number of arguments the function was registered with.

        Returns:
            SQLITE_OK on success, or an error code on failure.
        """
        # To delete a function, pass NULL for all callbacks and pApp,
        # with UTF8 encoding.
        return sqlite3_remove_function(
            self.unsafe_ptr(),
            fn_name.as_c_string_span().ptr(),
            c_int(n_arg),
        )

    def busy_timeout(mut self, ms: c_int) -> SqliteResult:
        """Set a busy handler that sleeps for a specified amount of time when a
        table is locked.

        The handler will sleep multiple times until at least `ms` milliseconds
        of sleeping have accumulated. Calling this with an argument less than
        or equal to zero turns off all busy handlers.

        Args:
            ms: Maximum time to wait in milliseconds.

        Returns:
            SQLITE_OK on success, or an error code on failure.
        """
        return sqlite3_busy_timeout(self.unsafe_ptr(), ms)

    def busy_handler(mut self, callback: BusyHandlerFn) -> SqliteResult:
        """Register a callback to handle `SQLITE_BUSY` errors.

        The callback is invoked with the number of prior retries.
        Return `True` from the callback to retry, `False` to stop.

        There can only be a single busy handler per database connection.
        Setting a new busy handler clears any previously set handler.
        Calling `busy_timeout()` also clears any custom busy handler.

        Args:
            callback: A busy handler callback function.

        Returns:
            SQLITE_OK on success, or an error code on failure.
        """
        var fn_val = callback
        # Transmute: store def pointer VALUE as the void pointer address
        # (same as Rust's `f as *mut c_void`). Taking the ADDRESS of `fn_val`
        # here would hand SQLite a pointer into this frame, which dies on
        # return — SQLite dereferences it later, from a dead stack slot.
        var ctx = Pointer(to=fn_val).unsafe_bitcast[MutExternalPointer[NoneType]]()[]
        return sqlite3_busy_handler(
            self.unsafe_ptr(),
            _busy_handler_callback,
            ctx,
        )

    def clear_busy_handler(mut self) -> SqliteResult:
        """Clears the set busy handler callback.

        The busy handler is cleared and `SQLITE_BUSY` is returned immediately upon encountering a lock.

        Returns:
            SQLITE_OK on success, or an error code on failure.
        """
        # Passing timeout=0 clears all busy handlers (per SQLite docs).
        return sqlite3_busy_timeout(self.unsafe_ptr(), 0)

    def limit(self, limit: Limit) -> Int32:
        """Returns the current value of a run-time limit.

        Args:
            limit: The limit category to query.

        Returns:
            The current value of the limit.
        """
        return sqlite3_limit(self.unsafe_ptr(), limit.code(), -1)

    def set_limit(mut self, limit: Limit, new_val: Int32) -> Int32:
        """Changes a run-time limit, returning the prior value.

        Args:
            limit: The limit category to change.
            new_val: The new value for the limit.

        Returns:
            The previous value of the limit, or -1 if the limit category is
            invalid.
        """
        return sqlite3_limit(self.unsafe_ptr(), limit.code(), new_val)

    def trace_v2(mut self, mask: TraceEventCodes, callback: TraceFn) -> SqliteResult:
        """Register a trace callback (version 2).

        The callback is invoked for each event type selected by `mask`.

        Args:
            mask: Bitmask of `TraceEventCodes` to monitor.
            callback: A trace callback function.

        Returns:
            SQLITE_OK on success, or an error code on failure.
        """
        var fn_val = callback
        # Transmute: store def pointer VALUE as the void pointer address
        # (same as Rust's `f as *mut c_void`)
        var ctx = Pointer(to=fn_val).unsafe_bitcast[MutExternalPointer[NoneType]]()[]
        return sqlite3_trace_v2(
            self.unsafe_ptr(),
            mask.value,
            _trace_v2_callback,
            ctx,
        )

    def clear_trace_v2(mut self) -> SqliteResult:
        """Disable tracing by unregistering the trace callback.

        Returns:
            SQLITE_OK on success, or an error code on failure.
        """
        # Passing mask=0 disables tracing regardless of the callback pointer.
        return sqlite3_trace_v2(
            self.unsafe_ptr(),
            0,
            _trace_v2_callback,
            _NULL_PTR,
        )

    def register_commit_hook(mut self, callback: CommitHookFn):
        """Register a callback invoked whenever a transaction is committed.

        Args:
            callback: A `CommitHookFn` callback. Returning `True` converts the commit into a rollback.
        """
        var fn_val = callback
        var ctx = Pointer(to=fn_val).unsafe_bitcast[MutExternalPointer[NoneType]]()[]
        _ = sqlite3_commit_hook(self.unsafe_ptr(), _commit_hook_trampoline_ptr(), ctx)

    def register_wal_hook(mut self, callback: WalHookFn) raises FunctionUnavailableError:
        """Register a callback invoked after each commit in WAL mode.

        Args:
            callback: A `WalHookFn` callback.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not provide `sqlite3_wal_hook`.
        """
        var fn_val = callback
        var ctx = Pointer(to=fn_val).unsafe_bitcast[MutExternalPointer[NoneType]]()[]
        _ = sqlite3_wal_hook(self.unsafe_ptr(), _wal_hook_trampoline_ptr(), ctx)

    def clear_wal_hook(mut self) raises FunctionUnavailableError:
        """Unregister the WAL hook. This also removes SQLite's automatic checkpointing hook.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not provide `sqlite3_wal_hook`.
        """
        _ = sqlite3_wal_hook(self.unsafe_ptr(), None, _NULL_PTR)

    def set_collation_needed(mut self, callback: CollationNeededFn) -> SqliteResult:
        """Register a callback invoked when a statement uses an unregistered collation.

        Args:
            callback: A `CollationNeededFn` callback.

        Returns:
            The result code.
        """
        var fn_val = callback
        var ctx = Pointer(to=fn_val).unsafe_bitcast[MutExternalPointer[NoneType]]()[]
        return sqlite3_collation_needed(self.unsafe_ptr(), ctx, _collation_needed_trampoline_ptr())

    def clear_collation_needed(mut self) -> SqliteResult:
        """Unregister the collation-needed callback.

        Returns:
            The result code.
        """
        return sqlite3_collation_needed(self.unsafe_ptr(), _NULL_PTR, None)

    def clear_commit_hook(mut self):
        """Unregister the commit hook, if any.

        Passes a NULL `xCallback` so SQLite fully unregisters the hook rather
        than leaving an inert trampoline registered.
        """
        _ = sqlite3_commit_hook(self.unsafe_ptr(), None, _NULL_PTR)

    def register_rollback_hook(mut self, callback: RollbackHookFn):
        """Register a callback invoked whenever a transaction is rolled back.

        Args:
            callback: A `RollbackHookFn` callback.
        """
        var fn_val = callback
        var ctx = Pointer(to=fn_val).unsafe_bitcast[MutExternalPointer[NoneType]]()[]
        _ = sqlite3_rollback_hook(self.unsafe_ptr(), _rollback_hook_trampoline_ptr(), ctx)

    def clear_rollback_hook(mut self):
        """Unregister the rollback hook, if any.

        Passes a NULL `xCallback` so SQLite fully unregisters the hook rather
        than leaving an inert trampoline registered.
        """
        _ = sqlite3_rollback_hook(self.unsafe_ptr(), None, _NULL_PTR)

    def register_update_hook(mut self, callback: UpdateHookFn):
        """Register a callback invoked whenever a row is inserted, updated,
        or deleted in a rowid table.

        Args:
            callback: An `UpdateHookFn` callback.
        """
        var fn_val = callback
        var ctx = Pointer(to=fn_val).unsafe_bitcast[MutExternalPointer[NoneType]]()[]
        sqlite3_update_hook(self.unsafe_ptr(), _update_hook_trampoline_ptr(), ctx)

    def clear_update_hook(mut self):
        """Unregister the update hook, if any.

        Passes a NULL `xCallback` so SQLite fully unregisters the hook rather
        than leaving an inert trampoline registered.
        """
        sqlite3_update_hook(self.unsafe_ptr(), None, _NULL_PTR)

    def apply_changeset(
        mut self, data: Span[Byte, _], ctx: MutPointer[NoneType, _], flags: c_int
    ) raises FunctionUnavailableError -> SqliteResult:
        """Apply a changeset with `sqlite3changeset_apply_v2`, using slight's filter and conflict trampolines.

        Args:
            data: The changeset bytes.
            ctx: Pointer to the `_ApplyContext` holding the user's callbacks.
            flags: `SQLITE_CHANGESETAPPLY_*` flags.

        Returns:
            SQLITE_OK on success, or an error code on failure.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 was built without the session extension.
        """
        return sqlite3changeset_apply_v2(
            self.unsafe_ptr(),
            c_int(len(data)),
            data.unsafe_ptr().unsafe_bitcast[NoneType](),
            _apply_filter_trampoline_ptr(),
            _apply_conflict_trampoline_ptr(),
            ctx,
            _NULL_PTR,
            _NULL_PTR,
            flags,
        )

    def register_preupdate_hook(mut self, callback: PreupdateHookFn) raises FunctionUnavailableError:
        """Register a callback invoked before each row is inserted, updated, or deleted.

        Args:
            callback: A `PreupdateHookFn` callback.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 was built without `SQLITE_ENABLE_PREUPDATE_HOOK`.
        """
        var fn_val = callback
        var ctx = Pointer(to=fn_val).unsafe_bitcast[MutExternalPointer[NoneType]]()[]
        sqlite3_preupdate_hook(self.unsafe_ptr(), _preupdate_hook_trampoline_ptr(), ctx)

    def clear_preupdate_hook(mut self) raises FunctionUnavailableError:
        """Unregister the pre-update hook, if any.

        Passes a NULL `xPreUpdate` so SQLite fully unregisters the hook rather
        than leaving an inert trampoline registered.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 was built without `SQLITE_ENABLE_PREUPDATE_HOOK`.
        """
        sqlite3_preupdate_hook(self.unsafe_ptr(), None, _NULL_PTR)

    def create_collation(mut self, mut name: String, flags: c_int, compare: CollationCompareFn) -> SqliteResult:
        """Define a new collating sequence.

        Args:
            name: Name of the collating sequence.
            flags: Text encoding flags (e.g. SQLITE_UTF8).
            compare: A `CollationCompareFn` comparator.

        Returns:
            SQLITE_OK on success, or an error code on failure.
        """
        var fn_val = compare
        var ctx = Pointer(to=fn_val).unsafe_bitcast[MutExternalPointer[NoneType]]()[]
        return sqlite3_create_collation_v2(
            self.unsafe_ptr(),
            name.as_c_string_span().ptr(),
            flags,
            ctx,
            _collation_compare_callback,
            _no_op_collation_destructor,
        )

    def remove_collation(mut self, mut name: String, flags: c_int) -> SqliteResult:
        """Remove a previously registered collating sequence.

        Passing a NULL comparator to `sqlite3_create_collation_v2` removes
        the named collating sequence.

        Args:
            name: Name of the collating sequence to remove.
            flags: Text encoding flags that were used to register it.

        Returns:
            SQLITE_OK on success, or an error code on failure.
        """
        var null_compare = Pointer(to=Int(0)).unsafe_bitcast[CollationCompareCallbackFn]()[]
        return sqlite3_create_collation_v2(
            self.unsafe_ptr(),
            name.as_c_string_span().ptr(),
            flags,
            MutExternalPointer[NoneType](unsafe_from_address=1),
            null_compare,
            _no_op_collation_destructor,
        )

    def register_progress_handler(mut self, n_ops: Int, callback: ProgressHandlerFn) raises FunctionUnavailableError:
        """Register a callback invoked approximately every `n_ops` virtual
        machine instructions during query execution.

        Args:
            n_ops: Approximate number of VM instructions between invocations.
            callback: A `ProgressHandlerFn` callback. Returning `True`
                interrupts the running query.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 is missing a C function this needs.
        """
        var fn_val = callback
        var ctx = Pointer(to=fn_val).unsafe_bitcast[MutExternalPointer[NoneType]]()[]
        sqlite3_progress_handler(self.unsafe_ptr(), c_int(n_ops), _progress_handler_callback, ctx)

    def clear_progress_handler(mut self):
        """Unregister the progress handler, if any.

        Does nothing if the loaded libsqlite3 lacks `sqlite3_progress_handler`, since no
        handler can have been registered.
        """
        # Passing 0 for nOps disables the progress handler.
        try:
            sqlite3_progress_handler(
                self.unsafe_ptr(), 0, _progress_handler_callback, MutExternalPointer[NoneType](unsafe_from_address=1)
            )
        except:
            # The only possible error is `FunctionUnavailableError`. Without
            # `sqlite3_progress_handler`, registering always failed, so there is nothing to clear.
            pass

    def register_authorizer(mut self, callback: AuthorizerFn) raises FunctionUnavailableError -> SqliteResult:
        """Register an authorizer callback invoked during statement
        preparation for actions requiring authorization.

        Args:
            callback: An `AuthorizerFn` callback.

        Returns:
            SQLITE_OK on success, or an error code on failure.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 is missing a C function this needs.
        """
        var fn_val = callback
        var ctx = Pointer(to=fn_val).unsafe_bitcast[MutExternalPointer[NoneType]]()[]
        return sqlite3_set_authorizer[_authorizer_callback](self.unsafe_ptr(), ctx)

    def clear_authorizer(mut self) -> SqliteResult:
        """Unregister the authorizer callback, if any.

        Returns:
            SQLITE_OK on success, or an error code on failure. SQLITE_OK if the loaded
            libsqlite3 lacks `sqlite3_set_authorizer`, since no authorizer can have been registered.
        """
        try:
            return sqlite3_remove_authorizer(self.unsafe_ptr())
        except:
            # The only possible error is `FunctionUnavailableError`. Without
            # `sqlite3_set_authorizer`, registering always failed, so there is nothing to clear.
            return SqliteResult.OK

    def log(mut self, err_code: Int32, mut msg: String):
        """Write a message to the SQLite error log.

        Args:
            err_code: An SQLite error code to associate with the message.
            msg: The log message text.
        """
        # Log through "%s" so `%` sequences in the message are not read as format directives.
        var fmt = String("%s")
        sqlite3_log(err_code, fmt.as_c_string_span().ptr(), msg.as_c_string_span().ptr())

    def set_extension_loading(mut self, *, enable: Bool) raises FunctionUnavailableError -> SqliteResult:
        """Enable or disable the ability to load SQLite extensions.

        When extension loading is enabled, you can use `load_extension` to load
        shared libraries that implement SQLite extensions. For security reasons,
        extension loading is disabled by default.

        Args:
            enable: If True, enables extension loading. If False, disables it.

        Returns:
            SQLITE_OK on success, or an error code on failure.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 is missing a C function this needs.
        """
        return sqlite3_enable_load_extension(self.unsafe_ptr(), c_int(1) if enable else c_int(0))

    def load_extension(mut self, dylib_path: Path, entry_point: Optional[String] = None) raises SqliteCallError:
        """Load an SQLite extension library.

        Extension loading must be enabled via `set_extension_loading(enable=True)`
        before calling this function.

        Args:
            dylib_path: File path to the shared library containing the extension.
            entry_point: Name of the entry point function. If None, SQLite uses
                the default entry point.

        Raises:
            SqliteError: If the extension cannot be loaded.
            FunctionUnavailableError: If the loaded libsqlite3 is missing a C function this needs.
        """
        var path = String(dylib_path)
        var errmsg: Optional[MutExternalPointer[c_char]] = None
        var ep = entry_point.copy()
        var result = sqlite3_load_extension(
            self.unsafe_ptr(),
            path.as_c_string_span().ptr(),
            Optional(ep.value().as_c_string_span().ptr()) if ep else None,
            Pointer(to=errmsg),
        )
        if result == SqliteResult.OK:
            return

        # Extract the error message returned by SQLite, then free it.
        var message: Optional[String] = None
        if errmsg:
            var errmsg_ptr = errmsg.take()
            message = String(unsafe_from_utf8_ptr=errmsg_ptr)
            sqlite3_free(errmsg_ptr.unsafe_bitcast[NoneType]())

        raise SqliteError(result, message)

    def unsafe_serialize_no_copy(mut self, mut schema: String) -> Optional[Span[Byte, MutUntrackedOrigin]]:
        """Returns SQLite's own buffer for a database stored contiguously in memory, without copying it.

        This calls `sqlite3_serialize` with `SQLITE_SERIALIZE_NOCOPY`. It only succeeds for a
        database whose content is a single in-memory buffer, in practice one loaded with
        `deserialize()`. The buffer belongs to SQLite and must not be freed.

        Args:
            schema: Name of the database schema to serialize (e.g. "main").

        Returns:
            The database's bytes, or None if SQLite would have to make a copy (or `schema`
            does not exist). The span is invalidated by any write, `deserialize()`, or closing
            the connection.
        """
        var size: Int64 = 0
        try:
            guard case .some(buf) = sqlite3_serialize(
                self.unsafe_ptr(), schema.as_c_string_span().ptr(), Pointer(to=size), SerializationFlag.NO_COPY
            ) else:
                return None
            return Span(unsafe_ptr=buf, length=Int(size))
        except:
            # Without `sqlite3_serialize` there is no `sqlite3_deserialize` either (SQLite compiles
            # them together), so no database can be a single contiguous buffer.
            return None

    def serialize_copy(mut self, mut schema: String) raises SqliteCallError -> SqliteMallocBuffer[c_uchar]:
        """Serializes a database into an in-memory copy in the standard SQLite
        file format.

        Args:
            schema: Name of the database schema to serialize (e.g. "main").

        Returns:
            A Mojo managed wrapper around a copy of the serialized database. The returned struct
            will call `sqlite3_free` upon deinitialization.

        Raises:
            SqliteError: If serialization fails (e.g. out of memory).
            FunctionUnavailableError: If the loaded libsqlite3 is missing a C function this needs.
        """
        var size: Int64 = 0
        guard case .some(buf) = sqlite3_serialize(
            self.unsafe_ptr(), schema.as_c_string_span().ptr(), Pointer(to=size), 0
        ) else:
            raise self.decode_error(SqliteResult.NO_MEM)

        return SqliteMallocBuffer(Span(unsafe_ptr=buf, length=Int(size)))

    def deserialize(
        mut self, data: Span[Byte, _], mut schema: String, *, read_only: Bool = False
    ) raises SqliteCallError:
        """Deserializes a database from an in-memory byte buffer, replacing the
        current contents of the given schema.

        The bytes are copied into memory allocated with `sqlite3_malloc64`, which
        SQLite takes ownership of and frees when the connection closes (or the
        schema is deserialized into again). `data` itself is not retained.

        Args:
            data: The serialized database, in the standard SQLite file format.
            schema: Name of the database schema to deserialize into (e.g. "main").
            read_only: If True, the deserialized database is treated as read-only
                and cannot be resized. If False, SQLite is allowed to grow the
                buffer as the database expands.

        Raises:
            SqliteError: If the buffer cannot be allocated, or if the deserialization fails.
            FunctionUnavailableError: If the loaded libsqlite3 is missing a C function this needs.
        """
        var size = len(data)
        # `sqlite3_malloc64(0)` returns NULL, so always allocate at least one byte.
        guard case .some(raw) = sqlite3_malloc64(UInt64(max(size, 1))) else:
            raise self.decode_error(SqliteResult.NO_MEM)
        var buf = raw.unsafe_bitcast[Byte]()
        if size > 0:
            unsafe_memcpy(dest=buf, src=data.unsafe_ptr(), count=size)

        # SQLite frees `buf` on close, and also if this call fails.
        var flags = DeserializationFlag.FREE_ON_CLOSE
        if read_only:
            flags |= DeserializationFlag.READ_ONLY
        else:
            flags |= DeserializationFlag.RESIZEABLE

        var result: SqliteResult
        try:
            result = sqlite3_deserialize(
                self.unsafe_ptr(), schema.as_c_string_span().ptr(), buf, Int64(size), Int64(max(size, 1)), flags
            )
        except e:
            # `sqlite3_deserialize` is unavailable, so SQLite never took ownership of `buf`.
            sqlite3_free(raw)
            raise e^
        self.raise_if_error(result)

    def wal_checkpoint(mut self, mut schema: Optional[String]) raises SqliteCallError:
        """Checkpoints the write-ahead log using the default (passive) mode.

        Args:
            schema: Name of the database schema to checkpoint (e.g. "main").
                If None, all attached databases are checkpointed.

        Raises:
            SqliteError: If the underlying SQLite call fails.
            FunctionUnavailableError: If the loaded libsqlite3 is missing a C function this needs.
        """
        self.raise_if_error(
            sqlite3_wal_checkpoint(
                self.unsafe_ptr(), Optional(schema.value().as_c_string_span().ptr()) if schema else None
            )
        )

    def wal_checkpoint_v2(
        mut self, mode: CheckpointMode, mut schema: Optional[String]
    ) raises SqliteCallError -> Tuple[Int, Int]:
        """Checkpoints the write-ahead log with additional control over the
        checkpoint operation.

        Args:
            mode: The checkpoint mode (passive, full, restart, or truncate).
            schema: Name of the database schema to checkpoint (e.g. "main").
                If None, all attached databases are checkpointed.

        Returns:
            A tuple `(log_frames, checkpointed_frames)` containing the total
            number of frames in the WAL log, and the number of frames that
            were checkpointed.

        Raises:
            Error: If the underlying SQLite call fails.
            FunctionUnavailableError: If the loaded libsqlite3 is missing a C function this needs.
        """
        var log_frames: c_int = 0
        var checkpointed_frames: c_int = 0
        self.raise_if_error(
            sqlite3_wal_checkpoint_v2(
                self.unsafe_ptr(),
                Optional(schema.value().as_c_string_span().ptr()) if schema else None,
                c_int(mode.code()),
                Pointer(to=log_frames),
                Pointer(to=checkpointed_frames),
            )
        )
        return (Int(log_frames), Int(checkpointed_frames))

    def backup_init(
        mut self,
        mut dest: InnerConnection,
        mut dest_schema: String,
        mut source_schema: String,
    ) raises SqliteError -> MutExternalPointer[sqlite3_backup]:
        """Initializes a backup operation copying this connection's database
        into `dest`.

        Args:
            dest: The destination connection.
            dest_schema: Name of the destination database schema (e.g. "main").
            source_schema: Name of the source database schema (e.g. "main").

        Returns:
            A handle to the backup operation.

        Raises:
            SqliteError: If the backup could not be initialized.
        """
        guard case .some(backup) = sqlite3_backup_init(
            dest.db, dest_schema.as_c_string_span().ptr(), self.unsafe_ptr(), source_schema.as_c_string_span().ptr()
        ) else:
            raise self.decode_error(self.errcode_result())
        return backup

    def errcode_result(self) -> SqliteResult:
        """Returns the most recent result code produced by this connection.

        Returns:
            The most recent SQLite result code.
        """
        return sqlite3_errcode(self.unsafe_ptr())

    def backup_step(mut self, p: MutExternalPointer[sqlite3_backup], n_pages: Int) -> SqliteResult:
        """Copies up to `n_pages` pages from the source database to the
        destination database of a backup operation.

        Args:
            p: The backup handle.
            n_pages: Number of pages to copy, or -1 to copy all remaining pages.

        Returns:
            SQLITE_DONE if the backup is complete, SQLITE_OK if more pages
            remain, or another SQLite result code on error.
        """
        return sqlite3_backup_step(p, c_int(n_pages))

    def backup_finish(mut self, p: MutExternalPointer[sqlite3_backup]) -> SqliteResult:
        """Finishes a backup operation and releases the backup handle.

        Args:
            p: The backup handle.

        Returns:
            The SQLite result code from finishing the backup.
        """
        return sqlite3_backup_finish(p)

    def backup_remaining(self, p: MutExternalPointer[sqlite3_backup]) -> c_int:
        """Returns the number of pages still to be backed up.

        Args:
            p: The backup handle.

        Returns:
            The number of pages remaining to be copied.
        """
        return sqlite3_backup_remaining(p)

    def backup_page_count(self, p: MutExternalPointer[sqlite3_backup]) -> c_int:
        """Returns the total number of pages in the source database.

        Args:
            p: The backup handle.

        Returns:
            The total number of pages in the source database.
        """
        return sqlite3_backup_pagecount(p)

    def wait_for_unlock_notify(mut self) -> SqliteResult:
        """Block until an unlock-notify callback fires, then return SQLITE_OK.

        This function registers for an unlock-notify callback via
        `sqlite3_unlock_notify()`, then spins (with short sleeps) until the
        callback sets the fired flag to True.

        If `sqlite3_unlock_notify()` returns an error (e.g. SQLITE_LOCKED
        indicating potential deadlock), that error code is returned immediately
        and the caller should roll back the current transaction.

        Returns:
            SQLITE_OK after the notification fires, or an error code if
            registering the notification fails. Returns SQLITE_LOCKED_SHAREDCACHE
            if the loaded libsqlite3 does not provide `sqlite3_unlock_notify`.
        """
        # Set from `_unlock_notify_cb`, possibly on another thread, while this one polls it.
        var fired = Atomic[UInt8](0)
        var notify_arg = Pointer(to=fired).unsafe_bitcast[NoneType]()

        var rc: SqliteResult
        try:
            rc = sqlite3_unlock_notify(
                self.unsafe_ptr(),
                _unlock_notify_cb,
                notify_arg,
            )
        except:
            # Without `sqlite3_unlock_notify` there is no way to wait, so report the lock as-is.
            return SqliteResult.LOCKED_SHAREDCACHE
        debug_assert(
            rc == SqliteResult.LOCKED or rc == SqliteResult.LOCKED_SHAREDCACHE or rc == SqliteResult.OK,
            "unexpected result from sqlite3_unlock_notify",
        )
        if rc == SqliteResult.OK:
            var waiter = SpinWaiter()
            while fired.load() == 0:
                waiter.wait()

        return rc

    def is_locked(self, rc: SqliteResult) -> Bool:
        """Check whether a result code indicates shared-cache lock contention.

        Args:
            rc: The result code returned by a recent SQLite API call.

        Returns:
            True if the error is SQLITE_LOCKED due to shared-cache contention.
        """
        if rc == SQLITE_LOCKED_SHAREDCACHE:
            return True
        return (
            rc.value & 0xFF == SQLITE_LOCKED
            and sqlite3_extended_errcode(self.unsafe_ptr()) == SqliteResult.LOCKED_SHAREDCACHE
        )
