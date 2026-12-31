# SPDX-License-Identifier: MIT
"""Regression tests for FULL=1 make validate and its nested eval checks."""

import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[2]
MAKEFILE = r"""
steps := format-check lint check-architecture check-specs check-standard check-tools build test mutation eval-selfcheck
.PHONY: $(steps)
$(steps):
	@echo $@ >> ran
	@if test "$@" = eval-selfcheck; then echo "$$FULL" > eval-full; fi
	@test "$@" != "$$FAIL_STEP"
"""


class ValidateTest(unittest.TestCase):
    def validate(self, fail_step=""):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            (root / "scripts").mkdir()
            shutil.copyfile(ROOT / "scripts/validate.sh", root / "scripts/validate.sh")
            (root / "Makefile").write_text(MAKEFILE)
            # Never import the invoking make's jobserver, flags or overrides.
            env = {"PATH": os.environ["PATH"], "FULL": "1", "FAIL_STEP": fail_step}
            result = subprocess.run(
                ["bash", "scripts/validate.sh"], cwd=root, env=env,
                capture_output=True, text=True, timeout=20,
            )
            self.assertEqual(result.returncode, int(bool(fail_step)),
                             result.stdout + result.stderr)
            ran = (root / "ran").read_text().splitlines()
            self.assertEqual(ran.count("mutation"), 1)
            self.assertEqual(ran.count("eval-selfcheck"), 1)
            report = json.loads((root / "build/validate.json").read_text())
            self.assertEqual([s["step"] for s in report["steps"]], ran)
            self.assertEqual(report["ok"], not fail_step)
            self.assertEqual([s["step"] for s in report["steps"] if not s["ok"]],
                             [fail_step] if fail_step else [])
            return (root / "eval-full").read_text().strip()

    def test_full_does_not_recurse_into_eval_selfcheck(self):
        # The real eval worker runs make validate in its own scratch copy.
        self.assertNotEqual(self.validate(), "1")

    def test_failed_checks_reach_exit_status_and_report(self):
        for step in ("lint", "mutation", "eval-selfcheck"):
            with self.subTest(step=step):
                self.validate(fail_step=step)
