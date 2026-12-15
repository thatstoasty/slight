"""Safe views over the data SQLite passes to a virtual table's xBestIndex and xFilter callbacks."""
from slight.enums import DataType
from slight.error import SqliteError
from slight.result import SqliteResult
from slight.sqlite3.memory import sqlite3_free
from slight.sqlite3.types import MutExternalPointer
from slight.sqlite3.value import sqlite3_value, sqlite3_value_int64, sqlite3_value_type
from slight.sqlite3.vtab import (
    SQLITE_INDEX_CONSTRAINT_EQ,
    SQLITE_INDEX_CONSTRAINT_FUNCTION,
    SQLITE_INDEX_CONSTRAINT_GE,
    SQLITE_INDEX_CONSTRAINT_GLOB,
    SQLITE_INDEX_CONSTRAINT_GT,
    SQLITE_INDEX_CONSTRAINT_IS,
    SQLITE_INDEX_CONSTRAINT_ISNOT,
    SQLITE_INDEX_CONSTRAINT_ISNOTNULL,
    SQLITE_INDEX_CONSTRAINT_ISNULL,
    SQLITE_INDEX_CONSTRAINT_LE,
    SQLITE_INDEX_CONSTRAINT_LIKE,
    SQLITE_INDEX_CONSTRAINT_LIMIT,
    SQLITE_INDEX_CONSTRAINT_LT,
    SQLITE_INDEX_CONSTRAINT_MATCH,
    SQLITE_INDEX_CONSTRAINT_NE,
    SQLITE_INDEX_CONSTRAINT_OFFSET,
    SQLITE_INDEX_CONSTRAINT_REGEXP,
    SQLITE_INDEX_SCAN_UNIQUE,
    sqlite3_index_info,
    sqlite3_vtab_collation,
    sqlite3_vtab_distinct,
    sqlite3_vtab_in,
    sqlite3_vtab_in_first,
    sqlite3_vtab_in_next,
    sqlite3_vtab_rhs_value,
)
from slight.sqlite_buffer import _sqlite_buffer
from slight.types.from_sql import FromSQL, FromSQLError
from slight.types.pointer import _value_pointer
from slight.types.value_ref import ValueRef
from std.builtin.rebind import downcast
from std.ffi import CStringSpan, c_int, c_uchar


__enum DistinctMode(Equatable, ImplicitlyCopyable, Writable):
    """How much of the `ORDER BY` a query really needs, from `IndexInfo.distinct()`.

    It tells a virtual table when it may return rows in a looser order than the `ORDER BY`
    it was given (see https://sqlite.org/c3ref/vtab_distinct.html). Only relevant to a
    table that consumes the `ORDER BY` with `set_order_by_consumed()`.
    """

    case ordered
    """0: rows must come out in the `ORDER BY` order."""
    case grouped
    """1: the `ORDER BY` is from a `GROUP BY`: rows with equal values only need to be adjacent."""
    case distinct
    """2: the query is `DISTINCT`: rows with equal values may be returned once, in any order."""
    case distinct_ordered
    """3: the query is `DISTINCT` and ordered: duplicates may be dropped, but order must be kept."""

    def code(self) -> Int:
        """Returns the raw value of `sqlite3_vtab_distinct`.

        Returns:
            0 to 3.
        """
        match self:
            case .ordered:
                return 0
            case .grouped:
                return 1
            case .distinct:
                return 2
            case .distinct_ordered:
                return 3

    def __eq__(self, other: Self) -> Bool:
        """Checks if two modes are the same.

        Args:
            other: The mode to compare against.

        Returns:
            True if both are the same mode.
        """
        return self.code() == other.code()

    def write_to(self, mut writer: Some[Writer]):
        """Writes the mode's name, e.g. `distinct`.

        Args:
            writer: The writer to write to.
        """
        match self:
            case .ordered:
                writer.write("ordered")
            case .grouped:
                writer.write("grouped")
            case .distinct:
                writer.write("distinct")
            case .distinct_ordered:
                writer.write("distinct_ordered")


@fieldwise_init
struct IndexConstraintOp(Equatable, ImplicitlyCopyable, TrivialRegisterPassable, Writable):
    """The operator of a constraint SQLite offers to a virtual table in xBestIndex.

    A struct rather than an enum because `FUNCTION` and above are a range: values from 150
    upward are operators a virtual table defined with xFindFunction.
    """

    var value: c_int
    """The raw `SQLITE_INDEX_CONSTRAINT_*` code."""

    comptime EQ = Self(SQLITE_INDEX_CONSTRAINT_EQ)
    """`=`"""
    comptime GT = Self(SQLITE_INDEX_CONSTRAINT_GT)
    """`>`"""
    comptime LE = Self(SQLITE_INDEX_CONSTRAINT_LE)
    """`<=`"""
    comptime LT = Self(SQLITE_INDEX_CONSTRAINT_LT)
    """`<`"""
    comptime GE = Self(SQLITE_INDEX_CONSTRAINT_GE)
    """`>=`"""
    comptime MATCH = Self(SQLITE_INDEX_CONSTRAINT_MATCH)
    """`MATCH`"""
    comptime LIKE = Self(SQLITE_INDEX_CONSTRAINT_LIKE)
    """`LIKE`"""
    comptime GLOB = Self(SQLITE_INDEX_CONSTRAINT_GLOB)
    """`GLOB`"""
    comptime REGEXP = Self(SQLITE_INDEX_CONSTRAINT_REGEXP)
    """`REGEXP`"""
    comptime NE = Self(SQLITE_INDEX_CONSTRAINT_NE)
    """`!=` or `<>`"""
    comptime IS_NOT = Self(SQLITE_INDEX_CONSTRAINT_ISNOT)
    """`IS NOT`"""
    comptime IS_NOT_NULL = Self(SQLITE_INDEX_CONSTRAINT_ISNOTNULL)
    """`IS NOT NULL`"""
    comptime IS_NULL = Self(SQLITE_INDEX_CONSTRAINT_ISNULL)
    """`IS NULL`"""
    comptime IS = Self(SQLITE_INDEX_CONSTRAINT_IS)
    """`IS`"""
    comptime LIMIT = Self(SQLITE_INDEX_CONSTRAINT_LIMIT)
    """The query's `LIMIT` value."""
    comptime OFFSET = Self(SQLITE_INDEX_CONSTRAINT_OFFSET)
    """The query's `OFFSET` value."""
    comptime FUNCTION = Self(SQLITE_INDEX_CONSTRAINT_FUNCTION)
    """The first code available to functions overloaded with xFindFunction."""

    def write_to(self, mut writer: Some[Writer]):
        """Writes the raw operator code.

        Args:
            writer: The writer to write to.
        """
        writer.write("IndexConstraintOp(", self.value, ")")


@fieldwise_init
struct IndexConstraint(ImplicitlyCopyable, Writable):
    """A `WHERE` term SQLite offers to a virtual table in xBestIndex, from `IndexInfo.constraint()`."""

    var column: Int
    """The constrained column, counting hidden columns; -1 for the rowid."""
    var op: IndexConstraintOp
    """The comparison operator."""
    var usable: Bool
    """Whether the right-hand value is available in this plan. Only usable constraints may be used."""


@fieldwise_init
struct IndexOrderBy(ImplicitlyCopyable, Writable):
    """A term of the query's `ORDER BY` clause, from `IndexInfo.order_by()`."""

    var column: Int
    """The column being sorted on."""
    var desc: Bool
    """Whether the order is descending."""


struct IndexInfo:
    """A view of the `sqlite3_index_info` SQLite passes to xBestIndex.

    Wrap the pointer a `VTabBestIndexFn` receives to read the query's constraints and
    `ORDER BY` terms and to describe the plan the table will use:

    ```mojo
    var info = IndexInfo(index_info)
    for i in range(info.constraint_count()):
        var c = info.constraint(i)
        if c.usable and c.op == IndexConstraintOp.EQ and c.column == 1:
            info.set_argv_index(i, 1)  # Pass the value to xFilter as argv[0].
            info.set_omit(i)           # The table checks it, so SQLite need not.
    info.set_estimated_cost(10.0)
    ```

    Only valid while the xBestIndex callback runs.
    """

    var ptr: MutExternalPointer[sqlite3_index_info]
    """The `sqlite3_index_info` SQLite passed to xBestIndex."""

    def __init__(out self, ptr: MutExternalPointer[sqlite3_index_info]):
        """Wraps the `sqlite3_index_info` passed to an xBestIndex callback.

        Args:
            ptr: The pointer the callback received.
        """
        self.ptr = ptr

    def constraint_count(self) -> Int:
        """Returns the number of constraints SQLite is offering.

        Returns:
            The number of constraints.
        """
        return Int(self.ptr[].nConstraint)

    def constraint(self, i: Int) -> IndexConstraint:
        """Returns constraint `i`.

        Args:
            i: The constraint index, from 0 to `constraint_count() - 1`.

        Returns:
            The constraint.
        """
        ref c = self.ptr[].aConstraint[unsafe_offset=i]
        return IndexConstraint(Int(c.iColumn), IndexConstraintOp(Int32(c.op)), c.usable != 0)

    def set_argv_index(mut self, i: Int, argv_index: Int):
        """Passes the right-hand value of constraint `i` to xFilter.

        Args:
            i: The constraint index.
            argv_index: The 1-based position the value takes in xFilter's arguments. Positions
                in use must be 1, 2, 3, ... with no gaps.
        """
        self.ptr[].aConstraintUsage[unsafe_offset=i].argvIndex = c_int(argv_index)

    def set_omit(mut self, i: Int, omit: Bool = True):
        """Tells SQLite whether it can skip re-checking constraint `i` on each row.

        Only takes effect for constraints that also have an argv index.

        Args:
            i: The constraint index.
            omit: Whether the table guarantees the constraint itself.
        """
        self.ptr[].aConstraintUsage[unsafe_offset=i].omit = c_uchar(1) if omit else c_uchar(0)

    def collation(self, i: Int) raises -> String:
        """Returns the collation SQLite will compare constraint `i` with, e.g. `BINARY`.

        Args:
            i: The constraint index.

        Returns:
            The collation name.

        Raises:
            Error: If the loaded libsqlite3 does not provide `sqlite3_vtab_collation`.
        """
        var name = sqlite3_vtab_collation(self.ptr, c_int(i))
        return String(name.value()) if name else String("BINARY")

    def order_by_count(self) -> Int:
        """Returns the number of `ORDER BY` terms.

        Returns:
            The number of terms.
        """
        return Int(self.ptr[].nOrderBy)

    def order_by(self, i: Int) -> IndexOrderBy:
        """Returns `ORDER BY` term `i`.

        Args:
            i: The term index, from 0 to `order_by_count() - 1`.

        Returns:
            The term.
        """
        ref o = self.ptr[].aOrderBy[unsafe_offset=i]
        return IndexOrderBy(Int(o.iColumn), o.desc != 0)

    def set_order_by_consumed(mut self, consumed: Bool = True):
        """Tells SQLite whether the rows will come out in `ORDER BY` order, so it can skip sorting.

        Args:
            consumed: Whether the table returns rows in the requested order.
        """
        self.ptr[].orderByConsumed = c_int(1) if consumed else c_int(0)

    def idx_num(self) -> Int:
        """Returns the plan number passed to xFilter.

        Returns:
            The plan number set so far (0 by default).
        """
        return Int(self.ptr[].idxNum)

    def set_idx_num(mut self, idx_num: Int):
        """Sets the plan number passed to xFilter, to tell it which plan was chosen.

        Args:
            idx_num: The plan number.
        """
        self.ptr[].idxNum = c_int(idx_num)

    def idx_str(self) -> Optional[String]:
        """Returns the plan string set by `set_idx_str`, if any.

        Returns:
            The string, or None.
        """
        if Int(self.ptr[].idxStr) == 0:
            return None
        return String(CStringSpan(unsafe_from_ptr=self.ptr[].idxStr.unsafe_mut_cast[False]()))

    def set_idx_str(mut self, idx_str: String) raises:
        """Sets a string describing the plan, which xFilter receives as `idx_str`.

        Useful for passing more than `idx_num` can hold, e.g. which constraint goes with which
        argument. SQLite frees the copy made here.

        Args:
            idx_str: The string.

        Raises:
            Error: If memory for the copy can't be allocated.
        """
        var copy = _sqlite_buffer(idx_str)
        if not copy:
            raise Error("out of memory copying idx_str")
        if self.ptr[].needToFreeIdxStr != 0 and Int(self.ptr[].idxStr) != 0:
            sqlite3_free(self.ptr[].idxStr.unsafe_bitcast[NoneType]())
        self.ptr[].idxStr = copy.value()
        self.ptr[].needToFreeIdxStr = 1

    def set_scan_unique(mut self, unique: Bool = True):
        """Declares that the plan returns at most one row (`SQLITE_INDEX_SCAN_UNIQUE`).

        SQLite can then skip work it would do for a multi-row scan, e.g. statement journals
        for an UPDATE or DELETE that touches one row.

        Args:
            unique: Whether the plan is unique.
        """
        if unique:
            self.ptr[].idxFlags |= SQLITE_INDEX_SCAN_UNIQUE
        else:
            self.ptr[].idxFlags &= ~SQLITE_INDEX_SCAN_UNIQUE

    def set_estimated_cost(mut self, cost: Float64):
        """Sets the estimated cost of this plan, roughly the number of disk accesses.

        Args:
            cost: The cost estimate.
        """
        self.ptr[].estimatedCost = cost

    def set_estimated_rows(mut self, rows: Int64):
        """Sets the estimated number of rows this plan returns.

        Args:
            rows: The row estimate.
        """
        self.ptr[].estimatedRows = rows

    def columns_used(self) -> UInt64:
        """Returns a bitmask of the columns the query reads.

        Returns:
            Bit `i` is set if column `i` is used; bit 63 covers column 63 and above.
        """
        return self.ptr[].colUsed

    def distinct(self) raises -> DistinctMode:
        """Returns how strictly the query needs the `ORDER BY` order (`sqlite3_vtab_distinct`).

        Returns:
            The mode.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not provide `sqlite3_vtab_distinct` (3.38+).
        """
        var code = sqlite3_vtab_distinct(self.ptr)
        if code == 1:
            return DistinctMode.grouped
        elif code == 2:
            return DistinctMode.distinct
        elif code == 3:
            return DistinctMode.distinct_ordered
        return DistinctMode.ordered

    def is_in_constraint(self, i: Int) raises -> Bool:
        """Returns whether constraint `i` is an `IN (...)` that can be handled as one list.

        Args:
            i: The constraint index.

        Returns:
            True for an `=` constraint from `IN` whose values can all be passed to xFilter at once.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not provide `sqlite3_vtab_in` (3.38+).
        """
        return sqlite3_vtab_in(self.ptr, c_int(i), c_int(-1)) != 0

    def set_in_constraint(mut self, i: Int, handle: Bool = True) raises -> Bool:
        """Asks for the whole `IN` list of constraint `i` in one xFilter call, or one value per call.

        With `handle` True, and once the constraint has an argv index (`set_argv_index`), the
        xFilter argument for it is a list to read with `FilterArgs.in_values()`. Otherwise
        SQLite calls xFilter once per value, as it does by default.

        Args:
            i: The constraint index.
            handle: Whether to receive the whole list at once.

        Returns:
            True if constraint `i` is an `IN` that can be handled all at once.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not provide `sqlite3_vtab_in` (3.38+).
        """
        return sqlite3_vtab_in(self.ptr, c_int(i), c_int(1) if handle else c_int(0)) != 0

    def rhs_value(self, i: Int) raises -> Optional[ValueRef[origin_of(self)]]:
        """Returns the right-hand side of constraint `i`, if it is known while planning.

        It is known for a constant such as `x = 5`. It isn't for a parameter (`x = ?1`: the plan
        is made before anything is bound), an `IN` list, or a value from another table in a join.

        Args:
            i: The constraint index.

        Returns:
            The value, or None if it isn't available yet.

        Raises:
            SqliteError: If SQLite fails (other than the value being unavailable).
            FunctionUnavailableError: If the loaded libsqlite3 does not provide `sqlite3_vtab_rhs_value` (3.38+).
        """
        var value: Optional[MutExternalPointer[sqlite3_value]] = None
        var rc = sqlite3_vtab_rhs_value(self.ptr, c_int(i), Pointer(to=value))
        if rc == SqliteResult.NOT_FOUND or not value:
            return None
        if rc != SqliteResult.OK:
            raise SqliteError(rc, String("sqlite3_vtab_rhs_value failed for constraint ", i))
        return ValueRef[origin_of(self)](value.value())


struct FilterArgs(Sized):
    """A view of the arguments SQLite passes to xFilter.

    The arguments are the right-hand values of the constraints xBestIndex gave an argv index,
    in that order. Wrap the `argv`/`argc` a `VTabFilterFn` receives:

    ```mojo
    var args = FilterArgs(argv, argc)
    if len(args) > 0 and not args.is_null(0):
        var start = args.int64(0)
    ```

    Only valid while the xFilter callback runs.
    """

    var argv: MutExternalPointer[MutExternalPointer[sqlite3_value]]
    """The argument array SQLite passed to xFilter."""
    var argc: Int
    """The number of arguments."""

    def __init__(out self, argv: MutExternalPointer[MutExternalPointer[sqlite3_value]], argc: c_int):
        """Wraps the arguments passed to an xFilter callback.

        Args:
            argv: The argument array the callback received.
            argc: The number of arguments.
        """
        self.argv = argv
        self.argc = Int(argc)

    def __len__(self) -> Int:
        """Returns the number of arguments.

        Returns:
            The number of arguments.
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

    def get_ref(self, i: Int) -> ValueRef[origin_of(self)]:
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
        return downcast[T, FromSQL](self.get_ref(i))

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

        Text is parsed as a number, reals are truncated, and NULL or unparsable text is 0.

        Args:
            i: The argument index.

        Returns:
            The argument as an integer.
        """
        return sqlite3_value_int64(self.raw(i))

    def pointer[
        T: AnyType
    ](self, i: Int, type_name: CStringSpan[ImmStaticOrigin]) raises -> Optional[MutExternalPointer[T]]:
        """Returns argument `i` as a pointer to `T`, if it was passed as a pointer tagged `type_name`.

        The pointee is owned by SQLite and stays valid until the scan is restarted or finished;
        copy it (e.g. an `ArcPointer`) to keep it longer.

        Parameters:
            T: The pointed-to type; it must be the type bound under `type_name`.

        Args:
            i: The argument index.
            type_name: The type tag, e.g. `"rarray".as_c_string_span()`.

        Returns:
            The pointer, or None if the argument isn't a pointer with that tag.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not provide `sqlite3_value_pointer`.
        """
        return _value_pointer[T](self.raw(i), type_name)

    def in_values(self, i: Int) -> InValues[origin_of(self)]:
        """Returns the values of an `IN (...)` list passed as argument `i`.

        Argument `i` must be for a constraint xBestIndex accepted with
        `IndexInfo.set_in_constraint(..., True)`; otherwise reading it raises.

        ```mojo
        var values = args.in_values(0)
        while True:
            var value = values.next()
            if not value:
                break
            print(value.value())
        ```

        Args:
            i: The argument index.

        Returns:
            A reader over the list.
        """
        return InValues[origin_of(self)](self.raw(i))


struct InValues[origin: ImmOrigin]:
    """Reads the values of an `IN (...)` list handed to xFilter, from `FilterArgs.in_values()`.

    Parameters:
        origin: The origin of the `FilterArgs` it reads from.
    """

    var _list: MutExternalPointer[sqlite3_value]
    """The xFilter argument holding the list."""
    var _started: Bool
    """Whether the first value has been read."""

    def __init__(out self, list: MutExternalPointer[sqlite3_value]):
        """Creates a reader positioned before the first value.

        Args:
            list: The xFilter argument holding the list.
        """
        self._list = list
        self._started = False

    def next(mut self) raises -> Optional[ValueRef[Self.origin]]:
        """Returns the next value, or None after the last one.

        Values come out in no particular order, without duplicates.

        Returns:
            The next value.

        Raises:
            SqliteError: If the argument isn't an `IN` list handled all at once, or SQLite fails.
            FunctionUnavailableError: If the loaded libsqlite3 does not provide `sqlite3_vtab_in_first` (3.38+).
        """
        var value: Optional[MutExternalPointer[sqlite3_value]] = None
        var rc: SqliteResult
        if self._started:
            rc = sqlite3_vtab_in_next(self._list, Pointer(to=value))
        else:
            self._started = True
            rc = sqlite3_vtab_in_first(self._list, Pointer(to=value))
        if rc == SqliteResult.DONE:
            return None
        if rc != SqliteResult.OK:
            raise SqliteError(rc, String("could not read IN list values"))
        if not value:
            return None
        return ValueRef[Self.origin](value.value())
