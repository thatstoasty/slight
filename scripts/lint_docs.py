#!/usr/bin/env python3
"""Run Mojo documentation diagnostics while accounting for enum-case coverage in Mojo 1.2.0."""

from pathlib import Path
import re
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
COMMAND = [
    "mojo",
    "doc",
    "--diagnose-missing-doc-strings",
    "-o",
    "/dev/null",
    "./slight",
]

# Mojo 1.2.0's doc diagnostic reports __enum cases as undocumented even when
# the case has an immediately attached docstring. Validate those declarations
# directly while retaining strict failure for every other diagnostic.
ENUM_CASE_FILES = {
    Path("slight/hooks.mojo"),
    Path("slight/limits.mojo"),
    Path("slight/transaction.mojo"),
    Path("slight/types/value.mojo"),
    Path("slight/types/value_ref.mojo"),
}
MISSING_DOC = re.compile(
    r"^(?P<file>.+?\.mojo):(?P<line>\d+):\d+: "
    r"(?:warning|error): public symbol '(?P<symbol>[^']+)' is missing a doc string",
    re.MULTILINE,
)


def is_documented_enum_case(path: Path, line_number: int, symbol: str) -> bool:
    relative = path.resolve().relative_to(ROOT)
    if relative not in ENUM_CASE_FILES:
        return False

    lines = path.read_text(encoding="utf-8").splitlines()
    index = line_number - 1
    if index < 0 or index + 1 >= len(lines):
        return False

    declaration = lines[index].strip()
    match = re.fullmatch(r"case\s+([A-Za-z_][A-Za-z0-9_]*)", declaration)
    if not match or match.group(1) != symbol:
        return False

    # A docstring immediately after the enum case is the valid Mojo syntax.
    return lines[index + 1].lstrip().startswith('"""')


def main() -> int:
    result = subprocess.run(COMMAND, cwd=ROOT, text=True, capture_output=True)
    output = result.stdout + result.stderr
    if output:
        print(output, end="" if output.endswith("\n") else "\n")

    if result.returncode:
        return result.returncode

    unhandled = []
    for match in MISSING_DOC.finditer(output):
        path = Path(match.group("file"))
        if not path.is_absolute():
            path = ROOT / path
        if not is_documented_enum_case(path, int(match.group("line")), match.group("symbol")):
            unhandled.append(match.group(0))

    if unhandled:
        print("Unhandled missing-documentation diagnostics:", file=sys.stderr)
        for diagnostic in unhandled:
            print(diagnostic, file=sys.stderr)
        return 1

    print("Documentation diagnostics passed; known enum-case doc coverage warnings were verified.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
