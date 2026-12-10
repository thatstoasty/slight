"""Column metadata."""


@fieldwise_init
struct ColumnSource(Copyable, Equatable, Movable, Writable):
    """Where a query's result column is read from, from `Statement.column_source()`."""

    var database: String
    """The database name, e.g. `main`."""
    var table: String
    """The table name."""
    var column: String
    """The column name in the table (which may differ from the result column's `AS` alias)."""


@fieldwise_init
struct ColumnMetadata(Copyable, Movable):
    """Metadata information about a database column."""

    var data_type: Optional[String]
    """The declared data type of the column, if available."""
    var collation_sequence: Optional[String]
    """The collation sequence name of the column, if available."""
    var not_null: Bool
    """Indicates whether the column has a NOT NULL constraint."""
    var primary_key: Bool
    """Indicates whether the column is part of the primary key."""
    var auto_increment: Bool
    """Indicates whether the column is auto-incrementing."""
