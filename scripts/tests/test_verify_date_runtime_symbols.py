#!/usr/bin/env python3
"""Offline tests for the Date runtime import regression gate."""

import contextlib
import importlib.util
import io
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch


SCRIPT = Path(__file__).resolve().parents[1] / "verify-date-runtime-symbols.py"
SPEC = importlib.util.spec_from_file_location("verify_date_runtime_symbols", SCRIPT)
VERIFY = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(VERIFY)
MAGIC = b"\xcf\xfa\xed\xfe"
DATE_GE = "_$s10Foundation4DateV2geoiySbAC_ACtFZ"
DATE_LE = "_$s10Foundation4DateV2leoiySbAC_ACtFZ"


class DateRuntimeSymbolsTests(unittest.TestCase):
    def test_matches_complete_symbols_across_architectures(self):
        output = f"app (architecture arm64):\n  {DATE_GE}\napp (architecture x86_64):\n  {DATE_LE}\n"
        self.assertEqual(VERIFY.unsupported_symbols(output), {DATE_GE, DATE_LE})
        self.assertEqual(VERIFY.unsupported_symbols(DATE_GE + "_other"), set())

    def test_scans_debug_dylib_and_nested_framework(self):
        with tempfile.TemporaryDirectory() as directory:
            bundle = Path(directory) / "PlanBase.app"
            framework = bundle / "Frameworks/Core.framework/Core"
            framework.parent.mkdir(parents=True)
            framework.write_bytes(MAGIC)
            shim = bundle / "PlanBase"
            shim.write_bytes(MAGIC)
            debug = bundle / "PlanBase.debug.dylib"
            debug.write_bytes(MAGIC)
            (bundle / "Info.plist").write_text("resource")
            self.assertEqual(set(VERIFY.binaries_at(bundle)), {shim, debug, framework})

    def test_fails_if_nested_debug_binary_imports_operator(self):
        with tempfile.TemporaryDirectory() as directory:
            bundle = Path(directory) / "PlanBase.app"
            bundle.mkdir()
            (bundle / "PlanBase").write_bytes(MAGIC)
            (bundle / "PlanBase.debug.dylib").write_bytes(MAGIC)

            def nm(command, **kwargs):
                output = DATE_GE if command[-1].endswith(".dylib") else "_ordinarySymbol"
                return subprocess.CompletedProcess(command, 0, output, "")

            error = io.StringIO()
            with patch.object(VERIFY.subprocess, "run", side_effect=nm), contextlib.redirect_stderr(error):
                self.assertEqual(VERIFY.verify([bundle]), 1)
            self.assertIn("PlanBase.debug.dylib", error.getvalue())
            self.assertIn("Date.>=", error.getvalue())

    def test_passes_without_restricted_imports(self):
        with tempfile.TemporaryDirectory() as directory:
            binary = Path(directory) / "PlanBase"
            binary.write_bytes(MAGIC)
            with patch.object(VERIFY.subprocess, "run", return_value=subprocess.CompletedProcess([], 0, "_ordinarySymbol", "")), contextlib.redirect_stdout(io.StringIO()):
                self.assertEqual(VERIFY.verify([binary]), 0)

    def test_rejects_missing_or_non_macho_input(self):
        with tempfile.TemporaryDirectory() as directory:
            missing = Path(directory) / "missing"
            with self.assertRaisesRegex(ValueError, "Missing"):
                VERIFY.binaries_at(missing)
            with self.assertRaisesRegex(ValueError, "No Mach-O"):
                VERIFY.binaries_at(Path(directory))

    def test_symbol_tool_failure_is_not_a_pass(self):
        with tempfile.TemporaryDirectory() as directory:
            binary = Path(directory) / "PlanBase"
            binary.write_bytes(MAGIC)
            with patch.object(VERIFY.subprocess, "run", side_effect=subprocess.CalledProcessError(1, "nm")):
                with self.assertRaises(subprocess.CalledProcessError):
                    VERIFY.verify([binary])


if __name__ == "__main__":
    unittest.main()
