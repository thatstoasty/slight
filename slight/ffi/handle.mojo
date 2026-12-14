"""Raw `extern "C"` FFI declarations matching `sqlite3.h`, loaded via `DLHandle`."""
from std import os
from std.memory import MutOpaquePointer, ImmOpaquePointer
from slight.ffi.types import (
    ImmExternalPointer,
    MutExternalPointer,
    AggFinalCallback,
    AggStepCallback,
    AuthCallbackFn,
    ResultDestructorFn,
    ScalarFnCallback,
    WindowInverseCallback,
    WindowValueCallback,
    ExtensionEntrypointCallbackFn,
    TraceCallbackFn,
    LogCallbackFn,
    SQLITE_CONFIG_LOG,
    TraceV2CallbackFn,
    ProfileCallbackFn,
    QueryProgressCallbackFn,
    CollationCompareCallbackFn,
    CollationNeededCallbackFn,
    UpdateHookCallbackFn,
    PreupdateHookCallbackFn,
    CommitHookCallbackFn,
    RollbackHookCallbackFn,
    CancelExtensionCallbackFn,
    UnlockNotifyCallbackFn,
    WALHookCallbackFn,
    BusyHandlerCallbackFn,
    MemoryAlarmCallbackFn,
    sqlite3_backup,
    sqlite3_blob,
    sqlite3_changegroup,
    sqlite3_changeset_iter,
    sqlite3_session,
    SessionTableFilterCallbackFn,
    ChangeSetConflictCallbackFn,
    sqlite3_connection,
    sqlite3_context,
    sqlite3_file,
    sqlite3_index_info,
    sqlite3_module,
    sqlite3_snapshot,
    sqlite3_stmt,
    sqlite3_value,
)
from std.ffi import RTLD, CompilationTarget, OwnedDLHandle, _DLCallable, c_char, c_int, c_uchar, c_uint
from std.sys.defines import get_defined_string


def _find_sqlite3_library() raises -> String:
    """Locate ``libsqlite3`` at runtime.

    Used when the path was not fixed at compile time with ``-D SQLITE_LIB_PATH=...``.
    Checks, in order:

    1. The ``SQLITE_LIB_PATH`` environment variable.
    2. ``$CONDA_PREFIX/lib/libsqlite3.{dylib,so}``. ``pixi run`` sets ``CONDA_PREFIX``
       to the project environment (``.pixi/envs/default``), so this finds the
       bundled library when running through pixi.

    Returns:
        Library path string for ``OwnedDLHandle``.

    Raises:
        Error: If neither ``SQLITE_LIB_PATH`` nor ``CONDA_PREFIX`` is set.
    """
    var path = os.getenv("SQLITE_LIB_PATH")
    if path != "":
        return path

    var prefix = os.getenv("CONDA_PREFIX", "")
    if prefix != "":
        comptime if CompilationTarget.is_macos():
            return String(t"{prefix}/lib/libsqlite3.dylib")
        else:
            return String(t"{prefix}/lib/libsqlite3.so")
    else:
        raise Error(
            "The path to the SQLite library is not set. Set the path as either a compilation variable with `-D"
            " SQLITE_LIB_PATH=/path/to/libsqlite3.dylib` or `-D SQLITE_LIB_PATH=/path/to/libsqlite3.so`."
            " Or set the `SQLITE_LIB_PATH` environment variable to the path to the sqlite3 library like"
            " `SQLITE_LIB_PATH=/path/to/libsqlite3.dylib` or `SQLITE_LIB_PATH=/path/to/libsqlite3.so`."
            " Or run through `pixi run` (or activate a conda environment with sqlite installed) so that"
            " `$CONDA_PREFIX/lib` contains it."
        )


def _resolve[
    T: RegisterPassable
](ref lib: OwnedDLHandle, name: StaticString) raises -> _DLCallable[T, ImmUntrackedOrigin]:
    """Looks up a C function in the SQLite library.

    The returned callable is tied to `lib` by origin. `_sqlite3` stores both the
    handle and every callable in the process-global binding, which is only freed
    at exit, so the callables can never outlive the handle; the origin is
    widened to untracked so they can be stored as fields.

    Parameters:
        T: The function's C return type.

    Args:
        lib: The loaded SQLite library.
        name: The C symbol name.

    Returns:
        A callable for the function.

    Raises:
        Error: If the symbol is not exported by the library.
    """
    return rebind[_DLCallable[T, ImmUntrackedOrigin]](lib.get_function[T](String(name)))


def _try_resolve[
    T: RegisterPassable
](ref lib: OwnedDLHandle, name: StaticString) -> Optional[_DLCallable[T, ImmUntrackedOrigin]]:
    """Looks up an optional C function in the SQLite library.

    Like `_resolve`, but returns `None` instead of raising when the library does not
    export the symbol. The lookup is a single `dlsym` call.

    Parameters:
        T: The function's C return type.

    Args:
        lib: The loaded SQLite library.
        name: The C symbol name.

    Returns:
        A callable for the function, or `None` if the library does not export it.
    """
    try:
        return _resolve[T](lib, name)
    except:
        return None


struct sqlite3_handle(Movable):
    """SQLite3 C API binding struct.

    This struct provides a high-level interface to the SQLite3 C library
    by dynamically loading the shared library and exposing the C functions
    as Mojo methods. It handles the FFI (Foreign Function Interface) calls
    to the underlying SQLite3 C implementation.
    """

    var lib: OwnedDLHandle
    """Handle to the dynamically loaded SQLite3 library."""

    # Function pointers, resolved once in `__init__`. Looking a symbol up with `dlsym` costs about
    # 200ns, far more than most of the calls themselves, so it must not happen per call.
    # Optional functions (see `__init__`) are `None` when the loaded library does not export them.
    var _sqlite3_libversion: _DLCallable[Pointer[c_char, ImmUntrackedOrigin], ImmUntrackedOrigin]
    """Cached `sqlite3_libversion`."""
    var _sqlite3_sourceid: _DLCallable[ImmExternalPointer[c_char], ImmUntrackedOrigin]
    """Cached `sqlite3_sourceid`."""
    var _sqlite3_libversion_number: _DLCallable[c_int, ImmUntrackedOrigin]
    """Cached `sqlite3_libversion_number`."""
    var _sqlite3_threadsafe: _DLCallable[c_int, ImmUntrackedOrigin]
    """Cached `sqlite3_threadsafe`."""
    var _sqlite3_close: _DLCallable[c_int, ImmUntrackedOrigin]
    """Cached `sqlite3_close`."""
    var _sqlite3_config: _DLCallable[c_int, ImmUntrackedOrigin]
    """Cached `sqlite3_config`."""
    var _sqlite3_db_config: _DLCallable[c_int, ImmUntrackedOrigin]
    """Cached `sqlite3_db_config`."""
    var _sqlite3_extended_result_codes: _DLCallable[c_int, ImmUntrackedOrigin]
    """Cached `sqlite3_extended_result_codes`."""
    var _sqlite3_last_insert_rowid: _DLCallable[Int64, ImmUntrackedOrigin]
    """Cached `sqlite3_last_insert_rowid`."""
    var _sqlite3_changes: _DLCallable[c_int, ImmUntrackedOrigin]
    """Cached `sqlite3_changes`."""
    var _sqlite3_changes64: _DLCallable[Int64, ImmUntrackedOrigin]
    """Cached `sqlite3_changes64`."""
    var _sqlite3_total_changes: _DLCallable[c_int, ImmUntrackedOrigin]
    """Cached `sqlite3_total_changes`."""
    var _sqlite3_total_changes64: _DLCallable[Int64, ImmUntrackedOrigin]
    """Cached `sqlite3_total_changes64`."""
    var _sqlite3_interrupt: _DLCallable[NoneType, ImmUntrackedOrigin]
    """Cached `sqlite3_interrupt`."""
    var _sqlite3_is_interrupted: Optional[_DLCallable[c_int, ImmUntrackedOrigin]]
    """Cached `sqlite3_is_interrupted`."""
    var _sqlite3_busy_handler: _DLCallable[c_int, ImmUntrackedOrigin]
    """Cached `sqlite3_busy_handler`."""
    var _sqlite3_busy_timeout: _DLCallable[c_int, ImmUntrackedOrigin]
    """Cached `sqlite3_busy_timeout`."""
    var _sqlite3_malloc64: _DLCallable[Optional[MutExternalPointer[NoneType]], ImmUntrackedOrigin]
    """Cached `sqlite3_malloc64`."""
    var _sqlite3_free: _DLCallable[NoneType, ImmUntrackedOrigin]
    """Cached `sqlite3_free`."""
    var _sqlite3_msize: _DLCallable[UInt64, ImmUntrackedOrigin]
    """Cached `sqlite3_msize`."""
    var _sqlite3_set_authorizer: Optional[_DLCallable[c_int, ImmUntrackedOrigin]]
    """Cached `sqlite3_set_authorizer`."""
    var _sqlite3_trace: Optional[_DLCallable[Optional[MutExternalPointer[NoneType]], ImmUntrackedOrigin]]
    """Cached `sqlite3_trace`."""
    var _sqlite3_profile: Optional[_DLCallable[Optional[MutExternalPointer[NoneType]], ImmUntrackedOrigin]]
    """Cached `sqlite3_profile`."""
    var _sqlite3_trace_v2: _DLCallable[c_int, ImmUntrackedOrigin]
    """Cached `sqlite3_trace_v2`."""
    var _sqlite3_progress_handler: Optional[_DLCallable[NoneType, ImmUntrackedOrigin]]
    """Cached `sqlite3_progress_handler`."""
    var _sqlite3_open_v2: _DLCallable[c_int, ImmUntrackedOrigin]
    """Cached `sqlite3_open_v2`."""
    var _sqlite3_errcode: _DLCallable[c_int, ImmUntrackedOrigin]
    """Cached `sqlite3_errcode`."""
    var _sqlite3_extended_errcode: _DLCallable[c_int, ImmUntrackedOrigin]
    """Cached `sqlite3_extended_errcode`."""
    var _sqlite3_errmsg: _DLCallable[Optional[ImmExternalPointer[c_char]], ImmUntrackedOrigin]
    """Cached `sqlite3_errmsg`."""
    var _sqlite3_errstr: _DLCallable[Optional[ImmExternalPointer[c_char]], ImmUntrackedOrigin]
    """Cached `sqlite3_errstr`."""
    var _sqlite3_error_offset: Optional[_DLCallable[c_int, ImmUntrackedOrigin]]
    """Cached `sqlite3_error_offset`."""
    var _sqlite3_limit: _DLCallable[c_int, ImmUntrackedOrigin]
    """Cached `sqlite3_limit`."""
    var _sqlite3_prepare_v2: _DLCallable[c_int, ImmUntrackedOrigin]
    """Cached `sqlite3_prepare_v2`."""
    var _sqlite3_prepare_v3: _DLCallable[c_int, ImmUntrackedOrigin]
    """Cached `sqlite3_prepare_v3`."""
    var _sqlite3_sql: _DLCallable[Optional[ImmExternalPointer[c_char]], ImmUntrackedOrigin]
    """Cached `sqlite3_sql`."""
    var _sqlite3_expanded_sql: _DLCallable[Optional[MutExternalPointer[c_char]], ImmUntrackedOrigin]
    """Cached `sqlite3_expanded_sql`."""
    var _sqlite3_stmt_readonly: _DLCallable[c_int, ImmUntrackedOrigin]
    """Cached `sqlite3_stmt_readonly`."""
    var _sqlite3_stmt_isexplain: Optional[_DLCallable[c_int, ImmUntrackedOrigin]]
    """Cached `sqlite3_stmt_isexplain`."""
    var _sqlite3_stmt_busy: _DLCallable[c_int, ImmUntrackedOrigin]
    """Cached `sqlite3_stmt_busy`."""
    var _sqlite3_bind_blob64: _DLCallable[c_int, ImmUntrackedOrigin]
    """Cached `sqlite3_bind_blob64`."""
    var _sqlite3_bind_double: _DLCallable[c_int, ImmUntrackedOrigin]
    """Cached `sqlite3_bind_double`."""
    var _sqlite3_bind_int64: _DLCallable[c_int, ImmUntrackedOrigin]
    """Cached `sqlite3_bind_int64`."""
    var _sqlite3_bind_null: _DLCallable[c_int, ImmUntrackedOrigin]
    """Cached `sqlite3_bind_null`."""
    var _sqlite3_bind_text64: _DLCallable[c_int, ImmUntrackedOrigin]
    """Cached `sqlite3_bind_text64`."""
    var _sqlite3_bind_pointer: Optional[_DLCallable[c_int, ImmUntrackedOrigin]]
    """Cached `sqlite3_bind_pointer`."""
    var _sqlite3_bind_zeroblob: _DLCallable[c_int, ImmUntrackedOrigin]
    """Cached `sqlite3_bind_zeroblob`."""
    var _sqlite3_bind_parameter_count: _DLCallable[c_int, ImmUntrackedOrigin]
    """Cached `sqlite3_bind_parameter_count`."""
    var _sqlite3_bind_parameter_name: _DLCallable[Optional[ImmExternalPointer[c_char]], ImmUntrackedOrigin]
    """Cached `sqlite3_bind_parameter_name`."""
    var _sqlite3_bind_parameter_index: _DLCallable[c_int, ImmUntrackedOrigin]
    """Cached `sqlite3_bind_parameter_index`."""
    var _sqlite3_clear_bindings: _DLCallable[c_int, ImmUntrackedOrigin]
    """Cached `sqlite3_clear_bindings`."""
    var _sqlite3_column_count: _DLCallable[c_int, ImmUntrackedOrigin]
    """Cached `sqlite3_column_count`."""
    var _sqlite3_column_name: _DLCallable[Optional[ImmExternalPointer[c_char]], ImmUntrackedOrigin]
    """Cached `sqlite3_column_name`."""
    var _sqlite3_column_database_name: Optional[_DLCallable[Optional[ImmExternalPointer[c_char]], ImmUntrackedOrigin]]
    """Cached `sqlite3_column_database_name`."""
    var _sqlite3_column_table_name: Optional[_DLCallable[Optional[ImmExternalPointer[c_char]], ImmUntrackedOrigin]]
    """Cached `sqlite3_column_table_name`."""
    var _sqlite3_column_origin_name: Optional[_DLCallable[Optional[ImmExternalPointer[c_char]], ImmUntrackedOrigin]]
    """Cached `sqlite3_column_origin_name`."""
    var _sqlite3_column_decltype: Optional[_DLCallable[Optional[ImmExternalPointer[c_char]], ImmUntrackedOrigin]]
    """Cached `sqlite3_column_decltype`."""
    var _sqlite3_step: _DLCallable[c_int, ImmUntrackedOrigin]
    """Cached `sqlite3_step`."""
    var _sqlite3_column_blob: _DLCallable[Optional[ImmExternalPointer[NoneType]], ImmUntrackedOrigin]
    """Cached `sqlite3_column_blob`."""
    var _sqlite3_column_double: _DLCallable[Float64, ImmUntrackedOrigin]
    """Cached `sqlite3_column_double`."""
    var _sqlite3_column_int64: _DLCallable[Int64, ImmUntrackedOrigin]
    """Cached `sqlite3_column_int64`."""
    var _sqlite3_column_text: _DLCallable[Optional[ImmExternalPointer[c_uchar]], ImmUntrackedOrigin]
    """Cached `sqlite3_column_text`."""
    var _sqlite3_column_value: _DLCallable[Optional[MutExternalPointer[sqlite3_value]], ImmUntrackedOrigin]
    """Cached `sqlite3_column_value`."""
    var _sqlite3_column_bytes: _DLCallable[c_int, ImmUntrackedOrigin]
    """Cached `sqlite3_column_bytes`."""
    var _sqlite3_column_type: _DLCallable[c_int, ImmUntrackedOrigin]
    """Cached `sqlite3_column_type`."""
    var _sqlite3_finalize: _DLCallable[c_int, ImmUntrackedOrigin]
    """Cached `sqlite3_finalize`."""
    var _sqlite3_reset: _DLCallable[c_int, ImmUntrackedOrigin]
    """Cached `sqlite3_reset`."""
    var _sqlite3_create_function_v2: _DLCallable[c_int, ImmUntrackedOrigin]
    """Cached `sqlite3_create_function_v2`."""
    var _sqlite3_create_window_function: Optional[_DLCallable[c_int, ImmUntrackedOrigin]]
    """Cached `sqlite3_create_window_function`."""
    var _sqlite3_aggregate_count: Optional[_DLCallable[c_int, ImmUntrackedOrigin]]
    """Cached `sqlite3_aggregate_count`."""
    var _sqlite3_expired: Optional[_DLCallable[c_int, ImmUntrackedOrigin]]
    """Cached `sqlite3_expired`."""
    var _sqlite3_transfer_bindings: Optional[_DLCallable[c_int, ImmUntrackedOrigin]]
    """Cached `sqlite3_transfer_bindings`."""
    var _sqlite3_global_recover: Optional[_DLCallable[c_int, ImmUntrackedOrigin]]
    """Cached `sqlite3_global_recover`."""
    var _sqlite3_thread_cleanup: Optional[_DLCallable[NoneType, ImmUntrackedOrigin]]
    """Cached `sqlite3_thread_cleanup`."""
    var _sqlite3_memory_alarm: Optional[_DLCallable[c_int, ImmUntrackedOrigin]]
    """Cached `sqlite3_memory_alarm`."""
    var _sqlite3_value_blob: _DLCallable[Optional[ImmExternalPointer[NoneType]], ImmUntrackedOrigin]
    """Cached `sqlite3_value_blob`."""
    var _sqlite3_value_double: _DLCallable[Float64, ImmUntrackedOrigin]
    """Cached `sqlite3_value_double`."""
    var _sqlite3_value_int64: _DLCallable[Int64, ImmUntrackedOrigin]
    """Cached `sqlite3_value_int64`."""
    var _sqlite3_value_pointer: Optional[_DLCallable[Optional[MutExternalPointer[NoneType]], ImmUntrackedOrigin]]
    """Cached `sqlite3_value_pointer`."""
    var _sqlite3_value_text: _DLCallable[Optional[ImmExternalPointer[c_uchar]], ImmUntrackedOrigin]
    """Cached `sqlite3_value_text`."""
    var _sqlite3_value_bytes: _DLCallable[c_int, ImmUntrackedOrigin]
    """Cached `sqlite3_value_bytes`."""
    var _sqlite3_value_type: _DLCallable[c_int, ImmUntrackedOrigin]
    """Cached `sqlite3_value_type`."""
    var _sqlite3_value_nochange: Optional[_DLCallable[c_int, ImmUntrackedOrigin]]
    """Cached `sqlite3_value_nochange`."""
    var _sqlite3_value_subtype: Optional[_DLCallable[c_uint, ImmUntrackedOrigin]]
    """Cached `sqlite3_value_subtype`."""
    var _sqlite3_aggregate_context: _DLCallable[Optional[MutExternalPointer[NoneType]], ImmUntrackedOrigin]
    """Cached `sqlite3_aggregate_context`."""
    var _sqlite3_user_data: _DLCallable[Optional[MutExternalPointer[NoneType]], ImmUntrackedOrigin]
    """Cached `sqlite3_user_data`."""
    var _sqlite3_context_db_handle: _DLCallable[Optional[MutExternalPointer[sqlite3_connection]], ImmUntrackedOrigin]
    """Cached `sqlite3_context_db_handle`."""
    var _sqlite3_get_auxdata: _DLCallable[Optional[MutExternalPointer[NoneType]], ImmUntrackedOrigin]
    """Cached `sqlite3_get_auxdata`."""
    var _sqlite3_set_auxdata: _DLCallable[NoneType, ImmUntrackedOrigin]
    """Cached `sqlite3_set_auxdata`."""
    var _sqlite3_result_blob64: _DLCallable[NoneType, ImmUntrackedOrigin]
    """Cached `sqlite3_result_blob64`."""
    var _sqlite3_result_double: _DLCallable[NoneType, ImmUntrackedOrigin]
    """Cached `sqlite3_result_double`."""
    var _sqlite3_result_error: _DLCallable[NoneType, ImmUntrackedOrigin]
    """Cached `sqlite3_result_error`."""
    var _sqlite3_result_error_toobig: _DLCallable[NoneType, ImmUntrackedOrigin]
    """Cached `sqlite3_result_error_toobig`."""
    var _sqlite3_result_error_nomem: _DLCallable[NoneType, ImmUntrackedOrigin]
    """Cached `sqlite3_result_error_nomem`."""
    var _sqlite3_result_error_code: _DLCallable[NoneType, ImmUntrackedOrigin]
    """Cached `sqlite3_result_error_code`."""
    var _sqlite3_result_int64: _DLCallable[NoneType, ImmUntrackedOrigin]
    """Cached `sqlite3_result_int64`."""
    var _sqlite3_result_null: _DLCallable[NoneType, ImmUntrackedOrigin]
    """Cached `sqlite3_result_null`."""
    var _sqlite3_result_text64: _DLCallable[NoneType, ImmUntrackedOrigin]
    """Cached `sqlite3_result_text64`."""
    var _sqlite3_result_value: _DLCallable[NoneType, ImmUntrackedOrigin]
    """Cached `sqlite3_result_value`."""
    var _sqlite3_result_pointer: Optional[_DLCallable[NoneType, ImmUntrackedOrigin]]
    """Cached `sqlite3_result_pointer`."""
    var _sqlite3_result_zeroblob: _DLCallable[NoneType, ImmUntrackedOrigin]
    """Cached `sqlite3_result_zeroblob`."""
    var _sqlite3_result_subtype: Optional[_DLCallable[NoneType, ImmUntrackedOrigin]]
    """Cached `sqlite3_result_subtype`."""
    var _sqlite3_create_collation_v2: _DLCallable[c_int, ImmUntrackedOrigin]
    """Cached `sqlite3_create_collation_v2`."""
    var _sqlite3_collation_needed: _DLCallable[c_int, ImmUntrackedOrigin]
    """Cached `sqlite3_collation_needed`."""
    var _sqlite3_soft_heap_limit: Optional[_DLCallable[c_int, ImmUntrackedOrigin]]
    """Cached `sqlite3_soft_heap_limit`."""
    var _sqlite3_soft_heap_limit64: _DLCallable[Int64, ImmUntrackedOrigin]
    """Cached `sqlite3_soft_heap_limit64`."""
    var _sqlite3_stmt_status: _DLCallable[c_int, ImmUntrackedOrigin]
    """Cached `sqlite3_stmt_status`."""
    var _sqlite3_table_column_metadata: Optional[_DLCallable[c_int, ImmUntrackedOrigin]]
    """Cached `sqlite3_table_column_metadata`."""
    var _sqlite3_load_extension: Optional[_DLCallable[c_int, ImmUntrackedOrigin]]
    """Cached `sqlite3_load_extension`."""
    var _sqlite3_enable_load_extension: Optional[_DLCallable[c_int, ImmUntrackedOrigin]]
    """Cached `sqlite3_enable_load_extension`."""
    var _sqlite3_get_autocommit: _DLCallable[c_int, ImmUntrackedOrigin]
    """Cached `sqlite3_get_autocommit`."""
    var _sqlite3_db_handle: _DLCallable[Optional[MutExternalPointer[sqlite3_connection]], ImmUntrackedOrigin]
    """Cached `sqlite3_db_handle`."""
    var _sqlite3_db_name: _DLCallable[Optional[ImmExternalPointer[c_char]], ImmUntrackedOrigin]
    """Cached `sqlite3_db_name`."""
    var _sqlite3_db_filename: _DLCallable[Optional[ImmExternalPointer[c_char]], ImmUntrackedOrigin]
    """Cached `sqlite3_db_filename`."""
    var _sqlite3_db_readonly: _DLCallable[c_int, ImmUntrackedOrigin]
    """Cached `sqlite3_db_readonly`."""
    var _sqlite3_txn_state: Optional[_DLCallable[c_int, ImmUntrackedOrigin]]
    """Cached `sqlite3_txn_state`."""
    var _sqlite3_next_stmt: _DLCallable[Optional[MutExternalPointer[sqlite3_stmt]], ImmUntrackedOrigin]
    """Cached `sqlite3_next_stmt`."""
    var _sqlite3_update_hook: _DLCallable[NoneType, ImmUntrackedOrigin]
    """Cached `sqlite3_update_hook`."""
    var _sqlite3_commit_hook: _DLCallable[Optional[MutExternalPointer[NoneType]], ImmUntrackedOrigin]
    """Cached `sqlite3_commit_hook`."""
    var _sqlite3_rollback_hook: _DLCallable[Optional[MutExternalPointer[NoneType]], ImmUntrackedOrigin]
    """Cached `sqlite3_rollback_hook`."""
    var _sqlite3_auto_extension: _DLCallable[c_int, ImmUntrackedOrigin]
    """Cached `sqlite3_auto_extension`."""
    var _sqlite3_db_release_memory: _DLCallable[c_int, ImmUntrackedOrigin]
    """Cached `sqlite3_db_release_memory`."""
    var _sqlite3_cancel_auto_extension: _DLCallable[c_int, ImmUntrackedOrigin]
    """Cached `sqlite3_cancel_auto_extension`."""
    var _sqlite3_reset_auto_extension: _DLCallable[c_int, ImmUntrackedOrigin]
    """Cached `sqlite3_reset_auto_extension`."""
    var _sqlite3_create_module_v2: Optional[_DLCallable[c_int, ImmUntrackedOrigin]]
    """Cached `sqlite3_create_module_v2`."""
    var _sqlite3_blob_open: Optional[_DLCallable[c_int, ImmUntrackedOrigin]]
    """Cached `sqlite3_blob_open`."""
    var _sqlite3_blob_reopen: Optional[_DLCallable[c_int, ImmUntrackedOrigin]]
    """Cached `sqlite3_blob_reopen`."""
    var _sqlite3_blob_close: Optional[_DLCallable[c_int, ImmUntrackedOrigin]]
    """Cached `sqlite3_blob_close`."""
    var _sqlite3_blob_bytes: Optional[_DLCallable[c_int, ImmUntrackedOrigin]]
    """Cached `sqlite3_blob_bytes`."""
    var _sqlite3_blob_read: Optional[_DLCallable[c_int, ImmUntrackedOrigin]]
    """Cached `sqlite3_blob_read`."""
    var _sqlite3_blob_write: Optional[_DLCallable[c_int, ImmUntrackedOrigin]]
    """Cached `sqlite3_blob_write`."""
    var _sqlite3_file_control: _DLCallable[c_int, ImmUntrackedOrigin]
    """Cached `sqlite3_file_control`."""
    var _sqlite3_backup_init: _DLCallable[Optional[MutExternalPointer[sqlite3_backup]], ImmUntrackedOrigin]
    """Cached `sqlite3_backup_init`."""
    var _sqlite3_backup_step: _DLCallable[c_int, ImmUntrackedOrigin]
    """Cached `sqlite3_backup_step`."""
    var _sqlite3_backup_finish: _DLCallable[c_int, ImmUntrackedOrigin]
    """Cached `sqlite3_backup_finish`."""
    var _sqlite3_backup_remaining: _DLCallable[c_int, ImmUntrackedOrigin]
    """Cached `sqlite3_backup_remaining`."""
    var _sqlite3_backup_pagecount: _DLCallable[c_int, ImmUntrackedOrigin]
    """Cached `sqlite3_backup_pagecount`."""
    var _sqlite3_unlock_notify: Optional[_DLCallable[c_int, ImmUntrackedOrigin]]
    """Cached `sqlite3_unlock_notify`."""
    var _sqlite3_log: _DLCallable[NoneType, ImmUntrackedOrigin]
    """Cached `sqlite3_log`."""
    var _sqlite3_wal_hook: Optional[_DLCallable[Optional[MutExternalPointer[NoneType]], ImmUntrackedOrigin]]
    """Cached `sqlite3_wal_hook`."""
    var _sqlite3_preupdate_hook: Optional[_DLCallable[Optional[MutExternalPointer[NoneType]], ImmUntrackedOrigin]]
    """Cached `sqlite3_preupdate_hook`."""
    var _sqlite3_preupdate_old: Optional[_DLCallable[c_int, ImmUntrackedOrigin]]
    """Cached `sqlite3_preupdate_old`."""
    var _sqlite3_preupdate_new: Optional[_DLCallable[c_int, ImmUntrackedOrigin]]
    """Cached `sqlite3_preupdate_new`."""
    var _sqlite3_preupdate_count: Optional[_DLCallable[c_int, ImmUntrackedOrigin]]
    """Cached `sqlite3_preupdate_count`."""
    var _sqlite3_preupdate_depth: Optional[_DLCallable[c_int, ImmUntrackedOrigin]]
    """Cached `sqlite3_preupdate_depth`."""
    var _sqlite3_preupdate_blobwrite: Optional[_DLCallable[c_int, ImmUntrackedOrigin]]
    """Cached `sqlite3_preupdate_blobwrite`."""
    var _sqlite3session_create: Optional[_DLCallable[c_int, ImmUntrackedOrigin]]
    """Cached `sqlite3session_create`."""
    var _sqlite3session_delete: Optional[_DLCallable[NoneType, ImmUntrackedOrigin]]
    """Cached `sqlite3session_delete`."""
    var _sqlite3session_attach: Optional[_DLCallable[c_int, ImmUntrackedOrigin]]
    """Cached `sqlite3session_attach`."""
    var _sqlite3session_enable: Optional[_DLCallable[c_int, ImmUntrackedOrigin]]
    """Cached `sqlite3session_enable`."""
    var _sqlite3session_indirect: Optional[_DLCallable[c_int, ImmUntrackedOrigin]]
    """Cached `sqlite3session_indirect`."""
    var _sqlite3session_isempty: Optional[_DLCallable[c_int, ImmUntrackedOrigin]]
    """Cached `sqlite3session_isempty`."""
    var _sqlite3session_changeset: Optional[_DLCallable[c_int, ImmUntrackedOrigin]]
    """Cached `sqlite3session_changeset`."""
    var _sqlite3session_patchset: Optional[_DLCallable[c_int, ImmUntrackedOrigin]]
    """Cached `sqlite3session_patchset`."""
    var _sqlite3session_diff: Optional[_DLCallable[c_int, ImmUntrackedOrigin]]
    """Cached `sqlite3session_diff`."""
    var _sqlite3session_table_filter: Optional[_DLCallable[NoneType, ImmUntrackedOrigin]]
    """Cached `sqlite3session_table_filter`."""
    var _sqlite3session_object_config: Optional[_DLCallable[c_int, ImmUntrackedOrigin]]
    """Cached `sqlite3session_object_config`."""
    var _sqlite3session_changeset_size: Optional[_DLCallable[Int64, ImmUntrackedOrigin]]
    """Cached `sqlite3session_changeset_size`."""
    var _sqlite3session_memory_used: Optional[_DLCallable[Int64, ImmUntrackedOrigin]]
    """Cached `sqlite3session_memory_used`."""
    var _sqlite3changeset_start_v2: Optional[_DLCallable[c_int, ImmUntrackedOrigin]]
    """Cached `sqlite3changeset_start_v2`."""
    var _sqlite3changeset_next: Optional[_DLCallable[c_int, ImmUntrackedOrigin]]
    """Cached `sqlite3changeset_next`."""
    var _sqlite3changeset_op: Optional[_DLCallable[c_int, ImmUntrackedOrigin]]
    """Cached `sqlite3changeset_op`."""
    var _sqlite3changeset_pk: Optional[_DLCallable[c_int, ImmUntrackedOrigin]]
    """Cached `sqlite3changeset_pk`."""
    var _sqlite3changeset_old: Optional[_DLCallable[c_int, ImmUntrackedOrigin]]
    """Cached `sqlite3changeset_old`."""
    var _sqlite3changeset_new: Optional[_DLCallable[c_int, ImmUntrackedOrigin]]
    """Cached `sqlite3changeset_new`."""
    var _sqlite3changeset_conflict: Optional[_DLCallable[c_int, ImmUntrackedOrigin]]
    """Cached `sqlite3changeset_conflict`."""
    var _sqlite3changeset_fk_conflicts: Optional[_DLCallable[c_int, ImmUntrackedOrigin]]
    """Cached `sqlite3changeset_fk_conflicts`."""
    var _sqlite3changeset_finalize: Optional[_DLCallable[c_int, ImmUntrackedOrigin]]
    """Cached `sqlite3changeset_finalize`."""
    var _sqlite3changeset_invert: Optional[_DLCallable[c_int, ImmUntrackedOrigin]]
    """Cached `sqlite3changeset_invert`."""
    var _sqlite3changeset_concat: Optional[_DLCallable[c_int, ImmUntrackedOrigin]]
    """Cached `sqlite3changeset_concat`."""
    var _sqlite3changegroup_new: Optional[_DLCallable[c_int, ImmUntrackedOrigin]]
    """Cached `sqlite3changegroup_new`."""
    var _sqlite3changegroup_add: Optional[_DLCallable[c_int, ImmUntrackedOrigin]]
    """Cached `sqlite3changegroup_add`."""
    var _sqlite3changegroup_output: Optional[_DLCallable[c_int, ImmUntrackedOrigin]]
    """Cached `sqlite3changegroup_output`."""
    var _sqlite3changegroup_delete: Optional[_DLCallable[NoneType, ImmUntrackedOrigin]]
    """Cached `sqlite3changegroup_delete`."""
    var _sqlite3changeset_apply_v2: Optional[_DLCallable[c_int, ImmUntrackedOrigin]]
    """Cached `sqlite3changeset_apply_v2`."""
    var _sqlite3_wal_autocheckpoint: Optional[_DLCallable[c_int, ImmUntrackedOrigin]]
    """Cached `sqlite3_wal_autocheckpoint`."""
    var _sqlite3_wal_checkpoint: Optional[_DLCallable[c_int, ImmUntrackedOrigin]]
    """Cached `sqlite3_wal_checkpoint`."""
    var _sqlite3_wal_checkpoint_v2: Optional[_DLCallable[c_int, ImmUntrackedOrigin]]
    """Cached `sqlite3_wal_checkpoint_v2`."""
    var _sqlite3_vtab_config: Optional[_DLCallable[c_int, ImmUntrackedOrigin]]
    """Cached `sqlite3_vtab_config`."""
    var _sqlite3_vtab_on_conflict: Optional[_DLCallable[c_int, ImmUntrackedOrigin]]
    """Cached `sqlite3_vtab_on_conflict`."""
    var _sqlite3_vtab_nochange: Optional[_DLCallable[c_int, ImmUntrackedOrigin]]
    """Cached `sqlite3_vtab_nochange`."""
    var _sqlite3_vtab_collation: Optional[_DLCallable[Optional[ImmExternalPointer[c_char]], ImmUntrackedOrigin]]
    """Cached `sqlite3_vtab_collation`."""
    var _sqlite3_vtab_distinct: Optional[_DLCallable[c_int, ImmUntrackedOrigin]]
    """Cached `sqlite3_vtab_distinct`."""
    var _sqlite3_set_errmsg: Optional[_DLCallable[c_int, ImmUntrackedOrigin]]
    """Cached `sqlite3_set_errmsg`."""
    var _sqlite3_set_clientdata: Optional[_DLCallable[c_int, ImmUntrackedOrigin]]
    """Cached `sqlite3_set_clientdata`."""
    var _sqlite3_get_clientdata: Optional[_DLCallable[Optional[MutExternalPointer[NoneType]], ImmUntrackedOrigin]]
    """Cached `sqlite3_get_clientdata`."""
    var _sqlite3_vtab_in: Optional[_DLCallable[c_int, ImmUntrackedOrigin]]
    """Cached `sqlite3_vtab_in`."""
    var _sqlite3_vtab_in_first: Optional[_DLCallable[c_int, ImmUntrackedOrigin]]
    """Cached `sqlite3_vtab_in_first`."""
    var _sqlite3_vtab_in_next: Optional[_DLCallable[c_int, ImmUntrackedOrigin]]
    """Cached `sqlite3_vtab_in_next`."""
    var _sqlite3_vtab_rhs_value: Optional[_DLCallable[c_int, ImmUntrackedOrigin]]
    """Cached `sqlite3_vtab_rhs_value`."""
    var _sqlite3_declare_vtab: Optional[_DLCallable[c_int, ImmUntrackedOrigin]]
    """Cached `sqlite3_declare_vtab`."""
    var _sqlite3_db_cacheflush: Optional[_DLCallable[c_int, ImmUntrackedOrigin]]
    """Cached `sqlite3_db_cacheflush`."""
    var _sqlite3_serialize: Optional[_DLCallable[Optional[MutExternalPointer[c_uchar]], ImmUntrackedOrigin]]
    """Cached `sqlite3_serialize`."""
    var _sqlite3_deserialize: Optional[_DLCallable[c_int, ImmUntrackedOrigin]]
    """Cached `sqlite3_deserialize`."""

    def __init__(out self):
        """Initialize the SQLite3 binding by loading the dynamic library.

        This constructor attempts to load the SQLite3 shared library from
        the expected location. If loading fails, the program will abort.

        Aborts if the SQLite3 library cannot be loaded.
        """
        try:
            var defined_path = get_defined_string["SQLITE_LIB_PATH", ""]()
            if defined_path != "":
                self.lib = OwnedDLHandle(defined_path, RTLD.LAZY)
            else:
                self.lib = OwnedDLHandle(_find_sqlite3_library(), RTLD.LAZY)

            # Every core C symbol is resolved with `_resolve`, which raises if the library does not
            # export it, so a library missing one fails to load here. Symbols that are deprecated,
            # depend on compile-time options, or are newer than widely deployed SQLite versions are
            # resolved with `_try_resolve` instead and stored as `None` when missing: a library
            # without them (such as the macOS system libsqlite3, which omits
            # `sqlite3_load_extension` and `sqlite3_unlock_notify`) can still be used for everything
            # else. Their wrappers raise `FunctionUnavailableError` if they are called anyway.
            self._sqlite3_libversion = _resolve[Pointer[c_char, ImmUntrackedOrigin]](self.lib, "sqlite3_libversion")
            self._sqlite3_sourceid = _resolve[ImmExternalPointer[c_char]](self.lib, "sqlite3_sourceid")
            self._sqlite3_libversion_number = _resolve[c_int](self.lib, "sqlite3_libversion_number")
            self._sqlite3_threadsafe = _resolve[c_int](self.lib, "sqlite3_threadsafe")
            self._sqlite3_close = _resolve[c_int](self.lib, "sqlite3_close")
            self._sqlite3_config = _resolve[c_int](self.lib, "sqlite3_config")
            self._sqlite3_db_config = _resolve[c_int](self.lib, "sqlite3_db_config")
            self._sqlite3_extended_result_codes = _resolve[c_int](self.lib, "sqlite3_extended_result_codes")
            self._sqlite3_last_insert_rowid = _resolve[Int64](self.lib, "sqlite3_last_insert_rowid")
            self._sqlite3_changes = _resolve[c_int](self.lib, "sqlite3_changes")
            self._sqlite3_changes64 = _resolve[Int64](self.lib, "sqlite3_changes64")
            self._sqlite3_total_changes = _resolve[c_int](self.lib, "sqlite3_total_changes")
            self._sqlite3_total_changes64 = _resolve[Int64](self.lib, "sqlite3_total_changes64")
            self._sqlite3_interrupt = _resolve[NoneType](self.lib, "sqlite3_interrupt")
            self._sqlite3_busy_handler = _resolve[c_int](self.lib, "sqlite3_busy_handler")
            self._sqlite3_busy_timeout = _resolve[c_int](self.lib, "sqlite3_busy_timeout")
            self._sqlite3_malloc64 = _resolve[Optional[MutExternalPointer[NoneType]]](self.lib, "sqlite3_malloc64")
            self._sqlite3_free = _resolve[NoneType](self.lib, "sqlite3_free")
            self._sqlite3_msize = _resolve[UInt64](self.lib, "sqlite3_msize")
            self._sqlite3_trace_v2 = _resolve[c_int](self.lib, "sqlite3_trace_v2")
            self._sqlite3_open_v2 = _resolve[c_int](self.lib, "sqlite3_open_v2")
            self._sqlite3_errcode = _resolve[c_int](self.lib, "sqlite3_errcode")
            self._sqlite3_extended_errcode = _resolve[c_int](self.lib, "sqlite3_extended_errcode")
            self._sqlite3_errmsg = _resolve[Optional[ImmExternalPointer[c_char]]](self.lib, "sqlite3_errmsg")
            self._sqlite3_errstr = _resolve[Optional[ImmExternalPointer[c_char]]](self.lib, "sqlite3_errstr")
            self._sqlite3_limit = _resolve[c_int](self.lib, "sqlite3_limit")
            self._sqlite3_prepare_v2 = _resolve[c_int](self.lib, "sqlite3_prepare_v2")
            self._sqlite3_prepare_v3 = _resolve[c_int](self.lib, "sqlite3_prepare_v3")
            self._sqlite3_sql = _resolve[Optional[ImmExternalPointer[c_char]]](self.lib, "sqlite3_sql")
            self._sqlite3_expanded_sql = _resolve[Optional[MutExternalPointer[c_char]]](
                self.lib, "sqlite3_expanded_sql"
            )
            self._sqlite3_stmt_readonly = _resolve[c_int](self.lib, "sqlite3_stmt_readonly")
            self._sqlite3_stmt_busy = _resolve[c_int](self.lib, "sqlite3_stmt_busy")
            self._sqlite3_bind_blob64 = _resolve[c_int](self.lib, "sqlite3_bind_blob64")
            self._sqlite3_bind_double = _resolve[c_int](self.lib, "sqlite3_bind_double")
            self._sqlite3_bind_int64 = _resolve[c_int](self.lib, "sqlite3_bind_int64")
            self._sqlite3_bind_null = _resolve[c_int](self.lib, "sqlite3_bind_null")
            self._sqlite3_bind_text64 = _resolve[c_int](self.lib, "sqlite3_bind_text64")
            self._sqlite3_bind_zeroblob = _resolve[c_int](self.lib, "sqlite3_bind_zeroblob")
            self._sqlite3_bind_parameter_count = _resolve[c_int](self.lib, "sqlite3_bind_parameter_count")
            self._sqlite3_bind_parameter_name = _resolve[Optional[ImmExternalPointer[c_char]]](
                self.lib, "sqlite3_bind_parameter_name"
            )
            self._sqlite3_bind_parameter_index = _resolve[c_int](self.lib, "sqlite3_bind_parameter_index")
            self._sqlite3_clear_bindings = _resolve[c_int](self.lib, "sqlite3_clear_bindings")
            self._sqlite3_column_count = _resolve[c_int](self.lib, "sqlite3_column_count")
            self._sqlite3_column_name = _resolve[Optional[ImmExternalPointer[c_char]]](self.lib, "sqlite3_column_name")
            self._sqlite3_step = _resolve[c_int](self.lib, "sqlite3_step")
            self._sqlite3_column_blob = _resolve[Optional[ImmExternalPointer[NoneType]]](
                self.lib, "sqlite3_column_blob"
            )
            self._sqlite3_column_double = _resolve[Float64](self.lib, "sqlite3_column_double")
            self._sqlite3_column_int64 = _resolve[Int64](self.lib, "sqlite3_column_int64")
            self._sqlite3_column_text = _resolve[Optional[ImmExternalPointer[c_uchar]]](self.lib, "sqlite3_column_text")
            self._sqlite3_column_value = _resolve[Optional[MutExternalPointer[sqlite3_value]]](
                self.lib, "sqlite3_column_value"
            )
            self._sqlite3_column_bytes = _resolve[c_int](self.lib, "sqlite3_column_bytes")
            self._sqlite3_column_type = _resolve[c_int](self.lib, "sqlite3_column_type")
            self._sqlite3_finalize = _resolve[c_int](self.lib, "sqlite3_finalize")
            self._sqlite3_reset = _resolve[c_int](self.lib, "sqlite3_reset")
            self._sqlite3_create_function_v2 = _resolve[c_int](self.lib, "sqlite3_create_function_v2")
            self._sqlite3_value_blob = _resolve[Optional[ImmExternalPointer[NoneType]]](self.lib, "sqlite3_value_blob")
            self._sqlite3_value_double = _resolve[Float64](self.lib, "sqlite3_value_double")
            self._sqlite3_value_int64 = _resolve[Int64](self.lib, "sqlite3_value_int64")
            self._sqlite3_value_text = _resolve[Optional[ImmExternalPointer[c_uchar]]](self.lib, "sqlite3_value_text")
            self._sqlite3_value_bytes = _resolve[c_int](self.lib, "sqlite3_value_bytes")
            self._sqlite3_value_type = _resolve[c_int](self.lib, "sqlite3_value_type")
            self._sqlite3_aggregate_context = _resolve[Optional[MutExternalPointer[NoneType]]](
                self.lib, "sqlite3_aggregate_context"
            )
            self._sqlite3_user_data = _resolve[Optional[MutExternalPointer[NoneType]]](self.lib, "sqlite3_user_data")
            self._sqlite3_context_db_handle = _resolve[Optional[MutExternalPointer[sqlite3_connection]]](
                self.lib, "sqlite3_context_db_handle"
            )
            self._sqlite3_get_auxdata = _resolve[Optional[MutExternalPointer[NoneType]]](
                self.lib, "sqlite3_get_auxdata"
            )
            self._sqlite3_set_auxdata = _resolve[NoneType](self.lib, "sqlite3_set_auxdata")
            self._sqlite3_result_blob64 = _resolve[NoneType](self.lib, "sqlite3_result_blob64")
            self._sqlite3_result_double = _resolve[NoneType](self.lib, "sqlite3_result_double")
            self._sqlite3_result_error = _resolve[NoneType](self.lib, "sqlite3_result_error")
            self._sqlite3_result_error_toobig = _resolve[NoneType](self.lib, "sqlite3_result_error_toobig")
            self._sqlite3_result_error_nomem = _resolve[NoneType](self.lib, "sqlite3_result_error_nomem")
            self._sqlite3_result_error_code = _resolve[NoneType](self.lib, "sqlite3_result_error_code")
            self._sqlite3_result_int64 = _resolve[NoneType](self.lib, "sqlite3_result_int64")
            self._sqlite3_result_null = _resolve[NoneType](self.lib, "sqlite3_result_null")
            self._sqlite3_result_text64 = _resolve[NoneType](self.lib, "sqlite3_result_text64")
            self._sqlite3_result_value = _resolve[NoneType](self.lib, "sqlite3_result_value")
            self._sqlite3_result_zeroblob = _resolve[NoneType](self.lib, "sqlite3_result_zeroblob")
            self._sqlite3_create_collation_v2 = _resolve[c_int](self.lib, "sqlite3_create_collation_v2")
            self._sqlite3_collation_needed = _resolve[c_int](self.lib, "sqlite3_collation_needed")
            self._sqlite3_soft_heap_limit64 = _resolve[Int64](self.lib, "sqlite3_soft_heap_limit64")
            self._sqlite3_stmt_status = _resolve[c_int](self.lib, "sqlite3_stmt_status")
            self._sqlite3_get_autocommit = _resolve[c_int](self.lib, "sqlite3_get_autocommit")
            self._sqlite3_db_handle = _resolve[Optional[MutExternalPointer[sqlite3_connection]]](
                self.lib, "sqlite3_db_handle"
            )
            self._sqlite3_db_name = _resolve[Optional[ImmExternalPointer[c_char]]](self.lib, "sqlite3_db_name")
            self._sqlite3_db_filename = _resolve[Optional[ImmExternalPointer[c_char]]](self.lib, "sqlite3_db_filename")
            self._sqlite3_db_readonly = _resolve[c_int](self.lib, "sqlite3_db_readonly")
            self._sqlite3_next_stmt = _resolve[Optional[MutExternalPointer[sqlite3_stmt]]](
                self.lib, "sqlite3_next_stmt"
            )
            self._sqlite3_update_hook = _resolve[NoneType](self.lib, "sqlite3_update_hook")
            self._sqlite3_commit_hook = _resolve[Optional[MutExternalPointer[NoneType]]](
                self.lib, "sqlite3_commit_hook"
            )
            self._sqlite3_rollback_hook = _resolve[Optional[MutExternalPointer[NoneType]]](
                self.lib, "sqlite3_rollback_hook"
            )
            self._sqlite3_auto_extension = _resolve[c_int](self.lib, "sqlite3_auto_extension")
            self._sqlite3_db_release_memory = _resolve[c_int](self.lib, "sqlite3_db_release_memory")
            self._sqlite3_cancel_auto_extension = _resolve[c_int](self.lib, "sqlite3_cancel_auto_extension")
            self._sqlite3_reset_auto_extension = _resolve[c_int](self.lib, "sqlite3_reset_auto_extension")
            self._sqlite3_file_control = _resolve[c_int](self.lib, "sqlite3_file_control")
            self._sqlite3_backup_init = _resolve[Optional[MutExternalPointer[sqlite3_backup]]](
                self.lib, "sqlite3_backup_init"
            )
            self._sqlite3_backup_step = _resolve[c_int](self.lib, "sqlite3_backup_step")
            self._sqlite3_backup_finish = _resolve[c_int](self.lib, "sqlite3_backup_finish")
            self._sqlite3_backup_remaining = _resolve[c_int](self.lib, "sqlite3_backup_remaining")
            self._sqlite3_backup_pagecount = _resolve[c_int](self.lib, "sqlite3_backup_pagecount")
            self._sqlite3_log = _resolve[NoneType](self.lib, "sqlite3_log")
            self._sqlite3_is_interrupted = _try_resolve[c_int](self.lib, "sqlite3_is_interrupted")
            self._sqlite3_set_authorizer = _try_resolve[c_int](self.lib, "sqlite3_set_authorizer")
            self._sqlite3_trace = _try_resolve[Optional[MutExternalPointer[NoneType]]](self.lib, "sqlite3_trace")
            self._sqlite3_profile = _try_resolve[Optional[MutExternalPointer[NoneType]]](self.lib, "sqlite3_profile")
            self._sqlite3_progress_handler = _try_resolve[NoneType](self.lib, "sqlite3_progress_handler")
            self._sqlite3_error_offset = _try_resolve[c_int](self.lib, "sqlite3_error_offset")
            self._sqlite3_stmt_isexplain = _try_resolve[c_int](self.lib, "sqlite3_stmt_isexplain")
            self._sqlite3_bind_pointer = _try_resolve[c_int](self.lib, "sqlite3_bind_pointer")
            self._sqlite3_column_database_name = _try_resolve[Optional[ImmExternalPointer[c_char]]](
                self.lib, "sqlite3_column_database_name"
            )
            self._sqlite3_column_table_name = _try_resolve[Optional[ImmExternalPointer[c_char]]](
                self.lib, "sqlite3_column_table_name"
            )
            self._sqlite3_column_origin_name = _try_resolve[Optional[ImmExternalPointer[c_char]]](
                self.lib, "sqlite3_column_origin_name"
            )
            self._sqlite3_column_decltype = _try_resolve[Optional[ImmExternalPointer[c_char]]](
                self.lib, "sqlite3_column_decltype"
            )
            self._sqlite3_create_window_function = _try_resolve[c_int](self.lib, "sqlite3_create_window_function")
            self._sqlite3_aggregate_count = _try_resolve[c_int](self.lib, "sqlite3_aggregate_count")
            self._sqlite3_expired = _try_resolve[c_int](self.lib, "sqlite3_expired")
            self._sqlite3_transfer_bindings = _try_resolve[c_int](self.lib, "sqlite3_transfer_bindings")
            self._sqlite3_global_recover = _try_resolve[c_int](self.lib, "sqlite3_global_recover")
            self._sqlite3_thread_cleanup = _try_resolve[NoneType](self.lib, "sqlite3_thread_cleanup")
            self._sqlite3_memory_alarm = _try_resolve[c_int](self.lib, "sqlite3_memory_alarm")
            self._sqlite3_value_pointer = _try_resolve[Optional[MutExternalPointer[NoneType]]](
                self.lib, "sqlite3_value_pointer"
            )
            self._sqlite3_value_nochange = _try_resolve[c_int](self.lib, "sqlite3_value_nochange")
            self._sqlite3_value_subtype = _try_resolve[c_uint](self.lib, "sqlite3_value_subtype")
            self._sqlite3_result_pointer = _try_resolve[NoneType](self.lib, "sqlite3_result_pointer")
            self._sqlite3_result_subtype = _try_resolve[NoneType](self.lib, "sqlite3_result_subtype")
            self._sqlite3_soft_heap_limit = _try_resolve[c_int](self.lib, "sqlite3_soft_heap_limit")
            self._sqlite3_table_column_metadata = _try_resolve[c_int](self.lib, "sqlite3_table_column_metadata")
            self._sqlite3_load_extension = _try_resolve[c_int](self.lib, "sqlite3_load_extension")
            self._sqlite3_enable_load_extension = _try_resolve[c_int](self.lib, "sqlite3_enable_load_extension")
            self._sqlite3_txn_state = _try_resolve[c_int](self.lib, "sqlite3_txn_state")
            self._sqlite3_create_module_v2 = _try_resolve[c_int](self.lib, "sqlite3_create_module_v2")
            self._sqlite3_blob_open = _try_resolve[c_int](self.lib, "sqlite3_blob_open")
            self._sqlite3_blob_reopen = _try_resolve[c_int](self.lib, "sqlite3_blob_reopen")
            self._sqlite3_blob_close = _try_resolve[c_int](self.lib, "sqlite3_blob_close")
            self._sqlite3_blob_bytes = _try_resolve[c_int](self.lib, "sqlite3_blob_bytes")
            self._sqlite3_blob_read = _try_resolve[c_int](self.lib, "sqlite3_blob_read")
            self._sqlite3_blob_write = _try_resolve[c_int](self.lib, "sqlite3_blob_write")
            self._sqlite3_unlock_notify = _try_resolve[c_int](self.lib, "sqlite3_unlock_notify")
            self._sqlite3_wal_hook = _try_resolve[Optional[MutExternalPointer[NoneType]]](self.lib, "sqlite3_wal_hook")
            self._sqlite3_preupdate_hook = _try_resolve[Optional[MutExternalPointer[NoneType]]](
                self.lib, "sqlite3_preupdate_hook"
            )
            self._sqlite3_preupdate_old = _try_resolve[c_int](self.lib, "sqlite3_preupdate_old")
            self._sqlite3_preupdate_new = _try_resolve[c_int](self.lib, "sqlite3_preupdate_new")
            self._sqlite3_preupdate_count = _try_resolve[c_int](self.lib, "sqlite3_preupdate_count")
            self._sqlite3_preupdate_depth = _try_resolve[c_int](self.lib, "sqlite3_preupdate_depth")
            self._sqlite3_preupdate_blobwrite = _try_resolve[c_int](self.lib, "sqlite3_preupdate_blobwrite")
            self._sqlite3session_create = _try_resolve[c_int](self.lib, "sqlite3session_create")
            self._sqlite3session_delete = _try_resolve[NoneType](self.lib, "sqlite3session_delete")
            self._sqlite3session_attach = _try_resolve[c_int](self.lib, "sqlite3session_attach")
            self._sqlite3session_enable = _try_resolve[c_int](self.lib, "sqlite3session_enable")
            self._sqlite3session_indirect = _try_resolve[c_int](self.lib, "sqlite3session_indirect")
            self._sqlite3session_isempty = _try_resolve[c_int](self.lib, "sqlite3session_isempty")
            self._sqlite3session_changeset = _try_resolve[c_int](self.lib, "sqlite3session_changeset")
            self._sqlite3session_patchset = _try_resolve[c_int](self.lib, "sqlite3session_patchset")
            self._sqlite3session_diff = _try_resolve[c_int](self.lib, "sqlite3session_diff")
            self._sqlite3session_table_filter = _try_resolve[NoneType](self.lib, "sqlite3session_table_filter")
            self._sqlite3session_object_config = _try_resolve[c_int](self.lib, "sqlite3session_object_config")
            self._sqlite3session_changeset_size = _try_resolve[Int64](self.lib, "sqlite3session_changeset_size")
            self._sqlite3session_memory_used = _try_resolve[Int64](self.lib, "sqlite3session_memory_used")
            self._sqlite3changeset_start_v2 = _try_resolve[c_int](self.lib, "sqlite3changeset_start_v2")
            self._sqlite3changeset_next = _try_resolve[c_int](self.lib, "sqlite3changeset_next")
            self._sqlite3changeset_op = _try_resolve[c_int](self.lib, "sqlite3changeset_op")
            self._sqlite3changeset_pk = _try_resolve[c_int](self.lib, "sqlite3changeset_pk")
            self._sqlite3changeset_old = _try_resolve[c_int](self.lib, "sqlite3changeset_old")
            self._sqlite3changeset_new = _try_resolve[c_int](self.lib, "sqlite3changeset_new")
            self._sqlite3changeset_conflict = _try_resolve[c_int](self.lib, "sqlite3changeset_conflict")
            self._sqlite3changeset_fk_conflicts = _try_resolve[c_int](self.lib, "sqlite3changeset_fk_conflicts")
            self._sqlite3changeset_finalize = _try_resolve[c_int](self.lib, "sqlite3changeset_finalize")
            self._sqlite3changeset_invert = _try_resolve[c_int](self.lib, "sqlite3changeset_invert")
            self._sqlite3changeset_concat = _try_resolve[c_int](self.lib, "sqlite3changeset_concat")
            self._sqlite3changegroup_new = _try_resolve[c_int](self.lib, "sqlite3changegroup_new")
            self._sqlite3changegroup_add = _try_resolve[c_int](self.lib, "sqlite3changegroup_add")
            self._sqlite3changegroup_output = _try_resolve[c_int](self.lib, "sqlite3changegroup_output")
            self._sqlite3changegroup_delete = _try_resolve[NoneType](self.lib, "sqlite3changegroup_delete")
            self._sqlite3changeset_apply_v2 = _try_resolve[c_int](self.lib, "sqlite3changeset_apply_v2")
            self._sqlite3_wal_autocheckpoint = _try_resolve[c_int](self.lib, "sqlite3_wal_autocheckpoint")
            self._sqlite3_wal_checkpoint = _try_resolve[c_int](self.lib, "sqlite3_wal_checkpoint")
            self._sqlite3_wal_checkpoint_v2 = _try_resolve[c_int](self.lib, "sqlite3_wal_checkpoint_v2")
            self._sqlite3_vtab_config = _try_resolve[c_int](self.lib, "sqlite3_vtab_config")
            self._sqlite3_vtab_on_conflict = _try_resolve[c_int](self.lib, "sqlite3_vtab_on_conflict")
            self._sqlite3_vtab_nochange = _try_resolve[c_int](self.lib, "sqlite3_vtab_nochange")
            self._sqlite3_vtab_collation = _try_resolve[Optional[ImmExternalPointer[c_char]]](
                self.lib, "sqlite3_vtab_collation"
            )
            self._sqlite3_vtab_distinct = _try_resolve[c_int](self.lib, "sqlite3_vtab_distinct")
            self._sqlite3_vtab_in = _try_resolve[c_int](self.lib, "sqlite3_vtab_in")
            self._sqlite3_set_errmsg = _try_resolve[c_int](self.lib, "sqlite3_set_errmsg")
            self._sqlite3_set_clientdata = _try_resolve[c_int](self.lib, "sqlite3_set_clientdata")
            self._sqlite3_get_clientdata = _try_resolve[Optional[MutExternalPointer[NoneType]]](
                self.lib, "sqlite3_get_clientdata"
            )
            self._sqlite3_vtab_in_first = _try_resolve[c_int](self.lib, "sqlite3_vtab_in_first")
            self._sqlite3_vtab_in_next = _try_resolve[c_int](self.lib, "sqlite3_vtab_in_next")
            self._sqlite3_vtab_rhs_value = _try_resolve[c_int](self.lib, "sqlite3_vtab_rhs_value")
            self._sqlite3_declare_vtab = _try_resolve[c_int](self.lib, "sqlite3_declare_vtab")
            self._sqlite3_db_cacheflush = _try_resolve[c_int](self.lib, "sqlite3_db_cacheflush")
            self._sqlite3_serialize = _try_resolve[Optional[MutExternalPointer[c_uchar]]](self.lib, "sqlite3_serialize")
            self._sqlite3_deserialize = _try_resolve[c_int](self.lib, "sqlite3_deserialize")
        except e:
            os.abort(String(t"Failed to load the SQLite library: {e}"))

    def has_symbol(self, name: String) -> Bool:
        """Returns whether the loaded SQLite library exports the given C function.

        Args:
            name: The C symbol name, e.g. `"sqlite3_load_extension"`.

        Returns:
            True if the symbol is present in the loaded library.
        """
        if name == "sqlite3_is_interrupted":
            return Bool(self._sqlite3_is_interrupted)
        if name == "sqlite3_set_authorizer":
            return Bool(self._sqlite3_set_authorizer)
        if name == "sqlite3_trace":
            return Bool(self._sqlite3_trace)
        if name == "sqlite3_profile":
            return Bool(self._sqlite3_profile)
        if name == "sqlite3_progress_handler":
            return Bool(self._sqlite3_progress_handler)
        if name == "sqlite3_error_offset":
            return Bool(self._sqlite3_error_offset)
        if name == "sqlite3_stmt_isexplain":
            return Bool(self._sqlite3_stmt_isexplain)
        if name == "sqlite3_bind_pointer":
            return Bool(self._sqlite3_bind_pointer)
        if name == "sqlite3_column_database_name":
            return Bool(self._sqlite3_column_database_name)
        if name == "sqlite3_column_table_name":
            return Bool(self._sqlite3_column_table_name)
        if name == "sqlite3_column_origin_name":
            return Bool(self._sqlite3_column_origin_name)
        if name == "sqlite3_column_decltype":
            return Bool(self._sqlite3_column_decltype)
        if name == "sqlite3_create_window_function":
            return Bool(self._sqlite3_create_window_function)
        if name == "sqlite3_aggregate_count":
            return Bool(self._sqlite3_aggregate_count)
        if name == "sqlite3_expired":
            return Bool(self._sqlite3_expired)
        if name == "sqlite3_transfer_bindings":
            return Bool(self._sqlite3_transfer_bindings)
        if name == "sqlite3_global_recover":
            return Bool(self._sqlite3_global_recover)
        if name == "sqlite3_thread_cleanup":
            return Bool(self._sqlite3_thread_cleanup)
        if name == "sqlite3_memory_alarm":
            return Bool(self._sqlite3_memory_alarm)
        if name == "sqlite3_value_pointer":
            return Bool(self._sqlite3_value_pointer)
        if name == "sqlite3_value_nochange":
            return Bool(self._sqlite3_value_nochange)
        if name == "sqlite3_value_subtype":
            return Bool(self._sqlite3_value_subtype)
        if name == "sqlite3_result_pointer":
            return Bool(self._sqlite3_result_pointer)
        if name == "sqlite3_result_subtype":
            return Bool(self._sqlite3_result_subtype)
        if name == "sqlite3_soft_heap_limit":
            return Bool(self._sqlite3_soft_heap_limit)
        if name == "sqlite3_table_column_metadata":
            return Bool(self._sqlite3_table_column_metadata)
        if name == "sqlite3_load_extension":
            return Bool(self._sqlite3_load_extension)
        if name == "sqlite3_enable_load_extension":
            return Bool(self._sqlite3_enable_load_extension)
        if name == "sqlite3_txn_state":
            return Bool(self._sqlite3_txn_state)
        if name == "sqlite3_create_module_v2":
            return Bool(self._sqlite3_create_module_v2)
        if name == "sqlite3_blob_open":
            return Bool(self._sqlite3_blob_open)
        if name == "sqlite3_blob_reopen":
            return Bool(self._sqlite3_blob_reopen)
        if name == "sqlite3_blob_close":
            return Bool(self._sqlite3_blob_close)
        if name == "sqlite3_blob_bytes":
            return Bool(self._sqlite3_blob_bytes)
        if name == "sqlite3_blob_read":
            return Bool(self._sqlite3_blob_read)
        if name == "sqlite3_blob_write":
            return Bool(self._sqlite3_blob_write)
        if name == "sqlite3_unlock_notify":
            return Bool(self._sqlite3_unlock_notify)
        if name == "sqlite3_wal_hook":
            return Bool(self._sqlite3_wal_hook)
        if name == "sqlite3_preupdate_hook":
            return Bool(self._sqlite3_preupdate_hook)
        if name == "sqlite3_preupdate_old":
            return Bool(self._sqlite3_preupdate_old)
        if name == "sqlite3_preupdate_new":
            return Bool(self._sqlite3_preupdate_new)
        if name == "sqlite3_preupdate_count":
            return Bool(self._sqlite3_preupdate_count)
        if name == "sqlite3_preupdate_depth":
            return Bool(self._sqlite3_preupdate_depth)
        if name == "sqlite3_preupdate_blobwrite":
            return Bool(self._sqlite3_preupdate_blobwrite)
        if name == "sqlite3session_create":
            return Bool(self._sqlite3session_create)
        if name == "sqlite3session_delete":
            return Bool(self._sqlite3session_delete)
        if name == "sqlite3session_attach":
            return Bool(self._sqlite3session_attach)
        if name == "sqlite3session_enable":
            return Bool(self._sqlite3session_enable)
        if name == "sqlite3session_indirect":
            return Bool(self._sqlite3session_indirect)
        if name == "sqlite3session_isempty":
            return Bool(self._sqlite3session_isempty)
        if name == "sqlite3session_changeset":
            return Bool(self._sqlite3session_changeset)
        if name == "sqlite3session_patchset":
            return Bool(self._sqlite3session_patchset)
        if name == "sqlite3session_diff":
            return Bool(self._sqlite3session_diff)
        if name == "sqlite3session_table_filter":
            return Bool(self._sqlite3session_table_filter)
        if name == "sqlite3session_object_config":
            return Bool(self._sqlite3session_object_config)
        if name == "sqlite3session_changeset_size":
            return Bool(self._sqlite3session_changeset_size)
        if name == "sqlite3session_memory_used":
            return Bool(self._sqlite3session_memory_used)
        if name == "sqlite3changeset_start_v2":
            return Bool(self._sqlite3changeset_start_v2)
        if name == "sqlite3changeset_next":
            return Bool(self._sqlite3changeset_next)
        if name == "sqlite3changeset_op":
            return Bool(self._sqlite3changeset_op)
        if name == "sqlite3changeset_pk":
            return Bool(self._sqlite3changeset_pk)
        if name == "sqlite3changeset_old":
            return Bool(self._sqlite3changeset_old)
        if name == "sqlite3changeset_new":
            return Bool(self._sqlite3changeset_new)
        if name == "sqlite3changeset_conflict":
            return Bool(self._sqlite3changeset_conflict)
        if name == "sqlite3changeset_fk_conflicts":
            return Bool(self._sqlite3changeset_fk_conflicts)
        if name == "sqlite3changeset_finalize":
            return Bool(self._sqlite3changeset_finalize)
        if name == "sqlite3changeset_invert":
            return Bool(self._sqlite3changeset_invert)
        if name == "sqlite3changeset_concat":
            return Bool(self._sqlite3changeset_concat)
        if name == "sqlite3changegroup_new":
            return Bool(self._sqlite3changegroup_new)
        if name == "sqlite3changegroup_add":
            return Bool(self._sqlite3changegroup_add)
        if name == "sqlite3changegroup_output":
            return Bool(self._sqlite3changegroup_output)
        if name == "sqlite3changegroup_delete":
            return Bool(self._sqlite3changegroup_delete)
        if name == "sqlite3changeset_apply_v2":
            return Bool(self._sqlite3changeset_apply_v2)
        if name == "sqlite3_wal_autocheckpoint":
            return Bool(self._sqlite3_wal_autocheckpoint)
        if name == "sqlite3_wal_checkpoint":
            return Bool(self._sqlite3_wal_checkpoint)
        if name == "sqlite3_wal_checkpoint_v2":
            return Bool(self._sqlite3_wal_checkpoint_v2)
        if name == "sqlite3_vtab_config":
            return Bool(self._sqlite3_vtab_config)
        if name == "sqlite3_vtab_on_conflict":
            return Bool(self._sqlite3_vtab_on_conflict)
        if name == "sqlite3_vtab_nochange":
            return Bool(self._sqlite3_vtab_nochange)
        if name == "sqlite3_vtab_collation":
            return Bool(self._sqlite3_vtab_collation)
        if name == "sqlite3_vtab_distinct":
            return Bool(self._sqlite3_vtab_distinct)
        if name == "sqlite3_set_errmsg":
            return Bool(self._sqlite3_set_errmsg)
        if name == "sqlite3_set_clientdata":
            return Bool(self._sqlite3_set_clientdata)
        if name == "sqlite3_get_clientdata":
            return Bool(self._sqlite3_get_clientdata)
        if name == "sqlite3_vtab_in":
            return Bool(self._sqlite3_vtab_in)
        if name == "sqlite3_vtab_in_first":
            return Bool(self._sqlite3_vtab_in_first)
        if name == "sqlite3_vtab_in_next":
            return Bool(self._sqlite3_vtab_in_next)
        if name == "sqlite3_vtab_rhs_value":
            return Bool(self._sqlite3_vtab_rhs_value)
        if name == "sqlite3_declare_vtab":
            return Bool(self._sqlite3_declare_vtab)
        if name == "sqlite3_db_cacheflush":
            return Bool(self._sqlite3_db_cacheflush)
        if name == "sqlite3_serialize":
            return Bool(self._sqlite3_serialize)
        if name == "sqlite3_deserialize":
            return Bool(self._sqlite3_deserialize)
        # Core functions were all resolved at load, but `name` may be one this binding doesn't wrap.
        return self.lib.check_symbol(name)
