"""Offline controls for the stability runner. No Xcode or devices required."""
import contextlib
import importlib.util
import io
from pathlib import Path
import unittest
from unittest.mock import patch


spec = importlib.util.spec_from_file_location("stability", Path(__file__).resolve().parents[1] / "verify-stability.py")
runner = importlib.util.module_from_spec(spec)
spec.loader.exec_module(runner)


class WatchInstallTests(unittest.TestCase):
    activation = "Df PlanBaseWatch[420:10] [com.apple.wcd:WC] informing daemon ready for session state"
    failure = f"F  wcd[70:11] Failed to get applicationInfo for client with communicationID {runner.WATCH}"
    client = (f"Df wcd[70:11] <WCDClient: 0x1, communicationID: (null), identifier: {runner.WATCH}, "
              "connection: <NSXPCConnection: 0x2> connection from pid 420 on mach service named com.apple.wcd>")

    def test_registration_failure_before_first_activation_callback(self):
        trace = "\n".join([self.activation, self.failure, self.client])
        self.assertEqual(runner.watch_install_delay(trace, 420), "applicationInfo")
        for unrelated in [trace.replace("pid 420 ", "pid 4201 "), trace.replace(runner.WATCH, "other.bundle"),
                          trace.replace("(null)", runner.WATCH), trace.replace(self.failure, ""),
                          trace.replace(self.activation, ""), trace + "\nDf PlanBaseWatch[420:10] ActivationCompleted"]:
            with self.subTest(trace=unrelated):
                self.assertIsNone(runner.watch_install_delay(unrelated, 420))

    def test_only_the_launched_process_can_report_an_install_error(self):
        trace = "E  PlanBaseWatch[420:10] [com.apple.wcd:WC] errorHandler: YES with WCErrorDomain:7018"
        self.assertEqual(runner.watch_install_delay(trace, 420), "WCErrorDomain 7018")
        self.assertIsNone(runner.watch_install_delay(trace, 42))
        self.assertIsNone(runner.watch_install_delay(trace.replace("7018", "7007"), 420))
        self.assertIsNone(runner.watch_install_delay(trace.replace("7018", "70180"), 420))
        self.assertIsNone(runner.watch_install_delay(self.activation, 420))
        self.assertIsNone(runner.watch_install_delay("", 420))

    def test_stale_counterpart_database_must_follow_this_activation_and_connection(self):
        connected = (f"Df wcd[70:11] Accepting new connection from client with bundle ID {runner.WATCH} "
                     f"and communicationID {runner.WATCH}")
        stale = (f"E  wcd[70:12] Error checking if companion app installed for {runner.WATCH}, "
                 f'Error Domain=ACXErrorDomain Code=43 "Could not get application with counterpart bundle ID '
                 f'{runner.WATCH}: App database is out of sync."')
        trace = "\n".join([self.activation, connected, stale])
        self.assertEqual(runner.watch_install_delay(trace, 420), "ACXErrorDomain 43")
        for invalid in [trace.replace("[420:", "[4201:"), trace.replace(runner.WATCH, "other.bundle"),
                        trace.replace("Code=43 ", "Code=430 "), trace.replace("out of sync", "busy"),
                        trace.replace(connected, ""), trace.replace(stale, stale.replace("[70:", "[71:")),
                        "\n".join([connected, self.activation, stale]), "\n".join([stale, self.activation, connected]),
                        trace + "\nDf PlanBaseWatch[420:10] handleSessionStateChanged:"]:
            with self.subTest(trace=invalid):
                self.assertIsNone(runner.watch_install_delay(invalid, 420))


class RegressionLogTests(unittest.TestCase):
    def test_arrival_matrix_needs_all_six_cases_once(self):
        cases = ["close", "spaced", "deferred", "parentsFirst", "repeated", "restarted"]
        log = "\n".join(f"argument arrival → .{case} to actualImportOrder(_:) started" for case in cases)
        passed = "\n✔ Test actualImportOrder(_:) with 6 test cases passed"
        self.assertEqual(runner.arrival_cases(log + passed), cases)
        for invalid in [log, log.replace(".spaced", ".close") + passed, log.splitlines()[0] + passed]:
            with self.assertRaises(RuntimeError):
                runner.arrival_cases(invalid)

    def test_import_measurement_requires_exactly_one_completion(self):
        log = ("PB_STUDY SCHEDULE inserted=0 errors=false completion=1 maxMainGap=0.031 "
               "firstCPU=0.1 secondCPU=0.2 firstEnd=1 secondEnd=2")
        self.assertEqual(runner.schedule_values(log)[0]["maxMainGap"], 31)
        for change in ["completion=10", "completion=0 completion=1", "completion=2", ""]:
            with self.assertRaises(RuntimeError):
                runner.schedule_values(log.replace("completion=1", change))

    def test_native_ipad_checks_do_not_inherit_tiled_windows(self):
        run = runner.Run(Path("."), Path("."), "27.2")
        devices = [contextlib.nullcontext(name) for name in ("initial", "resized")]
        with patch.object(run, "simulator", side_effect=devices), patch.object(run, "app_test") as test:
            run.ipad()
        methods = {method: call.args[0] for call in test.call_args_list for method in call.args[2]}
        self.assertEqual(methods["testIPadUsesNativeWindowInPortraitAndLandscape"], "initial")
        self.assertEqual(methods["testAdaptiveSavedTaskRetainsCategoryAndSearchAcrossRotation"], "initial")
        for name in ["testAdaptiveBoardAndBookmarkRetainStateBesideAnotherApp",
                     "testAdaptiveCalendarAndArchiveRetainStateBesideAnotherApp",
                     "testAdaptiveMemoDraftSurvivesWindowResizeAndTiling"]:
            self.assertEqual(methods[name], "resized")

    def test_xctest_restart_cannot_hide_timeout_or_missing_method(self):
        run = runner.Run(Path("."), Path("."), "26.5")
        passed = "Test Case '-[Tests.Suite testFirst]' passed (1.0 seconds)."
        timeout = "Test Case '-[Tests.Suite testSecond]' exceeded execution time allowance of 3 minutes."
        done = "** TEST EXECUTE SUCCEEDED **"

        def replay(*lines):
            def log(_label, _command, *, on_line):
                for line in lines:
                    on_line(line)
                return "\n".join(lines)

            with patch.object(runner, "simctl"), patch.object(run, "build"), patch.object(run, "log", log), \
                    patch.object(run, "capture_runtime_issues"), contextlib.redirect_stdout(io.StringIO()):
                run.app_test("fixture", "ipad", ["testFirst", "testSecond"])

        second = passed.replace("testFirst", "testSecond")
        replay(passed, second, done)
        with self.assertRaisesRegex(RuntimeError, "Missing UI results"):
            replay(passed, done)
        with self.assertRaisesRegex(RuntimeError, "Failed tests"):
            replay(passed, timeout, second, done)
        with self.assertRaisesRegex(RuntimeError, "No successful tests"):
            replay(passed, second)


if __name__ == "__main__":
    unittest.main()
