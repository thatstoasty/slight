"""SQLite Function Evaluation Context."""
from slight.enums import DataType, DestructorHint, TextEncoding
from slight.sqlite3.api import SqliteLibrary
from slight.sqlite3.context import (
    sqlite3_aggregate_context,
    sqlite3_context,
    sqlite3_context_db_handle,
    sqlite3_get_auxdata,
    sqlite3_result_blob64,
    sqlite3_result_double,
    sqlite3_result_error,
    sqlite3_result_error_code,
    sqlite3_result_error_nomem,
    sqlite3_result_error_toobig,
    sqlite3_result_int64,
    sqlite3_result_null,
    sqlite3_result_pointer,
    sqlite3_result_subtype,
    sqlite3_result_text64,
    sqlite3_result_value,
    sqlite3_result_zeroblob,
    sqlite3_set_auxdata,
    sqlite3_user_data,
)
from slight.sqlite3.db import sqlite3_connection
from slight.sqlite3.types import FunctionUnavailableError, MutExternalPointer
from slight.sqlite3.value import (
    ResultDestructorFn,
    sqlite3_value,
    sqlite3_value_blob,
    sqlite3_value_bytes,
    sqlite3_value_double,
    sqlite3_value_int64,
    sqlite3_value_subtype,
    sqlite3_value_text,
    sqlite3_value_type,
)
from slight.sqlite3.vtab import sqlite3_vtab_nochange
from slight.types.from_sql import FromSQL, FromSQLError
from slight.types.pointer import PointerRef, _value_pointer
from slight.types.to_sql import ToSQLOutput
from slight.types.value import Value
from slight.types.value_ref import ValueRef
from std.builtin.rebind import downcast
from std.ffi import CStringSpan, c_int

from slight.types import value, value_ref


@fieldwise_init
struct Context(Boolable, Movable, Sized):
    """A wrapper for the SQLite function evaluation context.

    Provides convenient access to function arguments and methods to set
    the function result. This struct wraps the raw `sqlite3_context` and
    argument pointers passed to user-defined SQL function callbacks.

    #### Example:

    ```mojo
    from slight.sqlite3.context import sqlite3_context
    from slight.sqlite3.types import MutExternalPointer
    from slight.sqlite3.value import sqlite3_value
    from slight.context import Context

    def my_func(
        raw_ctx: MutExternalPointer[sqlite3_context],
        argc: Int32,
        argv: MutExternalPointer[MutExternalPointer[sqlite3_value]],
    ):
        var ctx = Context(raw_ctx, argc, argv)
        var value = ctx.get_int64(0)
        ctx.result_int64(value * 2)
    ```
    """

    var _ctx: MutExternalPointer[sqlite3_context]
    """The raw SQLite function context pointer."""
    var _args: Span[MutExternalPointer[sqlite3_value], MutUntrackedOrigin]
    """The arguments passed to the function.

    A view of the `argv` array SQLite passes to the callback, not a copy, so creating a `Context`
    does not allocate. SQLite keeps `argv` valid for the whole callback, and a `Context` never
    outlives it: it is created by the callback wrappers and only lent to user code as `mut`.
    """
    var _lib: SqliteLibrary
    """The loaded library, kept so that reading arguments and setting the result skip the global lookup."""

    def __init__(
        out self,
        ctx: MutExternalPointer[sqlite3_context],
    ):
        """Initialize a Context from raw callback arguments.

        Args:
            ctx: The raw SQLite function context pointer.
        """
        self._ctx = ctx
        self._lib = SqliteLibrary.load()
        self._args = Span[MutExternalPointer[sqlite3_value], MutUntrackedOrigin]()

    def __init__(
        out self,
        ctx: MutExternalPointer[sqlite3_context],
        argc: c_int,
        argv: MutExternalPointer[MutExternalPointer[sqlite3_value]],
    ):
        """Initialize a Context from raw callback arguments.

        Args:
            ctx: The raw SQLite function context pointer.
            argc: The number of arguments.
            argv: A pointer to the array of argument value pointers.
        """
        self._ctx = ctx
        self._lib = SqliteLibrary.load()
        if argc > 0:
            self._args = Span(unsafe_ptr=argv, length=Int(argc))
        else:
            self._args = Span[MutExternalPointer[sqlite3_value], MutUntrackedOrigin]()

    # ===------------------------------------------------------------------=== #
    # Argument Access
    # ===------------------------------------------------------------------=== #

    def unsafe_ptr[
        origin: Origin, address_space: AddressSpace, //
    ](ref[origin, address_space] self) -> Pointer[sqlite3_context, origin, address_space=address_space]:
        """Retrieves a pointer to the underlying memory.

        Parameters:
            origin: The origin of the `Context`.
            address_space: The `AddressSpace` of the `Context`.

        Returns:
            The pointer to the underlying memory.
        """
        return (
            self._ctx.unsafe_mut_cast[origin.mut]()
            .unsafe_origin_cast[origin]()
            .unsafe_address_space_cast[address_space]()
        )

    @always_inline
    def __len__(self) -> Int:
        """Returns the number of arguments to the function.

        Returns:
            The number of arguments.
        """
        return len(self._args)

    @always_inline
    def __bool__(self) -> Bool:
        """Returns True when there are arguments.

        Returns:
            True if there are arguments, False otherwise.
        """
        return len(self._args) > 0

    def get_raw(self, idx: Int) -> ValueRef[origin_of(self)]:
        """Returns the `idx`th argument as a `ValueRef`.

        This reads the type and value from the raw sqlite3_value pointer.

        Args:
            idx: The 0-based argument index.

        Returns:
            A ValueRef containing the argument's value with its appropriate type.
        """
        debug_assert(idx < len(self), "Argument index out of bounds")
        return ValueRef[origin_of(self)](self._args[idx], lib=self._lib)

    def get[T: Movable](self, i: Int) raises FromSQLError -> T:
        """Returns argument `i` converted to `T`, like `Row.get[T]`.

        Parameters:
            T: The type to convert to; it must implement `FromSQL` (e.g. `Int`, `Float64`,
               `String`, `Bool`, `Optional[...]`).

        Args:
            i: The argument index.

        Returns:
            The converted value.

        Raises:
            FromSQLError: If the value can't be converted to `T`, e.g. NULL into an `Int`.
        """
        comptime assert conforms_to(
            T, FromSQL
        ), t"T must implement `FromSQL`. {reflect[T].name()} does not implement `FromSQL`."
        return downcast[T, FromSQL](self.get_raw(i))

    def get_int64(self, idx: Int) -> Int64:
        """Returns the `idx`th argument as an Int64.

        This calls `sqlite3_value_int64` directly, performing SQLite's type
        coercion if the value is not an integer.

        Args:
            idx: The 0-based argument index.

        Returns:
            The argument value as a 64-bit integer.
        """
        debug_assert(idx < len(self), "Argument index out of bounds")
        return sqlite3_value_int64(self._args[idx], lib=self._lib)

    def get_double(self, idx: Int) -> Float64:
        """Returns the `idx`th argument as a Float64.

        This calls `sqlite3_value_double` directly, performing SQLite's type
        coercion if the value is not a float.

        Args:
            idx: The 0-based argument index.

        Returns:
            The argument value as a 64-bit floating point.
        """
        debug_assert(idx < len(self), "Argument index out of bounds")
        return sqlite3_value_double(self._args[idx], lib=self._lib)

    def get_text(self, idx: Int) -> Optional[StringSpan[origin_of(self)]]:
        """Returns the `idx`th argument as a StringSpan.

        This calls `sqlite3_value_text` directly. The returned slice
        references memory managed by SQLite and is valid for the duration
        of the callback.

        Args:
            idx: The 0-based argument index.

        Returns:
            The argument value as a StringSpan, NUL bytes included.
        """
        debug_assert(idx < len(self), "Argument index out of bounds")
        guard case .some(text) = sqlite3_value_text(self._args[idx], lib=self._lib) else:
            return None

        # We're laundering the origin here. It should be safe because the value should
        # live as long as the context is alive. That conveys more information than using an external origin.
        # Size by `sqlite3_value_bytes` (called after `sqlite3_value_text`), not `strlen`, so NUL bytes are kept.
        var n = sqlite3_value_bytes(self._args[idx], lib=self._lib)
        return StringSpan(
            unsafe_from_utf8=Span(
                unsafe_ptr=text.unsafe_bitcast[Byte]().unsafe_origin_cast[origin_of(self)](), length=Int(max(n, 0))
            )
        )

    def get_blob(self, idx: Int) -> Optional[Span[Byte, origin_of(self)]]:
        """Returns the `idx`th argument as a Span of bytes (BLOB).

        This calls `sqlite3_value_blob` and `sqlite3_value_bytes` directly.
        The returned span references memory managed by SQLite and is valid
        for the duration of the callback.

        Args:
            idx: The 0-based argument index.

        Returns:
            The argument value as a span of bytes.
        """
        debug_assert(idx < len(self), "Argument index out of bounds")
        ref value = self._args[idx]
        guard case .some(ptr) = sqlite3_value_blob(value, lib=self._lib) else:
            # SQLite returns a NULL pointer for a zero-length BLOB too; only the type tells them apart.
            match DataType(sqlite3_value_type(value, lib=self._lib)):
                case DataType.blob:
                    return Span[Byte, origin_of(self)]()
                case _:
                    return None

        # We're laundering the origin here. It should be safe because the value should
        # live as long as the context is alive. That conveys more information than using an external origin.
        return Span(
            unsafe_ptr=ptr.unsafe_bitcast[Byte]().unsafe_origin_cast[origin_of(self)](),
            length=Int(sqlite3_value_bytes(value, lib=self._lib)),
        )

    def get_subtype(self, idx: Int) raises FunctionUnavailableError -> UInt32:
        """Returns the subtype of the `idx`th argument.

        Args:
            idx: The 0-based argument index.

        Returns:
            The subtype value.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 is missing a C function this needs.
        """
        debug_assert(idx < len(self), "Argument index out of bounds")
        return sqlite3_value_subtype(self._args[idx])

    def get_value_type(self, idx: Int) -> DataType:
        """Returns the fundamental datatype of the `idx`th argument.

        Args:
            idx: The 0-based argument index.

        Returns:
            The DataType of the argument (integer, float, text, blob, or null).
        """
        debug_assert(idx < len(self), "Argument index out of bounds")
        return DataType(sqlite3_value_type(self._args[idx], lib=self._lib))

    # ===------------------------------------------------------------------=== #
    # Result Setting
    # ===------------------------------------------------------------------=== #

    def result_int64(mut self, value: Int64):
        """Set the result of the function to a 64-bit integer.

        Args:
            value: The integer value to return.
        """
        sqlite3_result_int64(self.unsafe_ptr(), value, lib=self._lib)

    def result_double(mut self, value: Float64):
        """Set the result of the function to a floating-point value.

        Args:
            value: The floating-point value to return.
        """
        sqlite3_result_double(self.unsafe_ptr(), value, lib=self._lib)

    def result_text(mut self, var value: String):
        """Set the result of the function to a text string.

        SQLite makes its own copy of the string (uses SQLITE_TRANSIENT).

        Args:
            value: The text string to return.
        """
        sqlite3_result_text64(
            self.unsafe_ptr(),
            value.as_c_string_span().ptr(),
            UInt64(value.byte_length()),
            TextEncoding.utf8.code(),
            DestructorHint.transient.destructor(),
            lib=self._lib,
        )

    def result_null(mut self):
        """Set the result of the function to NULL."""
        sqlite3_result_null(self.unsafe_ptr(), lib=self._lib)

    def result_blob[origin: ImmOrigin, //](mut self, data: Span[Byte, origin]):
        """Set the result of the function to a BLOB value.

        SQLite makes its own copy of the data (uses SQLITE_TRANSIENT).

        Args:
            data: The blob data to return.
        """
        sqlite3_result_blob64(
            self.unsafe_ptr(),
            data.unsafe_ptr().unsafe_bitcast[NoneType](),
            UInt64(len(data)),
            DestructorHint.transient.destructor(),
            lib=self._lib,
        )

    def result_error(mut self, msg: Some[Writable]):
        """Set the result of the function to an error.

        Args:
            msg: The error message string.
        """
        var msg_copy = String(msg)
        sqlite3_result_error(self.unsafe_ptr(), msg_copy.as_c_string_span().ptr(), -1, lib=self._lib)

    def result_error_code(mut self, code: Int32):
        """Set the result of the function to an error code.

        Args:
            code: The SQLite error code.
        """
        sqlite3_result_error_code(self.unsafe_ptr(), code)

    def result_error_no_mem(mut self):
        """Set the result of the function to SQLITE_NOMEM (out of memory)."""
        sqlite3_result_error_nomem(self.unsafe_ptr())

    def result_error_too_big(mut self):
        """Set the result of the function to SQLITE_TOOBIG (too big)."""
        sqlite3_result_error_toobig(self.unsafe_ptr())

    def result_value(mut self, value: MutExternalPointer[sqlite3_value]):
        """Set the result of the function to a copy of another sqlite3_value.

        Args:
            value: The value to copy as the result.
        """
        sqlite3_result_value(self.unsafe_ptr(), value, lib=self._lib)

    def result_zero_blob(mut self, n: Int32):
        """Set the result of the function to a zero-filled BLOB.

        Args:
            n: The number of zero-filled bytes.
        """
        sqlite3_result_zeroblob(self.unsafe_ptr(), n)

    def result_subtype(mut self, subtype: UInt32) raises FunctionUnavailableError:
        """Set the subtype of the function result.

        Args:
            subtype: The subtype value.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 is missing a C function this needs.
        """
        sqlite3_result_subtype(self.unsafe_ptr(), subtype)

    def set_result[origin: ImmOrigin, //](mut self, result: ValueRef[origin]):
        """Set the function result based on a ValueRef.

        This is a convenience method that checks the type of the ValueRef and
        calls the appropriate result-setting method.

        Args:
            result: The ValueRef containing the value to set as the function result.
        """
        match result:
            case .null():
                self.result_null()
            case .integer(value):
                self.result_int64(value)
            case .real(value):
                self.result_double(value)
            case .text(value):
                self.result_text(String(value))
            case .blob(value):
                if len(value) == 0:
                    self.result_zero_blob(0)
                else:
                    self.result_blob(value)

    def set_result_output[origin: ImmOrigin, //](mut self, output: ToSQLOutput[origin]):
        """Set the function result from a `ToSQLOutput`.

        Handles both arms: a borrowed `ValueRef` is forwarded to `set_result`,
        while an owned `Value` has its payload read directly. Every
        result-setting call below copies into SQLite, so the owned buffers may
        be released as soon as this returns.

        Args:
            output: The `ToSQLOutput` produced by a `ToSQL` conversion.
        """
        match output:
            case .owned(owned):
                self.set_result_value(owned)
            case .borrowed(borrowed):
                self.set_result(borrowed)
            case .pointer(pointer_ref):
                self.result_pointer(pointer_ref)

    def result_pointer(mut self, value: PointerRef):
        """Set the function result to a Mojo value passed as a typed pointer.

        A copy of the value is boxed and handed to SQLite, which frees it when done. SQL sees the
        result as NULL; pass it to code that reads pointers of its type, e.g. `rarray(f(...))`.

        Args:
            value: The value, from `PointerRef.to`.
        """
        try:
            # SQLite owns the box from here on.
            sqlite3_result_pointer(self.unsafe_ptr(), value._into_raw(), value.type_name.ptr(), value._destructor)
        except e:
            self.result_error(String(e))

    def get_pointer[
        T: AnyType
    ](self, idx: Int, type_name: CStringSpan[ImmStaticOrigin]) raises -> Optional[MutExternalPointer[T]]:
        """Returns argument `idx` as a pointer to `T`, if it was passed as a pointer tagged `type_name`.

        The pointee is owned by SQLite and valid only while the function runs.

        Parameters:
            T: The pointed-to type; it must be the type bound under `type_name`.

        Args:
            idx: The argument index.
            type_name: The type tag, e.g. `"rarray".as_c_string_span()`.

        Returns:
            The pointer, or None if the argument isn't a pointer with that tag.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not provide `sqlite3_value_pointer`.
        """
        return _value_pointer[T](self._args[idx], type_name)

    def no_change(self) -> Bool:
        """Returns whether xColumn may skip setting a result because the column is unchanged.

        True inside a virtual table's xColumn while SQLite is fetching a column for an UPDATE
        that doesn't change it. Leaving the result unset then is cheaper, and makes
        `UpdateArgs.no_change()` True for that column in xUpdate.

        Returns:
            True if the column's value isn't needed.
        """
        try:
            return sqlite3_vtab_nochange(self._ctx) != 0
        except:
            return False

    def set_result_value(mut self, value: Value):
        """Set the function result from an owned `Value`. SQLite copies the payload.

        Args:
            value: The result value.
        """
        match value:
            case .null():
                self.result_null()
            case .integer(v):
                self.result_int64(v)
            case .real(v):
                self.result_double(v)
            case .text(v):
                self.result_text(v.copy())
            case .blob(v):
                if len(v) == 0:
                    self.result_zero_blob(0)
                else:
                    self.result_blob(Span(v))

    # ===------------------------------------------------------------------=== #
    # Aggregate Helpers
    # ===------------------------------------------------------------------=== #

    def aggregate_context[A: Movable](mut self, n_bytes: Int) -> Optional[MutExternalPointer[A]]:
        """Get or allocate the aggregate function context.

        On the first call for a particular aggregate instance, `n_bytes` of
        zeroed memory is allocated. On subsequent calls, the same pointer is
        returned.

        For the finalize callback, pass `n_bytes=0` to avoid pointless
        allocations.

        Parameters:
            A: The type of the aggregate context. This is the type that will be returned as a pointer.

        Args:
            n_bytes: Number of bytes to allocate (0 to query existing context).

        Returns:
            An optional pointer to the aggregate context. None is returned if a null pointer is returned (allocation failure).
        """
        guard case .some(ptr) = sqlite3_aggregate_context(self.unsafe_ptr(), c_int(n_bytes), lib=self._lib) else:
            return None
        return ptr.unsafe_bitcast[A]()

    def user_data(self) -> Optional[MutExternalPointer[NoneType]]:
        """Get the user data pointer that was passed to `create_scalar_function`,
        `create_aggregate_function`, or `create_window_function`.

        This is the `pApp` pointer that was passed when registering the function.

        Returns:
            The user data pointer, or None if none was set.
        """
        return sqlite3_user_data(self.unsafe_ptr(), lib=self._lib)

    def context_db_handle(mut self) -> Optional[MutExternalPointer[sqlite3_connection]]:
        """Get the database connection handle from the function context.

        Returns:
            The database connection handle, or None if an error occurred in SQLite.
            It may error if:
                * Context is modified: If you use a sqlite3_context pointer that has been altered, corrupted, or passed incorrectly to the function.
                * Invalid context passed: If the context being evaluated is not associated with an active, valid database connection (such as during unassociated test setups or specific internal sqlite3 sub-routines).
        """
        return sqlite3_context_db_handle(self.unsafe_ptr())

    def get_auxdata(self, arg: Int) -> Optional[MutExternalPointer[NoneType]]:
        """Get the auxiliary data associated with a particular parameter.

        Returns the auxiliary data that was previously set using `set_auxdata`.
        This is useful for caching per-query data across multiple function calls.

        Args:
            arg: The argument index for the auxiliary data.

        Returns:
            Previously set auxiliary data pointer, or null if none exists.
        """
        return sqlite3_get_auxdata(self.unsafe_ptr(), c_int(arg))

    def set_auxdata(mut self, arg: Int, data: MutPointer[NoneType, _], destructor: ResultDestructorFn):
        """Set the auxiliary data associated with a particular parameter.

        This saves metadata that can be retrieved later using `get_auxdata`.
        Useful for caching per-query data (e.g., compiled regex patterns).

        Args:
            arg: The argument index for the auxiliary data.
            data: Pointer to the data to store.
            destructor: Callback to free the data when no longer needed.
        """
        sqlite3_set_auxdata(self.unsafe_ptr(), c_int(arg), data, destructor)
