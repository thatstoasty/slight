"""Tests for robust benchmark regression classification."""
import contextlib
import io
import json
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from scripts.compare_benchmark_commits import CORE_EXPECTED, classify_comparison, count_report_rows, validate_samples, main


class ReportShapeTests(unittest.TestCase):
    def test_counts_valid_and_malformed_benchmark_rows(self):
        report = """
| name | metric (ms) | iters | min (ms) | mean (ms) | max (ms) | total (ms) |
|------|-------------|-------|----------|-----------|----------|------------|
| connect_overhead | 0.01 | 100 | 0.009 | 0.01 | 0.011 | 1.0 |
| execute_batch | BROKEN | 100 | 0.009 | 0.01 | 0.011 | 1.0 |
"""
        self.assertEqual(count_report_rows(report), 2)

    def test_ignores_header_and_separator(self):
        report = """| name | metric | iters | min | mean | max | duration |
|------|------|------|------|------|------|------|
"""
        self.assertEqual(count_report_rows(report), 0)


class SampleValidationTests(unittest.TestCase):
    def setUp(self):
        self.expected = {"connect_overhead"}
        self.samples = [
            {"benchmark": "connect_overhead", "metric_ms": 0.01, "iterations": 100, "min_ms": 0.009, "mean_ms": 0.01, "max_ms": 0.011, "duration_ms": 1.0}
            for _ in range(5)
        ]

    def test_accepts_exact_complete_sample_set(self):
        grouped = validate_samples(self.samples, self.expected, "candidate")
        self.assertEqual(len(grouped["connect_overhead"]), 5)

    def test_missing_workload_is_inconclusive(self):
        with self.assertRaisesRegex(RuntimeError, "workload mismatch"):
            validate_samples([], self.expected, "candidate")

    def test_missing_repetition_is_inconclusive(self):
        with self.assertRaisesRegex(RuntimeError, "exactly 5 repetitions"):
            validate_samples(self.samples[:-1], self.expected, "candidate")

    def test_duplicate_repetition_is_not_silently_accepted(self):
        with self.assertRaisesRegex(RuntimeError, "exactly 5 repetitions"):
            validate_samples(self.samples + [self.samples[0]], self.expected, "candidate")

    def test_unexpected_workload_is_inconclusive(self):
        unexpected = self.samples + [
            {"benchmark": "untracked", "metric_ms": 0.01, "iterations": 100, "min_ms": 0.009, "mean_ms": 0.01, "max_ms": 0.011, "duration_ms": 1.0}
        ]
        with self.assertRaisesRegex(RuntimeError, "workload mismatch"):
            validate_samples(unexpected, self.expected, "candidate")

    def test_non_finite_timing_is_inconclusive(self):
        malformed = list(self.samples)
        malformed[0] = {**malformed[0], "mean_ms": float("nan")}
        with self.assertRaisesRegex(RuntimeError, "invalid timing"):
            validate_samples(malformed, self.expected, "candidate")

    def test_zero_or_negative_timing_is_inconclusive(self):
        for timing in (0.0, -0.01):
            malformed = list(self.samples)
            malformed[0] = {**malformed[0], "mean_ms": timing}
            with self.subTest(timing=timing), self.assertRaisesRegex(RuntimeError, "invalid timing"):
                validate_samples(malformed, self.expected, "candidate")

    def test_malformed_non_mean_metric_is_inconclusive(self):
        malformed = list(self.samples)
        malformed[0] = {**malformed[0], "max_ms": float("inf")}
        with self.assertRaisesRegex(RuntimeError, "invalid timing"):
            validate_samples(malformed, self.expected, "candidate")

    def test_inverted_timing_range_is_inconclusive(self):
        malformed = list(self.samples)
        malformed[0] = {**malformed[0], "min_ms": 0.02}
        with self.assertRaisesRegex(RuntimeError, "invalid timing"):
            validate_samples(malformed, self.expected, "candidate")

    def test_non_positive_iteration_count_is_inconclusive(self):
        malformed = list(self.samples)
        malformed[0] = {**malformed[0], "iterations": 0}
        with self.assertRaisesRegex(RuntimeError, "invalid timing"):
            validate_samples(malformed, self.expected, "candidate")


class ClassificationTests(unittest.TestCase):
    def test_single_cloud_outlier_does_not_create_regression(self):
        status, median_change, _, spread = classify_comparison(
            [0.2, 27.0, 0.8],
            [0.00001, 0.020, 0.00004],
            threshold_percent=10.0,
            minimum_absolute_ms=0.0005,
        )
        self.assertEqual(status, "inconclusive")
        self.assertAlmostEqual(median_change, 0.8)
        self.assertGreater(spread, 20.0)

    def test_one_extreme_pair_cannot_create_regression(self):
        status, median_change, _, spread = classify_comparison(
            [12.0, -45.0, 0.8],
            [0.010, -0.040, 0.00004],
            threshold_percent=10.0,
            minimum_absolute_ms=0.0005,
        )
        self.assertEqual(status, "inconclusive")
        self.assertAlmostEqual(median_change, 0.8)
        self.assertGreater(spread, 50.0)

    def test_large_percentage_spread_below_absolute_floor_is_not_inconclusive(self):
        status, _, _, _ = classify_comparison(
            [0.1, 35.0, 0.2],
            [0.000001, 0.000002, 0.000001],
            threshold_percent=10.0,
            minimum_absolute_ms=0.0005,
        )
        self.assertEqual(status, "pass")

    def test_two_consistent_regression_pairs_are_sufficient(self):
        status, _, _, _ = classify_comparison(
            [12.0, 13.0, -2.0],
            [0.010, 0.011, -0.002],
            threshold_percent=10.0,
            minimum_absolute_ms=0.0005,
        )
        self.assertEqual(status, "regression")

    def test_consistent_slowdown_is_regression(self):
        status, median_change, _, _ = classify_comparison(
            [12.0, 15.0, 13.0],
            [0.01, 0.012, 0.011],
            threshold_percent=10.0,
            minimum_absolute_ms=0.0005,
        )
        self.assertEqual(status, "regression")
        self.assertAlmostEqual(median_change, 13.0)

    def test_consistent_improvement_is_not_a_regression(self):
        status, median_change, _, _ = classify_comparison(
            [-18.0, -15.0, -17.0],
            [-0.01, -0.009, -0.011],
            threshold_percent=10.0,
            minimum_absolute_ms=0.0005,
        )
        self.assertEqual(status, "pass")
        self.assertLess(median_change, 0.0)

    def test_moderate_slowdown_is_advisory(self):
        status, _, _, _ = classify_comparison(
            [6.0, 7.0, 5.5],
            [0.002, 0.002, 0.002],
            threshold_percent=10.0,
            minimum_absolute_ms=0.0005,
        )
        self.assertEqual(status, "advisory")

    def test_classifier_requires_three_pairs(self):
        with self.assertRaisesRegex(ValueError, "exactly three"):
            classify_comparison([12.0, 13.0], [0.01, 0.01], 10.0, 0.0005)

    def test_classifier_rejects_empty_or_malformed_pairs(self):
        with self.assertRaises(ValueError):
            classify_comparison([], [], 10.0, 0.0005)
        with self.assertRaises(ValueError):
            classify_comparison([float("nan")], [0.01], 10.0, 0.0005)

    def test_absolute_floor_suppresses_tiny_timing_change(self):
        status, _, median_absolute_change, _ = classify_comparison(
            [20.0, 21.0, 22.0],
            [0.0001, 0.0001, 0.0001],
            threshold_percent=10.0,
            minimum_absolute_ms=0.0005,
        )
        self.assertEqual(status, "pass")
        self.assertLess(median_absolute_change, 0.0005)




class ComparatorIntegrationTests(unittest.TestCase):
    def _run_main_with_change(self, candidate_ms):
        samples = {}
        for name in CORE_EXPECTED:
            samples[name] = [0.01] * 5

        def fake_benchmark(worktree, label, revision, group, expected):
            value = candidate_ms if label.startswith("candidate") else 0.01
            return {name: [value] * 5 for name in expected}

        with tempfile.TemporaryDirectory() as directory:
            output = Path(directory) / "comparison.json"
            argv = [
                "compare_benchmark_commits.py",
                "--baseline", "baseline-sha",
                "--candidate", "candidate-sha",
                "--output", str(output),
            ]
            with patch("sys.argv", argv), \
                 patch("scripts.compare_benchmark_commits.run", return_value="candidate-sha"), \
                 patch("scripts.compare_benchmark_commits.checkout_revision"), \
                 patch("scripts.compare_benchmark_commits.benchmark", side_effect=fake_benchmark), \
                 patch("scripts.compare_benchmark_commits.subprocess.run"), \
                 contextlib.redirect_stdout(io.StringIO()):
                result = main()
            report = json.loads(output.read_text())
        return result, report

    def test_end_to_end_consistent_slowdown_fails(self):
        result, report = self._run_main_with_change(0.0115)
        self.assertEqual(result, 1)
        self.assertEqual(report["overall"], "regression")
        self.assertTrue(all(item["status"] == "regression" for item in report["comparisons"]))

    def test_end_to_end_improvement_passes(self):
        result, report = self._run_main_with_change(0.008)
        self.assertEqual(result, 0)
        self.assertEqual(report["overall"], "pass")
        self.assertTrue(all(item["status"] == "pass" for item in report["comparisons"]))



if __name__ == "__main__":
    unittest.main()
