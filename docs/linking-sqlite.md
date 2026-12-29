# Loading and Linking SQLite

[← README](../README.md)

Choose which SQLite library a program loads, or build SQLite into the program.

- [Configuring the SQLite Library Path](#configuring-the-sqlite-library-path)
- [Linking SQLite Statically](#linking-sqlite-statically)

## Configuring the SQLite Library Path

`slight` dynamically loads the SQLite3 shared library (`libsqlite3.dylib` on macOS, `libsqlite3.so` on Linux) at runtime. By default, it looks in `$CONDA_PREFIX/lib`. `pixi run` and `pixi shell` set `CONDA_PREFIX` to your project's environment, so no configuration is needed there. If you run a program outside pixi, or your SQLite library is installed elsewhere, set the path in one of two ways:

### Option 1: Compilation Argument

Pass the path as a `-D` flag when compiling with `mojo`:

```bash
# macOS
mojo -I . -D SQLITE_LIB_PATH=/usr/local/lib/libsqlite3.dylib my_app.mojo

# Linux
mojo -I . -D SQLITE_LIB_PATH=/usr/lib/x86_64-linux-gnu/libsqlite3.so my_app.mojo
```

The compiled program always uses this path.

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
3. **Conda environment** (`$CONDA_PREFIX/lib/libsqlite3.dylib` or `.so`) — used as a fallback

If none of these is set, the program aborts the first time it uses SQLite.

## Linking SQLite Statically

With static linking, the program contains SQLite and needs no `libsqlite3` at runtime. Build with `-D SQLITE_STATIC` and pass a static archive to the linker:

```bash
# macOS
mojo build -I . -D SQLITE_STATIC my_app.mojo -o my_app -Xlinker /path/to/libsqlite3.a

# Linux: the archive also needs libm, libpthread and libdl
mojo build -I . -D SQLITE_STATIC my_app.mojo -o my_app -Xlinker /path/to/libsqlite3.a \
    -Xlinker -lm -Xlinker -lpthread -Xlinker -ldl
```

To build an archive, clone this repository, download the [SQLite amalgamation](https://sqlite.org/download.html) and compile it with the same options as conda-forge's build:

```bash
pixi run download_sqlite 3.55.0  # -> build/sqlite-amalgamation-3550000/sqlite3.c
pixi run build_static build/sqlite-amalgamation-3550000/sqlite3.c  # -> build/sqlite-static/libsqlite3.a
```

`build_static` takes these options. To see the default compile options, run `python3 scripts/build_static_sqlite.py --help`.

- `-D NAME[=VALUE]` adds or changes a compile option.
- `-U NAME` drops a default option.
- `--no-defaults` starts with no options.
- `--force` rebuilds an existing archive.

Static linking has some limits:

- It needs `mojo build`. `mojo run` ignores `-Xlinker`, and uses whatever `libsqlite3` is already loaded in the process, if any.
- A function your archive was built without (for example `sqlite3session_*` without `SQLITE_ENABLE_SESSION`) fails at link time if your program calls it, instead of raising `FunctionUnavailableError` at runtime. Functions you never call are not linked.
- `SQLITE_LIB_PATH` is ignored in a static build.
