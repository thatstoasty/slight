#!/bin/sh
# Compile the SQLite amalgamation into a static archive for `-D SQLITE_STATIC` builds.
#
# conda-forge's `sqlite` package ships only the shared library, so static builds need their own
# `libsqlite3.a`. The options mirror conda-forge's build, which the test suite runs against.
#
# Usage: scripts/build_static_sqlite.sh <path/to/sqlite3.c> [output dir, default: build/sqlite-static]
set -eu

src="${1:?usage: $0 <path/to/sqlite3.c> [output dir]}"
out="${2:-build/sqlite-static}"
mkdir -p "$out"

${CC:-cc} -c -O2 -fPIC \
    -DSQLITE_THREADSAFE=1 \
    -DSQLITE_DQS=0 \
    -DSQLITE_USE_URI=1 \
    -DSQLITE_ENABLE_COLUMN_METADATA \
    -DSQLITE_ENABLE_DBSTAT_VTAB \
    -DSQLITE_ENABLE_EXPLAIN_COMMENTS \
    -DSQLITE_ENABLE_FTS3 \
    -DSQLITE_ENABLE_FTS3_PARENTHESIS \
    -DSQLITE_ENABLE_FTS3_TOKENIZER \
    -DSQLITE_ENABLE_FTS4 \
    -DSQLITE_ENABLE_FTS5 \
    -DSQLITE_ENABLE_GEOPOLY \
    -DSQLITE_ENABLE_MATH_FUNCTIONS \
    -DSQLITE_ENABLE_PERCENTILE \
    -DSQLITE_ENABLE_PREUPDATE_HOOK \
    -DSQLITE_ENABLE_RTREE \
    -DSQLITE_ENABLE_SESSION \
    -DSQLITE_ENABLE_STAT4 \
    -DSQLITE_ENABLE_STMTVTAB \
    -DSQLITE_ENABLE_UNLOCK_NOTIFY \
    -DSQLITE_LIKE_DOESNT_MATCH_BLOBS \
    -DSQLITE_MAX_EXPR_DEPTH=10000 \
    -DSQLITE_SOUNDEX \
    -o "$out/sqlite3.o" "$src"
rm -f "$out/libsqlite3.a"
ar rcs "$out/libsqlite3.a" "$out/sqlite3.o"
rm "$out/sqlite3.o"
echo "$out/libsqlite3.a"
