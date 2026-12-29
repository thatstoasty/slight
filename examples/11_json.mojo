from std.collections import Set

from slight import AsJSON, Connection


@fieldwise_init
struct Address(Copyable, Defaultable):
    var city: String
    var zip: String

    def __init__(out self):
        self.city = ""
        self.zip = ""


@fieldwise_init
struct User(Copyable, Defaultable):
    """A plain struct. `AsJSON` stores it as a JSON object, and needs `Defaultable` to read it back."""

    var name: String
    var age: Int
    var is_admin: Bool
    var address: Address
    var tags: List[String]

    def __init__(out self):
        self.name = ""
        self.age = 0
        self.is_admin = False
        self.address = Address()
        self.tags = []


def main() raises:
    var db = Connection.open_in_memory()

    # The CHECK makes SQLite itself reject anything that isn't valid JSON.
    db.execute_batch("""
    CREATE TABLE docs(
        name TEXT PRIMARY KEY,
        body TEXT NOT NULL CHECK (json_valid(body))
    )
    """)
    comptime INSERT = "INSERT INTO docs (name, body) VALUES (?1, ?2)"

    # Lists, sets and tuples are stored as JSON arrays.
    var ints: List[Int] = [3, 1, 2]
    var floats: List[Float64] = [1.5, -2.25, 100.0]
    var strings: List[String] = ["plain", 'with "quotes"', "new\nline", "café"]
    var optionals: List[Optional[Int]] = [Optional(1), None, Optional(3)]
    var matrix: List[List[Int]] = [[1, 2], [3, 4]]
    var unique: Set[Int] = {10, 20, 30}
    _ = db.execute(INSERT, ("ints", ints^))
    _ = db.execute(INSERT, ("floats", floats^))
    _ = db.execute(INSERT, ("strings", strings.copy()))
    _ = db.execute(INSERT, ("optionals", optionals^))
    _ = db.execute(INSERT, ("matrix", matrix^))
    _ = db.execute(INSERT, ("set", unique^))
    _ = db.execute(INSERT, ("tuple", (1, 2.5, "three")))

    # A bound list stores its Bools as SQLite does, as 1 and 0. `AsJSON` stores true and false.
    var flags: List[Bool] = [True, False]
    _ = db.execute(INSERT, ("bools", flags.copy()))
    _ = db.execute(INSERT, ("bools_as_json", AsJSON(flags^)))

    # Dicts are stored as JSON objects, and so are structs wrapped in `AsJSON`.
    var prices: Dict[String, Float64] = {"apple": 0.5, "pear": 0.75}
    var teams: Dict[String, List[String]] = {"red": ["Ann", "Bob"], "blue": ["Cy"]}
    var user = User("Alice", 30, True, Address("Paris", "75001"), ["admin", "staff"])
    _ = db.execute(INSERT, ("prices", prices^))
    _ = db.execute(INSERT, ("teams", teams^))
    _ = db.execute(INSERT, ("user", AsJSON(user^)))

    print("What SQLite sees (json_type, and the number of elements from json_each):")
    var stmt = db.prepare(
        "SELECT name, json_type(body), (SELECT count(*) FROM json_each(body)), body FROM docs ORDER BY rowid"
    )
    for row in stmt.query():
        print(t"  {row.get[String](0)}: {row.get[String](1)}, {row.get[Int](2)} elements, {row.get[String](3)}")

    # `->>` and json_extract return an SQL value. Paths reach into nested arrays and objects.
    print("\nReading single values:")
    print("  ints[0] =", db.one_column[Int]("SELECT body ->> 0 FROM docs WHERE name = 'ints'"))
    print("  matrix[1][0] =", db.one_column[Int]("SELECT body ->> '$[1][0]' FROM docs WHERE name = 'matrix'"))
    print("  prices.pear =", db.one_column[Float64]("SELECT body ->> 'pear' FROM docs WHERE name = 'prices'"))
    print(
        "  user.address.city =",
        db.one_column[String]("SELECT json_extract(body, '$.address.city') FROM docs WHERE name = 'user'"),
    )
    # JSON's null comes back as NULL.
    var missing = db.one_column[Optional[Int]]("SELECT body ->> 1 FROM docs WHERE name = 'optionals'")
    print("  optionals[1] is NULL:", not missing)

    # json_each turns an array or object into rows, so ordinary SQL works on the elements.
    print("\nSum of ints:", db.one_column[Int]("SELECT sum(value) FROM docs, json_each(body) WHERE name = 'ints'"))
    print("Fields of user (json_each):")
    # `atom` has the element's own type, INTEGER for `age`, so cast it to read them all as a String.
    stmt = db.prepare("SELECT key, type, CAST(atom AS TEXT) FROM docs, json_each(body) WHERE name = 'user'")
    for row in stmt.query():
        var atom = row.get[Optional[String]](2)  # NULL for a nested array or object
        print(t"  {row.get[String](0)} ({row.get[String](1)}): {atom.or_else("...")}")

    # json_tree also walks everything nested inside.
    print("Every string in teams (json_tree):")
    stmt = db.prepare("SELECT fullkey, atom FROM docs, json_tree(body) WHERE name = 'teams' AND type = 'text'")
    for row in stmt.query():
        print(t"  {row.get[String](0)} = {row.get[String](1)}")

    # JSON that SQLite changed or built parses back into Mojo values.
    _ = db.execute(
        "UPDATE docs SET body = json_set(body, '$.age', ?1, '$.tags[#]', ?2) WHERE name = 'user'", (31, "on-call")
    )
    var updated = db.one_column[AsJSON[User]]("SELECT body FROM docs WHERE name = 'user'").into_inner()
    print(t"\nUpdated user: {updated.name}, {updated.age}, admin: {updated.is_admin}, {updated.address.city}")
    print("  tags:", updated.tags)

    var ordered = db.one_column[List[Int]](
        "SELECT json_group_array(value ORDER BY value) FROM docs, json_each(body) WHERE name = 'ints'"
    )
    print("Sorted by SQLite:", ordered)

    # Quotes, newlines and non-ASCII text survive the trip.
    var read_back = db.one_column[List[String]]("SELECT body FROM docs WHERE name = 'strings'")
    print("Strings unchanged:", read_back == strings)

    # Text that isn't JSON fails the CHECK.
    try:
        _ = db.execute(INSERT, ("broken", "[1, 2"))
    except e:
        print("\nInvalid JSON rejected:", e)
