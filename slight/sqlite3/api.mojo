"""SQLite FFI Binding."""
from slight.sqlite3.handle import sqlite3_handle
from slight.sqlite3.types import SQLITE_LINK_STATIC, MutExternalPointer
from std.ffi import _get_global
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
    return _get_global["sqlite3", _init_global, _destroy_global]().value().unsafe_bitcast[sqlite3_handle]()[]
