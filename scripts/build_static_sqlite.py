#!/usr/bin/env python3
"""Compile the SQLite amalgamation into a static archive for `-D SQLITE_STATIC` builds.

conda-forge's `sqlite` package ships only the shared library, so static builds need their own
libsqlite3.a. The default compile options mirror conda-forge's build, which the test suite runs
against; change them with -D/-U/--no-defaults.

    scripts/build_static_sqlite.py build/sqlite-amalgamation-3550000/sqlite3.c
    scripts/build_static_sqlite.py sqlite3.c -U ENABLE_SESSION -D MAX_VARIABLE_NUMBER=500000
    scripts/build_static_sqlite.py sqlite3.c --no-defaults -D THREADSAFE=1

If the archive already exists in the output directory it is reused as is, even if it was built
from another sqlite3.c or with other options: pass --force to rebuild. Prints the archive's path
on its last line.
"""

import argparse
import os
import shlex
import subprocess
import sys
import tempfile
from pathlib import Path

# Name (without the SQLITE_ prefix) -> value, or None for a bare `-DSQLITE_<name>`.
# `ENABLE_UPDATE_DELETE_LIMIT`, which conda-forge also sets, is left out: it needs a regenerated
# parser and does nothing in the amalgamation.
DEFAULT_OPTIONS: dict[str, str | None] = {
    "THREADSAFE": "1",
    "USE_URI": "1",
    "ENABLE_COLUMN_METADATA": None,
    "ENABLE_DBSTAT_VTAB": None,
    "ENABLE_EXPLAIN_COMMENTS": None,
    "ENABLE_FTS3": None,
    "ENABLE_FTS3_PARENTHESIS": None,
    "ENABLE_FTS3_TOKENIZER": None,
    "ENABLE_FTS4": None,
    "ENABLE_FTS5": None,
    "ENABLE_GEOPOLY": None,
    "ENABLE_MATH_FUNCTIONS": None,
    "ENABLE_PERCENTILE": None,
    "ENABLE_PREUPDATE_HOOK": None,
    "ENABLE_RTREE": None,
    "ENABLE_SESSION": None,
    "ENABLE_STAT4": None,
    "ENABLE_STMTVTAB": None,
    "ENABLE_UNLOCK_NOTIFY": None,
    "LIKE_DOESNT_MATCH_BLOBS": None,
    "MAX_EXPR_DEPTH": "10000",
    "SOUNDEX": None,
}


def option_name(name: str) -> str:
    """Strips the optional `SQLITE_` prefix: `SQLITE_ENABLE_FTS5` and `ENABLE_FTS5` are the same option."""
    return name.removeprefix("SQLITE_")


def parse_define(text: str) -> tuple[str, str | None]:
    """Parses `NAME` or `NAME=VALUE`."""
    name, sep, value = text.partition("=")
    if not name:
        raise argparse.ArgumentTypeError(f"expected NAME or NAME=VALUE, got {text!r}")
    return option_name(name), value if sep else None


def resolve_options(
    defines: list[tuple[str, str | None]], undefines: list[str], no_defaults: bool
) -> dict[str, str | None]:
    """Applies -U then -D to the defaults (or to nothing, with --no-defaults)."""
    options = {} if no_defaults else dict(DEFAULT_OPTIONS)
    for name in undefines:
        if options.pop(option_name(name), False) is False:
            print(f"warning: -U {name}: not among the options in use", file=sys.stderr)
    for name, value in defines:
        options[name] = value
    return options


def compiler_flags(options: dict[str, str | None]) -> list[str]:
    return [f"-DSQLITE_{name}" if value is None else f"-DSQLITE_{name}={value}" for name, value in options.items()]


def main() -> int:
    defaults = "\n".join(f"  SQLITE_{n}" + ("" if v is None else f"={v}") for n, v in DEFAULT_OPTIONS.items())
    parser = argparse.ArgumentParser(
        description=__doc__,
        epilog=f"default compile options:\n{defaults}",
        formatter_class=argparse.RawDescriptionHelpFormatter,
    )
    parser.add_argument("source", type=Path, help="path to the amalgamation's sqlite3.c")
    parser.add_argument(
        "--output-dir",
        type=Path,
        default=Path("build/sqlite-static"),
        help="where to write libsqlite3.a (default: build/sqlite-static)",
    )
    parser.add_argument(
        "-D",
        "--define",
        dest="defines",
        action="append",
        type=parse_define,
        default=[],
        metavar="NAME[=VALUE]",
        help="add a compile option, or change a default's value (SQLITE_ prefix optional; repeatable)",
    )
    parser.add_argument(
        "-U",
        "--undefine",
        dest="undefines",
        action="append",
        default=[],
        metavar="NAME",
        help="drop a default compile option (SQLITE_ prefix optional; repeatable)",
    )
    parser.add_argument("--no-defaults", action="store_true", help="start from no compile options instead of the defaults")
    parser.add_argument("--force", action="store_true", help="rebuild even if the archive already exists")
    parser.add_argument("--cc", default=os.environ.get("CC", "cc"), help="C compiler (default: $CC, else cc)")
    args = parser.parse_args()

    archive = args.output_dir / "libsqlite3.a"
    if archive.is_file() and not args.force:
        print(f"Already built: {archive} (pass --force to rebuild)", file=sys.stderr)
        print(archive)
        return 0
    if not args.source.is_file():
        parser.error(f"{args.source} does not exist")

    flags = compiler_flags(resolve_options(args.defines, args.undefines, args.no_defaults))
    args.output_dir.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=args.output_dir) as tmp:
        obj = Path(tmp) / "sqlite3.o"
        cmd = [*shlex.split(args.cc), "-c", "-O2", "-fPIC", *flags, "-o", str(obj), str(args.source)]
        print(" ".join(shlex.quote(part) for part in cmd), file=sys.stderr)
        subprocess.run(cmd, check=True)
        # Build next to the final path and rename, so a failed run never leaves a partial archive
        # that a later run would skip rebuilding.
        staged = Path(tmp) / "libsqlite3.a"
        subprocess.run(["ar", "rcs", str(staged), str(obj)], check=True)
        staged.replace(archive)
    print(archive)
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except subprocess.CalledProcessError as e:
        print(f"error: {Path(e.cmd[0]).name} exited with status {e.returncode}", file=sys.stderr)
        sys.exit(e.returncode or 1)
