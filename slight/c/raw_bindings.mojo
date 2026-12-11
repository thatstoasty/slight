"""Raw `extern "C"` FFI declarations matching `sqlite3.h`, loaded via `DLHandle`."""
from std import os
from std.memory import MutOpaquePointer, ImmOpaquePointer
from slight.c.types import (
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


# Typed NULL constants for optional C pointer arguments.
#
# `get_function[RetType]` infers each parameter's ABI from the argument passed at
# the call site, so a bare `None` literal is `NoneType` and does NOT lower to a
# null pointer — it silently corrupts the call. Always pass one of these instead
# of `None` for a nullable pointer slot.
comptime _NULL_C_STRING = Optional[ImmExternalPointer[c_char]](None)
"""NULL `const char *`."""
comptime _NULL_PTR = Optional[MutExternalPointer[NoneType]](None)
"""NULL `void *`. Also used for null function-pointer slots, which are
ABI-identical to a nullable `void *`."""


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


comptime _VARIADIC_ARGS_ON_STACK = CompilationTarget.is_apple_silicon()
"""Whether C passes variadic arguments on the stack instead of in registers.

`_DLCallable` can only make fixed-argument calls. On Linux (x86-64 and AArch64)
a variadic argument goes in the same register a fixed one in its position would,
so calling a variadic C function as if it took that many fixed arguments works.
Apple's ARM64 ABI instead passes every variadic argument on the stack. A call
there fills the eight argument registers (x0-x7) first, the fixed arguments then
`_VARIADIC_PAD` values, so the arguments after them land on the stack where
the callee looks for them.
"""


comptime _VARIADIC_PAD: Int64 = 0
"""Filler for an argument register the callee never reads (see `_VARIADIC_ARGS_ON_STACK`)."""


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


@fieldwise_init
struct FunctionUnavailableError(Copyable, Writable):
    """An optional SQLite C API function is missing from the loaded libsqlite3.

    Functions that are deprecated, depend on compile-time options, or are newer than the loaded
    SQLite version may be left out of the library. Use `sqlite_ffi()[].has_function(name)` to
    check before using a feature that needs one.
    """

    var name: StaticString
    """The C function name, e.g. `"sqlite3_load_extension"`."""

    def write_to(self, mut writer: Some[Writer]):
        """Writes a description of the error.

        Args:
            writer: The writer to write to.
        """
        writer.write(
            self.name,
            " is not available in the loaded libsqlite3: it was left out by the library's compile-time options",
            " or is newer than its SQLite version.",
        )


struct _sqlite3(Movable):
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

    def sqlite3_libversion(self) -> ImmExternalPointer[c_char]:
        """Get the SQLite library version string.

        Returns a pointer to a string containing the version of the SQLite
        library that is running. This corresponds to the SQLITE_VERSION
        string.

        Returns:
            Pointer to a null-terminated string containing the SQLite version.
        """
        return self._sqlite3_libversion()

    def sqlite3_sourceid(self) -> ImmExternalPointer[c_char]:
        """Get the SQLite source ID.

        Returns a pointer to a string containing the date and time of
        the check-in (UTC) and a SHA1 hash of the entire source tree.

        Returns:
            Pointer to a string containing the SQLite source identifier.
        """
        return self._sqlite3_sourceid()

    def sqlite3_libversion_number(self) -> c_int:
        """Get the SQLite library version number.

        Returns an integer equal to SQLITE_VERSION_NUMBER. The version
        number is in the format (X*1000000 + Y*1000 + Z) where X, Y, and Z
        are the major, minor, and release numbers respectively.

        Returns:
            The SQLite library version as an integer.
        """
        return self._sqlite3_libversion_number()

    def sqlite3_threadsafe(self) -> c_int:
        """Test if the library is threadsafe.

        Returns zero if and only if SQLite was compiled with mutexing code
        omitted due to the SQLITE_THREADSAFE compile-time option being set to 0.

        Returns:
            Non-zero if SQLite is threadsafe, 0 if not threadsafe.
        """
        return self._sqlite3_threadsafe()

    def sqlite3_close[origin: MutOrigin, //](self, connection: MutPointer[sqlite3_connection, origin]) -> c_int:
        """Closing A Database Connection.

        ^The `sqlite3_close()` and `sqlite3_close_v2()` routines are destructors
        for the [sqlite3] object.
        ^Calls to `sqlite3_close()` and `sqlite3_close_v2()` return [SQLITE_OK] if
        the [sqlite3] object is successfully destroyed and all associated
        resources are deallocated.

        Ideally, applications should [sqlite3_finalize | finalize] all
        [prepared statements], [sqlite3_blob_close | close] all [BLOB handles], and
        [sqlite3_backup_finish | finish] all [sqlite3_backup] objects associated
        with the [sqlite3] object prior to attempting to close the object.
        ^If the database connection is associated with unfinalized prepared
        statements, BLOB handlers, and/or unfinished sqlite3_backup objects then
        `sqlite3_close()` will leave the database connection open and return
        [SQLITE_BUSY]. ^If `sqlite3_close_v2()` is called with unfinalized prepared
        statements, unclosed BLOB handlers, and/or unfinished sqlite3_backups,
        it returns [SQLITE_OK] regardless, but instead of deallocating the database
        connection immediately, it marks the database connection as an unusable
        "zombie" and makes arrangements to automatically deallocate the database
        connection after all prepared statements are finalized, all BLOB handles
        are closed, and all backups have finished. The `sqlite3_close_v2()` interface
        is intended for use with host languages that are garbage collected, and
        where the order in which destructors are called is arbitrary.

        ^If an [sqlite3] object is destroyed while a transaction is open,
        the transaction is automatically rolled back.

        The C parameter to [sqlite3_close(C)] and [sqlite3_close_v2(C)]
        must be either a NULL
        pointer or an [sqlite3] object pointer obtained
        from [sqlite3_open()], or
        [sqlite3_open_v2()], and not previously closed.
        ^Calling `sqlite3_close()` or `sqlite3_close_v2()` with a NULL pointer
        argument is a harmless no-op.
        """
        return self._sqlite3_close(connection)

    def sqlite3_config(self, op: c_int) -> c_int:
        """Configure The SQLite Library.

        The sqlite3_config() interface is used to make global configuration
        changes to SQLite in order to tune SQLite to the specific needs of
        the application. The default configuration is recommended for most
        applications, but advanced applications may wish to fine-tune SQLite.

        The sqlite3_config() interface is not threadsafe. The application
        must ensure that no other SQLite interfaces are invoked by other
        threads while sqlite3_config() is running. Furthermore, sqlite3_config()
        may only be invoked prior to library initialization using
        sqlite3_initialize() or after shutdown by sqlite3_shutdown().

        Args:
            op: Configuration option to set (e.g., SQLITE_CONFIG_SINGLETHREAD).

        Returns:
            SQLITE_OK on success, or an error code on failure.
        """
        return self._sqlite3_config(op)

    def sqlite3_config_log(self, xLog: Optional[LogCallbackFn], pArg: Optional[MutExternalPointer[NoneType]]) -> c_int:
        """Set The Error Log Callback.

        Calls `sqlite3_config(SQLITE_CONFIG_LOG, xLog, pArg)`, passing both as
        variadic arguments. SQLite calls `xLog(pArg, iErrCode, zMsg)` for each
        message written to the error log; a `None` callback turns logging off.

        Unlike most `sqlite3_config()` options, SQLite 3.42 and later accept it
        at any time; older versions only before SQLite is initialized (before
        the first connection opens) or after shutdown. No other thread may be
        using SQLite while it runs.

        Args:
            xLog: The callback, or `None` to stop logging.
            pArg: The pointer passed to `xLog` as its first argument. Ignored when `xLog` is `None`.

        Returns:
            SQLITE_OK on success, or SQLITE_MISUSE if this SQLite only accepts it before initialization.
        """
        comptime if _VARIADIC_ARGS_ON_STACK:
            if xLog and pArg:
                return self._sqlite3_config(
                    SQLITE_CONFIG_LOG,
                    _VARIADIC_PAD,
                    _VARIADIC_PAD,
                    _VARIADIC_PAD,
                    _VARIADIC_PAD,
                    _VARIADIC_PAD,
                    _VARIADIC_PAD,
                    _VARIADIC_PAD,
                    xLog.value(),
                    pArg.value(),
                )
            # A NULL callback, so SQLite stops logging.
            return self._sqlite3_config(
                SQLITE_CONFIG_LOG,
                _VARIADIC_PAD,
                _VARIADIC_PAD,
                _VARIADIC_PAD,
                _VARIADIC_PAD,
                _VARIADIC_PAD,
                _VARIADIC_PAD,
                _VARIADIC_PAD,
                _VARIADIC_PAD,
                _VARIADIC_PAD,
            )
        else:
            if xLog and pArg:
                return self._sqlite3_config(SQLITE_CONFIG_LOG, xLog.value(), pArg.value())
            return self._sqlite3_config(SQLITE_CONFIG_LOG, _VARIADIC_PAD, _VARIADIC_PAD)

    def sqlite3_db_config[
        conn_origin: MutOrigin, //
    ](self, db: MutPointer[sqlite3_connection, conn_origin], op: c_int) -> c_int:
        """Configure Database Connection Options.

        The sqlite3_db_config() interface is used to make configuration
        changes to a database connection. The interface is similar to
        sqlite3_config() except that the changes apply to a single database
        connection specified in the first argument.

        The sqlite3_db_config() interface should only be used immediately
        after creating the database connection using sqlite3_open() or its
        variants, and before the database connection is used to prepare
        and execute SQL statements.

        Args:
            db: Database connection handle.
            op: Configuration option to set (e.g., SQLITE_DBCONFIG_ENABLE_FKEY).

        Returns:
            SQLITE_OK on success, or an error code on failure.
        """
        return self._sqlite3_db_config(db, op)

    def sqlite3_db_config_int[
        conn_origin: MutOrigin, //
    ](
        self,
        db: MutPointer[sqlite3_connection, conn_origin],
        op: c_int,
        value: c_int,
        result: MutExternalPointer[c_int],
    ) -> c_int:
        """Calls `sqlite3_db_config(db, op, value, result)` for an option taking `int, int*`.

        Those are the on/off options such as `SQLITE_DBCONFIG_ENABLE_FKEY`, plus
        `SQLITE_DBCONFIG_FP_DIGITS`. The two trailing arguments are variadic.

        Args:
            db: Database connection handle.
            op: The `SQLITE_DBCONFIG_*` option.
            value: The new value; negative leaves the option unchanged (a query).
            result: Receives the option's value after the call.

        Returns:
            SQLITE_OK on success, or an error code (e.g. SQLITE_ERROR for an unknown option).
        """
        comptime if _VARIADIC_ARGS_ON_STACK:
            return self._sqlite3_db_config(
                db,
                op,
                _VARIADIC_PAD,
                _VARIADIC_PAD,
                _VARIADIC_PAD,
                _VARIADIC_PAD,
                _VARIADIC_PAD,
                _VARIADIC_PAD,
                Int64(value),
                result,
            )
        else:
            return self._sqlite3_db_config(db, op, value, result)

    def sqlite3_extended_result_codes[
        conn_origin: MutOrigin, //
    ](self, db: MutPointer[sqlite3_connection, conn_origin], onoff: c_int) -> c_int:
        """Enable Or Disable Extended Result Codes.

        The sqlite3_extended_result_codes() routine enables or disables the
        extended result codes feature of SQLite. The extended result codes
        are disabled by default for historical compatibility reasons.

        When extended result codes are enabled, SQLite will return more
        specific error codes that provide additional information about
        the nature of an error. For example, instead of just returning
        SQLITE_IOERR, SQLite might return SQLITE_IOERR_READ, SQLITE_IOERR_WRITE,
        SQLITE_IOERR_FSYNC, etc.

        Args:
            db: Database connection handle.
            onoff: Enable extended codes if non-zero, disable if zero.

        Returns:
            SQLITE_OK on success, or an error code on failure.
        """
        return self._sqlite3_extended_result_codes(db, onoff)

    def sqlite3_last_insert_rowid[
        conn_origin: ImmOrigin, //
    ](self, db: ImmPointer[sqlite3_connection, conn_origin]) -> Int64:
        """Last Insert Rowid.

        Each entry in most SQLite tables has a unique 64-bit signed integer key
        called the "rowid". This function returns the rowid of the most recent
        successful INSERT into the database from the database connection shown
        in the first argument.

        Args:
            db: Database connection handle.

        Returns:
            The rowid of the most recent INSERT, or 0 if no INSERTs have been performed.
        """
        return self._sqlite3_last_insert_rowid(db)

    def sqlite3_changes[conn_origin: MutOrigin, //](self, db: MutPointer[sqlite3_connection, conn_origin]) -> c_int:
        """Count The Number of Rows Modified.

        This function returns the number of rows modified, inserted or deleted
        by the most recently completed INSERT, UPDATE, or DELETE statement on
        the database connection specified in the first argument.

        Args:
            db: Database connection handle.

        Returns:
            Number of rows changed by the most recent INSERT, UPDATE, or DELETE.
        """
        return self._sqlite3_changes(db)

    def sqlite3_changes64[conn_origin: ImmOrigin, //](self, db: ImmPointer[sqlite3_connection, conn_origin]) -> Int64:
        """Count The Number of Rows Modified (64-bit).

        This function works the same as sqlite3_changes() except that it
        returns the count as a 64-bit signed integer. This routine can
        return accurate change counts even when more than 2 billion rows
        are modified.

        The sqlite3_changes64() function returns the number of rows modified,
        inserted or deleted by the most recently completed INSERT, UPDATE,
        or DELETE statement on the database connection specified in the
        first argument.

        Args:
            db: Database connection handle.

        Returns:
            Number of rows changed by the most recent INSERT, UPDATE, or DELETE
            as a 64-bit signed integer.
        """
        return self._sqlite3_changes64(db)

    def sqlite3_total_changes[
        conn_origin: MutOrigin, //
    ](self, db: MutPointer[sqlite3_connection, conn_origin]) -> c_int:
        """Count The Total Number of Rows Modified.

        This function returns the total number of rows inserted, modified or
        deleted by all INSERT, UPDATE or DELETE statements completed since
        the database connection was opened, including those executed as part
        of trigger programs.

        Changes made as part of foreign key actions are not counted separately,
        nor are changes made by executing individual SQL statements within
        a trigger program.

        Args:
            db: Database connection handle.

        Returns:
            Total number of rows changed since the database connection was opened.
        """
        return self._sqlite3_total_changes(db)

    def sqlite3_total_changes64[
        conn_origin: ImmOrigin, //
    ](self, db: ImmPointer[sqlite3_connection, conn_origin]) -> Int64:
        """Count The Total Number of Rows Modified (64-bit).

        This function works the same as sqlite3_total_changes() except that it
        returns the count as a 64-bit signed integer. This routine can return
        accurate change counts even when more than 2 billion rows have been
        modified in total.

        This function returns the total number of rows inserted, modified or
        deleted by all INSERT, UPDATE or DELETE statements completed since
        the database connection was opened, including those executed as part
        of trigger programs.

        Args:
            db: Database connection handle.

        Returns:
            Total number of rows changed since the database connection was opened
            as a 64-bit signed integer.
        """
        return self._sqlite3_total_changes64(db)

    def sqlite3_interrupt[conn_origin: MutOrigin, //](self, db: MutPointer[sqlite3_connection, conn_origin]):
        """Interrupt A Long-Running Query.

        This routine causes any pending database operation to abort and
        return at its earliest opportunity. This routine is typically
        called in response to a user action such as pressing "Cancel"
        or Ctrl+C where the user wants a long query operation to halt
        immediately.

        It is safe to call this routine from a thread different from the
        thread that is currently running the database operation. But it
        is not safe to call this routine with a database connection that
        is closed or might close before sqlite3_interrupt() returns.

        Args:
            db: Database connection handle.
        """
        self._sqlite3_interrupt(db)

    def sqlite3_is_interrupted[
        conn_origin: ImmOrigin, //
    ](self, db: ImmPointer[sqlite3_connection, conn_origin]) raises FunctionUnavailableError -> c_int:
        """Test To See If An Interrupt Is Pending.

        This routine returns 1 if sqlite3_interrupt() has been called
        on the database connection and the interrupt is still pending,
        or 0 otherwise. This routine does not clear the interrupt flag.

        This routine is intended to be called from within SQL functions
        or virtual table methods to check whether the current SQL statement
        should be interrupted.

        Args:
            db: Database connection handle.

        Returns:
            1 if an interrupt is pending, 0 otherwise.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_is_interrupted`.
        """
        if not self._sqlite3_is_interrupted:
            raise FunctionUnavailableError("sqlite3_is_interrupted")
        return self._sqlite3_is_interrupted.value()(db)

    def sqlite3_busy_handler[
        conn_origin: MutOrigin, arg_origin: MutOrigin, //
    ](
        self,
        db: MutPointer[sqlite3_connection, conn_origin],
        callback: BusyHandlerCallbackFn,
        arg: MutOpaquePointer[arg_origin],
    ) -> c_int:
        """Register A Callback To Handle SQLITE_BUSY Errors.

        This routine sets a callback function that might be invoked with the
        user data pointer, any time a table in a database is busy. The callback
        function can sleep, or take other action, to wait for the table to become
        available. If the busy callback returns 0, then no additional attempts
        are made to access the database and SQLITE_BUSY is returned.

        Parameters:
            arg_origin: The origin of the user data pointer passed to the callback.

        Args:
            db: Database connection handle.
            callback: Function to call when a table is busy.
            arg: User data pointer passed to callback.

        Returns:
            SQLITE_OK on success, or an error code on failure.
        """
        return self._sqlite3_busy_handler(db, callback, arg)

    def sqlite3_busy_timeout[
        conn_origin: MutOrigin, //
    ](self, db: MutPointer[sqlite3_connection, conn_origin], ms: c_int) -> c_int:
        """Set A Busy Timeout.

        This routine sets a busy handler that sleeps for a specified amount of
        time when a table is locked. The handler will sleep multiple times until
        at least "ms" milliseconds of sleeping have accumulated. After at least
        "ms" milliseconds of sleeping, the handler returns 0 which causes
        sqlite3_step() to return SQLITE_BUSY.

        Calling this routine with an argument less than or equal to zero turns
        off all busy handlers.

        Args:
            db: Database connection handle.
            ms: Maximum time to wait in milliseconds.

        Returns:
            SQLITE_OK on success, or an error code on failure.
        """
        return self._sqlite3_busy_timeout(db, ms)

    def sqlite3_malloc64(self, size: UInt64) -> Optional[MutExternalPointer[NoneType]]:
        """Memory Allocation Subsystem - 64-bit.

        This routine is like `sqlite3_malloc` except that it allocates memory
        with a 64-bit size argument. This routine is intended for use with
        large allocations that may exceed the 32-bit limit.

        Args:
            size: Number of bytes to allocate.

        Returns:
            Pointer to allocated memory, or None if allocation fails.
        """
        return self._sqlite3_malloc64(size)

    def sqlite3_free(self, ptr: MutExternalPointer[NoneType]):
        """Memory Deallocation.

        This routine releases memory previously returned by `sqlite3_malloc`,
        `sqlite3_malloc64`, `sqlite3_realloc`, or `sqlite3_realloc64`.
        Passing a NULL pointer to `sqlite3_free` is a harmless no-op.

        Args:
            ptr: Pointer to memory to free.
        """
        self._sqlite3_free(ptr)

    def sqlite3_msize(self, ptr: MutExternalPointer[NoneType]) -> UInt64:
        """Memory Size Of Allocation.

        This routine returns the number of bytes of memory that were allocated
        by `sqlite3_malloc`, `sqlite3_malloc64`, `sqlite3_realloc`, or
        `sqlite3_realloc64`. The size returned is always at least as large
        as the requested size but may be larger.

        Args:
            ptr: Pointer to allocated memory.

        Returns:
            Size of the allocation in bytes.
        """
        return self._sqlite3_msize(ptr)

    def sqlite3_set_authorizer[
        userdata_origin: MutOrigin,
        conn_origin: MutOrigin,
        //,
        auth_callback: AuthCallbackFn,
    ](
        self, db: MutPointer[sqlite3_connection, conn_origin], pUserData: Optional[MutOpaquePointer[userdata_origin]]
    ) raises FunctionUnavailableError -> c_int:
        """Compile-Time Authorization Callbacks.

        This routine registers an authorizer callback with a particular database
        connection. The authorizer callback is invoked as SQL statements are being
        compiled by `sqlite3_prepare` or its variants. At various points during
        the compilation process, the authorizer callback is invoked to see if the
        action being coded is allowed. The authorizer callback should return
        SQLITE_OK to allow the action, SQLITE_IGNORE to cause the entire SQL
        statement to be silently ignored, or SQLITE_DENY to cause the entire
        SQL statement to fail with an error.

        Params:
            auth_callback: Authorizer callback function.

        Args:
            db: Database connection handle.
            pUserData: User data pointer passed to callback.

        Returns:
            SQLITE_OK on success, or an error code on failure.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_set_authorizer`.
        """
        var user_data = Optional[Pointer[NoneType, userdata_origin]](pUserData.value()) if pUserData else None
        if not self._sqlite3_set_authorizer:
            raise FunctionUnavailableError("sqlite3_set_authorizer")
        return self._sqlite3_set_authorizer.value()(db, auth_callback, user_data)

    def sqlite3_remove_authorizer[
        conn_origin: MutOrigin, //
    ](self, db: MutPointer[sqlite3_connection, conn_origin]) raises FunctionUnavailableError -> c_int:
        """Compile-Time Authorization Callbacks.

        This routine registers an authorizer callback with a particular database
        connection. The authorizer callback is invoked as SQL statements are being
        compiled by `sqlite3_prepare` or its variants. At various points during
        the compilation process, the authorizer callback is invoked to see if the
        action being coded is allowed. The authorizer callback should return
        SQLITE_OK to allow the action, SQLITE_IGNORE to cause the entire SQL
        statement to be silently ignored, or SQLITE_DENY to cause the entire
        SQL statement to fail with an error.

        Returns:
            SQLITE_OK on success, or an error code on failure.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_set_authorizer`.
        """
        if not self._sqlite3_set_authorizer:
            raise FunctionUnavailableError("sqlite3_set_authorizer")
        return self._sqlite3_set_authorizer.value()(db, _NULL_PTR, _NULL_PTR)

    def sqlite3_trace[
        conn_origin: MutOrigin, arg_origin: MutOrigin, //
    ](
        self,
        db: MutPointer[sqlite3_connection, conn_origin],
        xTrace: TraceCallbackFn,
        pArg: MutOpaquePointer[arg_origin],
    ) raises FunctionUnavailableError -> Optional[MutExternalPointer[NoneType]]:
        """Deprecated SQL Trace Hook.

        This routine registers a callback function that is invoked at various
        times when an SQL statement is being run by `sqlite3_step`. The callback
        is passed a UTF-8 rendering of the SQL statement text as the statement
        first begins executing. This interface is deprecated; use `sqlite3_trace_v2`
        instead.

        Args:
            db: Database connection handle.
            xTrace: Trace callback function.
            pArg: User data pointer passed to callback.

        Returns:
            Previously registered user data pointer.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_trace`.
        """
        if not self._sqlite3_trace:
            raise FunctionUnavailableError("sqlite3_trace")
        return self._sqlite3_trace.value()(db, xTrace, pArg)

    def sqlite3_profile[
        conn_origin: MutOrigin, arg_origin: MutOrigin, //
    ](
        self,
        db: MutPointer[sqlite3_connection, conn_origin],
        xProfile: ProfileCallbackFn,
        pArg: MutOpaquePointer[arg_origin],
    ) raises FunctionUnavailableError -> Optional[MutExternalPointer[NoneType]]:
        """Deprecated SQL Profile Hook.

        This routine registers a callback function that is invoked as each SQL
        statement finishes. The profile callback contains the original SQL text
        and an estimate of wall-clock time of how long that statement took to run.
        This interface is deprecated; use sqlite3_trace_v2() instead.

        Args:
            db: Database connection handle.
            xProfile: Profile callback function.
            pArg: User data pointer passed to callback.

        Returns:
            Previously registered user data pointer.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_profile`.
        """
        if not self._sqlite3_profile:
            raise FunctionUnavailableError("sqlite3_profile")
        return self._sqlite3_profile.value()(db, xProfile, pArg)

    def sqlite3_trace_v2[
        conn_origin: MutOrigin, //
    ](
        self,
        db: MutPointer[sqlite3_connection, conn_origin],
        uMask: c_uint,
        xCallback: TraceV2CallbackFn,
        pCtx: Optional[MutExternalPointer[NoneType]],
    ) -> c_int:
        """SQL Trace Event Callbacks.

        This interface registers a callback function that is invoked to provide
        tracing and/or profiling information about the execution of SQL statements.
        The callback can be selectively enabled for different trace event types
        using the uMask parameter. This is the preferred interface for tracing
        and profiling, superseding sqlite3_trace() and sqlite3_profile().

        Args:
            db: Database connection handle.
            uMask: Bitmask of trace event types to monitor.
            xCallback: Trace callback function.
            pCtx: User data pointer passed to callback.

        Returns:
            SQLITE_OK on success, or an error code on failure.
        """
        return self._sqlite3_trace_v2(db, uMask, xCallback, pCtx)

    def sqlite3_progress_handler[
        conn_origin: MutOrigin, arg_origin: MutOrigin, //
    ](
        self,
        db: MutPointer[sqlite3_connection, conn_origin],
        nOps: c_int,
        xProgress: QueryProgressCallbackFn,
        pArg: MutOpaquePointer[arg_origin],
    ) raises FunctionUnavailableError:
        """Query Progress Callbacks.

        This routine registers a callback function that is invoked periodically
        during long running calls to sqlite3_step() for a statement on the
        database connection identified by the first argument. The progress
        callback is invoked once for every N virtual machine opcodes, where N
        is the second argument to this function. If the progress callback returns
        non-zero, the operation is interrupted.

        Args:
            db: Database connection handle.
            nOps: Invoke callback after this many virtual machine operations.
            xProgress: Progress callback function.
            pArg: User data pointer passed to callback.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_progress_handler`.
        """
        if not self._sqlite3_progress_handler:
            raise FunctionUnavailableError("sqlite3_progress_handler")
        self._sqlite3_progress_handler.value()(db, nOps, xProgress, pArg)

    def sqlite3_open_v2[
        conn_origin: MutOrigin, filename_origin: ImmOrigin, db_origin: MutOrigin, vfs_origin: ImmOrigin, //
    ](
        self,
        filename: ImmPointer[c_char, filename_origin],
        ppDb: MutPointer[Optional[MutPointer[sqlite3_connection, conn_origin]], db_origin],
        flags: c_int,
        zVfs: ImmPointer[c_char, vfs_origin],
    ) -> c_int:
        """Open A Database Connection with specified flags and VFS.

        This routine opens a connection to an SQLite database file and returns
        a database connection object. This is the preferred method for opening
        database connections as it allows specification of behavior flags and
        a custom VFS module.

        The flags parameter controls various aspects of database connection:
        - SQLITE_OPEN_READONLY: open read-only
        - SQLITE_OPEN_READWRITE: open for reading and writing
        - SQLITE_OPEN_CREATE: create database if it doesn't exist
        - SQLITE_OPEN_URI: interpret filename as URI
        - SQLITE_OPEN_MEMORY: open as in-memory database
        - SQLITE_OPEN_NOMUTEX: disable connection mutexing
        - SQLITE_OPEN_FULLMUTEX: enable connection mutexing
        - SQLITE_OPEN_SHAREDCACHE: enable shared cache mode
        - SQLITE_OPEN_PRIVATECACHE: disable shared cache mode

        Args:
            filename: Database filename (UTF-8 encoded).
            ppDb: OUT: SQLite db handle.
            flags: Behavior control flags.
            zVfs: Name of VFS module to use (None for default).

        Returns:
            SQLITE_OK on success, or an error code on failure.
        """
        return self._sqlite3_open_v2(
            filename,
            ppDb,
            flags,
            zVfs,
        )

    def sqlite3_open_v2[
        conn_origin: MutOrigin, filename_origin: ImmOrigin, db_origin: MutOrigin, //
    ](
        self,
        filename: ImmPointer[c_char, filename_origin],
        ppDb: MutPointer[Optional[MutPointer[sqlite3_connection, conn_origin]], db_origin],
        flags: c_int,
    ) -> c_int:
        """Open A Database Connection with specified flags. VFS is set to default by passing None.

        This routine opens a connection to an SQLite database file and returns
        a database connection object. This is the preferred method for opening
        database connections as it allows specification of behavior flags and
        a custom VFS module.

        The flags parameter controls various aspects of database connection:
        - SQLITE_OPEN_READONLY: open read-only
        - SQLITE_OPEN_READWRITE: open for reading and writing
        - SQLITE_OPEN_CREATE: create database if it doesn't exist
        - SQLITE_OPEN_URI: interpret filename as URI
        - SQLITE_OPEN_MEMORY: open as in-memory database
        - SQLITE_OPEN_NOMUTEX: disable connection mutexing
        - SQLITE_OPEN_FULLMUTEX: enable connection mutexing
        - SQLITE_OPEN_SHAREDCACHE: enable shared cache mode
        - SQLITE_OPEN_PRIVATECACHE: disable shared cache mode

        Args:
            filename: Database filename (UTF-8 encoded).
            ppDb: OUT: SQLite db handle.
            flags: Behavior control flags.

        Returns:
            SQLITE_OK on success, or an error code on failure.
        """
        return self._sqlite3_open_v2(
            filename,
            ppDb,
            flags,
            _NULL_C_STRING,
        )

    def sqlite3_errcode[conn_origin: ImmOrigin, //](self, db: ImmPointer[sqlite3_connection, conn_origin]) -> c_int:
        """Retrieve the most recent error code for a database connection.

        This function returns the numeric result code or extended result code
        for the most recent failed SQLite call associated with a database connection.
        If a prior API call failed but the most recent API call succeeded, this
        function returns SQLITE_OK.

        Args:
            db: Database connection handle.

        Returns:
            Most recent error code (SQLITE_OK if no error).
        """
        return self._sqlite3_errcode(db)

    def sqlite3_extended_errcode[
        conn_origin: ImmOrigin, //
    ](self, db: ImmPointer[sqlite3_connection, conn_origin]) -> c_int:
        """Retrieve the most recent extended error code for a database connection.

        This function returns the extended result code for the most recent
        failed SQLite call associated with a database connection. Extended
        result codes provide additional information about error conditions
        beyond the basic result codes.

        Args:
            db: Database connection handle.

        Returns:
            Most recent extended error code.
        """
        return self._sqlite3_extended_errcode(db)

    def sqlite3_errmsg[
        conn_origin: ImmOrigin, //
    ](self, db: ImmPointer[sqlite3_connection, conn_origin]) -> Optional[ImmExternalPointer[c_char]]:
        """Retrieve the English-language error message for the most recent error.

        This function returns a pointer to a UTF-8 encoded error message
        describing the most recent failed SQLite call associated with a
        database connection. The error string persists until the next
        SQLite call, at which point it may be overwritten.

        Args:
            db: Database connection handle.

        Returns:
            Pointer to UTF-8 encoded error message string.
        """
        return self._sqlite3_errmsg(db)

    def sqlite3_errstr(self, e: c_int) -> Optional[ImmExternalPointer[c_char]]:
        """Retrieve the English-language text for a result code.

        This function returns a pointer to a UTF-8 encoded string that
        describes the result code value passed in the argument. Unlike
        sqlite3_errmsg(), this function returns a generic description
        of the error code rather than information about a specific error
        that occurred in a database connection.

        Args:
            e: Result code value.

        Returns:
            Pointer to UTF-8 encoded descriptive text for the result code.
        """
        return self._sqlite3_errstr(e)

    def sqlite3_error_offset[
        conn_origin: MutOrigin, //
    ](self, db: MutPointer[sqlite3_connection, conn_origin]) raises FunctionUnavailableError -> c_int:
        """Get byte offset of SQL error.

        This function returns the byte offset into the SQL text of the most
        recent SQL statement that resulted in an error. The byte offset is
        measured from the beginning of the SQL statement and is zero-based.
        If there is no error, or if the error is not associated with a
        particular offset in the SQL text, this function returns -1.

        Args:
            db: Database connection handle.

        Returns:
            Byte offset of error in SQL text, or -1 if not applicable.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_error_offset`.
        """
        if not self._sqlite3_error_offset:
            raise FunctionUnavailableError("sqlite3_error_offset")
        return self._sqlite3_error_offset.value()(db)

    def sqlite3_limit[
        conn_origin: ImmOrigin, //
    ](self, db: ImmPointer[sqlite3_connection, conn_origin], id: c_int, newVal: c_int) -> c_int:
        """Set or retrieve run-time limits on database connection.

        This function allows applications to impose limits on various
        operations that can consume significant memory, time, or other
        resources. It can both set new limits and query current limits.

        Common limit categories include:
        - SQLITE_LIMIT_LENGTH: maximum length of strings or BLOB
        - SQLITE_LIMIT_SQL_LENGTH: maximum length of SQL statements
        - SQLITE_LIMIT_COLUMN: maximum number of columns in a table
        - SQLITE_LIMIT_EXPR_DEPTH: maximum depth of expression tree
        - SQLITE_LIMIT_COMPOUND_SELECT: maximum terms in compound SELECT
        - SQLITE_LIMIT_VDBE_OP: maximum number of VDBE opcodes
        - SQLITE_LIMIT_FUNCTION_ARG: maximum number of function arguments
        - SQLITE_LIMIT_ATTACHED: maximum number of attached databases
        - SQLITE_LIMIT_LIKE_PATTERN_LENGTH: maximum length of LIKE pattern
        - SQLITE_LIMIT_VARIABLE_NUMBER: maximum parameter index
        - SQLITE_LIMIT_TRIGGER_DEPTH: maximum trigger recursion depth
        - SQLITE_LIMIT_WORKER_THREADS: maximum number of worker threads

        Args:
            db: Database connection handle.
            id: Limit category identifier.
            newVal: New limit value (-1 to query current value without changing).

        Returns:
            Previous limit value.
        """
        return self._sqlite3_limit(db, id, newVal)

    def sqlite3_prepare_v2[
        sql_origin: ImmOrigin,
        stmt_origin: MutOrigin,
        tail_origin1: ImmOrigin,
        tail_origin2: MutOrigin,
        conn_origin: MutOrigin,
        //,
    ](
        self,
        db: MutPointer[sqlite3_connection, conn_origin],
        zSql: ImmPointer[c_char, sql_origin],
        nByte: c_int,
        ppStmt: MutPointer[MutExternalPointer[sqlite3_stmt], stmt_origin],
        pzTail: MutPointer[ImmPointer[c_char, tail_origin1], tail_origin2],
    ) -> c_int:
        """Compile an SQL statement into a prepared statement object (Version 2).

        This function compiles SQL text into a prepared statement object that
        can be executed using sqlite3_step() and other prepared statement APIs.
        This is the recommended version for most applications, as it provides
        better error handling and performance compared to the original
        sqlite3_prepare() function.

        Args:
            db: Database connection handle.
            zSql: UTF-8 encoded SQL statement text.
            nByte: Maximum length of zSql in bytes (or -1 for None-terminated).
            ppStmt: OUT: Compiled prepared statement object.
            pzTail: OUT: Pointer to unused portion of zSql (or None).

        Returns:
            SQLITE_OK on success, or an error code on failure.
        """
        return self._sqlite3_prepare_v2(db, zSql, nByte, ppStmt, pzTail)

    def sqlite3_prepare_v3[
        sql_origin: ImmOrigin, stmt_origin: MutOrigin, tail_origin: MutOrigin, conn_origin: MutOrigin, //
    ](
        self,
        db: MutPointer[sqlite3_connection, conn_origin],
        zSql: ImmPointer[c_char, sql_origin],
        nByte: c_int,
        prepFlags: c_uint,
        ppStmt: MutPointer[Optional[MutExternalPointer[sqlite3_stmt]], stmt_origin],
        pzTail: MutPointer[ImmPointer[c_char, sql_origin], tail_origin],
    ) -> c_int:
        """Compile an SQL statement into a prepared statement object (Version 3).

        This function is similar to sqlite3_prepare_v2() but adds a prepFlags
        parameter that provides additional control over the prepared statement.
        Flags can be used to enable or disable certain optimizations or behaviors.

        Common flags include:
        - SQLITE_PREPARE_PERSISTENT: Prepared statement is likely to be retained
          for a long time and should be optimized accordingly.
        - SQLITE_PREPARE_NORMALIZE: Return normalized SQL text.
        - SQLITE_PREPARE_NO_VTAB: Do not invoke virtual table xConnect methods.

        Args:
            db: Database connection handle.
            zSql: UTF-8 encoded SQL statement text.
            nByte: Maximum length of zSql in bytes (or -1 for None-terminated).
            prepFlags: Flags controlling statement preparation.
            ppStmt: OUT: Compiled prepared statement object.
            pzTail: OUT: Pointer to unused portion of zSql (or None).

        Returns:
            SQLITE_OK on success, or an error code on failure.
        """
        return self._sqlite3_prepare_v3(db, zSql, nByte, prepFlags, ppStmt, pzTail)

    def sqlite3_sql[
        stmt_origin: ImmOrigin, //
    ](self, pStmt: ImmPointer[sqlite3_stmt, stmt_origin]) -> Optional[ImmExternalPointer[c_char]]:
        """Retrieve the SQL text of a prepared statement.

        Returns a pointer to a copy of the UTF-8 SQL text used to create the
        prepared statement if that statement was compiled using sqlite3_prepare_v2()
        or its variants.

        Args:
            pStmt: Pointer to the prepared statement.

        Returns:
            Pointer to the SQL text used to create the statement.
        """
        return self._sqlite3_sql(pStmt)

    def sqlite3_expanded_sql[
        stmt_origin: ImmOrigin, //
    ](self, pStmt: ImmPointer[sqlite3_stmt, stmt_origin]) -> Optional[MutExternalPointer[c_char]]:
        """Retrieve SQL with bound parameters expanded.

        Returns a pointer to a UTF-8 string containing the SQL text of the
        prepared statement with bound parameters expanded inline. This is useful
        for debugging and logging purposes.

        Args:
            pStmt: Pointer to the prepared statement.

        Returns:
            Pointer to the expanded SQL text, or None if out of memory.
        """
        return self._sqlite3_expanded_sql(pStmt)

    def sqlite3_stmt_readonly[stmt_origin: ImmOrigin, //](self, pStmt: ImmPointer[sqlite3_stmt, stmt_origin]) -> c_int:
        """Determine if a prepared statement is read-only.

        Returns true (non-zero) if and only if the prepared statement makes
        no direct changes to the content of the database file. Note that
        application-defined SQL functions or virtual tables might change
        the database indirectly as a side effect.

        Args:
            pStmt: Pointer to the prepared statement.

        Returns:
            Non-zero if the statement is read-only, zero if it writes.
        """
        return self._sqlite3_stmt_readonly(pStmt)

    def sqlite3_stmt_isexplain[
        stmt_origin: ImmOrigin, //
    ](self, pStmt: ImmPointer[sqlite3_stmt, stmt_origin]) raises FunctionUnavailableError -> c_int:
        """Query The EXPLAIN Setting For A Prepared Statement.

        This routine returns 0 if the prepared statement is a normal statement,
        1 if it is an EXPLAIN statement, or 2 if it is an EXPLAIN QUERY PLAN
        statement. This information can be useful for logging and debugging purposes.

        Args:
            pStmt: Pointer to the prepared statement.

        Returns:
            0 for normal statement, 1 for EXPLAIN, 2 for EXPLAIN QUERY PLAN.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_stmt_isexplain`.
        """
        if not self._sqlite3_stmt_isexplain:
            raise FunctionUnavailableError("sqlite3_stmt_isexplain")
        return self._sqlite3_stmt_isexplain.value()(pStmt)

    def sqlite3_stmt_busy(self, pStmt: Optional[MutExternalPointer[sqlite3_stmt]]) -> c_int:
        """Determine If A Prepared Statement Has Been Reset.

        This interface returns true (non-zero) if the prepared statement has
        been stepped at least once using sqlite3_step() but has neither run
        to completion (returned SQLITE_DONE from sqlite3_step()) nor been
        reset using sqlite3_reset(). Returns false (zero) otherwise.

        Args:
            pStmt: Pointer to the prepared statement.

        Returns:
            Non-zero if the statement is busy, zero otherwise.
        """
        return self._sqlite3_stmt_busy(pStmt)

    def sqlite3_bind_blob64[
        value_origin: ImmOrigin, stmt_origin: MutOrigin, //
    ](
        self,
        pStmt: MutPointer[sqlite3_stmt, stmt_origin],
        idx: c_int,
        value: ImmOpaquePointer[value_origin],
        n: UInt64,
        destructor_callback: ResultDestructorFn,
    ) -> c_int:
        """Binding Values To Prepared Statements - BLOB (64-bit).

        This routine binds a BLOB value to a parameter in a prepared statement.
        The BLOB size is specified as a 64-bit value, allowing for very large
        BLOBs. The destructor_callback callback is invoked to dispose of the BLOB after
        SQLite is done with it.


        Args:
            pStmt: Prepared statement.
            idx: Index of the parameter (1-based).
            value: Pointer to BLOB data.
            n: Size of BLOB in bytes (64-bit).
            destructor_callback: Function to call when SQLite is done with the BLOB.

        Returns:
            SQLITE_OK on success, or an error code on failure.
        """
        return self._sqlite3_bind_blob64(pStmt, idx, value, n, destructor_callback)

    def sqlite3_bind_double[
        stmt_origin: MutOrigin, //
    ](self, pStmt: MutPointer[sqlite3_stmt, stmt_origin], idx: c_int, value: Float64) -> c_int:
        """Binding Values To Prepared Statements - REAL.

        This routine binds a floating point value to a parameter in a prepared statement.
        The parameter is identified by its index (1-based).

        Args:
            pStmt: Prepared statement.
            idx: Index of the parameter (1-based).
            value: The floating point value to bind.

        Returns:
            SQLITE_OK on success, or an error code on failure.
        """
        return self._sqlite3_bind_double(pStmt, idx, value)

    def sqlite3_bind_int64[
        stmt_origin: MutOrigin, //
    ](self, pStmt: MutPointer[sqlite3_stmt, stmt_origin], idx: c_int, value: Int64) -> c_int:
        """Binding Values To Prepared Statements - INTEGER (64-bit).

        This routine binds a 64-bit signed integer value to a parameter in a
        prepared statement. The parameter is identified by its index (1-based).

        Args:
            pStmt: Prepared statement.
            idx: Index of the parameter (1-based).
            value: The 64-bit integer value to bind.

        Returns:
            SQLITE_OK on success, or an error code on failure.
        """
        return self._sqlite3_bind_int64(pStmt, idx, value)

    def sqlite3_bind_null[
        stmt_origin: MutOrigin, //
    ](self, pStmt: MutPointer[sqlite3_stmt, stmt_origin], idx: c_int) -> c_int:
        """Binding Values To Prepared Statements - NULL.

        This routine binds a NULL value to a parameter in a prepared statement.
        The parameter is identified by its index (1-based).

        Args:
            pStmt: Prepared statement.
            idx: Index of the parameter (1-based).

        Returns:
            SQLITE_OK on success, or an error code on failure.
        """
        return self._sqlite3_bind_null(pStmt, idx)

    def sqlite3_bind_text64[
        value_origin: ImmOrigin, stmt_origin: MutOrigin, //
    ](
        self,
        pStmt: MutPointer[sqlite3_stmt, stmt_origin],
        idx: c_int,
        value: ImmPointer[c_char, value_origin],
        n: UInt64,
        encoding: c_uchar,
        destructor_callback: ResultDestructorFn,
    ) -> c_int:
        """Binding Values To Prepared Statements - TEXT (64-bit).

        This routine binds a text value to a parameter in a prepared statement.
        The text size is specified as a 64-bit value, allowing for very large
        text strings. The encoding parameter specifies the text encoding (UTF-8
        or UTF-16). The destructor_callback callback is invoked to dispose of the text
        after SQLite is done with it.

        Args:
            pStmt: Prepared statement.
            idx: Index of the parameter (1-based).
            value: Pointer to text data.
            n: Length of text in bytes (64-bit).
            encoding: Text encoding (SQLITE_UTF8 or SQLITE_UTF16).
            destructor_callback: Function to call when SQLite is done with the text.

        Returns:
            SQLITE_OK on success, or an error code on failure.
        """
        return self._sqlite3_bind_text64(pStmt, idx, value, n, destructor_callback, encoding)

    def sqlite3_bind_pointer[
        value_origin: MutOrigin, type_origin: ImmOrigin, stmt_origin: MutOrigin, //
    ](
        self,
        pStmt: MutPointer[sqlite3_stmt, stmt_origin],
        idx: c_int,
        value: MutOpaquePointer[value_origin],
        typeStr: ImmPointer[c_char, type_origin],
        destructor_callback: ResultDestructorFn,
    ) raises FunctionUnavailableError -> c_int:
        """Binding Values To Prepared Statements - Pointer.

        This routine binds a pointer value to a parameter in a prepared statement.
        The pointer is tagged with a type string for type safety. The destructor_callback
        callback is invoked to dispose of the pointer after SQLite is done with it.
        This is useful for passing application-specific data structures through
        SQL functions.

        Args:
            pStmt: Prepared statement.
            idx: Index of the parameter (1-based).
            value: Pointer value to bind.
            typeStr: Type identifier string for type safety.
            destructor_callback: Function to call when SQLite is done with the pointer.

        Returns:
            SQLITE_OK on success, or an error code on failure.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_bind_pointer`.
        """
        if not self._sqlite3_bind_pointer:
            raise FunctionUnavailableError("sqlite3_bind_pointer")
        return self._sqlite3_bind_pointer.value()(
            pStmt,
            idx,
            value,
            typeStr,
            destructor_callback,
        )

    def sqlite3_bind_zeroblob[
        stmt_origin: MutOrigin, //
    ](self, pStmt: MutPointer[sqlite3_stmt, stmt_origin], idx: c_int, n: c_int) -> c_int:
        """Binding Values To Prepared Statements - Zeroblob.

        This routine binds a BLOB filled with zeros to a parameter in a prepared
        statement. The BLOB can later be opened and written to using the
        incremental BLOB I/O routines. This is more efficient than binding a
        zero-filled BLOB directly.

        Args:
            pStmt: Prepared statement.
            idx: Index of the parameter (1-based).
            n: Size of the zeroblob in bytes.

        Returns:
            SQLITE_OK on success, or an error code on failure.
        """
        return self._sqlite3_bind_zeroblob(pStmt, idx, n)

    def sqlite3_bind_parameter_count[
        stmt_origin: ImmOrigin, //
    ](self, pStmt: ImmPointer[sqlite3_stmt, stmt_origin]) -> c_int:
        """Return the number of parameters in a prepared statement.

        This function returns the number of SQL parameters in the prepared
        statement. SQL parameters are tokens such as "?" or ":name" or "$var"
        that are used to substitute values at runtime.

        Args:
            pStmt: Pointer to the prepared statement.

        Returns:
            The number of SQL parameters in the prepared statement.
        """
        return self._sqlite3_bind_parameter_count(pStmt)

    def sqlite3_bind_parameter_name(
        self, pStmt: MutExternalPointer[sqlite3_stmt], idx: c_int
    ) -> Optional[ImmExternalPointer[c_char]]:
        """Name Of A Host Parameter.

        This routine returns a pointer to the name of the N-th SQL parameter
        in the prepared statement. SQL parameters of the form "?NNN" or ":AAA"
        or "@AAA" or "$AAA" have a name which is the string "?NNN" or ":AAA"
        or "@AAA" or "$AAA" respectively. Parameters of the form "?" without
        a following integer have no name and this routine returns None.

        Args:
            pStmt: Pointer to the prepared statement.
            idx: Index of the parameter (1-based).

        Returns:
            Pointer to parameter name, or None if no name or invalid index.
        """
        return self._sqlite3_bind_parameter_name(pStmt, idx)

    def sqlite3_bind_parameter_index[
        origin: ImmOrigin, stmt_origin: ImmOrigin, //
    ](self, pStmt: ImmPointer[sqlite3_stmt, stmt_origin], zName: ImmPointer[c_char, origin]) -> c_int:
        """Index Of A Parameter With A Given Name.

        This routine returns the index of an SQL parameter given its name.
        The index value returned is suitable for use as the second argument
        to sqlite3_bind_*(). A zero is returned if no matching parameter is found.

        Args:
            pStmt: Pointer to the prepared statement.
            zName: Name of the parameter to find.

        Returns:
            Index of the parameter (1-based), or 0 if not found.
        """
        return self._sqlite3_bind_parameter_index(pStmt, zName)

    def sqlite3_clear_bindings[stmt_origin: MutOrigin, //](self, pStmt: MutPointer[sqlite3_stmt, stmt_origin]) -> c_int:
        """Reset All Bindings On A Prepared Statement.

        Contrary to the intuition of many, sqlite3_reset() does not reset
        the bindings on a prepared statement. This routine resets all
        parameters to NULL.

        Args:
            pStmt: Prepared statement.

        Returns:
            SQLITE_OK on success, or an error code on failure.
        """
        return self._sqlite3_clear_bindings(pStmt)

    def sqlite3_column_count[stmt_origin: ImmOrigin, //](self, pStmt: ImmPointer[sqlite3_stmt, stmt_origin]) -> c_int:
        """Return the number of columns in a result set.

        This function returns the number of columns in the result set returned
        by the prepared statement. This value does not change from one execution
        of the prepared statement to the next.

        Args:
            pStmt: Pointer to the prepared statement.

        Returns:
            The number of columns in the result set.
        """
        return self._sqlite3_column_count(pStmt)

    def sqlite3_column_name[
        stmt_origin: ImmOrigin, //
    ](self, pStmt: ImmPointer[sqlite3_stmt, stmt_origin], N: c_int) -> Optional[ImmExternalPointer[c_char]]:
        """Column Names In A Result Set.

        This routine returns the name assigned to a particular column in the
        result set of a SELECT statement. The name of a column is either the
        value assigned by the "AS" clause, or the name of the column in the
        table if no AS clause is used.

        Args:
            pStmt: Pointer to the prepared statement.
            N: Index of the column (0-based).

        Returns:
            Pointer to the column name.
        """
        return self._sqlite3_column_name(pStmt, N)

    def sqlite3_column_database_name(
        self, pStmt: Optional[MutExternalPointer[sqlite3_stmt]], idx: c_int
    ) raises FunctionUnavailableError -> Optional[ImmExternalPointer[c_char]]:
        """Source Of Data In A Query Result.

        This routine returns the name of the database that is the origin of a
        particular result column in a SELECT statement. This routine requires
        that SQLite be compiled with the SQLITE_ENABLE_COLUMN_METADATA
        preprocessor symbol.

        Args:
            pStmt: Pointer to the prepared statement.
            idx: Index of the column (0-based).

        Returns:
            Pointer to the database name.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_column_database_name`.
        """
        if not self._sqlite3_column_database_name:
            raise FunctionUnavailableError("sqlite3_column_database_name")
        return self._sqlite3_column_database_name.value()(pStmt, idx)

    def sqlite3_column_table_name(
        self, pStmt: Optional[MutExternalPointer[sqlite3_stmt]], idx: c_int
    ) raises FunctionUnavailableError -> Optional[ImmExternalPointer[c_char]]:
        """Source Of Data In A Query Result.

        This routine returns the name of the table that is the origin of a
        particular result column in a SELECT statement. This routine requires
        that SQLite be compiled with the SQLITE_ENABLE_COLUMN_METADATA
        preprocessor symbol.

        If the Nth column returned by the statement is an expression or subquery
        and is not a column value, then the function returns None.

        Args:
            pStmt: Pointer to the prepared statement.
            idx: Index of the column (0-based).

        Returns:
            Pointer to the table name or None if the column is an expression or subquery.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_column_table_name`.
        """
        if not self._sqlite3_column_table_name:
            raise FunctionUnavailableError("sqlite3_column_table_name")
        return self._sqlite3_column_table_name.value()(pStmt, idx)

    def sqlite3_column_origin_name(
        self, pStmt: Optional[MutExternalPointer[sqlite3_stmt]], idx: c_int
    ) raises FunctionUnavailableError -> Optional[ImmExternalPointer[c_char]]:
        """Source Of Data In A Query Result.

        This routine returns the name of the table column that is the origin
        of a particular result column in a SELECT statement. This routine
        requires that SQLite be compiled with the SQLITE_ENABLE_COLUMN_METADATA
        preprocessor symbol.

        If the Nth column returned by the statement is an expression or subquery
        and is not a column value, then the function returns None.

        Args:
            pStmt: Pointer to the prepared statement.
            idx: Index of the column (0-based).

        Returns:
            Pointer to the origin column name or None if the column is an expression or subquery.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_column_origin_name`.
        """
        if not self._sqlite3_column_origin_name:
            raise FunctionUnavailableError("sqlite3_column_origin_name")
        return self._sqlite3_column_origin_name.value()(pStmt, idx)

    def sqlite3_column_decltype(
        self, pStmt: MutExternalPointer[sqlite3_stmt], idx: c_int
    ) raises FunctionUnavailableError -> Optional[ImmExternalPointer[c_char]]:
        """Declared Datatype Of A Query Result.

        This routine returns the declared datatype of a result column. The
        returned string is UTF-8 encoded and is the datatype declaration as
        it appears in the CREATE TABLE statement. For example, in the database
        schema "CREATE TABLE t1(c1 VARIANT)", the declared type of column c1
        is "VARIANT". If the Nth column of the result set is an expression or subquery,
        then a NULL pointer is returned. The returned string is always UTF-8 encoded.

        Args:
            pStmt: Pointer to the prepared statement.
            idx: Index of the column (0-based).

        Returns:
            Pointer to the declared datatype string, or None if the column is an expression or subquery.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_column_decltype`.
        """
        if not self._sqlite3_column_decltype:
            raise FunctionUnavailableError("sqlite3_column_decltype")
        return self._sqlite3_column_decltype.value()(pStmt, idx)

    def sqlite3_step[stmt_origin: MutOrigin, //](self, pStmt: MutPointer[sqlite3_stmt, stmt_origin]) -> c_int:
        """Execute a prepared statement.

        This function is used to evaluate a prepared statement that has been
        previously prepared with sqlite3_prepare_v2() or one of its variants.

        The statement is executed until a row of data is ready, a call to
        sqlite3_finalize() is made, or an error occurs. When a row is ready,
        this function returns SQLITE_ROW. When the statement has been completely
        executed or an error occurs, it returns SQLITE_DONE or an error code.

        Args:
            pStmt: Pointer to the prepared statement to execute.

        Returns:
            SQLITE_ROW if a row is ready, SQLITE_DONE if execution is complete,
            or an error code if an error occurred.
        """
        return self._sqlite3_step(pStmt)

    def sqlite3_column_blob[
        stmt_origin: ImmOrigin, //
    ](self, pStmt: ImmPointer[sqlite3_stmt, stmt_origin], iCol: c_int) -> Optional[ImmExternalPointer[NoneType]]:
        """Result Values From A Query - BLOB.

        These routines return information about a single column of the current
        result row of a query. This routine returns the value of the specified
        column as a BLOB (Binary Large OBject).

        Args:
            pStmt: Prepared statement being evaluated.
            iCol: Index of the column (leftmost column is 0).

        Returns:
            Pointer to the BLOB data, or None if the column is NULL.
        """
        return self._sqlite3_column_blob(pStmt, iCol)

    def sqlite3_column_double[
        stmt_origin: ImmOrigin, //
    ](self, pStmt: ImmPointer[sqlite3_stmt, stmt_origin], iCol: c_int) -> Float64:
        """Result Values From A Query - REAL.

        This routine returns the value of the specified column as a floating
        point number (double precision). If the column contains a NULL value
        or cannot be converted to a floating point number, it returns 0.0.

        Args:
            pStmt: Prepared statement being evaluated.
            iCol: Index of the column (leftmost column is 0).

        Returns:
            The column value as a double precision floating point number.
        """
        return self._sqlite3_column_double(pStmt, iCol)

    def sqlite3_column_int64[
        stmt_origin: ImmOrigin, //
    ](self, pStmt: ImmPointer[sqlite3_stmt, stmt_origin], iCol: c_int) -> Int64:
        """Result Values From A Query - INTEGER (64-bit).

        This routine returns the value of the specified column as a 64-bit
        signed integer. If the column contains a NULL value or cannot be
        converted to an integer, it returns 0.

        Args:
            pStmt: Prepared statement being evaluated.
            iCol: Index of the column (leftmost column is 0).

        Returns:
            The column value as a 64-bit signed integer.
        """
        return self._sqlite3_column_int64(pStmt, iCol)

    def sqlite3_column_text[
        stmt_origin: ImmOrigin, //
    ](self, pStmt: ImmPointer[sqlite3_stmt, stmt_origin], iCol: c_int) -> Optional[ImmExternalPointer[c_uchar]]:
        """Retrieve column data as UTF-8 text.

        This function returns the value of the specified column as a UTF-8
        encoded string. The column is specified by its index (0-based) in
        the result set.

        Args:
            pStmt: Pointer to the prepared statement.
            iCol: Index of the column (0-based).

        Returns:
            Pointer to the UTF-8 encoded text value of the column.
        """
        return self._sqlite3_column_text(pStmt, iCol)

    def sqlite3_column_value(
        self, pStmt: Optional[MutExternalPointer[sqlite3_stmt]], iCol: c_int
    ) -> Optional[MutExternalPointer[sqlite3_value]]:
        """Result Values From A Query - Unprotected sqlite3_value.

        This routine returns the sqlite3_value object for the specified column.
        The returned value is unprotected, meaning it is only valid until the
        next call to sqlite3_step() or sqlite3_reset(). Use sqlite3_value_*()
        functions to extract information from the returned value.

        Args:
            pStmt: Prepared statement being evaluated.
            iCol: Index of the column (leftmost column is 0).

        Returns:
            Pointer to the sqlite3_value object for the column or None if the column is out of range or an OOM error occurs.
        """
        return self._sqlite3_column_value(pStmt, iCol)

    def sqlite3_column_bytes[
        stmt_origin: ImmOrigin, //
    ](self, pStmt: ImmPointer[sqlite3_stmt, stmt_origin], iCol: c_int) -> c_int:
        """Size Of A BLOB Or TEXT Result In Bytes.

        This routine returns the number of bytes in a BLOB or TEXT result.
        For BLOBs, this is the exact size. For TEXT, this is the number of
        bytes in the UTF-8 encoding. This routine must be called after
        sqlite3_column_blob() or sqlite3_column_text().

        Args:
            pStmt: Prepared statement being evaluated.
            iCol: Index of the column (leftmost column is 0).

        Returns:
            Number of bytes in the BLOB or TEXT value or 0 if the column is NULL.
        """
        return self._sqlite3_column_bytes(pStmt, iCol)

    def sqlite3_column_type[
        stmt_origin: ImmOrigin, //
    ](self, pStmt: ImmPointer[sqlite3_stmt, stmt_origin], iCol: c_int) -> c_int:
        """Datatype Code For The Initial Data Type Of A Result Column.

        This routine returns one of SQLITE_INTEGER, SQLITE_FLOAT, SQLITE_TEXT,
        SQLITE_BLOB, or SQLITE_NULL, indicating the datatype of the result
        column. The return value is only meaningful if no automatic type
        conversions have been performed.

        Args:
            pStmt: Prepared statement being evaluated.
            iCol: Index of the column (leftmost column is 0).

        Returns:
            Datatype code (SQLITE_INTEGER, SQLITE_FLOAT, SQLITE_TEXT, SQLITE_BLOB, or SQLITE_NULL).
        """
        return self._sqlite3_column_type(pStmt, iCol)

    def sqlite3_finalize[stmt_origin: MutOrigin, //](self, pStmt: MutPointer[sqlite3_stmt, stmt_origin]) -> c_int:
        """Finalize a prepared statement.

        This function is used to delete a prepared statement. If the most recent
        evaluation of the statement was successful, then sqlite3_finalize() returns
        SQLITE_OK. If the most recent evaluation failed, then sqlite3_finalize()
        returns the appropriate error code.

        Args:
            pStmt: Pointer to the prepared statement to finalize.

        Returns:
            SQLITE_OK on success, or an error code if the statement failed.
        """
        return self._sqlite3_finalize(pStmt)

    def sqlite3_reset[stmt_origin: MutOrigin, //](self, pStmt: MutPointer[sqlite3_stmt, stmt_origin]) -> c_int:
        """Reset a prepared statement.

        This function resets a prepared statement back to its initial state,
        ready to be re-executed. Any SQL statement variables that had values
        bound to them using the sqlite3_bind_*() functions retain their values.
        Use sqlite3_clear_bindings() to reset the bindings.

        Args:
            pStmt: Pointer to the prepared statement to reset.

        Returns:
            SQLITE_OK on success, or an error code if an error occurred during
            the most recent evaluation of the statement.
        """
        return self._sqlite3_reset(pStmt)

    def sqlite3_remove_function[
        conn_origin: MutOrigin, fn_name_origin: ImmOrigin, //
    ](
        self,
        db: MutPointer[sqlite3_connection, conn_origin],
        zFunctionName: ImmPointer[c_char, fn_name_origin],
        nArg: c_int,
    ) -> c_int:
        """Create Or Redefine SQL Functions.

        This function is used to add SQL functions or aggregates or to redefine
        the behavior of existing SQL functions or aggregates. The function
        registers scalar or aggregate functions with a database connection.

        Args:
            db: Database connection handle.
            zFunctionName: Name of the function to create.
            nArg: Number of arguments the function accepts (-1 for variable).

        Returns:
            SQLITE_OK on success, or an error code on failure.
        """
        var eTextRep = c_int(0)
        return self._sqlite3_create_function_v2(
            db,
            zFunctionName,
            nArg,
            eTextRep,
            _NULL_PTR,
            _NULL_PTR,
            _NULL_PTR,
            _NULL_PTR,
            _NULL_PTR,
        )

    def sqlite3_create_scalar_function[
        conn_origin: MutOrigin, fn_name_origin: ImmOrigin, //
    ](
        self,
        db: MutPointer[sqlite3_connection, conn_origin],
        zFunctionName: ImmPointer[c_char, fn_name_origin],
        nArg: c_int,
        eTextRep: c_int,
        pApp: Optional[MutExternalPointer[NoneType]],
        xFunc: ScalarFnCallback,
        xDestroy: Optional[ResultDestructorFn],
    ) -> c_int:
        """Adds a scalar SQL function or redefines the behavior of an existing scalar SQL function.

        Args:
            db: Database connection handle.
            zFunctionName: Name of the function to create.
            nArg: Number of arguments the function accepts (-1 for variable).
            eTextRep: Text encoding and other flags (SQLITE_UTF8, etc.).
            pApp: User data pointer passed to function callbacks, or `None` for NULL.
            xFunc: Scalar function implementation.
            xDestroy: Destructor SQLite calls on `pApp` when the function is deleted, or `None` for NULL.

        Returns:
            SQLITE_OK on success, or an error code on failure.
        """
        # `pApp` passes through as is, since `None` is represented as NULL. The
        # destructor is unwrapped instead of relying on `Optional`'s layout for a
        # function type.
        if xDestroy:
            return self._sqlite3_create_function_v2(
                db,
                zFunctionName,
                nArg,
                eTextRep,
                pApp,
                xFunc,
                _NULL_PTR,
                _NULL_PTR,
                xDestroy.value(),
            )
        return self._sqlite3_create_function_v2(
            db,
            zFunctionName,
            nArg,
            eTextRep,
            pApp,
            xFunc,
            _NULL_PTR,
            _NULL_PTR,
            _NULL_PTR,
        )

    def sqlite3_create_aggregate_function[
        conn_origin: MutOrigin, fn_name_origin: ImmOrigin, //
    ](
        self,
        db: MutPointer[sqlite3_connection, conn_origin],
        zFunctionName: ImmPointer[c_char, fn_name_origin],
        nArg: c_int,
        eTextRep: c_int,
        pApp: Optional[MutExternalPointer[NoneType]],
        xStep: AggStepCallback,
        xFinal: AggFinalCallback,
        xDestroy: Optional[ResultDestructorFn],
    ) -> c_int:
        """Adds an aggregate SQL function or redefines the behavior of an existing aggregate SQL function.

        Args:
            db: Database connection handle.
            zFunctionName: Name of the function to create.
            nArg: Number of arguments the function accepts (-1 for variable).
            eTextRep: Text encoding and other flags (SQLITE_UTF8, etc.).
            pApp: User data pointer passed to function callbacks, or `None` for NULL.
            xStep: Aggregate step function.
            xFinal: Aggregate finalization function.
            xDestroy: Destructor SQLite calls on `pApp` when the function is deleted, or `None` for NULL.

        Returns:
            SQLITE_OK on success, or an error code on failure.
        """
        # See `sqlite3_create_scalar_function` for why `xDestroy` is unwrapped.
        if xDestroy:
            return self._sqlite3_create_function_v2(
                db, zFunctionName, nArg, eTextRep, pApp, _NULL_PTR, xStep, xFinal, xDestroy.value()
            )
        return self._sqlite3_create_function_v2(
            db, zFunctionName, nArg, eTextRep, pApp, _NULL_PTR, xStep, xFinal, _NULL_PTR
        )

    def sqlite3_create_window_function[
        conn_origin: MutOrigin, fn_name_origin: ImmOrigin, //
    ](
        self,
        db: MutPointer[sqlite3_connection, conn_origin],
        zFunctionName: ImmPointer[c_char, fn_name_origin],
        nArg: c_int,
        eTextRep: c_int,
        pApp: Optional[MutExternalPointer[NoneType]],
        xStep: AggStepCallback,
        xFinal: AggFinalCallback,
        xValue: WindowValueCallback,
        xInverse: WindowInverseCallback,
        xDestroy: Optional[ResultDestructorFn],
    ) raises FunctionUnavailableError -> c_int:
        """Adds a window aggregate SQL function or redefines the behavior of an existing window aggregate SQL function.

        Args:
            db: Database connection handle.
            zFunctionName: Name of the function to create.
            nArg: Number of arguments the function accepts (-1 for variable).
            eTextRep: Text encoding and other flags (SQLITE_UTF8, etc.).
            pApp: User data pointer passed to function callbacks, or `None` for NULL.
            xStep: Aggregate step function.
            xFinal: Aggregate finalization function.
            xValue: Window function value callback.
            xInverse: Window function inverse callback.
            xDestroy: Destructor SQLite calls on `pApp` when the function is deleted, or `None` for NULL.

        Returns:
            SQLITE_OK on success, or an error code on failure.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_create_window_function`.
        """
        if not self._sqlite3_create_window_function:
            raise FunctionUnavailableError("sqlite3_create_window_function")
        # See `sqlite3_create_scalar_function` for why `xDestroy` is unwrapped.
        if xDestroy:
            return self._sqlite3_create_window_function.value()(
                db, zFunctionName, nArg, eTextRep, pApp, xStep, xFinal, xValue, xInverse, xDestroy.value()
            )
        return self._sqlite3_create_window_function.value()(
            db, zFunctionName, nArg, eTextRep, pApp, xStep, xFinal, xValue, xInverse, _NULL_PTR
        )

    def sqlite3_aggregate_count(
        self, ctx: MutExternalPointer[sqlite3_context]
    ) raises FunctionUnavailableError -> c_int:
        """Number Of Rows In An Aggregate Context (Deprecated).

        This function returns the number of times that the step function of
        an aggregate has been called. This function is deprecated and may
        be removed in a future release of SQLite.

        Args:
            ctx: SQL function context.

        Returns:
            Number of times the aggregate step function has been called.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_aggregate_count`.
        """
        if not self._sqlite3_aggregate_count:
            raise FunctionUnavailableError("sqlite3_aggregate_count")
        return self._sqlite3_aggregate_count.value()(ctx)

    def sqlite3_expired(self, pStmt: MutExternalPointer[sqlite3_stmt]) raises FunctionUnavailableError -> c_int:
        """Determine If A Prepared Statement Is Expired (Deprecated).

        This function was used to determine if a prepared statement had been
        expired and needed to be reprepared. It is deprecated and always
        returns 0.

        Args:
            pStmt: Prepared statement handle.

        Returns:
            Always returns 0.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_expired`.
        """
        if not self._sqlite3_expired:
            raise FunctionUnavailableError("sqlite3_expired")
        return self._sqlite3_expired.value()(pStmt)

    def sqlite3_transfer_bindings(
        self, fromStmt: MutExternalPointer[sqlite3_stmt], toStmt: MutExternalPointer[sqlite3_stmt]
    ) raises FunctionUnavailableError -> c_int:
        """Transfer Bindings From One Statement To Another (Deprecated).

        This function was used to transfer bindings from one prepared statement
        to another. It is deprecated and may be removed in a future release.

        Args:
            fromStmt: Source statement handle.
            toStmt: Destination statement handle.

        Returns:
            SQLITE_OK on success, or an error code on failure.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_transfer_bindings`.
        """
        if not self._sqlite3_transfer_bindings:
            raise FunctionUnavailableError("sqlite3_transfer_bindings")
        return self._sqlite3_transfer_bindings.value()(fromStmt, toStmt)

    def sqlite3_global_recover(self) raises FunctionUnavailableError -> c_int:
        """Attempt To Free Heap Memory (Deprecated).

        This function was used to attempt to recover from allocation failures.
        It is deprecated and may be removed in a future release. It always
        returns SQLITE_OK and does nothing.

        Returns:
            Always returns SQLITE_OK.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_global_recover`.
        """
        if not self._sqlite3_global_recover:
            raise FunctionUnavailableError("sqlite3_global_recover")
        return self._sqlite3_global_recover.value()()

    def sqlite3_thread_cleanup(self):
        """Clean Up Thread-Local Storage (Deprecated).

        This function was used to clean up thread-local storage for SQLite.
        It is deprecated and does nothing in modern versions of SQLite.
        """
        if self._sqlite3_thread_cleanup:
            self._sqlite3_thread_cleanup.value()()

    def sqlite3_memory_alarm[
        origin: MutOrigin, //
    ](
        self,
        callback: MemoryAlarmCallbackFn,
        arg: MutPointer[NoneType, origin],
        n: Int64,
    ) raises FunctionUnavailableError -> c_int:
        """Register A Callback For Memory Allocation Events (Deprecated).

        This function was used to register a callback that would be invoked
        when memory usage exceeded a threshold. It is deprecated and may be
        removed in a future release.

        Args:
            callback: Callback function to invoke.
            arg: User data pointer passed to callback.
            n: Memory threshold in bytes.

        Returns:
            SQLITE_OK on success, or an error code on failure.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_memory_alarm`.
        """
        if not self._sqlite3_memory_alarm:
            raise FunctionUnavailableError("sqlite3_memory_alarm")
        return self._sqlite3_memory_alarm.value()(callback, arg, n)

    def sqlite3_value_blob(self, value: MutExternalPointer[sqlite3_value]) -> Optional[ImmExternalPointer[NoneType]]:
        """Obtaining SQL Values - BLOB.

        This routine extracts a BLOB value from an sqlite3_value object.
        These routines are used to extract type, size, and content information
        from sqlite3_value objects that are passed as parameters to
        application-defined SQL functions.

        Args:
            value: Pointer to the sqlite3_value object.

        Returns:
            Pointer to the BLOB data or None if the value is not a BLOB or an OOM error occurred.
        """
        return self._sqlite3_value_blob(value)

    def sqlite3_value_double(self, value: MutExternalPointer[sqlite3_value]) -> Float64:
        """Obtaining SQL Values - REAL.

        This routine extracts a floating point value from an sqlite3_value object.

        Args:
            value: Pointer to the sqlite3_value object.

        Returns:
            The value as a double precision floating point number.
        """
        return self._sqlite3_value_double(value)

    def sqlite3_value_int64(self, value: MutExternalPointer[sqlite3_value]) -> Int64:
        """Obtaining SQL Values - INTEGER (64-bit).

        This routine extracts a 64-bit signed integer value from an sqlite3_value object.

        Args:
            value: Pointer to the sqlite3_value object.

        Returns:
            The value as a 64-bit signed integer.
        """
        return self._sqlite3_value_int64(value)

    def sqlite3_value_pointer[
        origin: ImmOrigin, //
    ](
        self, value: MutExternalPointer[sqlite3_value], typeStr: ImmPointer[c_char, origin]
    ) raises FunctionUnavailableError -> Optional[MutExternalPointer[NoneType]]:
        """Obtaining SQL Values - Pointer.

        This routine extracts a pointer value from an sqlite3_value object.
        The pointer is type-checked using the provided type string. Returns
        NULL if the value is not a pointer or if the type string doesn't match.

        Args:
            value: Pointer to the sqlite3_value object.
            typeStr: Type identifier string for type safety.

        Returns:
            The pointer value, or None if not a matching pointer type.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_value_pointer`.
        """
        if not self._sqlite3_value_pointer:
            raise FunctionUnavailableError("sqlite3_value_pointer")
        return self._sqlite3_value_pointer.value()(value, typeStr.unsafe_origin_cast[ImmUntrackedOrigin]())

    def sqlite3_value_text(self, value: MutExternalPointer[sqlite3_value]) -> Optional[ImmExternalPointer[c_uchar]]:
        """Obtaining SQL Values - TEXT.

        This routine extracts a UTF-8 text value from an sqlite3_value object.

        Args:
            value: Pointer to the sqlite3_value object.

        Returns:
            Pointer to the UTF-8 encoded text or None if the value is not text or an OOM error occurred.
        """
        return self._sqlite3_value_text(value)

    def sqlite3_value_bytes(self, value: MutExternalPointer[sqlite3_value]) -> c_int:
        """Size Of A BLOB Or TEXT Value In Bytes.

        This routine returns the number of bytes in a BLOB or TEXT value.

        Args:
            value: Pointer to the sqlite3_value object.

        Returns:
            Number of bytes in the value.
        """
        return self._sqlite3_value_bytes(value)

    def sqlite3_value_type(self, value: MutExternalPointer[sqlite3_value]) -> c_int:
        """Datatype Code For An sqlite3_value.

        This routine returns one of SQLITE_INTEGER, SQLITE_FLOAT, SQLITE_TEXT,
        SQLITE_BLOB, or SQLITE_NULL, indicating the datatype of the value.

        Args:
            value: Pointer to the sqlite3_value object.

        Returns:
            Datatype code.
        """
        return self._sqlite3_value_type(value)

    def sqlite3_value_nochange(self, value: MutExternalPointer[sqlite3_value]) raises FunctionUnavailableError -> c_int:
        """Detect Unchanged Columns In An UPDATE.

        This routine returns true if and only if the column corresponding to
        the sqlite3_value is unchanged in an UPDATE operation. This is used
        within update hooks to determine which columns were actually modified.

        Args:
            value: Pointer to the sqlite3_value object.

        Returns:
            Non-zero if the column is unchanged, zero otherwise.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_value_nochange`.
        """
        if not self._sqlite3_value_nochange:
            raise FunctionUnavailableError("sqlite3_value_nochange")
        return self._sqlite3_value_nochange.value()(value)

    def sqlite3_value_subtype(self, value: MutExternalPointer[sqlite3_value]) raises FunctionUnavailableError -> c_uint:
        """Finding The Subtype Of SQL Values.

        This routine returns the subtype for an application-defined SQL function
        argument. The subtype information can be used to pass a limited amount
        of context from one SQL function to another.

        Args:
            value: Pointer to the sqlite3_value object.

        Returns:
            The subtype value, or 0 if no subtype is set.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_value_subtype`.
        """
        if not self._sqlite3_value_subtype:
            raise FunctionUnavailableError("sqlite3_value_subtype")
        return self._sqlite3_value_subtype.value()(value)

    def sqlite3_aggregate_context[
        ctx_origin: MutOrigin, //
    ](self, ctx: MutPointer[sqlite3_context, ctx_origin], nBytes: c_int) -> Optional[MutExternalPointer[NoneType]]:
        """Aggregate Function Context.

        This routine returns a pointer to memory that is unique to the aggregate
        SQL function currently being executed. On the first call, SQLite allocates
        nBytes of memory, zeroes it out, and returns a pointer to it. On subsequent
        calls, the same pointer is returned. This memory is automatically freed
        when the aggregate function finishes.

        This routine is used by aggregate functions to maintain state information
        across multiple invocations of the step function.

        Args:
            ctx: SQL function context pointer.
            nBytes: Number of bytes of memory to allocate on first call.

        Returns:
            Pointer to aggregate context memory, or None if allocation fails.
        """
        return self._sqlite3_aggregate_context(ctx, nBytes)

    def sqlite3_user_data[
        ctx_origin: ImmOrigin, //
    ](self, ctx: ImmPointer[sqlite3_context, ctx_origin]) -> Optional[MutExternalPointer[NoneType]]:
        """User Data For Functions.

        This routine returns a copy of the pointer that was the pUserData parameter
        (the 5th parameter) of the sqlite3_create_function() or
        sqlite3_create_function16() routine that originally registered the
        application defined function.

        This routine can be used to retrieve user-specific data that was passed
        when the SQL function was created.

        Args:
            ctx: SQL function context pointer.

        Returns:
            User data pointer that was passed during function creation, or None if no user data was set.
        """
        return self._sqlite3_user_data(ctx)

    def sqlite3_context_db_handle[
        ctx_origin: MutOrigin, //
    ](self, ctx: MutPointer[sqlite3_context, ctx_origin]) -> Optional[MutExternalPointer[sqlite3_connection]]:
        """Database Connection For Functions.

        This routine returns a copy of the pointer to the database connection
        (the 1st parameter) of the `sqlite3_create_function` or
        `sqlite3_create_function16` routine that originally registered the
        application defined function.

        Args:
            ctx: SQL function context pointer.

        Returns:
            Database connection handle or None if the context is invalid.
        """
        return self._sqlite3_context_db_handle(ctx)

    def sqlite3_get_auxdata[
        ctx_origin: ImmOrigin, //
    ](self, ctx: ImmPointer[sqlite3_context, ctx_origin], N: c_int) -> Optional[MutExternalPointer[NoneType]]:
        """Function Auxiliary Data.

        This routine returns a pointer to metadata that was previously saved
        by sqlite3_set_auxdata() for the N-th argument of the function. If no
        metadata has been set for that argument, this routine returns NULL.

        Auxiliary data is useful for caching information between multiple
        invocations of the same SQL function within a single statement.

        Args:
            ctx: SQL function context pointer.
            N: Argument index (0-based).

        Returns:
            Auxiliary data pointer, or None if none was set.
        """
        return self._sqlite3_get_auxdata(ctx, N)

    def sqlite3_set_auxdata[
        data_origin: MutOrigin, ctx_origin: MutOrigin, //
    ](
        self,
        ctx: MutPointer[sqlite3_context, ctx_origin],
        N: c_int,
        data: MutOpaquePointer[data_origin],
        destructor_callback: ResultDestructorFn,
    ):
        """Function Auxiliary Data.

        This routine saves metadata (auxiliary data) for the N-th argument of
        the SQL function. The metadata can be retrieved later using
        sqlite3_get_auxdata(). The destructor_callback callback is invoked when the
        metadata is no longer needed.

        This is useful for caching expensive computations or parsed data
        structures that can be reused across multiple function calls.

        Args:
            ctx: SQL function context pointer.
            N: Argument index (0-based).
            data: Pointer to auxiliary data to save.
            destructor_callback: Function to call when data should be freed.
        """
        self._sqlite3_set_auxdata(ctx, N, data, destructor_callback)

    def sqlite3_result_blob64[
        origin: ImmOrigin, ctx_origin: MutOrigin, //
    ](
        self,
        ctx: MutPointer[sqlite3_context, ctx_origin],
        value: ImmOpaquePointer[origin],
        n: UInt64,
        destructor_callback: ResultDestructorFn,
    ):
        """Setting The Result Of An SQL Function - BLOB (64-bit).

        This routine sets the result of an application-defined SQL function to
        be a BLOB value. The size is specified as a 64-bit value, allowing for
        very large BLOBs. The destructor_callback callback is invoked to dispose of the
        BLOB after SQLite is done with it.

        Args:
            ctx: SQL function context pointer.
            value: Pointer to BLOB data.
            n: Size of BLOB in bytes (64-bit).
            destructor_callback: Function to call when SQLite is done with the BLOB.
        """
        self._sqlite3_result_blob64(ctx, value, n, destructor_callback)

    def sqlite3_result_double[
        ctx_origin: MutOrigin, //
    ](self, ctx: MutPointer[sqlite3_context, ctx_origin], value: Float64):
        """Setting The Result Of An SQL Function - REAL.

        This routine sets the result of an application-defined SQL function to
        be a floating point value.

        Args:
            ctx: SQL function context pointer.
            value: The floating point value to return.
        """
        self._sqlite3_result_double(ctx, value)

    def sqlite3_result_error[
        origin: ImmOrigin, ctx_origin: MutOrigin, //
    ](self, ctx: MutPointer[sqlite3_context, ctx_origin], msg: ImmPointer[c_char, origin], n: c_int):
        """Setting The Result Of An SQL Function - Error.

        This routine causes the SQL function to terminate with an error. The
        error message is copied into memory obtained from sqlite3_malloc() so
        the original error message string can be deallocated after this routine
        returns.

        Args:
            ctx: SQL function context pointer.
            msg: Error message text (UTF-8).
            n: Length of error message in bytes, or -1 for None-terminated.
        """
        self._sqlite3_result_error(ctx, msg, n)

    def sqlite3_result_error_toobig[ctx_origin: MutOrigin, //](self, ctx: MutPointer[sqlite3_context, ctx_origin]):
        """Setting The Result Of An SQL Function - SQLITE_TOOBIG Error.

        This routine causes the SQL function to terminate with the error code
        SQLITE_TOOBIG, indicating that a string or BLOB is too large.

        Args:
            ctx: SQL function context pointer.
        """
        self._sqlite3_result_error_toobig(ctx)

    def sqlite3_result_error_nomem[ctx_origin: MutOrigin, //](self, ctx: MutPointer[sqlite3_context, ctx_origin]):
        """Setting The Result Of An SQL Function - SQLITE_NOMEM Error.

        This routine causes the SQL function to terminate with the error code
        SQLITE_NOMEM, indicating an out-of-memory condition.

        Args:
            ctx: SQL function context pointer.
        """
        self._sqlite3_result_error_nomem(ctx)

    def sqlite3_result_error_code[
        ctx_origin: MutOrigin, //
    ](self, ctx: MutPointer[sqlite3_context, ctx_origin], code: c_int):
        """Setting The Result Of An SQL Function - Error Code.

        This routine changes the error code returned by the SQL function. By
        default, functions return SQLITE_ERROR, but this can be changed to any
        valid error code using this function.

        Args:
            ctx: SQL function context pointer.
            code: Error code to return (e.g., SQLITE_CONSTRAINT, SQLITE_BUSY).
        """
        self._sqlite3_result_error_code(ctx, code)

    def sqlite3_result_int64[
        ctx_origin: MutOrigin, //
    ](self, ctx: MutPointer[sqlite3_context, ctx_origin], value: Int64):
        """Setting The Result Of An SQL Function - INTEGER (64-bit).

        This routine sets the result of an application-defined SQL function to
        be a 64-bit signed integer value.

        Args:
            ctx: SQL function context pointer.
            value: The 64-bit integer value to return.
        """
        self._sqlite3_result_int64(ctx, value)

    def sqlite3_result_null[ctx_origin: MutOrigin, //](self, ctx: MutPointer[sqlite3_context, ctx_origin]):
        """Setting The Result Of An SQL Function - NULL.

        This routine sets the result of an application-defined SQL function to
        be NULL.

        Args:
            ctx: SQL function context pointer.
        """
        self._sqlite3_result_null(ctx)

    def sqlite3_result_text64[
        ctx_origin: MutOrigin, value_origin: ImmOrigin, //
    ](
        self,
        ctx: MutPointer[sqlite3_context, ctx_origin],
        value: ImmPointer[c_char, value_origin],
        n: UInt64,
        encoding: c_uchar,
        destructor_callback: ResultDestructorFn,
    ):
        """Setting The Result Of An SQL Function - TEXT (64-bit).

        This routine sets the result of an application-defined SQL function to
        be a text value. The text size is specified as a 64-bit value, allowing
        for very large text strings. The encoding parameter specifies the text
        encoding (UTF-8 or UTF-16). The destructor_callback callback is invoked to
        dispose of the text after SQLite is done with it.

        Params:
            destructor_callback: Function to call when SQLite is done with the text.

        Args:
            ctx: SQL function context pointer.
            value: Pointer to text data.
            n: Length of text in bytes (64-bit).
            encoding: Text encoding (SQLITE_UTF8 or SQLITE_UTF16).
            destructor_callback: Function to call when SQLite is done with the text.
        """
        self._sqlite3_result_text64(ctx, value, n, destructor_callback, encoding)

    def sqlite3_result_value[
        ctx_origin: MutOrigin, //
    ](self, ctx: MutPointer[sqlite3_context, ctx_origin], value: MutExternalPointer[sqlite3_value]):
        """Setting The Result Of An SQL Function - Value Copy.

        This routine sets the result of an application-defined SQL function to
        be a copy of the value object passed as the second argument. This is
        useful for passing through values from arguments to results without
        type conversion.

        Args:
            ctx: SQL function context pointer.
            value: Value object to copy as the result.
        """
        self._sqlite3_result_value(ctx, value)

    def sqlite3_result_pointer[
        ctx_origin: MutOrigin, ptr_origin: MutOrigin, type_origin: ImmOrigin, //
    ](
        self,
        ctx: MutPointer[sqlite3_context, ctx_origin],
        ptr: MutOpaquePointer[ptr_origin],
        typeStr: ImmPointer[c_char, type_origin],
        destructor_callback: ResultDestructorFn,
    ) raises FunctionUnavailableError:
        """Setting The Result Of An SQL Function - Pointer.

        This routine sets the result of an application-defined SQL function to
        be a pointer value. The pointer is tagged with a type string for type
        safety. The destructor_callback callback is invoked to dispose of the pointer
        after SQLite is done with it.

        Args:
            ctx: SQL function context pointer.
            ptr: Pointer value to return.
            typeStr: Type identifier string for type safety.
            destructor_callback: Function to call when SQLite is done with the pointer.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_result_pointer`.
        """
        if not self._sqlite3_result_pointer:
            raise FunctionUnavailableError("sqlite3_result_pointer")
        self._sqlite3_result_pointer.value()(
            ctx,
            ptr,
            typeStr,
            destructor_callback,
        )

    def sqlite3_result_zeroblob[
        ctx_origin: MutOrigin, //
    ](self, ctx: MutPointer[sqlite3_context, ctx_origin], n: c_int):
        """Setting The Result Of An SQL Function - Zeroblob.

        This routine sets the result of an application-defined SQL function to
        be a BLOB filled with zeros. The BLOB can later be opened and written
        to using the incremental BLOB I/O routines.

        Args:
            ctx: SQL function context pointer.
            n: Size of the zeroblob in bytes.
        """
        self._sqlite3_result_zeroblob(ctx, n)

    def sqlite3_result_subtype[
        ctx_origin: MutOrigin, //
    ](self, ctx: MutPointer[sqlite3_context, ctx_origin], subtype: c_uint) raises FunctionUnavailableError:
        """Setting The Subtype Of An SQL Function Result.

        This routine sets the subtype of the result value of an application-defined
        SQL function. The subtype information can be used to pass a limited amount
        of context from one SQL function to another.

        Args:
            ctx: SQL function context pointer.
            subtype: Subtype value to set (application-defined).

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_result_subtype`.
        """
        if not self._sqlite3_result_subtype:
            raise FunctionUnavailableError("sqlite3_result_subtype")
        self._sqlite3_result_subtype.value()(ctx, subtype)

    def sqlite3_create_collation_v2[
        name_origin: ImmOrigin, arg_origin: MutOrigin, conn_origin: MutOrigin, //
    ](
        self,
        db: MutPointer[sqlite3_connection, conn_origin],
        zName: ImmPointer[c_char, name_origin],
        eTextRep: c_int,
        pArg: MutOpaquePointer[arg_origin],
        xCompare: CollationCompareCallbackFn,
        destructor_callback: ResultDestructorFn,
    ) -> c_int:
        """Define New Collating Sequences.

        This routine adds, removes, or modifies a collating sequence. The
        collating sequence is named by zName and must be specified using UTF-8,
        UTF-16LE, or UTF-16BE encoding. The eTextRep parameter specifies the
        encoding and determines which strings the comparison function will receive.

        The xCompare callback performs the actual comparison. The destructor_callback callback
        is invoked when the collating sequence is deleted, allowing cleanup of
        any resources.

        Args:
            db: Database connection handle.
            zName: Name of the collating sequence.
            eTextRep: Text encoding (SQLITE_UTF8, SQLITE_UTF16LE, or SQLITE_UTF16BE).
            pArg: User data pointer passed to xCompare callback.
            xCompare: Comparison function callback.
            destructor_callback: Destructor for pArg when collation is deleted.

        Returns:
            SQLITE_OK on success, or an error code on failure.
        """
        return self._sqlite3_create_collation_v2(
            db,
            zName,
            eTextRep,
            pArg,
            xCompare,
            destructor_callback,
        )

    def sqlite3_collation_needed[
        conn_origin: MutOrigin, //
    ](
        self,
        db: MutPointer[sqlite3_connection, conn_origin],
        pArg: Optional[MutExternalPointer[NoneType]],
        callback: Optional[MutExternalPointer[CollationNeededCallbackFn]],
    ) -> c_int:
        """Collation Needed Callbacks.

        This routine registers a callback function that is invoked whenever an
        unknown collating sequence is encountered. The callback can then create
        the required collating sequence using sqlite3_create_collation(). This
        allows applications to provide collating sequences on demand rather than
        pre-registering all possible collations.

        Args:
            db: Database connection handle.
            pArg: User data pointer passed to callback.
            callback: Function to call when an unknown collation is needed.

        Returns:
            SQLITE_OK on success, or an error code on failure.
        """
        return self._sqlite3_collation_needed(db, pArg, callback)

    def sqlite3_soft_heap_limit(self, n: c_int) raises FunctionUnavailableError -> c_int:
        """Deprecated Soft Heap Limit.

        This routine is deprecated. Use sqlite3_soft_heap_limit64() instead.
        This routine sets a soft limit on the amount of heap memory that may
        be allocated by SQLite.

        Args:
            n: Soft heap limit in bytes.

        Returns:
            Previous soft heap limit.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_soft_heap_limit`.
        """
        if not self._sqlite3_soft_heap_limit:
            raise FunctionUnavailableError("sqlite3_soft_heap_limit")
        return self._sqlite3_soft_heap_limit.value()(n)

    def sqlite3_soft_heap_limit64(self, n: Int64) -> Int64:
        """Impose A Limit On Heap Size.

        This routine sets and/or queries the soft limit on the amount of heap
        memory that may be allocated by SQLite. SQLite strives to keep heap
        memory below the soft limit by reducing the number of pages held in
        the page cache. If n is negative, then the soft heap limit is disabled.

        Args:
            n: New soft heap limit in bytes (-1 to disable, 0 to query only).

        Returns:
            Previous soft heap limit.
        """
        return self._sqlite3_soft_heap_limit64(n)

    def sqlite3_stmt_status[
        stmt_origin: ImmOrigin, //
    ](self, pStmt: ImmPointer[sqlite3_stmt, stmt_origin], op: c_int, resetFlg: c_int) -> c_int:
        """Prepared Statement Status.

        This routine is used to retrieve runtime status information about a
        prepared statement. The op parameter determines which status counter to
        retrieve. Common counters include:
        - SQLITE_STMTSTATUS_FULLSCAN_STEP: Number of fullscan steps
        - SQLITE_STMTSTATUS_SORT: Number of sort operations
        - SQLITE_STMTSTATUS_AUTOINDEX: Number of automatic indexes created
        - SQLITE_STMTSTATUS_VM_STEP: Number of virtual machine steps

        Args:
            pStmt: Pointer to the prepared statement.
            op: Status counter to retrieve.
            resetFlg: If non-zero, reset the counter after reading.

        Returns:
            Current value of the requested status counter.
        """
        return self._sqlite3_stmt_status(pStmt, op, resetFlg)

    def sqlite3_table_column_metadata[
        db_origin: ImmOrigin,
        table_origin: ImmOrigin,
        column_origin: ImmOrigin,
        type_origin: ImmOrigin,
        type_ptr_origin: MutOrigin,
        col_seq_origin: ImmOrigin,
        col_seq_ptr_origin: MutOrigin,
        null_origin: MutOrigin,
        pk_origin: MutOrigin,
        auto_origin: MutOrigin,
        conn_origin: MutOrigin,
        //,
    ](
        self,
        db: MutPointer[sqlite3_connection, conn_origin],
        zDbName: Optional[Pointer[c_char, db_origin]],
        zTableName: Pointer[c_char, table_origin],
        zColumnName: Optional[Pointer[c_char, column_origin]],
        pzDataType: MutPointer[Optional[Pointer[c_char, type_origin]], type_ptr_origin],
        pzCollSeq: MutPointer[Optional[Pointer[c_char, col_seq_origin]], col_seq_ptr_origin],
        pNotNull: Optional[Pointer[c_int, null_origin]],
        pPrimaryKey: Optional[Pointer[c_int, pk_origin]],
        pAutoinc: Optional[Pointer[c_int, auto_origin]],
    ) raises FunctionUnavailableError -> c_int:
        """Extract Metadata About A Column Of A Table.

        This routine returns metadata about a specific column of a specific table
        in a database. The returned information includes the data type, collating
        sequence, whether the column can be NULL, whether it is part of the primary
        key, and whether it is autoincrement.

        This routine requires that SQLite be compiled with the
        SQLITE_ENABLE_COLUMN_METADATA preprocessor symbol.

        Args:
            db: Database connection handle.
            zDbName: Database name (e.g., "main", "temp").
            zTableName: Table name.
            zColumnName: Column name.
            pzDataType: OUT: Data type name.
            pzCollSeq: OUT: Collation sequence name.
            pNotNull: OUT: True if column has NOT NULL constraint.
            pPrimaryKey: OUT: True if column is part of primary key.
            pAutoinc: OUT: True if column is AUTOINCREMENT.

        Returns:
            SQLITE_OK on success, or an error code on failure.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_table_column_metadata`.
        """
        if not self._sqlite3_table_column_metadata:
            raise FunctionUnavailableError("sqlite3_table_column_metadata")
        return self._sqlite3_table_column_metadata.value()(
            db, zDbName, zTableName, zColumnName, pzDataType, pzCollSeq, pNotNull, pPrimaryKey, pAutoinc
        )

    def sqlite3_load_extension[
        conn_origin: MutOrigin, file_origin: ImmOrigin, proc_origin: ImmOrigin, err_msg_origin: MutOrigin, //
    ](
        self,
        db: MutPointer[sqlite3_connection, conn_origin],
        zFile: ImmPointer[c_char, file_origin],
        zProc: Optional[ImmPointer[c_char, proc_origin]],
        pzErrMsg: MutPointer[Optional[MutExternalPointer[c_char]], err_msg_origin],
    ) raises FunctionUnavailableError -> c_int:
        """Load An Extension.

        This routine attempts to load an SQLite extension library from the file
        named by zFile. If zProc is not NULL, it is the name of the entry point
        to use for loading the extension. If zProc is NULL, SQLite uses a default
        entry point name. If an error occurs, an error message is returned via
        pzErrMsg (which must be freed using sqlite3_free()).

        Extension loading must be enabled using sqlite3_enable_load_extension()
        before this function can be called.

        Args:
            db: Database connection handle.
            zFile: Path to the extension library file.
            zProc: Entry point name (NULL for default).
            pzErrMsg: OUT: Error message pointer (must be freed with sqlite3_free).

        Returns:
            SQLITE_OK on success, or an error code on failure.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_load_extension`.
        """
        # return self._fn_sqlite3_load_extension(db, zFile, zProc, pzErrMsg)
        if not self._sqlite3_load_extension:
            raise FunctionUnavailableError("sqlite3_load_extension")
        return self._sqlite3_load_extension.value()(db, zFile, zProc, pzErrMsg)

    def sqlite3_enable_load_extension[
        conn_origin: MutOrigin, //
    ](self, db: MutPointer[sqlite3_connection, conn_origin], onoff: c_int) raises FunctionUnavailableError -> c_int:
        """Enable Or Disable Extension Loading.

        This routine enables or disables the sqlite3_load_extension() interface.
        Extension loading is off by default for security reasons. An application
        must explicitly enable extension loading before extensions can be loaded.

        Args:
            db: Database connection handle.
            onoff: 1 to enable extension loading, 0 to disable.

        Returns:
            SQLITE_OK on success, or an error code on failure.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_enable_load_extension`.
        """
        if not self._sqlite3_enable_load_extension:
            raise FunctionUnavailableError("sqlite3_enable_load_extension")
        return self._sqlite3_enable_load_extension.value()(db, onoff)

    def sqlite3_get_autocommit[
        conn_origin: ImmOrigin, //
    ](self, db: ImmPointer[sqlite3_connection, conn_origin]) -> c_int:
        """Test For Auto-Commit Mode.

        This routine returns non-zero if the database connection is in
        autocommit mode. Autocommit mode is on by default. Autocommit mode
        is disabled by a BEGIN statement and re-enabled by a COMMIT or ROLLBACK.

        Args:
            db: Database connection handle.

        Returns:
            Non-zero if in autocommit mode, zero otherwise.
        """
        return self._sqlite3_get_autocommit(db)

    def sqlite3_db_handle(
        self, pStmt: MutExternalPointer[sqlite3_stmt]
    ) -> Optional[MutExternalPointer[sqlite3_connection]]:
        """Find The Database Handle Of A Prepared Statement.

        This routine returns the database connection pointer that was used to
        create the prepared statement using sqlite3_prepare_v2() or its variants.

        Args:
            pStmt: Pointer to the prepared statement.

        Returns:
            Database connection handle that owns the statement, or None if the statement is invalid.
        """
        return self._sqlite3_db_handle(pStmt)

    def sqlite3_db_name[
        conn_origin: MutOrigin, //
    ](self, db: MutPointer[sqlite3_connection, conn_origin], N: c_int) -> Optional[ImmExternalPointer[c_char]]:
        """Return The Schema Name For A Database.

        This routine returns the schema name for the N-th database on the
        database connection. The main database file has index 0, the temp
        database has index 1. Additional databases (attached via ATTACH)
        have indices starting at 2.

        Args:
            db: Database connection handle.
            N: Database index (0 for main, 1 for temp, 2+ for attached).

        Returns:
            Pointer to the schema name, or None if N is out of range.
        """
        return self._sqlite3_db_name(db, N)

    def sqlite3_db_filename[
        origin: ImmOrigin, conn_origin: ImmOrigin, //
    ](self, db: ImmPointer[sqlite3_connection, conn_origin], zDbName: ImmPointer[c_char, origin]) -> Optional[
        ImmExternalPointer[c_char]
    ]:
        """Return The Filename For A Database.

        This routine returns the filename for the database schema specified
        by zDbName. The filename is returned as UTF-8. If the schema does
        not exist or if it is an in-memory or temporary database, this
        routine returns NULL or an empty string.

        Args:
            db: Database connection handle.
            zDbName: Name of the database schema.

        Returns:
            Pointer to the filename, or None if not found or an empty string if the database is in-memory or temporary.
        """
        return self._sqlite3_db_filename(db, zDbName)

    def sqlite3_db_readonly[
        origin: ImmOrigin, conn_origin: ImmOrigin, //
    ](self, db: ImmPointer[sqlite3_connection, conn_origin], zDbName: ImmPointer[c_char, origin]) -> c_int:
        """Determine If A Database Is Read-Only.

        This routine returns 1 if the database is read-only, 0 if it is
        read-write, or -1 if the zDbName is not the name of a database on
        connection db.

        Args:
            db: Database connection handle.
            zDbName: Name of the database schema to check.

        Returns:
            1 if read-only, 0 if read-write, -1 if not found.
        """
        return self._sqlite3_db_readonly(db, zDbName)

    def sqlite3_txn_state[
        conn_origin: ImmOrigin, schema_origin: ImmOrigin, //
    ](
        self, db: ImmPointer[sqlite3_connection, conn_origin], zSchema: Optional[ImmPointer[c_char, schema_origin]]
    ) raises FunctionUnavailableError -> c_int:
        """Determine The Transaction State Of A Database.

        This routine returns the current transaction state of schema zSchema
        in database connection db. The return value is one of:
        - SQLITE_TXN_NONE: No transaction is currently active
        - SQLITE_TXN_READ: A read transaction is active
        - SQLITE_TXN_WRITE: A write transaction is active

        Args:
            db: Database connection handle.
            zSchema: Name of the schema to query (NULL for main database).

        Returns:
            The transaction state code.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_txn_state`.
        """
        if not self._sqlite3_txn_state:
            raise FunctionUnavailableError("sqlite3_txn_state")
        return self._sqlite3_txn_state.value()(db, zSchema)

    def sqlite3_next_stmt[
        conn_origin: ImmOrigin, //
    ](
        self, pDb: ImmPointer[sqlite3_connection, conn_origin], pStmt: Optional[MutExternalPointer[sqlite3_stmt]]
    ) -> Optional[MutExternalPointer[sqlite3_stmt]]:
        """Find The Next Prepared Statement.

        This interface returns a pointer to the next prepared statement after
        pStmt associated with database connection pDb. If pStmt is NULL then
        this interface returns a pointer to the first prepared statement
        associated with the database connection. Returns NULL if there are
        no (more) prepared statements.

        Args:
            pDb: Database connection handle.
            pStmt: Current statement pointer (NULL to get first statement).

        Returns:
            Pointer to next prepared statement, or None if none.
        """
        return self._sqlite3_next_stmt(pDb, pStmt)

    def sqlite3_update_hook[
        conn_origin: MutOrigin, //
    ](
        self,
        db: MutPointer[sqlite3_connection, conn_origin],
        xCallback: Optional[MutExternalPointer[UpdateHookCallbackFn]],
        pArg: Optional[MutExternalPointer[NoneType]],
    ):
        """Data Change Notification Callbacks.

        This routine registers a callback function with the database connection
        that is invoked whenever a row is updated, inserted, or deleted in a
        rowid table. The callback is invoked before the change is committed.
        The callback receives the operation type (INSERT, UPDATE, or DELETE),
        database name, table name, and rowid of the affected row.

        Passing `None` for `xCallback` unregisters any existing update hook.

        Args:
            db: Database connection handle.
            xCallback: Callback function to invoke on data changes, or `None` to clear.
            pArg: User data pointer passed to callback, or `None`.
        """
        self._sqlite3_update_hook(db, xCallback, pArg)

    def sqlite3_preupdate_hook[
        conn_origin: MutOrigin, //
    ](
        self,
        db: MutPointer[sqlite3_connection, conn_origin],
        xPreUpdate: Optional[MutExternalPointer[PreupdateHookCallbackFn]],
        pArg: Optional[MutExternalPointer[NoneType]],
    ) raises FunctionUnavailableError:
        """The pre-update hook.

        Registers a callback that is invoked before each row is inserted, updated, or deleted,
        in rowid and WITHOUT ROWID tables alike. Only available when SQLite is compiled with
        `SQLITE_ENABLE_PREUPDATE_HOOK`. Passing `None` for `xPreUpdate` unregisters the hook.

        Args:
            db: Database connection handle.
            xPreUpdate: Callback invoked before each change, or `None` to clear.
            pArg: User data pointer passed to the callback, or `None`.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_preupdate_hook`.
        """
        if not self._sqlite3_preupdate_hook:
            raise FunctionUnavailableError("sqlite3_preupdate_hook")
        _ = self._sqlite3_preupdate_hook.value()(db, xPreUpdate, pArg)

    def sqlite3_preupdate_old[
        conn_origin: MutOrigin, value_origin: MutOrigin, //
    ](
        self,
        db: MutPointer[sqlite3_connection, conn_origin],
        iCol: c_int,
        ppValue: MutPointer[MutExternalPointer[sqlite3_value], value_origin],
    ) raises FunctionUnavailableError -> c_int:
        """Reads a column of the row as it was before the change, from inside a pre-update callback.

        Only valid for SQLITE_UPDATE and SQLITE_DELETE changes.

        Args:
            db: Database connection handle.
            iCol: The column index.
            ppValue: OUT: The column value.

        Returns:
            SQLITE_OK on success, or an error code on failure.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_preupdate_old`.
        """
        if not self._sqlite3_preupdate_old:
            raise FunctionUnavailableError("sqlite3_preupdate_old")
        return self._sqlite3_preupdate_old.value()(db, iCol, ppValue)

    def sqlite3_preupdate_new[
        conn_origin: MutOrigin, value_origin: MutOrigin, //
    ](
        self,
        db: MutPointer[sqlite3_connection, conn_origin],
        iCol: c_int,
        ppValue: MutPointer[MutExternalPointer[sqlite3_value], value_origin],
    ) raises FunctionUnavailableError -> c_int:
        """Reads a column of the row as it will be after the change, from inside a pre-update callback.

        Only valid for SQLITE_INSERT and SQLITE_UPDATE changes.

        Args:
            db: Database connection handle.
            iCol: The column index.
            ppValue: OUT: The column value.

        Returns:
            SQLITE_OK on success, or an error code on failure.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_preupdate_new`.
        """
        if not self._sqlite3_preupdate_new:
            raise FunctionUnavailableError("sqlite3_preupdate_new")
        return self._sqlite3_preupdate_new.value()(db, iCol, ppValue)

    def sqlite3_preupdate_count[
        conn_origin: MutOrigin, //
    ](self, db: MutPointer[sqlite3_connection, conn_origin]) raises FunctionUnavailableError -> c_int:
        """Returns the number of columns in the row being changed, from inside a pre-update callback.

        Args:
            db: Database connection handle.

        Returns:
            The number of columns.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_preupdate_count`.
        """
        if not self._sqlite3_preupdate_count:
            raise FunctionUnavailableError("sqlite3_preupdate_count")
        return self._sqlite3_preupdate_count.value()(db)

    def sqlite3_preupdate_depth[
        conn_origin: MutOrigin, //
    ](self, db: MutPointer[sqlite3_connection, conn_origin]) raises FunctionUnavailableError -> c_int:
        """Returns the trigger depth of the change, from inside a pre-update callback.

        0 for a change made directly by a statement, 1 for a change made by a trigger it fired,
        and so on.

        Args:
            db: Database connection handle.

        Returns:
            The trigger depth.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_preupdate_depth`.
        """
        if not self._sqlite3_preupdate_depth:
            raise FunctionUnavailableError("sqlite3_preupdate_depth")
        return self._sqlite3_preupdate_depth.value()(db)

    def sqlite3_preupdate_blobwrite[
        conn_origin: MutOrigin, //
    ](self, db: MutPointer[sqlite3_connection, conn_origin]) raises FunctionUnavailableError -> c_int:
        """Returns the column being written by `sqlite3_blob_write()`, from inside a pre-update callback.

        Args:
            db: Database connection handle.

        Returns:
            The index of the column being written, or -1 if the change was not made through
            `sqlite3_blob_write()`.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_preupdate_blobwrite`.
        """
        if not self._sqlite3_preupdate_blobwrite:
            raise FunctionUnavailableError("sqlite3_preupdate_blobwrite")
        return self._sqlite3_preupdate_blobwrite.value()(db)

    def sqlite3session_create[
        conn_origin: MutOrigin, zDb_origin: ImmOrigin, ppSession_origin: MutOrigin, //
    ](
        self,
        db: MutPointer[sqlite3_connection, conn_origin],
        zDb: ImmPointer[c_char, zDb_origin],
        ppSession: MutPointer[Optional[MutExternalPointer[sqlite3_session]], ppSession_origin],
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
        if not self._sqlite3session_create:
            raise FunctionUnavailableError("sqlite3session_create")
        return self._sqlite3session_create.value()(db, zDb, ppSession)

    def sqlite3session_delete(
        self,
        pSession: MutExternalPointer[sqlite3_session],
    ) raises FunctionUnavailableError:
        """Delete a session object.

        Args:
            pSession: The session object.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3session_delete`.
        """
        if not self._sqlite3session_delete:
            raise FunctionUnavailableError("sqlite3session_delete")
        _ = self._sqlite3session_delete.value()(pSession)

    def sqlite3session_attach(
        self,
        pSession: MutExternalPointer[sqlite3_session],
        zTab: Optional[ImmExternalPointer[c_char]],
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
        if not self._sqlite3session_attach:
            raise FunctionUnavailableError("sqlite3session_attach")
        return self._sqlite3session_attach.value()(pSession, zTab)

    def sqlite3session_enable(
        self,
        pSession: MutExternalPointer[sqlite3_session],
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
        if not self._sqlite3session_enable:
            raise FunctionUnavailableError("sqlite3session_enable")
        return self._sqlite3session_enable.value()(pSession, bEnable)

    def sqlite3session_indirect(
        self,
        pSession: MutExternalPointer[sqlite3_session],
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
        if not self._sqlite3session_indirect:
            raise FunctionUnavailableError("sqlite3session_indirect")
        return self._sqlite3session_indirect.value()(pSession, bIndirect)

    def sqlite3session_isempty(
        self,
        pSession: MutExternalPointer[sqlite3_session],
    ) raises FunctionUnavailableError -> c_int:
        """Test whether a session has recorded any changes.

        Args:
            pSession: The session object.

        Returns:
            Non-zero if the session has recorded no changes.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3session_isempty`.
        """
        if not self._sqlite3session_isempty:
            raise FunctionUnavailableError("sqlite3session_isempty")
        return self._sqlite3session_isempty.value()(pSession)

    def sqlite3session_changeset[
        pnChangeSet_origin: MutOrigin, ppChangeSet_origin: MutOrigin, //
    ](
        self,
        pSession: MutExternalPointer[sqlite3_session],
        pnChangeSet: MutPointer[c_int, pnChangeSet_origin],
        ppChangeSet: MutPointer[Optional[MutExternalPointer[NoneType]], ppChangeSet_origin],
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
        if not self._sqlite3session_changeset:
            raise FunctionUnavailableError("sqlite3session_changeset")
        return self._sqlite3session_changeset.value()(pSession, pnChangeSet, ppChangeSet)

    def sqlite3session_patchset[
        pnPatchset_origin: MutOrigin, ppPatchset_origin: MutOrigin, //
    ](
        self,
        pSession: MutExternalPointer[sqlite3_session],
        pnPatchset: MutPointer[c_int, pnPatchset_origin],
        ppPatchset: MutPointer[Optional[MutExternalPointer[NoneType]], ppPatchset_origin],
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
        if not self._sqlite3session_patchset:
            raise FunctionUnavailableError("sqlite3session_patchset")
        return self._sqlite3session_patchset.value()(pSession, pnPatchset, ppPatchset)

    def sqlite3session_diff[
        zFromDb_origin: ImmOrigin, zTbl_origin: ImmOrigin, pzErrMsg_origin: MutOrigin, //
    ](
        self,
        pSession: MutExternalPointer[sqlite3_session],
        zFromDb: ImmPointer[c_char, zFromDb_origin],
        zTbl: ImmPointer[c_char, zTbl_origin],
        pzErrMsg: MutPointer[Optional[MutExternalPointer[c_char]], pzErrMsg_origin],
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
        if not self._sqlite3session_diff:
            raise FunctionUnavailableError("sqlite3session_diff")
        return self._sqlite3session_diff.value()(pSession, zFromDb, zTbl, pzErrMsg)

    def sqlite3session_table_filter(
        self,
        pSession: MutExternalPointer[sqlite3_session],
        xFilter: Optional[MutExternalPointer[SessionTableFilterCallbackFn]],
        pCtx: Optional[MutExternalPointer[NoneType]],
    ) raises FunctionUnavailableError:
        """Set a table filter on a session.

        Args:
            pSession: The session object.
            xFilter: Filter callback, or NULL to clear.
            pCtx: Context pointer passed to the filter.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3session_table_filter`.
        """
        if not self._sqlite3session_table_filter:
            raise FunctionUnavailableError("sqlite3session_table_filter")
        _ = self._sqlite3session_table_filter.value()(pSession, xFilter, pCtx)

    def sqlite3session_object_config[
        pArg_origin: MutOrigin, //
    ](
        self,
        pSession: MutExternalPointer[sqlite3_session],
        op: c_int,
        pArg: MutPointer[c_int, pArg_origin],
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
        if not self._sqlite3session_object_config:
            raise FunctionUnavailableError("sqlite3session_object_config")
        return self._sqlite3session_object_config.value()(pSession, op, pArg)

    def sqlite3session_changeset_size(
        self,
        pSession: MutExternalPointer[sqlite3_session],
    ) raises FunctionUnavailableError -> Int64:
        """Return the size of the changeset a session would produce.

        Args:
            pSession: The session object.

        Returns:
            The size in bytes, or 0 if size tracking is disabled.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3session_changeset_size`.
        """
        if not self._sqlite3session_changeset_size:
            raise FunctionUnavailableError("sqlite3session_changeset_size")
        return self._sqlite3session_changeset_size.value()(pSession)

    def sqlite3session_memory_used(
        self,
        pSession: MutExternalPointer[sqlite3_session],
    ) raises FunctionUnavailableError -> Int64:
        """Return the heap memory used by a session.

        Args:
            pSession: The session object.

        Returns:
            The number of bytes used.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3session_memory_used`.
        """
        if not self._sqlite3session_memory_used:
            raise FunctionUnavailableError("sqlite3session_memory_used")
        return self._sqlite3session_memory_used.value()(pSession)

    def sqlite3changeset_start_v2[
        pp_origin: MutOrigin, changeset_origin: MutOrigin, //
    ](
        self,
        pp: MutPointer[Optional[MutExternalPointer[sqlite3_changeset_iter]], pp_origin],
        nChangeSet: c_int,
        pChangeSet: MutPointer[NoneType, changeset_origin],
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
        if not self._sqlite3changeset_start_v2:
            raise FunctionUnavailableError("sqlite3changeset_start_v2")
        return self._sqlite3changeset_start_v2.value()(pp, nChangeSet, pChangeSet, flags)

    def sqlite3changeset_next(
        self,
        pIter: MutExternalPointer[sqlite3_changeset_iter],
    ) raises FunctionUnavailableError -> c_int:
        """Advance a changeset iterator.

        Args:
            pIter: The changeset iterator.

        Returns:
            SQLITE_OK on success, or an error code on failure.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3changeset_next`.
        """
        if not self._sqlite3changeset_next:
            raise FunctionUnavailableError("sqlite3changeset_next")
        return self._sqlite3changeset_next.value()(pIter)

    def sqlite3changeset_op[
        pzTab_origin: MutOrigin, pnCol_origin: MutOrigin, pOp_origin: MutOrigin, pbIndirect_origin: MutOrigin, //
    ](
        self,
        pIter: MutExternalPointer[sqlite3_changeset_iter],
        pzTab: MutPointer[Optional[MutExternalPointer[c_char]], pzTab_origin],
        pnCol: MutPointer[c_int, pnCol_origin],
        pOp: MutPointer[c_int, pOp_origin],
        pbIndirect: MutPointer[c_int, pbIndirect_origin],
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
        if not self._sqlite3changeset_op:
            raise FunctionUnavailableError("sqlite3changeset_op")
        return self._sqlite3changeset_op.value()(pIter, pzTab, pnCol, pOp, pbIndirect)

    def sqlite3changeset_pk[
        pabPK_origin: MutOrigin, pnCol_origin: MutOrigin, //
    ](
        self,
        pIter: MutExternalPointer[sqlite3_changeset_iter],
        pabPK: MutPointer[Optional[MutExternalPointer[c_uchar]], pabPK_origin],
        pnCol: MutPointer[c_int, pnCol_origin],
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
        if not self._sqlite3changeset_pk:
            raise FunctionUnavailableError("sqlite3changeset_pk")
        return self._sqlite3changeset_pk.value()(pIter, pabPK, pnCol)

    def sqlite3changeset_old[
        ppValue_origin: MutOrigin, //
    ](
        self,
        pIter: MutExternalPointer[sqlite3_changeset_iter],
        iVal: c_int,
        ppValue: MutPointer[Optional[MutExternalPointer[sqlite3_value]], ppValue_origin],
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
        if not self._sqlite3changeset_old:
            raise FunctionUnavailableError("sqlite3changeset_old")
        return self._sqlite3changeset_old.value()(pIter, iVal, ppValue)

    def sqlite3changeset_new[
        ppValue_origin: MutOrigin, //
    ](
        self,
        pIter: MutExternalPointer[sqlite3_changeset_iter],
        iVal: c_int,
        ppValue: MutPointer[Optional[MutExternalPointer[sqlite3_value]], ppValue_origin],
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
        if not self._sqlite3changeset_new:
            raise FunctionUnavailableError("sqlite3changeset_new")
        return self._sqlite3changeset_new.value()(pIter, iVal, ppValue)

    def sqlite3changeset_conflict[
        ppValue_origin: MutOrigin, //
    ](
        self,
        pIter: MutExternalPointer[sqlite3_changeset_iter],
        iVal: c_int,
        ppValue: MutPointer[Optional[MutExternalPointer[sqlite3_value]], ppValue_origin],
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
        if not self._sqlite3changeset_conflict:
            raise FunctionUnavailableError("sqlite3changeset_conflict")
        return self._sqlite3changeset_conflict.value()(pIter, iVal, ppValue)

    def sqlite3changeset_fk_conflicts[
        pnOut_origin: MutOrigin, //
    ](
        self,
        pIter: MutExternalPointer[sqlite3_changeset_iter],
        pnOut: MutPointer[c_int, pnOut_origin],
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
        if not self._sqlite3changeset_fk_conflicts:
            raise FunctionUnavailableError("sqlite3changeset_fk_conflicts")
        return self._sqlite3changeset_fk_conflicts.value()(pIter, pnOut)

    def sqlite3changeset_finalize(
        self,
        pIter: MutExternalPointer[sqlite3_changeset_iter],
    ) raises FunctionUnavailableError -> c_int:
        """Finalize a changeset iterator.

        Args:
            pIter: The changeset iterator.

        Returns:
            SQLITE_OK on success, or an error code on failure.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3changeset_finalize`.
        """
        if not self._sqlite3changeset_finalize:
            raise FunctionUnavailableError("sqlite3changeset_finalize")
        return self._sqlite3changeset_finalize.value()(pIter)

    def sqlite3changeset_invert[
        pIn_origin: ImmOrigin, pnOut_origin: MutOrigin, ppOut_origin: MutOrigin, //
    ](
        self,
        nIn: c_int,
        pIn: ImmPointer[NoneType, pIn_origin],
        pnOut: MutPointer[c_int, pnOut_origin],
        ppOut: MutPointer[Optional[MutExternalPointer[NoneType]], ppOut_origin],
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
        if not self._sqlite3changeset_invert:
            raise FunctionUnavailableError("sqlite3changeset_invert")
        return self._sqlite3changeset_invert.value()(nIn, pIn, pnOut, ppOut)

    def sqlite3changeset_concat[
        pA_origin: MutOrigin, pB_origin: MutOrigin, pnOut_origin: MutOrigin, ppOut_origin: MutOrigin, //
    ](
        self,
        nA: c_int,
        pA: MutPointer[NoneType, pA_origin],
        nB: c_int,
        pB: MutPointer[NoneType, pB_origin],
        pnOut: MutPointer[c_int, pnOut_origin],
        ppOut: MutPointer[Optional[MutExternalPointer[NoneType]], ppOut_origin],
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
        if not self._sqlite3changeset_concat:
            raise FunctionUnavailableError("sqlite3changeset_concat")
        return self._sqlite3changeset_concat.value()(nA, pA, nB, pB, pnOut, ppOut)

    def sqlite3changegroup_new[
        pp_origin: MutOrigin, //
    ](
        self,
        pp: MutPointer[Optional[MutExternalPointer[sqlite3_changegroup]], pp_origin],
    ) raises FunctionUnavailableError -> c_int:
        """Create a new changegroup.

        Args:
            pp: OUT: The new changegroup.

        Returns:
            SQLITE_OK on success, or an error code on failure.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3changegroup_new`.
        """
        if not self._sqlite3changegroup_new:
            raise FunctionUnavailableError("sqlite3changegroup_new")
        return self._sqlite3changegroup_new.value()(pp)

    def sqlite3changegroup_add(
        self,
        pGrp: MutExternalPointer[sqlite3_changegroup],
        nData: c_int,
        pData: MutExternalPointer[NoneType],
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
        if not self._sqlite3changegroup_add:
            raise FunctionUnavailableError("sqlite3changegroup_add")
        return self._sqlite3changegroup_add.value()(pGrp, nData, pData)

    def sqlite3changegroup_output[
        pnData_origin: MutOrigin, ppData_origin: MutOrigin, //
    ](
        self,
        pGrp: MutExternalPointer[sqlite3_changegroup],
        pnData: MutPointer[c_int, pnData_origin],
        ppData: MutPointer[Optional[MutExternalPointer[NoneType]], ppData_origin],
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
        if not self._sqlite3changegroup_output:
            raise FunctionUnavailableError("sqlite3changegroup_output")
        return self._sqlite3changegroup_output.value()(pGrp, pnData, ppData)

    def sqlite3changegroup_delete(
        self,
        pGrp: MutExternalPointer[sqlite3_changegroup],
    ) raises FunctionUnavailableError:
        """Delete a changegroup.

        Args:
            pGrp: The changegroup.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3changegroup_delete`.
        """
        if not self._sqlite3changegroup_delete:
            raise FunctionUnavailableError("sqlite3changegroup_delete")
        _ = self._sqlite3changegroup_delete.value()(pGrp)

    def sqlite3changeset_apply_v2[
        conn_origin: MutOrigin, //
    ](
        self,
        db: MutPointer[sqlite3_connection, conn_origin],
        nChangeSet: c_int,
        pChangeSet: MutExternalPointer[NoneType],
        xFilter: Optional[MutExternalPointer[SessionTableFilterCallbackFn]],
        xConflict: Optional[MutExternalPointer[ChangeSetConflictCallbackFn]],
        pCtx: Optional[MutExternalPointer[NoneType]],
        ppRebase: Optional[MutExternalPointer[NoneType]],
        pnRebase: Optional[MutExternalPointer[NoneType]],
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
        if not self._sqlite3changeset_apply_v2:
            raise FunctionUnavailableError("sqlite3changeset_apply_v2")
        return self._sqlite3changeset_apply_v2.value()(
            db, nChangeSet, pChangeSet, xFilter, xConflict, pCtx, ppRebase, pnRebase, flags
        )

    def sqlite3_commit_hook[
        conn_origin: MutOrigin, //
    ](
        self,
        db: MutPointer[sqlite3_connection, conn_origin],
        xCallback: Optional[MutExternalPointer[CommitHookCallbackFn]],
        pArg: Optional[MutExternalPointer[NoneType]],
    ) -> Optional[MutExternalPointer[NoneType]]:
        """Commit And Rollback Notification Callbacks.

        This routine registers a callback function to be invoked whenever a
        transaction is committed. The callback can return non-zero to convert
        the commit into a rollback. This is useful for implementing custom
        constraints or synchronization logic.

        Passing `None` for `xCallback` unregisters any existing commit hook.

        Args:
            db: Database connection handle.
            xCallback: Callback function invoked before commit, or `None` to clear.
            pArg: User data pointer passed to callback, or `None`.

        Returns:
            Previously registered user data pointer or None if no previous callback was registered.
        """
        return self._sqlite3_commit_hook(db, xCallback, pArg)

    def sqlite3_rollback_hook[
        conn_origin: MutOrigin, //
    ](
        self,
        db: MutPointer[sqlite3_connection, conn_origin],
        xCallback: Optional[MutExternalPointer[RollbackHookCallbackFn]],
        pArg: Optional[MutExternalPointer[NoneType]],
    ) -> Optional[MutExternalPointer[NoneType]]:
        """Commit And Rollback Notification Callbacks.

        This routine registers a callback function to be invoked whenever a
        transaction is rolled back. The callback is invoked after the rollback
        has completed. This is useful for cleanup or logging purposes.

        Passing `None` for `xCallback` unregisters any existing rollback hook.

        Args:
            db: Database connection handle.
            xCallback: Callback function invoked after rollback, or `None` to clear.
            pArg: User data pointer passed to callback, or `None`.

        Returns:
            Previously registered user data pointer or None if no previous callback was registered.
        """
        return self._sqlite3_rollback_hook(db, xCallback, pArg)

    def sqlite3_auto_extension(self, xEntryPoint: ExtensionEntrypointCallbackFn) -> c_int:
        """Register An Auto-Extension.

        This routine registers an extension entry point that is automatically
        invoked whenever a new database connection is created. The extension
        is loaded into each database connection that is created after the
        auto-extension is registered.

        Args:
            xEntryPoint: Extension initialization function.

        Returns:
            SQLITE_OK on success, or an error code on failure.
        """
        return self._sqlite3_auto_extension(xEntryPoint)

    def sqlite3_db_release_memory[
        conn_origin: MutOrigin, //
    ](self, db: MutPointer[sqlite3_connection, conn_origin]) -> c_int:
        """Release Memory Used By A Database Connection.

        This routine attempts to free as much heap memory as possible from
        database connection db. This is useful when the application needs to
        reduce memory usage temporarily without closing the database connection.

        Args:
            db: Database connection handle.

        Returns:
            SQLITE_OK on success, or an error code on failure.
        """
        return self._sqlite3_db_release_memory(db)

    def sqlite3_cancel_auto_extension(self, xEntryPoint: ExtensionEntrypointCallbackFn) -> c_int:
        """Cancel An Auto-Extension.

        This routine unregisters an extension entry point that was previously
        registered using sqlite3_auto_extension(). The extension will no longer
        be automatically loaded into new database connections.

        Args:
            xEntryPoint: Extension initialization function to unregister.

        Returns:
            1 if the extension was found and canceled, 0 otherwise.
        """
        return self._sqlite3_cancel_auto_extension(xEntryPoint)

    def sqlite3_reset_auto_extension(self) -> c_int:
        """Reset The Automatic Extension Loading.

        This routine disables all automatic extensions previously registered
        using sqlite3_auto_extension(). This is useful when shutting down
        the application or when you want to start fresh with a new set of
        auto-extensions.

        Returns:
            Always returns SQLITE_OK.
        """
        return self._sqlite3_reset_auto_extension()

    def sqlite3_create_module_v2[
        name_origin: ImmOrigin, module_origin: MutOrigin, conn_origin: MutOrigin, //
    ](
        self,
        db: MutPointer[sqlite3_connection, conn_origin],
        zName: ImmPointer[c_char, name_origin],
        p: MutPointer[sqlite3_module, module_origin],
        pClientData: Optional[MutExternalPointer[NoneType]],
        destructor_callback: ResultDestructorFn,
    ) raises FunctionUnavailableError -> c_int:
        """Register A Virtual Table Implementation.

        This routine is used to register a new virtual table module with a
        database connection. Virtual tables allow applications to publish
        application data as SQL tables. The module implementation is provided
        via the sqlite3_module structure. The destructor_callback callback is invoked
        when the module is unregistered.

        Args:
            db: Database connection handle.
            zName: Name of the virtual table module.
            p: Pointer to the module implementation structure.
            pClientData: User data pointer passed to module methods as `pAux`,
                or None for no client data.
            destructor_callback: Destructor invoked on pClientData when the
                module is unregistered. Pass
                `DestructorHint.static.destructor()` (a NULL callback) when the
                caller retains ownership of pClientData.

        Returns:
            SQLITE_OK on success, or an error code on failure.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_create_module_v2`.
        """
        if not self._sqlite3_create_module_v2:
            raise FunctionUnavailableError("sqlite3_create_module_v2")
        return self._sqlite3_create_module_v2.value()(db, zName, p, pClientData, destructor_callback)

    def sqlite3_blob_open[
        db_origin: ImmOrigin,
        table_origin: ImmOrigin,
        column_origin: ImmOrigin,
        blob_origin: MutOrigin,
        conn_origin: MutOrigin,
        //,
    ](
        self,
        db: MutPointer[sqlite3_connection, conn_origin],
        zDb: ImmPointer[c_char, db_origin],
        zTable: ImmPointer[c_char, table_origin],
        zColumn: ImmPointer[c_char, column_origin],
        iRow: Int64,
        flags: c_int,
        ppBlob: MutPointer[MutExternalPointer[sqlite3_blob], blob_origin],
    ) raises FunctionUnavailableError -> c_int:
        """Open A BLOB For Incremental I/O.

        This routine opens a handle to a BLOB located in row iRow, column
        zColumn, table zTable in database zDb. The BLOB can then be read
        or written using the incremental I/O routines. This is more efficient
        than loading the entire BLOB into memory at once.

        The flags parameter can be SQLITE_OPEN_READONLY to open the BLOB for
        reading only, or SQLITE_OPEN_READWRITE to open it for reading and writing.

        Args:
            db: Database connection handle.
            zDb: Name of the database containing the BLOB.
            zTable: Name of the table containing the BLOB.
            zColumn: Name of the column containing the BLOB.
            iRow: Row ID of the row containing the BLOB.
            flags: Open flags (SQLITE_OPEN_READONLY or SQLITE_OPEN_READWRITE).
            ppBlob: OUT: BLOB handle.

        Returns:
            SQLITE_OK on success, or an error code on failure.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_blob_open`.
        """
        if not self._sqlite3_blob_open:
            raise FunctionUnavailableError("sqlite3_blob_open")
        return self._sqlite3_blob_open.value()(
            db,
            zDb,
            zTable,
            zColumn,
            iRow,
            flags,
            ppBlob,
        )

    def sqlite3_blob_reopen[
        blob_origin: MutOrigin, //
    ](self, pBlob: MutPointer[sqlite3_blob, blob_origin], iRow: Int64) raises FunctionUnavailableError -> c_int:
        """Move A BLOB Handle To A New Row.

        This routine moves an existing BLOB handle so that it points to a
        different row of the same database table. This is faster than closing
        and reopening the BLOB handle. The new row must contain a BLOB or
        TEXT value in the same column.

        Args:
            pBlob: BLOB handle to reposition.
            iRow: Row ID of the new row.

        Returns:
            SQLITE_OK on success, or an error code on failure.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_blob_reopen`.
        """
        if not self._sqlite3_blob_reopen:
            raise FunctionUnavailableError("sqlite3_blob_reopen")
        return self._sqlite3_blob_reopen.value()(pBlob, iRow)

    def sqlite3_blob_close[
        blob_origin: MutOrigin, //
    ](self, pBlob: MutPointer[sqlite3_blob, blob_origin]) raises FunctionUnavailableError -> c_int:
        """Close A BLOB Handle.

        This routine closes a BLOB handle that was previously opened by
        sqlite3_blob_open(). Closing a BLOB handle commits any changes that
        were made to the BLOB using sqlite3_blob_write().

        Args:
            pBlob: BLOB handle to close.

        Returns:
            SQLITE_OK on success, or an error code on failure.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_blob_close`.
        """
        if not self._sqlite3_blob_close:
            raise FunctionUnavailableError("sqlite3_blob_close")
        return self._sqlite3_blob_close.value()(pBlob)

    def sqlite3_blob_bytes[
        blob_origin: ImmOrigin, //
    ](self, pBlob: ImmPointer[sqlite3_blob, blob_origin]) raises FunctionUnavailableError -> c_int:
        """Return The Size Of An Open BLOB.

        This routine returns the size in bytes of the BLOB accessible via
        the successfully opened BLOB handle. The size of the BLOB cannot
        change as long as the BLOB handle remains open.

        Args:
            pBlob: BLOB handle.

        Returns:
            Size of the BLOB in bytes.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_blob_bytes`.
        """
        if not self._sqlite3_blob_bytes:
            raise FunctionUnavailableError("sqlite3_blob_bytes")
        return self._sqlite3_blob_bytes.value()(pBlob)

    def sqlite3_blob_read[
        blob_origin: ImmOrigin, buffer_origin: MutOrigin, //
    ](
        self, pBlob: ImmPointer[sqlite3_blob, blob_origin], Z: MutOpaquePointer[buffer_origin], N: c_int, iOffset: c_int
    ) raises FunctionUnavailableError -> c_int:
        """Read Data From A BLOB Incrementally.

        This routine reads N bytes of data from the BLOB into buffer Z,
        starting at offset iOffset within the BLOB. This is useful for
        reading large BLOBs in chunks rather than loading the entire BLOB
        into memory.

        Args:
            pBlob: BLOB handle.
            Z: Buffer to read data into.
            N: Number of bytes to read.
            iOffset: Offset within the BLOB to start reading.

        Returns:
            SQLITE_OK on success, or an error code on failure.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_blob_read`.
        """
        if not self._sqlite3_blob_read:
            raise FunctionUnavailableError("sqlite3_blob_read")
        return self._sqlite3_blob_read.value()(pBlob, Z, N, iOffset)

    def sqlite3_blob_write[
        blob_origin: MutOrigin, buffer_origin: ImmOrigin, //
    ](
        self, pBlob: MutPointer[sqlite3_blob, blob_origin], z: ImmOpaquePointer[buffer_origin], n: c_int, iOffset: c_int
    ) raises FunctionUnavailableError -> c_int:
        """Write Data Into A BLOB Incrementally.

        This routine writes n bytes of data from buffer z into the BLOB,
        starting at offset iOffset within the BLOB. This is useful for
        writing large BLOBs in chunks. The BLOB handle must have been opened
        with the SQLITE_OPEN_READWRITE flag.

        Args:
            pBlob: BLOB handle.
            z: Buffer containing data to write.
            n: Number of bytes to write.
            iOffset: Offset within the BLOB to start writing.

        Returns:
            SQLITE_OK on success, or an error code on failure.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_blob_write`.
        """
        if not self._sqlite3_blob_write:
            raise FunctionUnavailableError("sqlite3_blob_write")
        return self._sqlite3_blob_write.value()(pBlob, z, n, iOffset)

    def sqlite3_file_control[
        db_name_origin: ImmOrigin, arg_origin: MutOrigin, conn_origin: MutOrigin, //
    ](
        self,
        db: MutPointer[sqlite3_connection, conn_origin],
        zDbName: ImmPointer[c_char, db_name_origin],
        op: c_int,
        pArg: MutOpaquePointer[arg_origin],
    ) -> c_int:
        """Low-Level Control Of Database Files.

        This routine provides a low-level interface to the VFS layer for
        performing file control operations. The op parameter specifies which
        operation to perform, and pArg is a pointer to operation-specific data.
        Common operations include SQLITE_FCNTL_LOCKSTATE, SQLITE_FCNTL_PERSIST_WAL,
        and SQLITE_FCNTL_CHUNK_SIZE.

        Args:
            db: Database connection handle.
            zDbName: Name of the database schema.
            op: Operation code.
            pArg: Operation-specific data pointer.

        Returns:
            SQLITE_OK on success, SQLITE_NOTFOUND if unknown op, or error code.
        """
        return self._sqlite3_file_control(db, zDbName, op, pArg)

    def sqlite3_backup_init[
        dest_name_origin: ImmOrigin, source_name_origin: ImmOrigin, dest_origin: MutOrigin, source_origin: MutOrigin, //
    ](
        self,
        pDest: MutPointer[sqlite3_connection, dest_origin],
        zDestName: ImmPointer[c_char, dest_name_origin],
        pSource: MutPointer[sqlite3_connection, source_origin],
        zSourceName: ImmPointer[c_char, source_name_origin],
    ) -> Optional[MutExternalPointer[sqlite3_backup]]:
        """Initialize A Backup Operation.

        This routine initializes a backup operation to copy the contents of
        one database into another. The backup can proceed incrementally using
        sqlite3_backup_step(). This is useful for creating backups without
        blocking the database for extended periods.

        Args:
            pDest: Destination database connection.
            zDestName: Name of destination database schema (e.g., "main").
            pSource: Source database connection.
            zSourceName: Name of source database schema.

        Returns:
            Backup handle, or None on error.
        """
        return self._sqlite3_backup_init(
            pDest,
            zDestName,
            pSource,
            zSourceName,
        )

    def sqlite3_backup_step(self, p: MutExternalPointer[sqlite3_backup], nPage: c_int) -> c_int:
        """Copy Up To nPage Pages.

        This routine copies up to nPage pages from the source database to the
        destination database. If nPage is negative, all remaining pages are
        copied. This routine can be called repeatedly to perform the backup
        incrementally.

        Args:
            p: Backup handle.
            nPage: Number of pages to copy (negative for all remaining).

        Returns:
            SQLITE_OK if complete, SQLITE_DONE if more to do, or error code.
        """
        return self._sqlite3_backup_step(p, nPage)

    def sqlite3_backup_finish(self, p: MutExternalPointer[sqlite3_backup]) -> c_int:
        """Finish A Backup Operation.

        This routine finishes a backup operation and releases all resources
        associated with the backup handle. This routine should be called even
        if the backup fails.

        Args:
            p: Backup handle.

        Returns:
            SQLITE_OK on success, or an error code on failure.
        """
        return self._sqlite3_backup_finish(p)

    def sqlite3_backup_remaining(self, p: MutExternalPointer[sqlite3_backup]) -> c_int:
        """Get Number Of Remaining Pages.

        This routine returns the number of pages still to be backed up at the
        conclusion of the most recent sqlite3_backup_step(). This can be used
        to track backup progress.

        Args:
            p: Backup handle.

        Returns:
            Number of pages remaining to backup.
        """
        return self._sqlite3_backup_remaining(p)

    def sqlite3_backup_pagecount(self, p: MutExternalPointer[sqlite3_backup]) -> c_int:
        """Get Total Number Of Pages.

        This routine returns the total number of pages in the source database
        at the conclusion of the most recent sqlite3_backup_step(). This can
        be used together with sqlite3_backup_remaining() to calculate backup
        progress.

        Args:
            p: Backup handle.

        Returns:
            Total number of pages in source database.
        """
        return self._sqlite3_backup_pagecount(p)

    def sqlite3_unlock_notify[
        arg_origin: MutOrigin, conn_origin: MutOrigin, //
    ](
        self,
        pBlocked: MutPointer[sqlite3_connection, conn_origin],
        xNotify: UnlockNotifyCallbackFn,
        pNotifyArg: MutOpaquePointer[arg_origin],
    ) raises FunctionUnavailableError -> c_int:
        """Unlock Notification.

        This routine registers a callback function that is invoked when a
        database connection that is currently blocked waiting for a lock
        becomes unblocked. This is useful for implementing custom deadlock
        detection and resolution strategies in multi-threaded applications.

        This interface is only available if SQLite is compiled with the
        SQLITE_ENABLE_UNLOCK_NOTIFY preprocessor symbol defined.

        Args:
            pBlocked: Database connection that may be blocked.
            xNotify: Callback function to invoke when unblocked.
            pNotifyArg: User data pointer passed to callback.

        Returns:
            SQLITE_OK on success, or an error code on failure.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_unlock_notify`.
        """
        if not self._sqlite3_unlock_notify:
            raise FunctionUnavailableError("sqlite3_unlock_notify")
        return self._sqlite3_unlock_notify.value()(pBlocked, xNotify, pNotifyArg)

    def sqlite3_log[origin: ImmOrigin, //](self, iErrCode: c_int, zFormat: ImmPointer[c_char, origin]):
        """Error Logging Interface.

        This routine is used by SQLite internally to log error and warning
        messages. Applications can also use this interface to write messages
        to the SQLite error log. The format string and arguments follow
        printf conventions.

        Args:
            iErrCode: Error code associated with the message.
            zFormat: Printf-style format string.
        """
        self._sqlite3_log(iErrCode, zFormat)

    def sqlite3_log[
        fmt_origin: ImmOrigin, msg_origin: ImmOrigin, //
    ](self, iErrCode: c_int, zFormat: ImmPointer[c_char, fmt_origin], zArg: ImmPointer[c_char, msg_origin]):
        """Error Logging Interface, with one string argument for the format.

        Calls `sqlite3_log(iErrCode, zFormat, zArg)`, passing `zArg` as a
        variadic argument. Use it with `zFormat` set to `"%s"` to log a message
        verbatim, without SQLite reading `%` sequences in it as format directives.

        Args:
            iErrCode: Error code associated with the message.
            zFormat: Printf-style format string with a single `%s` directive.
            zArg: The string that `zFormat`'s directive refers to.
        """
        comptime if _VARIADIC_ARGS_ON_STACK:
            self._sqlite3_log(
                iErrCode,
                zFormat,
                _VARIADIC_PAD,
                _VARIADIC_PAD,
                _VARIADIC_PAD,
                _VARIADIC_PAD,
                _VARIADIC_PAD,
                _VARIADIC_PAD,
                zArg,
            )
        else:
            self._sqlite3_log(iErrCode, zFormat, zArg)

    def sqlite3_wal_hook[
        conn_origin: MutOrigin, //
    ](
        self,
        db: MutPointer[sqlite3_connection, conn_origin],
        xCallback: Optional[MutExternalPointer[WALHookCallbackFn]],
        pArg: Optional[MutExternalPointer[NoneType]],
    ) raises FunctionUnavailableError -> Optional[MutExternalPointer[NoneType]]:
        """Write-Ahead Log Commit Hook.

        This routine registers a callback function that is invoked each time
        data is committed to a write-ahead log (WAL). The callback can be
        used to trigger checkpoints or other actions when the WAL reaches
        a certain size.

        Args:
            db: Database connection handle.
            xCallback: Callback function invoked on WAL commits.
            pArg: User data pointer passed to callback.

        Returns:
            Previously registered user data pointer or None if no previous callback was registered.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_wal_hook`.
        """
        if not self._sqlite3_wal_hook:
            raise FunctionUnavailableError("sqlite3_wal_hook")
        return self._sqlite3_wal_hook.value()(db, xCallback, pArg)

    def sqlite3_wal_autocheckpoint[
        conn_origin: MutOrigin, //
    ](self, db: MutPointer[sqlite3_connection, conn_origin], N: c_int) raises FunctionUnavailableError -> c_int:
        """Configure Automatic Checkpointing.

        This routine configures automatic checkpointing of the write-ahead log.
        A checkpoint is automatically invoked after N frames have been written
        to the WAL. Setting N to 0 or a negative value disables automatic
        checkpointing.

        Args:
            db: Database connection handle.
            N: Number of WAL frames before automatic checkpoint (0 to disable).

        Returns:
            SQLITE_OK on success, or an error code on failure.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_wal_autocheckpoint`.
        """
        if not self._sqlite3_wal_autocheckpoint:
            raise FunctionUnavailableError("sqlite3_wal_autocheckpoint")
        return self._sqlite3_wal_autocheckpoint.value()(db, N)

    def sqlite3_wal_checkpoint[
        db_origin: ImmOrigin, conn_origin: MutOrigin, //
    ](
        self, db: MutPointer[sqlite3_connection, conn_origin], zDb: Optional[ImmPointer[c_char, db_origin]]
    ) raises FunctionUnavailableError -> c_int:
        """Checkpoint A Database.

        This routine runs a checkpoint operation on database zDb. A checkpoint
        transfers data from the write-ahead log back into the main database
        file. This is equivalent to calling sqlite3_wal_checkpoint_v2() with
        SQLITE_CHECKPOINT_PASSIVE mode.

        Args:
            db: Database connection handle.
            zDb: Name of the database schema to checkpoint (NULL for all).

        Returns:
            SQLITE_OK on success, or an error code on failure.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_wal_checkpoint`.
        """
        if not self._sqlite3_wal_checkpoint:
            raise FunctionUnavailableError("sqlite3_wal_checkpoint")
        return self._sqlite3_wal_checkpoint.value()(db, zDb)

    def sqlite3_wal_checkpoint_v2[
        log_origin: MutOrigin, db_origin: ImmOrigin, checkpoint_origin: MutOrigin, conn_origin: MutOrigin, //
    ](
        self,
        db: MutPointer[sqlite3_connection, conn_origin],
        zDb: Optional[ImmPointer[c_char, db_origin]],
        eMode: c_int,
        pnLog: MutPointer[c_int, log_origin],
        pnCkpt: MutPointer[c_int, checkpoint_origin],
    ) raises FunctionUnavailableError -> c_int:
        """Checkpoint A Database (Version 2).

        This routine runs a checkpoint operation on database zDb with more
        control over the checkpoint behavior. The eMode parameter specifies
        the checkpoint mode:
        - SQLITE_CHECKPOINT_PASSIVE: Do as much as possible without blocking
        - SQLITE_CHECKPOINT_FULL: Block until checkpoint is complete
        - SQLITE_CHECKPOINT_RESTART: Like FULL, also reset the WAL
        - SQLITE_CHECKPOINT_TRUNCATE: Like RESTART, also truncate the WAL

        The pnLog and pnCkpt parameters receive the total number of frames
        in the WAL and the number of frames checkpointed, respectively.

        Args:
            db: Database connection handle.
            zDb: Name of the database schema to checkpoint (NULL for all).
            eMode: Checkpoint mode (PASSIVE, FULL, RESTART, or TRUNCATE).
            pnLog: OUT: Total frames in WAL after checkpoint (or None).
            pnCkpt: OUT: Frames checkpointed (or None).

        Returns:
            SQLITE_OK on success, or an error code on failure.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_wal_checkpoint_v2`.
        """
        if not self._sqlite3_wal_checkpoint_v2:
            raise FunctionUnavailableError("sqlite3_wal_checkpoint_v2")
        return self._sqlite3_wal_checkpoint_v2.value()(
            db,
            zDb,
            eMode,
            pnLog,
            pnCkpt,
        )

    def sqlite3_vtab_config[
        conn_origin: MutOrigin, //
    ](self, db: MutPointer[sqlite3_connection, conn_origin], op: c_int) raises FunctionUnavailableError -> c_int:
        """Configure Virtual Table Behavior.

        This interface is used to configure virtual table implementations.
        The first argument is the database connection the virtual table is
        being created within. The second argument is a configuration option.
        Valid values for op include SQLITE_VTAB_CONSTRAINT_SUPPORT and
        SQLITE_VTAB_INNOCUOUS.

        Args:
            db: Database connection handle.
            op: Configuration option identifier.

        Returns:
            SQLITE_OK on success, or an error code on failure.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_vtab_config`.
        """
        if not self._sqlite3_vtab_config:
            raise FunctionUnavailableError("sqlite3_vtab_config")
        return self._sqlite3_vtab_config.value()(db, op)

    def sqlite3_vtab_config[
        conn_origin: MutOrigin, //
    ](
        self, db: MutPointer[sqlite3_connection, conn_origin], op: c_int, value: c_int
    ) raises FunctionUnavailableError -> c_int:
        """Configure Virtual Table Behavior, for an option that takes an integer.

        Calls `sqlite3_vtab_config(db, op, value)`, passing `value` as a
        variadic argument. `SQLITE_VTAB_CONSTRAINT_SUPPORT` is the option that
        takes one.

        Args:
            db: Database connection handle.
            op: Configuration option identifier.
            value: The option's integer argument.

        Returns:
            SQLITE_OK on success, or an error code on failure.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_vtab_config`.
        """
        if not self._sqlite3_vtab_config:
            raise FunctionUnavailableError("sqlite3_vtab_config")
        var f = self._sqlite3_vtab_config.value()
        comptime if _VARIADIC_ARGS_ON_STACK:
            # C promotes a variadic `int` to an 8-byte stack slot on Apple ARM64.
            return f(
                db,
                op,
                _VARIADIC_PAD,
                _VARIADIC_PAD,
                _VARIADIC_PAD,
                _VARIADIC_PAD,
                _VARIADIC_PAD,
                _VARIADIC_PAD,
                Int64(value),
            )
        else:
            return f(db, op, value)

    def sqlite3_vtab_on_conflict[
        conn_origin: MutOrigin, //
    ](self, db: MutPointer[sqlite3_connection, conn_origin]) raises FunctionUnavailableError -> c_int:
        """Determine The Virtual Table Conflict Policy.

        This function may only be called from within a call to the xUpdate
        method of a virtual table implementation for an INSERT or UPDATE
        operation. The value returned is one of SQLITE_ROLLBACK, SQLITE_IGNORE,
        SQLITE_FAIL, SQLITE_ABORT, or SQLITE_REPLACE, according to the ON
        CONFLICT mode of the SQL statement that triggered the call to xUpdate.

        Args:
            db: Database connection handle.

        Returns:
            The ON CONFLICT mode (ROLLBACK, IGNORE, FAIL, ABORT, or REPLACE).

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_vtab_on_conflict`.
        """
        if not self._sqlite3_vtab_on_conflict:
            raise FunctionUnavailableError("sqlite3_vtab_on_conflict")
        return self._sqlite3_vtab_on_conflict.value()(db)

    def sqlite3_vtab_nochange(self, ctx: MutExternalPointer[sqlite3_context]) raises FunctionUnavailableError -> c_int:
        """Detect No-Op Column Updates.

        This function is used within virtual table UPDATE methods to determine
        if a column value is actually being changed. It returns non-zero if
        the column is not being changed, which can allow virtual table
        implementations to optimize UPDATE operations.

        Args:
            ctx: SQL function context.

        Returns:
            Non-zero if the column is unchanged, zero if it is being updated.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_vtab_nochange`.
        """
        if not self._sqlite3_vtab_nochange:
            raise FunctionUnavailableError("sqlite3_vtab_nochange")
        return self._sqlite3_vtab_nochange.value()(ctx)

    def sqlite3_vtab_collation(
        self, pIdxInfo: MutExternalPointer[sqlite3_index_info], iCons: c_int
    ) raises FunctionUnavailableError -> Optional[ImmExternalPointer[c_char]]:
        """Get Collation For A Virtual Table Constraint.

        This function is used within the xBestIndex method of a virtual table
        implementation to determine the collation sequence for a constraint.
        The function returns the name of the collation sequence or None if
        the constraint has no explicit collation.

        Args:
            pIdxInfo: Virtual table index information structure.
            iCons: Index of the constraint in the aConstraint array.

        Returns:
            Name of the collation sequence, or None if an OOM error occurs or if the constraint has no explicit collation.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_vtab_collation`.
        """
        if not self._sqlite3_vtab_collation:
            raise FunctionUnavailableError("sqlite3_vtab_collation")
        return self._sqlite3_vtab_collation.value()(pIdxInfo, iCons)

    def sqlite3_vtab_distinct(
        self, pIdxInfo: MutExternalPointer[sqlite3_index_info]
    ) raises FunctionUnavailableError -> c_int:
        """Determine If A Virtual Table Query Is DISTINCT.

        This function is used within the xBestIndex method of a virtual table
        implementation to determine if the query will apply a DISTINCT operator.
        Returns 1 if DISTINCT, 2 if UNIQUE, or 0 otherwise. This information
        can help virtual tables optimize query execution.

        Args:
            pIdxInfo: Virtual table index information structure.

        Returns:
            1 for DISTINCT, 2 for UNIQUE, 0 for neither.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_vtab_distinct`.
        """
        if not self._sqlite3_vtab_distinct:
            raise FunctionUnavailableError("sqlite3_vtab_distinct")
        return self._sqlite3_vtab_distinct.value()(pIdxInfo)

    def sqlite3_set_errmsg(
        self,
        db: MutExternalPointer[sqlite3_connection],
        errcode: c_int,
        zErrMsg: Optional[ImmExternalPointer[c_char]],
    ) raises FunctionUnavailableError -> c_int:
        """Set The Error Code And Message Of A Connection (SQLite 3.51+).

        Args:
            db: Database connection handle.
            errcode: The result code to report.
            zErrMsg: The message, copied by SQLite; NULL for the default message of `errcode`.

        Returns:
            SQLITE_OK, or SQLITE_MISUSE for a bad handle.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_set_errmsg`.
        """
        if not self._sqlite3_set_errmsg:
            raise FunctionUnavailableError("sqlite3_set_errmsg")
        return self._sqlite3_set_errmsg.value()(db, errcode, zErrMsg)

    def sqlite3_set_clientdata(
        self,
        db: MutExternalPointer[sqlite3_connection],
        zName: ImmExternalPointer[c_char],
        pData: Optional[MutExternalPointer[NoneType]],
        xDestructor: Optional[ResultDestructorFn],
    ) raises FunctionUnavailableError -> c_int:
        """Attach Client Data To A Connection (SQLite 3.44+).

        Replaces any data stored under `zName`, calling its destructor.

        Args:
            db: Database connection handle.
            zName: The key.
            pData: The data, or NULL to remove the entry.
            xDestructor: Called on `pData` when it's replaced or the connection closes.

        Returns:
            SQLITE_OK, or SQLITE_NOMEM.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_set_clientdata`.
        """
        if not self._sqlite3_set_clientdata:
            raise FunctionUnavailableError("sqlite3_set_clientdata")
        return self._sqlite3_set_clientdata.value()(db, zName, pData, xDestructor)

    def sqlite3_get_clientdata(
        self, db: MutExternalPointer[sqlite3_connection], zName: ImmExternalPointer[c_char]
    ) raises FunctionUnavailableError -> Optional[MutExternalPointer[NoneType]]:
        """Retrieve Client Data From A Connection (SQLite 3.44+).

        Args:
            db: Database connection handle.
            zName: The key.

        Returns:
            The data stored under `zName`, or NULL.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_get_clientdata`.
        """
        if not self._sqlite3_get_clientdata:
            raise FunctionUnavailableError("sqlite3_get_clientdata")
        return self._sqlite3_get_clientdata.value()(db, zName)

    def sqlite3_vtab_in(
        self, pIdxInfo: MutExternalPointer[sqlite3_index_info], iCons: c_int, bHandle: c_int
    ) raises FunctionUnavailableError -> c_int:
        """Identify And Handle IN Constraints In xBestIndex (SQLite 3.38+).

        Returns non-zero if constraint `iCons` is an `IN` operator that can be processed all at once.
        With `bHandle` 1 the virtual table asks for the whole right-hand side list in xFilter
        (read with `sqlite3_vtab_in_first`/`_next`); 0 asks for one value at a time; -1 only asks.

        Args:
            pIdxInfo: Virtual table index information structure.
            iCons: The constraint index.
            bHandle: 1 to handle the IN all at once, 0 not to, -1 to only ask.

        Returns:
            Non-zero if the constraint is an IN that can be handled all at once.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_vtab_in`.
        """
        if not self._sqlite3_vtab_in:
            raise FunctionUnavailableError("sqlite3_vtab_in")
        return self._sqlite3_vtab_in.value()(pIdxInfo, iCons, bHandle)

    def sqlite3_vtab_in_first(
        self,
        pVal: MutExternalPointer[sqlite3_value],
        ppOut: MutExternalPointer[Optional[MutExternalPointer[sqlite3_value]]],
    ) raises FunctionUnavailableError -> c_int:
        """Find The First Value Of An IN Constraint's Right-Hand Side (SQLite 3.38+).

        Args:
            pVal: The xFilter argument for an IN constraint handled all at once.
            ppOut: Receives the first value, or NULL if the list is empty.

        Returns:
            SQLITE_OK, SQLITE_DONE if there are no values, or an error code.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_vtab_in_first`.
        """
        if not self._sqlite3_vtab_in_first:
            raise FunctionUnavailableError("sqlite3_vtab_in_first")
        return self._sqlite3_vtab_in_first.value()(pVal, ppOut)

    def sqlite3_vtab_in_next(
        self,
        pVal: MutExternalPointer[sqlite3_value],
        ppOut: MutExternalPointer[Optional[MutExternalPointer[sqlite3_value]]],
    ) raises FunctionUnavailableError -> c_int:
        """Find The Next Value Of An IN Constraint's Right-Hand Side (SQLite 3.38+).

        Args:
            pVal: The xFilter argument for an IN constraint handled all at once.
            ppOut: Receives the next value, or NULL at the end.

        Returns:
            SQLITE_OK, SQLITE_DONE at the end, or an error code.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_vtab_in_next`.
        """
        if not self._sqlite3_vtab_in_next:
            raise FunctionUnavailableError("sqlite3_vtab_in_next")
        return self._sqlite3_vtab_in_next.value()(pVal, ppOut)

    def sqlite3_vtab_rhs_value(
        self,
        pIdxInfo: MutExternalPointer[sqlite3_index_info],
        iCons: c_int,
        ppVal: MutExternalPointer[Optional[MutExternalPointer[sqlite3_value]]],
    ) raises FunctionUnavailableError -> c_int:
        """Constraint Values In xBestIndex (SQLite 3.38+).

        Args:
            pIdxInfo: Virtual table index information structure.
            iCons: The constraint index.
            ppVal: Receives the right-hand side value, if it is known while planning.

        Returns:
            SQLITE_OK if the value is available, SQLITE_NOTFOUND if not, or an error code.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_vtab_rhs_value`.
        """
        if not self._sqlite3_vtab_rhs_value:
            raise FunctionUnavailableError("sqlite3_vtab_rhs_value")
        return self._sqlite3_vtab_rhs_value.value()(pIdxInfo, iCons, ppVal)

    def sqlite3_declare_vtab[
        sql_origin: ImmOrigin, conn_origin: MutOrigin, //
    ](
        self,
        db: MutPointer[sqlite3_connection, conn_origin],
        zSQL: ImmPointer[c_char, sql_origin],
    ) raises FunctionUnavailableError -> c_int:
        """Declare The Schema Of A Virtual Table.

        This interface is used within the xCreate or xConnect methods of
        a virtual table module to declare the schema of the virtual table.
        The zSQL argument must be a CREATE TABLE SQL statement that describes
        the virtual table's columns and their declared types.

        This function must be called exactly once per invocation of
        xCreate or xConnect.

        Args:
            db: Database connection passed to xCreate or xConnect.
            zSQL: CREATE TABLE statement describing the virtual table schema.

        Returns:
            SQLITE_OK on success, or an error code on failure.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_declare_vtab`.
        """
        if not self._sqlite3_declare_vtab:
            raise FunctionUnavailableError("sqlite3_declare_vtab")
        return self._sqlite3_declare_vtab.value()(db, zSQL)

    def sqlite3_db_cacheflush[
        conn_origin: MutOrigin, //
    ](self, db: MutPointer[sqlite3_connection, conn_origin]) raises FunctionUnavailableError -> c_int:
        """Flush Cached Database Pages.

        This routine attempts to flush any dirty pages in the database cache
        to disk. This is similar to what happens during a checkpoint, but
        it does not truncate or reset the write-ahead log. This routine is
        useful for ensuring data is written to disk before doing operations
        that require a consistent on-disk state.

        Args:
            db: Database connection handle.

        Returns:
            SQLITE_OK on success, or an error code on failure.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_db_cacheflush`.
        """
        if not self._sqlite3_db_cacheflush:
            raise FunctionUnavailableError("sqlite3_db_cacheflush")
        return self._sqlite3_db_cacheflush.value()(db)

    def sqlite3_serialize[
        schema_origin: ImmOrigin,
        size_origin: MutOrigin,
        conn_origin: MutOrigin,
        //,
    ](
        self,
        db: MutPointer[sqlite3_connection, conn_origin],
        zSchema: ImmPointer[c_char, schema_origin],
        piSize: MutPointer[Int64, size_origin],
        mFlags: c_uint,
    ) raises FunctionUnavailableError -> Optional[MutExternalPointer[c_uchar]]:
        """Serialize A Database.

        This routine returns a pointer to memory that is a serialization of
        the database. The serialization is a copy of the database in the
        standard SQLite file format. The size of the serialization is written
        to *piSize. The caller is responsible for freeing the memory using
        sqlite3_free().

        This interface is only available if SQLite is compiled with the
        SQLITE_ENABLE_DESERIALIZE preprocessor symbol defined.

        Args:
            db: Database connection handle.
            zSchema: Name of database schema to serialize (e.g., "main").
            piSize: OUT: Size of the serialization in bytes.
            mFlags: Flags controlling serialization behavior.

        Returns:
            Pointer to serialized database, or None on error.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_serialize`.
        """
        if not self._sqlite3_serialize:
            raise FunctionUnavailableError("sqlite3_serialize")
        return self._sqlite3_serialize.value()(
            db,
            zSchema,
            piSize,
            mFlags,
        )

    def sqlite3_deserialize[
        schema_origin: ImmOrigin, data_origin: MutOrigin, conn_origin: MutOrigin, //
    ](
        self,
        db: MutPointer[sqlite3_connection, conn_origin],
        zSchema: ImmPointer[c_char, schema_origin],
        pData: MutPointer[c_uchar, data_origin],
        szDb: Int64,
        szBuf: Int64,
        mFlags: c_uint,
    ) raises FunctionUnavailableError -> c_int:
        """Deserialize A Database.

        This routine causes a database connection to disconnect from database
        zSchema and then reopen zSchema as an in-memory database based on the
        serialization contained in pData. The serialization must be in the
        standard SQLite database file format.

        This interface is only available if SQLite is compiled with the
        SQLITE_ENABLE_DESERIALIZE preprocessor symbol defined.

        Args:
            db: Database connection handle.
            zSchema: Name of database schema to deserialize (e.g., "main").
            pData: Pointer to serialized database data.
            szDb: Size of the database in bytes.
            szBuf: Size of the buffer in bytes (>= szDb).
            mFlags: Flags controlling deserialization behavior.

        Returns:
            SQLITE_OK on success, or an error code on failure.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_deserialize`.
        """
        if not self._sqlite3_deserialize:
            raise FunctionUnavailableError("sqlite3_deserialize")
        return self._sqlite3_deserialize.value()(
            db,
            zSchema,
            pData,
            szDb,
            szBuf,
            mFlags,
        )
