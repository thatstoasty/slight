"""Insert Examples.

This example demonstrates the common ways to insert rows into a table: one row, many rows,
rows from structs, and rows that may already exist.
"""

from slight import Connection, SqliteResult


struct User(Copyable):
    """A row of the `users` table that hasn't been inserted yet, so it has no ID."""

    var name: String
    var email: Optional[String]
    var age: Int

    def __init__(out self, var name: String, var email: Optional[String], age: Int):
        self.name = name^
        self.email = email^
        self.age = age


def print_users(mut db: Connection) raises:
    """Helper function to print every user."""
    var stmt = db.prepare("SELECT id, name, email, age FROM users ORDER BY id")
    for row in stmt.query():
        print("  ", row)


def insert_one_row(mut db: Connection) raises:
    """Inserts single rows, with positional and named parameters."""
    print("=== One row ===")

    # Pass values as parameters instead of building them into the SQL. SQLite never runs them as SQL,
    # so quotes in a value are safe. `execute` returns the number of rows inserted.
    var count = db.execute(
        "INSERT INTO users (name, email, age) VALUES (?1, ?2, ?3)", ("Miles O'Brien", "miles@example.com", 40)
    )
    print("Inserted", count, "row with ID", db.last_insert_row_id())

    # Named parameters are easier to read when there are many. The values of a dictionary all have the same type.
    _ = db.execute(
        "INSERT INTO users (name, email, age) VALUES (:name, :email, 35)",
        {":name": "Keiko", ":email": "keiko@example.com"},
    )

    # An empty `Optional` inserts NULL.
    _ = db.execute("INSERT INTO users (name, email, age) VALUES (?1, ?2, ?3)", ("Molly", Optional[String](), 8))
    print_users(db)


def insert_many_rows(mut db: Connection) raises:
    """Inserts a list of structs with one prepared statement, in one transaction."""
    print("=== Many rows ===")
    var users = [
        User("Julian", "julian@example.com", 30),
        User("Ezri", None, 27),
        User("Nog", "nog@example.com", 22),
    ]

    # The transaction saves every row or, if one fails, none of them. It is also much faster for a database
    # on disk, because SQLite then waits for the disk once instead of once per row.
    with db.transaction():
        # Prepare the statement once and run it for each row. `insert` returns the new row's ID.
        var stmt = db.prepare("INSERT INTO users (name, email, age) VALUES (?1, ?2, ?3)")
        for user in users:
            var id = stmt.insert((user.name, user.email, user.age))
            print("Inserted", user.name, "with ID", id)
    print_users(db)


def insert_returning(mut db: Connection) raises:
    """Reads values that SQLite filled in, with a RETURNING clause."""
    print("=== RETURNING ===")

    # The statement returns a row, so use `one_row` or `query` rather than `execute`.
    var created = db.one_row[String](
        "INSERT INTO users (name, age) VALUES (?1, ?2) RETURNING created_at", ("Quark", 50)
    )
    print("Quark was created at", created)


def insert_existing_row(mut db: Connection) raises:
    """Handles a row that conflicts with one already in the table."""
    print("=== Rows that already exist ===")

    # `email` is unique, so inserting the same one again fails.
    try:
        _ = db.execute(
            "INSERT INTO users (name, email, age) VALUES (?1, ?2, ?3)", ("Someone else", "nog@example.com", 50)
        )
    except e:
        if not e.code() or e.code().value() != SqliteResult.constraint_unique:
            raise e
        print("That email is already taken")

    # Skip the row instead of failing.
    var count = db.execute(
        "INSERT INTO users (name, email, age) VALUES (?1, ?2, ?3) ON CONFLICT (email) DO NOTHING",
        ("Someone else", "nog@example.com", 50),
    )
    print("Inserted", count, "rows")

    # Or update the row that is already there. `excluded` is the row that couldn't be inserted.
    _ = db.execute(
        """
        INSERT INTO users (name, email, age) VALUES (?1, ?2, ?3)
        ON CONFLICT (email) DO UPDATE SET name = excluded.name, age = excluded.age
        """,
        ("Captain Nog", "nog@example.com", 23),
    )
    print_users(db)


def main() raises:
    var db = Connection.open_in_memory()
    db.execute_batch("""
        CREATE TABLE users (
            id INTEGER PRIMARY KEY,
            name TEXT NOT NULL,
            email TEXT UNIQUE,
            age INTEGER NOT NULL,
            created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
        );
    """)

    insert_one_row(db)
    insert_many_rows(db)
    insert_returning(db)
    insert_existing_row(db)
