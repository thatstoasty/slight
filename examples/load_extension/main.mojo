"""Load a SQLite extension, use it, and release it.

From this directory, `pixi run run` builds the extension and runs this example.
`pixi run build` only builds the extension.
"""
from std.os.path import exists
from std.sys import CompilationTarget

from slight import Connection, Row


def get_text(row: Row) raises -> String:
    return row.get[String](0)


def main() raises:
    comptime suffix = "dylib" if CompilationTarget.is_macos() else "so"
    var path = String(t"build/greet.{suffix}")
    if not exists(path):
        print("Extension not built:", path)
        print("Run `pixi run run` from examples/load_extension, which builds it first.")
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
    finally:
        loading^.disable_extension_loading()

    # 2. Use. Whatever the extension registered stays available after loading is disabled.
    print(conn.one_row("SELECT greet('world')", get_text))
    print(conn.one_row("SELECT greet(?)", get_text, ("slight",)))

    # With loading disabled, SQL can't pull in more libraries.
    try:
        _ = conn.one_row(String(t"SELECT load_extension('{path}')"), get_text)
    except e:
        print("load_extension() from SQL is refused:", e)

    # 3. Release. SQLite has no call to unload a single extension: its functions stay
    #    registered, and the library stays mapped, until the connection closes.
    #    Closing the connection is what unloads it.
    _ = conn^.close()

    # A new connection starts without the extension.
    var fresh = Connection.open_in_memory()
    try:
        _ = fresh.one_row("SELECT greet('again')", get_text)
    except e:
        print("After closing, a new connection has no greet():", e)
