# slight

`slight` lets Mojo programs use SQLite databases. It wraps the SQLite3 C library, converts values between SQL and Mojo types, and can read rows straight into your structs.

![Mojo Version](https://img.shields.io/badge/Mojo%F0%9F%94%A5-1.3.0-orange)
![Build Status](https://github.com/thatstoasty/slight/actions/workflows/build.yml/badge.svg)
![Test Status](https://github.com/thatstoasty/slight/actions/workflows/test.yml/badge.svg)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://opensource.org/licenses/MIT)

```mojo
from slight import Connection

struct User:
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

- **Queries:** [prepared](#querying-data) and [cached](#cached-statements) statements, positional and named [parameters](#using-parameters), and [rows read into structs](#transforming-rows)
- **Transactions:** [transactions](#transactions) and nested [savepoints](#savepoints) that roll back when a block raises
- **SQL extensions in Mojo:** [scalar](https://github.com/thatstoasty/slight/blob/main/docs/extending-sql.md#scalar-functions), [aggregate](https://github.com/thatstoasty/slight/blob/main/docs/extending-sql.md#aggregate-functions) and [window](https://github.com/thatstoasty/slight/blob/main/docs/extending-sql.md#window-functions) functions, [collations](https://github.com/thatstoasty/slight/blob/main/docs/extending-sql.md#custom-collations), [virtual tables](https://github.com/thatstoasty/slight/blob/main/docs/extending-sql.md#virtual-tables) and [loadable extensions](https://github.com/thatstoasty/slight/blob/main/docs/extending-sql.md#writing-extensions)
- **Copying and streaming data:** [online backup](https://github.com/thatstoasty/slight/blob/main/docs/moving-data.md#backup), [serialization](https://github.com/thatstoasty/slight/blob/main/docs/moving-data.md#serialization), [incremental BLOB I/O](https://github.com/thatstoasty/slight/blob/main/docs/moving-data.md#incremental-blob-io) and [changesets](https://github.com/thatstoasty/slight/blob/main/docs/moving-data.md#sessions-and-changesets)
- **Locking and concurrency:** [busy handlers](https://github.com/thatstoasty/slight/blob/main/docs/operations.md#busy-handlers), [WAL checkpoints](https://github.com/thatstoasty/slight/blob/main/docs/operations.md#wal-checkpointing), [interrupts](https://github.com/thatstoasty/slight/blob/main/docs/operations.md#interrupt) and [unlock notification](https://github.com/thatstoasty/slight/blob/main/docs/operations.md#unlock-notification)
- **Monitoring and control:** [tracing](https://github.com/thatstoasty/slight/blob/main/docs/operations.md#tracing), the [error log](https://github.com/thatstoasty/slight/blob/main/docs/operations.md#error-log), [hooks](https://github.com/thatstoasty/slight/blob/main/docs/operations.md#commit-rollback-and-update-hooks), an [authorizer](https://github.com/thatstoasty/slight/blob/main/docs/operations.md#authorizer) and [runtime limits](https://github.com/thatstoasty/slight/blob/main/docs/operations.md#runtime-limits)

## Installation

Add these channels to your [pixi](https://pixi.sh) project, in this order. Skip any that it already has:

```bash
pixi workspace channel add conda-forge
pixi workspace channel add https://conda.modular.com/max
pixi workspace channel add https://forge.mojolang.org
```

> **Note:** `conda-forge` must come before `https://forge.mojolang.org`, which also has an unrelated package named `sqlite`. Pixi takes a package from the first channel that has it, so with the wrong order it can't install `slight`.

Then install `slight`:

```bash
pixi add slight
```

`slight` loads the SQLite library that pixi installs with it, so programs you start with `pixi run` need no other setup. To use another library or link SQLite statically, see [Loading and Linking SQLite](https://github.com/thatstoasty/slight/blob/main/docs/linking-sqlite.md).

### Building from Source

To build `slight` from source instead, add the same channels and turn on pixi's `pixi-build` preview feature:

```bash
pixi workspace preview add pixi-build
```

Then add `slight` from the Git repository:

```bash
pixi add slight --git https://github.com/thatstoasty/slight.git --tag v0.8.0
```

Or add it from a local clone:

```bash
git clone https://github.com/thatstoasty/slight.git
pixi add slight --path ./slight
```

## Quick Start

### Opening a Connection

```mojo
from slight import Connection

def main() raises:
    # Open an in-memory database
    var memory_db = Connection.open_in_memory()

    # Or open a file-based database
    var file_db = Connection.open("my_database.db")
```

### Creating Tables and Inserting Data

```mojo
from slight import Connection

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

To insert values from your program, pass them as [parameters](#using-parameters). [`examples/12_insert.mojo`](examples/12_insert.mojo) shows how to insert many rows, get their IDs and handle rows that already exist.

### Querying Data

```mojo
from slight import Connection

def main() raises:
    var db = Connection.open_in_memory()
    db.execute_batch("""
        CREATE TABLE users (id INTEGER PRIMARY KEY, name TEXT, age INTEGER);
        INSERT INTO users VALUES (1, 'Alice', 30);
        INSERT INTO users VALUES (2, 'Bob', 25);
    """)

    # Prepare and execute a query
    var stmt = db.prepare("SELECT * FROM users")
    var rows = stmt.query()
    for row in rows:
        print("ID:", row.get[Int](0))
        print("Name:", row.get[String](1))
        print("Age:", row.get[Int](2))

    # Raise the error that ended the loop early, if there was one.
    rows.raise_if_error()
```

> **Note:** Call `raise_if_error()` after a `for` loop over rows, or you may mistake part of the results for all of them. A `for` loop can't raise an error from its iterator. If SQLite fails partway through, or a row can't be converted, the loop stops as if there were no more rows.
>
> To make the call, loop over a named variable, as above. This also applies to `stmt.query[T]()` and `stmt.query(transform)`. Other examples in this README and the guides leave it out to stay short.

### Using Parameters

```mojo
from slight import Connection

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

The number of values must match the number of parameters. See [Parameter Binding](https://github.com/thatstoasty/slight/blob/main/docs/types-and-parameters.md#parameter-binding-params) for everything `params` accepts.

### Transactions

```mojo
from slight import Connection, TransactionBehavior

def main() raises:
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE accounts (name TEXT, balance REAL)")

    # Everything `db` runs in the block is part of the transaction.
    # The block commits when it ends, and rolls back if it raises.
    with db.transaction():
        _ = db.execute("INSERT INTO accounts VALUES (?1, ?2)", ("Alice", 1000.0))
        _ = db.execute("INSERT INTO accounts VALUES (?1, ?2)", ("Bob", 500.0))

    # Transaction with specific behavior
    with db.transaction(TransactionBehavior.immediate):
        _ = db.execute("UPDATE accounts SET balance = balance - 100 WHERE name = 'Alice'")
        _ = db.execute("UPDATE accounts SET balance = balance + 100 WHERE name = 'Bob'")

    # Call `tx.rollback()` to end a transaction without saving anything
    with db.transaction() as tx:
        _ = db.execute("DELETE FROM accounts")
        tx.rollback()
```

Prefer a `with` block for transactions:

- It commits when the block ends, including by `return` or `break`.
- If the block raises, it rolls back and the error continues to the caller.
- If the commit fails, it rolls back and raises the commit's error.

Without `with`, call `commit()` yourself. Mojo drops `tx` after its last use, and dropping a transaction that isn't committed rolls it back. Later statements then run outside the transaction and take effect immediately.

In a function that returns a value, Mojo requires a `return` after the `with` block, even if the block always returns. Mojo assumes that a `with` block can swallow errors, but this one never does.

## Using a Connection

### Transforming Rows

```mojo
from slight import Connection, Row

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

`query[T]()` and `one_row[T]()` fill each field of the struct from the column with the same name:

- Case and column order don't matter.
- The query must return exactly one column per field. Name expressions with `AS`, for example `count(*) AS total`. A field without a column raises a `RowTransformError`.
- Every field must implement `FromSQL`. The struct doesn't need a default constructor.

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

#### Reading a Single Row

These methods run a query and return one result. They differ when the query returns no rows, or more than one:

| Method | Returns | No rows | More than one row |
| -------- | --------- | --------- | ------------------- |
| `one_row[T](sql, params)` | The row as a struct, or its only column as a value | Raises `QueryError` | Raises `QueryError` |
| `one_row(sql, transform, params)` | The result of `transform` | Raises `QueryError` | Raises `QueryError` |
| `maybe_one_row(sql, transform, params)` | An `Optional` of the result of `transform` | Returns an empty `Optional` | Returns the first row |
| `one_column[T](sql, params)` | The first column as a value | Raises `QueryError` | Returns the first row |

Use `one_row` when more than one row would be a mistake, because it is the only one that checks. `Statement` has the same methods without the `sql` argument.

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

Methods that can only fail in one way raise the group directly:

- `prepare()` raises `PrepareError`.
- `Row.get` raises `ColumnError`.
- `Statement.query` and `Params.bind` raise `BindError`.
- Methods that wrap a single SQLite function, such as `serialize`, `wal_checkpoint` or `blob_open`, raise `SqliteCallError`. Its cases are `sqlite` and `function_unavailable`.

To check for a particular SQLite failure wherever it happened, use `sqlite_error()` or `code()`:

```mojo
from slight import Connection, SqliteResult
from slight.error import SlightError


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
        if e.code() and e.code().value() == SqliteResult.constraint_unique:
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

### Savepoints

```mojo
from slight import Connection

def main() raises:
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE log (message TEXT)")

    with db.transaction() as tx:
        _ = db.execute("INSERT INTO log VALUES (?1)", ["Step 1"])

        # Create a savepoint for a risky operation
        with tx.savepoint() as sp:
            _ = db.execute("INSERT INTO log VALUES (?1)", ["Risky step"])
            # Rollback just this savepoint if something goes wrong
            sp.rollback()
            # Try again
            _ = db.execute("INSERT INTO log VALUES (?1)", ["Safe step"])
```

Savepoints commit and roll back by the same rules as [transactions](#transactions), with one difference: `sp.rollback()` leaves the savepoint open. Changes made after it are kept when the block ends.

### Cached Statements

Use `prepare_cached` for SQL that runs often, such as in a loop. It works like `prepare`, but SQLite compiles the SQL only the first time:

```mojo
from slight import Connection

def main() raises:
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE t (value INTEGER)")
    for i in range(100):
        var stmt = db.prepare_cached("INSERT INTO t (value) VALUES (?1)")
        _ = stmt.execute((i,))
```

When a cached statement is dropped, it is reset, its parameters are cleared, and it returns to a cache on the connection. The next `prepare_cached` call with the same SQL text reuses it.

- The cache holds 16 statements by default and removes the least recently used one when it is full. To change the size, call `set_prepared_statement_cache_capacity`. A size of 0 turns off caching.
- To empty the cache, call `flush_prepared_statement_cache`.
- To finalize a statement instead of returning it to the cache, call `stmt^.discard()`.

### Pragmas

Use `pragma_update` to set a [pragma](https://www.sqlite.org/pragma.html), and `pragma_query_value` to read one that returns a single value:

```mojo
from slight import Connection, Row

def get_int(row: Row) raises -> Int:
    return row.get[Int](0)

def get_string(row: Row) raises -> String:
    return row.get[String](0)

def print_column(row: Row) raises:
    print(row.get[String](1))

def main() raises:
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE users (id INTEGER PRIMARY KEY, name TEXT)")

    db.pragma_update("user_version", 3)
    print(db.pragma_query_value("user_version", get_int))  # 3

    # Some pragmas return the value that SQLite actually applied.
    print(db.pragma_update_and_check("journal_mode", "OFF", get_string))  # off

    # Call a function with each row of a pragma that takes an argument.
    db.pragma("table_info", "users", print_column)  # id, name
```

For a pragma that returns several rows and takes no argument, use `pragma_query`.

### Closing a Connection

A connection closes itself when it goes out of scope. To check that it closed, call `close()`, which consumes the connection and returns SQLite's result code:

```mojo
from slight import Connection, SqliteResult

def main() raises:
    var db = Connection.open_in_memory()
    # Finalize statements and close BLOB/backup handles before this point.
    # They should all be closed if the library is used safely.
    var result = db^.close()
    if result != SqliteResult.ok:
        raise Error("Could not close SQLite connection")
```

SQLite refuses to close a connection, with `SQLITE_BUSY`, while one of its statements, BLOB handles or backups is still open. Finish those first, because you can't try again after `close()` has consumed the connection. `close()` finalizes cached statements for you. Debug builds assert if a close fails.

## Guides

| Guide | Read it to |
| ------- | ------------ |
| [Types and Parameters](https://github.com/thatstoasty/slight/blob/main/docs/types-and-parameters.md) | See how SQLite and Mojo types map to each other, what you can pass as `params`, and how to store your own types |
| [Extending SQL](https://github.com/thatstoasty/slight/blob/main/docs/extending-sql.md) | Write SQL functions, collations and virtual tables in Mojo, and load or write extensions |
| [Moving Data](https://github.com/thatstoasty/slight/blob/main/docs/moving-data.md) | Back up, serialize, stream or synchronize data |
| [Operating a Database](https://github.com/thatstoasty/slight/blob/main/docs/operations.md) | Handle locks, watch and control what a connection does, and use low-level settings |
| [Loading and Linking SQLite](https://github.com/thatstoasty/slight/blob/main/docs/linking-sqlite.md) | Use another SQLite library, or build SQLite into your program |
| [Design Notes](https://github.com/thatstoasty/slight/blob/main/docs/design-notes.md) | Learn why some APIs work the way they do, and what is planned |

## More Examples

The [`examples/`](examples/) directory has complete programs:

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
- `csvtab/` - Querying a CSV file as a virtual table (a pixi project: `pixi run run` from that directory)
- `load_extension/` - Building, loading, using, and releasing small extensions written in C and Mojo (a pixi project: `pixi run run` from that directory)
- `libsql/` - Running slight on [libSQL](https://github.com/tursodatabase/libsql), Turso's fork of SQLite, and using its vector search (a pixi project: `pixi run run` from that directory)

## Known Limitations

- **Copy what you keep from a row.** `Row.unsafe_get_ref` returns a view of SQLite's memory, which is only valid until the statement steps, resets or finalizes. The compiler doesn't catch a view used after that. `Row.get[T]` copies the value, so it is always safe.
- **Connections and statements need a `var`.** `prepare`, `execute` and `query` change the object they are called on, so you can't call them on a temporary.
- **Some type errors are reported inside `slight`.** If you pass a type that `slight` can't convert, the program doesn't compile, but the error points to an assertion in `slight` instead of your call.
- **SQL functions can't set a result subtype.** SQLite uses subtypes to mark text as JSON, for example.

The [design notes](https://github.com/thatstoasty/slight/blob/main/docs/design-notes.md) explain the reasons and the plans.

## Attributions

This project was heavily inspired by the [rusqlite](https://github.com/rusqlite/rusqlite) Rust crate, and took notes from the [Mojo DuckDB](https://github.com/sbrunk/duckdb.mojo) package.
