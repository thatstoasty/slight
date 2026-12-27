#!/usr/bin/env python3
"""Download and unpack the SQLite amalgamation (sqlite3.c + sqlite3.h) for a given version.

Feed the result to scripts/build_static_sqlite.py to get a libsqlite3.a for `pixi run tests_static`.

    scripts/download_sqlite_amalgamation.py 3.55.0
    scripts/download_sqlite_amalgamation.py 3.50.4 --year 2025 --output-dir build

If the amalgamation is already in the output directory, nothing is downloaded. Prints the path of
sqlite3.c on its last line.
"""

import argparse
import datetime
import io
import re
import sys
import urllib.error
import urllib.request
import zipfile
from pathlib import Path

# sqlite.org's download URLs are `https://sqlite.org/<release year>/sqlite-amalgamation-<n>.zip`.
BASE_URL = "https://sqlite.org"
FIRST_YEAR = 2013
USER_AGENT = "slight-build-scripts"


def encode_version(version: str) -> str:
    """Returns SQLite's 7-digit form of a version: 3.55.0 -> 3550000 (XYYZZ00)."""
    if re.fullmatch(r"\d{7}", version):
        return version
    match = re.fullmatch(r"(\d+)\.(\d+)(?:\.(\d+))?", version)
    if not match:
        raise ValueError(f"can't read version {version!r}; expected e.g. 3.55.0 or 3550000")
    major, minor, patch = (int(part or 0) for part in match.groups())
    if minor > 99 or patch > 99:
        raise ValueError(f"can't encode version {version!r}: minor and patch must be at most 99")
    return f"{major}{minor:02d}{patch:02d}00"


def _request(url: str, method: str = "GET") -> urllib.request.Request:
    return urllib.request.Request(url, method=method, headers={"User-Agent": USER_AGENT})


def exists(url: str) -> bool:
    """Whether `url` answers a HEAD request with success."""
    try:
        with urllib.request.urlopen(_request(url, "HEAD"), timeout=30):
            return True
    except urllib.error.HTTPError:
        return False


def find_year(name: str) -> int:
    """Finds the release-year folder holding `name`.zip, trying the current year first."""
    for year in range(datetime.date.today().year, FIRST_YEAR - 1, -1):
        if exists(f"{BASE_URL}/{year}/{name}.zip"):
            return year
    raise LookupError(f"no {name}.zip on sqlite.org; check the version, or pass --year")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("version", help="SQLite version, e.g. 3.55.0 (or the 7-digit form, 3550000)")
    parser.add_argument(
        "--year", type=int, help="release year, part of the download URL (found by probing sqlite.org if omitted)"
    )
    parser.add_argument("--output-dir", type=Path, default=Path("build"), help="where to unpack (default: build)")
    args = parser.parse_args()

    try:
        name = f"sqlite-amalgamation-{encode_version(args.version)}"
    except ValueError as e:
        parser.error(str(e))

    source = args.output_dir / name / "sqlite3.c"
    if source.is_file():
        print(f"Already downloaded: {source.parent}", file=sys.stderr)
        print(source)
        return 0

    try:
        year = args.year or find_year(name)
    except LookupError as e:
        print(f"error: {e}", file=sys.stderr)
        return 1

    url = f"{BASE_URL}/{year}/{name}.zip"
    print(f"Downloading {url}", file=sys.stderr)
    try:
        with urllib.request.urlopen(_request(url), timeout=120) as response:
            data = response.read()
    except urllib.error.HTTPError as e:
        print(f"error: {url}: HTTP {e.code}", file=sys.stderr)
        return 1

    args.output_dir.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(io.BytesIO(data)) as archive:
        archive.extractall(args.output_dir)
    if not source.is_file():
        print(f"error: {url} did not contain {name}/sqlite3.c", file=sys.stderr)
        return 1
    print(source)
    return 0


if __name__ == "__main__":
    sys.exit(main())
