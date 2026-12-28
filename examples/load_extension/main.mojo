"""Load SQLite extensions, use them, and release them.

There are two, each adding one SQL function: greet.c is written in C, and farewell.mojo in Mojo.

From this directory, `pixi run run` builds the extensions and runs this example.
`pixi run build` only builds the extensions.
"""
from std.os.path import exists
from std.sys import CompilationTarget

from slight import Connection, Row


def get_text(row: Row) raises -> String:
    return row.get[String](0)


def main() raises:
    comptime suffix = "dylib" if CompilationTarget.is_macos() else "so"
    var path = String(t"build/greet.{suffix}")
    var mojo_path = String(t"build/farewell.{suffix}")
    if not exists(path) or not exists(mojo_path):
        print("Extensions not built:", path, "and", mojo_path)
        print("Run `pixi run run` from examples/load_extension, which builds them first.")
        return

    var conn = Connection.open_in_memory()

    # 1. Load. Extension loading is off by default. Enabling it also turns on SQL's
    #    `load_extension()` function, so keep the window short: enable, load, disable.
    #    The guard won't compile unless `disable_extension_loading()` is called on it.
    var loading = conn.enable_extension_loading()
    try:
        # With no entry point, SQLite derives one from the file name: `sqlite3_greet_init`.
        # Pass it explicitly when the library's init function is named differently.
        conn.load_extension(path)
        # An extension written in Mojo loads the same way: `sqlite3_farewell_init`.
        conn.load_extension(mojo_path)
    finally:
        loading^.disable_extension_loading()

    # 2. Use. Whatever the extension registered stays available after loading is disabled.
    print(conn.one_row("SELECT greet('world')", get_text))
    print(conn.one_row("SELECT greet(?)", get_text, ("slight",)))
    print(conn.one_row("SELECT farewell('world')", get_text))

    # With loading disabled, SQL can't pull in more libraries.
    try:
        _ = conn.one_row(String(t"SELECT load_extension('{path}')"), get_text)
    except e:
        print("load_extension() from SQL is refused:", e)

    # 3. Release. SQLite has no call to unload a single extension: its functions stay
    #    registered, and the library stays mapped, until the connection closes.
    #    Closing the connection is what unloads it. (farewell's library stays mapped until the
    #    process exits, because its entry point returns `SQLITE_OK_LOAD_PERMANENTLY`.)
    _ = conn^.close()

    # A new connection starts without the extension.
    var fresh = Connection.open_in_memory()
    try:
        _ = fresh.one_row("SELECT greet('again')", get_text)
    except e:
        print("After closing, a new connection has no greet():", e)
    try:
        _ = fresh.one_row("SELECT farewell('again')", get_text)
    except e:
        print("After closing, a new connection has no farewell():", e)
