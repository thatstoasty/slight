"""Creating scalar, aggregate and window SQL functions."""
from slight.sqlite3.api import sqlite
from slight.sqlite3.context import sqlite3_context
from slight.sqlite3.db import sqlite3_connection
from slight.sqlite3.types import _NULL_PTR, SQLITE_LINK_STATIC, FunctionUnavailableError, MutExternalPointer, _c_fn_ptr
from slight.sqlite3.value import ResultDestructorFn, sqlite3_value
from std.ffi import c_char, c_int, external_call


comptime ScalarFnCallback = def(
    MutExternalPointer[sqlite3_context],
    c_int,
    MutExternalPointer[MutExternalPointer[sqlite3_value]],
) abi("C") thin
"""Callback type for scalar SQL functions.

The callback receives:
- The SQL function context pointer.
- The number of arguments (argc).
- A pointer to the array of argument values (argv).

Use `Context` to conveniently access arguments and set results.
"""

comptime AggStepCallback = def(
    MutExternalPointer[sqlite3_context],
    c_int,
    MutExternalPointer[MutExternalPointer[sqlite3_value]],
) abi("C") thin
"""Callback type for the step function of an aggregate SQL function.

Called once for each row in an aggregate group.
"""

comptime AggFinalCallback = def(MutExternalPointer[sqlite3_context]) abi("C") thin
"""Callback type for the finalize function of an aggregate SQL function.

Called once after all rows have been processed to compute the final result.
"""

comptime WindowValueCallback = def(MutExternalPointer[sqlite3_context]) abi("C") thin
"""Callback type for the value function of a window aggregate function.

Returns the current value of the aggregate without finalizing.
"""

comptime WindowInverseCallback = def(
    MutExternalPointer[sqlite3_context],
    c_int,
    MutExternalPointer[MutExternalPointer[sqlite3_value]],
) abi("C") thin
"""Callback type for the inverse function of a window aggregate function.

Called when a row leaves the window frame.
"""


def sqlite3_remove_function(
    db: MutPointer[sqlite3_connection, _],
    zFunctionName: ImmPointer[c_char, _],
    nArg: c_int,
) -> c_int:
    """Create Or Redefine SQL Functions.

    This function is used to add SQL functions or aggregates or to redefine
    the behavior of existing SQL functions or aggregates. The function
    registers scalar or aggregate functions with a database connection.

    Args:
        db: Database connection handle.
        zFunctionName: Name of the function to create.
        nArg: Number of arguments the function accepts (-1 for variable).

    Returns:
        SQLITE_OK on success, or an error code on failure.
    """
    var eTextRep = c_int(0)
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_create_function_v2", c_int](
            db,
            zFunctionName,
            nArg,
            eTextRep,
            _NULL_PTR,
            _NULL_PTR,
            _NULL_PTR,
            _NULL_PTR,
            _NULL_PTR,
        )
    else:
        return sqlite()._sqlite3_create_function_v2(
            db,
            zFunctionName,
            nArg,
            eTextRep,
            _NULL_PTR,
            _NULL_PTR,
            _NULL_PTR,
            _NULL_PTR,
            _NULL_PTR,
        )


def sqlite3_create_scalar_function(
    db: MutPointer[sqlite3_connection, _],
    zFunctionName: ImmPointer[c_char, _],
    nArg: c_int,
    eTextRep: c_int,
    pApp: Optional[MutPointer[NoneType, _]],
    xFunc: ScalarFnCallback,
    xDestroy: Optional[ResultDestructorFn],
) -> c_int:
    """Adds a scalar SQL function or redefines the behavior of an existing scalar SQL function.

    Args:
        db: Database connection handle.
        zFunctionName: Name of the function to create.
        nArg: Number of arguments the function accepts (-1 for variable).
        eTextRep: Text encoding and other flags (SQLITE_UTF8, etc.).
        pApp: User data pointer passed to function callbacks, or `None` for NULL.
        xFunc: Scalar function implementation.
        xDestroy: Destructor SQLite calls on `pApp` when the function is deleted, or `None` for NULL.

    Returns:
        SQLITE_OK on success, or an error code on failure.
    """
    # `pApp` passes through as is, since `None` is represented as NULL. The
    # destructor is unwrapped instead of relying on `Optional`'s layout for a
    # function type.
    if xDestroy:
        comptime if SQLITE_LINK_STATIC:
            return external_call["sqlite3_create_function_v2", c_int](
                db,
                zFunctionName,
                nArg,
                eTextRep,
                pApp,
                _c_fn_ptr(xFunc),
                _NULL_PTR,
                _NULL_PTR,
                _c_fn_ptr(xDestroy.value()),
            )
        else:
            return sqlite()._sqlite3_create_function_v2(
                db,
                zFunctionName,
                nArg,
                eTextRep,
                pApp,
                xFunc,
                _NULL_PTR,
                _NULL_PTR,
                xDestroy.value(),
            )
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_create_function_v2", c_int](
            db,
            zFunctionName,
            nArg,
            eTextRep,
            pApp,
            _c_fn_ptr(xFunc),
            _NULL_PTR,
            _NULL_PTR,
            _NULL_PTR,
        )
    else:
        return sqlite()._sqlite3_create_function_v2(
            db,
            zFunctionName,
            nArg,
            eTextRep,
            pApp,
            xFunc,
            _NULL_PTR,
            _NULL_PTR,
            _NULL_PTR,
        )


def sqlite3_create_aggregate_function(
    db: MutPointer[sqlite3_connection, _],
    zFunctionName: ImmPointer[c_char, _],
    nArg: c_int,
    eTextRep: c_int,
    pApp: Optional[MutPointer[NoneType, _]],
    xStep: AggStepCallback,
    xFinal: AggFinalCallback,
    xDestroy: Optional[ResultDestructorFn],
) -> c_int:
    """Adds an aggregate SQL function or redefines the behavior of an existing aggregate SQL function.

    Args:
        db: Database connection handle.
        zFunctionName: Name of the function to create.
        nArg: Number of arguments the function accepts (-1 for variable).
        eTextRep: Text encoding and other flags (SQLITE_UTF8, etc.).
        pApp: User data pointer passed to function callbacks, or `None` for NULL.
        xStep: Aggregate step function.
        xFinal: Aggregate finalization function.
        xDestroy: Destructor SQLite calls on `pApp` when the function is deleted, or `None` for NULL.

    Returns:
        SQLITE_OK on success, or an error code on failure.
    """
    # See `sqlite3_create_scalar_function` for why `xDestroy` is unwrapped.
    if xDestroy:
        comptime if SQLITE_LINK_STATIC:
            return external_call["sqlite3_create_function_v2", c_int](
                db,
                zFunctionName,
                nArg,
                eTextRep,
                pApp,
                _NULL_PTR,
                _c_fn_ptr(xStep),
                _c_fn_ptr(xFinal),
                _c_fn_ptr(xDestroy.value()),
            )
        else:
            return sqlite()._sqlite3_create_function_v2(
                db, zFunctionName, nArg, eTextRep, pApp, _NULL_PTR, xStep, xFinal, xDestroy.value()
            )
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_create_function_v2", c_int](
            db, zFunctionName, nArg, eTextRep, pApp, _NULL_PTR, _c_fn_ptr(xStep), _c_fn_ptr(xFinal), _NULL_PTR
        )
    else:
        return sqlite()._sqlite3_create_function_v2(
            db, zFunctionName, nArg, eTextRep, pApp, _NULL_PTR, xStep, xFinal, _NULL_PTR
        )


def sqlite3_create_window_function(
    db: MutPointer[sqlite3_connection, _],
    zFunctionName: ImmPointer[c_char, _],
    nArg: c_int,
    eTextRep: c_int,
    pApp: Optional[MutPointer[NoneType, _]],
    xStep: AggStepCallback,
    xFinal: AggFinalCallback,
    xValue: WindowValueCallback,
    xInverse: WindowInverseCallback,
    xDestroy: Optional[ResultDestructorFn],
) raises FunctionUnavailableError -> c_int:
    """Adds a window aggregate SQL function or redefines the behavior of an existing window aggregate SQL function.

    Args:
        db: Database connection handle.
        zFunctionName: Name of the function to create.
        nArg: Number of arguments the function accepts (-1 for variable).
        eTextRep: Text encoding and other flags (SQLITE_UTF8, etc.).
        pApp: User data pointer passed to function callbacks, or `None` for NULL.
        xStep: Aggregate step function.
        xFinal: Aggregate finalization function.
        xValue: Window function value callback.
        xInverse: Window function inverse callback.
        xDestroy: Destructor SQLite calls on `pApp` when the function is deleted, or `None` for NULL.

    Returns:
        SQLITE_OK on success, or an error code on failure.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not export `sqlite3_create_window_function`.
    """
    comptime if SQLITE_LINK_STATIC:
        # See `sqlite3_create_scalar_function` for why `xDestroy` is unwrapped.
        if xDestroy:
            return external_call["sqlite3_create_window_function", c_int](
                db,
                zFunctionName,
                nArg,
                eTextRep,
                pApp,
                _c_fn_ptr(xStep),
                _c_fn_ptr(xFinal),
                _c_fn_ptr(xValue),
                _c_fn_ptr(xInverse),
                _c_fn_ptr(xDestroy.value()),
            )
        return external_call["sqlite3_create_window_function", c_int](
            db,
            zFunctionName,
            nArg,
            eTextRep,
            pApp,
            _c_fn_ptr(xStep),
            _c_fn_ptr(xFinal),
            _c_fn_ptr(xValue),
            _c_fn_ptr(xInverse),
            _NULL_PTR,
        )
    else:
        guard case .some(func) = sqlite()._sqlite3_create_window_function else:
            raise FunctionUnavailableError("sqlite3_create_window_function")
        # See `sqlite3_create_scalar_function` for why `xDestroy` is unwrapped.
        if xDestroy:
            return func(db, zFunctionName, nArg, eTextRep, pApp, xStep, xFinal, xValue, xInverse, xDestroy.value())
        return func(db, zFunctionName, nArg, eTextRep, pApp, xStep, xFinal, xValue, xInverse, _NULL_PTR)
