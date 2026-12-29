"""Use slight with libSQL, Turso's fork of SQLite, instead of SQLite itself.

libSQL keeps SQLite's C API, so slight needs no changes: point it at another library. This example then uses
something SQLite doesn't have, libSQL's built-in vector search.

From this directory, `pixi run run` runs this example. The first time, pixi builds the libSQL package in recipe/.
"""
from std import os
from std.os.path import exists
from std.sys import CompilationTarget

from slight import Connection, Row


def get_text(row: Row) raises -> String:
    return row.get[String](0)


def main() raises:
    comptime suffix = "dylib" if CompilationTarget.is_macos() else "so"
    var prefix = os.getenv("CONDA_PREFIX")
    var path = String(t"{prefix}/lib/liblibsql.{suffix}")
    if not exists(path):
        print("libSQL is not installed:", path)
        print("Run `pixi run run` from examples/libsql, whose environment includes it.")
        return

    # 1. Choose the library. slight loads it on first use and keeps it for the life of the process, so set this
    #    before opening a connection. Setting SQLITE_LIB_PATH in the shell, or building with
    #    `-D SQLITE_LIB_PATH=...`, works too and needs no code.
    if not os.setenv("SQLITE_LIB_PATH", path):
        raise Error("could not set SQLITE_LIB_PATH")

    var db = Connection.open_in_memory()

    # libSQL reports the version of SQLite it is based on. Its source ID ends in "alt1", which marks a modified SQLite.
    print("SQLite version:", db.one_row("SELECT sqlite_version()", get_text))
    print("Source ID:", db.one_row("SELECT sqlite_source_id()", get_text))

    # 2. Store vectors. F32_BLOB(3) is a column of three 32-bit floats, and `libsql_vector_idx` indexes it for
    #    approximate nearest neighbor search. Everything else is slight as usual.
    db.execute_batch("""
    CREATE TABLE movies(id INTEGER PRIMARY KEY, title TEXT NOT NULL, embedding F32_BLOB(3));
    CREATE INDEX movies_idx ON movies(libsql_vector_idx(embedding, 'metric=cosine'));
    """)
    var movies = [
        ("Alien", "[0.9, 0.1, 0.0]"),
        ("The Thing", "[0.8, 0.3, 0.1]"),
        ("Paddington", "[0.0, 0.2, 0.9]"),
        ("Toy Story", "[0.1, 0.4, 0.8]"),
    ]
    for movie in movies:
        _ = db.execute("INSERT INTO movies(title, embedding) VALUES (?, vector32(?))", (movie[0], movie[1]))

    # 3. Search. `vector_top_k` returns the rowids of the closest rows, found with the index.
    var stmt = db.prepare("""
    SELECT title, vector_distance_cos(embedding, vector32(?1)) AS distance, vector_extract(embedding)
    FROM vector_top_k('movies_idx', vector32(?1), 2) AS nearest
    JOIN movies ON movies.id = nearest.id
    ORDER BY distance
    """)
    print("Closest to [1, 0, 0]:")
    for row in stmt.query(("[1, 0, 0]",)):
        print(" ", row.get[String](0), "| distance", row.get[Float64](1), "|", row.get[String](2))
