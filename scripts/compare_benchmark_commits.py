#!/usr/bin/env python3
"""Compare Core or targeted Hot-path performance between Git revisions on one runner."""
from __future__ import annotations

import argparse
import json
import math
import os
import statistics
import subprocess
import sys
import tempfile
from pathlib import Path

try:
    from .collect_benchmark_data import parse_samples
except ImportError:
    from collect_benchmark_data import parse_samples

CORE_EXPECTED = {
    "connect_overhead",
    "execute_single_insert",
    "execute_batch",
    "statement_prepare",
    "statement_bind_positional",
    "query_raw_rows",
    "transaction_commit",
}

HOT_PATH_EXPECTED = {
    "connection": {"connect_overhead"},
    "execute": {"execute_single_insert", "execute_batch"},
    "statement": {
        "statement_prepare",
        "statement_bind_positional",
        "statement_bind_named",
        "statement_reset_and_rebind",
    },
    "query": {
        "query_raw_rows",
        "query_mapped",
        "query_typed_reflection",
        "query_one_row",
    },
    "transaction": {
        "transaction_commit",
        "transaction_rollback",
        "savepoint_nested",
    },
    "functions": {
        "udf_registration",
        "scalar_udf",
        "aggregate_udf",
        "window_udf",
    },
    "vtab": {
        "csvtab_connect",
        "csvtab_count",
        "csvtab_filter",
        "csvtab_full_scan",
    },
}


def run(command: list[str], cwd: Path, timeout: int = 900) -> str:
    result = subprocess.run(command, cwd=cwd, text=True, capture_output=True, timeout=timeout)
    if result.returncode:
        raise RuntimeError(
            f"Command failed ({result.returncode}): {' '.join(command)}\n"
            f"stdout:\n{result.stdout[-6000:]}\nstderr:\n{result.stderr[-6000:]}"
        )
    return result.stdout


def checkout_revision(repo: Path, revision: str, destination: Path) -> None:
    run(["git", "worktree", "add", "--detach", str(destination), revision], repo)


def validate_samples(
    samples: list[dict], expected: set[str], label: str, repetitions: int = 5
) -> dict[str, list[float]]:
    """Reject incomplete, duplicated, non-finite, or non-positive benchmark data."""
    grouped: dict[str, list[float]] = {}
    for sample in samples:
        name = sample.get("benchmark")
        if not isinstance(name, str) or not name:
            raise RuntimeError(f"{label} contains a sample without a benchmark name")
        try:
            numeric = {
                key: float(sample[key])
                for key in ("metric_ms", "min_ms", "mean_ms", "max_ms", "duration_ms")
            }
            iterations = int(sample["iterations"])
        except (KeyError, TypeError, ValueError, OverflowError) as error:
            raise RuntimeError(f"{label} contains malformed sample for {name!r}") from error
        mean_ms = numeric["mean_ms"]
        if (
            any(not math.isfinite(value) or value <= 0 for value in numeric.values())
            or numeric["min_ms"] > mean_ms
            or mean_ms > numeric["max_ms"]
            or iterations <= 0
        ):
            raise RuntimeError(
                f"{label} contains invalid timing/iteration values for {name!r}: "
                f"timings={numeric!r}, iterations={iterations!r}"
            )
        grouped.setdefault(name, []).append(mean_ms)

    actual = set(grouped)
    if actual != expected:
        raise RuntimeError(
            f"{label} workload mismatch: missing={sorted(expected - actual)}, "
            f"unexpected={sorted(actual - expected)}"
        )
    bad_counts = {name: len(values) for name, values in grouped.items() if len(values) != repetitions}
    if bad_counts:
        raise RuntimeError(
            f"{label} expected exactly {repetitions} repetitions per workload: {bad_counts}"
        )
    return grouped


def count_report_rows(report: str) -> int:
    """Count benchmark-shaped table rows, including malformed rows the parser skips."""
    count = 0
    for line in report.splitlines():
        if not line.startswith("|"):
            continue
        cells = [cell.strip() for cell in line.strip().strip("|").split("|")]
        if len(cells) != 7 or cells[0] == "name":
            continue
        if cells[0] and set(cells[0]) == {"-"}:
            continue
        count += 1
    return count


def benchmark(
    worktree: Path, label: str, revision: str, group: str | None, expected: set[str]
) -> dict[str, list[float]]:
    command = ["pixi", "run", "benchmarks-core"] if group is None else [
        "pixi", "run", "benchmarks-hot-path", "--group", group
    ]
    output = run(command, worktree)
    samples = parse_samples(output)
    row_count = count_report_rows(output)
    if row_count != len(samples):
        raise RuntimeError(
            f"{label} ({revision}) contains malformed benchmark rows: "
            f"table_rows={row_count}, parsed_samples={len(samples)}"
        )
    return validate_samples(samples, expected, f"{label} ({revision})")


def median(values: list[float]) -> float:
    return statistics.median(values)


def classify_comparison(
    changes: list[float],
    absolute_changes: list[float],
    threshold_percent: float,
    minimum_absolute_ms: float,
) -> tuple[str, float, float, float]:
    if not changes or len(changes) != len(absolute_changes):
        raise ValueError("comparison requires equally sized, non-empty paired samples")
    if len(changes) != 3:
        raise ValueError("comparison requires exactly three paired samples")
    if any(not math.isfinite(value) for value in changes + absolute_changes):
        raise ValueError("comparison samples must all be finite")
    median_change = median(changes)
    median_absolute_change = median(absolute_changes)
    pair_spread = max(changes) - min(changes)

    # Require a majority of independent paired comparisons to clear both
    # thresholds. A single cloud-runner excursion must not create a regression
    # merely because the median absolute delta happens to be large.
    regression_pairs = sum(
        change > threshold_percent and absolute > minimum_absolute_ms
        for change, absolute in zip(changes, absolute_changes)
    )
    advisory_pairs = sum(
        change > threshold_percent / 2 and absolute > minimum_absolute_ms
        for change, absolute in zip(changes, absolute_changes)
    )
    noisy_pairs = pair_spread > threshold_percent * 2 and any(
        abs(absolute) > minimum_absolute_ms
        for absolute in absolute_changes
    )
    if regression_pairs >= 2:
        status = "regression"
    elif noisy_pairs:
        status = "inconclusive"
    elif advisory_pairs >= 2:
        status = "advisory"
    else:
        status = "pass"
    return status, median_change, median_absolute_change, pair_spread


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--baseline", required=True, help="Git revision to use as the baseline")
    parser.add_argument("--candidate", required=True, help="Git revision to test")
    parser.add_argument("--group", choices=sorted(HOT_PATH_EXPECTED))
    parser.add_argument("--threshold-percent", type=float, default=10.0)
    parser.add_argument("--minimum-absolute-ms", type=float, default=0.0005)
    parser.add_argument("--output", type=Path, default=Path("benchmark-regression.json"))
    args = parser.parse_args()

    repo = Path.cwd().resolve()
    expected = CORE_EXPECTED if args.group is None else HOT_PATH_EXPECTED[args.group]
    with tempfile.TemporaryDirectory(prefix="slight-benchmark-") as temporary:
        root = Path(temporary)
        baseline_tree = root / "baseline"
        current_revision = run(["git", "rev-parse", "HEAD"], repo).strip()
        candidate_tree = repo if args.candidate == current_revision else root / "candidate"
        worktrees = [baseline_tree]
        if candidate_tree != repo:
            worktrees.append(candidate_tree)
        try:
            checkout_revision(repo, args.baseline, baseline_tree)
            if candidate_tree != repo:
                checkout_revision(repo, args.candidate, candidate_tree)
            # Reuse each revision's worktree and Pixi environment across three
            # paired comparisons. The current candidate checkout also reuses
            # the environment installed by setup-pixi.
            b1 = benchmark(baseline_tree, "baseline-1", args.baseline, args.group, expected)
            c1 = benchmark(candidate_tree, "candidate-1", args.candidate, args.group, expected)
            c2 = benchmark(candidate_tree, "candidate-2", args.candidate, args.group, expected)
            b2 = benchmark(baseline_tree, "baseline-2", args.baseline, args.group, expected)
            b3 = benchmark(baseline_tree, "baseline-3", args.baseline, args.group, expected)
            c3 = benchmark(candidate_tree, "candidate-3", args.candidate, args.group, expected)
        finally:
            for worktree in worktrees:
                subprocess.run(
                    ["git", "worktree", "remove", "--force", str(worktree)],
                    cwd=repo,
                    check=False,
                    capture_output=True,
                    text=True,
                )

    comparisons = []
    regression = False
    inconclusive = False
    for name in sorted(expected):
        baseline_pair = [median(b1[name]), median(b2[name]), median(b3[name])]
        candidate_pair = [median(c1[name]), median(c2[name]), median(c3[name])]
        changes = [
            (candidate_pair[i] - baseline_pair[i]) / baseline_pair[i] * 100.0
            for i in range(3)
        ]
        absolute_changes = [
            candidate_pair[i] - baseline_pair[i] for i in range(3)
        ]
        status, median_change, median_absolute_change, pair_spread = classify_comparison(
            changes,
            absolute_changes,
            args.threshold_percent,
            args.minimum_absolute_ms,
        )
        if status == "regression":
            regression = True
        elif status == "inconclusive":
            inconclusive = True
        comparisons.append({
            "benchmark": name,
            "baseline_median_ms": baseline_pair,
            "candidate_median_ms": candidate_pair,
            "change_percent_by_pair": changes,
            "absolute_change_ms_by_pair": absolute_changes,
            "median_change_percent": median_change,
            "median_absolute_change_ms": median_absolute_change,
            "pair_spread_percent": pair_spread,
            "status": status,
        })
        print(
            f"{name:32} {changes[0]:+8.2f}% {changes[1]:+8.2f}% "
            f"{changes[2]:+8.2f}% median {median_change:+7.2f}%  {status}"
        )
        if status == "advisory" and os.environ.get("GITHUB_ACTIONS") == "true":
            print(
                f"::warning title=Possible performance slowdown::"
                f"{name} median slowdown is {median_change:.2f}%."
            )

    result = {
        "schema_version": 1,
        "baseline": args.baseline,
        "candidate": args.candidate,
        "runner": {
            "os": os.environ.get("RUNNER_OS"),
            "architecture": os.environ.get("RUNNER_ARCH"),
            "name": os.environ.get("RUNNER_NAME"),
        },
        "method": {
            "regime": "core" if args.group is None else "hot-path",
            "group": args.group,
            "order": [
                "baseline", "candidate", "candidate",
                "baseline", "baseline", "candidate",
            ],
            "paired_comparisons": 3,
            "repetitions_per_invocation": 5,
            "regression_threshold_percent": args.threshold_percent,
            "minimum_absolute_change_ms": args.minimum_absolute_ms,
        },
        "comparisons": comparisons,
        "overall": (
            "regression" if regression else
            "inconclusive" if inconclusive else
            "pass"
        ),
    }
    args.output.write_text(json.dumps(result, indent=2) + "\n")
    print(f"\nComparison report: {args.output}")
    if regression:
        print("Confirmed performance regression candidate.")
        return 1
    if inconclusive:
        print("Performance comparison is inconclusive due to pair-to-pair variability.")
        return 2
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (RuntimeError, subprocess.SubprocessError, OSError) as error:
        print(f"Benchmark comparison failed: {error}", file=sys.stderr)
        raise SystemExit(2)
