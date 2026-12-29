# Changelog

All notable changes to `slight` are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).
While the version is below 1.0.0, minor releases may contain breaking changes;
these are listed under **Breaking** in each release.

## [0.7.0] - Unreleased

Requires Mojo 1.3.0.

### Changed

- `make_read_only_module` and `make_update_module` return a pointer to a constant `sqlite3_module` instead of
  allocating one. Every connection shares it, so a connection no longer keeps modules to free when it closes.
- Writing to a read-only virtual table now fails when the statement is prepared, with SQLite's generic
  `SQLITE_ERROR` ("table ... may not be modified"), instead of when it runs, with `SQLITE_READONLY`. Read-only
  modules leave `xUpdate` NULL.
- In `sqlite3_module`, `xCreate`, `xUpdate`, the transaction and savepoint callbacks, `xFindFunction`,
  `xShadowName` and `xIntegrity` are `Optional[CFunctionPointer[...]]`, a new type for nullable C callbacks. The
  ones a module doesn't implement are now NULL instead of functions that do nothing.
- `VtabFindFunctionCallbackFn`, `VtabIntegrityCallbackFn` and `VtabRenameCallbackFn` match `sqlite3.h`. The first
  two declared the wrong arguments, so a callback written against them would have misread what SQLite passed.
- The low-level `sqlite3_*` functions take every callback that may be NULL as an `Optional[CFunctionPointer[...]]`:
  the hooks, `sqlite3_collation_needed`, `sqlite3_create_collation_v2`, `sqlite3_trace_v2`,
  `sqlite3_progress_handler`, `sqlite3_set_authorizer`, `sqlite3_set_clientdata`, `sqlite3_config_log`,
  `sqlite3session_table_filter`, `sqlite3changeset_apply_v2` and the destructors of SQL functions.
  `sqlite3_set_authorizer` takes the callback as an argument instead of a parameter, and `None` removes the
  authorizer, so `sqlite3_remove_authorizer` is gone. `Connection`'s methods are unchanged.
- `query[T]()` and `as_type[T]()` accept structs that don't conform to `Defaultable`, whatever their fields.
  Before, such a struct failed to compile if a field needed destroying, e.g. a `String`. A `Defaultable`
  struct's default constructor is no longer called.
- `Connection.prepare_cached` no longer copies the SQL text when the statement is already cached, which
  makes a cache hit more than twice as fast.
- Preparing SQL that fails at a known position (e.g. a syntax error or unknown column) now raises
  `PrepareError.sql_input(SQLInputError)` with the offset, instead of a plain SQLite error.
  `SQLInputError.error` is now the `SqliteError` and `offset` an `Int`. `execute_batch` still
  raises a plain `SqliteError`.
- A failed open now includes SQLite's reason in the error, e.g. `no such vfs: x`.
- An error raised by a virtual table's xCreate/xConnect callback is now reported as the statement's
  error message instead of being printed to stdout.
- Error messages are more informative:
  - SQLite errors include the extended code name, e.g.
    `sqlite3 Error (19, SQLITE_CONSTRAINT_UNIQUE): UNIQUE constraint failed: t.x`. Errors from stepping a
    statement now carry the code too.
  - Conversion errors name the column and both types, e.g.
    `Column 1 ("name"): InvalidColumnTypeError: value is TEXT, expected INTEGER`.
  - Parameter-count errors read `Invalid parameter count: got 3, expected 2`.
  - `InvalidColumnIndexError` reports the result's column count.
- Optional SQLite C functions (deprecated, compile-option-dependent or newer ones) are resolved when first
  used instead of at load, so a `libsqlite3` without them still loads. Calling a missing one raises an
  error instead of aborting.

#### Breaking

- **`query[T]()` and `as_type[T]()` fill each field from the column with the same name**, ignoring case, instead of
  by position. Columns in a different order than the fields used to be swapped silently. A field without a column
  of its name now raises `RowTransformError`: rename the column with `AS`, e.g. `SELECT count(*) AS total`.
- `query[T]()` and `as_type[T]()` read a struct that implements `FromSQL` itself from the query's only column, instead
  of filling its fields.
- **A `Dict` of parameters must have a value for every parameter of the statement.** One that was left out used to be
  NULL, or keep its value from an earlier execution; now it raises `BindIndexError`, which names it. To bind NULL,
  use an empty `Optional`.
- Reading a number too large for `Float16` or `Float32` raises `FromSQLError` instead of returning infinity.
- **`with db.transaction() as tx:` and `with db.savepoint() as sp:` now commit when the block ends without an
  error**, including by `return` or `break`. They used to roll back unless you called `commit()`. The compiler
  can't find code that relied on this: check each `with` block that doesn't always commit, and add
  `tx.rollback()` where it should save nothing. A block that raises is still rolled back, and a commit that
  fails when the block ends is rolled back and raises its error. Transactions used without `with` still roll
  back when dropped.
- In a `with` block, `tx` and `sp` are now an `OpenTransaction` or `OpenSavepoint`, a handle with `commit()`,
  `rollback()` and `savepoint()`. Mojo now also requires a `return` after such a block in a function that returns a value, even if the
  block always returns.
- `DeleteBehavior`, the `delete_behavior` field, and `Transaction.finish()`/`Savepoint.finish()` are removed. Use
  a `with` block instead of `COMMIT`, `rollback()` or `commit()` instead of `finish()`, and
  `execute_batch("BEGIN")` instead of `IGNORE`. `COMMIT` saved partial work when a block raised and hid a commit
  that failed.
- `Transaction`, `Savepoint` and their `with` block handles no longer have `execute`, `execute_batch`, `one_row`,
  `maybe_one_row`, `one_column`, `last_insert_row_id` and `changes`. Call them on the connection instead, e.g.
  `db.execute(...)` for `tx.execute(...)`: everything a connection runs while a transaction is open is part of it.
- `one_row` on `Connection` and `Statement` now raises `QueryReturnedMoreThanOneRowError`
  (`SlightError.query(.more_than_one_row)`) when the query returns more than one row, like rusqlite's `query_one`, instead of returning the first. `T` must also be `Deinitable`.
  The pragma helpers still take the first row.
- Requires Mojo `>=1.2.0,<1.3.0`, up from `>=1.1.0,<1.2.0`.
- Errors are typed. Most functions now raise `SlightError` instead of a plain `Error`. It groups
  errors by what failed, and each group is a smaller union you can match on by itself:
  - `sqlite(SqliteError)`, `transform(RowTransformError)`, `from_sql(FromSQLError)` and
    `function_unavailable(FunctionUnavailableError)`.
  - `prepare(PrepareError)`: `sqlite`, `sql_input`, `multiple_statements`, `no_statement`.
  - `bind(BindError)`: `parameter_count` (an `InvalidParameterCountError` with `given` and `expected`),
    `index`, `to_sql`, `sqlite`, `function_unavailable`.
  - `column(ColumnError)`: `invalid_index`, `invalid_name`, `conversion`, `sqlite`, `function_unavailable`.
  - `query(QueryError)`: `no_rows`, `more_than_one_row`, `execute_returned_results`, `changed_rows`.
  - `pragma(PragmaError)`: `invalid_keyword`, `invalid_value`.

  Match through the levels, e.g. `case .prepare(.sql_input(e)):`. Methods that can only fail one way
  raise their group directly: `prepare()` raises `PrepareError`; `Row.get`, `Row.unsafe_get_ref`,
  `RowIndex.idx`, `Statement.column_index`, `column_decltype` and `column_source` raise `ColumnError`;
  `Params.bind`, `Statement.query`, `bind_parameter` and `bind_pointer` raise `BindError`;
  `Connection.prepare_cached` raises `PrepareError`. Methods that wrap a single SQLite function raise
  `SqliteCallError` (`sqlite` or `function_unavailable`), which unwraps into the matching `SlightError`
  case: `serialize`, `deserialize`, `wal_checkpoint(_v2)`, `blob_open`, `load_extension`,
  `enable_extension_loading`/`disable_extension_loading`, `column_metadata`, `exists`/`table_exists`/
  `column_exists`, `cache_flush`, `transaction_state`, `set_errmsg`, `set_client_data`/`remove_client_data`,
  `create_module`/`create_update_module`, `register_preupdate_hook` and `register_authorizer`.
  `db_config`, `set_db_config` and `release_memory` raise `SqliteError`;
  `unsafe_client_data`, `register_wal_hook` and `clear_wal_hook` raise `FunctionUnavailableError`. Some lower-level calls raise the
  specific type, e.g. `SqliteError`. `SlightError.sqlite_error()` and `code()` find the SQLite error
  wherever it is nested, e.g. `e.code().value() == SqliteResult.constraint_unique`.
  `InvalidColumnError` is replaced by `InvalidColumnIndexError` and `InvalidColumnNameError`, and the
  helpers `error_msg` and `error_from_sqlite_code` are removed, as are the rusqlite error types slight
  never raises (`UTF8Error`, ...).
- The conversion traits raise typed errors:
  - `ToSQL.to_sql` is now `to_sql[ref_origin: ImmOrigin, //](ref[ref_origin] self) raises ToSQLError
    -> ToSQLOutput[ref_origin]`. `ToSQLError` has the cases `out_of_range()` and `error(Error)`.
  - `FromSQL.__init__(out self, value: ValueRef)` raises `FromSQLError`, with the cases
    `invalid_type(InvalidTypeError)`, `out_of_range(Int64)`, `utf8_error(Error)`,
    `invalid_blob_size(InvalidBlobSizeError)` and `other(Error)` for custom implementations.
- Renamed `SQLite3Result` to `SqliteResult`, `ToSqlOutput` to `ToSQLOutput`,
  `SQLiteMallocString` to `SqliteMallocString` (and the `slight.sqlite_string` module to
  `slight.sqlite_buffer`), and `ValueRef.unsafe_as_string_slice` / `unsafe_as_string_slice_or_null` to
  `unsafe_as_string_span` / `unsafe_as_string_span_or_null`.
- Removed `Statement.reset_status()`, `Statement.unsafe_column_blob()` and
  `unsafe_column_text()` (and the same on `RawStatement`), `Sql.as_string_slice()`, the
  `ImmExternalStringSlice` / `MutExternalStringSlice` aliases, and the `ptr_copy`, `str_slice_to_path`
  and `str_slice_to_string` helpers.
- `Connection.serialize()` returns the SQLite-allocated `SqliteMallocBuffer[c_uchar]`
  instead of copying into a `List[Byte]`, and `deserialize()` takes a `Span[Byte]` instead of an owned
  `List[Byte]`.
- `Statement.is_explain()` returns a `StatementIsExplain` enum instead of an `Int32`, and
  raises `FunctionUnavailableError` if the loaded libsqlite3 lacks it.
- Row transform functions and pragma callbacks are now passed as arguments instead of
  compile-time parameters, so capturing closures work as well as plain functions:
  - `RowTransformFn[T]` is now a function signature trait (no `thin`) instead of a function pointer
    type, and `BoundRowTransformFn` is removed. Any `def f(row: Row) raises -> T` conforms, including
    a nested closure that captures state, e.g. `def f(row: Row) raises {mut seen} -> T`.
  - The transform goes before the optional `params`: `stmt.query(f)`, `stmt.one_row(f, params)`,
    `rows.map(f)`, `db.one_row(sql, f, params)` and `db.maybe_one_row(sql, f, params)` (likewise on
    `Statement`), `db.pragma_query_value(pragma, f, schema)` and
    `db.pragma_update_and_check(pragma, value, f, schema)`. These used to be written
    `db.one_row[f](sql, params)`.
  - `pragma_query(schema, pragma, callback)` and `pragma(pragma, value, callback, schema)` take a
    `RowTransformFn[NoneType]` callback the same way, instead of `[callback]`.
  - `MappedRows` is now `MappedRows[conn, statement, T, F]` and stores the function in a `transform`
    field, rather than taking it as a parameter.
  - An error raised by a transform or callback is wrapped as
    `SlightError.transform(RowTransformError)`.
- `Int128` and `UInt128` are always bound as a 16-byte BLOB that sorts in numeric order
  (rusqlite's `i128_blob` format), even when the value fits in an `Int64`. They used to bind as
  INTEGER, and raise `ToSQLError.out_of_range` when the value didn't fit. Bind an `Int64` to store
  an INTEGER.
- `ToSQLOutput` has a third case, `pointer(PointerRef)`, so a `match` over it needs a
  `case .pointer(...)` arm (or `case _`).
- A `VTabBestIndexFn`'s `Bool` result now says whether the plan is usable, as in
  rusqlite 0.43: `True` accepts it, and `False` rejects it with `SQLITE_CONSTRAINT` so SQLite tries
  another plan. It used to be ignored (and was documented as "order already satisfied"), so callbacks
  that returned `False` must now return `True`, or every query on the table fails. To report a
  consumed `ORDER BY`, call `IndexInfo.set_order_by_consumed()`.
- `sqlite3_module.xCreate` is now `Optional[MutExternalPointer[VtabCreateCallbackFn]]`
  (NULL for eponymous-only modules). This only affects code that builds a `sqlite3_module` by hand.
- `ValueRef` is now an `enum` with the cases `null`, `integer(Int64)`, `real(Float64)`,
  `text(StringSpan)` and `blob(Span[Byte])`. The `Null`, `Integer`, `Real`, `Text` and `Blob` wrapper
  structs, the `SQLRefType` trait, `isa[T]()` and `value[T]` access are removed, and `slight.types` no
  longer exports the wrapper structs. Inspect a value with `match` or the existing
  `as_int64()`, `as_float64()` and `unsafe_as_*()` accessors, and build one with e.g.
  `ValueRef[origin].integer(42)`.
- `Value` is now an `enum` with the same five cases, owning a `String` / `List[Byte]`
  payload. Its wrapper structs and the `SQLType` trait are removed. Use `Value.text(...)`, `Value.integer(...)`
  etc., and `Value()` for NULL (`Value.null` is a compile-time value and can't be used at runtime because
  `Value` is not implicitly copyable).
- `DataType`, `TextEncoding`, `CheckpointMode`, `DestructorHint`, `UpdateOperation`, `Limit`,
  `DbConfig`, `StatementStatus`, `TransactionBehavior` and `TransactionState` are now `enum`s with lowercase
  case names, e.g. `DataType.integer`, `Limit.sql_length`, `CheckpointMode.full`,
  `TransactionBehavior.immediate`, `UpdateOperation.insert`.
  - The raw SQLite code moved from the `.value` field to a `code()` method.
  - `DataType(code)` and `UpdateOperation(code)` convert a raw code and abort on a value SQLite never
    produces. `Limit`, `DbConfig` and `StatementStatus` can no longer be built from an arbitrary integer.
  - `StatementStatus.FULLSCAN_STEP`, `AUTOINDEX` and `MEMUSED` are now `full_scan_step`, `auto_index` and
    `mem_used`.
  - `DestructorHint.static_destructor()` / `transient_destructor()` are now
    `DestructorHint.static.destructor()` / `DestructorHint.transient.destructor()`.
  - These types are no longer `TrivialRegisterPassable` (enums can't be); they are `ImplicitlyCopyable`.
- The constants of `ApplyFlags`, `AuthAction`, `AuthResult`, `DeserializationFlag`, `FunctionFlags`, `OpenFlag`,
  `PrepFlag`, `SerializationFlag`, `SqliteResult`, `TraceEventCodes` and `VTabConfig` are now lowercase, e.g.
  `OpenFlag.read_only`, `SqliteResult.constraint_unique` and `AuthResult.deny`. The names are otherwise unchanged,
  except that `FunctionFlags.DIRECTONLY` is now `FunctionFlags.direct_only` and `FunctionFlags.SELFORDER1` is now
  `FunctionFlags.self_order`.
- Reworked row iteration so errors raised while stepping are no longer lost:
  - `Rows` is no longer an `Iterator` itself. Use the raising `next()`, which returns `Optional[Row]`, or a
    `for` loop. Because a `for` loop can't raise, a stepping error ends the loop and is stored; call
    `raise_if_error()` on a named `Rows` afterwards. `MappedRows` and `TypedRows` work the same way.
  - `map()` and `as_type()` now consume the `Rows`, and `collect()` now raises.
  - Destroying a `Rows` resets its statement, so stopping early (`break`, `one_row()`, `exists()`) no longer
    leaves the statement mid-query holding a read lock. `query()` and `execute()` also reset before binding,
    so a statement can always be reused.
  - `Row` is now `ImplicitlyCopyable`.

### Added

- `Connection.create_scalar_function` accepts a plain Mojo function, e.g.
  `db.create_scalar_function[repeat]("repeat")` for `def repeat(text: String, count: Int) -> String`. The argument
  count (up to 8) and types come from the function. A NULL argument gives a NULL result without calling it, unless
  the argument is an `Optional` or a `Value`. Functions that take a `Context` are registered with `n_arg`, as before.
- `Connection.create_aggregate_function` and `create_window_function` accept the methods of a state type that implements
  the new `AggregateState` trait, e.g. `db.create_aggregate_function[Average.step]("average")` or
  `db.create_window_function[Sum.step, Sum.inverse]("my_sum")`. Arguments work as in typed scalar functions, and a row
  with a NULL argument is skipped. The existing functions that take a `Context` still work.
- `query[T]()` and `as_type[T]()` accept a type that implements `FromSQL`, e.g. `stmt.query[Int]()`, if the query
  returns one column.
- `one_row[T](sql, params)` on `Connection`, and `Statement.one_row[T](params)`, convert the row to a struct by
  column name, or to a type that implements `FromSQL`, without a transform function.
- `params` can be any `Iterable`, or `Copyable` `IterableOwned`, whose elements conform to `ToSQL`, e.g. a `Set`, a
  `Span`, `range(3)` or `dict.values()`. Elements are bound by position, and yielding too many or too few raises
  `InvalidParameterCountError`. A type that implements `Params` is still bound with that.
- An `Optional` can be passed as `params`. It is always one parameter, and an empty one binds NULL.
- Writing SQLite extensions in Mojo: build a shared library with `-D SQLITE_EXTENSION=<name>` and call
  `slight.extension.init_extension` from its entry point. slight then calls SQLite through the function
  table SQLite passes to the extension, so it works in any program that can load extensions.
- `Connection.unsafe_borrow(db)` wraps a `sqlite3*` that something else owns, without closing it.
- Collections can be bound and read back as JSON in a TEXT column: `List`, `Array`, `Deque`, `LinkedList`, `Set`
  and `Tuple` as an array, `Dict` and `Counter` as an object. Each element is converted by its own `ToSQL` or
  `FromSQL`. A `List[Byte]` is still a BLOB, and `Array[Byte, N]` is a BLOB of exactly `N` bytes.
- SIMD vectors with more than one lane can be bound and read back. As `params`, each lane is bound to its own
  parameter. As a single value, `uint8` lanes are a BLOB and other dtypes a JSON array in TEXT. Vectors of `Int128`
  and `UInt128` can't be stored as a single value.
- `AsJSON[T]` stores a value as JSON text and reads it back, including structs that don't implement `ToSQL` or
  `FromSQL`.
- `Codepoint`, `OwnedPointer[T]` and `ArcPointer[T]` can be bound and read, and `Variant` can be bound.
- `Value` can be read from a column of any type. `Int256`, `UInt256`, `bfloat16`, the 8-bit floats and
  `Scalar[DType.bool]`, which could already be bound, can be read too.
- `Int128` and `UInt128` can be read: from the 16-byte BLOB they're stored as, or from an INTEGER
  (`UInt128` rejects negative values).
- `InvalidBlobSizeError` can now be constructed (`@fieldwise_init`), for `FromSQL` implementations.
- `Limit.parser_depth`, `Limit.schema`, `Limit.trigger_steps` and `Limit.ctes`, which need a recent SQLite; an older
  one makes `Connection.limit()` and `set_limit()` raise.
- `Connection.error_code()` and `Connection.extended_error_code()` for the most recent failure.
- Constants for every SQLite extended result code on `SqliteResult` (e.g. `constraint_unique`,
  `ioerr_read`, `busy_timeout`), plus `SqliteResult.name()` and `SqliteResult.primary()`.
- `Rows.next()`, `Rows.raise_if_error()` and `Rows.reset()`, with matching methods on `MappedRows` and
  `TypedRows`.
- `ValueRef.type_name()`, `ValueRef.data_type()` and `ValueRef.unsafe_origin_cast()`.
- `DataType.code()`, `TextEncoding.code()`, `CheckpointMode.code()`, `UpdateOperation.code()` and
  `Limit.code()`.
- `Statement` has a readable representation, e.g. `Statement(SELECT 1)`.
- `Connection.prepare_cached()`, which reuses compiled statements from a per-connection LRU cache
  (16 entries by default), plus `set_prepared_statement_cache_capacity()`,
  `flush_prepared_statement_cache()`, `prepared_statement_cache_len()` and `Statement.discard()`.
  The connection finalizes its cached statements when it closes.
- `Connection.register_preupdate_hook()` and `clear_preupdate_hook()`. The callback receives a
  `PreupdateCase` with `old_value()`, `new_value()`, `old_rowid()`, `new_rowid()`, `column_count()`,
  `depth()` and `blob_write_column()`. Requires a libsqlite3 built with `SQLITE_ENABLE_PREUPDATE_HOOK`.
- The session extension (`slight.session`): `Connection.session()` returns a `Session` that records
  changes and produces a `ChangeSet` or patchset; `ChangeSet` supports `iter()`, `invert()`,
  `concat()` and round-tripping through bytes, and conforms to `Iterable`: `for change in changeset`
  yields an owned `ChangeSetChange` (`ChangeSetIter` also has `raise_if_error()` for loop errors); `ChangeGroup` merges changesets; and
  `Connection.apply()` applies them with a conflict handler, an optional table filter and
  `ApplyFlags`. `Connection.session()` and `register_preupdate_hook()` refuse to run at the same time,
  since both use the connection's pre-update hook. Requires a libsqlite3 built with
  `SQLITE_ENABLE_SESSION`.
- `generate_series` (`slight.vtab.series.load_module`), matching the behaviour of SQLite's `series.c`.
- Pointer passing (https://www.sqlite.org/bindptr.html): `slight.types.PointerRef` passes a Mojo value
  through SQL as a typed pointer, via `to_sql`, `Statement.bind_pointer` or `Context.result_pointer`,
  and `FilterArgs.pointer` / `Context.get_pointer` read it back. Also `RawStatement.bind_pointer`.
- `rarray` (`slight.vtab.array.load_module`) and `slight.types.ValueArray`: bind a list of `Value`s as one
  parameter, by reference, and read it back as rows (e.g. `WHERE id IN rarray(?1)`).
- Writable virtual tables: `Connection.create_update_module` (and `slight.vtab.make_update_module`) with
  delete, insert and update callbacks taking an `UpdateArgs` (`no_change()`, `on_conflict()` returning a
  `ConflictMode`), plus optional xCreate, xDestroy and transaction callbacks. `Context.no_change()` lets
  xColumn skip columns an UPDATE leaves alone. Errors raised by xUpdate, xDestroy and the transaction
  callbacks are reported with their message.
- `vtablog` (`slight.vtab.vtablog.load_module`), a port of SQLite's `vtablog.c` that logs every call,
  including DISTINCT modes, constraint values and whole `IN` lists.
- `IndexInfo.distinct()` (returning a `DistinctMode`), `IndexInfo.rhs_value`, `is_in_constraint` and
  `set_in_constraint`, and `FilterArgs.in_values()` (an `InValues` reader), with new bindings for
  `sqlite3_vtab_in`, `sqlite3_vtab_in_first`, `sqlite3_vtab_in_next` and `sqlite3_vtab_rhs_value`.
- `Connection.open` and `open_in_memory` take a `vfs` name.
- `Backup.run_to_completion` (with pauses, busy/locked retries and a `BackupProgressFn` getting a
  `Progress`), `Backup.progress()`, and `Connection.backup_to_file` / `restore_from_file`.
- `get[T]` on `Context`, `FilterArgs` and `UpdateArgs`, converting an argument through `FromSQL`.
- `IndexInfo.set_idx_str` / `idx_str` and `IndexInfo.set_scan_unique`; `UpdateArgs` documents how
  `WITHOUT ROWID` tables pass primary keys.
- `Connection.set_transaction_behavior`, `Connection.set_errmsg` (SQLite 3.51+), and client data:
  `set_client_data`, `unsafe_client_data`, `remove_client_data` (SQLite 3.44+).
- `Context.set_result_value` sets a function result from an owned `Value`.
- `Statement.parameter_name`, `Statement.column_decltype` and `Statement.column_source` (the database,
  table and column a result column is read from).
- `Connection.db_config` / `set_db_config` with `DbConfig` (foreign keys, defensive mode, trusted
  schema, double-quoted strings, …), via a new variadic `sqlite3_db_config` binding.
- `Connection.transaction_state`, `is_read_only`, `db_name`, `release_memory` and `cache_flush`;
  `slight.version()` and `version_number()` report the loaded libsqlite3.
- `Connection.register_wal_hook` / `clear_wal_hook`, with a `Wal` handle that can checkpoint.
- `Connection.set_collation_needed` / `clear_collation_needed` to define collations on demand.
- `Connection.file()` returns a `DatabaseFile` for `sqlite3_file_control` operations (data
  version, persistent WAL, chunk size, size hint, reserve bytes, has-moved, power-safe overwrite,
  mmap size, and the size limit of a `memdb` database).
- `Connection.unsafe_serialize_no_copy()`, a view of SQLite's own buffer for a database loaded with
  `deserialize()`, without copying it.
- `slight.trace.config_log` / `clear_config_log` set the process-wide SQLite error log callback
  (`SQLITE_CONFIG_LOG`).
- An experimental `Cursor` (`slight.experimental`, also exported from `slight`), from
  `Connection.cursor(sql, params)` or `Statement.cursor(params)`: it owns the running query, so the
  compiler rejects row data used after the cursor has moved on.
- `register_auto_extension`, `cancel_auto_extension` and `reset_auto_extension` in
  `slight.load_extension`.
- Virtual table helpers in `slight.vtab`: `IndexInfo` (with `IndexConstraint`, `IndexConstraintOp`,
  `IndexOrderBy`) and `FilterArgs` wrap the raw xBestIndex and xFilter arguments. `create_module` and
  `make_read_only_module` take `eponymous_only=True` for table-valued-function-only modules.

### Fixed

- `sqlite3_set_clientdata` with no destructor could pass SQLite a garbage pointer instead of NULL, which it then
  called. `Connection.remove_client_data` was not affected.
- Savepoint names are now quoted. A name that was a keyword or contained spaces was a syntax error, and one
  containing `;` ran the rest of the name as SQL.
- The documentation said new connections have a 5000ms busy timeout. They have none; call `busy_timeout()` to
  set one.
- A `transaction()` that failed to begin because one was already open rolled back the open transaction, so
  later writes ran in autocommit mode. A failed `savepoint()` did the same to an open savepoint with the same
  name. Both now raise the error and leave the outer one untouched.
- `Connection.transaction_state` crashed when called without a schema name, and returned the wrong
  database's state with one. It now raises a `SqliteError` for a schema that isn't attached, as
  rusqlite does, rather than reporting `none`.
- `ChangeSetItem.to_owned` (and so `copy()` while looping over a changeset) read old values for an
  INSERT and new values for a DELETE, which SQLite rejects with `SQLITE_MISUSE`. It now reads old
  values for an UPDATE or DELETE and new values for an INSERT or UPDATE.
- Low-level bindings that could not be used as declared: `txn_state` reported an unknown database
  as a write transaction (it now returns `None`) and couldn't ask about all databases;
  `file_control` had an origin parameter that could never be inferred; `wal_hook` and
  `collation_needed` couldn't be cleared (they now take nullable pointers);
  `cancel_auto_extension` took a pointer to a function instead of the function, and
  `reset_auto_extension` returned a result SQLite never sets; `column_database_name`,
  `column_table_name` and `column_origin_name` took an optional statement pointer.
- Aggregate and window functions: `init_fn` was never called, because SQLite hands back zeroed memory
  rather than NULL on the first `xStep`. The accumulator is now created by `init_fn`, stored on the Mojo heap
  and destroyed in `xFinal`, so non-trivial accumulators (`String`, `List`, ...) work per group and no
  longer leak. An aggregate over zero rows, or a window `xValue` before any step, now uses `init_fn` instead
  of failing with an out-of-memory error.
- Executing or querying a statement without the parameters it needs now raises instead of silently binding
  NULL.
- Reading an integer into a narrower type (e.g. `300` as `UInt8`) raises `FromSQLError.out_of_range` instead
  of wrapping, and binding an integer outside the `Int64` range (e.g. a `UInt64` above `Int64.max`) raises
  `ToSQLError.out_of_range`.
- `as_float64()` and `Float64`/`Float32` columns accept INTEGER values, as SQLite returns for e.g. `sum()`
  over an INTEGER column.
- A zero-length BLOB column or argument is read as an empty BLOB instead of NULL or an error.
- `prepare()` no longer leaks the prepared statements when it rejects SQL containing multiple statements or a
  syntax error after the first one.
- `SqliteResult` described `SQLITE_NOTADB` as `SQLITE_NOTFOUND`.

## [0.3.1] - 2026-09-17

### Changed

#### Breaking

- Requires Mojo `>=1.1.0,<1.2.0`, and updated for the Mojo 1.1.0 standard library
  (`CStringSpan` is now `CStringSpan`).

[0.7.0]: https://github.com/thatstoasty/slight/compare/v0.3.1...HEAD
[0.3.1]: https://github.com/thatstoasty/slight/compare/v0.3.0...v0.3.1
