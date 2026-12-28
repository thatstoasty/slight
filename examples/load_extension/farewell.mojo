"""A minimal SQLite extension written in Mojo that adds `farewell(name)`, used by main.mojo.

Build it with `pixi run build` from this directory, which compiles it into a shared library with
`mojo build --emit shared-lib`. greet.c is the same kind of extension written in C.

A C extension calls SQLite through the `sqlite3_api_routines` table passed to its entry point. slight
loads libsqlite3 itself instead, so this extension must find the same library file its host is using (see
"Configuring the SQLite Library Path" in the README). A host with another copy of SQLite, such as one linked statically into
the program, would pass it a connection that its own copy can't safely use.
"""
from slight.sqlite3.context import sqlite3_context
from slight.sqlite3.db import sqlite3_connection
from slight.sqlite3.extension import sqlite3_api_routines
from slight.sqlite3.udf import sqlite3_create_scalar_function
from slight.sqlite3.value import sqlite3_value
from std.ffi import c_char, c_int

from slight import Context, FunctionFlags, ImmExternalPointer, MutExternalPointer, SqliteResult


def farewell(
    ctx: MutExternalPointer[sqlite3_context],
    argc: c_int,
    argv: MutExternalPointer[MutExternalPointer[sqlite3_value]],
) abi("C"):
    var context = Context(ctx, argc, argv)
    if case .some(name) = context.get_text(0):
        context.result_text(String(t"Goodbye, {name}!"))
    else:
        context.result_null()


# SQLite derives the default entry point from the file name: "farewell.dylib" -> sqlite3_farewell_init.
@export
def sqlite3_farewell_init(
    db: MutExternalPointer[sqlite3_connection],
    pz_err_msg: MutExternalPointer[MutExternalPointer[c_char]],
    api: ImmExternalPointer[sqlite3_api_routines],
) abi("C") -> c_int:
    # The host owns `db`. Wrapping it in a `Connection` would close it, so register through the C API.
    comptime flags = FunctionFlags.UTF8 | FunctionFlags.DETERMINISTIC | FunctionFlags.INNOCUOUS
    var rc = sqlite3_create_scalar_function(
        db,
        "farewell".as_c_string_span().ptr(),
        nArg=1,
        eTextRep=flags.value,
        pApp=Optional[MutExternalPointer[NoneType]](None),
        xFunc=farewell,
        xDestroy=None,
    )
    if rc != SqliteResult.OK:
        return rc

    # slight's handle to libsqlite3 is freed when the process exits, by code that may be in this library.
    # This result keeps the library mapped until then, instead of only until the connection closes.
    return SqliteResult.OK_LOAD_PERMANENTLY.value
