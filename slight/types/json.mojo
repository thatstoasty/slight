"""`AsJSON`: store any value in a TEXT column as JSON, and read it back.

The `ToSQL`/`FromSQL` extensions for emberjson's own `Value` type, commented out below, are disabled.
`AsJSON[emberjson.Value]` stores and reads one as JSON text.
"""

import emberjson
from slight.types.from_sql import FromSQL, FromSQLError
from slight.types.to_sql import ToSQL, ToSQLError, ToSQLOutput, _JSONText
from slight.types.value import Value
from slight.types.value_ref import ValueRef


struct AsJSON[T: Movable & Deinitable](
    Copyable where conforms_to(T, Copyable), FromSQL, Movable, ToSQL, Writable where conforms_to(T, Writable), _JSONText
):
    """Wraps a value to bind it as JSON text, or to parse a column of JSON text.

    emberjson does the conversion both ways, whether or not `T` implements `ToSQL` or `FromSQL`,
    so its rules apply to everything inside: a `Bool` is stored as `true`, not 1.

    ```mojo
    _ = db.execute("INSERT INTO users VALUES (?1)", (AsJSON(settings^),))
    var settings = db.one_column[AsJSON[Settings]]("SELECT settings FROM users").into_inner()
    ```

    To read a struct that has fields with destructors, such as a `String`, emberjson needs it to be
    `Defaultable`. `T` must own its data: a type that borrows from the JSON text would dangle once
    the statement moves to the next row.

    Parameters:
        T: The type of the wrapped value.
    """

    var value: Self.T
    """The wrapped value."""

    def __init__(out self, var value: Self.T):
        """Wraps a value.

        Args:
            value: The value.
        """
        self.value = value^

    def __init__(out self, value: ValueRef) raises FromSQLError:
        """Parses a TEXT column holding JSON.

        A NULL column is an error; read an `Optional[AsJSON[T]]` to allow it. The JSON text
        `null` is not a NULL column, and is parsed like any other JSON.

        Args:
            value: The SQL value to parse.

        Raises:
            FromSQLError.invalid_type: If the value is not TEXT.
            FromSQLError.other: If the text is not valid JSON, or doesn't match `T`.
        """
        var text = value.unsafe_as_string_span()
        try:
            self.value = emberjson.from_json[Self.T](text)
        except e:
            raise FromSQLError.other(Error(e))

    def into_inner(deinit self) -> Self.T:
        """Unwraps the value.

        Returns:
            The wrapped value.
        """
        return self.value^

    def to_sql[ref_origin: ImmOrigin, //](ref[ref_origin] self) raises ToSQLError -> ToSQLOutput[ref_origin]:
        """Serializes the value to JSON.

        Returns:
            An owned TEXT value.

        Raises:
            ToSQLError.error: If emberjson can't serialize the value.
        """
        try:
            return Value.text(emberjson.to_json(self.value))
        except e:
            raise ToSQLError.error(Error(e))
