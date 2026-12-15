from slight.sqlite3.api import sqlite
from slight.sqlite3.types import ImmExternalPointer
from std.ffi import c_char, c_int


def sqlite3_libversion() -> ImmExternalPointer[c_char]:
    """Get the SQLite library version string.

    Returns a pointer to a string containing the version of the SQLite
    library that is running. This corresponds to the SQLITE_VERSION
    string.

    Returns:
        Pointer to a null-terminated string containing the SQLite version.
    """
    return sqlite()._sqlite3_libversion()


def sqlite3_sourceid() -> ImmExternalPointer[c_char]:
    """Get the SQLite source ID.

    Returns a pointer to a string containing the date and time of
    the check-in (UTC) and a SHA1 hash of the entire source tree.

    Returns:
        Pointer to a string containing the SQLite source identifier.
    """
    return sqlite()._sqlite3_sourceid()


def sqlite3_libversion_number() -> c_int:
    """Get the SQLite library version number.

    Returns an integer equal to SQLITE_VERSION_NUMBER. The version
    number is in the format (X*1000000 + Y*1000 + Z) where X, Y, and Z
    are the major, minor, and release numbers respectively.

    Returns:
        The SQLite library version as an integer.
    """
    return sqlite()._sqlite3_libversion_number()
