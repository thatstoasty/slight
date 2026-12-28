"""SQLite FFI Binding."""
from slight.sqlite3.api_routines import ApiTable
from slight.sqlite3.handle import _FunctionSource, sqlite3_handle
from slight.sqlite3.types import SQLITE_EXTENSION_NAME, SQLITE_LINK_STATIC, MutExternalPointer
from std import os
from std.ffi import _get_global, _get_global_or_null, external_call
from std.memory.alloc import unsafe_alloc


def _init_global() -> Optional[MutExternalPointer[NoneType]]:
    var ptr = unsafe_alloc[sqlite3_handle](1)
    ptr.unsafe_write(sqlite3_handle())
    return ptr.unsafe_bitcast[NoneType]()


def _destroy_global(lib: Optional[MutExternalPointer[NoneType]]):
    if lib:
        var p = lib.value().unsafe_bitcast[sqlite3_handle]()
        p.unsafe_deinit_pointee()
        p.unsafe_free()


comptime _EXTENSION_GLOBAL: StaticString = "slight_sqlite3_extension_" + SQLITE_EXTENSION_NAME
"""The name the extension being built keeps its handle under.

The Mojo runtime's globals are shared by everything in the process: the host, if it uses slight, and other
extensions. Each must have a handle of its own.
"""


def install_extension_api(table: ApiTable) raises:
    """Makes `sqlite()` use the functions in `table`, in an extension.

    Does nothing if it already does. The handle is never freed, and no cleanup is registered for it: SQLite may
    unmap the extension, and with it any function that would do the cleanup.

    Args:
        table: The table SQLite passed to the extension's entry point.

    Raises:
        Error: If this SQLite lacks a function slight needs, or if another copy of SQLite in this process
            has already loaded the extension.
    """
    if not _get_global_or_null(_EXTENSION_GLOBAL):
        var handle = sqlite3_handle(_FunctionSource(table))
        var ptr = unsafe_alloc[sqlite3_handle](1)
        ptr.unsafe_write(handle^)
        # If another thread got here first this does nothing, and `sqlite()` finds the other thread's handle.
        external_call["KGEN_CompilerRT_InsertGlobal", NoneType](
            StringSpan(_EXTENSION_GLOBAL), ptr.unsafe_bitcast[NoneType]()
        )
    if sqlite().source.table.value().ptr != table.ptr:
        raise Error(
            "another copy of SQLite in this process has already loaded an extension named '",
            SQLITE_EXTENSION_NAME,
            "'",
        )


@always_inline
def sqlite() -> ref[MutUntrackedOrigin] sqlite3_handle:
    """Initializes or gets the global sqlite3 handle.

    DO NOT FREE THE POINTER MANUALLY. It will be freed automatically on program exit.

    Returns:
        A pointer to the global sqlite3 handle.
    """
    comptime assert not SQLITE_LINK_STATIC, (
        "sqlite() loads libsqlite3 with dlopen and must not be reached when built with -D SQLITE_STATIC;"
        " call the symbol with external_call instead"
    )
    comptime if SQLITE_EXTENSION_NAME != "":
        guard case .some(ptr) = _get_global_or_null(_EXTENSION_GLOBAL) else:
            os.abort("slight was used in an extension before its entry point called `init_extension`")
        return ptr.unsafe_bitcast[sqlite3_handle]()[]
    return _get_global["sqlite3", _init_global, _destroy_global]().value().unsafe_bitcast[sqlite3_handle]()[]
