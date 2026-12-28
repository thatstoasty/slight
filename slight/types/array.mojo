"""`ValueArray`: a shared list of values that can be bound as a single parameter, for the `rarray` table-valued function.

SQLite can't bind a list to one `?`. `ValueArray` gets around that with SQLite's pointer-passing
interface (see `PointerRef`): binding a `ValueArray` hands SQLite another reference to the list
(no copying), which the `rarray` virtual table (`slight.vtab.array`) then reads back as rows.
"""

from slight.types.pointer import PointerRef
from slight.types.to_sql import ToSQL, ToSQLOutput
from slight.types.value import Value
from std.memory import ArcPointer


comptime ARRAY_POINTER_TYPE = "rarray".as_c_string_span()
"""The type tag `ValueArray` pointers are bound with. SQLite only hands a pointer back to code asking for the same tag."""


struct ValueArray(ImplicitlyCopyable, Sized, ToSQL):
    """A reference-counted list of SQL values, bound as one parameter of `rarray(?)`.

    Copies share the same list, so binding a `ValueArray` (or copying it into a cursor) doesn't
    copy its values:

    ```mojo
    var ids = ValueArray([Value.integer(1), Value.integer(3)])
    var stmt = db.prepare("SELECT name FROM users WHERE id IN rarray(?1)")
    for row in stmt.query([ids]):
        ...
    ```
    """

    var values: ArcPointer[List[Value]]
    """The shared values."""

    def __init__(out self, var values: List[Value]):
        """Wraps a list of values.

        Args:
            values: The values.
        """
        self.values = ArcPointer(values^)

    def __len__(self) -> Int:
        """Returns the number of values.

        Returns:
            The number of values.
        """
        return len(self.values[])

    def __getitem__(self, i: Int) -> ref[self.values[][0]] Value:
        """Returns value `i`.

        Args:
            i: The index.

        Returns:
            A reference to the value.
        """
        return self.values[][i]

    def to_sql[ref_origin: ImmOrigin, //](ref[ref_origin] self) -> ToSQLOutput[ref_origin]:
        """Bind the array as a pointer for `rarray(?)`. The values are shared, not copied.

        Returns:
            A pointer output tagged `rarray`.
        """
        return PointerRef[ref_origin].to(self, ARRAY_POINTER_TYPE)
