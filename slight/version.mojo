"""The version of the SQLite library slight loaded at runtime."""

from slight.api import sqlite_ffi


def version() -> String:
    """Returns the version of the loaded libsqlite3, e.g. `3.55.0`.

    slight loads SQLite at runtime, so this is the library actually in use, which may differ
    from the version slight was tested with.

    Returns:
        The version string.
    """
    return String(StringSpan(unsafe_from_utf8=sqlite_ffi()[].version()))


def version_number() -> Int:
    """Returns the version of the loaded libsqlite3 as a number, e.g. `3055000` for 3.55.0.

    Returns:
        `major * 1000000 + minor * 1000 + patch`.
    """
    return Int(sqlite_ffi()[].library_version_number())
