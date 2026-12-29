"""Params trait for binding parameter values to prepared statements."""
from slight.bind import BindIndex, BindIndexError
from slight.error import BindError
from slight.statement import Statement
from slight.types.to_sql import ToSQL
from std.builtin.constrained import _constrained_conforms_to


@fieldwise_init
struct InvalidParameterCountError(Copyable, Writable):
    """Error when the number of parameters given does not match the number the statement expects."""

    var given: Int
    """The number of parameters that were given.

    When an iterable that doesn't know its length has too many, this is the least it could have given.
    """
    var expected: Int
    """The number of parameters the statement expects."""

    def write_to(self, mut writer: Some[Writer]):
        """Writes both counts, e.g. `Invalid parameter count: got 3, expected 2`.

        Args:
            writer: The writer to write to.
        """
        writer.write("Invalid parameter count: got ", self.given, ", expected ", self.expected)


trait Params(Movable):
    """A trait for types that can be used as parameters in SQL queries.

    A type that doesn't conform to this trait can still be used if it is an `Iterable`, or a `Copyable`
    `IterableOwned`, whose elements conform to `ToSQL`. Its elements are bound by position, in iteration order.
    """

    def bind[origin: MutOrigin, //](self, mut stmt: Statement[origin]) raises BindError:
        """Binds the parameters to the given statement.

        Args:
            stmt: The statement to bind the parameters to.

        Raises:
            BindError: If the parameters cannot be bound to the statement.
        """
        ...


def _assert_params[P: AnyType]():
    """Fails to compile unless `P` implements `Params` or can be iterated over.

    `_bind_iterator` checks that the elements of an iterable conform to `ToSQL`.

    Parameters:
        P: The type of the parameters to bind.
    """
    comptime assert (
        conforms_to(P, Params)
        or conforms_to(P, Iterable)
        or (conforms_to(P, IterableOwned) and conforms_to(P, Copyable))
    ), (
        t"`params` must conform to the `Params` trait, or be an iterable of `ToSQL` values (`Iterable`, or"
        t" `IterableOwned` and `Copyable`). {reflect[P].name()} is neither. Try a tuple or a list of parameters."
    )


def _bind_params[P: AnyType, origin: MutOrigin, //](params: P, mut stmt: Statement[origin]) raises BindError:
    """Binds `params` to `stmt`, using its `Params` implementation or else iterating over it.

    Parameters:
        P: The type of the parameters to bind.
        origin: The origin of the statement's connection.

    Args:
        params: The parameters to bind. An iterable's elements are bound by position.
        stmt: The statement to bind the parameters to.

    Raises:
        BindError: If the parameters cannot be bound to the statement.
    """
    _assert_params[P]()
    comptime if conforms_to(P, Params):
        params.bind(stmt)
    elif conforms_to(P, Iterable):
        _bind_iterator(params.__iter__(), stmt)
    elif conforms_to(P, IterableOwned) and conforms_to(P, Copyable):
        _bind_iterator(params.copy().__iter__(), stmt)


def _bind_iterator[I: Iterator, origin: MutOrigin, //](var iterator: I, mut stmt: Statement[origin]) raises BindError:
    """Binds each element of `iterator` by position.

    Takes at most one element more than the statement expects, so an infinite iterator raises instead of hanging.

    Parameters:
        I: The type of the iterator.
        origin: The origin of the statement's connection.

    Args:
        iterator: The iterator whose elements to bind.
        stmt: The statement to bind the parameters to.

    Raises:
        InvalidParameterCountError: If the iterator yields more or fewer elements than the statement expects.
    """
    comptime assert conforms_to(I.Element, ToSQL & Deinitable), (
        t"`params` is an iterable, so its elements must conform to the `ToSQL` trait and be `Deinitable`."
        t" {reflect[I.Element].name()} does not."
    )

    var expected = Int(stmt.bind_parameter_count())
    var index = 0
    while True:
        var element: I.Element
        try:
            element = iterator.__next__()
        except:
            break
        index += 1  # The leftmost SQL parameter has an index of 1.
        if index > expected:
            # The iterator may not know its length, so this counts what it is certain to have left.
            raise InvalidParameterCountError(given=index + iterator.bounds()[0], expected=expected)
        stmt.bind_parameter(element, UInt(index))
    if index != expected:
        raise InvalidParameterCountError(given=index, expected=expected)


__extension Optional(Params):
    def bind[origin: MutOrigin, //](self, mut stmt: Statement[origin]) raises BindError:
        """Binds the optional as the statement's only parameter, which is NULL if the optional is empty.

        Without this, an optional would be bound as an iterable, and an empty one would give no parameters.

        Args:
            self: Temporary docstring due to extension bug.
            stmt: The statement to bind the parameter to.

        Raises:
            InvalidParameterCountError: If the statement doesn't expect exactly one parameter.
        """
        comptime assert conforms_to(
            Self.T, ToSQL
        ), t"The type, `{reflect[Self.T].name()}`, must conform to the `ToSQL` trait."

        var expected = Int(stmt.bind_parameter_count())
        if expected != 1:
            raise InvalidParameterCountError(given=1, expected=expected)
        stmt.bind_parameter(self, 1)


__extension List(Params):
    def bind[origin: MutOrigin, //](self, mut stmt: Statement[origin]) raises BindError:
        """Binds the parameters to the given statement.

        Args:
            self: Temporary docstring due to extension bug.
            stmt: The statement to bind the parameters to.

        Raises:
            InvalidParameterCountError: If the number of parameters given doesn't match the statement.
        """
        comptime assert conforms_to(
            Self.T, ToSQL
        ), t"The type, `{reflect[Self.T].name()}`, must conform to the `ToSQL` trait."
        _constrained_conforms_to[
            conforms_to(Self.T, ToSQL),
            Parent=Self,
            Element=Self.T,
            parent_conforms_to="Params",
            element_conforms_to="ToSQL",
        ]()

        var expected = Int(stmt.bind_parameter_count())
        var index = 0
        for i in range(len(self)):
            index += 1  # The leftmost SQL parameter has an index of 1.
            if index > expected:
                break
            stmt.bind_parameter(self[i], UInt(index))
        if index != expected:
            raise InvalidParameterCountError(given=len(self), expected=expected)


__extension Array(Params):
    def bind[origin: MutOrigin, //](self, mut stmt: Statement[origin]) raises BindError:
        """Binds the parameters to the given statement.

        Args:
            self: Temporary docstring due to extension bug.
            stmt: The statement to bind the parameters to.

        Raises:
            InvalidParameterCountError: If the number of parameters given doesn't match the statement.
        """
        comptime assert conforms_to(
            Self.T, ToSQL
        ), t"The type, `{reflect[Self.T].name()}`, must conform to the `ToSQL` trait."
        _constrained_conforms_to[
            conforms_to(Self.T, ToSQL),
            Parent=Self,
            Element=Self.T,
            parent_conforms_to="Params",
            element_conforms_to="ToSQL",
        ]()

        var expected = Int(stmt.bind_parameter_count())
        comptime if Self.length > 0:
            var index = 0
            for i in range(len(self)):
                index += 1  # The leftmost SQL parameter has an index of 1.
                if index > expected:
                    break
                stmt.bind_parameter(self[i], UInt(index))
            if index != expected:
                raise InvalidParameterCountError(given=Self.length, expected=expected)
        else:
            # Without this, parameters the statement expects would silently be left NULL.
            if expected != 0:
                raise InvalidParameterCountError(given=0, expected=expected)


__extension SIMD(Params):
    def bind[origin: MutOrigin, //](self, mut stmt: Statement[origin]) raises BindError:
        """Binds each lane of a vector to one parameter. Inside a tuple or list, a vector is a single value instead.

        A scalar is rejected at compile time, since `(x,)` says more clearly that there is one parameter.

        Args:
            self: Temporary docstring due to extension bug.
            stmt: The statement to bind the parameters to.

        Raises:
            InvalidParameterCountError: If the number of lanes doesn't match the statement.
        """
        comptime assert Self.length > 1, "A scalar can't be used as `params`. Put it in a tuple: `(x,)`."

        var expected = Int(stmt.bind_parameter_count())
        if Self.length != expected:
            raise InvalidParameterCountError(given=Self.length, expected=expected)
        for i in range(Self.length):
            stmt.bind_parameter(self[i], UInt(i + 1))


__extension Dict(Params):
    def bind[origin: MutOrigin, //](self, mut stmt: Statement[origin]) raises BindError:
        """Binds each value to the parameter its key names. Every parameter needs a value; use None for NULL.

        Args:
            self: Temporary docstring due to extension bug.
            stmt: The statement to bind the parameters to.

        Raises:
            BindIndexError: If a key isn't a parameter of the statement, or a parameter has no value.
        """
        comptime assert conforms_to(
            Self.K, BindIndex
        ), t"The type of the keys, {reflect[Self.K].name()} must conform to the `BindIndex` trait."
        comptime assert conforms_to(
            Self.V, ToSQL
        ), t"The type of the values, {reflect[Self.V].name()} must conform to the `ToSQL` trait."
        _constrained_conforms_to[
            conforms_to(Self.K, BindIndex),
            Parent=Self,
            Element=Self.K,
            parent_conforms_to="Params",
            element_conforms_to="BindIndex",
        ]()
        _constrained_conforms_to[
            conforms_to(Self.V, ToSQL) and conforms_to(Self.K, BindIndex),
            Parent=Self,
            Element=Self.V,
            parent_conforms_to="Params",
            element_conforms_to="ToSQL",
        ]()

        var expected = Int(stmt.bind_parameter_count())
        var bound = List[Bool](length=expected, fill=False)
        for kv in self.items():
            var index = kv.key.bind_idx(stmt)
            stmt.bind_parameter(kv.value, index)  # Raises if the index is out of range.
            bound[Int(index) - 1] = True

        # Without this, a parameter left out would silently be NULL, or keep the value of an earlier execution.
        for i in range(expected):
            if not bound[i]:
                var name = stmt.parameter_name(UInt(i + 1))
                raise BindIndexError(t"No value given for parameter {name.or_else(String('?', i + 1))}")


__extension Tuple(Params):
    def bind[origin: MutOrigin, //](self, mut stmt: Statement[origin]) raises BindError:
        """Binds the parameters to the given statement.

        Args:
            self: Temporary docstring due to extension bug.
            stmt: The statement to bind the parameters to.

        Raises:
            InvalidParameterCountError: If the number of parameters given doesn't match the statement.
        """
        comptime parameter_count = len(Self.Ts)
        var expected = Int(stmt.bind_parameter_count())
        comptime if parameter_count <= 0:
            # Without this, parameters the statement expects would silently be left NULL.
            if expected != 0:
                raise InvalidParameterCountError(given=0, expected=expected)

        var index = 0
        comptime for i in range(parameter_count):
            comptime assert conforms_to(Self.Ts[i], ToSQL), (
                t"All elements of the tuple must conform to `ToSQL`. Element at index {i}, of type"
                t" {reflect[Self.Ts[i]].name()}, does not conform to `ToSQL`"
            )
            index += 1  # The leftmost SQL parameter has an index of 1.
            if index > expected:
                break
            stmt.bind_parameter(self[i], UInt(index))

        if index != expected:
            raise InvalidParameterCountError(given=parameter_count, expected=expected)
