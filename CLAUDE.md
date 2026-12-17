# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

`slight` is a Mojo wrapper around the SQLite3 C library (package name `slight`, repo `mojo-sqlite3`). By default it loads `libsqlite3` at runtime with `dlopen`; with `-D SQLITE_STATIC` it links a static archive instead — see "FFI: dynamic loading and static linking" below.

## Commands

This project uses `pixi` (not plain shell scripts) for all tasks, defined in [pixi.toml](pixi.toml).

```bash
pixi run tests        # runs every test/test_*.mojo file
SQLITE_STATIC_LIB=/path/to/libsqlite3.a pixi run tests_static  # builds + runs every test with sqlite linked statically
pixi run examples      # runs every examples/*.mojo file
pixi run benchmarks    # runs every benchmarks/*.mojo file
pixi run format        # mojo format slight --line-length 120
pixi run lint_docs     # mojo doc --Werror --diagnose-missing-doc-strings -o /dev/null ./slight
pixi run build         # pixi build -o .
```

To run a single test file directly (not through the `tests` task):

```bash
mojo -D ASSERT=all -I . test/test_connection.mojo
```

All `tests`/`examples`/`benchmarks` tasks simply `find <dir> -name "test_*.mojo" -exec mojo ... {} \;`, so an individual file can always be invoked the same way the task does, just pointed at one file.

Pre-commit hooks (`.pre-commit-config.yaml`) run `pixi run format` and `pixi run lint_docs` — run these before committing since CI does not auto-fix formatting.

CI (`.github/workflows/test.yml`) runs `pixi run tests` on linux-64, osx-arm64, and linux-aarch64 whenever `slight/**` or `pixi.toml` changes.

## Architecture

### Layering

```
slight/c/raw_bindings.mojo   raw extern "C" FFI declarations matching sqlite3.h, loaded via DLHandle
slight/c/types.mojo          opaque pointer/callback typedefs (sqlite3_stmt, sqlite3_context, callback fn types, ...)
slight/bindings.mojo         `sqlite3` struct: thin per-function wrappers around raw_bindings, adds error/null handling
slight/api.mojo              `sqlite()` — lazily-initialized process-global handle to the `sqlite3` bindings struct
        ↓
slight/raw_statement.mojo    `RawStatement` — owns a `sqlite3_stmt*`, thin wrapper calling sqlite()
slight/inner_connection.mojo `InnerConnection` — owns a `sqlite3*`, all the actual FFI call sites for the connection
        ↓
slight/connection.mojo       `Connection` — public-facing API wrapping `InnerConnection`
slight/statement.mojo        `Statement` — public-facing API wrapping `RawStatement`, exposes `.query()`/`.query[T]()`
slight/row.mojo              `Row`, `Rows`, `MappedRows`, `TypedRows` — result iteration and column access
```

`Connection` and `Statement` are the user-facing types; `InnerConnection` and `RawStatement` hold the raw pointers and are not meant to be used directly by library consumers. When adding a new SQLite C API, the call site goes in `inner_connection.mojo` (connection-level) or `raw_statement.mojo` (statement-level), and the public method goes on `Connection`/`Statement` respectively.

### Type conversion traits

- `slight/types/to_sql.mojo` — `ToSQL` trait, Mojo → SQLite type mapping for binding parameters.
- `slight/types/from_sql.mojo` — `FromSQL` trait, SQLite → Mojo type mapping for reading columns.
- `slight/types/value_ref.mojo` — borrowed reference to a SQLite value (used in scalar/aggregate function args).
- `slight/params.mojo` — `Params` trait; `Tuple` supports heterogeneous positional params, `List`/`Dict` require homogeneous types (no trait objects yet — see README TODO section for the long-term plan here).

Both `ToSQL`/`FromSQL` and `Params`/`RowIndex` conformance are currently checked with comptime asserts inside functions that accept `AnyType`, rather than enforced in the signature itself — a known limitation tracked in the README TODO list, not a bug to "fix" casually.

### UDFs (`slight/functions.mojo`, `slight/context.mojo`)

Scalar/aggregate/window SQL functions are registered via `Connection.create_scalar_function[...]`, `create_aggregate_function[...]`, `create_window_function[...]`, all parameterized on Mojo function pointers (not closures with captured state for the per-row callback — accumulator state for aggregates is threaded through `Context` instead). `Context` (`context.mojo`) is the handle passed to UDF callbacks for argument access and result reporting.

### Virtual tables (`slight/vtab/`)

`vtab.mojo` provides the generic `VTab`/`VTabCursor` machinery (`VTabConnectFn`, `VTabBestIndexFn`, `VTabOpenFn`, `VTabFilterFn`, etc.) for implementing SQLite virtual tables in Mojo. `csvtab.mojo` is a concrete example (a CSV-backed virtual table) and is exercised by `test/test_csvtab*.mojo` and `benchmarks/bench_csvtab.mojo`.

### Resource ownership

Several types use `@explicit_destroy` (e.g. `RawStatement`, `ExtensionLoadGuard`) to make the compiler enforce that a cleanup method is called explicitly (`.finalize()`, `.disable_extension_loading()`) rather than relying on implicit destructors — this is intentional for FFI resources where forgetting cleanup is a real footgun. Don't "simplify" these into regular destructors without understanding why explicit destroy was chosen.

### FFI: dynamic loading and static linking

Every C call lives in a free function in `slight/sqlite3/*.mojo`, and each one branches on `comptime if SQLITE_LINK_STATIC` (`slight/sqlite3/types.mojo`, set by `-D SQLITE_STATIC`):

- **Dynamic (default):** `sqlite()` (`slight/sqlite3/api.mojo`) lazily builds the process-global `sqlite3_handle` (`slight/sqlite3/handle.mojo`), which `dlopen`s `libsqlite3.{dylib,so}` once and caches every function pointer. The path resolves in this order: `-D SQLITE_LIB_PATH=...` → `SQLITE_LIB_PATH` env var → `$CONDA_PREFIX/lib/libsqlite3.{dylib,so}` (`pixi run` sets `CONDA_PREFIX` to `.pixi/envs/default`; with none of these set, loading aborts). Core functions are required at load; optional ones (deprecated, compile-option-dependent, or newer) are `Optional` fields and their wrappers raise `FunctionUnavailableError` when missing.
- **Static:** the wrapper calls `external_call["sqlite3_x", RetType](...)`, resolved by the linker (`mojo build ... -Xlinker libsqlite3.a`). `sqlite()` has a `comptime assert` so a call site that skips the branch is a compile error. Optional functions become link-time requirements, but only for functions the program actually calls. `mojo run` can't link an archive, so static mode is tested with `pixi run tests_static` (`scripts/test_static.sh`), which builds each test; `scripts/build_static_sqlite.sh` builds the archive from the amalgamation.

When adding a C API wrapper, add both branches: the `sqlite3_handle` field + `_resolve`/`_try_resolve` for dynamic, and the `external_call` for static.

Variadic C functions (`sqlite3_config`, `sqlite3_db_config`, `sqlite3_log`, `sqlite3_vtab_config`): the static branch passes `num_fixed_args=N` to `external_call` so the compiler emits a real variadic call. `_DLCallable` can only make fixed-argument calls, so the dynamic branch keeps the `_VARIADIC_ARGS_ON_STACK`/`_VARIADIC_PAD` workaround for Apple ARM64, which passes variadic arguments on the stack.

## Untracked TODOs worth knowing about

The README's TODO section documents several intentional, currently-accepted API limitations (loose `AnyType` + comptime-assert trait checking for `Params`/`Row.get`/`ToSQL`/`FromSQL`, no `collect()` on row iterators pending conditional conformance, some possibly-incorrect origins on `ValueRef`). These are deliberate trade-offs given current Mojo trait/extension system limitations, not oversights — read that section before "fixing" any of them.
