"""Arguments and conflict modes for writable virtual tables (xUpdate)."""
from slight.enums import DataType
from slight.sqlite3.authorizer import SQLITE_IGNORE
from slight.sqlite3.db import sqlite3_connection
from slight.sqlite3.result import SQLITE_ABORT
from slight.sqlite3.types import MutExternalPointer
from slight.sqlite3.value import sqlite3_value, sqlite3_value_int64, sqlite3_value_nochange, sqlite3_value_type
from slight.sqlite3.vtab import SQLITE_FAIL, SQLITE_REPLACE, SQLITE_ROLLBACK, sqlite3_vtab_on_conflict
from slight.types.from_sql import FromSQL, FromSQLError
from slight.types.value_ref import ValueRef
from std.builtin.rebind import downcast
from std.ffi import c_int


enum ConflictMode(Equatable, ImplicitlyCopyable, Writable):
    """The `ON CONFLICT` mode of the statement a writable virtual table is applying.

    Returned by `UpdateArgs.on_conflict()`. It only matters to a table that turned on
    constraint support with `VTabConnection.set_constraint_support(True)`.
    """

    case rollback
    """`SQLITE_ROLLBACK`: roll back the whole transaction."""
    case ignore
    """`SQLITE_IGNORE`: skip the conflicting row and carry on."""
    case fail
    """`SQLITE_FAIL`: stop, keeping the statement's earlier changes."""
    case abort
    """`SQLITE_ABORT`: stop and undo the statement's changes (the default)."""
    case replace
    """`SQLITE_REPLACE`: replace the conflicting row."""

    @staticmethod
    def _from_code(code: c_int) -> Self:
        """Maps a code from `sqlite3_vtab_on_conflict` to a mode.

        Args:
            code: The code.

        Returns:
            The mode; anything unrecognized is `abort`, SQLite's default.
        """
        if code == SQLITE_ROLLBACK:
            return Self.rollback
        if code == SQLITE_IGNORE:
            return Self.ignore
        if code == SQLITE_FAIL:
            return Self.fail
        if code == SQLITE_REPLACE:
            return Self.replace
        return Self.abort

    def code(self) -> c_int:
        """Returns the raw SQLite code.

        Returns:
            One of `SQLITE_ROLLBACK`, `SQLITE_IGNORE`, `SQLITE_FAIL`, `SQLITE_ABORT`, `SQLITE_REPLACE`.
        """
        match self:
            case .rollback:
                return SQLITE_ROLLBACK
            case .ignore:
                return SQLITE_IGNORE
            case .fail:
                return SQLITE_FAIL
            case .abort:
                return SQLITE_ABORT
            case .replace:
                return SQLITE_REPLACE

    def __eq__(self, other: Self) -> Bool:
        """Checks if two modes are the same.

        Args:
            other: The mode to compare against.

        Returns:
            True if both are the same mode.
        """
        return self.code() == other.code()

    def write_to(self, mut writer: Some[Writer]):
        """Writes the mode's name, e.g. `abort`.

        Args:
            writer: The writer to write to.
        """
        match self:
            case .rollback:
                writer.write("rollback")
            case .ignore:
                writer.write("ignore")
            case .fail:
                writer.write("fail")
            case .abort:
                writer.write("abort")
            case .replace:
                writer.write("replace")


struct UpdateArgs(Sized):
    """The arguments SQLite passes to a writable virtual table's xUpdate.

    They follow SQLite's layout (https://sqlite.org/vtab.html#xupdate), and every accessor
    takes an index into it:

    | Operation | `len()` | `[0]`     | `[1]`                       | `[2:]`         |
    | --------- | ------- | --------- | --------------------------- | -------------- |
    | DELETE    | 1       | the rowid |                             |                |
    | INSERT    | N + 2   | NULL      | the new rowid, or NULL      | the N columns  |
    | UPDATE    | N + 2   | old rowid | new rowid (may be the same) | the N columns  |

    Column `i` of the table (in schema order, hidden columns included) is at index `i + 2`.
    For a table declared `WITHOUT ROWID` (which needs a single-column PRIMARY KEY to be
    writable), `[0]` holds the primary key of the row to delete or update and `[1]` its new
    key for an UPDATE, flagged `no_change(1)` (and NULL) when the UPDATE keeps it; for an
    INSERT `[1]` is NULL and the key is only in its column. The
    rowid an insert callback returns is ignored. Only valid while the callback runs.
    """

    var argv: MutExternalPointer[MutExternalPointer[sqlite3_value]]
    """The argument array SQLite passed to xUpdate."""
    var argc: Int
    """The number of arguments."""
    var _db: MutExternalPointer[sqlite3_connection]
    """The connection the table belongs to."""

    def __init__(
        out self,
        argv: MutExternalPointer[MutExternalPointer[sqlite3_value]],
        argc: c_int,
        db: MutExternalPointer[sqlite3_connection],
    ):
        """Wraps the arguments passed to xUpdate.

        Args:
            argv: The argument array.
            argc: The number of arguments.
            db: The connection.
        """
        self.argv = argv
        self.argc = Int(argc)
        self._db = db

    def __len__(self) -> Int:
        """Returns the number of arguments.

        Returns:
            1 for a DELETE, otherwise the number of columns plus 2.
        """
        return self.argc

    def raw(self, i: Int) -> MutExternalPointer[sqlite3_value]:
        """Returns argument `i` as a raw `sqlite3_value` pointer.

        Args:
            i: The argument index.

        Returns:
            The raw value.
        """
        return self.argv[unsafe_offset=i]

    def unsafe_get_ref(self, i: Int) -> ValueRef[origin_of(self)]:
        """Returns argument `i` as a `ValueRef`, valid while the callback runs.

        Args:
            i: The argument index.

        Returns:
            The argument's value.
        """
        return ValueRef[origin_of(self)](self.raw(i))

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
        return downcast[T, FromSQL](self.unsafe_get_ref(i))

    def data_type(self, i: Int) -> DataType:
        """Returns the type of argument `i`.

        Args:
            i: The argument index.

        Returns:
            The argument's SQLite type.
        """
        return DataType(sqlite3_value_type(self.raw(i)))

    def is_null(self, i: Int) -> Bool:
        """Returns whether argument `i` is NULL.

        Args:
            i: The argument index.

        Returns:
            True if the argument is NULL.
        """
        return self.data_type(i) == DataType.null

    def int64(self, i: Int) -> Int64:
        """Returns argument `i` converted to an integer the way SQLite does (`sqlite3_value_int64`).

        Args:
            i: The argument index.

        Returns:
            The argument as an integer.
        """
        return sqlite3_value_int64(self.raw(i))

    def no_change(self, i: Int) -> Bool:
        """Returns whether argument `i` is a column the UPDATE doesn't change.

        True only for an UPDATE, for a column not in its `SET` list, and only if xColumn
        skipped setting a result for it because `Context.no_change()` was True. Such a
        column's value is NULL here; leave it as it is.

        Args:
            i: The argument index.

        Returns:
            True if the column is unchanged.
        """
        try:
            return sqlite3_value_nochange(self.raw(i)) != 0
        except:
            # Without sqlite3_value_nochange, xColumn always set a value, so every column is real.
            return False

    def on_conflict(self) -> ConflictMode:
        """Returns the `ON CONFLICT` mode of the statement being applied.

        Returns:
            The mode, `abort` if the statement didn't specify one.
        """
        try:
            return ConflictMode._from_code(sqlite3_vtab_on_conflict(self._db))
        except:
            return ConflictMode.abort
