# Operating a Database

[← README](../README.md)

Handle locks, observe and control what a connection does, and use low-level controls.

- [Busy Handlers](#busy-handlers)
- [Unlock Notification](#unlock-notification)
- [WAL Checkpointing](#wal-checkpointing)
- [Interrupt](#interrupt)
- [Progress Handler](#progress-handler)
- [Commit, Rollback, and Update Hooks](#commit-rollback-and-update-hooks)
- [Pre-update Hook](#pre-update-hook)
- [Authorizer](#authorizer)
- [Tracing](#tracing)
- [Error Log](#error-log)
- [Statement Status Counters](#statement-status-counters)
- [Runtime Limits](#runtime-limits)
- [Cursors (experimental)](#cursors-experimental)
- [Introspection and Low-level Controls](#introspection-and-low-level-controls)

## Busy Handlers

When another connection holds a lock on the database, SQLite returns `SQLITE_BUSY`. You can configure how `slight` waits for the lock to be released using either a timeout or a custom callback.

### Busy Timeout

The simplest approach is a timeout. SQLite sleeps and retries until the timeout, in milliseconds, runs out:

```mojo
from slight import Connection

def main() raises:
    var db = Connection.open("my_database.db")

    # Wait up to 10 seconds for locks to clear
    db.busy_timeout(10000)

    # Pass 0 to disable the busy handler entirely
    db.busy_timeout(0)
```

### Custom Busy Handler

For more control, register a callback that receives the retry count and returns `True` to retry or `False` to stop:

```mojo
from slight import Connection

def my_busy_handler(count: Int32) abi("C") -> Bool:
    # Retry up to 5 times
    return count < 5

def main() raises:
    var db = Connection.open("my_database.db")

    # Register a custom busy handler
    db.register_busy_handler(my_busy_handler)

    # Clear the busy handler (SQLITE_BUSY is returned immediately on lock)
    db.clear_busy_handler()
```

> **Note:** A connection has only one busy handler. Setting a new handler or calling `busy_timeout()` replaces the previous one. New connections have neither, so a locked table fails immediately with `SQLITE_BUSY`.

## Unlock Notification

In SQLite's [shared-cache mode](https://www.sqlite.org/sharedcache.html), several connections in one process share a cache for the same database. If one connection holds a write lock, others that try to read or write fail with `SQLITE_LOCKED`. With unlock notification, a blocked connection can wait until the lock holder finishes its transaction, and then retry.

### Checking for Shared-Cache Lock Contention

Use `Connection.is_locked` to check whether a result code comes from a shared-cache lock and not another kind of lock:

```mojo
from slight import Connection, OpenFlag, SqliteResult

def main() raises:
    var url = "file:my_shared_db?mode=memory&cache=shared"
    var flags = OpenFlag.read_write | OpenFlag.uri | OpenFlag.create
    var db = Connection.open(url, flags)

    # is_locked returns True for SQLITE_LOCKED_SHAREDCACHE (262)
    print(db.is_locked(SqliteResult.locked_sharedcache))  # True

    # Returns False for other result codes
    print(db.is_locked(SqliteResult.ok))    # False
    print(db.is_locked(SqliteResult.busy))  # False
```

### Waiting for an Unlock Notification

Call `wait_for_unlock_notify` on a connection after one of its statements fails with `SQLITE_LOCKED` in shared-cache mode. It blocks until the connection that holds the lock commits or rolls back, and then you can retry:

```mojo
from slight import Connection, OpenFlag, SqliteResult, TransactionBehavior

def main() raises:
    var url = "file:unlock_demo?mode=memory&cache=shared"
    var flags = OpenFlag.read_write | OpenFlag.uri | OpenFlag.create

    var db1 = Connection.open(url, flags)
    db1.execute_batch("CREATE TABLE items (value INTEGER)")
    var db2 = Connection.open(url, flags)

    # db1 holds a write lock until its transaction ends.
    var tx = db1.transaction(TransactionBehavior.immediate)
    db1.execute_batch("INSERT INTO items VALUES (42)")

    try:
        _ = db2.execute("INSERT INTO items VALUES (99)")
    except e:
        if not e.code() or not db2.is_locked(e.code().value()):
            raise e^

        # In a real program, db1 is on another thread and ends its transaction there.
        tx.rollback()

        if db2.wait_for_unlock_notify() != SqliteResult.ok:
            raise Error("Deadlock: roll back this connection's transaction")
        _ = db2.execute("INSERT INTO items VALUES (99)")

    print(db2.one_column[Int]("SELECT value FROM items"))  # 99
```

> **Note:** `wait_for_unlock_notify` blocks the calling thread, so another thread must end the transaction that holds the lock. If the same thread is responsible for ending it, the call never returns. If waiting would cause a deadlock between connections, it returns `SQLITE_LOCKED` immediately. In that case, roll back the current transaction. If the connection isn't blocked, it returns `SQLITE_OK` immediately, which doesn't mean that no other connection holds a lock.

## WAL Checkpointing

In [write-ahead-log (WAL) mode](https://www.sqlite.org/wal.html), SQLite writes changes to a separate WAL file. A *checkpoint* copies them into the main database file. SQLite normally does this automatically, but you can start one with `wal_checkpoint`:

```mojo
from slight import Connection

def main() raises:
    var db = Connection.open("my.db")
    db.execute_batch("PRAGMA journal_mode=WAL")
    db.execute_batch("CREATE TABLE t (value INTEGER)")
    _ = db.execute("INSERT INTO t (value) VALUES (?1)", (1,))

    # Passive checkpoint using SQLite's default mode.
    db.wal_checkpoint()
```

`wal_checkpoint_v2` also takes a `CheckpointMode`. It returns the number of frames in the WAL file and the number it checkpointed:

```mojo
from std import tempfile
from std.pathlib import Path
from slight import CheckpointMode, Connection

def main() raises:
    # WAL mode needs a real file on disk, so use a temporary directory.
    with tempfile.TemporaryDirectory() as tmp:
        var db = Connection.open(Path(tmp) / "app.db")
        db.execute_batch("PRAGMA journal_mode=WAL")
        db.execute_batch("CREATE TABLE t (value INTEGER)")
        _ = db.execute("INSERT INTO t (value) VALUES (?1)", (1,))

        var log_frames, checkpointed_frames = db.wal_checkpoint_v2(CheckpointMode.full)
        print(checkpointed_frames, "/", log_frames, "frames checkpointed")
```

`CheckpointMode` has four cases. `passive`, the default, never blocks. `full`, `restart` and `truncate` each block other connections more and do more to reset the WAL file. See the [SQLite documentation](https://www.sqlite.org/c3ref/wal_checkpoint_v2.html) for details.

> **Note:** WAL mode needs a file on disk. It has no effect on in-memory databases.

## Interrupt

Call `interrupt` to cancel the longest-running query on a connection. The query stops at its earliest opportunity. You normally call it from another thread, for example when a user cancels an action:

```mojo
from slight import Connection

def main() raises:
    var db = Connection.open_in_memory()

    # From another thread:
    db.interrupt()

    # is_interrupted() reports whether an interrupt is currently pending.
    print(db.is_interrupted())
```

> **Note:** Don't call `interrupt` on a connection that is closed, or that might close before the call returns.

## Progress Handler

Register a callback that SQLite calls at intervals during a long query. Use it to report progress or stop the query:

```mojo
from slight import Connection

def my_progress_handler() -> Bool:
    print("still working...")
    # Return True to interrupt (abort) the running query.
    return False

def main() raises:
    var db = Connection.open_in_memory()

    # Invoke the handler roughly every 1000 VM instructions
    db.register_progress_handler(1000, my_progress_handler)

    _ = db.execute("CREATE TABLE numbers (n INTEGER)")
    _ = db.execute(
        """
        WITH RECURSIVE counter(n) AS (SELECT 1 UNION ALL SELECT n + 1 FROM counter WHERE n < 1000)
        INSERT INTO numbers SELECT n FROM counter
        """
    )

    db.clear_progress_handler()
```

> **Note:** If the callback returns `True`, the query stops and fails with an error. A connection has only one progress handler. Registering a new one replaces it.

## Commit, Rollback, and Update Hooks

Register callbacks that fire when a transaction commits or rolls back, or when a row is inserted, updated, or deleted:

```mojo
from slight import Connection, UpdateOperation

def my_commit_hook() -> Bool:
    print("about to commit")
    # Return True to veto the commit and convert it into a rollback.
    return False

def my_rollback_hook() -> NoneType:
    print("transaction rolled back")
    return NoneType()

def my_update_hook(op: UpdateOperation, db_name: String, table_name: String, rowid: Int64) -> NoneType:
    print("row", rowid, "in", table_name, "changed:", op)
    return NoneType()

def main() raises:
    var db = Connection.open_in_memory()

    db.register_commit_hook(my_commit_hook)
    db.register_rollback_hook(my_rollback_hook)
    db.register_update_hook(my_update_hook)

    db.execute_batch("CREATE TABLE t (id INTEGER)")
    _ = db.execute("INSERT INTO t (id) VALUES (?1)", (1,))

    # Clear any of the hooks individually
    db.clear_commit_hook()
    db.clear_rollback_hook()
    db.clear_update_hook()
```

> **Note:** If a commit hook returns `True`, SQLite rolls the transaction back instead of committing it. A connection has only one hook of each kind. Registering a new one replaces it. `UpdateOperation` is `insert`, `update` or `delete`.

## Pre-update Hook

SQLite calls the pre-update hook just *before* it inserts, updates or deletes each row, including in `WITHOUT ROWID` tables. The callback receives a `PreupdateCase`, which has the row's values before and after the change:

```mojo
from slight import Connection, PreupdateCase, UpdateOperation

def audit(op: UpdateOperation, db_name: String, table_name: String, change: PreupdateCase) -> NoneType:
    try:
        if op == UpdateOperation.update:
            print(table_name, "name:", change.old_value(1), "->", change.new_value(1))
        elif op == UpdateOperation.insert:
            print(table_name, "new row", change.new_rowid().value(), "depth", change.depth())
    except e:
        print("could not read the change:", e)
    return NoneType()

def main() raises:
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE users (id INTEGER PRIMARY KEY, name TEXT)")
    db.register_preupdate_hook(audit)

    _ = db.execute("INSERT INTO users (id, name) VALUES (1, 'alice')")
    _ = db.execute("UPDATE users SET name = 'bob' WHERE id = 1")

    db.clear_preupdate_hook()
```

- `old_value(i)` works for updates and deletes, and `new_value(i)` for inserts and updates. Otherwise they raise.
- `depth()` is 0 for a direct change, and greater inside triggers.
- `blob_write_column()` identifies changes made through `Blob.write()`, which SQLite reports as deletes.
- The `PreupdateCase` is only valid while the callback runs.
- The callback must not modify the database.

> **Note:** The hook needs a libsqlite3 built with `SQLITE_ENABLE_PREUPDATE_HOOK`. The conda-forge build that pixi installs has it. Without it, `register_preupdate_hook` raises `FunctionUnavailableError`. [Sessions](moving-data.md#sessions-and-changesets) use the same hook, so a connection can't have both at the same time.

## Authorizer

Register a callback to allow or deny what SQL statements can do. SQLite calls it for each action in a statement, while it prepares the statement:

```mojo
from slight import AuthAction, AuthResult, Connection, ImmExternalStringSpan

def deny_drops(
    action: AuthAction,
    arg1: Optional[ImmExternalStringSpan],
    arg2: Optional[ImmExternalStringSpan],
    db_name: Optional[ImmExternalStringSpan],
    trigger_or_view: Optional[ImmExternalStringSpan],
) -> AuthResult:
    if action == AuthAction.drop_table:
        return AuthResult.deny
    return AuthResult.ok

def main() raises:
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE t (x INTEGER)")

    db.register_authorizer(deny_drops)

    try:
        db.execute_batch("DROP TABLE t")
    except e:
        print("denied:", e)

    db.clear_authorizer()
```

The callback returns one of these results:

- `AuthResult.ok` allows the action.
- `AuthResult.deny` makes the whole statement fail with an error.
- `AuthResult.ignore` blocks only that action, and the rest of the statement continues. For example, a column that the statement can't read becomes NULL.

`AuthAction` has a constant for each of SQLite's action codes, named after the code in lowercase: `SQLITE_CREATE_TABLE` is `AuthAction.create_table`. See [SQLite's authorizer action codes](https://www.sqlite.org/c3ref/c_alter_table.html) for the full list and what the callback's arguments mean for each.

> **Note:** Registering or clearing an authorizer invalidates the statements that you prepared before it.

## Tracing

Register a callback to receive a `TraceEvent` when a statement runs or the connection closes. Choose the types of event with `TraceEventCodes`:

```mojo
from slight import Connection, TraceEvent, TraceEventCodes

def my_tracer(event: TraceEvent) -> NoneType:
    if event.is_stmt():
        print("SQL:", event.sql())
    elif event.is_profile():
        var duration_ms = event.duration_ns() / 1_000_000
        print("Completed in", duration_ms, "ms:", event.stmt_sql())
    elif event.is_row():
        print("Row produced")
    elif event.is_close():
        print("Connection closing")
    return NoneType()

def main() raises:
    var db = Connection.open_in_memory()

    # Enable tracing for statement and profile events
    db.register_trace_function(
        TraceEventCodes.stmt | TraceEventCodes.profile, my_tracer
    )

    _ = db.execute("CREATE TABLE log (msg TEXT)")
    _ = db.execute("INSERT INTO log VALUES (?1)", ["hello"])

    # Disable tracing
    db.clear_trace_function()
```

Trace event types:

| Event | Description | Available Data |
| ------- | ------------- | ---------------- |
| `stmt` | Fired when a statement starts executing | `sql()`, `stmt_sql()`, `expanded_sql()` |
| `profile` | Fired when a statement finishes | `duration_ns()`, `stmt_sql()`, `get_status()` |
| `row` | Fired each time a result row is produced | `stmt_sql()` |
| `close` | Fired when the connection is closing | `is_autocommit()`, `db_filename()` |

Use `TraceEventCodes.all()` to monitor all event types at once.

## Error Log

SQLite writes errors and warnings to a process-wide [error log](https://www.sqlite.org/errlog.html). Install a callback with `config_log()` to receive them, and write your own messages with `log()`:

```mojo
from slight import Connection, ImmExternalStringSpan, clear_config_log, config_log, log

def print_log(code: Int32, msg: ImmExternalStringSpan):
    print("[sqlite log]", code, msg)

def main() raises:
    config_log(print_log)

    var db = Connection.open_in_memory()
    try:
        _ = db.prepare("SELECT * FROM missing_table")
    except:
        pass  # [sqlite log] 1 no such table: missing_table in "SELECT * FROM missing_table"

    var msg = "cache warmed to 100%"
    log(Int32(0), msg)  # [sqlite log] 0 cache warmed to 100%

    clear_config_log()
```

`log()` writes the message as is, so `%` characters are not treated as format directives. The log callback applies to the whole process, not to one connection. Keep these rules in mind:

- **Threads:** call `config_log()` and `clear_config_log()` while no other thread is using SQLite.
- **The callback:** it may run on any thread that uses SQLite, and it must not call SQLite itself.
- **Older SQLite:** versions before 3.42 only accept the callback before the first connection opens, and raise `SQLITE_MISUSE` after that.

## Statement Status Counters

SQLite counts what each prepared statement does, such as how many steps it takes and whether it sorts. Read a counter with `get_status`. To also set it back to zero, pass `reset=True`:

```mojo
from slight import Connection, StatementStatus

def main() raises:
    var db = Connection.open_in_memory()
    db.execute_batch("""
        CREATE TABLE t (value INTEGER);
        INSERT INTO t VALUES (3), (1), (2);
    """)

    var stmt = db.prepare("SELECT value FROM t ORDER BY value")
    while stmt.step():
        pass

    print("runs:      ", stmt.get_status(StatementStatus.run))
    print("vm steps:  ", stmt.get_status(StatementStatus.vm_step))
    print("sorts:     ", stmt.get_status(StatementStatus.sort))
    print("full scans:", stmt.get_status(StatementStatus.full_scan_step))

    # Read-and-clear, so the next measurement starts from zero.
    _ = stmt.get_status(StatementStatus.vm_step, reset=True)
```

Counters add up over every run, so a statement that ran twice reports `RUN == 2`.

`StatementStatus` has `full_scan_step`, `sort`, `auto_index`, `vm_step`, `reprepare`, `run`, `filter_miss`, `filter_hit` and `mem_used`. The [SQLite documentation](https://www.sqlite.org/c3ref/c_stmtstatus_counter.html) says what each one measures.

## Runtime Limits

Each connection has limits, such as the longest SQL it accepts. You can read and change them:

```mojo
from slight import Connection, Limit

def main() raises:
    var db = Connection.open_in_memory()

    # Query the current maximum SQL length
    var current = db.limit(Limit.sql_length)
    print("Current SQL length limit:", current)

    # Lower the limit and get the previous value back
    var previous = db.set_limit(Limit.sql_length, 10000)
    print("Previous SQL length limit:", previous)
```

Available limits:

| Limit | Description |
| ------- | ------------- |
| `Limit.length` | Maximum size of any string or BLOB or table row (bytes) |
| `Limit.sql_length` | Maximum length of an SQL statement (bytes) |
| `Limit.column` | Maximum number of columns in a table, result set, index, or ORDER BY / GROUP BY |
| `Limit.expr_depth` | Maximum depth of the parse tree on any expression |
| `Limit.compound_select` | Maximum number of terms in a compound SELECT |
| `Limit.vdbe_op` | Maximum number of VM instructions per SQL statement |
| `Limit.function_arg` | Maximum number of arguments on a function |
| `Limit.attached` | Maximum number of attached databases |
| `Limit.like_pattern_length` | Maximum length of a LIKE or GLOB pattern |
| `Limit.variable_number` | Maximum parameter index in an SQL statement |
| `Limit.trigger_depth` | Maximum depth of recursion for triggers |
| `Limit.worker_threads` | Maximum number of worker threads per prepared statement |
| `Limit.parser_depth` | Maximum depth of the parser stack; values below 50 act as 50 |
| `Limit.schema` | Maximum number of tables, indexes, triggers and views in the schema |
| `Limit.trigger_steps` | Maximum number of SQL statements in one trigger |
| `Limit.ctes` | Maximum number of common table expressions in an SQL statement; 0 means no limit |

## Cursors (experimental)

A `Cursor` is an alternative to `query()` that lets the compiler catch the use of old row data. It runs a query and owns the statement. `next()` consumes the cursor and returns it on the next row, so the compiler rejects any `Row` or view that came from the previous row:

```mojo
from slight import Connection, Cursor

def main() raises:
    var db = Connection.open_in_memory()
    db.execute_batch("""
        CREATE TABLE users (id INTEGER PRIMARY KEY, name TEXT);
        INSERT INTO users VALUES (1, 'Alice');
        INSERT INTO users VALUES (2, 'Bob');
    """)

    var cursor = db.cursor("SELECT id, name FROM users WHERE id >= ?1", [1])
    while cursor.has_row():
        var current = cursor^                   # a new variable for each row
        var row = current.row()                 # borrows `current`
        var name = row.unsafe_get_ref(1).unsafe_as_string_span()  # zero-copy, borrows `current`
        print(row.get[Int](0), name)
        cursor = current^.next()                # `row` and `name` can't be used after this

    # Get the statement back, reset and ready to run again.
    var stmt = cursor^.into_statement()
    var again = Cursor(stmt^, [2])
    print(again.get[String](1))                 # get[T]() copies the value out
```

What the compiler catches, and what it doesn't:

- **Caught:** using a row or view after `next()` or `into_statement()` consumes its cursor.
- **Caught:** stepping or resetting the statement while the cursor owns it.
- **Not caught:** writing `cursor = cursor^.next()` on one variable while an older row from it is still in use. The variable becomes valid again once it's reassigned. Give each row its own variable, as above.
- **Errors:** if a step fails, the cursor and its statement are dropped, which finalizes the statement.

For a `for` loop, use `rows()`. It starts at the current row and borrows the cursor, so the cursor is still there after the loop:

```mojo
from slight import Connection

def main() raises:
    var db = Connection.open_in_memory()
    var cursor = db.cursor("SELECT 1 UNION ALL SELECT 2")
    for row in cursor.rows():
        print(row.get[Int](0))
    cursor.raise_if_error()               # a `for` loop can't raise the error that ended it
    var stmt = cursor^.into_statement()   # rows from the loop can't be used after this
```

If a step fails, the loop stops and the cursor keeps the statement. `raise_if_error()` then raises the error.

A `for` loop can't consume the previous row, so the compiler doesn't reject a row that you keep from an earlier iteration. This is true for `cursor.rows()` and `stmt.query()`. A runtime check catches it instead, if you compile with `-D ASSERT=all`. The check covers reads through the `Row`, but not a `ValueRef` or span that you already took from it.

## Introspection and Low-level Controls

```mojo
from slight import CheckpointMode, Connection, DbConfig, TransactionState, Wal, version

def checkpoint_after_commit(mut wal: Wal) raises:
    if wal.pages > 1000:
        _ = wal.checkpoint(CheckpointMode.passive)

def main() raises:
    var db = Connection.open_in_memory()
    print(version())  # The libsqlite3 actually loaded, e.g. 3.55.0

    # Connection options, including ones with no PRAGMA equivalent.
    _ = db.set_db_config(DbConfig.enable_fkey, True)
    _ = db.set_db_config(DbConfig.defensive, True)

    db.execute_batch("CREATE TABLE users (id INTEGER PRIMARY KEY, name VARCHAR(20))")
    var stmt = db.prepare("SELECT name AS who, count(*) FROM users WHERE id = :id")
    print(stmt.parameter_name(1).value())   # :id
    print(stmt.column_decltype(0).value())  # VARCHAR(20)
    print(stmt.column_source(0).value())    # ColumnSource(database=main, table=users, column=name)

    print(db.transaction_state() == TransactionState.none)  # True
    print(db.db_name(0).value(), db.is_read_only())          # main False

    db.register_wal_hook(checkpoint_after_commit)  # Replaces automatic checkpointing.
```

`Connection` also has these methods:

| Topic | Methods | Use |
| ------- | --------- | ----- |
| Opening | `open(path, vfs="unix-dotfile")` | Choose the VFS, SQLite's file system layer |
| Transactions | `set_transaction_behavior(TransactionBehavior.immediate)` | Change what `transaction()` uses by default |
| Memory | `release_memory()`, `cache_flush()` | Free memory, or write cached pages to disk |
| Collations | `set_collation_needed(fn)` | Define a collation the first time a statement uses it. The callback registers it with `CollationNeeded.create_collation` |
| Errors | `set_errmsg(code, message)` | Set the error that a caller sees |
| Client data | `set_client_data(name, value)`, `unsafe_client_data[T](name)`, `remove_client_data(name)` | Store values on the connection. It destroys them when you replace them or it closes |

`file(db_name)` returns controls for a database file:

| Method | Use |
| -------- | ----- |
| `data_version()` | Changes on every write, so you can tell when a cache is out of date |
| `has_moved` | Check whether the file was renamed or deleted since it was opened |
| `persist_wal`, `set_persist_wal` | Keep the WAL and shared-memory files after the last connection closes |
| `set_chunk_size`, `set_size_hint` | Set the step size for file growth, or the size you expect the file to reach |
| `reserve_bytes`, `set_reserve_bytes` | Reserve space at the end of each page |
| `powersafe_overwrite`, `set_powersafe_overwrite` | Read or set whether SQLite assumes that a power loss can't corrupt bytes near a write |
| `mmap_size`, `set_mmap_size` | Limit memory-mapped I/O |
| `size_limit`, `set_size_limit` | Limit the size of a `memdb` database |
