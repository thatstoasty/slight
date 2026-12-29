# Extending SQL

[← README](../README.md)

Add functions, collations and virtual tables to SQLite, and load or write extensions.

- [Scalar Functions](#scalar-functions)
- [Aggregate Functions](#aggregate-functions)
- [Window Functions](#window-functions)
- [Custom Collations](#custom-collations)
- [Virtual Tables](#virtual-tables)
  - [generate_series](#generate_series)
  - [Array Parameters (rarray)](#array-parameters-rarray)
  - [CSV Files](#csv-files)
  - [Writing a Virtual Table](#writing-a-virtual-table)
  - [Writable Virtual Tables](#writable-virtual-tables)
- [Extension Loading](#extension-loading)
- [Writing Extensions](#writing-extensions)

## Scalar Functions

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

- Arguments can be any type that implements `FromSQL`, and the result any type that implements `ToSQL`. See [Types and Parameters](types-and-parameters.md). A function can have up to 8 arguments.
- If an argument is NULL, the result is NULL and the function isn't called, unless that argument is an `Optional` or a `Value`. To return NULL, return an empty `Optional`.
- If the function raises, or an argument has the wrong type, the query fails with that error.
- Registering the same name with a different number of arguments adds an overload.
- The function can't capture variables or declare its arguments `var`. A generic function, such as `math.sqrt`, needs a small wrapper with concrete types.
- By default SQLite may assume that the same arguments always give the same result. If they don't, pass `flags=FunctionFlags.utf8`.

To accept any number of arguments, use user data or read SQLite's values directly, write a function that takes a `Context`. Pass the number of arguments as `n_arg`, or -1 for any number:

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

`Context.get[T](i)` converts an argument like `Row.get[T]` does, for example `ctx.get[Optional[Int]](0)`.

## Aggregate Functions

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

To accept any number of arguments or use user data, write separate functions that take a `Context`. Pass the number of arguments as `n_arg`, or -1 for any number:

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

## Window Functions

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

`finalize` is called for every row, on a copy of the state, so keep the state small. With functions that take a `Context`, `create_window_function` takes five: init, step, finalize, value (the result so far) and inverse. See [`examples/07_window_functions.mojo`](../examples/07_window_functions.mojo).

## Custom Collations

Define custom string comparison functions for use with `COLLATE` in SQL:

```mojo
from slight import Connection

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
    print(db.one_column[Int]("SELECT 'BOB' = name COLLATE NOCASE_CUSTOM FROM t"))  # 1

    # Remove the collation when no longer needed
    db.remove_collation("NOCASE_CUSTOM")
```

The function receives the raw bytes of the two values. Return a negative number if `left` sorts before `right`, zero if they are equal, and a positive number if `left` sorts after `right`. After you remove a collation, SQL that uses it raises an error.

## Virtual Tables

A virtual table looks like a table in SQL, but your program supplies its rows. A *table-valued function* is a virtual table that you call with arguments, such as `SELECT * FROM generate_series(1, 5)`.

`slight` includes four. Each module has a `load_module` function that registers the table on a connection:

| Name in SQL | Module | Purpose |
| ------------- | -------- | --------- |
| [`generate_series`](#generate_series) | `slight.vtab.series` | Count through a range of integers |
| [`rarray`](#array-parameters-rarray) | `slight.vtab.array` | Read a bound array as rows |
| [`csv`](#csv-files) | `slight.vtab.csvtab` | Query a CSV file |
| [`vtablog`](#writable-virtual-tables) | `slight.vtab.vtablog` | Print every call SQLite makes to a virtual table |

### generate_series

`generate_series` is the table-valued function from SQLite's `series.c` extension. The `sqlite3` shell has it built in, but the library does not:

```mojo
from slight import Connection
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

The arguments are `start`, `stop` (default 4294967295) and `step` (default 1). A negative step counts down from `start`. A NULL argument gives no rows. `ORDER BY value` doesn't need a sort.

### Array Parameters (rarray)

SQLite can't bind a list to a single `?`. To pass a list to `IN`, bind a `ValueArray` and read it back as rows with `rarray`, the counterpart of SQLite's `carray` extension:

```mojo
from slight import Connection, Value
from slight.types import ValueArray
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

- A `ValueArray` is a shared, reference-counted `List[Value]`. SQLite receives a reference to it through its [pointer-passing interface](https://www.sqlite.org/bindptr.html), so the values aren't copied.
- SQLite drops its reference when you bind another value, clear the parameter or finalize the statement.
- Outside `rarray(...)`, a bound `ValueArray` reads as NULL.
- A scalar function can return a `ValueArray`, for use as `rarray(my_function(...))`.

To pass your own type through SQL in the same way, use `PointerRef`:

1. Return `PointerRef[ref_origin].to(self, "my_type".as_c_string_span())` from the type's `to_sql`.
2. Read it back with `FilterArgs.pointer[MyType](...)` in a virtual table, or `Context.get_pointer[MyType](...)` in a function.

### CSV Files

The `csv` table reads a CSV file as if it were a table:

```mojo no_run
from slight import Connection
from slight.vtab.csvtab import load_module

def main() raises:
    var db = Connection.open_in_memory()
    load_module(db)
    db.execute_batch("CREATE VIRTUAL TABLE people USING csv(filename='people.csv', header=yes)")

    var stmt = db.prepare("SELECT name, city FROM people ORDER BY name")
    for row in stmt.query():
        print(row.get[String](0), row.get[String](1))
```

See [`examples/csvtab/`](../examples/csvtab/) for a complete example.

### Writing a Virtual Table

Register a read-only virtual table with `Connection.create_module`. It takes one Mojo function for each step of a scan. The names in parentheses are SQLite's names for the same steps, which its [documentation](https://www.sqlite.org/vtab.html) uses:

| Parameter | Called to |
| ----------- | ----------- |
| `connect_fn` (xConnect) | Create the table's state |
| `best_index_fn` (xBestIndex) | Choose how to run a query, from its constraints and order |
| `open_fn` (xOpen) | Create a cursor |
| `filter_fn` (xFilter) | Start a scan with the chosen plan |
| `next_fn` (xNext) | Move to the next row |
| `eof_fn` (xEof) | Check for the end of the rows |
| `column_fn` (xColumn) | Read a column of the current row |
| `rowid_fn` (xRowid) | Read the rowid of the current row |

[slight/vtab/series.mojo](../slight/vtab/series.mojo) is a complete example.

**Choosing a plan.** `best_index_fn` receives an `IndexInfo`. Return `True` to accept the plan. Return `False` to reject it, for example when the arguments aren't available yet in that join order, and SQLite tries another. `IndexInfo` has these methods to describe the plan:

- `set_idx_str(s)` passes a string to `filter_fn`, as `idx_str`.
- `set_scan_unique()` tells SQLite that the plan returns at most one row.

**Reading arguments.** `filter_fn` receives a `FilterArgs`. Like `Context` and `Row`, it has `get[T](i)` to convert an argument.

**Table-valued functions only.** Pass `eponymous_only=True` to prevent `CREATE VIRTUAL TABLE` with the module. The table can then only be used by the module's own name, as a function.

**Tables without rowids.** A table declared `WITHOUT ROWID` works too. Its `UpdateArgs` have primary keys where those of other tables have rowids.

**Planning helpers.** `IndexInfo` also has the planning functions from SQLite 3.38:

- `distinct()` returns a `DistinctMode` (`ordered`, `grouped`, `distinct` or `distinct_ordered`). It says how strictly the table must follow an `ORDER BY` that it handles itself.
- `rhs_value(i)` returns the right-hand side of a constraint, if it is a constant that SQLite knows while planning.
- `is_in_constraint(i)` and `set_in_constraint(i)` ask for a whole `IN (...)` list in one `filter_fn` call, instead of one call per value. Give the constraint an argument index, then read the list in `filter_fn` with `FilterArgs.in_values(n)`:

```mojo snippet
var values = args.in_values(0)
while True:
    var value = values.next()  # A ValueRef, or None after the last one.
    if not value:
        break
    ...
```

### Writable Virtual Tables

`Connection.create_update_module` registers a virtual table that supports INSERT, UPDATE and DELETE. It takes the same functions as `create_module`, and three more:

- One for a delete.
- One for an insert, which returns the new rowid.
- One for an update.

Each of the three receives an `UpdateArgs`, with the values in the order of SQLite's [xUpdate](https://www.sqlite.org/vtab.html#the_xupdate_method). If a function raises, the statement fails with that message.

These functions are optional:

- `create_fn` runs for `CREATE VIRTUAL TABLE`, if it must differ from `connect_fn`.
- `destroy_fn` runs for `DROP TABLE`.
- `begin_fn`, `sync_fn`, `commit_fn` and `rollback_fn` run at each stage of a transaction.

```mojo snippet
def _update(vtab: MutExternalPointer[MyTable], args: UpdateArgs) raises:
    # args[0] is the old rowid, args[1] the new one, args[2:] the columns.
    var i = vtab[].find(args.int64(0))
    if not args.no_change(2):  # A column the UPDATE leaves alone arrives flagged, not as its value.
        vtab[].names[i] = String(args.unsafe_get_ref(2).unsafe_as_string_span())
    if args.on_conflict() == ConflictMode.replace:
        ...

db.create_update_module[
    _connect, _best_index, _open, _filter, _next, _eof, _column, _rowid,
    _delete, _insert, _update,
    begin_fn=_begin, commit_fn=_commit, rollback_fn=_rollback,
]("my_table")
db.execute_batch("CREATE VIRTUAL TABLE t USING my_table")
```

In `column_fn`, `Context.no_change()` returns `True` when SQLite only needs the column for an UPDATE that doesn't change it. You can then skip setting a value.

You must create a writable table with `CREATE VIRTUAL TABLE` before you use it. It can't be used by the module's own name.

`slight.vtab.vtablog` is a complete example, ported from SQLite's `vtablog.c`. It prints every call that SQLite makes, which shows how SQLite uses a virtual table:

```mojo
from slight import Connection
from slight.vtab import vtablog

def main() raises:
    var db = Connection.open_in_memory()
    vtablog.load_module(db)
    db.execute_batch("CREATE VIRTUAL TABLE temp.log USING vtablog(schema='CREATE TABLE x(a, b, c)', rows=3)")
    db.execute_batch("UPDATE log SET b = 'new' WHERE a = 'a1'")
    # VTabLog::begin(tab=log) ... VTabLog::update(tab=log, on_conflict=abort, [1, 1, <no change>, new, <no change>]) ...
```

## Extension Loading

An extension is a shared library that adds functions, collations or virtual tables to SQLite. For security, SQLite doesn't load extensions unless you turn loading on. `enable_extension_loading()` turns it on and returns an `ExtensionLoadGuard`, which you must use to turn it off again:

```mojo no_run
from slight import Connection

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
        # Required: the program doesn't compile without this call
        loading^.disable_extension_loading()
```

The compiler reports an error if you forget to call `disable_extension_loading()` on the `ExtensionLoadGuard`.

SQLite can't unload a single extension. What the extension registered stays available, and the library stays loaded, until the connection closes.

[`examples/load_extension/`](../examples/load_extension/) is a complete example with two minimal extensions, one in C and one in Mojo. It is a pixi project. From that directory, `pixi run build` builds the extensions, and `pixi run run` builds them and runs the example.

To run an extension's C entry point on every connection that the process opens later, call `slight.load_extension.register_auto_extension(entry_point)`. To undo it, call `cancel_auto_extension` or `reset_auto_extension`.

## Writing Extensions

You can also write an extension in Mojo. Write a `register` function that adds to the `Connection` it receives, and export a C entry point that passes it to `init_extension`:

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

With `-D SQLITE_EXTENSION=<name>`, `slight` doesn't load `libsqlite3`. It calls SQLite through the function table that SQLite passes to the entry point. The extension then works in any program that can load extensions, such as the `sqlite3` shell or Python. It works even if that program has its own copy of SQLite.

- Give each extension a different name. Two with the same name in one process would share a function table.
- The host needs SQLite 3.39 or later. With an older one, loading fails with an error.
- Use the `Connection` only inside `register`. It belongs to the host, so it doesn't close when `register` ends. In a callback, `Connection.unsafe_borrow(ctx.context_db_handle().value())` wraps the connection the function was called on.
- An error raised by `register` becomes the load error. What it registered before that stays registered.
- The session, pre-update hook, `config_log` and `enable_extension_loading` functions raise an error, because SQLite doesn't give them to extensions.
- Two copies of SQLite in the same process can't use the same extension. The second one to load it gets an error.
- The library needs the Mojo runtime (`libKGENCompilerRTShared` and the libraries it uses). It looks for the runtime at the path of the environment that built it. To use the extension on another machine, install the runtime there too.
