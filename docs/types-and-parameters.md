# Types and Parameters

[← README](../README.md)

How `slight` converts values between Mojo and SQLite, and what you can pass as `params`.

- [Types and Parameters](#types-and-parameters)
  - [Reading from SQL (FromSQL)](#reading-from-sql-fromsql)
  - [Writing to SQL (ToSQL)](#writing-to-sql-tosql)
    - [128-bit integers](#128-bit-integers)
    - [SIMD vectors](#simd-vectors)
    - [Implementing `ToSQL` for your own types](#implementing-tosql-for-your-own-types)
    - [Storing a value as JSON](#storing-a-value-as-json)
  - [Parameter Binding (Params)](#parameter-binding-params)

## Reading from SQL (FromSQL)

| SQLite Type | Mojo Type |
| ------------- | ----------- |
| INTEGER | `Int`, `Int8`, `Int16`, `Int32`, `Int64`, `UInt`, `UInt8`, `UInt16`, `UInt32`, `UInt64`, `Int256`, `UInt256`, `Codepoint` |
| REAL | `Float16`, `Float32`, `Float64`, and `Scalar` of `bfloat16` and the 8-bit float dtypes |
| TEXT | `String` |
| INTEGER (0/1) | `Bool` |
| BLOB | `List[Byte]` |
| TEXT holding a JSON array | `List[T]` and `Array[T, N]` for any other `T` in this table, `Set`, `Deque`, `LinkedList`, `Tuple`, and `SIMD[dtype, N]` for `N > 1` and any `dtype` but `uint8` and the 128-bit integers |
| TEXT holding a JSON object | `Dict`, `Counter` |
| BLOB of exactly `N` bytes | `Array[Byte, N]`, `SIMD[DType.uint8, N]` for `N > 1` |
| 16-byte BLOB or INTEGER | `Int128`, `UInt128` |
| Any | `Value`, an owned copy that keeps the column's storage class |
| Whatever `T` reads | `OwnedPointer[T]`, `ArcPointer[T]` |
| NULL | `None` |
| NULL, or whatever `T` reads | `Optional[T]` |

## Writing to SQL (ToSQL)

| Mojo Type | SQLite Type |
| ----------- | ------------- |
| `Int`, `Int8`, `Int16`, `Int32`, `Int64` | INTEGER |
| `UInt`, `UInt8`, `UInt16`, `UInt32`, `UInt64`, `Int256`, `UInt256` | INTEGER. Raises if the value doesn't fit in an `Int64` |
| `Float16`, `Float32`, `Float64`, and `Scalar` of `bfloat16` and the 8-bit float dtypes except `float8_e3m4` | REAL |
| `String`, `StringLiteral`, `StringSpan` | TEXT |
| `Bool` | INTEGER (0/1) |
| `Codepoint` | INTEGER |
| `List[Byte]`, `Span[Byte]`, `Array[Byte, N]` | BLOB |
| `Int128`, `UInt128` | BLOB (16 bytes) |
| `SIMD[DType.uint8, N]` for `N > 1` | BLOB (`N` bytes) |
| `SIMD[dtype, N]` for `N > 1` and any other `dtype` but the 128-bit integers | TEXT holding a JSON array |
| `List[T]`, `Span[T]` and `Array[T, N]` for any other `T`, `Set`, `Deque`, `LinkedList` and `Tuple` | TEXT holding a JSON array |
| `Dict`, `Counter` | TEXT holding a JSON object |
| `None` | NULL |
| `Optional[T]` | Whatever `T` writes, or NULL if empty |
| `Variant[...]` | Whatever the value it holds writes |
| `Pointer[T]`, `OwnedPointer[T]`, `ArcPointer[T]` | Whatever `T` writes |

The elements of a collection must implement `ToSQL`. JSON can't hold a BLOB, so an element that is written as one, such as an `Int128`, raises an error.

### 128-bit integers

SQLite's INTEGER has 64 bits, so `slight` always stores `Int128` and `UInt128` as a 16-byte BLOB, even for a small value like 5.

- `ORDER BY`, comparisons and indexes on the column follow numeric order.
- To get that order, the most significant byte comes first, and the sign bit of an `Int128` is flipped.
- `Int128` uses the same bytes as the `i128_blob` feature of rusqlite, so either library can read what the other wrote.
- You can also read an INTEGER as an `Int128` or `UInt128`. To store INTEGERs in the column, bind an `Int64`.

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

### SIMD vectors

A SIMD vector with more than one lane works like an `Array`:

- Passed as `params` itself, it binds each lane to its own parameter.
- Inside a tuple or list, it is a single value in the format shown in the table above. It reads back as the same type.
- NaN is written as `null`, which you can't read back into a lane.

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

### Implementing `ToSQL` for your own types

`to_sql` returns a `ToSQLOutput`. Return one of these, which both convert to it implicitly:

- A **borrowed** `ValueRef`, if the SQL value already exists in memory. Examples are the bytes of a `String` or a scalar. Nothing is allocated.
- An **owned** `Value`, if `to_sql` has to compute the SQL value. Examples are a date formatted as text or a UUID.

```mojo
from slight import Connection, ToSQL, Value
from slight.types.to_sql import ToSQLError, ToSQLOutput

@fieldwise_init
struct Date(ToSQL):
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

`ToSQLOutput` is a union. To read one, use `match output:` with `case .borrowed(value_ref):` and `case .owned(value):`.

### Storing a value as JSON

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

## Parameter Binding (Params)

Use a `Tuple` for values of different types. Every other collection needs all of its values to have the same type.

For values of one type, prefer an `Array` to a `List`. Its size is known at compile time, so the compiler can unroll the binding loop. If you pass no parameters, as `()` or `[]`, the compiler removes the loop.

| Mojo Type | Binding Style | Different types? |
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
- A `Dict` must have a value for every parameter. If you leave one out, it raises a `BindIndexError` that names the parameter. To bind NULL, give it an empty `Optional`.
- An `Optional` is always one parameter, even though it is iterable. An empty one binds NULL. A bare `None` doesn't compile, so use `(None,)`.
