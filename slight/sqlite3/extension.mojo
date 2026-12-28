"""Loading extensions, and registering ones that load automatically."""
from slight.sqlite3.api import sqlite
from slight.sqlite3.db import sqlite3_connection
from slight.sqlite3.types import SQLITE_LINK_STATIC, FunctionUnavailableError, ImmExternalPointer, MutExternalPointer
from std.ffi import c_char, c_int, external_call


struct sqlite3_api_routines(Movable):
    """SQLite API Routines.

    This struct contains function pointers for all the SQLite C API routines.
    It is used when registering extensions with `sqlite3_auto_extension()`.
    """

    pass


comptime ExtensionEntrypointCallbackFn = def(
    MutExternalPointer[sqlite3_connection],
    MutExternalPointer[MutExternalPointer[c_char]],
    ImmExternalPointer[sqlite3_api_routines],
) abi("C") thin -> c_int
"""Callback type for registering SQLite extensions."""
comptime CancelExtensionCallbackFn = def() abi("C") thin -> c_int
"""Callback type for canceling the loading of an SQLite extension."""


def sqlite3_load_extension(
    db: MutPointer[sqlite3_connection, _],
    zFile: ImmPointer[c_char, _],
    zProc: Optional[ImmPointer[c_char, _]],
    pzErrMsg: MutPointer[Optional[MutPointer[c_char, _]], _],
) raises FunctionUnavailableError -> c_int:
    """Load An Extension.

    This routine attempts to load an SQLite extension library from the file
    named by zFile. If zProc is not NULL, it is the name of the entry point
    to use for loading the extension. If zProc is NULL, SQLite uses a default
    entry point name. If an error occurs, an error message is returned via
    pzErrMsg (which must be freed using sqlite3_free()).

    Extension loading must be enabled using sqlite3_enable_load_extension()
    before this function can be called.

    Args:
        db: Database connection handle.
        zFile: Path to the extension library file.
        zProc: Entry point name (NULL for default).
        pzErrMsg: OUT: Error message pointer (must be freed with sqlite3_free).

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_load_extension`.
    """
    # return sqlite()._fn_sqlite3_load_extension(db, zFile, zProc, pzErrMsg)
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_load_extension", c_int](db, zFile, zProc, pzErrMsg)
    else:
        guard case .some(func) = sqlite()._sqlite3_load_extension else:
            raise FunctionUnavailableError("sqlite3_load_extension")
        return func(db, zFile, zProc, pzErrMsg)


def sqlite3_enable_load_extension(
    db: MutPointer[sqlite3_connection, _], onoff: c_int
) raises FunctionUnavailableError -> c_int:
    """Enable Or Disable Extension Loading.

    This routine enables or disables the sqlite3_load_extension() interface.
    Extension loading is off by default for security reasons. An application
    must explicitly enable extension loading before extensions can be loaded.

    Args:
        db: Database connection handle.
        onoff: 1 to enable extension loading, 0 to disable.

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_enable_load_extension`.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_enable_load_extension", c_int](db, onoff)
    else:
        guard case .some(func) = sqlite()._sqlite3_enable_load_extension else:
            raise FunctionUnavailableError("sqlite3_enable_load_extension")
        return func(db, onoff)


def sqlite3_auto_extension(xEntryPoint: ExtensionEntrypointCallbackFn) -> c_int:
    """Register An Auto-Extension.

    This routine registers an extension entry point that is automatically
    invoked whenever a new database connection is created. The extension
    is loaded into each database connection that is created after the
    auto-extension is registered.

    Args:
        xEntryPoint: Extension initialization function.

    Returns:
        SQLITE_OK on success, or an error code on failure.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_auto_extension", c_int](xEntryPoint)
    else:
        return sqlite()._sqlite3_auto_extension(xEntryPoint)


def sqlite3_cancel_auto_extension(xEntryPoint: ExtensionEntrypointCallbackFn) -> c_int:
    """Cancel An Auto-Extension.

    This routine unregisters an extension entry point that was previously
    registered using sqlite3_auto_extension(). The extension will no longer
    be automatically loaded into new database connections.

    Args:
        xEntryPoint: Extension initialization function to unregister.

    Returns:
        1 if the extension was found and canceled, 0 otherwise.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_cancel_auto_extension", c_int](xEntryPoint)
    else:
        return sqlite()._sqlite3_cancel_auto_extension(xEntryPoint)


def sqlite3_reset_auto_extension() -> c_int:
    """Reset The Automatic Extension Loading.

    This routine disables all automatic extensions previously registered
    using sqlite3_auto_extension(). This is useful when shutting down
    the application or when you want to start fresh with a new set of
    auto-extensions.

    Returns:
        Always returns SQLITE_OK.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_reset_auto_extension", c_int]()
    else:
        return sqlite()._sqlite3_reset_auto_extension()
