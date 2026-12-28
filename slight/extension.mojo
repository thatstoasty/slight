"""Writing SQLite extensions in Mojo: shared libraries that `sqlite3_load_extension()` can load.

```mojo
from slight import Connection, Context
from slight.extension import ApiRoutinesPointer, ConnectionPointer, ErrorMessagePointer, init_extension
from std.ffi import c_int

def shout(ctx: Context) raises -> String:
    return ctx.get[String](0).upper()

def register(mut db: Connection) raises:
    db.create_scalar_function[shout]("shout", n_arg=1)

@export
def sqlite3_shout_init(
    db: ConnectionPointer, pz_err_msg: ErrorMessagePointer, api: ApiRoutinesPointer
) abi("C") -> c_int:
    return init_extension[register](db, pz_err_msg, api)
```

Build it with `mojo build --emit shared-lib -D SQLITE_EXTENSION=shout shout.mojo -o shout.so` (`.dylib` on macOS).
"""
from slight.connection import Connection
from slight.result import SqliteResult
from slight.sqlite3.api import install_extension_api
from slight.sqlite3.api_routines import ApiTable
from slight.sqlite3.db import sqlite3_connection
from slight.sqlite3.extension import sqlite3_api_routines
from slight.sqlite3.types import (
    SQLITE_EXTENSION_NAME,
    SQLITE_LINK_STATIC,
    ImmExternalPointer,
    MutExternalPointer,
    _c_fn_ptr,
)
from std.ffi import RTLD, OwnedDLHandle, c_char, c_int, external_call
from std.memory import unsafe_memcpy
from std.memory.alloc import unsafe_alloc


comptime ConnectionPointer = MutExternalPointer[sqlite3_connection]
"""An entry point's first argument: the connection the extension is being loaded into."""
comptime ErrorMessagePointer = Optional[MutExternalPointer[Optional[MutExternalPointer[c_char]]]]
"""An entry point's second argument: where to put an error message, or NULL if the caller doesn't want one."""
comptime ApiRoutinesPointer = ImmExternalPointer[sqlite3_api_routines]
"""An entry point's third argument: SQLite's functions."""


def init_extension[
    register: def(mut db: Connection) raises thin -> None
](db: ConnectionPointer, pz_err_msg: ErrorMessagePointer, api: ApiRoutinesPointer) -> c_int:
    """Does the work of an extension's entry point.

    Points slight at the SQLite that is loading the extension, then calls `register` with the connection. The
    `Connection` is borrowed: it's only for use during `register`, and doesn't close the application's connection.
    If `register` raises, loading fails with the error's message, but anything it had already registered stays
    registered.

    The library must be built with `-D SQLITE_EXTENSION=<name>`; without it, slight would load a libsqlite3 of its
    own, which can't safely use another copy's connection.

    Parameters:
        register: Registers the extension's functions, collations or virtual tables on the connection.

    Args:
        db: The entry point's first argument.
        pz_err_msg: The entry point's second argument.
        api: The entry point's third argument.

    Returns:
        The entry point's result. On success it's `SQLITE_OK_LOAD_PERMANENTLY`, which keeps the library loaded
        until the process exits.
    """
    comptime assert SQLITE_EXTENSION_NAME != "" and not SQLITE_LINK_STATIC, (
        "build an extension with -D SQLITE_EXTENSION=<name>, a name no other extension uses, and without"
        " -D SQLITE_STATIC"
    )
    var table = ApiTable(api.unsafe_bitcast[NoneType]())
    try:
        install_extension_api(table)
        var connection = Connection.unsafe_borrow(db)
        register(connection)
    except e:
        _set_error_message(table, pz_err_msg, String(e))
        _keep_library_loaded()
        return SqliteResult.ERROR.value
    return SqliteResult.OK_LOAD_PERMANENTLY.value


struct _DlInfo:
    """C's `Dl_info`, which `dladdr()` fills in."""

    var file_name: Optional[ImmExternalPointer[c_char]]
    """The path of the library containing the address."""
    var file_base: Optional[ImmExternalPointer[NoneType]]
    """Where the library is loaded."""
    var symbol_name: Optional[ImmExternalPointer[c_char]]
    """The name of the nearest symbol."""
    var symbol_address: Optional[ImmExternalPointer[NoneType]]
    """The address of the nearest symbol."""

    def __init__(out self):
        """Creates an empty result."""
        self.file_name = None
        self.file_base = None
        self.symbol_name = None
        self.symbol_address = None


def _address_in_library() abi("C"):
    """Does nothing: its address tells `_keep_library_loaded` which library this is."""
    pass


def _keep_library_loaded():
    """Keeps this library loaded until the process exits, by opening it again and never closing it.

    SQLite closes the library when its entry point fails. `SQLITE_OK_LOAD_PERMANENTLY` prevents that only on
    success, but the connection may already have functions that point into the library.
    """
    var info = _DlInfo()
    var found = external_call["dladdr", c_int](_c_fn_ptr(_address_in_library), Pointer(to=info))
    if found == 0:
        return
    guard case .some(file_name) = info.file_name else:
        return
    try:
        var handle = OwnedDLHandle(String(unsafe_from_utf8_ptr=file_name), RTLD.LAZY)
        # Moved to memory that's never freed, so that its destructor doesn't close the library.
        unsafe_alloc[OwnedDLHandle](1).unsafe_write(handle^)
    except:
        pass


def _set_error_message(table: ApiTable, pz_err_msg: ErrorMessagePointer, message: String):
    """Stores an error message for SQLite, which frees it with `sqlite3_free()`.

    Allocates through `table` rather than `sqlite()`, which isn't available if installing the table failed.

    Args:
        table: SQLite's functions.
        pz_err_msg: Where to store the message.
        message: The message.
    """
    guard case .some(out_ptr) = pz_err_msg else:
        return
    guard case .some(address) = table.find("sqlite3_malloc") else:
        return
    comptime MallocFn = def(c_int) abi("C") thin -> Optional[MutExternalPointer[NoneType]]
    var malloc = Pointer(to=address).unsafe_bitcast[MallocFn]()[]
    var length = message.byte_length()
    guard case .some(raw) = malloc(c_int(length + 1)) else:
        return
    var copy = raw.unsafe_bitcast[Byte]()
    unsafe_memcpy(dest=copy, src=message.unsafe_ptr(), count=length)
    copy.unsafe_offset(length).unsafe_write(0)
    out_ptr.unsafe_write(copy.unsafe_bitcast[c_char]())
