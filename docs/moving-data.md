# Moving Data

[← README](../README.md)

Copy databases, stream large values, and replay changes on another database.

- [Backup](#backup)
- [Serialization](#serialization)
- [Incremental BLOB I/O](#incremental-blob-io)
- [Sessions and ChangeSets](#sessions-and-changesets)

## Backup

SQLite's [online backup API](https://www.sqlite.org/backup.html) copies the contents of one database connection into another while the source remains usable. This is the primary way to back up or duplicate an in-memory database, since it has no file on disk to copy directly.

For the common case of copying an entire database in one call, use `backup_to`:

```mojo
from slight import Connection

def main() raises:
    var source = Connection.open_in_memory()
    source.execute_batch("""
        CREATE TABLE users (id INTEGER PRIMARY KEY, name TEXT);
        INSERT INTO users VALUES (1, 'Alice');
        INSERT INTO users VALUES (2, 'Bob');
    """)

    var dest = Connection.open_in_memory()
    source.backup_to(dest)

    var stmt = dest.prepare("SELECT id, name FROM users ORDER BY id")
    for row in stmt.query():
        print(row.get[Int](0), ":", row.get[String](1))
```

To copy a few pages at a time, so that the source stays responsive, use `backup` to get a `Backup` handle and step it yourself:

```mojo
from slight import Connection

def main() raises:
    var source = Connection.open_in_memory()
    source.execute_batch("CREATE TABLE t (value INTEGER)")

    var dest = Connection.open_in_memory()
    var backup = source.backup(dest)

    # Copy 5 pages at a time until the backup is complete.
    try:
        while backup.step(5):
            print("remaining pages:", backup.remaining(), "/", backup.page_count())
    finally:
        backup^.finish()
```

You must finish a `Backup` with `finish()`, or the program doesn't compile. Put the copy loop in `try` / `finally`, as above, to finish it even if a step raises.

`Backup.run_to_completion(pages_per_step, pause_ms, progress)` runs that loop for you. It sleeps between steps, and retries while either database is busy or locked. After each step it calls `progress` with a `Progress`, which has `remaining` and `page_count`. To stop the backup, raise from `progress`.

To copy to or from a file instead of another connection, use `backup_to_file` and `restore_from_file`:

```mojo
from slight import Connection
from slight.backup import Progress

def report(p: Progress) raises:
    print(p.page_count - p.remaining, "/", p.page_count)

def main() raises:
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE t (x); INSERT INTO t VALUES (1);")
    db.backup_to_file("snapshot.db", progress=report)

    var restored = Connection.open_in_memory()
    restored.restore_from_file("snapshot.db")
```

## Serialization

`serialize` copies a database into a byte buffer in the standard SQLite file format. `deserialize` loads such a buffer into a connection. Use them to snapshot, copy or send an in-memory database, which has no file on disk to copy.

```mojo
from slight import Connection

def main() raises:
    var db = Connection.open_in_memory()
    db.execute_batch("""
        CREATE TABLE users (id INTEGER PRIMARY KEY, name TEXT);
        INSERT INTO users VALUES (1, 'Alice');
        INSERT INTO users VALUES (2, 'Bob');
    """)

    # Serialize copies the database into an in-memory buffer.
    var data = db.serialize()

    # Deserialize loads that buffer into another connection, replacing its
    # current contents.
    var copy = Connection.open_in_memory()
    copy.deserialize(data.as_bytes())

    var stmt = copy.prepare("SELECT id, name FROM users ORDER BY id")
    for row in stmt.query():
        print(row.get[Int](0), ":", row.get[String](1))
```

Pass `read_only=True` to `deserialize` to load the buffer as a read-only database, rejecting any writes:

```mojo
from slight import Connection

def main() raises:
    var db = Connection.open_in_memory()
    db.execute_batch("""
        CREATE TABLE users (id INTEGER PRIMARY KEY, name TEXT);
        INSERT INTO users VALUES (1, 'Alice');
    """)
    var data = db.serialize()

    var snapshot = Connection.open_in_memory()
    snapshot.deserialize(data.as_bytes(), read_only=True)

    try:
        _ = snapshot.execute("DELETE FROM users")
    except e:
        print("Write rejected:", e)  # attempt to write a readonly database
```

- `serialize` returns a `SqliteMallocBuffer`, which frees its memory when it goes out of scope. `as_bytes()` gives a view of its contents.
- `deserialize` copies the bytes, so you can release the buffer as soon as it returns.
- A deserialized database is writable and can grow, unless you pass `read_only=True`.

## Incremental BLOB I/O

Use `blob_open` to read or write a large BLOB in chunks, instead of loading the whole value into memory:

```mojo
from slight import Connection

def main() raises:
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE images (id INTEGER PRIMARY KEY, data BLOB)")
    var original: List[Byte] = [1, 2, 3, 4, 5, 6, 7, 8]
    _ = db.execute("INSERT INTO images (id, data) VALUES (1, ?1)", [original.copy()])

    var blob = db.blob_open("images", "data", 1)
    try:
        print("size:", len(blob))

        # Read the first 4 bytes.
        var chunk = blob.read(4, offset=0)
        print("first 4 bytes:", chunk[0], chunk[1], chunk[2], chunk[3])
    finally:
        blob^.close()
```

A BLOB is writable by default, so you can change it in place. To open it for reading only, use `blob_open[read_only=True](...)`:

```mojo
from slight import Connection

def main() raises:
    var db = Connection.open_in_memory()
    db.execute_batch("CREATE TABLE images (id INTEGER PRIMARY KEY, data BLOB)")
    var original: List[Byte] = [1, 2, 3, 4, 5, 6, 7, 8]
    _ = db.execute("INSERT INTO images (id, data) VALUES (1, ?1)", [original.copy()])

    var blob = db.blob_open("images", "data", 1)
    var patch: List[Byte] = [9, 9, 9]
    try:
        blob.write(Span(patch), offset=2)
    finally:
        blob^.close()
```

You must close a `Blob` with `close()`, or the program doesn't compile. Use `try` / `finally`, as above, to close it even if an operation raises.

## Sessions and ChangeSets

The [session extension](https://www.sqlite.org/sessionintro.html) records the inserts, updates, and
deletes made to a database so they can be replayed on another copy, undone, or merged. Record changes
with a `Session`, then apply the resulting `ChangeSet` elsewhere with `Connection.apply()`:

```mojo
from slight import Connection
from slight.error import SlightError
from slight.session import ChangeSetItem, ConflictAction, ConflictType

def keep_existing(kind: ConflictType, item: ChangeSetItem) raises SlightError -> ConflictAction:
    print("conflict:", kind)
    return ConflictAction.omit

def main() raises:
    var schema = "CREATE TABLE users (id INTEGER PRIMARY KEY, name TEXT)"
    var primary = Connection.open_in_memory()
    var replica = Connection.open_in_memory()
    primary.execute_batch(schema)
    replica.execute_batch(schema)

    var session = primary.session()
    session.attach()  # Record every table; pass a name to record just one.
    _ = primary.execute("INSERT INTO users (id, name) VALUES (1, 'alice'), (2, 'bob')")
    _ = primary.execute("UPDATE users SET name = 'carol' WHERE id = 2")
    var changeset = session.changeset()
    _ = session^

    # Inspect the changes. Each one is copied out, so it can be kept after the loop.
    for change in changeset:
        print(change.code, change.table_name, change.new_values[1].value())

    # Replay them, then undo them again.
    replica.apply(changeset, keep_existing)
    replica.apply(changeset.invert(), keep_existing)
```

- Only tables with a declared `PRIMARY KEY` are recorded, unless `session.set_rowid_tables(True)` is
  called before attaching.
- `for change in changeset` gives a `ChangeSetChange` with the table, operation, primary key, and old and new values. It is a copy, so it stays valid after the loop.
- A corrupt changeset ends the loop early without an error. To check for this, loop over a named iterator and call `raise_if_error()`: `var it = changeset.iter(); for change in it: ...; it.raise_if_error()`.
- To avoid the copies, step with `while it.next():` and read `it.item()`. The item is only valid until the next `next()`.
- A session or call with nothing to output (no changes, or inverting an empty changeset) returns an
  empty `ChangeSet`.
- `session.patchset()` produces a smaller changeset that can't be inverted. `ChangeSet.concat()` and
  `ChangeGroup` combine changesets, and `session.diff()` records the difference between a table and
  its copy in another attached database.
- `apply()` calls the conflict handler when a change doesn't match the target database. The handler returns one of these actions:
  - `omit` skips the change.
  - `replace` overwrites the existing row. It is only valid for `data` and `conflict` conflicts.
  - `abort` rolls back the whole `apply()` and raises.
- If the conflict handler raises, `apply()` rolls back and raises the same error.
- `ChangeSet.as_bytes()` and `ChangeSet(bytes)` let you save or send a changeset and load it again.
- `apply()` accepts a `filter` to limit which tables are changed and `ApplyFlags` such as `invert`.

> **Note:** Sessions need a libsqlite3 built with `SQLITE_ENABLE_SESSION` and `SQLITE_ENABLE_PREUPDATE_HOOK`. The conda-forge build that pixi installs has both. Without them, these APIs raise `FunctionUnavailableError`.
>
> A connection can't have a session and a [pre-update hook](operations.md#pre-update-hook) at the same time, because sessions use that hook. `Connection.session()` raises while a hook is registered, and `register_preupdate_hook()` raises while a session exists.
