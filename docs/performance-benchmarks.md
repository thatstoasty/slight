# Performance benchmarking

This document describes the benchmark workloads, when they run, how comparisons are made, and how to interpret the results. Performance benchmarks are intentionally separate from ordinary build and correctness testing: normal pushes do not run the full performance suite.

## At a glance

| Regime | Trigger | Runner/platform | Work performed | Does it gate a push? |
| --- | --- | --- | --- | --- |
| Core | Daily at 04:17 UTC; manual dispatch | GitHub-hosted Linux x86-64 | Seven representative workloads | No; diagnostic |
| Hot-path | Manual dispatch; choose one group | GitHub-hosted Linux x86-64 | One subsystem's targeted workloads | No; diagnostic |
| Extended | Sundays at 03:41 UTC; manual dispatch | Linux x86-64, Linux ARM64, macOS ARM64 | Full benchmark suite on each platform | No; diagnostic |
| Core regression | Push to `main` changing `slight/**`, `benchmarks/**`, `pixi.toml`, or `pixi.lock` | Same GitHub-hosted Linux x86-64 runner for baseline and candidate | Core plus every affected Hot-path group | Yes, as a post-push Actions check |
| Harness check | Benchmark harness, scripts, workflow, or Pixi dependency changes | Linux x86-64 | Python tests, Mojo compile, CLI validation; no timing benchmarks | CI validation only |

All times above are UTC. GitHub-hosted runners are shared cloud infrastructure, not dedicated benchmark machines. Results are therefore useful for controlled comparisons and regression detection, but should not be treated as laboratory-grade absolute performance figures.

## What is measured

The benchmark suite measures elapsed time for representative operations through the public `slight` API. It does not measure application-level workloads, disk throughput across arbitrary storage devices, or every possible SQLite configuration.

### Core workload set

The Core regime contains these seven workloads:

| Benchmark | Operation represented |
| --- | --- |
| `connect_overhead` | Open an in-memory SQLite connection |
| `execute_single_insert` | Execute one parameterised insert through the convenience API |
| `execute_batch` | Execute a batch of SQL statements |
| `statement_prepare` | Prepare a SQL statement |
| `statement_bind_positional` | Bind positional parameters |
| `query_raw_rows` | Iterate result rows without a mapping transform |
| `transaction_commit` | Commit a transaction |

The Core set is intentionally small. It is the regular, representative signal for the most central connection, execution, statement, query-iteration, and transaction paths.

### Hot-path groups

Hot-path runs are manually selected by subsystem. They are also run automatically by the Core regression workflow when the changed implementation paths indicate that the subsystem may have been affected.

| Group | Workloads | Coverage |
| --- | --- | --- |
| `connection` | `connect_overhead` | Connection creation |
| `execute` | `execute_single_insert`, `execute_batch` | Single and batched execution |
| `statement` | `statement_prepare`, `statement_bind_positional`, `statement_bind_named`, `statement_reset_and_rebind` | Preparation, positional/named binding, reset and rebind |
| `query` | `query_raw_rows`, `query_mapped`, `query_typed_reflection`, `query_one_row` | Raw iteration, mapped rows, typed reflection, single-row query |
| `transaction` | `transaction_commit`, `transaction_rollback`, `savepoint_nested` | Commit, rollback, nested savepoints |
| `functions` | `udf_registration`, `scalar_udf`, `aggregate_udf`, `window_udf` | Registration and scalar, aggregate, and window UDF execution |
| `vtab` | `csvtab_connect`, `csvtab_count`, `csvtab_filter`, `csvtab_full_scan` | CSV virtual-table creation, count, filtered query, full scan |

### Extended workload set

Extended runs the complete benchmark suite, including all Core and Hot-path workloads, across three runner platforms:

- Linux x86-64 (`ubuntu-latest`)
- Linux ARM64 (`ubuntu-24.04-arm`)
- macOS ARM64 (`macos-latest`)

This regime is intended to reveal platform-specific behaviour and provide broader diagnostic coverage. It is not run on every push and is not used as the same-runner regression gate.

## Workload boundaries and interpretation

Benchmark setup is kept outside the timed operation where the benchmark is intended to isolate an API path. In particular:

- Write workloads use a fixed connection and a bounded table with a primary key. `INSERT OR REPLACE` reuses stable keys, preventing the database from growing across iterations. These are replacement-write measurements, not fresh-row insertion measurements.
- Query and CSV virtual-table workloads reuse prebuilt data. Their timings represent the query/iteration path over that prepared dataset, not database creation or data loading.
- UDF query workloads use a prepared dataset; registration is included only in the registration benchmark, not folded into the scalar, aggregate, or window query measurements.
- Connection and schema setup are excluded from the write and query operation timings where the benchmark module establishes that setup before timing.

Each benchmark invocation uses five independent repetitions (`num_repetitions=5`). The textual report exposes the per-workload timing distribution (minimum, mean, maximum), iteration count, and duration. The structured result file retains each repetition as a separate sample; it does not collapse the five repetitions into a single historical average.

The precise benchmark functions and setup boundaries are implemented in `benchmarks/functions/` and registered in `benchmarks/run.mojo`. When changing a benchmark, update its module-level workload documentation and this document if the measured operation or boundary changes.

## How the test system works

### 1. Ordinary correctness CI

Build, unit-test, and README-example workflows remain the routine correctness checks. They do not execute Core, Hot-path, or Extended timing benchmarks. This keeps normal feedback fast and avoids making correctness CI depend on noisy performance measurements.

### 2. Scheduled and manual diagnostic regimes

The separate GitHub Actions workflows are:

- **Performance - Core**: daily and manually dispatchable; one Linux x86-64 runner.
- **Performance - Hot Path**: manually dispatchable; select exactly one of the seven groups.
- **Performance - Extended**: weekly and manually dispatchable; a three-platform matrix.

Each diagnostic run retains three artifacts for 30 days (Core and Hot-path) or 90 days (Extended):

1. The human-readable benchmark report.
2. `benchmark-environment.json`, which records commit and Actions run identity, runner image, OS/kernel, CPU information, Mojo/Pixi versions, and the SQLite package version when discoverable.
3. `benchmark-results.json`, which records each parsed repetition, benchmark name, repetition number, iteration count, and timing values.

The environment metadata is a runner fingerprint, not proof that the runner had exclusive CPU or memory resources. Artifact retention supports inspection and run-to-run comparison; the project does not maintain a historical performance database or treat old cloud-runner measurements as a universal baseline.

### 3. Push-triggered same-runner regression comparison

The **Performance Regression - Core** workflow runs after a push to `main` when one or more of these paths change:

- `slight/**`
- `benchmarks/**`
- `pixi.toml`
- `pixi.lock`

It checks out the previous revision (`github.event.before`) and the pushed candidate (`github.sha`) as separate worktrees. Both revisions are benchmarked on the same GitHub-hosted Linux x86-64 runner. This reduces cross-machine variation; it does not eliminate time-varying host contention.

For each comparison (Core or one Hot-path group), the runner executes six benchmark invocations in alternating order:

1. Baseline
2. Candidate
3. Candidate
4. Baseline
5. Baseline
6. Candidate

Each invocation contains five repetitions per workload. Consequently, each revision contributes 15 repetition samples per workload, arranged as three invocation-level samples. The median of the five repetitions is calculated for each invocation. The three baseline/candidate invocation medians are then paired by order to calculate three percentage changes and three absolute timing changes.

For a given workload, percentage change is calculated as:

`(candidate median - baseline median) / baseline median * 100`

A positive percentage means slower execution; a negative percentage means faster execution. The comparator evaluates each workload independently.

### 4. Regression classifications

The initial thresholds are deliberately conservative and remain subject to calibration on GitHub-hosted runners:

| Classification | Rule |
| --- | --- |
| Regression | At least two of the three pairs show more than 10% slowdown **and** more than 0.0005 ms absolute slowdown |
| Advisory | If there is no confirmed regression or inconclusive result, at least two pairs show more than 5% slowdown and more than 0.0005 ms absolute slowdown |
| Inconclusive | Pair-to-pair percentage spread exceeds 20 percentage points and at least one pair has an absolute timing change greater than 0.0005 ms |
| Pass | None of the above conditions applies |

A confirmed regression takes precedence over the inconclusive classification. Inconclusive is not treated as a pass: the comparator exits non-zero because the evidence is too variable to support a reliable conclusion. A confirmed regression also exits non-zero. Advisory emits a GitHub warning but does not fail the workflow. A pass exits successfully.

The comparator rejects incomplete or malformed reports, unexpected or missing workloads, duplicate/missing repetitions, non-finite or non-positive timing values, and invalid iteration counts. Missing evidence is therefore a failed/inconclusive comparison, not a successful result.

The JSON comparison artifact records the baseline and candidate revision medians, each paired percentage and absolute change, median change, pair-to-pair spread, classification, runner identity, and comparison method. Regression artifacts are retained for 14 days.

### 5. Selecting affected Hot-path groups

The regression workflow always runs Core. It then diffs the baseline and candidate file paths and uses `scripts/benchmark_affected_groups.py` to select additional groups:

| Changed implementation | Additional groups |
| --- | --- |
| Connection, inner connection, API, or low-level `slight/c/**` | All seven groups |
| Statement, raw statement, binding, params, SQLite string | Execute, statement, query |
| Type conversion modules | Execute, statement, query |
| Row, column, result | Query |
| Transaction | Transaction |
| Scalar/aggregate/window functions | Functions |
| Virtual-table implementation | Vtab |
| Unknown `slight` implementation module | All seven groups (conservative fallback) |

Changes confined to benchmark definitions or Pixi dependency files still trigger Core, but do not select a Hot-path group unless implementation paths also match. This keeps targeted coverage tied to the code paths likely to be affected.

The regression workflow is a post-push guard: it reports on a commit after it has reached `main`; it does not prevent the commit from being created or pushed.

## Harness validation (not a performance run)

**Benchmark Harness Check** validates the machinery without timing the library. When benchmark scripts, benchmark sources, relevant workflow files, or Pixi configuration change, it:

- Compiles and runs Python unit tests for the sample collector, comparator, and affected-group mapping.
- Checks the comparator command-line interface.
- Compiles `benchmarks/run.mojo`.
- Validates Core, Extended, and all seven Hot-path CLI selections with `--validate-only`.
- Confirms invalid regimes and missing Hot-path group arguments are rejected.

This workflow is specifically designed not to execute performance benchmarks. It catches harness and configuration defects without adding benchmark noise or cost to ordinary correctness checks.

## Running benchmarks locally

From the repository root, with the Pixi environment installed:

```bash
# Representative Core workloads
pixi run benchmarks-core

# One selected subsystem (choose one group)
pixi run benchmarks-hot-path --group statement

# Complete suite
pixi run benchmarks-extended

# Existing complete-suite report with relative comparison against bench_result.txt
pixi run benchmarks
```

The legacy `benchmarks` task retains its relative-report behaviour. Its `bench_result.txt` comparison is a local convenience only; do not use a report from another machine or platform as a performance baseline.

## Practical guidance

- Use Core for the regular broad signal and the push-triggered regression guard.
- Use the relevant Hot-path group when investigating or changing a particular subsystem.
- Use Extended when investigating platform differences or doing a broader performance review.
- Compare baseline and candidate on the same runner wherever possible.
- Treat a single unusually fast or slow cloud run as weak evidence.
- Do not infer an improvement from a small percentage change near the timing floor.
- Investigate repeated regression classifications; rerun or inspect an inconclusive comparison rather than treating it as a pass.
- Keep benchmark setup outside the timed region unless setup is itself the operation being measured.
