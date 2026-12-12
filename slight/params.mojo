"""Params trait for binding parameter values to prepared statements."""
from std.builtin.constrained import _constrained_conforms_to
from slight.types.to_sql import ToSQL
from slight.bind import BindIndex
from slight.statement import Statement
from slight.error import BindError, SlightError


@fieldwise_init
struct InvalidParameterCountError(Copyable, Writable):
    """Error when the number of parameters given does not match the number the statement expects."""

    var given: Int
    """The number of parameters that were given."""
    var expected: Int
    """The number of parameters the statement expects."""

    def write_to(self, mut writer: Some[Writer]):
        """Writes both counts, e.g. `Invalid parameter count: got 3, expected 2`.

        Args:
            writer: The writer to write to.
        """
        writer.write("Invalid parameter count: got ", self.given, ", expected ", self.expected)


trait Params(Movable):
    """A trait for types that can be used as parameters in SQL queries."""

    def bind[origin: MutOrigin, //](self, mut stmt: Statement[origin]) raises BindError:
        """Binds the parameters to the given statement.

        Args:
            stmt: The statement to bind the parameters to.

        Raises:
            BindError: If the parameters cannot be bound to the statement.
        """
        ...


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


__extension Dict(Params):
    def bind[origin: MutOrigin, //](self, mut stmt: Statement[origin]) raises BindError:
        """Binds the parameters to the given statement.

        Args:
            self: Temporary docstring due to extension bug.
            stmt: The statement to bind the parameters to.

        Raises:
            InvalidParameterCountError: If the number of parameters given doesn't match the statement.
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

        for kv in self.items():
            stmt.bind_parameter(kv.value, kv.key.bind_idx(stmt))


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
