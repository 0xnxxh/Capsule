from __future__ import annotations

import io
import sys
import tempfile
import unittest
from contextlib import redirect_stderr
from pathlib import Path
from unittest.mock import patch


SCRIPTS_DIR = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(SCRIPTS_DIR))

from common.io import read_json, read_json_object, write_json
from common.simple_yaml import parse_simple_yaml
from common.task_store import _activate_created_task


class SharedJSONIOTests(unittest.TestCase):
    def test_write_json_creates_parent_and_round_trips_object(self) -> None:
        with tempfile.TemporaryDirectory() as temporary_directory:
            path = Path(temporary_directory) / "nested" / "context.json"

            self.assertTrue(
                write_json(
                    path,
                    {"current_task": "task"},
                    create_parents=True,
                    trailing_newline=True,
                )
            )
            self.assertEqual(read_json(path), {"current_task": "task"})
            self.assertEqual(read_json_object(path), {"current_task": "task"})
            self.assertTrue(path.read_text(encoding="utf-8").endswith("\n"))

    def test_read_json_preserves_non_object_values(self) -> None:
        with tempfile.TemporaryDirectory() as temporary_directory:
            path = Path(temporary_directory) / "value.json"
            path.write_text('["task"]', encoding="utf-8")

            self.assertEqual(read_json(path), ["task"])
            self.assertIsNone(read_json_object(path))


class SharedSimpleYAMLTests(unittest.TestCase):
    def test_parser_handles_nested_lists_quotes_and_inline_comments(self) -> None:
        content = """
hooks:
  after_create:
    - "echo # retained"
runtime:
  mode: inline  # configured mode
"""

        self.assertEqual(
            parse_simple_yaml(content),
            {
                "hooks": {"after_create": ["echo # retained"]},
                "runtime": {"mode": "inline"},
            },
        )


class TaskActivationTests(unittest.TestCase):
    def test_activation_failure_is_reported_without_failing_creation(self) -> None:
        with tempfile.TemporaryDirectory() as temporary_directory:
            repo_root = Path(temporary_directory)
            task_dir = repo_root / ".trellis" / "tasks" / "07-15-cleanup"
            task_dir.mkdir(parents=True)
            stderr = io.StringIO()

            with patch(
                "common.active_task.resolve_context_key",
                side_effect=RuntimeError("activation unavailable"),
            ), redirect_stderr(stderr):
                _activate_created_task(task_dir, repo_root)

            self.assertIn("could not activate task for this session", stderr.getvalue())
            self.assertIn("activation unavailable", stderr.getvalue())


if __name__ == "__main__":
    unittest.main()
