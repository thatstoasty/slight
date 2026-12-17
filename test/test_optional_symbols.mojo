"""Loading a libsqlite3 that lacks optional C API functions.

On macOS this loads the system `/usr/lib/libsqlite3.dylib`, which is built
without `sqlite3_load_extension` and `sqlite3_unlock_notify`. Before optional
symbols were resolved separately, loading it aborted the whole process; calling a
missing one now raises `FunctionUnavailableError`.

The library is chosen once per process, so this file sets `SQLITE_LIB_PATH`
in `main` before anything touches SQLite, and must stay a separate test file.
"""
from harness import run_suite
from slight.connection import Connection
from slight.sqlite3.types import SQLITE_LINK_STATIC
from std import os
from std.ffi import CompilationTarget
from std.testing import TestSuite, assert_equal, assert_raises


comptime SYSTEM_SQLITE = "/usr/lib/libsqlite3.dylib"


def test_library_without_optional_functions_is_usable() raises:
    # Static builds link SQLite into the binary, so there is no library to swap out.
    comptime if not CompilationTarget.is_macos() or SQLITE_LINK_STATIC:
        return

    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE t(x INTEGER); INSERT INTO t VALUES (1), (2);")
    assert_equal(db.one_column[Int64]("SELECT sum(x) FROM t"), 3)


def test_missing_function_raises_instead_of_aborting() raises:
    # Static builds link SQLite into the binary, so there is no library to swap out.
    comptime if not CompilationTarget.is_macos() or SQLITE_LINK_STATIC:
        return

    var db = Connection.open_in_memory()
    with assert_raises(contains="sqlite3_enable_load_extension is not available"):
        var load_guard = db.enable_extension_loading()
        load_guard^.disable_extension_loading()
    with assert_raises(contains="sqlite3_load_extension is not available"):
        db.load_extension("does_not_matter")


def main() raises:
    comptime if CompilationTarget.is_macos():
        _ = os.setenv("SQLITE_LIB_PATH", SYSTEM_SQLITE)
    run_suite(TestSuite.discover_tests[__functions_in_module()]())
