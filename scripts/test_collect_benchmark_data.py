"""Focused tests for benchmark report sample extraction."""
import unittest

from scripts.collect_benchmark_data import parse_samples


class ParseSamplesTests(unittest.TestCase):
    def test_preserves_each_repetition_in_report_order(self):
        report = """Running demo
| name | met (ms) | iters | min (ms) | mean (ms) | max (ms) | duration (ms) |
| ---- | -------- | ----- | -------- | --------- | -------- | ------------- |
| demo | 0.010 | 100 | 0.010 | 0.010 | 0.010 | 1.0 |
| demo | 0.012 | 100 | 0.012 | 0.012 | 0.012 | 1.2 |
| other | 0.020 | 50 | 0.020 | 0.020 | 0.020 | 1.0 |
"""
        samples = parse_samples(report)
        self.assertEqual(len(samples), 3)
        self.assertEqual(
            [(sample["benchmark"], sample["repetition"]) for sample in samples],
            [("demo", 1), ("demo", 2), ("other", 1)],
        )
        self.assertEqual(samples[1]["mean_ms"], 0.012)
        self.assertEqual(samples[2]["iterations"], 50)

    def test_ignores_non_table_and_malformed_rows(self):
        report = """Benchmark output
| name | met (ms) | iters | min (ms) | mean (ms) | max (ms) | duration (ms) |
| ---- | -------- | ----- | -------- | --------- | -------- | ------------- |
| demo | not-a-number | 100 | 0.01 | 0.01 | 0.01 | 1.0 |
"""
        self.assertEqual(parse_samples(report), [])


if __name__ == "__main__":
    unittest.main()
