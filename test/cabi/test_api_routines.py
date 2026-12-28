"""Checks slight's copy of the `sqlite3_api_routines` layout against the installed `sqlite3ext.h`."""

import re
import sys
from pathlib import Path

import pytest

# `pixi run cabi_tests` selects tests with `-m mojo`.
pytestmark = pytest.mark.mojo

ROOT = Path(__file__).parents[2]
# The first version slight tells apart. Everything older is listed under it.
OLDEST = 3008007


def header_slots():
    """Returns (function, version) for each member of the struct, in order."""
    header = (Path(sys.prefix) / "include/sqlite3ext.h").read_text()
    # Most members are named after their function, but some differ: `#define sqlite3_interrupt sqlite3_api->interruptx`.
    functions = {
        member: function
        for function, member in re.findall(r"#define sqlite3_(\w+)\s+sqlite3_api->(\w+)", header)
    }
    body = re.search(r"struct sqlite3_api_routines \{(.*?)\n\};", header, re.DOTALL).group(1)
    slots = []
    version = OLDEST
    for comment, declaration in re.findall(r"/\*(.*?)\*/|([^;/]+;)", body, re.DOTALL):
        if comment:
            if found := re.search(r"Version (\d+)\.(\d+)\.(\d+)", comment):
                major, minor, patch = map(int, found.groups())
                version = max(OLDEST, major * 1000000 + minor * 1000 + patch)
        else:
            member = re.search(r"\(\s*(?:SQLITE_CDECL\s*)?\*\s*(\w+)\)", declaration).group(1)
            slots.append((functions.get(member, member), version))
    return slots


def slight_slots():
    """Returns (function, version) for each entry of slight's `API_ROUTINES`, in order."""
    source = (ROOT / "slight/sqlite3/api_routines.mojo").read_text()
    literal = re.search(r"API_ROUTINES: StaticString = \((.*?)\n\)", source, re.DOTALL).group(1)
    slots = []
    version = None
    for word in "".join(re.findall(r'"(.*?)"', literal)).split():
        if word.startswith("@"):
            version = int(word[1:])
        else:
            slots.append((word, version))
    return slots


def test_layout_matches_header():
    header, slight = header_slots(), slight_slots()
    assert len(header) > 250
    # SQLite only appends slots, so the installed version may have fewer or more than slight knows about.
    count = min(len(header), len(slight))
    assert slight[:count] == header[:count]
