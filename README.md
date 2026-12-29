# slight

`slight` is a Mojo wrapper around the SQLite3 C library, providing a safe and ergonomic interface for interacting with SQLite databases in Mojo applications.

![Mojo Version](https://img.shields.io/badge/Mojo%F0%9F%94%A5-1.3.0-orange)
![Build Status](https://github.com/thatstoasty/slight/actions/workflows/build.yml/badge.svg)
![Test Status](https://github.com/thatstoasty/slight/actions/workflows/test.yml/badge.svg)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://opensource.org/licenses/MIT)

```mojo
from slight import Connection

struct User(Movable):
    var id: Int
    var name: String
    var age: Int

def main() raises:
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE users (id INTEGER PRIMARY KEY, name TEXT, age INTEGER)")
    _ = db.execute("INSERT INTO users (name, age) VALUES (?1, ?2)", ("Alice", 30))
    _ = db.execute("INSERT INTO users (name, age) VALUES (?1, ?2)", ("Bob", 25))

    # Read each row into a struct, matching columns to fields by name.
    var stmt = db.prepare("SELECT * FROM users WHERE age > ?1 ORDER BY name")
    for user in stmt.query[User]([18]):
        print(user.id, user.name, user.age)

    # Or read a single value.
    print("Users:", db.one_row[Int]("SELECT count(*) FROM users"))
```

## Features

- **Connection Management**: Open in-memory or file-based SQLite databases
- **Prepared Statements**: Compile SQL once, execute many times with different parameters
- **Parameter Binding**: Support for positional (`?1`, `?2`) and named (`:name`, `@name`, `$name`) parameters
- **Type-Safe Queries**: Retrieve data with type-checked column access
- **Row Mapping**: Transform rows into custom structs using mapping functions
- **Cursors (experimental)**: Step through a query with an owning cursor, so the compiler rejects row data used after the cursor has moved on
- **Transactions**: Full transaction support with `DEFERRED`, `IMMEDIATE`, and `EXCLUSIVE` modes
- **Savepoints**: Nested savepoints for fine-grained rollback control
- **Pragma Support**: Configure SQLite behavior through pragma statements
- **Scalar Functions**: Register custom SQL functions that operate on a single row
- **Aggregate Functions**: Register custom SQL aggregate functions that process multiple rows
- **Window Functions**: Register custom SQL window functions over sliding frames
- **Busy Handlers**: Configure busy-wait behavior when the database is locked
- **Runtime Limits**: Query and modify SQLite runtime limits
- **Tracing**: Monitor SQL execution, profiling, and connection events
- **Error Log**: Receive SQLite's error and warning log, and write your own messages to it
- **Extension Loading**: Load SQLite extensions with a Linear guard for safe enable/disable
- **Unlock Notification**: Handle shared-cache lock contention with unlock-notify callbacks
- **Serialization**: Copy a database to/from an in-memory byte buffer
- **Interrupt**: Cancel a long-running query from another thread
- **Online Backup**: Copy a live database into another connection, all at once or incrementally
- **Incremental BLOB I/O**: Read and write BLOB values in chunks without loading them fully into memory
- **WAL Checkpointing**: Manually checkpoint a database in write-ahead-log mode
- **Introspection and Low-level Controls**: Column declared types and sources, parameter names, connection options (`db_config`), transaction state, file controls, a WAL hook, on-demand collations, and auto-extensions
- **Virtual Tables**: Implement virtual tables and table-valued functions in Mojo, with writable tables, a built-in CSV table, `generate_series`, `rarray` and `vtablog`

## Adding the `slight` package to your project

First, you'll need to enable the `pixi-build` preview by adding this to the `workspace` section of your `pixi.toml` file.

```bash
preview = ["pixi-build"]
```

Then, add `"https://prefix.dev/pixi-build-backends"` to the list of channels in your `pixi.toml` file. You can add it with:

```bash
pixi workspace channel add "https://prefix.dev/pixi-build-backends"
```

Next, ensure that Modular's `mojo-forge` Conda channel is included in your `Pixi` project's workspace channel list. You can add it with:

```bash
pixi workspace channel add "https://forge.mojolang.org"
```

### Installing it from `mojo-forge`

Add `slight` to your project's dependencies and install it from Modular's `mojo-forge` Conda channel with the following command:

```bash
pixi add slight && pixi install
```

This will add `slight` to your project's dependencies and install it along with its dependencies.

### Building it from source

There's two ways to build `slight` from source: directly from the Git repository or by cloning the repository locally.

#### Building from source: Git

Run the following commands in your terminal:

```bash
pixi add slight --git "https://github.com/thatstoasty/slight.git" --tag "v0.7.0" && pixi install
```

#### Building from source: Local

```bash
# Clone the repository to your local machine
git clone https://github.com/thatstoasty/slight.git

# Add the package to your project from the local path
pixi add -s ./path/to/slight && pixi install
```

## Configuring the SQLite Library Path

`slight` dynamically loads the SQLite3 shared library (`libsqlite3.dylib` on macOS, `libsqlite3.so` on Linux) at runtime. By default, it looks in `.pixi/envs/default/lib/` relative to the current working directory. If your SQLite library is installed elsewhere, you can point to it in two ways:

### Option 1: Compilation Argument

Pass the path as a `-D` flag when compiling with `mojo`:

```bash
# macOS
mojo -I . -D SQLITE_LIB_PATH=/usr/local/lib/libsqlite3.dylib my_app.mojo

# Linux
mojo -I . -D SQLITE_LIB_PATH=/usr/lib/x86_64-linux-gnu/libsqlite3.so my_app.mojo
```

This bakes the path into the compiled binary at compile time.

### Option 2: Environment Variable

Set the `SQLITE_LIB_PATH` environment variable before running your program:

```bash
# macOS
export SQLITE_LIB_PATH=/usr/local/lib/libsqlite3.dylib
mojo -I . my_app.mojo

# Linux
export SQLITE_LIB_PATH=/usr/lib/x86_64-linux-gnu/libsqlite3.so
mojo -I . my_app.mojo
```

The library is resolved in this order:

1. **Compilation argument** (`-D SQLITE_LIB_PATH=...`) — checked first
2. **Environment variable** (`SQLITE_LIB_PATH`) — checked if no compilation argument was provided
3. **Default path** (`.pixi/envs/default/lib/libsqlite3.dylib` or `.so`) — used as a fallback

## Linking SQLite Statically

Instead of loading the shared library at runtime, `slight` can call SQLite through symbols the linker resolves, so the binary carries SQLite and needs no `libsqlite3` at runtime. Build with `-D SQLITE_STATIC` and pass a static archive to the linker:

```bash
# macOS
mojo build -I . -D SQLITE_STATIC my_app.mojo -o my_app -Xlinker /path/to/libsqlite3.a

# Linux: the archive also needs libm, libpthread and libdl
mojo build -I . -D SQLITE_STATIC my_app.mojo -o my_app -Xlinker /path/to/libsqlite3.a \
    -Xlinker -lm -Xlinker -lpthread -Xlinker -ldl
```

To build an archive, download the [SQLite amalgamation](https://sqlite.org/download.html) and compile it with the same options as conda-forge's build:

```bash
pixi run download_sqlite 3.55.0  # -> build/sqlite-amalgamation-3550000/sqlite3.c
pixi run build_static build/sqlite-amalgamation-3550000/sqlite3.c  # -> build/sqlite-static/libsqlite3.a
```

`build_static` takes `-D NAME[=VALUE]` to add or change a compile option, `-U NAME` to drop a default, `--no-defaults` to start from none, and `--force` to rebuild an existing archive; `python3 scripts/build_static_sqlite.py --help` lists the defaults.

- Static linking needs `mojo build`. `mojo run` ignores `-Xlinker`, and under its JIT the symbols resolve against whatever `libsqlite3` is already loaded in the process, if any.
- A function your archive was built without (for example `sqlite3session_*` without `SQLITE_ENABLE_SESSION`) fails at link time if your program calls it, instead of raising `FunctionUnavailableError` at runtime. Functions you never call are not linked.
- `SQLITE_LIB_PATH` is ignored in a static build.

## Connection Shutdown

A connection closes itself when it goes out of scope. To check the result, close it explicitly
with `close()`, which consumes the connection and returns SQLite's result code:

```mojo
from slight.connection import Connection
from slight.result import SqliteResult

def main() raises:
    var db = Connection.open_in_memory()
    # Finalize statements and close BLOB/backup handles before this point.
    var result = db^.close()
    if result != SqliteResult.OK:
        raise Error("Could not close SQLite connection")
```

Cached statements are finalized first. SQLite refuses to close a connection (`SQLITE_BUSY`) while a
statement, BLOB handle or backup it owns is still open, and the connection can't be retried once
consumed, so finish those first. Debug builds assert on a failed close. Virtual-table module
allocations are kept rather than freed when SQLite refuses to close, since it may still use them.

## Quick Start

### Opening a Connection

```mojo
from slight.connection import Connection

def main() raises:
    # Open an in-memory database
    var memory_db = Connection.open_in_memory()

    # Or open a file-based database
    var file_db = Connection.open("my_database.db")
```

### Creating Tables and Inserting Data

```mojo
from slight.connection import Connection

def main() raises:
    var db = Connection.open_in_memory()

    # Execute a single statement
    _ = db.execute("""
        CREATE TABLE users (
            id INTEGER PRIMARY KEY,
            name TEXT NOT NULL,
            email TEXT UNIQUE
        )
    """)

    # Execute multiple statements at once
    db.execute_batch("""
        INSERT INTO users (name, email) VALUES ('Alice', 'alice@example.com');
        INSERT INTO users (name, email) VALUES ('Bob', 'bob@example.com');
    """)
```

To insert values from your program, pass them as [parameters](#using-parameters). See [`examples/12_insert.mojo`](examples/12_insert.mojo) for inserting many rows, getting their IDs and handling rows that already exist.

### Querying Data

```mojo
from slight.connection import Connection

def main() raises:
    var db = Connection.open_in_memory()
    db.execute_batch("""
        CREATE TABLE users (id INTEGER PRIMARY KEY, name TEXT, age INTEGER);
        INSERT INTO users VALUES (1, 'Alice', 30);
        INSERT INTO users VALUES (2, 'Bob', 25);
    """)

    # Prepare and execute a query
    var stmt = db.prepare("SELECT * FROM users")
    for row in stmt.query():
        print("ID:", row.get[Int](0))
        print("Name:", row.get[String](1))
        print("Age:", row.get[Int](2))
```

### Using Parameters

```mojo
from slight.connection import Connection

def main() raises:
    var db = Connection.open_in_memory()
    db.execute_batch("""
        CREATE TABLE users (id INTEGER PRIMARY KEY, name TEXT);
        CREATE TABLE points (x REAL, y REAL);
    """)

    # Positional parameters with a list
    _ = db.execute("INSERT INTO users (name) VALUES (?1)", ["Alice"])

    # A tuple, for values of different types
    _ = db.execute("INSERT INTO users (id, name) VALUES (?1, ?2)", (2, "Bob"))

    # Named parameters with a dictionary
    _ = db.execute("INSERT INTO users (name) VALUES (:name)", {":name": "Carol"})

    # A fixed-size array
    var names: Array[String, 2] = ["Dan", "Erin"]
    _ = db.execute("INSERT INTO users (name) VALUES (?1), (?2)", names)

    # A SIMD vector: each lane is one parameter
    var point = SIMD[DType.float64, 2](0.5, 1.5)
    _ = db.execute("INSERT INTO points VALUES (?1, ?2)", point)

    # An iterator, or anything you can iterate over: each element is one parameter
    var stmt = db.prepare("SELECT name FROM users WHERE id IN (?1, ?2, ?3)")
    for row in stmt.query(range(1, 4)):
        print("Found:", row.get[String](0))  # Alice, Bob, Carol
```

The number of values must match the number of parameters. See [Parameter Binding](#parameter-binding-params) for everything `params` accepts.

### Transforming Rows

```mojo
from slight.connection import Connection
from slight.row import Row

@fieldwise_init
struct User(Writable):
    var id: Int
    var name: String

def main() raises:
    var db = Connection.open_in_memory()
    db.execute_batch("""
        CREATE TABLE users (id INTEGER PRIMARY KEY, name TEXT);
        INSERT INTO users VALUES (1, 'Alice');
        INSERT INTO users VALUES (2, 'Bob');
    """)

    def to_user(row: Row) raises -> User:
        return User(id=row.get[Int](0), name=row.get[String](1))

    # Map rows to User structs
    var stmt = db.prepare("SELECT * FROM users")
    for user in stmt.query(to_user):
        print(user)

    # Reset the statement to get users using Struct reflection.
    stmt.reset()
    for user in stmt.query[User]():
        print(user)

    # Get exactly one row: no rows or more than one raises a `QueryError`
    var user = db.one_row[User]("SELECT * FROM users WHERE id = ?1", [1])
    print("Found:", user)

    # The same, with a transform function
    user = db.one_row("SELECT * FROM users WHERE id = ?1", to_user, [2])
    print("Found:", user)

    # Get a single column from a single row, without a transform function
    var count = db.one_column[Int]("SELECT count(*) FROM users")
    print("Count:", count)

    # Get a single row that may not exist, without raising
    var maybe_user = db.maybe_one_row("SELECT * FROM users WHERE id = ?1", to_user, [99])
    if maybe_user:
        print("Found:", maybe_user.value())
    else:
        print("No user with that id")
```

Note: `query[T]()` and `one_row[T]()` fill each field of the struct from the column with the same name, ignoring case, whatever order the columns are in. The query must return exactly one column per field, so name expressions with `AS`, e.g. `count(*) AS total`. A field without a column raises a `RowTransformError`. Every field must implement `FromSQL`, and the struct doesn't need a default constructor.

Both also accept a type that implements `FromSQL` itself, such as `Int` or `Optional[String]`, if the query returns one column:

```mojo
from slight import Connection

def main() raises:
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE users (id INTEGER, name TEXT); INSERT INTO users VALUES (1, 'Ada'), (2, 'Grace')")

    var stmt = db.prepare("SELECT name FROM users ORDER BY id")
    var names = stmt.query[String]().collect()  # List[String]
    print(", ".join(names))  # Ada, Grace
```

### Cursors (experimental)

A `Cursor` runs a query and owns its statement. `next()` consumes the cursor and returns it on the next row, so the compiler rejects any `Row` or borrowed view taken from the previous row.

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
        var name = row.get_ref(1).unsafe_as_string_span()  # zero-copy, borrows `current`
        print(row.get[Int](0), name)
        cursor = current^.next()                # `row` and `name` can't be used after this

    # Get the statement back, reset and ready to run again.
    var stmt = cursor^.into_statement()
    var again = Cursor(stmt^, [2])
    print(again.get[String](1))                 # get[T]() copies the value out
```

What the compiler catches, and what it doesn't:

- **Caught:** using a row or view after `next()` or `into_statement()` has consumed the cursor it came from, and stepping or resetting the statement while the cursor owns it.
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

Inside the loop, `for` can't consume the previous row, so a row kept from an earlier iteration isn't a compile error. The runtime check below catches it instead. If a step fails, the loop stops, `raise_if_error()` raises the error, and the statement is kept rather than finalized.

The `Row`s that `stmt.query()` yields can't get these compile-time checks, because a `for` loop never hands back the previous row. Instead, each `Row` records how many times its statement has stepped or been reset, and reading a stale row fails a `debug_assert` when compiled with `-D ASSERT=all`. That check covers reads through the `Row` itself, not a `ValueRef` or span already taken from it.

### Transactions

```mojo
from slight.connection import Connection
from slight.transaction import TransactionBehavior

def main() raises:
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE accounts (name TEXT, balance REAL)")

    # Basic transaction with context manager
    # `Transaction`/`Savepoint` forward common Connection methods
    # (execute, execute_batch, one_row, maybe_one_row, one_column,
    # last_insert_row_id, changes) directly, so `tx` is optional here.
    # The block commits when it ends, and rolls back if it raises.
    with db.transaction() as tx:
        _ = tx.execute("INSERT INTO accounts VALUES (?1, ?2)", ("Alice", 1000.0))
        _ = tx.execute("INSERT INTO accounts VALUES (?1, ?2)", ("Bob", 500.0))

    # Transaction with specific behavior
    with db.transaction(TransactionBehavior.immediate) as tx:
        _ = tx.execute("UPDATE accounts SET balance = balance - 100 WHERE name = 'Alice'")
        _ = tx.execute("UPDATE accounts SET balance = balance + 100 WHERE name = 'Bob'")

    # Call `tx.rollback()` to end a transaction without saving anything
    with db.transaction() as tx:
        _ = tx.execute("DELETE FROM accounts")
        tx.rollback()
```

A `with` block also commits when it ends by `return` or `break`. If it raises, the transaction is rolled
back and the error carries on. If the commit itself fails, the transaction is rolled back and the commit's
error is raised. Without `with`, a transaction is rolled back when dropped unless you call `commit()`.

In a function that returns a value, Mojo requires a `return` after the `with` block even if the block always
returns, because it assumes a `with` block can swallow errors. This one never does.

### Savepoints

```mojo
from slight.connection import Connection

def main() raises:
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE log (message TEXT)")

    with db.transaction() as tx:
        _ = tx.execute("INSERT INTO log VALUES (?1)", ["Step 1"])

        # Create a savepoint for a risky operation
        with tx.savepoint() as sp:
            _ = sp.execute("INSERT INTO log VALUES (?1)", ["Risky step"])
            # Rollback just this savepoint if something goes wrong
            sp.rollback()
            # Try again
            _ = sp.execute("INSERT INTO log VALUES (?1)", ["Safe step"])
```

Savepoints follow the same rules, but `sp.rollback()` leaves the savepoint open: changes made after it are
kept when the block ends.

### Handling Errors

Most methods raise `SlightError`, which groups errors by what failed. Each group is a smaller
union you can match on by itself:

| Case | Group | Covers |
|---|---|---|
| `sqlite` | `SqliteError` | An underlying SQLite call failed |
| `prepare` | `PrepareError` | `sqlite`, `sql_input` (with the offset), `multiple_statements`, `no_statement` |
| `bind` | `BindError` | `parameter_count` (with `given` and `expected`), `index`, `to_sql`, `sqlite`, `function_unavailable` |
| `column` | `ColumnError` | `invalid_index`, `invalid_name`, `conversion`, `sqlite`, `function_unavailable` |
| `query` | `QueryError` | `no_rows`, `more_than_one_row`, `execute_returned_results`, `changed_rows` |
| `transform` | `RowTransformError` | A row transform or pragma callback raised |
| `pragma` | `PragmaError` | `invalid_keyword`, `invalid_value` |
| `from_sql` | `FromSQLError` | A value couldn't be converted to the requested type |
| `function_unavailable` | `FunctionUnavailableError` | The loaded libsqlite3 lacks an optional function |

Methods that can only fail one way raise the group directly: `prepare()` raises `PrepareError`,
`Row.get` raises `ColumnError`, and `Statement.query` and `Params.bind` raise `BindError`. Methods that
wrap a single SQLite function, such as `serialize`, `wal_checkpoint` or `blob_open`, raise
`SqliteCallError`: `sqlite` or `function_unavailable`. To check for a particular
SQLite failure wherever it happened, use `sqlite_error()` or `code()`.

```mojo
from slight.connection import Connection
from slight.error import SlightError
from slight.result import SqliteResult


def insert(mut db: Connection, x: Int64) raises SlightError:
    _ = db.execute("INSERT INTO t VALUES (?1)", [x])


def main() raises:
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE t (x INTEGER UNIQUE)")
    insert(db, 1)

    try:
        insert(db, 1)
    except e:
        # `code()` finds the SQLite result code wherever it is nested.
        if e.code() and e.code().value() == SqliteResult.CONSTRAINT_UNIQUE:
            print("already inserted")

    try:
        _ = db.execute("SELCT 1")
    except e:
        # Match on the group, and on the case within it.
        match e:
            case .prepare(.sql_input(input)):
                print("syntax error at offset", input.offset)
            case .bind(_):
                print("bad parameters")
            case _:
                print(e)
```

### Scalar Functions

Register a Mojo function as an SQL function that operates on a single row. The number of arguments and their types come from the function:

```mojo
from slight import Connection

def repeat(text: String, count: Int) -> String:
    return text * count

# An `Optional` argument receives NULL as an empty `Optional`.
def or_zero(x: Optional[Int]) -> Int:
    return x.or_else(0)

def main() raises:
    var db = Connection.open_in_memory()
    db.create_scalar_function[repeat]("repeat")
    db.create_scalar_function[or_zero]("or_zero")

    print(db.one_column[String]("SELECT repeat('ab', 3)"))  # ababab
    print(db.one_column[Int]("SELECT or_zero(NULL)"))  # 0
```

- Arguments can be any type that implements `FromSQL` and the result any type that implements `ToSQL`; see [Supported Types](#supported-types). Up to 8 arguments are supported.
- If an argument is NULL, the result is NULL and the function isn't called, unless that argument is an `Optional` or a `Value`. To return NULL, return an empty `Optional`.
- If the function raises, or an argument has the wrong type, the query fails with that error.
- Registering the same name with a different number of arguments adds an overload.
- The function can't capture variables or declare its arguments `var`. A generic function, such as `math.sqrt`, needs a small wrapper with concrete types.
- By default SQLite may assume that the same arguments always give the same result. If they don't, pass `flags=FunctionFlags.UTF8`.

For a variable number of arguments, user data, or direct access to SQLite's values, write a function that takes a `Context`, and pass the number of arguments as `n_arg` (-1 for any number):

```mojo
from slight import Connection, Context

def add_all(ctx: Context) raises -> Float64:
    var total = 0.0
    for i in range(len(ctx)):
        total += ctx.get_double(i)
    return total

def main() raises:
    var db = Connection.open_in_memory()
    db.create_scalar_function[add_all]("add_all", n_arg=-1)
    print(db.one_column[Float64]("SELECT add_all(1, 2, 3.5)"))  # 6.5
```

### Aggregate Functions

An aggregate function turns multiple rows into a single result. Define its state as a struct that implements `AggregateState`, and register the method that adds a row to it:

```mojo
from slight import AggregateState, Connection

struct Average(AggregateState):
    comptime Result = Optional[Float64]
    var sum: Float64
    var count: Int

    def __init__(out self):
        self.sum = 0
        self.count = 0

    def step(mut self, x: Float64):
        self.sum += x
        self.count += 1

    def finalize(self) -> Optional[Float64]:
        if self.count == 0:
            return None
        return self.sum / Float64(self.count)

def main() raises:
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE numbers (value REAL); INSERT INTO numbers VALUES (1), (NULL), (4)")
    db.create_aggregate_function[Average.step]("average")

    print(db.one_column[Float64]("SELECT average(value) FROM numbers"))  # 2.5
```

- Each group of rows gets a new state from the default constructor. If there are no rows, `finalize` is called on a new state.
- `step` can have any name, and takes from 1 to 8 arguments besides the state. They work like those of a [scalar function](#scalar-functions), except that a row with a NULL argument is skipped, unless that argument is an `Optional` or a `Value`.
- `step` and `finalize` can raise, which fails the query with that error.

For a variable number of arguments or user data, write separate functions that take a `Context`, and pass the number of arguments as `n_arg` (-1 for any number):

```mojo
from slight import Connection, Context

def sum_init(mut ctx: Context) raises -> Int64:
    return 0

def sum_step(mut ctx: Context, mut acc: Int64) raises:
    for i in range(len(ctx)):
        acc += ctx.get_int64(i)

def sum_finalize(mut ctx: Context, acc: Int64) raises -> Int64:
    return acc

def main() raises:
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE numbers (a INTEGER, b INTEGER); INSERT INTO numbers VALUES (1, 2), (3, 4)")
    db.create_aggregate_function[sum_init, sum_step, sum_finalize]("sum_all", n_arg=-1)

    print(db.one_column[Int64]("SELECT sum_all(a, b) FROM numbers"))  # 10
```

### Window Functions

A window function is an aggregate function that can also be used with `OVER`, on a frame of rows that slides. It needs a second method, which removes a row that leaves the frame, and its state must be `Copyable`:

```mojo
from slight import AggregateState, Connection

struct Sum(AggregateState, Copyable):
    comptime Result = Int
    var total: Int

    def __init__(out self):
        self.total = 0

    def step(mut self, x: Int):
        self.total += x

    def inverse(mut self, x: Int):
        self.total -= x

    def finalize(self) -> Int:
        return self.total

def main() raises:
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE numbers (value INTEGER); INSERT INTO numbers VALUES (1), (2), (3), (4), (5)")
    db.create_window_function[Sum.step, Sum.inverse]("my_sum")

    # Sliding window: sum of current row and the one before it
    var stmt = db.prepare("""
        SELECT value,
               my_sum(value) OVER (ORDER BY value ROWS BETWEEN 1 PRECEDING AND CURRENT ROW)
        FROM numbers
    """)
    for row in stmt.query():
        print(row.get[Int](0), row.get[Int](1))
    # Output: 1 1, 2 3, 3 5, 4 7, 5 9
```

`finalize` is called for every row, on a copy of the state, so keep the state small. With functions that take a `Context`, `create_window_function` takes five: init, step, finalize, value (the result so far) and inverse. See [`examples/07_window_functions.mojo`](examples/07_window_functions.mojo).

### Busy Handlers

When another connection holds a lock on the database, SQLite returns `SQLITE_BUSY`. You can configure how `slight` waits for the lock to be released using either a timeout or a custom callback.

#### Busy Timeout

The simplest approach: tell SQLite to sleep and retry for up to `N` milliseconds before giving up.

```mojo
from slight.connection import Connection

def main() raises:
    var db = Connection.open("my_database.db")

    # Wait up to 10 seconds for locks to clear
    db.busy_timeout(10000)

    # Pass 0 to disable the busy handler entirely
    db.busy_timeout(0)
```

#### Custom Busy Handler

For more control, register a callback that receives the retry count and returns `True` to retry or `False` to stop:

```mojo
from slight.connection import Connection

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

> **Note:** There can only be one busy handler per connection. Setting a new handler or calling `busy_timeout()` clears the previous one. New connections have neither, so a locked table fails immediately with `SQLITE_BUSY`.

### Runtime Limits

SQLite enforces various runtime limits that you can query and modify per-connection:

```mojo
from slight.connection import Connection
from slight.limits import Limit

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

### Tracing

Monitor SQL execution and connection events with the tracing API. Register a callback that receives `TraceEvent` objects for the event types you select:

```mojo
from slight.connection import Connection
from slight.trace import TraceEventCodes, TraceEvent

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
        TraceEventCodes.STMT | TraceEventCodes.PROFILE, my_tracer
    )

    _ = db.execute("CREATE TABLE log (msg TEXT)")
    _ = db.execute("INSERT INTO log VALUES (?1)", ["hello"])

    # Disable tracing
    db.clear_trace_function()
```

Trace event types:

| Event | Description | Available Data |
| ------- | ------------- | ---------------- |
| `STMT` | Fired when a statement starts executing | `sql()`, `stmt_sql()`, `expanded_sql()` |
| `PROFILE` | Fired when a statement finishes | `duration_ns()`, `stmt_sql()`, `get_status()` |
| `ROW` | Fired each time a result row is produced | `stmt_sql()` |
| `CLOSE` | Fired when the connection is closing | `is_autocommit()`, `db_filename()` |

Use `TraceEventCodes.all()` to monitor all event types at once.

### Error Log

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

### Commit, Rollback, and Update Hooks

Register callbacks that fire when a transaction commits or rolls back, or when a row is inserted, updated, or deleted:

```mojo
from slight.connection import Connection
from slight.hooks import UpdateOperation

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

> **Note:** Returning `True` from a commit hook converts the commit into a rollback (SQLite semantics: a non-zero return aborts the commit). There can only be one hook of each kind per connection; registering a new one replaces the previous one. `UpdateOperation` is one of `insert`, `update`, or `delete`.

### Pre-update Hook

The pre-update hook fires just *before* each row is inserted, updated, or deleted, including in
`WITHOUT ROWID` tables, and lets the callback read the row's values on both sides of the change
through a `PreupdateCase`:

```mojo
from slight.connection import Connection
from slight.hooks import PreupdateCase, UpdateOperation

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

`old_value(i)` is available for updates and deletes, `new_value(i)` for inserts and updates; the
other raises. `depth()` is 0 for a direct change and greater inside triggers, and
`blob_write_column()` identifies changes made through `Blob.write()` (which SQLite reports as
deletes). The `PreupdateCase` is only valid while the callback runs, and the callback must not
modify the database.

> **Note:** The pre-update hook requires a libsqlite3 built with `SQLITE_ENABLE_PREUPDATE_HOOK`
> (the conda-forge build that `pixi` installs has it); otherwise `register_preupdate_hook` raises
> `FunctionUnavailableError`. SQLite's session extension uses the same hook internally, so a
> connection can't record a session and run its own pre-update hook at the same time.

### Sessions and ChangeSets

The [session extension](https://www.sqlite.org/sessionintro.html) records the inserts, updates, and
deletes made to a database so they can be replayed on another copy, undone, or merged. Record changes
with a `Session`, then apply the resulting `ChangeSet` elsewhere with `Connection.apply()`:

```mojo
from slight.connection import Connection
from slight.error import SlightError
from slight.session import ChangeSetItem, ConflictAction, ConflictType

def keep_existing(kind: ConflictType, item: ChangeSetItem) raises SlightError -> ConflictAction:
    print("conflict:", kind)
    return ConflictAction.omit

def main() raises:
    var schema = "CREATE TABLE users (id INTEGER PRIMARY KEY, name TEXT)"
    var primary = Connection.open_in_memory()
    var replica = Connection.open_in_memory()
    primary.execute_batch(schema)
    replica.execute_batch(schema)

    var session = primary.session()
    session.attach()  # Record every table; pass a name to record just one.
    _ = primary.execute("INSERT INTO users (id, name) VALUES (1, 'alice'), (2, 'bob')")
    _ = primary.execute("UPDATE users SET name = 'carol' WHERE id = 2")
    var changeset = session.changeset()
    _ = session^

    # Inspect the changes. Each one is copied out, so it can be kept after the loop.
    for change in changeset:
        print(change.code, change.table_name, change.new_values[1].value())

    # Replay them, then undo them again.
    replica.apply(changeset, keep_existing)
    replica.apply(changeset.invert(), keep_existing)
```

- Only tables with a declared `PRIMARY KEY` are recorded, unless `session.set_rowid_tables(True)` is
  called before attaching.
- `for change in changeset` yields a `ChangeSetChange` (table, operation, primary key, and the old and
  new values), copied so it stays valid after the loop. A `for` loop can't raise, so a corrupt
  changeset just ends it early: to check, loop over a named iterator and call `raise_if_error()`
  (`var it = changeset.iter(); for change in it: ...; it.raise_if_error()`). For no copying, step
  with `while it.next():` and read `it.item()` in place; it's only valid until the next `next()`.
- A session or call with nothing to output (no changes, or inverting an empty changeset) returns an
  empty `ChangeSet`.
- `session.patchset()` produces a smaller changeset that can't be inverted. `ChangeSet.concat()` and
  `ChangeGroup` combine changesets, and `session.diff()` records the difference between a table and
  its copy in another attached database.
- The conflict handler decides what happens when a change doesn't match the target database: `omit`
  skips the change, `replace` overwrites the existing row (for `data` and `conflict` conflicts only),
  and `abort` rolls the whole apply back and raises. An error raised by the handler also aborts the
  apply and is re-raised from `apply()`.
- `ChangeSet.as_bytes()` and `ChangeSet(bytes)` let you save or send a changeset and load it again.
- `apply()` accepts a `filter` to limit which tables are changed and `ApplyFlags` such as `INVERT`.

> **Note:** Sessions require a libsqlite3 built with `SQLITE_ENABLE_SESSION` and
> `SQLITE_ENABLE_PREUPDATE_HOOK` (the conda-forge build that `pixi` installs has both); otherwise
> these APIs raise `FunctionUnavailableError`. Sessions use the connection's pre-update hook, so
> `Connection.session()` raises while a pre-update hook is registered, and
> `register_preupdate_hook()` raises while a session exists.

### Custom Collations

Define custom string comparison functions for use with `COLLATE` in SQL:

```mojo
from slight.connection import Connection

def case_insensitive_compare(left: Span[Byte, ImmUntrackedOrigin], right: Span[Byte, ImmUntrackedOrigin]) -> Int:
    # Compare byte-by-byte, folding ASCII upper-case to lower-case.
    var n = min(len(left), len(right))
    for i in range(n):
        var l = left[i] + 32 if left[i] >= 65 and left[i] <= 90 else left[i]
        var r = right[i] + 32 if right[i] >= 65 and right[i] <= 90 else right[i]
        if l < r:
            return -1
        if l > r:
            return 1
    if len(left) < len(right):
        return -1
    if len(left) > len(right):
        return 1
    return 0

def main() raises:
    var db = Connection.open_in_memory()

    db.create_collation("NOCASE_CUSTOM", case_insensitive_compare)

    db.execute_batch("CREATE TABLE t (name TEXT)")
    _ = db.execute("INSERT INTO t (name) VALUES (?1)", ("Bob",))

    # Use the collation in a query
    var stmt = db.prepare("SELECT name FROM t ORDER BY name COLLATE NOCASE_CUSTOM")

    # Remove the collation when no longer needed
    db.remove_collation("NOCASE_CUSTOM")
```

> **Note:** The comparator receives the raw bytes of the two values and returns an ordering integer analogous to C's `strcmp`: negative if `left < right`, zero if equal, positive if `left > right`. `remove_collation` raises if referenced afterward from SQL.

### Progress Handler

Register a callback that fires periodically during long-running queries, useful for progress reporting or aborting a runaway query:

```mojo
from slight.connection import Connection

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

> **Note:** Returning `True` interrupts the running query, causing it to fail with an error. There can only be one progress handler per connection; registering a new one replaces the previous one.

### Authorizer

Register a callback invoked during statement preparation for every action that requires authorization, allowing you to allow, deny, or ignore individual operations:

```mojo
from slight.authorizer import AuthAction, AuthResult
from slight.sqlite3.types import ImmExternalStringSpan
from slight.connection import Connection

def deny_drops(
    action: AuthAction,
    arg1: Optional[ImmExternalStringSpan],
    arg2: Optional[ImmExternalStringSpan],
    db_name: Optional[ImmExternalStringSpan],
    trigger_or_view: Optional[ImmExternalStringSpan],
) -> AuthResult:
    if action == AuthAction.DROP_TABLE:
        return AuthResult.DENY
    return AuthResult.OK

def main() raises:
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE t (x INTEGER)")

    db.register_authorizer(deny_drops)

    # This raises, because DROP TABLE is denied.
    # db.execute_batch("DROP TABLE t")

    db.clear_authorizer()
```

> **Note:** `AuthResult.DENY` aborts the SQL statement with an error; `AuthResult.IGNORE` disallows just the specific action (e.g. a denied column read is treated as NULL) while letting the rest of the statement proceed; `AuthResult.OK` allows the action. `AuthAction` covers common action codes (`CREATE_TABLE`, `DROP_TABLE`, `READ`, `INSERT`, `UPDATE`, `DELETE`, `SELECT`, `PRAGMA`, `TRANSACTION`, `ATTACH`, `DETACH`, `FUNCTION`); see [SQLite's authorizer action codes](https://www.sqlite.org/c3ref/c_alter_table.html) for the full list. Registering or clearing an authorizer invalidates previously prepared statements.

### Extension Loading

SQLite supports loading extensions from shared libraries. Extension loading is disabled by default for security. `slight` provides a Linear `ExtensionLoadGuard` that requires extension loading to be properly disabled after use:

```mojo no_run
from slight.connection import Connection

def main() raises:
    var db = Connection.open_in_memory()

    # Enable extension loading — returns a guard
    var loading = db.enable_extension_loading()

    # Load an extension (entry point is auto-detected by default)
    try:
        db.load_extension("/path/to/extension.dylib")

        # Or specify an explicit entry point
        db.load_extension("/path/to/extension.dylib", "sqlite3_ext_init")
    finally:
        # MUST disable extension loading when done (required by @explicit_destroy)
        loading^.disable_extension_loading()
```

The `ExtensionLoadGuard` uses `@explicit_destroy` to enforce that you call `disable_extension_loading()` — the compiler will emit an error if you forget.

SQLite has no call to unload a single extension: whatever it registered stays available, and the library stays loaded, until the connection is closed. See [`examples/load_extension/`](examples/load_extension/) for a complete example with two minimal extensions, one in C and one in Mojo. It's a pixi project: from that directory, `pixi run build` builds the extensions and `pixi run run` builds them and runs the example.

### Writing Extensions

An extension can be written in Mojo too. Register what it adds on the `Connection` that `init_extension` provides, and export a C entry point that calls it:

```mojo snippet
from slight import Connection, Context
from slight.extension import ApiRoutinesPointer, ConnectionPointer, ErrorMessagePointer, init_extension
from std.ffi import c_int

def shout(ctx: Context) raises -> String:
    return ctx.get[String](0).upper()

def register(mut db: Connection) raises:
    db.create_scalar_function[shout]("shout", n_arg=1)

# SQLite derives this name from the file name: "shout.so" -> sqlite3_shout_init.
@export
def sqlite3_shout_init(
    db: ConnectionPointer, pz_err_msg: ErrorMessagePointer, api: ApiRoutinesPointer
) abi("C") -> c_int:
    return init_extension[register](db, pz_err_msg, api)
```

```bash
mojo build --emit shared-lib -D SQLITE_EXTENSION=shout shout.mojo -o shout.so  # shout.dylib on macOS
```

With `-D SQLITE_EXTENSION=<name>`, `slight` calls SQLite through the function table SQLite passes to the entry point instead of loading `libsqlite3`. The extension then works in any program that can load extensions, such as the `sqlite3` shell or Python, even if that program has its own copy of SQLite.

- Give each extension a different name. Two with the same name in one process would share a function table.
- The host needs SQLite 3.39 or later. With an older one, loading fails with an error.
- The `Connection` is borrowed: it's only for use inside `register`, and doesn't close the host's connection. In a callback, `Connection.unsafe_borrow(ctx.context_db_handle().value())` wraps the connection the function was called on.
- An error raised by `register` becomes the load error. What it registered before that stays registered.
- SQLite doesn't give extensions the session, pre-update hook, `config_log` or `enable_extension_loading` functions. They raise an error.
- One extension can't be used by two copies of SQLite in the same process: the second one gets an error when it loads it.
- The library needs the Mojo runtime (`libKGENCompilerRTShared` and the libraries it uses), and finds it at the path of the environment it was built in. To use it on another machine, the runtime has to be there too.

### Unlock Notification

When using SQLite's [shared-cache mode](https://www.sqlite.org/sharedcache.html), multiple connections access the same in-memory or file-based database through a shared cache. If one connection holds a write lock, another connection attempting to read or write receives `SQLITE_LOCKED`. The unlock-notify mechanism lets a blocked connection register a callback that fires when the lock holder finishes its transaction, so the blocked operation can be retried.

#### Checking for Shared-Cache Lock Contention

Use `Connection.is_locked` to determine whether a result code indicates shared-cache lock contention (as opposed to other lock types):

```mojo
from slight.connection import Connection
from slight.flags import OpenFlag
from slight.result import SqliteResult

def main() raises:
    var url = "file:my_shared_db?mode=memory&cache=shared"
    var flags = OpenFlag.READ_WRITE | OpenFlag.URI | OpenFlag.CREATE
    var db = Connection.open(url, flags)

    # is_locked returns True for SQLITE_LOCKED_SHAREDCACHE (262)
    print(db.is_locked(SqliteResult.LOCKED_SHAREDCACHE))  # True

    # Returns False for other result codes
    print(db.is_locked(SqliteResult.OK))    # False
    print(db.is_locked(SqliteResult.BUSY))  # False
```

#### Waiting for an Unlock Notification

Call `wait_for_unlock_notify` on a connection after it receives `SQLITE_LOCKED` in shared-cache mode. This registers an unlock-notify callback and blocks until the lock holder commits or rolls back:

```mojo
from slight.connection import Connection
from slight.flags import OpenFlag
from slight.result import SqliteResult
from slight.transaction import TransactionBehavior

def main() raises:
    var url = "file:unlock_demo?mode=memory&cache=shared"
    var flags = OpenFlag.READ_WRITE | OpenFlag.URI | OpenFlag.CREATE

    var db1 = Connection.open(url, flags)
    db1.execute_batch("CREATE TABLE items (value INTEGER)")

    var db2 = Connection.open(url, flags)

    # db1 acquires a write lock via an IMMEDIATE transaction
    var tx = db1.transaction(TransactionBehavior.immediate)
    tx.execute_batch("INSERT INTO items VALUES (42)")

    # db2 can check if it's locked and wait for the notification
    var rc = db2.wait_for_unlock_notify()
    if rc == SqliteResult.OK:
        print("Lock released, safe to retry")
    elif rc == SqliteResult.LOCKED:
        print("Deadlock detected, should roll back")

    tx.rollback()
```

> **Note:** `wait_for_unlock_notify` uses a `SpinWaiter` internally to block until the callback fires. If `sqlite3_unlock_notify` detects that blocking would cause a deadlock, it returns `SQLITE_LOCKED` immediately — in that case, the caller should roll back the current transaction.

### Serialization

SQLite can serialize a database into an in-memory byte buffer in the standard SQLite file format, and deserialize that buffer back into a connection. This is useful for snapshotting, copying, or transmitting an in-memory database (e.g. one created with `Connection.open_in_memory()`), since otherwise there is no file on disk to copy.

```mojo
from slight.connection import Connection

def main() raises:
    var db = Connection.open_in_memory()
    db.execute_batch("""
        CREATE TABLE users (id INTEGER PRIMARY KEY, name TEXT);
        INSERT INTO users VALUES (1, 'Alice');
        INSERT INTO users VALUES (2, 'Bob');
    """)

    # Serialize copies the database into an in-memory buffer.
    var data = db.serialize()

    # Deserialize loads that buffer into another connection, replacing its
    # current contents.
    var copy = Connection.open_in_memory()
    copy.deserialize(data.as_bytes())

    var stmt = copy.prepare("SELECT id, name FROM users ORDER BY id")
    for row in stmt.query():
        print(row.get[Int](0), ":", row.get[String](1))
```

Pass `read_only=True` to `deserialize` to load the buffer as a read-only database, rejecting any writes:

```mojo
from slight.connection import Connection

def main() raises:
    var db = Connection.open_in_memory()
    db.execute_batch("""
        CREATE TABLE users (id INTEGER PRIMARY KEY, name TEXT);
        INSERT INTO users VALUES (1, 'Alice');
    """)
    var data = db.serialize()

    var snapshot = Connection.open_in_memory()
    snapshot.deserialize(data.as_bytes(), read_only=True)

    try:
        _ = snapshot.execute("DELETE FROM users")
    except e:
        print("Write rejected:", e)  # attempt to write a readonly database
```

> **Note:** `serialize` returns a `SqliteMallocBuffer`, which frees its memory when it goes out of scope; `as_bytes()` gives a view of its contents. `deserialize` copies the bytes into memory owned by SQLite, so the source buffer can be released as soon as it returns. By default the deserialized database is writable and SQLite is allowed to grow the underlying buffer as it expands; with `read_only=True` it cannot be modified or resized.

### Interrupt

Call `interrupt` to cancel the longest-running query currently executing on a connection, causing it to abort at its earliest opportunity. This is typically called from a different thread than the one running the query (e.g. in response to a user cancel action):

```mojo
from slight.connection import Connection

def main() raises:
    var db = Connection.open_in_memory()

    # From another thread:
    db.interrupt()

    # is_interrupted() reports whether an interrupt is currently pending.
    print(db.is_interrupted())
```

> **Note:** It is not safe to call `interrupt` on a connection that is closed or might close before the call returns.

### Backup

SQLite's [online backup API](https://www.sqlite.org/backup.html) copies the contents of one database connection into another while the source remains usable. This is the primary way to back up or duplicate an in-memory database, since it has no file on disk to copy directly.

For the common case of copying an entire database in one call, use `backup_to`:

```mojo
from slight.connection import Connection

def main() raises:
    var source = Connection.open_in_memory()
    source.execute_batch("""
        CREATE TABLE users (id INTEGER PRIMARY KEY, name TEXT);
        INSERT INTO users VALUES (1, 'Alice');
        INSERT INTO users VALUES (2, 'Bob');
    """)

    var dest = Connection.open_in_memory()
    source.backup_to(dest)

    var stmt = dest.prepare("SELECT id, name FROM users ORDER BY id")
    for row in stmt.query():
        print(row.get[Int](0), ":", row.get[String](1))
```

For fine-grained control (e.g. copying a fixed number of pages at a time so the source connection remains responsive), use `backup` to get a `Backup` handle and step it manually:

```mojo
from slight.connection import Connection

def main() raises:
    var source = Connection.open_in_memory()
    source.execute_batch("CREATE TABLE t (value INTEGER)")

    var dest = Connection.open_in_memory()
    var backup = source.backup(dest)

    # Copy 5 pages at a time until the backup is complete.
    try:
        while backup.step(5):
            print("remaining pages:", backup.remaining(), "/", backup.page_count())
    finally:
        backup^.finish()
```

> **Note:** A `Backup` must be finished explicitly — the compiler enforces it, so forgetting `.finish()` is a compile error. Since `finish()` consumes the handle, wrap the copy loop in `try` / `finally` so it is released even if a step raises.

`Backup.run_to_completion(pages_per_step, pause_ms, progress)` runs that loop for you. It sleeps between steps, retries while either database is busy or locked, and calls `progress` with a `Progress` (`remaining`, `page_count`) after each step; raising from `progress` stops the backup. To copy to or from a file instead of another connection, use `backup_to_file` and `restore_from_file`:

```mojo
from slight import Connection
from slight.backup import Progress

def report(p: Progress) raises:
    print(p.page_count - p.remaining, "/", p.page_count)

def main() raises:
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE t (x); INSERT INTO t VALUES (1);")
    db.backup_to_file("snapshot.db", progress=report)

    var restored = Connection.open_in_memory()
    restored.restore_from_file("snapshot.db")
```

### Incremental BLOB I/O

Use `blob_open` to get a handle for reading or writing a BLOB value in chunks, rather than loading the entire value into memory. This is useful for large BLOBs.

```mojo
from slight.connection import Connection

def main() raises:
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE images (id INTEGER PRIMARY KEY, data BLOB)")
    var original: List[Byte] = [1, 2, 3, 4, 5, 6, 7, 8]
    _ = db.execute("INSERT INTO images (id, data) VALUES (1, ?1)", [original.copy()])

    var blob = db.blob_open("images", "data", 1)
    try:
        print("size:", len(blob))

        # Read the first 4 bytes.
        var chunk = blob.read(4, offset=0)
        print("first 4 bytes:", chunk[0], chunk[1], chunk[2], chunk[3])
    finally:
        blob^.close()
```

Open with `read_only=False` to write into the BLOB in place:

```mojo
from slight.connection import Connection

def main() raises:
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE images (id INTEGER PRIMARY KEY, data BLOB)")
    var original: List[Byte] = [1, 2, 3, 4, 5, 6, 7, 8]
    _ = db.execute("INSERT INTO images (id, data) VALUES (1, ?1)", [original.copy()])

    # `read_only` is a compile-time parameter; it defaults to False (writable).
    var blob = db.blob_open[read_only=False]("images", "data", 1)
    var patch: List[Byte] = [9, 9, 9]
    try:
        blob.write(Span(patch), offset=2)
    finally:
        blob^.close()
```

> **Note:** A `Blob` must be closed explicitly — the compiler enforces it, so forgetting `.close()` is a compile error rather than a leak. Because `close()` consumes the `Blob`, wrap the body in `try` / `finally` so the handle is still released if an operation raises. Writing requires the BLOB to have been opened with `read_only=False`, which is a compile-time parameter (`blob_open[read_only=False](...)`).

### WAL Checkpointing

When a database is in [write-ahead-log (WAL) mode](https://www.sqlite.org/wal.html), changes accumulate in a separate WAL file until they are checkpointed back into the main database file. Checkpoints normally happen automatically, but `wal_checkpoint` and `wal_checkpoint_v2` allow triggering one manually:

```mojo
from slight.connection import Connection

def main() raises:
    var db = Connection.open("my.db")
    db.execute_batch("PRAGMA journal_mode=WAL")
    db.execute_batch("CREATE TABLE t (value INTEGER)")
    _ = db.execute("INSERT INTO t (value) VALUES (?1)", (1,))

    # Passive checkpoint using SQLite's default mode.
    db.wal_checkpoint()
```

`wal_checkpoint_v2` additionally accepts a `CheckpointMode` and reports how many frames were in the WAL log and how many were checkpointed:

```mojo
from std import tempfile
from std.pathlib import Path
from slight.checkpoint import CheckpointMode
from slight.connection import Connection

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

`CheckpointMode` has four cases: `passive` (the default, non-blocking), `full`, `restart`, and `truncate` (each progressively more aggressive about blocking writers/readers and truncating the WAL file — see the [SQLite documentation](https://www.sqlite.org/c3ref/wal_checkpoint_v2.html) for details).

> **Note:** WAL mode requires a real file on disk; it does not apply to in-memory databases (`Connection.open_in_memory()`).

### Introspection and Low-level Controls

```mojo
from slight import Connection, DbConfig, TransactionState, version
from slight.hooks import Wal
from slight.checkpoint import CheckpointMode

def checkpoint_after_commit(mut wal: Wal) raises:
    if wal.pages > 1000:
        _ = wal.checkpoint(CheckpointMode.passive)

def main() raises:
    var db = Connection.open_in_memory()
    print(version())  # The libsqlite3 actually loaded, e.g. 3.55.0

    # Connection options, including ones with no PRAGMA equivalent.
    _ = db.set_db_config(DbConfig.ENABLE_FKEY, True)
    _ = db.set_db_config(DbConfig.DEFENSIVE, True)

    db.execute_batch("CREATE TABLE users (id INTEGER PRIMARY KEY, name VARCHAR(20))")
    var stmt = db.prepare("SELECT name AS who, count(*) FROM users WHERE id = :id")
    print(stmt.parameter_name(1).value())   # :id
    print(stmt.column_decltype(0).value())  # VARCHAR(20)
    print(stmt.column_source(0).value())    # ColumnSource(database=main, table=users, column=name)

    print(db.transaction_state() == TransactionState.none)  # True
    print(db.db_name(0).value(), db.is_read_only())          # main False

    db.register_wal_hook(checkpoint_after_commit)  # Replaces automatic checkpointing.
```

Also on `Connection`:

- `file(db_name)` returns file-level controls: `data_version()` (changes on every write, to
  invalidate caches), `persist_wal`/`set_persist_wal`, `has_moved`, `set_chunk_size`,
  `set_size_hint`, `reserve_bytes`/`set_reserve_bytes`, `powersafe_overwrite`/`set_powersafe_overwrite`,
  `mmap_size`/`set_mmap_size`, and `size_limit`/`set_size_limit` for a `memdb` database.
- `set_collation_needed(fn)` defines collations the first time a statement uses one;
  the callback registers it with `CollationNeeded.create_collation`.
- `release_memory()` and `cache_flush()`.
- `set_transaction_behavior(TransactionBehavior.immediate)` changes what `transaction()` uses by default.
- `set_errmsg(code, message)` sets the error a caller will see, and `set_client_data(name, value)` /
  `unsafe_client_data[T](name)` / `remove_client_data(name)` store values on the connection that it
  destroys when they're replaced or it closes.

`Connection.open(path, vfs="unix-dotfile")` picks a VFS. When a statement doesn't compile and
SQLite knows where, preparing it raises `PrepareError.sql_input` with the message, the SQL and
the byte `offset` of the offending token, e.g. offset 7 for `SELECT nope FROM t`.

`Context.get[T](i)` converts a function argument like `Row.get[T]` does, e.g. `ctx.get[Optional[Int]](0)`;
`FilterArgs` and `UpdateArgs` in virtual tables have the same `get[T]`.

`slight.load_extension.register_auto_extension(entry_point)` runs a C-ABI extension entry point
on every connection opened afterwards in the process (`cancel_auto_extension` and
`reset_auto_extension` undo it).

### generate_series

`slight.vtab.series` provides `generate_series`, the table-valued function from SQLite's `series.c`
extension (the `sqlite3` shell has it built in, but the library does not):

```mojo
from slight.connection import Connection
from slight.vtab.series import load_module

def main() raises:
    var db = Connection.open_in_memory()
    load_module(db)

    var stmt = db.prepare("SELECT group_concat(value) FROM generate_series(10, 1, -3)")
    print(stmt.one_column[String]())  # 10,7,4,1

    # Pair it with another table, e.g. to expand counts into rows.
    db.execute_batch("CREATE TABLE t (n INTEGER); INSERT INTO t VALUES (2), (3);")
    var rows = db.prepare("SELECT t.n, s.value FROM t, generate_series(1, t.n) s")
    for row in rows.query():
        print(row.get[Int](0), row.get[Int](1))
```

The arguments are `start`, `stop` (default 4294967295) and `step` (default 1). A negative step counts
down from `start`, a NULL argument yields no rows, and `ORDER BY value` is satisfied without a sort.

### Array Parameters (rarray)

SQLite can't bind a list to a single `?`. `slight.vtab.array` provides `rarray`, the counterpart of
SQLite's `carray` extension: bind a `ValueArray` (a shared, reference-counted `List[Value]`) and read it
back as rows, e.g. for `IN`:

```mojo
from slight.connection import Connection
from slight.types import ValueArray, Value
from slight.vtab.array import load_module

def main() raises:
    var db = Connection.open_in_memory()
    load_module(db)
    db.execute_batch(
        "CREATE TABLE users (id INTEGER PRIMARY KEY, name TEXT);"
        "INSERT INTO users VALUES (1, 'ann'), (2, 'bob'), (3, 'cat');"
    )

    var ids = ValueArray([Value.integer(1), Value.integer(3)])
    var stmt = db.prepare("SELECT name FROM users WHERE id IN rarray(?1) ORDER BY id")
    for row in stmt.query([ids]):
        print(row.get[String](0))  # ann, cat
```

The array is passed by reference through SQLite's
[pointer-passing interface](https://www.sqlite.org/bindptr.html), so its values aren't copied, and
SQLite drops its reference when the parameter is rebound or cleared, or the statement is finalized.
Outside `rarray(...)` a bound `ValueArray` reads as NULL. A scalar function can also return a `ValueArray` to
feed `rarray(my_function(...))`.

`ValueArray` is built on `PointerRef`, which any type can use to pass itself through SQL: return
`PointerRef[ref_origin].to(self, "my_type".as_c_string_span())` from `to_sql`, and read it back
with `FilterArgs.pointer[MyType](...)` in a virtual table or `Context.get_pointer[MyType](...)` in a
function. A copy is boxed only when SQLite takes the pointer, so an output that is never bound can't
leak.

Writing your own virtual table? `slight.vtab` provides `IndexInfo` and `FilterArgs`, safe views over
what SQLite passes to xBestIndex and xFilter. As in rusqlite 0.43, an xBestIndex callback returns
`True` to accept the plan or `False` to reject it (for example when the arguments aren't available
yet in that join order), and SQLite tries another. Pass `eponymous_only=True` to
`Connection.create_module` for a module that should only be usable as a table-valued function. See
[slight/vtab/series.mojo](slight/vtab/series.mojo) for a complete example.

`IndexInfo.set_idx_str(s)` passes a string describing the plan to xFilter (as `idx_str`), and
`set_scan_unique()` tells SQLite the plan returns at most one row. A table declared `WITHOUT ROWID`
works too: its `UpdateArgs` carry primary keys where other tables have rowids.

`IndexInfo` also exposes SQLite 3.38's planning helpers:

- `distinct()` returns a `DistinctMode` (`ordered`, `grouped`, `distinct`, `distinct_ordered`) saying
  how strictly a consumed `ORDER BY` has to be honoured.
- `rhs_value(i)` returns a constraint's right-hand side when it's a constant known while planning.
- `is_in_constraint(i)` and `set_in_constraint(i)` ask for a whole `IN (...)` list in one xFilter call
  instead of one call per value. Give the constraint an argv index, then read the list in xFilter with
  `FilterArgs.in_values(n)`:

```mojo snippet
var values = args.in_values(0)
while True:
    var value = values.next()  # A ValueRef, or None after the last one.
    if not value:
        break
    ...
```

### Writable Virtual Tables

`Connection.create_update_module` registers a virtual table that supports INSERT, UPDATE and
DELETE. It takes the same callbacks as `create_module`, plus one each for a delete, an insert
(returning the new rowid) and an update, each given an `UpdateArgs` in SQLite's xUpdate layout.
Optional callbacks cover `CREATE VIRTUAL TABLE` (`create_fn`, when it should differ from
`connect_fn`), `DROP TABLE` (`destroy_fn`) and transactions (`begin_fn`, `sync_fn`, `commit_fn`,
`rollback_fn`). Raising from a callback fails the statement with the raised message.

```mojo snippet
def _update(vtab: MutExternalPointer[MyTable], args: UpdateArgs) raises:
    # args[0] is the old rowid, args[1] the new one, args[2:] the columns.
    var i = vtab[].find(args.int64(0))
    if not args.no_change(2):  # A column the UPDATE leaves alone arrives flagged, not as its value.
        vtab[].names[i] = String(args.get_ref(2).unsafe_as_string_span())
    if args.on_conflict() == ConflictMode.replace:
        ...

db.create_update_module[
    _connect, _best_index, _open, _filter, _next, _eof, _column, _rowid,
    _delete, _insert, _update,
    begin_fn=_begin, commit_fn=_commit, rollback_fn=_rollback,
]("my_table")
db.execute_batch("CREATE VIRTUAL TABLE t USING my_table")
```

In xColumn, `Context.no_change()` says SQLite only needs the column for an UPDATE that doesn't
change it, so it can skip setting a value. Writable modules aren't eponymous: a table has to be
created with `CREATE VIRTUAL TABLE` before use.

`slight.vtab.vtablog` is a complete example, ported from SQLite's `vtablog.c`. It prints every call
SQLite makes, which helps when working out how SQLite drives a virtual table:

```mojo
from slight.connection import Connection
from slight.vtab import vtablog

def main() raises:
    var db = Connection.open_in_memory()
    vtablog.load_module(db)
    db.execute_batch("CREATE VIRTUAL TABLE temp.log USING vtablog(schema='CREATE TABLE x(a, b, c)', rows=3)")
    db.execute_batch("UPDATE log SET b = 'new' WHERE a = 'a1'")
    # VTabLog::begin(tab=log) ... VTabLog::update(tab=log, on_conflict=abort, [1, 1, <no change>, new, <no change>]) ...
```

### Cached Statements

`prepare_cached` works like `prepare`, but keeps the compiled statement around for reuse. When the
statement is dropped it is reset, its bindings are cleared, and it goes back into a small
least-recently-used cache on the connection, keyed by its SQL text. The next `prepare_cached` of the
same SQL skips compiling it again, which pays off for SQL that runs in a loop:

```mojo
from slight.connection import Connection

def main() raises:
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE t (value INTEGER)")
    for i in range(100):
        var stmt = db.prepare_cached("INSERT INTO t (value) VALUES (?1)")
        _ = stmt.execute((i,))
```

The cache holds 16 statements by default; change that with `set_prepared_statement_cache_capacity`
(0 disables caching) and empty it with `flush_prepared_statement_cache`. Call `stmt^.discard()` to
finalize a cached statement instead of returning it to the cache.

### Statement Status Counters

SQLite tracks per-statement counters describing how a prepared statement actually
executed — how many virtual-machine steps it took, whether it had to sort, how
many times it ran. `get_status` reads a counter without disturbing it, and
`get_status(..., reset=True)` reads it and clears it back to zero:

```mojo
from slight.connection import Connection
from slight.trace import StatementStatus

def main() raises:
    var db = Connection.open_in_memory()
    db.execute_batch("""
        CREATE TABLE t (value INTEGER);
        INSERT INTO t VALUES (3), (1), (2);
    """)

    var stmt = db.prepare("SELECT value FROM t ORDER BY value")
    while stmt.step():
        pass

    print("runs:      ", stmt.get_status(StatementStatus.RUN))
    print("vm steps:  ", stmt.get_status(StatementStatus.VM_STEP))
    print("sorts:     ", stmt.get_status(StatementStatus.SORT))
    print("full scans:", stmt.get_status(StatementStatus.FULLSCAN_STEP))

    # Read-and-clear, so the next measurement starts from zero.
    _ = stmt.get_status(StatementStatus.VM_STEP, reset=True)
```

Counters accumulate across executions rather than resetting per run, so a
statement executed twice reports `RUN == 2`. `StatementStatus` covers
`FULLSCAN_STEP`, `SORT`, `AUTOINDEX`, `VM_STEP`, `REPREPARE`, `RUN`,
`FILTER_MISS`, `FILTER_HIT`, and `MEMUSED`; see the
[SQLite documentation](https://www.sqlite.org/c3ref/c_stmtstatus_counter.html)
for what each one measures.

## Supported Types

### Reading from SQL (FromSQL)

| SQLite Type | Mojo Type |
| ------------- | ----------- |
| INTEGER | `Int`, `Int8`, `Int16`, `Int32`, `Int64`, `UInt`, `UInt8`, `UInt16`, `UInt32`, `UInt64`, `Int256`, `UInt256`, `Codepoint` |
| REAL | `Float16`, `Float32`, `Float64`, and `Scalar` of `bfloat16` and the 8-bit float dtypes |
| TEXT | `String` |
| INTEGER (0/1) | `Bool` |
| BLOB | `List[Byte]` |
| TEXT holding a JSON array | `List[T]` and `Array[T, N]` for any other `T` in this table; `Set`, `Deque`, `LinkedList` and `Tuple`; `SIMD[dtype, N]` for `N > 1` and any `dtype` but `uint8` and the 128-bit integers |
| TEXT holding a JSON object | `Dict`, `Counter` |
| BLOB of exactly `N` bytes | `Array[Byte, N]`, `SIMD[DType.uint8, N]` for `N > 1` |
| 16-byte BLOB or INTEGER | `Int128`, `UInt128` |
| Any | `Value`, an owned copy that keeps the column's storage class |
| Whatever `T` reads | `OwnedPointer[T]`, `ArcPointer[T]` |
| NULL | `None` |
| NULLABLE COLUMN | `Optional[T]` where `T` refers to the sqlite to mojo type mappings above |

### Writing to SQL (ToSQL)

| Mojo Type | SQLite Type |
| ----------- | ------------- |
| `Int`, `Int8`, `Int16`, `Int32`, `Int64` | INTEGER |
| `UInt`, `UInt8`, `UInt16`, `UInt32`, `UInt64` | INTEGER |
| `Float16`, `Float32`, `Float64` | REAL |
| `String`, `StringLiteral`, `StringSpan` | TEXT |
| `Bool` | INTEGER (0/1) |
| `List[Byte]`, `Span[Byte]` | BLOB |
| `Int128`, `UInt128` | BLOB (16 bytes) |
| `SIMD[DType.uint8, N]` for `N > 1` | BLOB (`N` bytes) |
| `SIMD[dtype, N]` for `N > 1` and any other `dtype` but the 128-bit integers | TEXT holding a JSON array |
| `None` | NULL |
| `Optional[T]` | NULLABLE COLUMN refers to the sqlite to mojo type mappings above |

#### 128-bit integers

SQLite's INTEGER is 64 bits, so `Int128` and `UInt128` are always stored as a 16-byte BLOB, most
significant byte first, with the sign bit flipped for `Int128` — even a small value like 5. SQLite
compares BLOBs byte by byte, so `ORDER BY`, comparisons and indexes on the column follow numeric
order. `Int128` uses the same bytes as rusqlite's `i128_blob` feature, so either library reads what
the other wrote. Reading also accepts an INTEGER, widening it; bind an `Int64` instead if you want
the column to hold INTEGERs.

```mojo
from slight import Connection

def main() raises:
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE balances (amount BLOB)")
    _ = db.execute("INSERT INTO balances VALUES (?)", (Int128.max,))
    var stmt = db.prepare("SELECT amount FROM balances ORDER BY amount")
    for row in stmt.query():
        print(row.get[Int128](0))
```

#### SIMD vectors

A SIMD vector with more than one lane works like an `Array`. Passed as `params` itself, each lane is
bound to its own parameter. Inside a tuple or list it is a single value, in the format shown in the
table above, and reads back as the same type. NaN is written as `null`, which can't be read back into
a lane.

```mojo
from slight import Connection

def main() raises:
    var db = Connection.open_in_memory()
    var point = SIMD[DType.float32, 2](0.5, 1.5)

    # One lane per parameter.
    db.execute_batch("CREATE TABLE points (x REAL, y REAL)")
    _ = db.execute("INSERT INTO points VALUES (?, ?)", point)

    # One value, stored as the JSON array [0.5,1.5].
    db.execute_batch("CREATE TABLE shapes (id INTEGER, center TEXT)")
    _ = db.execute("INSERT INTO shapes VALUES (?, ?)", (1, point))
    var stmt = db.prepare("SELECT center FROM shapes")
    for row in stmt.query():
        print(row.get[SIMD[DType.float32, 2]](0))
```

#### Implementing `ToSQL` for your own types

`to_sql` returns a `ToSQLOutput`, which is either a **borrowed** `ValueRef` or an
**owned** `Value`. Return a `ValueRef` when the SQL representation already exists
in memory (the bytes of a `String`, the elements of a `List[Byte]`, a scalar), so
nothing is allocated. Return a `Value` when the representation has to be
*computed* and therefore has nowhere to be borrowed from — a date formatted as
ISO text, a UUID, an enum rendered as a string. Both convert to `ToSQLOutput`
implicitly, so `to_sql` can return either one directly. `ToSQLOutput` is a union,
so code that reads one uses `match output:` with `case .borrowed(value_ref):` and
`case .owned(value):`:

```mojo
from slight.connection import Connection
from slight.types import Value
from slight.types.to_sql import ToSQL, ToSQLError, ToSQLOutput

@fieldwise_init
struct Date(Movable, ToSQL):
    var year: Int
    var month: Int
    var day: Int

    def to_sql[ref_origin: ImmOrigin, //](ref[ref_origin] self) raises ToSQLError -> ToSQLOutput[ref_origin]:
        # The ISO string exists nowhere in `self`, so it must be owned.
        return Value.text(String(self.year, "-", self.month, "-", self.day))

def main() raises:
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE events (occurred_on TEXT)")
    _ = db.execute("INSERT INTO events VALUES (?1)", (Date(2026, 8, 11),))
    print(db.one_column[String]("SELECT occurred_on FROM events"))
```

#### Storing a value as JSON

Wrap a value in `AsJSON` to store it as JSON text, and read the column as `AsJSON[T]` to parse it
back. It works for structs that don't implement `ToSQL` or `FromSQL`:

```mojo
from slight import AsJSON, Connection

@fieldwise_init
struct Settings(Copyable, Defaultable):
    var theme: String
    var font_size: Int

    def __init__(out self):
        self.theme = "light"
        self.font_size = 12

def main() raises:
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE users (settings TEXT)")
    _ = db.execute("INSERT INTO users VALUES (?1)", (AsJSON(Settings("dark", 14)),))

    # SQLite's JSON functions work on the column.
    print(db.one_column[String]("SELECT settings ->> 'theme' FROM users"))

    var settings = db.one_column[AsJSON[Settings]]("SELECT settings FROM users").into_inner()
    print(settings.font_size)
```

- [emberjson](https://github.com/bgreni/EmberJson) does the conversion, so its rules apply to
  everything inside: `AsJSON([True])` stores `[true]`, while binding the list itself stores `[1]`.
- To be read back, a struct that has fields with destructors, such as a `String`, must be `Defaultable`.
- For a column that can be NULL, read an `Optional[AsJSON[T]]`.

### Parameter Binding (Params)

For parameter binding, **only Tuples support heterogeneous types**. Lists and Dicts require all parameters to be of the same type, because we do not have Trait objects yet. For positional parameters, I recommend using Tuple or Array over List, as their size is known at compile time. That enables loop unrolling or just compiling out branches entirely if no parameters are passed like `params=[]` or `params=()`.

| Mojo Type | Binding Style | Heterogeneous Supported? |
| ----------- | --------------- | ------------------------- |
| `Tuple` | Positional parameters (`?1`, `?2`, etc.) | Yes |
| `List` | Positional parameters (`?1`, `?2`, etc.) | No |
| `Array` | Positional parameters (`?1`, `?2`, etc.) | No |
| `Dict` | Named parameters (`:name`, `@name`, `$name` ) | No |
| `Optional` | One positional parameter, NULL if empty | No |
| Any other iterable of `ToSQL` values | Positional parameters (`?1`, `?2`, etc.) | No |

A type that doesn't implement `Params` can still be passed if it conforms to `Iterable`, or to both `IterableOwned` and `Copyable`, and its elements conform to `ToSQL`. That covers `Set`, `Deque`, `LinkedList`, `Span`, `range`, `Dict.values()`, `map` and your own iterables:

```mojo
from slight import Connection

def main() raises:
    var db = Connection.open_in_memory()
    var scores: Dict[String, Int] = {"a": 1, "b": 2}
    print(db.one_column[Int]("SELECT ?1 + ?2", scores.values()))  # 3
    print(db.one_column[Int]("SELECT ?1 + ?2 + ?3", range(3)))  # 3
```

- Elements are bound in iteration order. Yielding too many or too few raises `InvalidParameterCountError`.
- If the type also implements `Params`, that is used instead.
- An `IterableOwned` that isn't `Iterable` is copied, because iterating over it consumes it.
- A `Dict` must have a value for every parameter. Leaving one out raises a `BindIndexError` that names it; to bind NULL, give it an empty `Optional`.
- An `Optional` is always one parameter, even though it is iterable: an empty one binds NULL. A bare `None` doesn't compile; use `(None,)`.

## More Examples

For more detailed examples, see the `examples/` directory:

- `01_execute.mojo` - Basic execution and querying
- `02_execute_batch.mojo` - Batch execution of multiple statements
- `03_query_and_transform.mojo` - Row transformation and mapping
- `04_transactions.mojo` - Transactions and savepoints
- `05_scalar_functions.mojo` - Custom scalar SQL functions
- `06_aggregate_functions.mojo` - Custom aggregate SQL functions
- `07_window_functions.mojo` - Custom window SQL functions
- `08_serialize.mojo` - Serializing and deserializing databases
- `09_error_log.mojo` - Receiving and writing SQLite's error log
- `10_cursor.mojo` - Stepping through a query with the experimental `Cursor`
- `11_json.mojo` - Storing lists, dicts and structs as JSON, and querying them with SQLite's JSON functions
- `12_insert.mojo` - Inserting one row, many rows from structs, and rows that may already exist
- `load_extension/` - Building, loading, using, and releasing small extensions written in C and Mojo (a pixi project: `pixi run run` from that directory)
- `libsql/` - Running slight on [libSQL](https://github.com/tursodatabase/libsql), Turso's fork of SQLite, and using its vector search (a pixi project: `pixi run run` from that directory)

## Attributions

This project was heavily inspired by:

- The [rusqlite](https://github.com/rusqlite/rusqlite) Rust crate.

And took notes from:

- The [Mojo DuckDB](https://github.com/sbrunk/duckdb.mojo) package.

## TODO

- Support features for different compilation options.
- Add subtype support for UDF results.
- Made `Row.get` more flexible and ergonomic by allowing users to specify the column using any type that implements a `RowIndex` trait, which would include both `UInt/Int` for positional access and `String` for named access. But instead of checking for types that implement `RowIndex` and `FromSQL` at compilation time, I want to enforce these constraints via the type checker by using trait parameters. This would make the API safer and more user-friendly, as users would get immediate feedback if they try to use unsupported types for column access or retrieval. However, extensions are not fully baked yet and exposing them to users is a worse developer experience than just doing runtime checks and leaving the `get` function signature a bit more vague. I have left this as a TODO for now. Once the extension system is more ergonomic and less buggy, I can re-enable this feature and provide a much better API for column access in `Row.get`.
- Same goes for parameter binding. Any type that implements a `Params` trait can be used as parameters for queries, but currently this is not enforced by the type checker. For now, functions accept `AnyType` for parameters and we perform a comptime assert to check if the provided type conforms to the `Params` trait or is an iterable of `ToSQL` values, which is a bit clunky. Ideally, we would want to enforce this constraint directly in the function signature, but due to limitations in the current trait system and extension system, this is not possible without causing issues for users who just want to use simple tuples or lists for parameters. Once the trait and extension systems are more robust, I can re-enable this feature and provide a much cleaner API for parameter binding.
- The binding layers now thread real origins through `sqlite3*`, `sqlite3_stmt*`, and `sqlite3_context*` arguments (immutable for read-only calls, mutable for the rest) instead of the blanket untracked origin they used before. The remaining known gap is that column accessors (`_unsafe_column_text`, `_unsafe_column_blob`, `Row.get_ref`) can only be bounded by the *statement*, while SQLite actually invalidates those pointers on the next `step`/`reset`/`finalize`. That bound is not expressible today, and Mojo does not yet enforce borrow exclusivity, so those accessors carry an `unsafe_` prefix and copy-before-you-step is the caller's responsibility. Revisit once origins can express it.
- I would like `RowTransformFn` to be properly parametrized on the connection and statement origins for `Row`, but I can't get partial parameter binding working for `Connection` functions. Maybe I'll revisit that one day.
- Improve CSV Reader logic.
- Avoid looking up the loaded library on every C call. With dynamic loading, `sqlite()` finds the process-global function table each time, which costs about 8ns per call: roughly a third of the time to scan a row, or half with `OpenFlag.NO_MUTEX`. Keeping a pointer to the table in each statement and connection and passing it to every `sqlite3_*` wrapper removes that cost, but it was too clunky. Revisit if Mojo gains cheap global variables, or another way to make `sqlite()` itself fast. Static linking doesn't have this cost.
- Replace `CFunctionPointer` (`slight/sqlite3/types.mojo`) once Mojo has a nullable function type the size of a C function pointer. `Optional` of a plain function type is wider, so every callback that may be NULL is wrapped in it, both in `sqlite3_module` and as an argument to the `sqlite3_*` functions. The wrapper relies on `std.utils._nicheable`, a private module that a Mojo release could rename or change. Modular is planning C FFI improvements for 2027; revisit then.
- `Transaction.prepare`/`Savepoint.prepare` are intentionally not forwarded to the underlying `Connection.prepare` (unlike `execute`, `execute_batch`, `one_row`, `maybe_one_row`, `one_column`, `last_insert_row_id`, `changes`, which are). `Connection.prepare`'s return type is `Statement[origin_of(self)]`, and when called through `self.conn[]` inside a thin wrapper, the compiler treats the resulting origin as a distinct derived origin (`origin_of(conn_origin)`) rather than `Self.conn_origin` itself, so no return-type annotation I tried satisfied the borrow checker. Use `tx.conn[].prepare(...)` / `sp.conn[].prepare(...)` for now.
- `Connection` and `Statement` now take `mut self` for anything that mutates the underlying handle (preparing, binding, stepping, registering callbacks) and plain `self` for read-only queries. This is why `prepare`, `execute`, and `query` need a `var db`/`var stmt` binding rather than a temporary.
