"""Builds an extension with slight and loads it into programs that aren't written in Mojo.

Each test runs a script in a new Python process: extensions stay loaded until the process exits, and a crash, even one
while exiting, fails only that test. SQLITE_LIB_PATH names a missing file, so an extension that tried to load a
libsqlite3 of its own instead of using the host's would abort.
"""

import fcntl
import os
import shutil
import subprocess
import sys
import textwrap
from pathlib import Path

import pytest

ROOT = Path(__file__).parents[2]
SOURCE = ROOT / "test/integration/data/probe_extension.mojo"
LIBRARY_SUFFIX = "dylib" if sys.platform == "darwin" else "so"

# `pixi run integration_tests` selects tests with `-m mojo`.
pytestmark = pytest.mark.mojo

# Loads another copy of libsqlite3 with ctypes, `copy`, and opens connections with it.
CTYPES_HOST = """
import ctypes, sys
from ctypes import c_char_p, c_int, c_void_p, byref

copy = ctypes.CDLL(sys.argv[1])
copy.sqlite3_column_text.restype = c_char_p
copy.sqlite3_errmsg.restype = c_char_p

def open_db(lib):
    db = c_void_p()
    assert lib.sqlite3_open(b":memory:", byref(db)) == 0
    assert lib.sqlite3_enable_load_extension(db, 1) == 0
    return db

def load(lib, db, path):
    message = c_char_p()
    code = lib.sqlite3_load_extension(db, path.encode(), None, byref(message))
    return code, message.value

def query(lib, db, sql):
    stmt = c_void_p()
    assert lib.sqlite3_prepare_v2(db, sql.encode(), -1, byref(stmt), None) == 0, lib.sqlite3_errmsg(db)
    assert lib.sqlite3_step(stmt) == 100, lib.sqlite3_errmsg(db)
    value = lib.sqlite3_column_text(stmt, 0)
    assert lib.sqlite3_finalize(stmt) == 0
    return value.decode()
"""

PYTHON_HOST = """
import sqlite3, sys

def connect():
    db = sqlite3.connect(":memory:", check_same_thread=False)
    db.enable_load_extension(True)
    return db
"""

# Python's own SQLite must load first: macOS would otherwise see that `copy` has its install name, and reuse it.
TWO_COPIES_HOST = PYTHON_HOST + CTYPES_HOST + """
import _sqlite3
python_copy = ctypes.CDLL(_sqlite3.__file__)
address = lambda lib: ctypes.cast(lib.sqlite3_step, c_void_p).value
assert address(python_copy) != address(copy), "there is only one copy of SQLite in this process"
"""


@pytest.fixture(scope="session")
def build(tmp_path_factory, worker_id):
    """Returns a function that builds the extension under a name, once for all pytest-xdist workers."""
    shared = tmp_path_factory.getbasetemp()
    if worker_id != "master":
        shared = shared.parent

    def build_extension(name, *defines):
        output = shared / f"{name}.{LIBRARY_SUFFIX}"
        with open(shared / f"{name}.lock", "w") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX)
            if not output.exists():
                partial = output.with_name(f"{name}.partial")
                command = ["mojo", "build", "--emit", "shared-lib", "-D", "ASSERT=all", "-D", f"SQLITE_EXTENSION={name}"]
                for define in defines:
                    command += ["-D", define]
                command += ["-I", str(ROOT), str(SOURCE), "-o", str(partial)]
                result = subprocess.run(command, capture_output=True, text=True, stdin=subprocess.DEVNULL)
                assert result.returncode == 0, result.stderr
                partial.rename(output)
        return str(output)

    return build_extension


@pytest.fixture
def sqlite_copy(tmp_path):
    """A copy of this environment's libsqlite3. The dynamic loader treats it as a different library."""
    library = Path(sys.prefix) / "lib" / f"libsqlite3.{LIBRARY_SUFFIX}"
    return shutil.copy(library.resolve(), tmp_path / f"libcopy.{LIBRARY_SUFFIX}")


def run(host, script, *args):
    """Runs a script in a new process and returns what it printed."""
    result = subprocess.run(
        [sys.executable, "-c", host + textwrap.dedent(script), *map(str, args)],
        capture_output=True,
        text=True,
        stdin=subprocess.DEVNULL,
        env={**os.environ, "SQLITE_LIB_PATH": "/nonexistent/libsqlite3"},
        timeout=60,
    )
    assert result.returncode == 0, f"exit code {result.returncode}\n{result.stdout}\n{result.stderr}"
    return result.stdout.splitlines()


def test_everything_registered_works(build):
    output = run(
        PYTHON_HOST,
        """
        db = connect()
        db.load_extension(sys.argv[1])
        db.executescript("CREATE TABLE t(x); INSERT INTO t VALUES ('a'), ('c'), ('b');")
        print(db.execute("SELECT probe_version() = sqlite_version()").fetchone()[0])
        print(db.execute("SELECT probe_sum(value) FROM generate_series(1, 100)").fetchone()[0])
        print(*[x for x, in db.execute("SELECT x FROM t ORDER BY x COLLATE probe_reversed")])
        print(db.execute("SELECT probe_count()").fetchone()[0])
        print(db.execute("SELECT probe_repeat('ab', 2), probe_repeat(NULL, 2)").fetchone())
        print(db.execute("SELECT probe_product(value) FROM generate_series(1, 5)").fetchone()[0])
        window = "OVER (ORDER BY value ROWS 1 PRECEDING)"
        print(db.execute(f"SELECT probe_window_product(value) {window} FROM generate_series(1, 4)").fetchall())
        try:
            db.execute("SELECT probe_fail()").fetchone()
        except sqlite3.OperationalError as e:
            print(e)
        """,
        build("probe"),
    )
    assert output[:5] == ["1", "5050", "c b a", "3", "('abab', None)"]
    assert output[5:7] == ["120", "[(1,), (2,), (6,), (12,)]"]
    assert "failed on purpose" in output[7]


def test_functions_not_given_to_extensions_raise(build):
    (output,) = run(
        PYTHON_HOST,
        """
        db = connect()
        db.load_extension(sys.argv[1])
        print(db.execute("SELECT probe_unavailable()").fetchone()[0])
        """,
        build("probe"),
    )
    assert "sqlite3_enable_load_extension is not available" in output
    assert "SQLITE_MISUSE" in output


def test_host_connection_stays_open_and_can_be_closed(build, sqlite_copy):
    output = run(
        CTYPES_HOST,
        """
        for _ in range(20):
            db = open_db(copy)
            code, message = load(copy, db, sys.argv[2])
            assert code == 0, message
            query(copy, db, "SELECT sum(value) FROM generate_series(1, 3)")
            # Fails with SQLITE_BUSY if the extension left a statement open.
            assert copy.sqlite3_close(db) == 0
        print("closed")
        """,
        sqlite_copy,
        build("probe"),
    )
    assert output == ["closed"]


def test_loading_from_many_threads(build):
    output = run(
        PYTHON_HOST,
        """
        import threading
        barrier = threading.Barrier(16)
        results = []
        def work():
            db = connect()
            barrier.wait()
            db.load_extension(sys.argv[1])
            results.append(db.execute("SELECT probe_sum(value) FROM generate_series(1, 100)").fetchone()[0])
            db.close()
        threads = [threading.Thread(target=work) for _ in range(16)]
        for t in threads: t.start()
        for t in threads: t.join()
        print(results == [5050] * 16)
        """,
        build("probe"),
    )
    assert output == ["True"]


def test_two_extensions_with_different_sqlite_copies(build, sqlite_copy):
    """Each extension must call the copy that loaded it, not share one handle."""
    output = run(
        TWO_COPIES_HOST,
        """
        first = connect()
        first.load_extension(sys.argv[2])
        second = open_db(copy)
        code, message = load(copy, second, sys.argv[3])
        assert code == 0, message
        for _ in range(3):
            print(first.execute("SELECT probe_sum(value) FROM generate_series(1, 10)").fetchone()[0])
            print(query(copy, second, "SELECT other_sum(value) FROM generate_series(1, 100)"))
        """,
        sqlite_copy,
        build("probe"),
        build("other"),
    )
    assert output == ["55", "5050"] * 3


def test_one_extension_cannot_serve_two_sqlite_copies(build, sqlite_copy):
    output = run(
        TWO_COPIES_HOST,
        """
        first = connect()
        first.load_extension(sys.argv[2])
        second = open_db(copy)
        code, message = load(copy, second, sys.argv[2])
        print(code, message.decode())
        print(first.execute("SELECT probe_sum(value) FROM generate_series(1, 10)").fetchone()[0])
        """,
        sqlite_copy,
        build("probe"),
    )
    assert output[0].startswith("1 ")
    assert "another copy of SQLite in this process has already loaded an extension named 'probe'" in output[0]
    assert output[1] == "55"


def test_error_from_register_fails_the_load(build):
    """What was registered before the error must still work, though SQLite closes its handle to the library."""
    output = run(
        PYTHON_HOST,
        """
        for _ in range(3):
            db = connect()
            try:
                db.load_extension(sys.argv[1])
            except sqlite3.OperationalError as e:
                print(e)
            print(db.execute("SELECT failing_version() = sqlite_version()").fetchone()[0])
            db.close()
        db = connect()
        db.load_extension(sys.argv[2])
        print(db.execute("SELECT probe_sum(1)").fetchone()[0])
        """,
        build("failing", "FAIL_TO_REGISTER"),
        build("probe"),
    )
    assert output == ["error during initialization: can't register failing", "1"] * 3 + ["1"]


def test_sqlite_too_old(build, sqlite_copy):
    """An old SQLite's table is shorter. The missing slots point at unmapped memory here, so reading one crashes."""
    (output,) = run(
        CTYPES_HOST,
        """
        import mmap
        tables = []
        EntryPoint = ctypes.CFUNCTYPE(c_int, c_void_p, c_void_p, c_void_p)
        entry_point = EntryPoint(lambda db, message, table: tables.append(table) or 0)
        copy.sqlite3_auto_extension(entry_point)
        db = open_db(copy)

        # `sqlite3_db_name`, from 3.39.0, is the first missing slot. It's slot 256; the table must end at a page's end.
        SLOTS, SLOT_SIZE, PAGE = 256, 8, mmap.PAGESIZE
        libc = ctypes.CDLL(None)
        pages = mmap.mmap(-1, 2 * PAGE)
        start = ctypes.addressof(ctypes.c_char.from_buffer(pages))
        assert libc.mprotect(c_void_p(start + PAGE), ctypes.c_size_t(PAGE), 0) == 0
        old_table = start + PAGE - SLOTS * SLOT_SIZE
        ctypes.memmove(old_table, tables[0], SLOTS * SLOT_SIZE)
        old_version = ctypes.CFUNCTYPE(c_int)(lambda: 3038005)
        c_void_p.from_address(old_table + 67 * SLOT_SIZE).value = ctypes.cast(old_version, c_void_p).value

        extension = ctypes.CDLL(sys.argv[2])
        message = c_char_p()
        code = extension.sqlite3_extension_init(db, byref(message), c_void_p(old_table))
        print(code, message.value.decode(), flush=True)
        copy.sqlite3_free(message)
        import os
        os._exit(0)  # The page can't be unmapped cleanly while ctypes still refers to it.
        """,
        sqlite_copy,
        build("probe"),
    )
    assert output == "1 SQLite 3038005 does not provide sqlite3_db_name to extensions"
