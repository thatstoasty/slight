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


struct SqliteLibrary(TrivialRegisterPassable):
    """A pointer to the loaded library, for code that makes many C calls.

    `sqlite()` looks the library up in the process-global table every time, which costs several
    nanoseconds: more than SQLite itself spends reading a column. Objects on hot paths call
    `load()` once, keep the result, and pass it to the wrappers' `lib` argument. The default value
    is empty and makes a wrapper fall back to `sqlite()`, so passing it is never required.

    The pointer stays valid until the process exits, because the global is only freed then. With
    `-D SQLITE_STATIC` there is no loaded library: this is always empty and never read.
    """

    var _address: Int
    """The address of the process-global handle, or 0 to look it up on each call.

    Not an `Optional` pointer, which isn't `TrivialRegisterPassable`. Only a trivial type is
    passed by value, so that `f(self.unsafe_ptr(), lib=self._lib)` doesn't count as aliasing `self`.
    """

    @always_inline
    def __init__(out self):
        """Creates an empty value, which looks the library up on each call."""
        self._address = 0

    @staticmethod
    def load() -> Self:
        """Looks up the library, loading it if this is the first use.

        Returns:
            The loaded library, or an empty value with `-D SQLITE_STATIC`.
        """
        var lib = Self()
        comptime if not SQLITE_LINK_STATIC:
            lib._address = Int(Pointer(to=sqlite()))
        return lib

    @always_inline
    def get(self) -> ref[MutUntrackedOrigin] sqlite3_handle:
        """Returns the library's functions.

        Returns:
            The process-global handle.
        """
        if self._address != 0:
            return MutExternalPointer[sqlite3_handle](unsafe_from_address=self._address)[]
        return sqlite()
