#!/usr/bin/env python3
"""Map changed slight implementation paths to targeted benchmark groups."""
from __future__ import annotations

import argparse
from pathlib import PurePosixPath

GROUPS = ("connection", "execute", "statement", "query", "transaction", "functions", "vtab")
ALL_GROUPS = set(GROUPS)


def affected_groups(paths: list[str]) -> set[str]:
    affected: set[str] = set()
    for raw_path in paths:
        path = PurePosixPath(raw_path)
        if not path.parts or path.parts[0] != "slight":
            continue
        parts = path.parts[1:]
        if not parts:
            continue

        if parts[0] == "c":
            affected.update(ALL_GROUPS)
        elif parts[0] == "vtab":
            affected.add("vtab")
        elif parts[0] == "functions" or parts[0] == "functions.mojo":
            affected.add("functions")
        elif parts[0] == "transaction.mojo":
            affected.add("transaction")
        elif parts[0] in {"row.mojo", "column.mojo", "result.mojo"}:
            affected.add("query")
        elif parts[0] in {"statement.mojo", "raw_statement.mojo", "bind.mojo", "bindings.mojo", "params.mojo", "sqlite_string.mojo"}:
            affected.update({"execute", "statement", "query"})
        elif parts[0] in {"connection.mojo", "inner_connection.mojo", "api.mojo"}:
            affected.update(ALL_GROUPS)
        elif parts[0] == "types":
            affected.update({"execute", "statement", "query"})
        else:
            # Unknown implementation modules are treated conservatively.
            affected.update(ALL_GROUPS)
    return affected


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--paths", nargs="*", default=[])
    args = parser.parse_args()
    for group in GROUPS:
        if group in affected_groups(args.paths):
            print(group)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
