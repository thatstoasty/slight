"""`PointerRef`: pass a Mojo value through SQL with SQLite's pointer-passing interface.

See https://www.sqlite.org/bindptr.html. A value bound as a pointer reads as NULL to SQL; only
code asking for the same type tag (`sqlite3_value_pointer`) gets it back, e.g. a virtual table
like `rarray`, or an application-defined function.
"""

from slight.sqlite3.types import MutExternalPointer
from slight.sqlite3.value import ResultDestructorFn, sqlite3_value, sqlite3_value_pointer
from std.ffi import CStringSpan
from std.memory.alloc import unsafe_alloc


comptime _BoxCopyFn = def(MutExternalPointer[NoneType]) thin -> MutExternalPointer[NoneType]
"""Copies the value at a source address into a new heap box and returns the box."""


def _box_copy[T: Copyable & Deinitable](source: MutExternalPointer[NoneType]) -> MutExternalPointer[NoneType]:
    """Copies the `T` at `source` into a new heap box, for SQLite to own.

    Parameters:
        T: The value's type.

    Args:
        source: The address of the value to copy.

    Returns:
        The box, freed by `_free_box[T]`.
    """
    var box = unsafe_alloc[T](count=1)
    box.unsafe_write(source.unsafe_bitcast[T]()[].copy())
    return box.unsafe_bitcast[NoneType]()


def _box_value[T: Movable & Deinitable](var value: T) -> MutExternalPointer[NoneType]:
    """Moves `value` into a new heap box, for SQLite to own.

    Parameters:
        T: The value's type.

    Args:
        value: The value.

    Returns:
        The box, freed by `_free_moved_box[T]`.
    """
    var box = unsafe_alloc[T](count=1)
    box.unsafe_write(value^)
    return box.unsafe_bitcast[NoneType]()


def _free_moved_box[T: Movable & Deinitable](ptr: Optional[MutExternalPointer[NoneType]]) abi("C"):
    """Destroys and frees a box made by `_box_value[T]`.

    Parameters:
        T: The value's type.

    Args:
        ptr: The box.
    """
    guard case .some(p) = ptr else:
        return
    var box = p.unsafe_bitcast[T]()
    box.unsafe_deinit_pointee()
    box.unsafe_free()


def _free_box[T: Copyable & Deinitable](ptr: Optional[MutExternalPointer[NoneType]]) abi("C"):
    """Destroys and frees a box made by `_box_copy[T]`; SQLite calls it when done with the pointer.

    Parameters:
        T: The value's type.

    Args:
        ptr: The box.
    """
    guard case .some(p) = ptr else:
        return
    var box = p.unsafe_bitcast[T]()
    box.unsafe_deinit_pointee()
    box.unsafe_free()


struct PointerRef[origin: ImmOrigin](ImplicitlyCopyable):
    """A borrowed value to bind (or return from a function) as a typed SQLite pointer.

    The value isn't handed over yet: only when SQLite takes the pointer is a copy of it boxed,
    which SQLite then owns and frees. So dropping a `PointerRef` (or a `ToSQLOutput` holding
    one) never leaks. Make `T` cheap to copy, e.g. an `ArcPointer` or a type wrapping one, to
    share a value with SQLite rather than duplicate it.

    Return one from `to_sql` to make a type bindable as a pointer:

    ```mojo
    struct Matcher(Copyable, ToSQL):
        ...
        def to_sql(ref self) -> ToSQLOutput[origin_of(self)]:
            return PointerRef[origin_of(self)].to(self, "matcher".as_c_string_span())
    ```

    and read it back on the other side with `FilterArgs.pointer[Matcher](i, "matcher".as_c_string_span())`
    or `Context.get_pointer`.

    Parameters:
        origin: The origin of the borrowed value.
    """

    var _source: MutExternalPointer[NoneType]
    """The address of the borrowed value (kept alive by `origin`)."""
    var type_name: CStringSpan[ImmStaticOrigin]
    """The pointer's type tag. SQLite keeps it and compares by address, so it must be a string literal."""
    var _box_copy: _BoxCopyFn
    """Boxes a copy of the value."""
    var _destructor: ResultDestructorFn
    """Frees a box made by `_box_copy`."""

    def __init__(
        out self,
        *,
        unsafe_source: MutExternalPointer[NoneType],
        type_name: CStringSpan[ImmStaticOrigin],
        box_copy: _BoxCopyFn,
        destructor: ResultDestructorFn,
    ):
        """Builds a `PointerRef` from its parts. Prefer `PointerRef.to`.

        Args:
            unsafe_source: The address of the value; must stay valid for `origin`.
            type_name: The pointer's type tag.
            box_copy: Boxes a copy of the value at `unsafe_source`.
            destructor: Frees a box made by `box_copy`.
        """
        self._source = unsafe_source
        self.type_name = type_name
        self._box_copy = box_copy
        self._destructor = destructor

    @staticmethod
    def to[T: Copyable & Deinitable](ref[Self.origin] value: T, type_name: CStringSpan[ImmStaticOrigin]) -> Self:
        """Borrows `value` to be passed as a pointer tagged `type_name`.

        Parameters:
            T: The value's type.

        Args:
            value: The value. A copy is boxed when SQLite takes it.
            type_name: The type tag, a string literal such as `"rarray".as_c_string_span()`.

        Returns:
            The pointer reference.
        """
        var addr = Int(Pointer(to=value))
        return Self(
            unsafe_source=MutExternalPointer[NoneType](unsafe_from_address=addr),
            type_name=type_name,
            box_copy=_box_copy[T],
            destructor=_free_box[T],
        )

    def unsafe_origin_cast[new_origin: ImmOrigin](self) -> PointerRef[new_origin]:
        """Returns this reference with a different origin. The value must outlive `new_origin`.

        Parameters:
            new_origin: The new origin.

        Returns:
            The same reference under `new_origin`.
        """
        return PointerRef[new_origin](
            unsafe_source=self._source,
            type_name=self.type_name,
            box_copy=self._box_copy,
            destructor=self._destructor,
        )

    def _into_raw(self) -> MutExternalPointer[NoneType]:
        """Boxes a copy of the value for SQLite to own; SQLite frees it with `_destructor`.

        Returns:
            The box.
        """
        return self._box_copy(self._source)


def _value_pointer[
    T: AnyType
](value: MutExternalPointer[sqlite3_value], type_name: CStringSpan[ImmStaticOrigin]) raises -> Optional[
    MutExternalPointer[T]
]:
    """Returns the `T` bound to `value` as a pointer tagged `type_name`, if it holds one.

    Parameters:
        T: The pointed-to type. It must be the type that was bound under `type_name`.

    Args:
        value: A value SQLite passed in.
        type_name: The type tag.

    Returns:
        The pointer, or None if `value` isn't a pointer with that tag.

    Raises:
        FunctionUnavailableError: If the loaded libsqlite3 does not provide `sqlite3_value_pointer`.
    """
    guard case .some(ptr) = sqlite3_value_pointer(value, type_name.ptr()) else:
        return None
    return ptr.unsafe_bitcast[T]()
