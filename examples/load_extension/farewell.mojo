"""A minimal SQLite extension written in Mojo that adds `farewell(name)`, used by main.mojo.

Build it with `pixi run build` from this directory, which compiles it into a shared library with
`mojo build --emit shared-lib -D SQLITE_EXTENSION=farewell`. greet.c is the same kind of extension written in C.

`-D SQLITE_EXTENSION` makes slight call SQLite through the function table passed to the entry point, as
`SQLITE_EXTENSION_INIT2` does in C, so the extension works in any program that can load extensions. The name must
differ from that of other slight extensions loaded in the same process.
"""
from slight.extension import ApiRoutinesPointer, ConnectionPointer, ErrorMessagePointer, init_extension
from std.ffi import c_int

from slight import Connection, Context, FunctionFlags


def farewell(ctx: Context) raises -> Optional[String]:
    if case .some(name) = ctx.get_text(0):
        return String(t"Goodbye, {name}!")
    return None


def register(mut db: Connection) raises:
    db.create_scalar_function[farewell](
        "farewell", n_arg=1, flags=FunctionFlags.UTF8 | FunctionFlags.DETERMINISTIC | FunctionFlags.INNOCUOUS
    )


# SQLite derives the default entry point from the file name: "farewell.dylib" -> sqlite3_farewell_init.
@export
def sqlite3_farewell_init(
    db: ConnectionPointer, pz_err_msg: ErrorMessagePointer, api: ApiRoutinesPointer
) abi("C") -> c_int:
    return init_extension[register](db, pz_err_msg, api)
