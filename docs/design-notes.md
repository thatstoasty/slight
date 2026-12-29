# Design Notes

[← README](../README.md)

Reasons behind some of the API's trade-offs, and work that is planned or waiting on Mojo. This page is mainly for contributors.

## API Trade-offs

### Trait checks happen inside functions

`Row.get` accepts any type as a column index and any type as a result. A comptime assert inside the function checks that they implement `RowIndex` and `FromSQL`. Methods that take `params` do the same for `Params`, or an iterable of `ToSQL` values.

Trait bounds in the function signature would be better, because the error would point to the caller's code. They depend on Mojo's trait and extension systems, which currently cause problems for users who only want to pass simple tuples or lists. Revisit this when those systems are more mature.

### Column views are only bounded by the statement

The binding layers carry real origins through `sqlite3*`, `sqlite3_stmt*` and `sqlite3_context*` arguments. The origins are immutable for read-only calls and mutable for the rest.

One gap remains. `_unsafe_column_text`, `_unsafe_column_blob` and `Row.unsafe_get_ref` return views whose origin is the statement, but SQLite invalidates them on the next step, reset or finalize. Mojo can't express that bound, and doesn't yet enforce exclusive borrows. The caller has to copy the value before the statement steps. Revisit this when origins can express it.

### `mut self` on connections and statements

`Connection` and `Statement` take `mut self` for anything that changes the SQLite handle: preparing, binding, stepping and registering callbacks. Read-only queries take `self`. This is why `prepare`, `execute` and `query` need a `var` and not a temporary.

### `RowTransformFn` has no origin parameters

`RowTransformFn` should be parameterized on the connection and statement origins of its `Row`. Partial parameter binding doesn't work for this on `Connection` methods yet.

### `CFunctionPointer`

`Optional` of a plain function type is wider than a C function pointer. Every callback that may be NULL is therefore wrapped in `CFunctionPointer` (`slight/sqlite3/types.mojo`), both in `sqlite3_module` and as an argument to the `sqlite3_*` functions.

The wrapper relies on `std.utils._nicheable`, a private module that a Mojo release could rename or change. Replace the wrapper when Mojo has a nullable function type the size of a C function pointer. Modular is planning C FFI improvements for 2027.

## Performance

### Library lookup on every C call

With dynamic loading, `sqlite()` finds the process-global function table on each C call. This costs about 8 ns per call. That is roughly a third of the time to scan a row, or half with `OpenFlag.no_mutex`. Static linking doesn't have this cost.

Each statement and connection could keep a pointer to the table and pass it to every `sqlite3_*` wrapper. This removes the cost, but was too clunky. Revisit it if Mojo gains cheap global variables, or another way to make `sqlite()` itself fast.

## Planned Work

- Support features for different compilation options.
- Support subtypes for the results of SQL functions.
- Improve the CSV reader.
