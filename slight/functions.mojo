"""Function creation helpers."""
from slight.context import Context
from slight.sqlite3.context import sqlite3_context
from slight.sqlite3.types import MutExternalPointer
from slight.sqlite3.value import sqlite3_value
from slight.types.from_sql import FromSQL, _ReadsNull
from slight.types.to_sql import ToSQL, ToSQLOutput
from slight.types.value_ref import ValueRef
from slight.util import CopyDestructible, MoveDestructible
from std.builtin.rebind import downcast
from std.ffi import c_int
from std.memory.alloc import unsafe_alloc
from std.sys import size_of


@fieldwise_init
struct FunctionFlags(Equatable, TrivialRegisterPassable, Writable):
    """Function Flags for `sqlite3_create_function`.

    See [sqlite3_create_function](https://sqlite.org/c3ref/create_function.html)
    and [Function Flags](https://sqlite.org/c3ref/c_deterministic.html) for details.
    """

    var value: Int32
    """The integer value of the flags."""

    comptime utf8 = Self(1)
    """Specifies UTF-8 as the text encoding this SQL function prefers for its parameters."""
    comptime utf16le = Self(2)
    """Specifies UTF-16 using little-endian byte order as the text encoding."""
    comptime utf16be = Self(3)
    """Specifies UTF-16 using big-endian byte order as the text encoding."""
    comptime utf16 = Self(4)
    """Specifies UTF-16 using native byte order as the text encoding."""
    comptime deterministic = Self(0x000000800)
    """Means that the function always gives the same output when the input parameters are the same."""
    comptime direct_only = Self(0x000080000)
    """Means that the function may only be invoked from top-level SQL."""
    comptime subtype = Self(0x000100000)
    """Indicates to SQLite that a function may call `sqlite3_value_subtype()` to inspect the subtypes of its arguments."""
    comptime innocuous = Self(0x000200000)
    """Means that the function is unlikely to cause problems even if misused."""
    comptime result_subtype = Self(0x001000000)
    """Indicates to SQLite that a function might call `sqlite3_result_subtype()` to cause a subtype to be associated with its result."""
    comptime self_order = Self(0x002000000)
    """Indicates that the function is an aggregate that internally orders the values provided to the first argument."""

    def __or__(self, other: Self) -> Self:
        """Combines two FunctionFlags using a bitwise OR operation.

        This allows multiple flags to be set at once when creating a SQL function.

        Args:
            other: The second FunctionFlags to combine with the first.

        Returns:
            A new FunctionFlags that is the result of combining the two flags with a bitwise OR operation.
        """
        return Self(self.value | other.value)


def _typed_destructor[T: MoveDestructible](pApp: Optional[MutExternalPointer[NoneType]]) abi("C"):
    """Destructor for user-defined function application data of type `T`.

    Used as the destructor callback when creating user-defined functions with
    application data. `_ptr_move` moves a full `T` into the heap block that
    SQLite hands back here, so the pointee's destructor must run before the
    block is freed — otherwise any heap data owned by `T` (a `String`, `List`,
    `Dict`, ...) is leaked.

    This is parameterized on `T` so each instantiation knows the concrete type
    to destroy; a single untyped `void*` destructor cannot do this correctly.

    Parameters:
        T: The type of the application data the pointer refers to.

    Args:
        pApp: A mutable external pointer to the application data.
    """
    if pApp:
        var ptr = pApp.value().unsafe_bitcast[T]()
        ptr.unsafe_deinit_pointee()
        ptr.unsafe_free()


# For scalar functions, SQLite requires xFunc to be non-NULL and
# xStep/xFinal to be NULL. We call the raw C API directly to pass
# NULL for the unused callbacks.
comptime ScalarUDF[V: MoveDestructible] = def(mut ctx: Context) raises thin -> V
"""User provided scalar function callback.

Parameters:
    V: The return type of the scalar function, which must conform to `ToSQL`.
"""


def _call_scalar_callback[
    V: MoveDestructible, //, func: ScalarUDF[V]
](
    ctx: MutExternalPointer[sqlite3_context],
    argc: c_int,
    argv: MutExternalPointer[MutExternalPointer[sqlite3_value]],
) abi("C"):
    """The xFunc callback for the scalar function.

    This is a wrapper around the user provided `func` that converts the raw C callback parameters
    into a `Context` object, calls the user's function, and then converts the result back to the appropriate SQLite type.
    This function matches the function signature expected by the C API.

    Parameters:
        V: The return type of the scalar function, which must conform to `ToSQL`.
        func: The user-provided function to be called for the scalar function.

    Args:
        ctx: The SQLite context for the function call.
        argc: The number of arguments passed to the function.
        argv: The arguments passed to the function.
    """
    comptime assert conforms_to(V, ToSQL), String(
        t"`func` must return a type that conforms to `ToSQL`. {reflect[V].name()} does not implement `ToSQL`."
    )

    # Convert raw C callback to our Context wrapper and call the user-provided function
    var context = Context(ctx, argc, argv)

    var fn_result: V
    try:
        fn_result = func(context)
    except e:
        # If the user's function raises an error, we need to convert it to a SQLite error result.
        context.result_error(t"Error in scalar function: {e}")
        return

    var result: ToSQLOutput[origin_of(fn_result)]
    try:
        result = fn_result.to_sql()
    except e:
        context.result_error(t"Error converting result to SQL: {e}")
        return

    # Convert the result of the user's `func` to the appropriate SQLite type and set it on the context.
    context.set_result_output(result)


def _is_typed_function[R: AnyType, *As: AnyType]() -> Bool:
    """Returns whether a function's arguments can be read from SQL and its result written to it.

    Parameters:
        R: The type of the function's result.
        As: The types of its arguments.

    Returns:
        True if they can.
    """
    comptime for i in range(len(As)):
        comptime if not conforms_to(As[i], FromSQL):
            return False
    return conforms_to(R, ToSQL)


def _reject_function[R: AnyType, *As: AnyType]():
    """Fails to compile with the reason that `_is_typed_function` is False.

    Callers must only instantiate it then, and not register the function: otherwise the compiler reports the
    first failure inside the callbacks instead.

    Parameters:
        R: The type of the function's result.
        As: The types of its arguments.
    """
    comptime for i in range(len(As)):
        comptime assert conforms_to(As[i], FromSQL), (
            t"Argument {i + 1} of a SQL function must conform to `FromSQL`. {reflect[As[i]].name()} does not."
            t" If the function takes a `Context`, pass `n_arg` too."
        )
    # The message doesn't name `R`, because the compiler can't name the type of a function that returns nothing.
    comptime assert conforms_to(R, ToSQL), (
        "A SQL function must return a value of a type that conforms to `ToSQL`."
        " For a NULL result, return an empty `Optional`."
    )


def _skips_null[T: AnyType](value: ValueRef) -> Bool:
    """Returns whether an argument is NULL and `T` has no value for that, so the function shouldn't be called.

    Parameters:
        T: The type of the argument.

    Args:
        value: The argument.

    Returns:
        True if the SQL function should return NULL instead.
    """
    comptime if conforms_to(T, _ReadsNull):
        return False
    else:
        match value:
            case .null():
                return True
            case _:
                return False


def _argument[T: MoveDestructible](value: ValueRef, position: Int) raises -> T:
    """Converts an argument of an SQL function call to its Mojo type.

    Parameters:
        T: The type of the argument.

    Args:
        value: The argument.
        position: The 1-based position of the argument, for the error message.

    Returns:
        The converted value.

    Raises:
        Error: If the value can't be converted to `T`.
    """
    try:
        return downcast[T, FromSQL](value)
    except e:
        raise Error(t"argument {position}: {e}")


trait AggregateState(Defaultable, Deinitable, Movable):
    """The state of a typed aggregate or window function, for `Connection.create_aggregate_function` and
    `Connection.create_window_function`.

    Each group of rows gets a new state from the default constructor. The functions that add a row to it, and remove
    one for a window function, are passed to those methods, because their arguments depend on the SQL function. The
    state of a window function must also be `Copyable`.
    """

    comptime Result: MoveDestructible
    """The type of the SQL function's result, which must conform to `ToSQL`. Use an `Optional` to return NULL."""

    def finalize(self) raises -> Self.Result:
        """Returns the result for the rows in the state, which is a new one if there were none.

        For a window function this is called for every row of the result, and more rows can be added afterwards.

        Returns:
            The SQL function's result.

        Raises:
            Error: If there is no result. The query fails with this error.
        """
        ...


def _typed_init[S: AggregateState](mut ctx: Context) raises -> S:
    """Creates the state for a group of rows.

    Parameters:
        S: The type of the state.

    Args:
        ctx: The SQLite context for the function call.

    Returns:
        A new state.
    """
    return S()


def _typed_final[S: AggregateState](mut ctx: Context, state: S) raises -> S.Result:
    """Returns the result for a group of rows.

    Parameters:
        S: The type of the state.

    Args:
        ctx: The SQLite context for the function call.
        state: The state of the group.

    Returns:
        The state's result.
    """
    return state.finalize()


def _typed_value[S: AggregateState & Copyable](state: Optional[S]) raises -> S.Result:
    """Returns the result for the rows in a window.

    Parameters:
        S: The type of the state.

    Args:
        state: The state of the window, or None if no row has been added to it.

    Returns:
        The state's result.
    """
    if state:
        return state.value().finalize()
    return S().finalize()


# BEGIN GENERATED by scripts/generate_typed_functions.py


def _typed_scalar0[
    R: MoveDestructible,
    //,
    func: def() raises thin -> R,
](mut ctx: Context) raises -> Optional[R]:
    """Calls `func` with the arguments of an SQL function call, converted to their Mojo types.

    Parameters:
        R: The type of the result.
        func: The function to call.

    Args:
        ctx: The SQLite context for the function call.

    Returns:
        The function's result, or None if an argument that can't be NULL is.
    """
    return func()


def _typed_scalar1[
    A1: MoveDestructible,
    R: MoveDestructible,
    //,
    func: def(A1) raises thin -> R,
](mut ctx: Context) raises -> Optional[R]:
    """Calls `func` with the arguments of an SQL function call, converted to their Mojo types.

    Parameters:
        A1: The type of the first argument.
        R: The type of the result.
        func: The function to call.

    Args:
        ctx: The SQLite context for the function call.

    Returns:
        The function's result, or None if an argument that can't be NULL is.
    """
    var v1 = ctx.get_raw(0)
    if _skips_null[A1](v1):
        return None
    return func(_argument[A1](v1, 1))


def _typed_scalar2[
    A1: MoveDestructible,
    A2: MoveDestructible,
    R: MoveDestructible,
    //,
    func: def(A1, A2) raises thin -> R,
](mut ctx: Context) raises -> Optional[R]:
    """Calls `func` with the arguments of an SQL function call, converted to their Mojo types.

    Parameters:
        A1: The type of the first argument.
        A2: The type of the second argument.
        R: The type of the result.
        func: The function to call.

    Args:
        ctx: The SQLite context for the function call.

    Returns:
        The function's result, or None if an argument that can't be NULL is.
    """
    var v1 = ctx.get_raw(0)
    var v2 = ctx.get_raw(1)
    if _skips_null[A1](v1) or _skips_null[A2](v2):
        return None
    return func(_argument[A1](v1, 1), _argument[A2](v2, 2))


def _typed_scalar3[
    A1: MoveDestructible,
    A2: MoveDestructible,
    A3: MoveDestructible,
    R: MoveDestructible,
    //,
    func: def(A1, A2, A3) raises thin -> R,
](mut ctx: Context) raises -> Optional[R]:
    """Calls `func` with the arguments of an SQL function call, converted to their Mojo types.

    Parameters:
        A1: The type of the first argument.
        A2: The type of the second argument.
        A3: The type of the third argument.
        R: The type of the result.
        func: The function to call.

    Args:
        ctx: The SQLite context for the function call.

    Returns:
        The function's result, or None if an argument that can't be NULL is.
    """
    var v1 = ctx.get_raw(0)
    var v2 = ctx.get_raw(1)
    var v3 = ctx.get_raw(2)
    if _skips_null[A1](v1) or _skips_null[A2](v2) or _skips_null[A3](v3):
        return None
    return func(_argument[A1](v1, 1), _argument[A2](v2, 2), _argument[A3](v3, 3))


def _typed_scalar4[
    A1: MoveDestructible,
    A2: MoveDestructible,
    A3: MoveDestructible,
    A4: MoveDestructible,
    R: MoveDestructible,
    //,
    func: def(A1, A2, A3, A4) raises thin -> R,
](mut ctx: Context) raises -> Optional[R]:
    """Calls `func` with the arguments of an SQL function call, converted to their Mojo types.

    Parameters:
        A1: The type of the first argument.
        A2: The type of the second argument.
        A3: The type of the third argument.
        A4: The type of the fourth argument.
        R: The type of the result.
        func: The function to call.

    Args:
        ctx: The SQLite context for the function call.

    Returns:
        The function's result, or None if an argument that can't be NULL is.
    """
    var v1 = ctx.get_raw(0)
    var v2 = ctx.get_raw(1)
    var v3 = ctx.get_raw(2)
    var v4 = ctx.get_raw(3)
    if _skips_null[A1](v1) or _skips_null[A2](v2) or _skips_null[A3](v3) or _skips_null[A4](v4):
        return None
    return func(_argument[A1](v1, 1), _argument[A2](v2, 2), _argument[A3](v3, 3), _argument[A4](v4, 4))


def _typed_scalar5[
    A1: MoveDestructible,
    A2: MoveDestructible,
    A3: MoveDestructible,
    A4: MoveDestructible,
    A5: MoveDestructible,
    R: MoveDestructible,
    //,
    func: def(A1, A2, A3, A4, A5) raises thin -> R,
](mut ctx: Context) raises -> Optional[R]:
    """Calls `func` with the arguments of an SQL function call, converted to their Mojo types.

    Parameters:
        A1: The type of the first argument.
        A2: The type of the second argument.
        A3: The type of the third argument.
        A4: The type of the fourth argument.
        A5: The type of the fifth argument.
        R: The type of the result.
        func: The function to call.

    Args:
        ctx: The SQLite context for the function call.

    Returns:
        The function's result, or None if an argument that can't be NULL is.
    """
    var v1 = ctx.get_raw(0)
    var v2 = ctx.get_raw(1)
    var v3 = ctx.get_raw(2)
    var v4 = ctx.get_raw(3)
    var v5 = ctx.get_raw(4)
    if _skips_null[A1](v1) or _skips_null[A2](v2) or _skips_null[A3](v3) or _skips_null[A4](v4) or _skips_null[A5](v5):
        return None
    return func(
        _argument[A1](v1, 1), _argument[A2](v2, 2), _argument[A3](v3, 3), _argument[A4](v4, 4), _argument[A5](v5, 5)
    )


def _typed_scalar6[
    A1: MoveDestructible,
    A2: MoveDestructible,
    A3: MoveDestructible,
    A4: MoveDestructible,
    A5: MoveDestructible,
    A6: MoveDestructible,
    R: MoveDestructible,
    //,
    func: def(A1, A2, A3, A4, A5, A6) raises thin -> R,
](mut ctx: Context) raises -> Optional[R]:
    """Calls `func` with the arguments of an SQL function call, converted to their Mojo types.

    Parameters:
        A1: The type of the first argument.
        A2: The type of the second argument.
        A3: The type of the third argument.
        A4: The type of the fourth argument.
        A5: The type of the fifth argument.
        A6: The type of the sixth argument.
        R: The type of the result.
        func: The function to call.

    Args:
        ctx: The SQLite context for the function call.

    Returns:
        The function's result, or None if an argument that can't be NULL is.
    """
    var v1 = ctx.get_raw(0)
    var v2 = ctx.get_raw(1)
    var v3 = ctx.get_raw(2)
    var v4 = ctx.get_raw(3)
    var v5 = ctx.get_raw(4)
    var v6 = ctx.get_raw(5)
    if (
        _skips_null[A1](v1)
        or _skips_null[A2](v2)
        or _skips_null[A3](v3)
        or _skips_null[A4](v4)
        or _skips_null[A5](v5)
        or _skips_null[A6](v6)
    ):
        return None
    return func(
        _argument[A1](v1, 1),
        _argument[A2](v2, 2),
        _argument[A3](v3, 3),
        _argument[A4](v4, 4),
        _argument[A5](v5, 5),
        _argument[A6](v6, 6),
    )


def _typed_scalar7[
    A1: MoveDestructible,
    A2: MoveDestructible,
    A3: MoveDestructible,
    A4: MoveDestructible,
    A5: MoveDestructible,
    A6: MoveDestructible,
    A7: MoveDestructible,
    R: MoveDestructible,
    //,
    func: def(A1, A2, A3, A4, A5, A6, A7) raises thin -> R,
](mut ctx: Context) raises -> Optional[R]:
    """Calls `func` with the arguments of an SQL function call, converted to their Mojo types.

    Parameters:
        A1: The type of the first argument.
        A2: The type of the second argument.
        A3: The type of the third argument.
        A4: The type of the fourth argument.
        A5: The type of the fifth argument.
        A6: The type of the sixth argument.
        A7: The type of the seventh argument.
        R: The type of the result.
        func: The function to call.

    Args:
        ctx: The SQLite context for the function call.

    Returns:
        The function's result, or None if an argument that can't be NULL is.
    """
    var v1 = ctx.get_raw(0)
    var v2 = ctx.get_raw(1)
    var v3 = ctx.get_raw(2)
    var v4 = ctx.get_raw(3)
    var v5 = ctx.get_raw(4)
    var v6 = ctx.get_raw(5)
    var v7 = ctx.get_raw(6)
    if (
        _skips_null[A1](v1)
        or _skips_null[A2](v2)
        or _skips_null[A3](v3)
        or _skips_null[A4](v4)
        or _skips_null[A5](v5)
        or _skips_null[A6](v6)
        or _skips_null[A7](v7)
    ):
        return None
    return func(
        _argument[A1](v1, 1),
        _argument[A2](v2, 2),
        _argument[A3](v3, 3),
        _argument[A4](v4, 4),
        _argument[A5](v5, 5),
        _argument[A6](v6, 6),
        _argument[A7](v7, 7),
    )


def _typed_scalar8[
    A1: MoveDestructible,
    A2: MoveDestructible,
    A3: MoveDestructible,
    A4: MoveDestructible,
    A5: MoveDestructible,
    A6: MoveDestructible,
    A7: MoveDestructible,
    A8: MoveDestructible,
    R: MoveDestructible,
    //,
    func: def(A1, A2, A3, A4, A5, A6, A7, A8) raises thin -> R,
](mut ctx: Context) raises -> Optional[R]:
    """Calls `func` with the arguments of an SQL function call, converted to their Mojo types.

    Parameters:
        A1: The type of the first argument.
        A2: The type of the second argument.
        A3: The type of the third argument.
        A4: The type of the fourth argument.
        A5: The type of the fifth argument.
        A6: The type of the sixth argument.
        A7: The type of the seventh argument.
        A8: The type of the eighth argument.
        R: The type of the result.
        func: The function to call.

    Args:
        ctx: The SQLite context for the function call.

    Returns:
        The function's result, or None if an argument that can't be NULL is.
    """
    var v1 = ctx.get_raw(0)
    var v2 = ctx.get_raw(1)
    var v3 = ctx.get_raw(2)
    var v4 = ctx.get_raw(3)
    var v5 = ctx.get_raw(4)
    var v6 = ctx.get_raw(5)
    var v7 = ctx.get_raw(6)
    var v8 = ctx.get_raw(7)
    if (
        _skips_null[A1](v1)
        or _skips_null[A2](v2)
        or _skips_null[A3](v3)
        or _skips_null[A4](v4)
        or _skips_null[A5](v5)
        or _skips_null[A6](v6)
        or _skips_null[A7](v7)
        or _skips_null[A8](v8)
    ):
        return None
    return func(
        _argument[A1](v1, 1),
        _argument[A2](v2, 2),
        _argument[A3](v3, 3),
        _argument[A4](v4, 4),
        _argument[A5](v5, 5),
        _argument[A6](v6, 6),
        _argument[A7](v7, 7),
        _argument[A8](v8, 8),
    )


def _typed_step1[
    S: AggregateState,
    A1: MoveDestructible,
    //,
    func: def(mut S, A1) raises thin -> None,
](mut ctx: Context, mut state: S) raises:
    """Calls `func` with the state and arguments of an SQL aggregate or window function, converted to their Mojo types.

    Does nothing if an argument that can't be NULL is.

    Parameters:
        S: The type of the state.
        A1: The type of the first argument.
        func: The step or inverse function to call.

    Args:
        ctx: The SQLite context for the function call.
        state: The state of the group or window.
    """
    var v1 = ctx.get_raw(0)
    if _skips_null[A1](v1):
        return
    func(state, _argument[A1](v1, 1))


def _typed_step2[
    S: AggregateState,
    A1: MoveDestructible,
    A2: MoveDestructible,
    //,
    func: def(mut S, A1, A2) raises thin -> None,
](mut ctx: Context, mut state: S) raises:
    """Calls `func` with the state and arguments of an SQL aggregate or window function, converted to their Mojo types.

    Does nothing if an argument that can't be NULL is.

    Parameters:
        S: The type of the state.
        A1: The type of the first argument.
        A2: The type of the second argument.
        func: The step or inverse function to call.

    Args:
        ctx: The SQLite context for the function call.
        state: The state of the group or window.
    """
    var v1 = ctx.get_raw(0)
    var v2 = ctx.get_raw(1)
    if _skips_null[A1](v1) or _skips_null[A2](v2):
        return
    func(state, _argument[A1](v1, 1), _argument[A2](v2, 2))


def _typed_step3[
    S: AggregateState,
    A1: MoveDestructible,
    A2: MoveDestructible,
    A3: MoveDestructible,
    //,
    func: def(mut S, A1, A2, A3) raises thin -> None,
](mut ctx: Context, mut state: S) raises:
    """Calls `func` with the state and arguments of an SQL aggregate or window function, converted to their Mojo types.

    Does nothing if an argument that can't be NULL is.

    Parameters:
        S: The type of the state.
        A1: The type of the first argument.
        A2: The type of the second argument.
        A3: The type of the third argument.
        func: The step or inverse function to call.

    Args:
        ctx: The SQLite context for the function call.
        state: The state of the group or window.
    """
    var v1 = ctx.get_raw(0)
    var v2 = ctx.get_raw(1)
    var v3 = ctx.get_raw(2)
    if _skips_null[A1](v1) or _skips_null[A2](v2) or _skips_null[A3](v3):
        return
    func(state, _argument[A1](v1, 1), _argument[A2](v2, 2), _argument[A3](v3, 3))


def _typed_step4[
    S: AggregateState,
    A1: MoveDestructible,
    A2: MoveDestructible,
    A3: MoveDestructible,
    A4: MoveDestructible,
    //,
    func: def(mut S, A1, A2, A3, A4) raises thin -> None,
](mut ctx: Context, mut state: S) raises:
    """Calls `func` with the state and arguments of an SQL aggregate or window function, converted to their Mojo types.

    Does nothing if an argument that can't be NULL is.

    Parameters:
        S: The type of the state.
        A1: The type of the first argument.
        A2: The type of the second argument.
        A3: The type of the third argument.
        A4: The type of the fourth argument.
        func: The step or inverse function to call.

    Args:
        ctx: The SQLite context for the function call.
        state: The state of the group or window.
    """
    var v1 = ctx.get_raw(0)
    var v2 = ctx.get_raw(1)
    var v3 = ctx.get_raw(2)
    var v4 = ctx.get_raw(3)
    if _skips_null[A1](v1) or _skips_null[A2](v2) or _skips_null[A3](v3) or _skips_null[A4](v4):
        return
    func(state, _argument[A1](v1, 1), _argument[A2](v2, 2), _argument[A3](v3, 3), _argument[A4](v4, 4))


def _typed_step5[
    S: AggregateState,
    A1: MoveDestructible,
    A2: MoveDestructible,
    A3: MoveDestructible,
    A4: MoveDestructible,
    A5: MoveDestructible,
    //,
    func: def(mut S, A1, A2, A3, A4, A5) raises thin -> None,
](mut ctx: Context, mut state: S) raises:
    """Calls `func` with the state and arguments of an SQL aggregate or window function, converted to their Mojo types.

    Does nothing if an argument that can't be NULL is.

    Parameters:
        S: The type of the state.
        A1: The type of the first argument.
        A2: The type of the second argument.
        A3: The type of the third argument.
        A4: The type of the fourth argument.
        A5: The type of the fifth argument.
        func: The step or inverse function to call.

    Args:
        ctx: The SQLite context for the function call.
        state: The state of the group or window.
    """
    var v1 = ctx.get_raw(0)
    var v2 = ctx.get_raw(1)
    var v3 = ctx.get_raw(2)
    var v4 = ctx.get_raw(3)
    var v5 = ctx.get_raw(4)
    if _skips_null[A1](v1) or _skips_null[A2](v2) or _skips_null[A3](v3) or _skips_null[A4](v4) or _skips_null[A5](v5):
        return
    func(
        state,
        _argument[A1](v1, 1),
        _argument[A2](v2, 2),
        _argument[A3](v3, 3),
        _argument[A4](v4, 4),
        _argument[A5](v5, 5),
    )


def _typed_step6[
    S: AggregateState,
    A1: MoveDestructible,
    A2: MoveDestructible,
    A3: MoveDestructible,
    A4: MoveDestructible,
    A5: MoveDestructible,
    A6: MoveDestructible,
    //,
    func: def(mut S, A1, A2, A3, A4, A5, A6) raises thin -> None,
](mut ctx: Context, mut state: S) raises:
    """Calls `func` with the state and arguments of an SQL aggregate or window function, converted to their Mojo types.

    Does nothing if an argument that can't be NULL is.

    Parameters:
        S: The type of the state.
        A1: The type of the first argument.
        A2: The type of the second argument.
        A3: The type of the third argument.
        A4: The type of the fourth argument.
        A5: The type of the fifth argument.
        A6: The type of the sixth argument.
        func: The step or inverse function to call.

    Args:
        ctx: The SQLite context for the function call.
        state: The state of the group or window.
    """
    var v1 = ctx.get_raw(0)
    var v2 = ctx.get_raw(1)
    var v3 = ctx.get_raw(2)
    var v4 = ctx.get_raw(3)
    var v5 = ctx.get_raw(4)
    var v6 = ctx.get_raw(5)
    if (
        _skips_null[A1](v1)
        or _skips_null[A2](v2)
        or _skips_null[A3](v3)
        or _skips_null[A4](v4)
        or _skips_null[A5](v5)
        or _skips_null[A6](v6)
    ):
        return
    func(
        state,
        _argument[A1](v1, 1),
        _argument[A2](v2, 2),
        _argument[A3](v3, 3),
        _argument[A4](v4, 4),
        _argument[A5](v5, 5),
        _argument[A6](v6, 6),
    )


def _typed_step7[
    S: AggregateState,
    A1: MoveDestructible,
    A2: MoveDestructible,
    A3: MoveDestructible,
    A4: MoveDestructible,
    A5: MoveDestructible,
    A6: MoveDestructible,
    A7: MoveDestructible,
    //,
    func: def(mut S, A1, A2, A3, A4, A5, A6, A7) raises thin -> None,
](mut ctx: Context, mut state: S) raises:
    """Calls `func` with the state and arguments of an SQL aggregate or window function, converted to their Mojo types.

    Does nothing if an argument that can't be NULL is.

    Parameters:
        S: The type of the state.
        A1: The type of the first argument.
        A2: The type of the second argument.
        A3: The type of the third argument.
        A4: The type of the fourth argument.
        A5: The type of the fifth argument.
        A6: The type of the sixth argument.
        A7: The type of the seventh argument.
        func: The step or inverse function to call.

    Args:
        ctx: The SQLite context for the function call.
        state: The state of the group or window.
    """
    var v1 = ctx.get_raw(0)
    var v2 = ctx.get_raw(1)
    var v3 = ctx.get_raw(2)
    var v4 = ctx.get_raw(3)
    var v5 = ctx.get_raw(4)
    var v6 = ctx.get_raw(5)
    var v7 = ctx.get_raw(6)
    if (
        _skips_null[A1](v1)
        or _skips_null[A2](v2)
        or _skips_null[A3](v3)
        or _skips_null[A4](v4)
        or _skips_null[A5](v5)
        or _skips_null[A6](v6)
        or _skips_null[A7](v7)
    ):
        return
    func(
        state,
        _argument[A1](v1, 1),
        _argument[A2](v2, 2),
        _argument[A3](v3, 3),
        _argument[A4](v4, 4),
        _argument[A5](v5, 5),
        _argument[A6](v6, 6),
        _argument[A7](v7, 7),
    )


def _typed_step8[
    S: AggregateState,
    A1: MoveDestructible,
    A2: MoveDestructible,
    A3: MoveDestructible,
    A4: MoveDestructible,
    A5: MoveDestructible,
    A6: MoveDestructible,
    A7: MoveDestructible,
    A8: MoveDestructible,
    //,
    func: def(mut S, A1, A2, A3, A4, A5, A6, A7, A8) raises thin -> None,
](mut ctx: Context, mut state: S) raises:
    """Calls `func` with the state and arguments of an SQL aggregate or window function, converted to their Mojo types.

    Does nothing if an argument that can't be NULL is.

    Parameters:
        S: The type of the state.
        A1: The type of the first argument.
        A2: The type of the second argument.
        A3: The type of the third argument.
        A4: The type of the fourth argument.
        A5: The type of the fifth argument.
        A6: The type of the sixth argument.
        A7: The type of the seventh argument.
        A8: The type of the eighth argument.
        func: The step or inverse function to call.

    Args:
        ctx: The SQLite context for the function call.
        state: The state of the group or window.
    """
    var v1 = ctx.get_raw(0)
    var v2 = ctx.get_raw(1)
    var v3 = ctx.get_raw(2)
    var v4 = ctx.get_raw(3)
    var v5 = ctx.get_raw(4)
    var v6 = ctx.get_raw(5)
    var v7 = ctx.get_raw(6)
    var v8 = ctx.get_raw(7)
    if (
        _skips_null[A1](v1)
        or _skips_null[A2](v2)
        or _skips_null[A3](v3)
        or _skips_null[A4](v4)
        or _skips_null[A5](v5)
        or _skips_null[A6](v6)
        or _skips_null[A7](v7)
        or _skips_null[A8](v8)
    ):
        return
    func(
        state,
        _argument[A1](v1, 1),
        _argument[A2](v2, 2),
        _argument[A3](v3, 3),
        _argument[A4](v4, 4),
        _argument[A5](v5, 5),
        _argument[A6](v6, 6),
        _argument[A7](v7, 7),
        _argument[A8](v8, 8),
    )


# END GENERATED


comptime AggregateInitUDF[A: MoveDestructible] = def(mut ctx: Context) raises thin -> A
"""User provided aggregate function initialization callback.

Parameters:
    A: The type of the aggregate context, which must be initialized by this function and updated by the step function.
"""
comptime AggregateStepUDF[A: MoveDestructible] = def(mut ctx: Context, mut acc: A) raises thin
"""User provided aggregate function step callback.

Parameters:
    A: The type of the aggregate context, which is initialized by the init function on the first call and updated by this function on each call.
"""
comptime AggregateFinalUDF[A: MoveDestructible, T: MoveDestructible] = def(mut ctx: Context, acc: A) raises thin -> T
"""User provided aggregate function final callback.

Parameters:
    A: The type of the aggregate context, which is updated by the step function and passed to this function.
    T: The return type of the final function, which must conform to `ToSQL`.
"""


comptime _AggregateSlot[A: MoveDestructible] = Optional[MutExternalPointer[A]]
"""What SQLite's aggregate context holds for an aggregate with accumulator `A`.

SQLite zero-fills the aggregate context on first use, which is the `None`
(null) state of this `Optional`, so "no accumulator yet" is distinguishable
from a real one. The accumulator itself lives on the Mojo heap: it is created
by `init_fn` on the first `xStep`, and destroyed in `xFinal`, which SQLite
calls exactly once per aggregate (including when the query fails or stops
early).

Parameters:
    A: The type of the aggregate accumulator.
"""


def _aggregate_slot[
    A: MoveDestructible
](mut context: Context, allocate: Bool) -> Optional[MutExternalPointer[_AggregateSlot[A]]]:
    """Returns this aggregate's slot in SQLite's aggregate context.

    Parameters:
        A: The type of the aggregate accumulator.

    Args:
        context: The SQLite context for the aggregate function.
        allocate: Whether to allocate the (zeroed) slot if it does not exist
            yet. Only `xStep` allocates; the other callbacks pass False, and
            get `None` if `xStep` never ran (for example over zero rows).

    Returns:
        A pointer to the slot, or `None` if it was not allocated (either
        because `allocate` is False, or because SQLite ran out of memory).
    """
    comptime assert (
        size_of[_AggregateSlot[A]]() == size_of[MutExternalPointer[A]]()
    ), "Optional[pointer] must be pointer-sized so a zero-filled aggregate context reads as None."
    return context.aggregate_context[_AggregateSlot[A]](size_of[_AggregateSlot[A]]() if allocate else 0)


def _call_step_callback[
    A: MoveDestructible,
    //,
    init_fn: AggregateInitUDF[A],
    step_fn: AggregateStepUDF[A],
](
    ctx: MutExternalPointer[sqlite3_context],
    argc: c_int,
    argv: MutExternalPointer[MutExternalPointer[sqlite3_value]],
) abi("C"):
    """The xStep callback for the aggregate function.

    This is called once for each row in the group being aggregated. This is a wrapper
    around the user provided `init_fn` and `step_fn` that manages the aggregate context for the user.
    On the first row of each group, `init_fn` creates the accumulator.
    This function matches the function signature expected by the C API.

    Parameters:
        A: The type of the aggregate context, which is initialized by `init_fn` and updated by `step_fn`.
        init_fn: The user-provided function to initialize the aggregate context on the first call.
        step_fn: The user-provided function to update the aggregate context on each call.

    Args:
        ctx: The SQLite context for the aggregate function.
        argc: The number of arguments passed to the function.
        argv: The arguments passed to the function.
    """
    var context = Context(ctx, argc, argv)
    var slot = _aggregate_slot[A](context, allocate=True)
    if not slot:
        context.result_error_no_mem()
        return

    ref acc = slot.value()[]
    if not acc:
        var initial: A
        try:
            initial = init_fn(context)
        except e:
            # If the user's init function raises an error, we need to convert it to a SQLite error result.
            context.result_error(t"Error in aggregate init function: {e}")
            return
        var ptr = unsafe_alloc[A](count=1)
        ptr.unsafe_write(initial^)
        acc = ptr

    try:
        step_fn(context, acc.value()[])
    except e:
        context.result_error(t"Error in aggregate step function: {e}")
        return


def _call_final_callback[
    A: MoveDestructible,
    T: MoveDestructible,
    //,
    init_fn: AggregateInitUDF[A],
    final_fn: AggregateFinalUDF[A, T],
](ctx: MutExternalPointer[sqlite3_context]) abi("C"):
    """The xFinal callback for the aggregate function.

    This is called once at the end of the aggregation to compute the final result. This is a wrapper
    around the user provided `final_fn` that manages the aggregate context for the user and converts
    the result to the appropriate SQLite type. It also destroys the accumulator created by `xStep`.
    If `xStep` never ran (an aggregate over zero rows), `init_fn` provides the accumulator instead.
    This function matches the function signature expected by the C API.

    Parameters:
        A: The type of the aggregate context, which is updated by the xStep callback and passed to `final_fn`.
        T: The return type of the final function, which must conform to `ToSQL`.
        init_fn: The user-provided function to initialize the aggregate context, used when no rows were aggregated.
        final_fn: The user-provided function to compute the final result from the aggregate context.

    Args:
        ctx: The SQLite context for the aggregate function.
    """
    comptime assert conforms_to(T, ToSQL), String(
        t"`final_fn` must return a type that conforms to `ToSQL`. {reflect[T].name()} does not implement `ToSQL`."
    )
    var context = Context(ctx)
    var slot = _aggregate_slot[A](context, allocate=False)

    var acc: MutExternalPointer[A]
    if slot and slot.value()[]:
        acc = slot.value()[].value()
        # Clear the slot first so the accumulator can never be freed twice.
        slot.value()[] = None
    else:
        # `xStep` never ran (zero input rows), or its `init_fn` failed.
        var initial: A
        try:
            initial = init_fn(context)
        except e:
            context.result_error(t"Error in aggregate init function: {e}")
            return
        acc = unsafe_alloc[A](count=1)
        acc.unsafe_write(initial^)

    var finalize_result: T
    try:
        finalize_result = final_fn(context, acc[])
    except e:
        acc.unsafe_deinit_pointee()
        acc.unsafe_free()
        # If the user's final function raises an error, we need to convert it to a SQLite error result.
        context.result_error(t"Error in aggregate final function: {e}")
        return
    acc.unsafe_deinit_pointee()
    acc.unsafe_free()

    var result: ToSQLOutput[origin_of(finalize_result)]
    try:
        result = finalize_result.to_sql()
    except e:
        context.result_error(t"Error converting final result to SQL: {e}")
        return

    # Convert the result of the user's `func` to the appropriate SQLite type and set it on the context.
    # ToSQL is implemented on most of the important stdlib types.
    context.set_result_output(result)


comptime WindowAggregateValueUDF[A: CopyDestructible, T: MoveDestructible] = def(acc: Optional[A]) raises thin -> T
"""User provided aggregate function initialization callback.

Parameters:
    A: The type of the aggregate context, which is updated by the xStep callback and passed to this function to compute the current value of the window function for window frames.
    T: The return type of the value function, which must conform to `ToSQL`.
"""
comptime WindowAggregateInverseUDF[A: CopyDestructible] = def(mut ctx: Context, mut acc: A) raises thin
"""User provided aggregate function initialization callback.

Parameters:
    A: The type of the aggregate context, which is updated by the xStep callback and passed to this function to compute the current value of the window function for window frames.
"""


def _call_value_callback[
    A: CopyDestructible, T: MoveDestructible, //, value_fn: WindowAggregateValueUDF[A, T]
](ctx: MutExternalPointer[sqlite3_context]) abi("C"):
    """The xValue callback for the window function.

    This is called to compute the current value of the window function without finalizing, for use in window frames.
    This function matches the function signature expected by the C API.

    Parameters:
        A: The type of the aggregate context, which is updated by the xStep callback and passed to `value_fn`.
        T: The return type of the value function, which must conform to `ToSQL`.
        value_fn: The user-provided function to compute the current value from the aggregate context for window functions.

    Args:
        ctx: The SQLite context for the window function.
    """
    comptime assert conforms_to(T, ToSQL), String(
        t"`value_fn` must return a type that conforms to `ToSQL`. {reflect[T].name()} does not implement `ToSQL`."
    )
    var context = Context(ctx)
    var slot = _aggregate_slot[A](context, allocate=False)
    var acc: Optional[A] = None
    if slot and slot.value()[]:
        acc = slot.value()[].value()[].copy()

    var value_result: T
    try:
        value_result = value_fn(acc)
    except e:
        context.result_error(t"Error in window function value callback: {e}")
        return

    var result: ToSQLOutput[origin_of(value_result)]
    try:
        result = value_result.to_sql()
    except e:
        context.result_error(t"Error converting window function value result to SQL: {e}")
        return

    # Convert the result of the user's `func` to the appropriate SQLite type and set it on the context.
    # ToSQL is implemented on most of the important stdlib types.
    context.set_result_output(result)


def _call_inverse_callback[
    A: CopyDestructible, //, inverse_fn: WindowAggregateInverseUDF[A]
](
    ctx: MutExternalPointer[sqlite3_context],
    argc: c_int,
    argv: MutExternalPointer[MutExternalPointer[sqlite3_value]],
) abi("C"):
    """The `xInverse` callback for user defined window function.

    This is called when a row leaves the window frame, to update the aggregate context accordingly.
    This function matches the function signature expected by the C API.

    Parameters:
        A: The type of the aggregate context, which is updated by the xStep callback and passed to `inverse_fn`.
        inverse_fn: The user-provided function to update the aggregate context when a row leaves the window frame for window functions.

    Args:
        ctx: The SQLite context for the window function.
        argc: The number of arguments passed to the function.
        argv: The arguments passed to the function.
    """
    var context = Context(ctx, argc, argv)
    var slot = _aggregate_slot[A](context, allocate=False)
    if not slot or not slot.value()[]:
        # SQLite only calls xInverse for a row that xStep already added.
        context.result_error("Window function inverse called before any step")
        return

    try:
        inverse_fn(context, slot.value()[].value()[])
    except e:
        context.result_error(t"Error in window function inverse callback: {e}")
        return
