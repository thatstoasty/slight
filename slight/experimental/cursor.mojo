"""An experimental query API that lets the compiler catch rows used after the statement moves on."""
from slight.error import QueryReturnedNoRowsError, SlightError
from slight.params import Params
from slight.row import Row
from slight.statement import InvalidColumnIndexError, Statement


struct Cursor[conn: MutOrigin](Movable):
    """A running query that owns its statement.

    **Experimental.**

    A `Cursor` is positioned on a row, or past the last one. Unlike `Rows`, it
    owns the `Statement`, and `next()` consumes the cursor and returns a new one.
    A `Row` (and any `ValueRef` or span taken from it) borrows the cursor, so
    the compiler rejects using it after the cursor has moved on to the next row,
    as long as each row is held in its own variable:

    ```mojo
    from slight import Connection, Cursor

    var db = Connection.open_in_memory()
    var cursor = db.cursor("SELECT 1 UNION ALL SELECT 2")
    while cursor.has_row():
        var current = cursor^             # a new variable for each row
        print(current.get[Int](0))
        cursor = current^.next()          # `current` and its views are dead from here
    ```

    Writing `cursor = cursor^.next()` on one variable compiles even while an
    older view is still in use, because the variable is valid again once it is
    reassigned. The `Row` step-count check still catches that at runtime with
    `-D ASSERT=all`, but only for reads through a `Row`.

    To use a `for` loop instead, iterate over `rows()`. It trades some of the
    compile-time checks for runtime ones; see its docs.

    Stepping or resetting the statement directly is not possible while the
    cursor owns it. Call `into_statement()` to get it back, reset and ready to
    run again. Dropping the cursor finalizes the statement, as does an error
    from `next()`.

    Parameters:
        conn: The origin of the connection that prepared the statement.
    """

    var _stmt: Statement[Self.conn]
    """The statement this cursor steps through."""
    var _has_row: Bool
    """Whether the statement is positioned on a row."""
    var _error: Optional[SlightError]
    """The error that ended the last `for` loop over `rows()`, if any."""

    def __init__[P: AnyType, //](out self, var stmt: Statement[Self.conn], params: P = ()) raises SlightError:
        """Binds `params` to `stmt` and steps to the first row.

        Parameters:
            P: The type of the parameters to bind. Must conform to the `Params` trait.

        Args:
            stmt: The statement to run. It is finalized if binding or the first step fails.
            params: Parameters to bind to the statement.

        Raises:
            SqliteError: If stepping the statement fails.
            InvalidParameterCountError: If the number of parameters given doesn't match the statement.
        """
        comptime assert conforms_to(
            P, Params
        ), t"`params` must conform to the `Params` trait. {reflect[P].name()} does not implement `Params`."
        # Reset in case the statement was stepped by hand. The result repeats the previous step's error, if any.
        _ = stmt.stmt.reset()
        params.bind(stmt)
        var has_row = stmt.step()
        if not has_row:
            # Release the statement's read lock now rather than when the cursor is dropped.
            _ = stmt.stmt.reset()
        self._stmt = stmt^
        self._has_row = has_row
        self._error = None

    def has_row(self) -> Bool:
        """Returns whether the cursor is positioned on a row.

        Returns:
            True while there is a current row, False once every row has been read.
        """
        return self._has_row

    def row(mut self) raises QueryReturnedNoRowsError -> Row[Self.conn, origin_of(self._stmt)]:
        """Returns the current row, borrowed from this cursor.

        The row and any view taken from it are only valid until the cursor is
        consumed by `next()` or `into_statement()`.

        Returns:
            The current row.

        Raises:
            QueryReturnedNoRowsError: If the cursor is past the last row.
        """
        if not self._has_row:
            raise QueryReturnedNoRowsError()
        return Row(Pointer(to=self._stmt))

    def get[S: Movable, I: AnyType](mut self, idx: I) raises SlightError -> S:
        """Copies a value of type `S` out of a column of the current row.

        Parameters:
            S: The type to convert the column value to. Must implement `FromSQL`.
            I: The type used to specify the column: an index or a column name.

        Args:
            idx: The column index (0-based) or name.

        Returns:
            An owned value, which stays valid after the cursor moves on.

        Raises:
            QueryReturnedNoRowsError: If the cursor is past the last row.
            InvalidColumnIndexError: If the column index is out of bounds.
            ColumnConversionError: If the column value cannot be converted to type `S`.
        """
        return self.row().get[S](idx)

    def column_count(self) -> UInt:
        """Returns the number of columns in the result set.

        Returns:
            The number of columns.
        """
        return self._stmt.column_count()

    def column_name(self, idx: UInt) raises InvalidColumnIndexError -> String:
        """Returns the name of a column.

        Args:
            idx: The column index (0-based).

        Returns:
            A copy of the column's name.

        Raises:
            InvalidColumnIndexError: If the column index is out of bounds.
        """
        return self._stmt.column_name(idx)

    def next(var self) raises SlightError -> Self:
        """Steps to the next row, consuming this cursor.

        Rows and views borrowed from this cursor cannot be used afterwards. Once
        every row has been read, `has_row()` returns False and further calls
        return the cursor unchanged instead of running the query again.

        Returns:
            The cursor, positioned on the next row or past the last one.

        Raises:
            SqliteError: If stepping the statement fails. The statement is finalized.
        """
        self._advance()
        return self^

    def _advance(mut self) raises SlightError:
        """Steps the statement to the next row, unless the cursor is already past the last one.

        Raises:
            SqliteError: If stepping fails. The cursor is then past the end and the statement is reset.
        """
        if not self._has_row:
            return
        try:
            self._has_row = self._stmt.step()
        except e:
            self._has_row = False
            _ = self._stmt.stmt.reset()
            raise e^
        if not self._has_row:
            # Release the statement's read lock now rather than when the cursor is dropped.
            _ = self._stmt.stmt.reset()

    def rows(mut self) -> CursorRows[Self.conn, origin_of(self)]:
        """Returns an iterator over the rows, starting with the current one.

        This is the `for`-loop form of `next()`. The rows borrow this cursor, so
        the compiler still rejects using one after `into_statement()`. Inside the
        loop, though, a row kept from an earlier iteration is only caught at
        runtime, by the `Row` step-count check (`-D ASSERT=all`), the same as for
        `Statement.query()`.

        A `for` loop can't raise the error that ends it. If stepping fails, the
        loop stops and `raise_if_error()` raises the error afterwards. Unlike
        `next()`, the statement is not finalized, so `into_statement()` still
        works.

        ```mojo
        from slight import Connection

        var db = Connection.open_in_memory()
        var cursor = db.cursor("SELECT 1 UNION ALL SELECT 2")
        for row in cursor.rows():
            print(row.get[Int](0))
        cursor.raise_if_error()
        ```

        Returns:
            An iterator that steps this cursor.
        """
        self._error = None
        return CursorRows(Pointer(to=self))

    def raise_if_error(self) raises SlightError:
        """Re-raises the error that ended the last `for` loop over `rows()`, if there was one.

        Raises:
            SlightError: The error that stopped iteration.
        """
        if self._error:
            raise self._error.value().copy()

    def into_statement(deinit self) -> Statement[Self.conn]:
        """Ends the query and returns the statement, reset and ready to run again.

        Returns:
            The statement this cursor was running.
        """
        _ = self._stmt.stmt.reset()
        return self._stmt^


struct CursorRows[conn: MutOrigin, origin: MutOrigin](Iterator, Movable):
    """A `for`-loop iterator over the rows of a borrowed `Cursor`. See `Cursor.rows()`.

    Parameters:
        conn: The origin of the connection that prepared the statement.
        origin: The origin of the borrowed cursor.
    """

    comptime Element = Row[Self.conn, Self.origin]
    """The type of elements produced by this iterator."""

    var cursor: Pointer[Cursor[Self.conn], Self.origin]
    """The borrowed cursor."""
    var _started: Bool
    """Whether the current row has been returned yet. The first call returns it without stepping."""

    def __init__(out self, cursor: Pointer[Cursor[Self.conn], Self.origin]):
        """Initializes the iterator.

        Args:
            cursor: The cursor to step.
        """
        self.cursor = cursor
        self._started = False

    def __iter__(var self) -> Self:
        """Returns this iterator, so it can be used directly in a `for` loop.

        Returns:
            This iterator.
        """
        return self^

    def __next__(mut self) raises StopIteration -> Self.Element:
        """Returns the cursor's current row, stepping to it first after the first call.

        If stepping fails, the error is stored on the cursor (see
        `Cursor.raise_if_error()`) and iteration stops.

        Returns:
            The next row.

        Raises:
            StopIteration: When there are no more rows, or an error occurred.
        """
        if self._started:
            try:
                self.cursor[]._advance()
            except e:
                self.cursor[]._error = e^
                raise StopIteration()
        self._started = True
        if not self.cursor[]._has_row:
            raise StopIteration()
        return Row(rebind[Pointer[Statement[Self.conn], Self.origin]](Pointer(to=self.cursor[]._stmt)))
