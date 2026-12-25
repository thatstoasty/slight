"""SQLite transactions and savepoints."""
from slight.connection import Connection
from slight.error import SlightError, SqliteError
from slight.pragma import Sql
from slight.row import RowTransformFn


enum TransactionBehavior(Equatable, ImplicitlyCopyable):
    """Options for transaction behavior.

    See [BEGIN TRANSACTION](http://www.sqlite.org/lang_transaction.html) for details.
    """

    case deferred
    """DEFERRED means that the transaction does not actually start until the
    database is first accessed."""
    case immediate
    """IMMEDIATE cause the database connection to start a new write
    immediately, without waiting for a writes statement."""
    case exclusive
    """EXCLUSIVE prevents other database connections from reading the database
    while the transaction is underway."""

    def to_sql(self) -> StaticString:
        """Convert the transaction behavior to its SQL representation.

        Returns:
            The SQL string corresponding to the transaction behavior.
        """
        match self:
            case .deferred:
                return "BEGIN DEFERRED"
            case .immediate:
                return "BEGIN IMMEDIATE"
            case .exclusive:
                return "BEGIN EXCLUSIVE"


@fieldwise_init
struct DeleteBehavior(Equatable, ImplicitlyCopyable, TrivialRegisterPassable):
    """Options for how a Transaction or Savepoint should behave when it is deleted."""

    var value: Int
    """Internal enum value."""
    comptime ROLLBACK = Self(0)
    """Roll back the changes. This is the default."""
    comptime COMMIT = Self(1)
    """Commit the changes."""
    comptime IGNORE = Self(2)
    """Do not commit or roll back changes - this will leave the transaction or
    savepoint open, so should be used with care."""
    comptime PANIC = Self(3)
    """Panic. Used to enforce intentional behavior during development."""

    def __eq__(self, other: Self) -> Bool:
        """Check if two DeleteBehavior values are equal.

        Args:
            other: The other value to compare against.

        Returns:
            True if the values are equal, False otherwise.
        """
        return self.value == other.value


enum TransactionState(ImplicitlyCopyable, Writable):
    """Transaction state of a database."""

    case none
    """No transaction is active. Equivalent to `SQLITE_TXN_NONE`."""
    case read
    """A read transaction is active. Equivalent to `SQLITE_TXN_READ`."""
    case write
    """A write transaction is active. Equivalent to `SQLITE_TXN_WRITE`."""


@fieldwise_init
struct TransactionClosedUnexpectedlyError(Copyable, Writable):
    """Error when a `Transaction` with the `PANIC` drop behavior is finished without being committed or rolled back."""

    pass


struct Transaction[conn_origin: MutOrigin](Movable):
    """Represents a transaction on a database connection.

    Parameters:
        conn_origin: The immutable origin of the database connection pointer.

    #### Note:

    Transactions will roll back by default. Use `commit` method to explicitly
    commit the transaction, or use `rollback` to roll back when the transaction is deleted.

    #### Example:

    ```mojo
    from slight import Connection
    def perform_queries(mut conn: Connection) raises:
        var tx = conn.transaction()

        _ = tx.execute("INSERT INTO users (name) VALUES (?)", ["Alice"])
        _ = tx.execute("INSERT INTO users (name) VALUES (?)", ["Bob"])

        tx.commit()
    ```
    """

    var conn: Pointer[Connection, Self.conn_origin]
    """A pointer to the database connection."""
    var delete_behavior: DeleteBehavior
    """The behavior when the transaction is deleted."""
    var finished: Bool
    """Whether the transaction has been finished (committed or rolled back)."""

    def __init__(
        out self,
        conn: Pointer[Connection, Self.conn_origin],
        behavior: TransactionBehavior = TransactionBehavior.deferred,
        delete_behavior: DeleteBehavior = DeleteBehavior.ROLLBACK,
    ) raises SlightError:
        """Begin a new transaction.

        Args:
            conn: The database connection.
            behavior: The transaction behavior (deferred, immediate, or exclusive).
            delete_behavior: The cleanup behavior, defaults to ROLLBACK.

        Raises:
            Error: If the underlying SQLite call fails.
        """
        self.conn = conn
        self.delete_behavior = delete_behavior
        self.finished = False
        try:
            conn[].execute_batch(behavior.to_sql())
        except e:
            # BEGIN failed, so there is nothing to clean up. An already open transaction is the caller's.
            self.finished = True
            raise e^

    def __deinit__(deinit self):
        """Destructor for the Transaction.

        If the transaction has not been finished (committed or rolled back),
        it will be finished according to the current `delete_behavior`.
        """
        try:
            self^.finish()
        except:
            # There's not much we can do in a destructor if finish fails.
            # If a user wants to handle errors, they should use finish() directly.
            pass

    def __enter__(var self) -> Self:
        """Enter the transaction context manager.

        Returns:
            The transaction.
        """
        return self^

    def savepoint(self, name: Optional[String] = None) raises SlightError -> Savepoint[Self.conn_origin]:
        """Create a new savepoint within this transaction.

        Args:
            name: The name of the savepoint. If None, a default name is used.

        Returns:
            A new `Savepoint` instance.

        Raises:
            Error: If the underlying SQLite call fails.
        """
        guard case .some(nm) = name else:
            return Savepoint(self.conn)
        return Savepoint(self.conn, nm)

    def execute[P: AnyType](self, var sql: String, params: P = ()) raises SlightError -> Int64:
        """Executes a SQL statement with the given parameters on the underlying connection.

        Thin forwarding method to `Connection.execute`.

        Parameters:
            P: The type of the parameters to bind. Must conform to the `Params` trait (e.g., a tuple or a list of parameters).

        Args:
            sql: The SQL statement to execute.
            params: The parameters to bind to the SQL statement. Must conform to the `Params` trait (e.g., a tuple or a list of parameters).

        Returns:
            The number of rows affected by the statement.

        Raises:
            Error: If parameter binding fails or the underlying SQLite call fails.
        """
        return self.conn[].execute(sql^, params)

    def execute_batch(self, sql: Some[Writable]) raises SqliteError:
        """Executes a batch of SQL statements on the underlying connection.

        Thin forwarding method to `Connection.execute_batch`.

        Args:
            sql: The batch of SQL statements to execute.

        Raises:
            Error: If the underlying SQLite call fails while preparing the statement.
        """
        self.conn[].execute_batch(sql)

    # NOTE: `prepare` is intentionally NOT forwarded here. `Connection.prepare`
    # computes its return origin from an implicit `self` borrow, which the
    # compiler treats as a distinct derived origin (`origin_of(conn_origin)`)
    # from `Self.conn_origin` itself. Every attempted signature for a thin
    # forwarding wrapper hit:
    #   "cannot implicitly convert 'Statement[origin_of(conn_origin)]' value
    #    to 'Statement[conn_origin]'"
    # Use `tx.prepare(...)` / `sp.prepare(...)` directly instead.

    def one_row[
        T: Movable & Deinitable,
        F: RowTransformFn[T],
        P: AnyType,
        //,
    ](self, var sql: String, var transform: F, params: P = ()) raises -> T:
        """Executes a SQL query and returns a single row, using the underlying connection.

        Thin forwarding method to `Connection.one_row`.

        Parameters:
            T: The type to transform the row into.
            F: The type of the transform function.
            P: The type of the parameters to bind. Must conform to the `Params` trait (e.g., a tuple or a list of parameters).

        Args:
            sql: The SQL query to execute.
            transform: A function (or capturing closure) that takes a `Row` and returns the desired type.
            params: The parameters to bind to the SQL query. Must conform to the `Params` trait (e.g., a tuple or a list of parameters).

        Returns:
            The single row returned by the query.

        Raises:
            SlightError: If the query fails, or returns no rows or more than one
                (`QueryReturnedNoRowsError`, `QueryReturnedMoreThanOneRowError`).
        """
        return self.conn[].one_row(sql^, transform^, params)

    def maybe_one_row[
        T: Movable,
        F: RowTransformFn[T],
        P: AnyType,
        //,
    ](self, var sql: String, var transform: F, params: P = ()) raises SlightError -> Optional[T]:
        """Executes a SQL query and returns a single row, or None if no rows are returned.

        Thin forwarding method to `Connection.maybe_one_row`.

        Parameters:
            T: The type to transform the row into.
            F: The type of the transform function.
            P: The type of the parameters to bind. Must conform to the `Params` trait (e.g., a tuple or a list of parameters).

        Args:
            sql: The SQL query to execute.
            transform: A function (or capturing closure) that takes a `Row` and returns the desired type.
            params: The parameters to bind to the SQL query. Must conform to the `Params` trait (e.g., a tuple or a list of parameters).

        Returns:
            The single row returned by the query, or None if the query returned no rows.

        Raises:
            Error: If the query fails.
        """
        return self.conn[].maybe_one_row(sql^, transform^, params)

    def one_column[T: Movable, P: AnyType](self, var sql: String, params: P = ()) raises SlightError -> T:
        """Fetches a single column from the first row of the result set, using the underlying connection.

        Thin forwarding method to `Connection.one_column`.

        Parameters:
            T: The type to retrieve the value as. Must conform to `FromSQL`.
            P: The type of the parameters to bind. Must conform to the `Params` trait (e.g., a tuple or a list of parameters).

        Args:
            sql: The SQL query to execute.
            params: The parameters to bind to the SQL query. Must conform to the `Params` trait (e.g., a tuple or a list of parameters).

        Returns:
            The value of the first column in the first row of the result set.

        Raises:
            Error: If the query fails or no rows are returned.
        """
        return self.conn[].one_column[T](sql^, params)

    def last_insert_row_id(self) -> Int64:
        """Returns the row ID of the last inserted row, using the underlying connection.

        Thin forwarding method to `Connection.last_insert_row_id`.

        Returns:
            The row ID of the last inserted row.
        """
        return self.conn[].last_insert_row_id()

    def changes(self) -> Int64:
        """Returns the number of rows changed, inserted, or deleted by the most
        recent SQL statement on the underlying connection.

        Thin forwarding method to `Connection.changes`.

        Returns:
            The number of rows changed by the last operation.
        """
        return self.conn[].changes()

    def commit(mut self) raises SqliteError:
        """A convenience method which consumes and commits a transaction.

        Raises:
            SqliteError: If the commit fails.
        """
        self.conn[].execute_batch("COMMIT")
        self.finished = True

    def rollback(mut self) raises SqliteError:
        """A convenience method which consumes and rolls back a transaction.

        Raises:
            SqliteError: If the rollback fails.
        """
        self.conn[].execute_batch("ROLLBACK")
        self.finished = True

    def finish(deinit self) raises SlightError:
        """Consumes the transaction, committing or rolling back according to the
        current setting (see `delete_behavior`).

        Functionally equivalent to the destructor implementation, but allows
        callers to see any errors that occur.

        Raises:
            SqliteError: If the finish operation fails.
            TransactionClosedUnexpectedlyError: If the delete behavior is set to PANIC, the Transaction is deinitialized, and it's not already finished.
        """
        if self.finished:
            return

        if self.conn[].is_autocommit():
            return

        if self.delete_behavior == DeleteBehavior.COMMIT:
            try:
                self.commit()
            except:
                # If commit fails, try to rollback
                self.rollback()
        elif self.delete_behavior == DeleteBehavior.ROLLBACK:
            self.rollback()
        elif self.delete_behavior == DeleteBehavior.IGNORE:
            return
        elif self.delete_behavior == DeleteBehavior.PANIC:
            raise TransactionClosedUnexpectedlyError()


@fieldwise_init
struct SavepointClosedUnexpectedlyError(Copyable, Writable):
    """Error when a `Savepoint` with the `PANIC` drop behavior is finished without being committed or rolled back."""

    pass


def _quote_savepoint_name(name: StringSpan) -> String:
    """Quotes a savepoint name so it is always parsed as a single identifier.

    Unlike `Sql.push_identifier`, this quotes unconditionally: a bare keyword such as
    `order` looks like an identifier but is a syntax error as a savepoint name.

    Args:
        name: The savepoint name.

    Returns:
        The name in double quotes, with any double quotes in it doubled.
    """
    var sql = Sql()
    sql.wrap_and_escape(name, '"')
    return String(sql)


struct Savepoint[conn_origin: MutOrigin](Movable):
    """Represents a savepoint on a database connection.

    Parameters:
        conn_origin: The immutable origin of the database connection pointer.

    #### Note:

    Savepoints will roll back by default. Use `commit` method to explicitly
    commit the savepoint, or use `rollback` to roll back when the savepoint is deleted.

    #### Example:

    ```mojo
    from slight import Connection

    def perform_queries(mut conn: Connection) raises:
        var sp = conn.savepoint()

        _ = sp.execute("INSERT INTO users (name) VALUES (?)", ["Alice"])
        _ = sp.execute("INSERT INTO users (name) VALUES (?)", ["Bob"])

        sp.commit()
    ```
    """

    var conn: Pointer[Connection, Self.conn_origin]
    """A pointer to the database connection."""
    var name: String
    """The name of the savepoint."""
    var delete_behavior: DeleteBehavior
    """The behavior when the savepoint is deleted."""
    var committed: Bool
    """Whether the savepoint has been committed."""

    def __init__(
        out self,
        conn: Pointer[Connection, Self.conn_origin],
        name: String = "_slight_sp",
        delete_behavior: DeleteBehavior = DeleteBehavior.ROLLBACK,
    ) raises SlightError:
        """Begin a new savepoint.

        Args:
            conn: The database connection.
            name: The name of the savepoint. Defaults to "_slight_sp".
            delete_behavior: The cleanup behavior, defaults to ROLLBACK.

        Raises:
            SlightError: If the underlying SQLite call fails.
        """
        self.conn = conn
        self.name = name
        self.delete_behavior = delete_behavior
        self.committed = False
        try:
            conn[].execute_batch(t"SAVEPOINT {_quote_savepoint_name(name)}")
        except e:
            # SAVEPOINT failed, so there is nothing to clean up. An open savepoint with this name is the caller's.
            self.committed = True
            raise e^

    def __deinit__(deinit self):
        """Destructor for the Savepoint.

        If the savepoint has not been committed, it will be rolled back.
        """
        try:
            self^.finish()
        except:
            # There's not much we can do in a destructor if finish fails.
            # If a user wants to handle errors, they should use finish() directly.
            pass

    def __enter__(var self) -> Self:
        """Enter the savepoint context manager.

        Returns:
            The savepoint.
        """
        return self^

    def savepoint(self, name: Optional[String] = None) raises SlightError -> Self:
        """Create a new nested savepoint within this savepoint.

        Args:
            name: The name of the nested savepoint. If None, a default name is used.

        Returns:
            A new `Savepoint` instance.

        Raises:
            Error: If the underlying SQLite call fails.
        """
        if name:
            return Self(self.conn, name.value())
        else:
            return Self(self.conn)

    def execute[P: AnyType](self, var sql: String, params: P = ()) raises SlightError -> Int64:
        """Executes a SQL statement with the given parameters on the underlying connection.

        Thin forwarding method to `Connection.execute`.

        Parameters:
            P: The type of the parameters to bind. Must conform to the `Params` trait (e.g., a tuple or a list of parameters).

        Args:
            sql: The SQL statement to execute.
            params: The parameters to bind to the SQL statement. Must conform to the `Params` trait (e.g., a tuple or a list of parameters).

        Returns:
            The number of rows affected by the statement.

        Raises:
            SlightError: If parameter binding fails or the underlying SQLite call fails.
        """
        return self.conn[].execute(sql^, params)

    def execute_batch(self, sql: Some[Writable]) raises SqliteError:
        """Executes a batch of SQL statements on the underlying connection.

        Thin forwarding method to `Connection.execute_batch`.

        Args:
            sql: The batch of SQL statements to execute.

        Raises:
            SqliteError: If the underlying SQLite call fails while preparing the statement.
        """
        self.conn[].execute_batch(sql)

    # NOTE: `prepare` is intentionally NOT forwarded here. `Connection.prepare`
    # computes its return origin from an implicit `self` borrow, which the
    # compiler treats as a distinct derived origin (`origin_of(conn_origin)`)
    # from `Self.conn_origin` itself. Every attempted signature for a thin
    # forwarding wrapper hit:
    #   "cannot implicitly convert 'Statement[origin_of(conn_origin)]' value
    #    to 'Statement[conn_origin]'"
    # Use `tx.prepare(...)` / `sp.prepare(...)` directly instead.

    def one_row[
        T: Movable & Deinitable,
        F: RowTransformFn[T],
        P: AnyType,
        //,
    ](self, var sql: String, var transform: F, params: P = ()) raises -> T:
        """Executes a SQL query and returns a single row, using the underlying connection.

        Thin forwarding method to `Connection.one_row`.

        Parameters:
            T: The type to transform the row into.
            F: The type of the transform function.
            P: The type of the parameters to bind. Must conform to the `Params` trait (e.g., a tuple or a list of parameters).

        Args:
            sql: The SQL query to execute.
            transform: A function (or capturing closure) that takes a `Row` and returns the desired type.
            params: The parameters to bind to the SQL query. Must conform to the `Params` trait (e.g., a tuple or a list of parameters).

        Returns:
            The single row returned by the query.

        Raises:
            SlightError: If the query fails, or returns no rows or more than one
                (`QueryReturnedNoRowsError`, `QueryReturnedMoreThanOneRowError`).
        """
        return self.conn[].one_row(sql^, transform^, params)

    def maybe_one_row[
        T: Movable,
        F: RowTransformFn[T],
        P: AnyType,
        //,
    ](self, var sql: String, var transform: F, params: P = ()) raises -> Optional[T]:
        """Executes a SQL query and returns a single row, or None if no rows are returned.

        Thin forwarding method to `Connection.maybe_one_row`.

        Parameters:
            T: The type to transform the row into.
            F: The type of the transform function.
            P: The type of the parameters to bind. Must conform to the `Params` trait (e.g., a tuple or a list of parameters).

        Args:
            sql: The SQL query to execute.
            transform: A function (or capturing closure) that takes a `Row` and returns the desired type.
            params: The parameters to bind to the SQL query. Must conform to the `Params` trait (e.g., a tuple or a list of parameters).

        Returns:
            The single row returned by the query, or None if the query returned no rows.

        Raises:
            Error: If the query fails.
        """
        return self.conn[].maybe_one_row(sql^, transform^, params)

    def one_column[T: Movable, P: AnyType](self, var sql: String, params: P = ()) raises SlightError -> T:
        """Fetches a single column from the first row of the result set, using the underlying connection.

        Thin forwarding method to `Connection.one_column`.

        Parameters:
            T: The type to retrieve the value as. Must conform to `FromSQL`.
            P: The type of the parameters to bind. Must conform to the `Params` trait (e.g., a tuple or a list of parameters).

        Args:
            sql: The SQL query to execute.
            params: The parameters to bind to the SQL query. Must conform to the `Params` trait (e.g., a tuple or a list of parameters).

        Returns:
            The value of the first column in the first row of the result set.

        Raises:
            Error: If the query fails or no rows are returned.
        """
        return self.conn[].one_column[T](sql^, params)

    def last_insert_row_id(self) -> Int64:
        """Returns the row ID of the last inserted row, using the underlying connection.

        Thin forwarding method to `Connection.last_insert_row_id`.

        Returns:
            The row ID of the last inserted row.
        """
        return self.conn[].last_insert_row_id()

    def changes(self) -> Int64:
        """Returns the number of rows changed, inserted, or deleted by the most
        recent SQL statement on the underlying connection.

        Thin forwarding method to `Connection.changes`.

        Returns:
            The number of rows changed by the last operation.
        """
        return self.conn[].changes()

    def commit(mut self) raises SqliteError:
        """A convenience method which consumes and commits a savepoint.

        Raises:
            SqliteError: If the commit fails.
        """
        self.conn[].execute_batch(t"RELEASE {_quote_savepoint_name(self.name)}")
        self.committed = True

    def rollback(mut self) raises SqliteError:
        """Roll back a savepoint.

        ## Note

        Unlike Transactions, savepoints remain active after they have been
        rolled back, and can be rolled back again or committed.

        Raises:
            SqliteError: If the rollback fails.
        """
        self.conn[].execute_batch(t"ROLLBACK TO {_quote_savepoint_name(self.name)}")

    def finish(deinit self) raises SlightError:
        """Consumes the savepoint, committing or rolling back according to the
        current setting (see `delete_behavior`).

        Functionally equivalent to the destructor implementation, but allows
        callers to see any errors that occur.

        Raises:
            SqliteError: If the finish operation fails.
            SavepointClosedUnexpectedlyError: ...
        """
        if self.committed:
            return

        if self.delete_behavior == DeleteBehavior.COMMIT:
            try:
                self.commit()
            except:
                # If commit fails, try to rollback and then commit
                self.rollback()
                self.commit()
        elif self.delete_behavior == DeleteBehavior.ROLLBACK:
            self.rollback()
            self.commit()  # Release the savepoint after rollback
        elif self.delete_behavior == DeleteBehavior.IGNORE:
            pass
        elif self.delete_behavior == DeleteBehavior.PANIC:
            raise SavepointClosedUnexpectedlyError()
