"""Owning counterpart to `ValueRef`.

`ValueRef` borrows memory owned by SQLite (or by the Mojo value being bound),
so it can only ever describe data that already exists somewhere. `Value` owns
its payload instead, which is what makes it possible to bind a type whose SQL
representation has to be *computed* — a date formatted as ISO text, a UUID, an
enum rendered as a string — where there is no existing buffer to point at.

See `slight.types.to_sql.ToSQLOutput`, which is the enum a `ToSQL`
implementation returns to choose between borrowing and owning.
"""

from slight.types.from_sql import FromSQL, _ReadsNull
from slight.types.value_ref import ValueRef


union Value(Copyable, Defaultable, FromSQL, Writable, _ReadsNull):
    """An owning dynamic SQL value.

    This mirrors `ValueRef`, but every payload is owned rather than borrowed,
    so a `Value` stays valid independently of any statement or source buffer.

    Use `Value()` for NULL at runtime. `Value.null` is a comptime value, and
    since `Value` is not `ImplicitlyCopyable` it cannot be used as a runtime
    value directly; `match` arms such as `case .null:` are unaffected.
    """

    case null()
    """An owned SQL NULL value."""
    case integer(Int64)
    """An owned SQL INTEGER value."""
    case real(Float64)
    """An owned SQL REAL value."""
    case text(String)
    """An owned SQL TEXT value."""
    case blob(List[Byte])
    """An owned SQL BLOB value."""

    def __init__(out self):
        """Creates a SQL NULL value.

        `Defaultable` can't be derived for a `union`, so it is defined explicitly.
        """
        self = Self.null()

    def __init__(out self, value: ValueRef):
        """Copies a SQL value of any storage class, e.g. to read a column whose type isn't known.

        Args:
            value: The SQL value to copy.
        """
        match value:
            case .null():
                self = Self.null()
            case .integer(v):
                self = Self.integer(v)
            case .real(v):
                self = Self.real(v)
            case .text(v):
                self = Self.text(String(v))
            case .blob(v):
                self = Self.blob(List[Byte](v))

    def write_to(self, mut writer: Some[Writer]):
        """Write the string representation of the SQL value to the given writer.

        This method provides a way to serialize the SQL value into a human-readable
        format, suitable for logging or debugging purposes.

        Args:
            writer: The writer to which the string representation will be written.
        """
        match self:
            case .null():
                writer.write("NULL")
            case .integer(value):
                writer.write(value)
            case .real(value):
                writer.write(value)
            case .text(value):
                writer.write(value)
            case .blob(value):
                # TODO: Improve blob representation
                writer.write("BLOB(", len(value), " bytes)")
