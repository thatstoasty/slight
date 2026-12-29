"""SQLite transactions and savepoints."""
from slight.connection import Connection
from slight.error import SlightError, SqliteError
from slight.pragma import Sql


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


enum TransactionState(ImplicitlyCopyable, Writable):
    """Transaction state of a database."""

    case none
    """No transaction is active. Equivalent to `SQLITE_TXN_NONE`."""
    case read
    """A read transaction is active. Equivalent to `SQLITE_TXN_READ`."""
    case write
    """A write transaction is active. Equivalent to `SQLITE_TXN_WRITE`."""


struct Transaction[conn_origin: MutOrigin](Movable):
    """A transaction on a database connection.

    In a `with` block, the transaction is committed when the block ends normally, including by
    `return` or `break`. If the block raises, its changes are rolled back and the error carries on. If
    the commit itself fails, the changes are rolled back and the commit's error is raised.

    Run statements on the connection as usual: SQLite makes everything it runs part of the open transaction.

    Without `with`, the transaction is rolled back when dropped unless you call `commit()`. Mojo drops it after its last
    use, so if you never call `commit()` or `rollback()` it can end before the statements that follow it.

    Parameters:
        conn_origin: The origin of the database connection.

    #### Example:

    ```mojo
    from slight import Connection

    def add_users(mut conn: Connection) raises:
        with conn.transaction():
            _ = conn.execute("INSERT INTO users (name) VALUES (?)", ["Alice"])
            _ = conn.execute("INSERT INTO users (name) VALUES (?)", ["Bob"])
    ```
    """

    var conn: Pointer[Connection, Self.conn_origin]
    """A pointer to the database connection."""
    var finished: Bool
    """Whether the transaction has been committed or rolled back."""

    def __init__(
        out self,
        conn: Pointer[Connection, Self.conn_origin],
        behavior: TransactionBehavior = TransactionBehavior.deferred,
    ) raises SlightError:
        """Begin a new transaction.

        Args:
            conn: The database connection.
            behavior: The transaction behavior (deferred, immediate, or exclusive).

        Raises:
            SlightError: If the underlying SQLite call fails.
        """
        self.conn = conn
        self.finished = False
        try:
            conn[].execute_batch(behavior.to_sql())
        except e:
            # BEGIN failed, so there is nothing to clean up. An already open transaction is the caller's.
            self.finished = True
            raise e^

    def __deinit__(deinit self):
        """Rolls the transaction back if it is still open. Errors are ignored: a destructor can't raise."""
        self._abandon()

    def __enter__(mut self) -> OpenTransaction[Self.conn_origin, origin_of(self)]:
        """Starts a `with` block.

        Returns:
            A handle to this transaction, for use inside the block.
        """
        return OpenTransaction(Pointer(to=self))

    def __exit__(mut self) raises SqliteError:
        """Commits when a `with` block ends normally, unless that was already done in the block.

        Raises:
            SqliteError: If the commit fails. The changes are rolled back first.
        """
        if self.finished:
            return
        try:
            self.commit()
        except e:
            self._abandon()
            raise e^

    def __exit__[E: AnyType](mut self, error: E) -> Bool:
        """Rolls back when a `with` block raises.

        Parameters:
            E: The type of the error.

        Args:
            error: The error the block raised.

        Returns:
            False, so that the error carries on to the caller.
        """
        self._abandon()
        return False

    def savepoint(self, name: Optional[String] = None) raises SlightError -> Savepoint[Self.conn_origin]:
        """Create a new savepoint within this transaction.

        Args:
            name: The name of the savepoint. If None, a default name is used.

        Returns:
            A new `Savepoint` instance.

        Raises:
            SlightError: If the underlying SQLite call fails.
        """
        return _nested_savepoint(self.conn, name)

    def commit(mut self) raises SqliteError:
        """Commits the transaction. If this fails, the transaction is still open.

        Raises:
            SqliteError: If the commit fails.
        """
        self.conn[].execute_batch("COMMIT")
        self.finished = True

    def rollback(mut self) raises SqliteError:
        """Rolls the transaction back.

        Raises:
            SqliteError: If the rollback fails.
        """
        self.conn[].execute_batch("ROLLBACK")
        self.finished = True

    def _abandon(mut self):
        """Rolls back and closes the transaction if it is still open, ignoring errors."""
        # Some errors, such as a full disk, make SQLite roll back the whole transaction by itself.
        if self.finished or self.conn[].is_autocommit():
            return
        self.finished = True
        try:
            self.conn[].execute_batch("ROLLBACK")
        except:
            pass


struct OpenTransaction[conn_origin: MutOrigin, transaction_origin: MutOrigin](Movable):
    """The `tx` in `with conn.transaction() as tx`: a handle to a `Transaction` that the `with` block owns.

    Parameters:
        conn_origin: The origin of the database connection.
        transaction_origin: The origin of the `Transaction`, which keeps the handle from outliving the block.
    """

    var conn: Pointer[Connection, Self.conn_origin]
    """A pointer to the database connection."""
    var _transaction: Pointer[Transaction[Self.conn_origin], Self.transaction_origin]
    """The transaction this handle controls."""

    def __init__(out self, transaction: Pointer[Transaction[Self.conn_origin], Self.transaction_origin]):
        """Creates a handle.

        Args:
            transaction: The transaction to control.
        """
        self.conn = transaction[].conn
        self._transaction = transaction

    def savepoint(self, name: Optional[String] = None) raises SlightError -> Savepoint[Self.conn_origin]:
        """Create a new savepoint within this transaction.

        Args:
            name: The name of the savepoint. If None, a default name is used.

        Returns:
            A new `Savepoint` instance.

        Raises:
            SlightError: If the underlying SQLite call fails.
        """
        return _nested_savepoint(self.conn, name)

    def commit(self) raises SqliteError:
        """Commits the transaction now, instead of when the block ends.

        Raises:
            SqliteError: If the commit fails. The transaction is still open.
        """
        self._transaction[].commit()

    def rollback(self) raises SqliteError:
        """Rolls the transaction back, so that the end of the block commits nothing.

        Statements that run after this in the block are outside any transaction and take effect at once.

        Raises:
            SqliteError: If the rollback fails.
        """
        self._transaction[].rollback()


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


def _nested_savepoint[
    conn_origin: MutOrigin, //
](conn: Pointer[Connection, conn_origin], name: Optional[String]) raises SlightError -> Savepoint[conn_origin]:
    """Creates a savepoint, with the default name if `name` is None.

    Parameters:
        conn_origin: The origin of the database connection.

    Args:
        conn: The database connection.
        name: The savepoint name, if any.

    Returns:
        The savepoint.

    Raises:
        SlightError: If the underlying SQLite call fails.
    """
    guard case .some(savepoint_name) = name else:
        return Savepoint(conn)
    return Savepoint(conn, savepoint_name)


struct Savepoint[conn_origin: MutOrigin](Movable):
    """A savepoint on a database connection.

    In a `with` block, the savepoint is released, which keeps its changes, when the block ends normally, including by
    `return` or `break`. If the block raises, its changes are rolled back and the error carries on. If
    the commit itself fails, the changes are rolled back and the commit's error is raised.

    Run statements on the connection as usual: SQLite makes everything it runs part of the open savepoint.

    Without `with`, the savepoint is rolled back when dropped unless you call `commit()`. Mojo drops it after its last
    use, so if you never call `commit()` or `rollback()` it can end before the statements that follow it.

    Parameters:
        conn_origin: The origin of the database connection.

    #### Example:

    ```mojo
    from slight import Connection

    def add_users(mut conn: Connection) raises:
        with conn.savepoint():
            _ = conn.execute("INSERT INTO users (name) VALUES (?)", ["Alice"])
            _ = conn.execute("INSERT INTO users (name) VALUES (?)", ["Bob"])
    ```
    """

    var conn: Pointer[Connection, Self.conn_origin]
    """A pointer to the database connection."""
    var name: String
    """The name of the savepoint."""
    var committed: Bool
    """Whether the savepoint has been committed (released)."""

    def __init__(
        out self,
        conn: Pointer[Connection, Self.conn_origin],
        name: String = "_slight_sp",
    ) raises SlightError:
        """Begin a new savepoint.

        Args:
            conn: The database connection.
            name: The name of the savepoint. Defaults to "_slight_sp".

        Raises:
            SlightError: If the underlying SQLite call fails.
        """
        self.conn = conn
        self.name = name
        self.committed = False
        try:
            conn[].execute_batch(t"SAVEPOINT {_quote_savepoint_name(name)}")
        except e:
            # SAVEPOINT failed, so there is nothing to clean up. An open savepoint with this name is the caller's.
            self.committed = True
            raise e^

    def __deinit__(deinit self):
        """Rolls the savepoint back if it is still open. Errors are ignored: a destructor can't raise."""
        self._abandon()

    def __enter__(mut self) -> OpenSavepoint[Self.conn_origin, origin_of(self)]:
        """Starts a `with` block.

        Returns:
            A handle to this savepoint, for use inside the block.
        """
        return OpenSavepoint(Pointer(to=self))

    def __exit__(mut self) raises SqliteError:
        """Commits when a `with` block ends normally, unless that was already done in the block.

        Raises:
            SqliteError: If the commit fails. The changes are rolled back first.
        """
        if self.committed:
            return
        try:
            self.commit()
        except e:
            self._abandon()
            raise e^

    def __exit__[E: AnyType](mut self, error: E) -> Bool:
        """Rolls back when a `with` block raises.

        Parameters:
            E: The type of the error.

        Args:
            error: The error the block raised.

        Returns:
            False, so that the error carries on to the caller.
        """
        self._abandon()
        return False

    def savepoint(self, name: Optional[String] = None) raises SlightError -> Savepoint[Self.conn_origin]:
        """Create a new savepoint within this savepoint.

        Args:
            name: The name of the savepoint. If None, a default name is used.

        Returns:
            A new `Savepoint` instance.

        Raises:
            SlightError: If the underlying SQLite call fails.
        """
        return _nested_savepoint(self.conn, name)

    def commit(mut self) raises SqliteError:
        """Commits the savepoint. If this fails, the savepoint is still open.

        Raises:
            SqliteError: If the commit fails.
        """
        self.conn[].execute_batch(t"RELEASE {_quote_savepoint_name(self.name)}")
        self.committed = True

    def rollback(mut self) raises SqliteError:
        """Rolls the savepoint back.

        Unlike a transaction, a savepoint stays open after it is rolled back: you can keep writing
        in it, roll it back again or commit it.

        Raises:
            SqliteError: If the rollback fails.
        """
        self.conn[].execute_batch(t"ROLLBACK TO {_quote_savepoint_name(self.name)}")

    def _abandon(mut self):
        """Rolls back and closes the savepoint if it is still open, ignoring errors."""
        # Some errors, such as a full disk, make SQLite roll back the whole transaction by itself.
        if self.committed or self.conn[].is_autocommit():
            return
        self.committed = True
        try:
            self.conn[].execute_batch(t"ROLLBACK TO {_quote_savepoint_name(self.name)}")
            self.conn[].execute_batch(t"RELEASE {_quote_savepoint_name(self.name)}")
        except:
            pass


struct OpenSavepoint[conn_origin: MutOrigin, savepoint_origin: MutOrigin](Movable):
    """The `sp` in `with conn.savepoint() as sp`: a handle to a `Savepoint` that the `with` block owns.

    Parameters:
        conn_origin: The origin of the database connection.
        savepoint_origin: The origin of the `Savepoint`, which keeps the handle from outliving the block.
    """

    var conn: Pointer[Connection, Self.conn_origin]
    """A pointer to the database connection."""
    var _savepoint: Pointer[Savepoint[Self.conn_origin], Self.savepoint_origin]
    """The savepoint this handle controls."""

    def __init__(out self, savepoint: Pointer[Savepoint[Self.conn_origin], Self.savepoint_origin]):
        """Creates a handle.

        Args:
            savepoint: The savepoint to control.
        """
        self.conn = savepoint[].conn
        self._savepoint = savepoint

    def savepoint(self, name: Optional[String] = None) raises SlightError -> Savepoint[Self.conn_origin]:
        """Create a new savepoint within this savepoint.

        Args:
            name: The name of the savepoint. If None, a default name is used.

        Returns:
            A new `Savepoint` instance.

        Raises:
            SlightError: If the underlying SQLite call fails.
        """
        return _nested_savepoint(self.conn, name)

    def commit(self) raises SqliteError:
        """Commits the savepoint now, instead of when the block ends.

        Raises:
            SqliteError: If the commit fails. The savepoint is still open.
        """
        self._savepoint[].commit()

    def rollback(self) raises SqliteError:
        """Rolls back everything done in the savepoint so far.

        The savepoint stays open. Changes made after this are kept if the block ends normally.

        Raises:
            SqliteError: If the rollback fails.
        """
        self._savepoint[].rollback()
