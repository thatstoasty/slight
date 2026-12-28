"""Checks slight's C declarations against the real `sqlite3.h`.

mojo-pytest turns each constant and struct below into a test: the constant's value, or the struct's size and alignment
and the offset and size of each of its fields, must be the same in C.
"""

from mojo_pytest.cabi import CAbi

sqlite3 = CAbi(
    sources="slight/sqlite3/*.mojo",
    headers=["sqlite3.h"],
    constants=r"(SQLITE|FTS5)\w*|\w+_WITHIN",
    ignore={
        # Build settings of slight's own.
        "SQLITE_LINK_STATIC",
        "SQLITE_EXTENSION_NAME",
        # "Largest value defined by this SQLite version" sentinels. They grow with each release, so comparing them
        # would only check which SQLite happens to be installed.
        "SQLITE_DBCONFIG_MAX",
        "SQLITE_DBSTATUS_MAX",
        "SQLITE_TESTCTRL_LAST",
    },
    # Every struct in `slight/sqlite3/` that mirrors a C struct's layout. Opaque handles (e.g. `sqlite3_connection`)
    # are not listed: slight only ever uses them behind pointers.
    structs={
        "sqlite3_module": "sqlite3_module",
        "sqlite3_index_info": "sqlite3_index_info",
        # C nests these inside `sqlite3_index_info`, but C struct tags are file-scoped.
        "_sqlite3_index_info_sqlite3_index_constraint": "struct sqlite3_index_constraint",
        "_sqlite3_index_info_sqlite3_index_orderby": "struct sqlite3_index_orderby",
        "_sqlite3_index_info_sqlite3_index_constraint_usage": "struct sqlite3_index_constraint_usage",
        "sqlite3_vtab": "sqlite3_vtab",
        "sqlite3_vtab_cursor": "sqlite3_vtab_cursor",
    },
    # sqlite3.h only declares the session extension's constants with these defined.
    cflags=["-DSQLITE_ENABLE_SESSION", "-DSQLITE_ENABLE_PREUPDATE_HOOK"],
    # The installed SQLite may be older than the newest constants.
    missing="skip",
)
