# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

`slight` is a Mojo wrapper around the SQLite3 C library (package name `slight`, repo `mojo-sqlite3`). By default it loads `libsqlite3` at runtime with `dlopen`; with `-D SQLITE_STATIC` it links a static archive instead — see "FFI: dynamic loading and static linking" below.

## Commands

This project uses `pixi` for all tasks, defined in [pixi.toml](pixi.toml).

```bash
pixi run tests                  # test/unit and test/integration, with mojo-pytest
pixi run unit_tests             # test/unit only
pixi run integration_tests      # test/integration only
pixi run all_tests              # tests + readme_example_tests + cabi_tests
pixi run download_sqlite 3.55.0  # downloads the SQLite amalgamation to build/sqlite-amalgamation-3550000/
pixi run build_static build/sqlite-amalgamation-3550000/sqlite3.c  # -> build/sqlite-static/libsqlite3.a
pixi run static_tests           # runs every test with sqlite linked statically, from that archive or `pixi run static_tests path/to/lib.a`
pixi run readme_example_tests   # builds and runs the Mojo code blocks in README.md and docs/ with mojo-pytest (```mojo no_run: build only; ```mojo snippet: skipped)
pixi run precompile_check       # precompiles slight with -Werror
pixi run cabi_tests             # test/cabi: checks constants and struct layouts against the installed sqlite3.h (not part of `tests`)
pixi run examples               # runs examples/*.mojo plus the examples/csvtab and examples/load_extension projects
pixi run benchmarks             # runs benchmarks/run.mojo
pixi run format                 # mojo format slight + isort (lint env)
pixi run lint_docs              # mojo doc -Werror: missing or incomplete doc strings
pixi run -e lint check_imports  # scripts/check_unused_imports.py
```

Tests are in three directories:

- `test/unit`: tests that only need an in-memory database. A file whose tests mostly do stays here even if one of them writes a temporary file.
- `test/integration`: tests that need more: files on disk (`data/` has the CSV fixture and the extension that `test_extension.py` builds), connections that lock each other out, or another libsqlite3.
- `test/cabi`: `test_cabi.py` and `test_api_routines.py`, which compare slight's C declarations with `sqlite3.h` and `sqlite3ext.h`. Only `pixi run cabi_tests` runs it.

`pytest.ini` makes the first two the default and adds `test` to the import path for `test/harness.mojo`. Arguments after `pixi run tests` go to pytest: a file, a directory or `file::test_name` to run only that, `-k TEXT`, `-x`, `-v`. To run a single test file without pytest:

```bash
mojo -D ASSERT=all -I . -I test test/unit/test_connection.mojo
```

mojo-pytest builds each test file with `mojo build` and runs each test in its own process, so a crash fails one test. `mojo run` can hide bugs that `mojo build` exposes (for example a value destroyed before a raw pointer derived from it is used). A test file's `main` calls `run_suite(TestSuite.discover_tests[__functions_in_module()]())` from `test/harness.mojo`, which just calls `.run()` unless `scripts/run_tests.mojo`, a runner that doesn't need pytest, passes it `--report <path>`. A file without tests (the plain-script vtab tests) passes by exiting 0.

`test/unit/test_property_round_trip.mojo` uses `mozz`, which must stay out of slight's own dependencies and the default environment; the `tests` environment has it.

User documentation: `README.md` covers installation and everyday use, and `docs/*.md` holds one guide per topic. Links from the README to `docs/` are full GitHub URLs, because relative ones break where the README is shown elsewhere. Links inside `docs/` are relative. When adding a section to a guide, add it to the contents list at the top of the guide and to the README's Guides table.

Pre-commit hooks (`.pre-commit-config.yaml`) run `format`, `lint_docs` and `check_imports`; CI does not auto-fix formatting.

CI: `.github/workflows/test.yml` runs `cabi_tests`, `precompile_check`, `unit_tests`, `integration_tests`, `examples`, `readme_example_tests`, and `static_tests` (against an archive built from the SQLite amalgamation) on linux-64, osx-arm64 and linux-aarch64. `.github/workflows/lint.yml` fails if `pixi run format` changes `slight/`, and runs `lint_docs`.

## Architecture

### Layering

```
slight/sqlite3/types.mojo    FFI typedefs (Imm/MutExternalPointer, _NULL_PTR), SQLITE_LINK_STATIC, FunctionUnavailableError, CFunctionPointer, variadic helpers
slight/sqlite3/handle.mojo   `sqlite3_handle`: dlopens libsqlite3 and caches every function pointer (dynamic mode only)
slight/sqlite3/api.mojo      `sqlite()`: lazily-initialized process-global `sqlite3_handle`
slight/sqlite3/<area>.mojo   one free function per C API, plus that area's opaque types and constants
                             (db, statement, context, value, session, vtab, hooks, ...); the only code that calls C
        ↓
slight/inner_connection.mojo `InnerConnection`: owns the `sqlite3*`
slight/raw_statement.mojo    `RawStatement`: owns a `sqlite3_stmt*`
slight/<feature>.mojo        session, hooks, backup, blob, trace, serialize, ...: safe wrappers over slight/sqlite3/
        ↓
slight/connection.mojo       `Connection`: public API, wraps `InnerConnection`
slight/statement.mojo        `Statement`: public API, wraps `RawStatement`, exposes `.query()`/`.query[T]()`
slight/row.mojo              `Row`, `Rows`, `MappedRows`, `TypedRows`: result iteration and column access
```

`slight/c/` only holds `stdio.mojo` (libc `fopen`/`fread` for the CSV reader); it is not part of the SQLite bindings.

To add a SQLite C API: write the wrapper in the matching `slight/sqlite3/<area>.mojo` (both branches; see "FFI" below), then the safe method on `InnerConnection`/`RawStatement` or the feature module, then the public method on `Connection`/`Statement`. `InnerConnection` and `RawStatement` are not meant for library consumers.

### Type conversion traits

- `slight/types/to_sql.mojo` — `ToSQL` trait, Mojo → SQLite type mapping for binding parameters.
- `slight/types/from_sql.mojo` — `FromSQL` trait, SQLite → Mojo type mapping for reading columns.
- `slight/types/value_ref.mojo` — borrowed reference to a SQLite value (used in scalar/aggregate function args).
- `slight/params.mojo` — `Params` trait; `Tuple` supports heterogeneous positional params, `List`/`Dict` require homogeneous types (no trait objects yet — see docs/design-notes.md for the long-term plan here). Methods that take `params` check them with `_assert_params` and bind them with `_bind_params`, which falls back to iterating over an `Iterable`/`IterableOwned` of `ToSQL` elements when the type isn't `Params`.

Both `ToSQL`/`FromSQL` and `Params`/`RowIndex` conformance are currently checked with comptime asserts inside functions that accept `AnyType`, rather than enforced in the signature itself — a known limitation tracked in docs/design-notes.md, not a bug to "fix" casually.

### Structs or enums for SQLite codes

When wrapping a set of SQLite integer codes, choose by where the values come from:

- **Combined with `|`** (`OpenFlag`, `PrepFlag`, `FunctionFlags`, `TraceEventCodes`, `ApplyFlags`): a struct around the integer. A combination isn't any single case.
- **Returned by SQLite, and the set can grow** (`SqliteResult`): a struct, so a code slight doesn't name survives instead of aborting.
- **Returned by SQLite, and the set is fixed** (`DataType`, `UpdateOperation`, `ConflictType`): an `enum` with `code()` and an `__init__` from the raw code that aborts on anything else.
- **Only passed to SQLite** (`Limit`, `DbConfig`, `StatementStatus`): an `enum` with `code()` and no conversion from an integer. An option newer than slight can't be used until a case is added, so compare the cases with `sqlite3.h` when SQLite is updated: `cabi_tests` checks the values slight declares, not whether any are missing.

Mojo enum cases can't be given integer values, so `code()` matches each case to its code. Enums can't be `TrivialRegisterPassable`; make them `ImplicitlyCopyable`.

### UDFs (`slight/functions.mojo`, `slight/context.mojo`)

Scalar/aggregate/window SQL functions are registered via `Connection.create_scalar_function[...]`, `create_aggregate_function[...]`, `create_window_function[...]`, all parameterized on Mojo function pointers (not closures with captured state for the per-row callback — accumulator state for aggregates is threaded through `Context` instead). `Context` (`context.mojo`) is the handle passed to UDF callbacks for argument access and result reporting.

Each of these also has typed overloads without `n_arg`, which take plain Mojo functions (or the methods of an `AggregateState`) and convert arguments and results by type. There is one per number of arguments, generated by `scripts/generate_typed_functions.py` into the marked regions of `functions.mojo` and `connection.mojo`: change the script, not the regions, then run it and `pixi run format`.

### Virtual tables (`slight/vtab/`)

`vtab.mojo` provides the generic machinery for implementing SQLite virtual tables in Mojo: callback types (`VTabConnectFn`, `VTabBestIndexFn`, `VTabOpenFn`, `VTabFilterFn`, `VTabUpdateFn`, ...) registered with `Connection.create_module[...]`. `index_info.mojo` and `update.mojo` wrap the xBestIndex/xFilter and xUpdate arguments. The built-in tables are `csvtab.mojo` (CSV-backed; `test/integration/test_csvtab*.mojo`, `benchmarks/functions/bench_csvtab.mojo`), `series.mojo` (`generate_series`), `array.mojo` (`rarray`) and `vtablog.mojo` (logs every call).

### Resource ownership

Several types opt out of implicit destruction with `not Deinitable else "message"` in their conformance list (`InnerConnection`, `RawStatement`, `ExtensionLoadGuard`, `Blob`, `Backup`), so the compiler forces an explicit cleanup call (`.close()`, `.finalize()`, `.disable_extension_loading()`, `.finish()`). This is intentional for FFI resources where forgetting cleanup is a real footgun. Don't "simplify" these into regular destructors.

A type that holds a raw C pointer obtained from another Mojo value must carry that value's origin as a parameter (as `ChangeSetItem[origin]` does for `ChangeSetIter`). Otherwise Mojo destroys the owner after its last visible use, its destructor frees the C object, and the raw pointer dangles. This usually shows up only under `mojo build`.

### FFI: dynamic loading and static linking

Every C call lives in a free function in `slight/sqlite3/*.mojo`, and each one branches on `comptime if SQLITE_LINK_STATIC` (`slight/sqlite3/types.mojo`, set by `-D SQLITE_STATIC`):

- **Dynamic (default):** `sqlite()` (`slight/sqlite3/api.mojo`) lazily builds the process-global `sqlite3_handle` (`slight/sqlite3/handle.mojo`), which `dlopen`s `libsqlite3.{dylib,so}` once and caches every function pointer. The path resolves in this order: `-D SQLITE_LIB_PATH=...` → `SQLITE_LIB_PATH` env var → `$CONDA_PREFIX/lib/libsqlite3.{dylib,so}` (`pixi run` sets `CONDA_PREFIX` to `.pixi/envs/default`; with none of these set, loading aborts). Core functions are required at load; optional ones (deprecated, compile-option-dependent, or newer) are `Optional` fields and their wrappers raise `FunctionUnavailableError` when missing.
- **Static:** the wrapper calls `external_call["sqlite3_x", RetType](...)`, resolved by the linker (`mojo build ... -Xlinker libsqlite3.a`). `sqlite()` has a `comptime assert` so a call site that skips the branch is a compile error. Optional functions become link-time requirements, but only for functions the program actually calls. `mojo run` can't link an archive, so static mode is tested with `pixi run static_tests`, which passes the static flags to mojo-pytest with `--mojo-build-args` and sets `SQLITE_LIB_PATH` to a missing file so a stray `dlopen` aborts; `scripts/download_sqlite_amalgamation.py` (`pixi run download_sqlite <version>`) fetches the amalgamation and `scripts/build_static_sqlite.py` (`pixi run build_static`) builds the archive; its compile options default to conda-forge's and are changed with `-D`/`-U`/`--no-defaults`. Both skip work whose output already exists (`build_static --force` rebuilds).

- **Loadable extension:** `mojo build --emit shared-lib -D SQLITE_EXTENSION=<name>` uses the dynamic branch, but `sqlite3_handle` is filled from the `sqlite3_api_routines` table SQLite passes to the entry point instead of `dlopen`. `slight/sqlite3/api_routines.mojo` lists the table's slots and the version each appeared in (checked by `test/cabi/test_api_routines.py`); `slight/extension.mojo` has `init_extension`, which installs the handle and calls the extension's `register` with a borrowed `Connection`. Functions missing from the table (session, pre-update, `sqlite3_config`) must be `_try_resolve`d, or every extension fails to load. The handle is a Mojo runtime global named after the extension, deliberately without a cleanup callback, because SQLite can unmap the library. `test/integration/test_extension.py` builds `test/integration/data/probe_extension.mojo` and loads it from Python.

When adding a C API wrapper, add both branches: the `sqlite3_handle` field + `_resolve`/`_try_resolve` for dynamic, and the `external_call` for static.

`external_call` declares one C prototype per symbol, so every static call to a symbol must pass the same argument types. Passing a callback (a thin `abi("C")` function) in one call and `_NULL_PTR` in another fails with "existing function with conflicting signature"; declare a callback that may be NULL as `Optional[CFunctionPointer[CallbackFn]]` (`types.mojo`) and pass `None`. Never pass or store a plain `Optional[CallbackFn]`: it is wider than a C function pointer, and `None` can reach C as garbage.

Variadic C functions (`sqlite3_config`, `sqlite3_db_config`, `sqlite3_log`, `sqlite3_vtab_config`): the static branch passes `num_fixed_args=N` to `external_call` so the compiler emits a real variadic call. `_DLCallable` can only make fixed-argument calls, so the dynamic branch keeps the `_VARIADIC_ARGS_ON_STACK`/`_VARIADIC_PAD` workaround for Apple ARM64, which passes variadic arguments on the stack.

## Known, accepted limitations

`docs/design-notes.md` documents intentional API limitations, and the README's Known Limitations section summarizes the ones users meet: loose `AnyType` + comptime-assert trait checking for `Params`/`Row.get` (`RowIndex`)/`ToSQL`/`FromSQL`, column accessors (`_unsafe_column_text`, `_unsafe_column_blob`, `Row.unsafe_get_ref`) whose results are only bounded by the statement even though SQLite invalidates them on the next `step`/`reset`, and `RowTransformFn` not being parameterized on connection/statement origins. These are deliberate trade-offs given current Mojo trait/origin limitations, not oversights. Read that section before "fixing" any of them.
