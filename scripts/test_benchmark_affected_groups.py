"""Tests for changed-file to benchmark-group mapping."""
import unittest

from scripts.benchmark_affected_groups import affected_groups


class AffectedGroupTests(unittest.TestCase):
    def test_connection_changes_cover_connection_and_dependants(self):
        self.assertEqual(
            affected_groups(["slight/connection.mojo"]),
            {"connection", "execute", "statement", "query", "transaction", "functions", "vtab"},
        )

    def test_statement_and_binding_changes_cover_execution_and_queries(self):
        self.assertEqual(
            affected_groups(["slight/bind.mojo", "slight/raw_statement.mojo"]),
            {"execute", "statement", "query"},
        )

    def test_function_and_virtual_table_changes_are_targeted(self):
        self.assertEqual(
            affected_groups(["slight/functions.mojo", "slight/vtab/csvtab.mojo"]),
            {"functions", "vtab"},
        )

    def test_query_representation_changes_are_targeted(self):
        self.assertEqual(
            affected_groups(["slight/row.mojo", "slight/types/from_sql.mojo"]),
            {"execute", "statement", "query"},
        )

    def test_low_level_c_changes_cover_every_group(self):
        self.assertEqual(affected_groups(["slight/c/raw_bindings.mojo"]), {
            "connection", "execute", "statement", "query", "transaction", "functions", "vtab"
        })

    def test_unknown_implementation_module_fails_safe_to_all_groups(self):
        self.assertEqual(affected_groups(["slight/new_internal_module.mojo"]), {
            "connection", "execute", "statement", "query", "transaction", "functions", "vtab"
        })

    def test_non_implementation_files_do_not_trigger_hot_path_groups(self):
        self.assertEqual(affected_groups(["README.md", "tests/test_api.mojo"]), set())


if __name__ == "__main__":
    unittest.main()
