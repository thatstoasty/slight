#!/bin/sh
# Build every test with libsqlite3 linked statically (`-D SQLITE_STATIC`) and run it.
#
# `mojo run` cannot link an archive, so each test is built with `mojo build`. The binaries run
# without `CONDA_PREFIX` or `SQLITE_LIB_PATH`, so a call that still went through `dlopen` would
# abort instead of silently using the shared library.
#
# Usage: SQLITE_STATIC_LIB=/path/to/libsqlite3.a scripts/test_static.sh
set -eu

lib="${SQLITE_STATIC_LIB:?set SQLITE_STATIC_LIB to the path of libsqlite3.a (see scripts/build_static_sqlite.sh)}"
out=build/test-static
mkdir -p "$out"

# The archive's own dependencies, which a shared libsqlite3 would have brought in itself.
case "$(uname -s)" in
    Linux) sys_libs="-Xlinker -lm -Xlinker -lpthread -Xlinker -ldl" ;;
    *) sys_libs="" ;;
esac

failed=""
for test in test/test_*.mojo; do
    name="$(basename "$test" .mojo)"
    echo "== $name"
    # shellcheck disable=SC2086
    if ! mojo build -D SQLITE_STATIC -D ASSERT=all -I . "$test" -o "$out/$name" -Xlinker "$lib" $sys_libs; then
        failed="$failed $name(build)"
        continue
    fi
    if ! env -u CONDA_PREFIX -u SQLITE_LIB_PATH "$out/$name"; then
        failed="$failed $name"
    fi
done

if [ -n "$failed" ]; then
    echo "Failed:$failed"
    exit 1
fi
