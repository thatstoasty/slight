#!/usr/bin/env python3
"""Collect reproducibility metadata and structured samples from a slight benchmark report."""
from __future__ import annotations

import argparse
import json
import os
import platform
import re
import subprocess
from datetime import datetime, timezone
from pathlib import Path
from typing import Any


def command_output(command: list[str]) -> str | None:
    try:
        result = subprocess.run(command, check=True, capture_output=True, text=True, timeout=10)
        return result.stdout.strip() or result.stderr.strip() or None
    except (OSError, subprocess.SubprocessError):
        return None


def cpu_metadata() -> dict[str, Any]:
    info: dict[str, Any] = {
        "model": platform.processor() or None,
        "logical_processors": os.cpu_count(),
        "physical_cores": None,
    }
    system = platform.system()
    if system == "Linux":
        cpuinfo = Path("/proc/cpuinfo")
        if cpuinfo.exists():
            text = cpuinfo.read_text(errors="replace")
            match = re.search(r"^model name\s*:\s*(.+)$", text, re.MULTILINE)
            if match:
                info["model"] = match.group(1).strip()
            physical = re.search(r"^cpu cores\s*:\s*(\d+)$", text, re.MULTILINE)
            if physical:
                info["physical_cores"] = int(physical.group(1))
        info["available_processors"] = command_output(["nproc"])
        info["memory"] = command_output(["sh", "-c", "awk '/MemTotal/ {print $2 \" kB\"}' /proc/meminfo"])
    elif system == "Darwin":
        info["model"] = command_output(["sysctl", "-n", "machdep.cpu.brand_string"]) or info["model"]
        physical = command_output(["sysctl", "-n", "hw.physicalcpu"])
        info["physical_cores"] = int(physical) if physical and physical.isdigit() else None
        info["available_processors"] = command_output(["sysctl", "-n", "hw.logicalcpu"])
        info["memory"] = command_output(["sysctl", "-n", "hw.memsize"])
    return info


def installed_sqlite_package() -> dict[str, Any] | None:
    raw_json = command_output(["pixi", "list", "--json"])
    if raw_json:
        try:
            packages = json.loads(raw_json)
            if isinstance(packages, dict):
                packages = packages.get("packages", [])
            for package in packages if isinstance(packages, list) else []:
                if str(package.get("name", "")).lower() in {"sqlite", "libsqlite", "sqlite3"}:
                    return {
                        "name": package.get("name"),
                        "version": package.get("version"),
                        "build": package.get("build"),
                        "channel": package.get("channel"),
                        "source": "pixi list --json",
                    }
        except (json.JSONDecodeError, AttributeError):
            pass

    # Pixi's human-readable listing is a portable fallback across CLI versions.
    raw_text = command_output(["pixi", "list"])
    if raw_text:
        for line in raw_text.splitlines():
            match = re.match(r"^\s*(sqlite|libsqlite|sqlite3)\s+(\S+)\s+(\S+)", line, re.IGNORECASE)
            if match:
                return {
                    "name": match.group(1),
                    "version": match.group(2),
                    "build": match.group(3),
                    "source": "pixi list",
                }
    return None

def parse_samples(report: str) -> list[dict[str, Any]]:
    samples: list[dict[str, Any]] = []
    repetition_counts: dict[str, int] = {}
    for line in report.splitlines():
        if not line.startswith("|"):
            continue
        cells = [cell.strip() for cell in line.strip().strip("|").split("|")]
        if len(cells) != 7 or cells[0] == "name" or set("".join(cells[0])) == {"-"}:
            continue
        name, metric, iterations, minimum, mean, maximum, duration = cells
        try:
            metric_ms = float(metric)
            repetition_counts[name] = repetition_counts.get(name, 0) + 1
            samples.append({
                "benchmark": name,
                "repetition": repetition_counts[name],
                "metric_ms": metric_ms,
                "iterations": int(iterations),
                "min_ms": float(minimum),
                "mean_ms": float(mean),
                "max_ms": float(maximum),
                "duration_ms": float(duration),
            })
        except ValueError:
            continue
    return samples


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--report", required=True, type=Path)
    parser.add_argument("--regime", required=True)
    parser.add_argument("--group")
    parser.add_argument("--metadata", required=True, type=Path)
    parser.add_argument("--results", required=True, type=Path)
    args = parser.parse_args()

    report = args.report.read_text()
    samples = parse_samples(report)
    if not samples:
        parser.error(f"No benchmark samples could be parsed from {args.report}")

    metadata = {
        "schema_version": 1,
        "captured_at_utc": datetime.now(timezone.utc).isoformat(),
        "repository": os.environ.get("GITHUB_REPOSITORY"),
        "commit": os.environ.get("GITHUB_SHA") or command_output(["git", "rev-parse", "HEAD"]),
        "run": {
            "id": os.environ.get("GITHUB_RUN_ID"),
            "attempt": os.environ.get("GITHUB_RUN_ATTEMPT"),
            "number": os.environ.get("GITHUB_RUN_NUMBER"),
            "workflow": os.environ.get("GITHUB_WORKFLOW"),
            "job": os.environ.get("GITHUB_JOB"),
            "event": os.environ.get("GITHUB_EVENT_NAME"),
            "ref": os.environ.get("GITHUB_REF"),
        },
        "benchmark": {
            "regime": args.regime,
            "group": args.group,
            "sample_count": len(samples),
            "workload_count": len({sample["benchmark"] for sample in samples}),
            "iterations_per_sample": sorted({sample["iterations"] for sample in samples}),
        },
        "runner": {
            "os": os.environ.get("RUNNER_OS") or platform.system(),
            "architecture": os.environ.get("RUNNER_ARCH") or platform.machine(),
            "name": os.environ.get("RUNNER_NAME"),
            "environment": os.environ.get("GITHUB_RUNNER_ENVIRONMENT"),
            "image_os": os.environ.get("ImageOS"),
            "image_version": os.environ.get("ImageVersion"),
        },
        "system": {
            "system": platform.system(),
            "release": platform.release(),
            "version": platform.version(),
            "machine": platform.machine(),
            "python": platform.python_version(),
            "cpu": cpu_metadata(),
        },
        "toolchain": {
            "mojo": command_output(["mojo", "--version"]),
            "pixi": command_output(["pixi", "--version"]),
            "sqlite_package": installed_sqlite_package(),
        },
    }
    args.metadata.write_text(json.dumps(metadata, indent=2, sort_keys=True) + "\n")
    args.results.write_text(json.dumps({
        "schema_version": 1,
        "commit": metadata["commit"],
        "regime": args.regime,
        "group": args.group,
        "samples": samples,
    }, indent=2, sort_keys=True) + "\n")
    print(f"Collected {len(samples)} samples across {metadata['benchmark']['workload_count']} workloads.")
    print(f"Metadata: {args.metadata}")
    print(f"Structured results: {args.results}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
