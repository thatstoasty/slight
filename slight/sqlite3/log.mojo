"""The error log."""
from slight.sqlite3.api import sqlite
from slight.sqlite3.config import SQLITE_CONFIG_LOG
from slight.sqlite3.result import SQLITE_MISUSE
from slight.sqlite3.types import (
    _NULL_PTR,
    _VARIADIC_ARGS_ON_STACK,
    _VARIADIC_PAD,
    SQLITE_LINK_STATIC,
    ImmExternalPointer,
    MutExternalPointer,
)
from std.ffi import c_char, c_int, external_call


comptime LogCallbackFn = def(MutExternalPointer[NoneType], c_int, ImmExternalPointer[c_char]) abi("C") thin
"""Callback type for the error log set with `sqlite3_config(SQLITE_CONFIG_LOG, ...)`: the `pArg` pointer, the
result code and the message."""


def sqlite3_config_log(xLog: Optional[LogCallbackFn], pArg: Optional[MutPointer[NoneType, _]]) -> c_int:
    """Set The Error Log Callback.

    Calls `sqlite3_config(SQLITE_CONFIG_LOG, xLog, pArg)`, passing both as
    variadic arguments. SQLite calls `xLog(pArg, iErrCode, zMsg)` for each
    message written to the error log; a `None` callback turns logging off.

    Unlike most `sqlite3_config()` options, SQLite 3.42 and later accept it
    at any time; older versions only before SQLite is initialized (before
    the first connection opens) or after shutdown. No other thread may be
    using SQLite while it runs.

    Args:
        xLog: The callback, or `None` to stop logging.
        pArg: The pointer passed to `xLog` as its first argument. Ignored when `xLog` is `None`.

    Returns:
        SQLITE_OK on success, or SQLITE_MISUSE if this SQLite only accepts it before initialization,
        or in a loadable extension.
    """
    comptime if SQLITE_LINK_STATIC:
        if xLog and pArg:
            return external_call["sqlite3_config", c_int, num_fixed_args=1](
                SQLITE_CONFIG_LOG, xLog.value(), pArg.value()
            )
        # A NULL callback, so SQLite stops logging.
        return external_call["sqlite3_config", c_int, num_fixed_args=1](SQLITE_CONFIG_LOG, _NULL_PTR, _NULL_PTR)
    else:
        # Extensions aren't given this function: the host has already configured SQLite.
        guard case .some(func) = sqlite()._sqlite3_config else:
            return SQLITE_MISUSE
        comptime if _VARIADIC_ARGS_ON_STACK:
            if xLog and pArg:
                return func(
                    SQLITE_CONFIG_LOG,
                    _VARIADIC_PAD,
                    _VARIADIC_PAD,
                    _VARIADIC_PAD,
                    _VARIADIC_PAD,
                    _VARIADIC_PAD,
                    _VARIADIC_PAD,
                    _VARIADIC_PAD,
                    xLog.value(),
                    pArg.value(),
                )
            # A NULL callback, so SQLite stops logging.
            return func(
                SQLITE_CONFIG_LOG,
                _VARIADIC_PAD,
                _VARIADIC_PAD,
                _VARIADIC_PAD,
                _VARIADIC_PAD,
                _VARIADIC_PAD,
                _VARIADIC_PAD,
                _VARIADIC_PAD,
                _VARIADIC_PAD,
                _VARIADIC_PAD,
            )
        else:
            if xLog and pArg:
                return func(SQLITE_CONFIG_LOG, xLog.value(), pArg.value())
            return func(SQLITE_CONFIG_LOG, _VARIADIC_PAD, _VARIADIC_PAD)


def sqlite3_log(iErrCode: c_int, zFormat: ImmPointer[c_char, _]):
    """Error Logging Interface.

    This routine is used by SQLite internally to log error and warning
    messages. Applications can also use this interface to write messages
    to the SQLite error log. The format string and arguments follow
    printf conventions.

    Args:
        iErrCode: Error code associated with the message.
        zFormat: Printf-style format string.
    """
    comptime if SQLITE_LINK_STATIC:
        external_call["sqlite3_log", NoneType, num_fixed_args=2](iErrCode, zFormat)
    else:
        sqlite()._sqlite3_log(iErrCode, zFormat)


def sqlite3_log(iErrCode: c_int, zFormat: ImmPointer[c_char, _], zArg: ImmPointer[c_char, _]):
    """Error Logging Interface, with one string argument for the format.

    Calls `sqlite3_log(iErrCode, zFormat, zArg)`, passing `zArg` as a
    variadic argument. Use it with `zFormat` set to `"%s"` to log a message
    verbatim, without SQLite reading `%` sequences in it as format directives.

    Args:
        iErrCode: Error code associated with the message.
        zFormat: Printf-style format string with a single `%s` directive.
        zArg: The string that `zFormat`'s directive refers to.
    """
    comptime if SQLITE_LINK_STATIC:
        external_call["sqlite3_log", NoneType, num_fixed_args=2](iErrCode, zFormat, zArg)
    elif _VARIADIC_ARGS_ON_STACK:
        sqlite()._sqlite3_log(
            iErrCode,
            zFormat,
            _VARIADIC_PAD,
            _VARIADIC_PAD,
            _VARIADIC_PAD,
            _VARIADIC_PAD,
            _VARIADIC_PAD,
            _VARIADIC_PAD,
            zArg,
        )
    else:
        sqlite()._sqlite3_log(iErrCode, zFormat, zArg)
