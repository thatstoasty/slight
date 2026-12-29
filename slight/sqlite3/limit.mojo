"""Run-time limits on a connection."""
from slight.sqlite3.api import sqlite
from slight.sqlite3.db import sqlite3_connection
from slight.sqlite3.types import SQLITE_LINK_STATIC
from std.ffi import c_int, external_call


comptime SQLITE_LIMIT_LENGTH: c_int = 0
"""SQLITE Run-Time Limit: The maximum size of any string, BLOB or table row, in bytes."""
comptime SQLITE_LIMIT_SQL_LENGTH: c_int = 1
"""SQLITE Run-Time Limit: The maximum length of an SQL statement, in bytes."""
comptime SQLITE_LIMIT_COLUMN: c_int = 2
"""SQLITE Run-Time Limit: The maximum number of columns in a table, index, result set, ORDER BY or GROUP BY."""
comptime SQLITE_LIMIT_EXPR_DEPTH: c_int = 3
"""SQLITE Run-Time Limit: The maximum depth of the parse tree for any expression."""
comptime SQLITE_LIMIT_COMPOUND_SELECT: c_int = 4
"""SQLITE Run-Time Limit: The maximum number of terms in a compound SELECT statement."""
comptime SQLITE_LIMIT_VDBE_OP: c_int = 5
"""SQLITE Run-Time Limit: The maximum number of virtual machine instructions in a prepared statement."""
comptime SQLITE_LIMIT_FUNCTION_ARG: c_int = 6
"""SQLITE Run-Time Limit: The maximum number of arguments to a function."""
comptime SQLITE_LIMIT_ATTACHED: c_int = 7
"""SQLITE Run-Time Limit: The maximum number of attached databases."""
comptime SQLITE_LIMIT_LIKE_PATTERN_LENGTH: c_int = 8
"""SQLITE Run-Time Limit: The maximum length of the pattern argument to LIKE or GLOB."""
comptime SQLITE_LIMIT_VARIABLE_NUMBER: c_int = 9
"""SQLITE Run-Time Limit: The maximum index number of any bound parameter."""
comptime SQLITE_LIMIT_TRIGGER_DEPTH: c_int = 10
"""SQLITE Run-Time Limit: The maximum depth of recursion for triggers."""
comptime SQLITE_LIMIT_WORKER_THREADS: c_int = 11
"""SQLITE Run-Time Limit: The maximum number of auxiliary worker threads a prepared statement may start."""
comptime SQLITE_LIMIT_PARSER_DEPTH: c_int = 12
"""SQLITE Run-Time Limit: The maximum depth of the parser stack."""
comptime SQLITE_LIMIT_SCHEMA: c_int = 13
"""SQLITE Run-Time Limit: The maximum number of objects in the schema."""
comptime SQLITE_LIMIT_TRIGGER_STEPS: c_int = 14
"""SQLITE Run-Time Limit: The maximum number of statements in a trigger."""
comptime SQLITE_LIMIT_CTES: c_int = 15
"""SQLITE Run-Time Limit: The maximum number of CTEs in a statement."""


def sqlite3_limit(db: ImmPointer[sqlite3_connection, _], id: c_int, newVal: c_int) -> c_int:
    """Set or retrieve run-time limits on database connection.

    This function allows applications to impose limits on various
    operations that can consume significant memory, time, or other
    resources. It can both set new limits and query current limits.

    Common limit categories include:
    - SQLITE_LIMIT_LENGTH: maximum length of strings or BLOB
    - SQLITE_LIMIT_SQL_LENGTH: maximum length of SQL statements
    - SQLITE_LIMIT_COLUMN: maximum number of columns in a table
    - SQLITE_LIMIT_EXPR_DEPTH: maximum depth of expression tree
    - SQLITE_LIMIT_COMPOUND_SELECT: maximum terms in compound SELECT
    - SQLITE_LIMIT_VDBE_OP: maximum number of VDBE opcodes
    - SQLITE_LIMIT_FUNCTION_ARG: maximum number of function arguments
    - SQLITE_LIMIT_ATTACHED: maximum number of attached databases
    - SQLITE_LIMIT_LIKE_PATTERN_LENGTH: maximum length of LIKE pattern
    - SQLITE_LIMIT_VARIABLE_NUMBER: maximum parameter index
    - SQLITE_LIMIT_TRIGGER_DEPTH: maximum trigger recursion depth
    - SQLITE_LIMIT_WORKER_THREADS: maximum number of worker threads
    - SQLITE_LIMIT_PARSER_DEPTH: maximum depth of the parser stack
    - SQLITE_LIMIT_SCHEMA: maximum number of objects in the schema
    - SQLITE_LIMIT_TRIGGER_STEPS: maximum number of statements in a trigger
    - SQLITE_LIMIT_CTES: maximum number of CTEs in a statement

    Args:
        db: Database connection handle.
        id: Limit category identifier.
        newVal: New limit value (-1 to query current value without changing).

    Returns:
        Previous limit value.
    """
    comptime if SQLITE_LINK_STATIC:
        return external_call["sqlite3_limit", c_int](db, id, newVal)
    else:
        return sqlite()._sqlite3_limit(db, id, newVal)
