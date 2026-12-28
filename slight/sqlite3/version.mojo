"""The version of the SQLite library in use."""
from slight.sqlite3.api import sqlite
from slight.sqlite3.types import SQLITE_LINK_STATIC, ImmExternalPointer
from std.ffi import c_char, c_int, external_call


def sqlite3_libversion() -> ImmExternalPointer[c_char]:
    """Get the SQLite library version string.

    Returns a pointer to a string containing the version of the SQLite
    library that is running. This corresponds to the SQLITE_VERSION
    string.

    Returns:
        Pointer to a null-terminated string containing the SQLite version.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_libversion", Pointer[c_char, ImmUntrackedOrigin]]()
    else:
        return sqlite()._sqlite3_libversion()


def sqlite3_sourceid() -> ImmExternalPointer[c_char]:
    """Get the SQLite source ID.

    Returns a pointer to a string containing the date and time of
    the check-in (UTC) and a SHA1 hash of the entire source tree.

    Returns:
        Pointer to a string containing the SQLite source identifier.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_sourceid", ImmExternalPointer[c_char]]()
    else:
        return sqlite()._sqlite3_sourceid()


def sqlite3_libversion_number() -> c_int:
    """Get the SQLite library version number.

    Returns an integer equal to SQLITE_VERSION_NUMBER. The version
    number is in the format (X*1000000 + Y*1000 + Z) where X, Y, and Z
    are the major, minor, and release numbers respectively.

    Returns:
        The SQLite library version as an integer.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_libversion_number", c_int]()
    else:
        return sqlite()._sqlite3_libversion_number()
