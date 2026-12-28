"""The layout of `sqlite3_api_routines`, the table of functions SQLite passes to an extension's entry point.

An extension built with `-D SQLITE_EXTENSION=<name>` finds every C function through this table instead of
`dlopen`, so it always calls the copy of SQLite that loaded it. See `slight/extension.mojo`.
"""
from slight.sqlite3.types import ImmExternalPointer
from std.ffi import c_int


comptime API_ROUTINES: StaticString = (
    " @3008007"
    " aggregate_context aggregate_count bind_blob bind_double bind_int bind_int64 bind_null"
    " bind_parameter_count bind_parameter_index bind_parameter_name bind_text bind_text16 bind_value"
    " busy_handler busy_timeout changes close collation_needed collation_needed16 column_blob column_bytes"
    " column_bytes16 column_count column_database_name column_database_name16 column_decltype"
    " column_decltype16 column_double column_int column_int64 column_name column_name16 column_origin_name"
    " column_origin_name16 column_table_name column_table_name16 column_text column_text16 column_type"
    " column_value commit_hook complete complete16 create_collation create_collation16 create_function"
    " create_function16 create_module data_count db_handle declare_vtab enable_shared_cache errcode errmsg"
    " errmsg16 exec expired finalize free free_table get_autocommit get_auxdata get_table global_recover"
    " interrupt last_insert_rowid libversion libversion_number malloc mprintf open open16 prepare"
    " prepare16 profile progress_handler realloc reset result_blob result_double result_error"
    " result_error16 result_int result_int64 result_null result_text result_text16 result_text16be"
    " result_text16le result_value rollback_hook set_authorizer set_auxdata snprintf step"
    " table_column_metadata thread_cleanup total_changes trace transfer_bindings update_hook user_data"
    " value_blob value_bytes value_bytes16 value_double value_int value_int64 value_numeric_type"
    " value_text value_text16 value_text16be value_text16le value_type vmprintf overload_function"
    " prepare_v2 prepare16_v2 clear_bindings create_module_v2 bind_zeroblob blob_bytes blob_close"
    " blob_open blob_read blob_write create_collation_v2 file_control memory_highwater memory_used"
    " mutex_alloc mutex_enter mutex_free mutex_leave mutex_try open_v2 release_memory result_error_nomem"
    " result_error_toobig sleep soft_heap_limit vfs_find vfs_register vfs_unregister threadsafe"
    " result_zeroblob result_error_code test_control randomness context_db_handle extended_result_codes"
    " limit next_stmt sql status backup_finish backup_init backup_pagecount backup_remaining backup_step"
    " compileoption_get compileoption_used create_function_v2 db_config db_mutex db_status"
    " extended_errcode log soft_heap_limit64 sourceid stmt_status strnicmp unlock_notify"
    " wal_autocheckpoint wal_checkpoint wal_hook blob_reopen vtab_config vtab_on_conflict close_v2"
    " db_filename db_readonly db_release_memory errstr stmt_busy stmt_readonly stricmp uri_boolean"
    " uri_int64 uri_parameter uri_vsnprintf wal_checkpoint_v2 auto_extension bind_blob64 bind_text64"
    " cancel_auto_extension load_extension malloc64 msize realloc64 reset_auto_extension result_blob64"
    " result_text64 strglob"
    " @3008011"
    " value_dup value_free result_zeroblob64 bind_zeroblob64"
    " @3009000"
    " value_subtype result_subtype"
    " @3010000"
    " status64 strlike db_cacheflush"
    " @3012000"
    " system_errno"
    " @3014000"
    " trace_v2 expanded_sql"
    " @3018000"
    " set_last_insert_rowid"
    " @3020000"
    " prepare_v3 prepare16_v3 bind_pointer result_pointer value_pointer vtab_nochange value_nochange"
    " vtab_collation"
    " @3024000"
    " keyword_count keyword_name keyword_check str_new str_finish str_appendf str_vappendf str_append"
    " str_appendall str_appendchar str_reset str_errcode str_length str_value"
    " @3025000"
    " create_window_function"
    " @3026000"
    " normalized_sql"
    " @3028000"
    " stmt_isexplain value_frombind"
    " @3030000"
    " drop_modules"
    " @3031000"
    " hard_heap_limit64 uri_key filename_database filename_journal filename_wal"
    " @3032000"
    " create_filename free_filename database_file_object"
    " @3034000"
    " txn_state"
    " @3036001"
    " changes64 total_changes64"
    " @3037000"
    " autovacuum_pages"
    " @3038000"
    " error_offset vtab_rhs_value vtab_distinct vtab_in vtab_in_first vtab_in_next"
    " @3039000"
    " deserialize serialize db_name"
    " @3040000"
    " value_encoding"
    " @3041000"
    " is_interrupted"
    " @3043000"
    " stmt_explain"
    " @3044000"
    " get_clientdata set_clientdata"
    " @3050000"
    " setlk_timeout"
    " @3051000"
    " set_errmsg db_status64"
    " @3052000"
    " str_truncate str_free carray_bind carray_bind_v2"
    " @3054000"
    " incomplete result_str"
)
"""The function in each slot of `sqlite3_api_routines`, in order, without the `sqlite3_` prefix.

`@<version>` starts the slots that `sqlite3ext.h` says were added in that version. SQLite only ever adds
slots at the end, so an older SQLite's table is a prefix of this one: reading a slot newer than the SQLite
that made the table reads past its end. The slots before 3.8.7 are not told apart, since slight needs a
newer version anyway.

`test/cabi/test_api_routines.py` checks this against `sqlite3ext.h`. To add a new SQLite version's functions,
append them.
"""


@fieldwise_init
struct ApiSlot(ImplicitlyCopyable):
    """Where to find a function in `sqlite3_api_routines`."""

    var index: Int
    """The function pointer's index in the table."""
    var version: Int
    """The first SQLite version whose table has the slot, as `sqlite3_libversion_number()` reports it."""


def _find_slot(name: StringSpan) -> Optional[ApiSlot]:
    """Finds a function's slot.

    Args:
        name: The C function's name, e.g. `"sqlite3_step"`.

    Returns:
        The slot, or `None` if the table has no such function, as for the session extension.
    """
    if not name.startswith("sqlite3_"):
        return None
    var short_name = name.removeprefix("sqlite3_")
    var index = 0
    var version = 0
    for word in API_ROUTINES.split():
        if word.startswith("@"):
            try:
                version = Int(word.removeprefix("@"))
            except:
                return None
            continue
        if word == short_name:
            return ApiSlot(index, version)
        index += 1
    return None


struct ApiTable(ImplicitlyCopyable):
    """The `sqlite3_api_routines` table an extension's entry point was given."""

    var ptr: ImmExternalPointer[Optional[ImmExternalPointer[NoneType]]]
    """The table: C function pointers, NULL for functions this SQLite was built without."""
    var version: Int
    """The version of the SQLite that made the table."""

    def __init__(out self, ptr: ImmExternalPointer[NoneType]):
        """Wraps a table and asks its SQLite for its version.

        Args:
            ptr: The table SQLite passed to the entry point.
        """
        self.ptr = ptr.unsafe_bitcast[Optional[ImmExternalPointer[NoneType]]]()
        # This slot has been there since the first version, so it can be read before the version is known.
        comptime slot = _find_slot("sqlite3_libversion_number").value()
        var address = self.ptr.unsafe_offset(slot.index)
        self.version = Int(address.unsafe_bitcast[def() abi("C") thin -> c_int]()[]())

    def find(self, name: StringSpan) -> Optional[ImmExternalPointer[NoneType]]:
        """Finds a C function.

        Args:
            name: The function's name, e.g. `"sqlite3_step"`.

        Returns:
            The function's address, or `None` if this SQLite does not provide it.
        """
        guard case .some(slot) = _find_slot(name) else:
            return None
        if self.version < slot.version:
            return None
        return self.ptr.unsafe_offset(slot.index)[]
