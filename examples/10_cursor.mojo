from slight import Connection, Cursor


def main() raises:
    var db = Connection.open_in_memory()
    db.execute_batch(
        """
        CREATE TABLE books (id INTEGER PRIMARY KEY, title TEXT NOT NULL, year INTEGER NOT NULL);
        INSERT INTO books (title, year) VALUES
            ('A Wizard of Earthsea', 1968),
            ('The Left Hand of Darkness', 1969),
            ('The Dispossessed', 1974);
        """
    )

    # A cursor owns its statement and starts on the first row.
    var cursor = db.cursor("SELECT title, year FROM books WHERE year < ?1 ORDER BY year", [1970])
    while cursor.has_row():
        # Move the cursor into a new variable for each row. Anything borrowed from
        # `current` can't be used once `next()` consumes it: the compiler rejects it.
        var current = cursor^
        var row = current.row()
        var title = row.unsafe_get_ref(0).unsafe_as_string_span()  # zero-copy view of SQLite's buffer
        print(row.get[Int](1), title)
        cursor = current^.next()

    # Or use a `for` loop. `rows()` borrows the cursor, so it is still there afterwards.
    var titles = db.cursor("SELECT title FROM books ORDER BY title")
    for row in titles.rows():
        print("title:", row.get[String](0))
    titles.raise_if_error()  # a `for` loop can't raise the error that ended it

    # Stop partway through a query and take the statement back, reset for reuse.
    var stmt = db.prepare("SELECT title FROM books WHERE year >= ?1 ORDER BY year")
    var first = stmt^.cursor([1969])
    var kept = first.get[String](0)  # get[T]() copies the value, so it outlives the cursor
    stmt = first^.into_statement()
    print("first from 1969 on:", kept)

    var later = Cursor(stmt^, [1970])
    print("first from 1970 on:", later.get[String](0))

    # A query with no rows gives a cursor that is already past the end.
    var empty = db.cursor("SELECT title FROM books WHERE year > 2000")
    print("any books after 2000?", empty.has_row())
