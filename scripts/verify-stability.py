#!/usr/bin/env python3
"""PlanBase stability checks. All stores are synthetic and all simulators disposable."""
import argparse
import contextlib
import datetime
import json
import math
import os
from pathlib import Path
import plistlib
import re
import shutil
import statistics
import subprocess
import sys
import tempfile
import time

ROOT = Path(__file__).resolve().parents[1]
PHONE = "com.soraul2.easytask"
WATCH = PHONE + ".watchkitapp"
IPHONE = "iPhone-14-Pro"
IPAD = "iPad-A16"
SMALL = "iPhone-SE-3rd-generation"
TEST_BUNDLE = "PlanBaseLaunchUITests"
XCODE = ["-disableAutomaticPackageResolution", "-skipPackageUpdates", "-jobs", "5",
         "-parallel-testing-enabled", "NO", "-enableCodeCoverage", "NO"]
LOG_FILTER = 'subsystem == "com.soraul2.easytask" AND (category == "CloudKitSync" OR category == "CloudKitProbe")'


def check(condition, message):
    if not condition:
        raise RuntimeError(message)


def output(*args, cwd=ROOT, timeout=300):
    return subprocess.check_output(args, cwd=cwd, timeout=timeout, text=True).strip()


def simctl(*args):
    return output("xcrun", "simctl", *args)


def write_json(path, value):
    path.write_text(json.dumps(value, ensure_ascii=False, indent=2) + "\n")


def wait_for(read, predicate, label, seconds=120):
    deadline = time.monotonic() + seconds
    while True:
        value = read()
        if predicate(value):
            return value
        if time.monotonic() >= deadline:
            raise RuntimeError(f"Timeout waiting for {label}")
        time.sleep(1)


def destination(sim):
    return f"platform=iOS Simulator,id={sim},arch=arm64"


def data_directory(sim, bundle):
    path = Path(simctl("get_app_container", sim, bundle, "data"))
    check(sim in path.parts and path.is_dir(), "Not a test simulator container")
    return path / "Library/Application Support/PairTest"


def watch_install_delay(log, pid):
    """Only retry an install failure attributable to this Watch launch."""
    lines = log.splitlines()
    app = [line for line in lines if f"PlanBaseWatch[{pid}:" in line]
    if any(re.search(r"\bWCErrorDomain:7018\b", line) for line in app):
        return "WCErrorDomain 7018"
    # On a freshly paired simulator wcd can fail to identify the client
    # before it sends any activation state (or 7018) to the app.
    ready = next((line for line in app if "informing daemon ready for session state" in line), None)
    if not ready:
        return None
    if any("handleSessionStateChanged:" in line or "ActivationCompleted" in line for line in app):
        return None
    daemon = [line for line in lines if " wcd[" in line]
    missing = f"Failed to get applicationInfo for client with communicationID {WATCH}"
    if any(line.endswith(missing) for line in daemon) and any(
            f"communicationID: (null), identifier: {WATCH}," in line and f"connection from pid {pid} " in line
            for line in daemon):
        return "applicationInfo"
    # wcd can reuse a client on relaunch. In this case there is no new
    # client PID in its log. Only accept a connection and a stale counterpart
    # lookup by the same daemon, in order, after this process requested state.
    connected = f"Accepting new connection from client with bundle ID {WATCH} and communicationID {WATCH}"
    stale = (f"Error checking if companion app installed for {WATCH}, Error Domain=ACXErrorDomain Code=43 "
             f'"Could not get application with counterpart bundle ID {WATCH}: App database is out of sync."')
    connection = None
    for line in lines[lines.index(ready) + 1:]:
        service = re.search(r" wcd\[(\d+):", line)
        if service and line.endswith(connected):
            connection = service.group(1)
        elif service and service.group(1) == connection and stale in line:
            return "ACXErrorDomain 43"
    return None


class Run:
    def __init__(self, directory, scratch, runtime):
        self.directory = directory
        self.scratch = scratch
        self.runtime = runtime
        self.products = scratch / "Build/Build/Products"
        self.tests = {}
        self.frames = []
        self.runtime_frames = []
        self.created = []
        self.plan = None

    def log(self, label, command, *, cwd=ROOT, on_line=None, env=None):
        path = self.directory / (label + ".log")
        print(f"  {label} → {path.name}", flush=True)
        with path.open("x") as handle:
            with subprocess.Popen(command, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
                                  cwd=cwd, env=env) as proc:
                try:
                    for line in proc.stdout:
                        handle.write(line)
                        if line.startswith(("Test Case ", "✔ Test ", "PB_STUDY ", "PB_VOLUME ")):
                            handle.flush()
                        if on_line:
                            on_line(line)
                        if "Invalid frame dimension" in line:
                            self.frames.append([label, line.strip()])
                except BaseException:
                    proc.terminate()
                    raise
            code = proc.returncode
        if code:
            lines = path.read_text().splitlines()
            issues = [s for s in lines if re.search(r"error:|recorded an issue|Test Case .* failed", s)]
            for line in (issues or lines)[-8:]:
                print(line[:250], file=sys.stderr)
            raise RuntimeError(f"{label} failed ({code}). See {path}")
        return path.read_text()

    @contextlib.contextmanager
    def simulator(self, model=IPHONE, platform="iOS"):
        runtime = "com.apple.CoreSimulator.SimRuntime." + platform + "-" + self.runtime.replace(".", "-")
        name = f"PlanBase {model} {self.directory.name}"
        sim = simctl("create", name, "com.apple.CoreSimulator.SimDeviceType." + model, runtime)
        check(re.fullmatch(r"[0-9A-Fa-f-]{36}", sim), "Unexpected simulator identifier")
        self.created.append({"model": model, "runtime": runtime, "udid": sim})
        write_json(self.directory / "simulators.json", self.created)
        try:
            yield sim
        finally:
            # Only ever delete the identifier this invocation just created.
            subprocess.run(["xcrun", "simctl", "shutdown", sim], capture_output=True)
            simctl("delete", sim)

    def build(self, sim):
        if self.plan:
            return
        self.log("build-for-testing", ["xcodebuild", "-project", "PlanBase.xcodeproj", "-scheme",
                 "PlanBase-iOS", "-configuration", "Debug", "-destination", destination(sim),
                 "-derivedDataPath", self.scratch / "Build", *XCODE, "build-for-testing"])
        self.plan, = self.products.glob("PlanBase-iOS_*.xctestrun")

    def capture_runtime_issues(self, sim, label, process="PlanBase"):
        # Cross-check the app log even when XCTest coalesces runtime warnings
        # or the app is being exercised outside XCTest (paired Watch).
        predicate = (f'process == "{process}" AND (subsystem == "com.apple.runtime-issues" '
                     'OR eventMessage CONTAINS "Invalid frame dimension")')
        issues = simctl("spawn", sim, "log", "show", "--last", "1h", "--style", "json",
                        "--backtrace", "--predicate", predicate)
        (self.directory / (label + "-runtime.json")).write_text(issues)
        self.runtime_frames.extend([label, item["timestamp"]] for item in json.loads(issues)
                                   if "Invalid frame dimension" in item.get("eventMessage", ""))

    def watch(self):
        model = "Apple-Watch-SE-40mm-2nd-generation" if self.runtime == "26.5" else "Apple-Watch-SE-3-40mm"
        vision = ["xcrun", "--sdk", "macosx", "swift", ROOT / "scripts/benchmarks/WatchScreens.swift"]
        with self.simulator() as phone, self.simulator(model, "watchOS") as watch:
            self.build(phone)
            simctl("pair", watch, phone)
            simctl("bootstatus", phone, "-b")
            simctl("bootstatus", watch, "-b")
            app = self.products / "Debug-iphonesimulator/PlanBase.app"
            simctl("install", phone, app)
            simctl("install", watch, app / "Watch/PlanBaseWatch.app")
            channel = ("--ui-testing", "--ui-testing-empty-board", "--ui-testing-watch-pair")
            simctl("launch", "--terminate-running-process", phone, PHONE, *channel)
            journal = data_directory(phone, PHONE) / "phone-journal.json"
            state = data_directory(watch, WATCH) / "watch-state.json"

            def read():
                return json.loads(state.read_text()) if state.exists() else {}

            def launch(*extra):
                result = simctl("launch", "--terminate-running-process", watch, WATCH, *channel,
                                "--watch-companion-mode", *extra)
                print("  " + result, flush=True)
                return result

            def capture(label):
                simctl("io", watch, "screenshot", self.directory / ("watch-" + label + ".png"))

            def running(result):
                pid = result.rsplit(": ", 1)[-1]
                processes = simctl("spawn", watch, "launchctl", "list")
                check(any(row.split()[0] == pid and WATCH in row for row in processes.splitlines() if row),
                      "Watch app exited before the next launch")

            def capture_scene(label, result):
                # The store can be updated while watchOS still shows the
                # launch icon. Wait for a common, state-independent control.
                # Check the actual pending count and mode separately below.
                path = self.directory / f"watch-{label}.png"
                for attempt in range(5):
                    running(result)
                    capture(label)
                    text = output(*vision, path, timeout=20)
                    running(result)
                    if "빠른추가" in "".join(text.split()):
                        return
                    path.rename(self.directory / f"watch-{label}-loading-{attempt}.png")
                    time.sleep(0.5)
                raise RuntimeError(f"Watch scene did not appear after launch: {label}")

            delays = []

            def initial_reply():
                # Require the original process to survive each registration
                # failure. A generic timeout or a crash must fail this run.
                for attempt in range(4):
                    result = launch()
                    deadline = time.monotonic() + 30
                    while time.monotonic() < deadline:
                        if read().get("snapshot") is not None:
                            running(result)
                            return read(), result
                        time.sleep(1)
                    running(result)
                    pid = int(result.rsplit(": ", 1)[-1])
                    predicate = (f'(processIdentifier == {pid} AND subsystem == "com.apple.wcd") OR '
                                 f'(process == "wcd" AND eventMessage CONTAINS "{WATCH}")')
                    trace = simctl("spawn", watch, "log", "show", "--style", "compact", "--last", "3m",
                                   "--predicate", predicate)
                    delay = watch_install_delay(trace, pid)
                    check(delay, "No foreground reply or install error")
                    delays.append(delay)
                    capture(f"counterpart-pending-{attempt}")
                    running(result)
                    print(f"  Watch survived registration delay ({delay}).", flush=True)
                raise RuntimeError("Companion registration did not complete")

            def widget_count():
                path = state.parent / "Widget/watch-widget-v1.json"
                return json.loads(path.read_text()).get("todoCount") if path.exists() else None

            try:
                wait_for(journal.exists, bool, "simulated phone startup")
                first, initial_pid = initial_reply()
                check(not first["snapshot"]["tasks"] and not first["pending"], "Expected empty isolated phone")
                wait_for(widget_count, lambda n: n == 0, "initial widget")
                capture_scene("paired", initial_pid)
                offline_pid = launch("--ui-testing-watch-offline")
                offline = wait_for(read, lambda v: len(v.get("pending", [])) == 1, "durable offline command")
                wait_for(widget_count, lambda n: n == 1, "optimistic widget")
                capture_scene("offline", offline_pid)
                connected_pid = launch()
                after = wait_for(read, lambda v: not v.get("pending") and v.get("snapshot", {}).get("tasks"),
                                 "reconnected receipt")
                check(not after["failed"] and len(after["snapshot"]["tasks"]) == 1 and
                      after["snapshot"]["tasks"][0]["title"] == "연동 확인 작업", "Incorrect task after resend")
                receipts = json.loads(journal.read_text())["receipts"]
                check(len(receipts) == 1 and receipts[0]["accepted"] and
                      receipts[0]["commandID"] == offline["pending"][0]["id"], "Missing phone receipt")
                capture_scene("connected", connected_pid)
                resumed_pid = launch()
                resumed = wait_for(read, lambda v: v.get("snapshot", {}).get("revision", 0) >
                                   after["snapshot"]["revision"], "watch resumed")
                check(not resumed["pending"] and resumed["snapshot"]["tasks"] == after["snapshot"]["tasks"],
                      "Repeated task after Watch relaunch")
                check(widget_count() == 1, "Duplicate widget task")
                capture_scene("resumed", resumed_pid)
                check(resumed["snapshot"].get("supportsBookmarks") and
                      resumed["snapshot"]["tasks"][0]["bookmark"]["state"] == "unsaved",
                      "The paired phone did not advertise the new bookmark state")
                task = resumed["snapshot"]["tasks"][0]
                source = item = None
                for position, expected in enumerate(["saved", "hidden", "saved"], start=2):
                    launch("--ui-testing-watch-offline", "--ui-testing-watch-bookmark")
                    queued = wait_for(read, lambda v: len(v.get("pending", [])) == 1,
                                      "durable offline bookmark")
                    command = queued["pending"][0]
                    check("setSaved" in command["action"], "Expected a target-state bookmark action")
                    serial = launch()
                    fresh = wait_for(read, lambda v: not v.get("pending") and v.get("snapshot", {}).get("tasks"),
                                     "paired bookmark after relaunch")
                    running(serial)
                    current = fresh["snapshot"]["tasks"]
                    check(len(current) == 1 and not fresh["failed"] and all(
                        current[0].get(k) == task.get(k) for k in ("id", "title", "status", "updatedAt", "plannedDayKey")
                    ), "Bookmark changed the dated task")
                    bookmark = current[0]["bookmark"]
                    source = source or bookmark.get("sourceID")
                    item = item or bookmark.get("itemID")
                    check(source and item and bookmark["state"] == expected and bookmark["sourceID"] == source and
                          bookmark["itemID"] == item, "Bookmark source or state changed during retry")
                    received = json.loads(journal.read_text())["receipts"]
                    check(len(received) == position and received[-1]["accepted"] and
                          received[-1]["commandID"] == command["id"], "Invalid phone bookmark receipt")
                    check(widget_count() == 1, "Bookmark unexpectedly changed the widget task count")
                capture_scene("bookmark", serial)
                simctl("io", phone, "screenshot", self.directory / "watch-phone.png")
                independent = simctl("launch", "--terminate-running-process", watch, WATCH, "--ui-testing")
                capture_scene("independent", independent)
                self.tests["watch"] = {"pending": [0, 1, 0, 0], "singleReceipt": True,
                                       "installErrorsSurvived": len(delays), "registrationDelays": delays,
                                       "widgetCount": 1, "bookmarkStates": ["saved", "hidden", "saved"]}
            except Exception:
                capture("failure")
                simctl("io", phone, "screenshot", self.directory / "watch-phone-failure.png")
                raise
            finally:
                for sim, process in [(watch, "PlanBaseWatch"), (phone, "PlanBase")]:
                    predicate = (f'(process == "{process}" AND (subsystem CONTAINS "wcd" OR '
                                 'subsystem CONTAINS "WatchConnectivity" OR subsystem CONTAINS "libdispatch")) '
                                 'OR (process == "wcd" AND eventMessage CONTAINS "soraul2")')
                    trace = simctl("spawn", sim, "log", "show", "--style", "compact", "--last", "5m",
                                   "--predicate", predicate)
                    (self.directory / (process + "-pair.log")).write_text(trace)
                    self.capture_runtime_issues(sim, process + "-pair", process)

        # A valid receipt and correct Watch snapshot can still leave the open
        # phone board stale. Check the pixels independently of the journal.
        screenshots = [self.directory / ("watch-" + label + ".png")
                       for label in ["phone", "offline", "resumed", "independent"]]
        text = self.log("watch-screens", [*vision, *screenshots])
        lines = {line.split()[0]: "".join(line.split()[1:]) for line in text.splitlines() if line.startswith("watch-")}
        check(lines["watch-phone.png"].count("연동확인작업") == 1, "Phone board did not show exactly one task")
        check("반영대기1건" in lines["watch-offline.png"], "Missing offline status")
        check("연동모드" in lines["watch-resumed.png"] and "반영대기" not in lines["watch-resumed.png"],
              "Watch still waiting after receipt")
        check("완료" in lines["watch-independent.png"] and "연동모드" not in lines["watch-independent.png"],
              "Modern Watch scene missing")
        self.tests["watch"]["screens"] = len(lines)

    def app_test(self, sim, label, methods=(), *, hosted=False, system=False):
        self.build(sim)
        simctl("bootstatus", sim, "-b")
        plan = self.plan
        if system:
            config = plistlib.loads(plan.read_bytes())
            ui = [target for entry in config["TestConfigurations"] for target in entry["TestTargets"]
                  if target.get("IsUITestBundle")]
            check(len(ui) == 1, "Missing UI test target")
            for key in ["EnvironmentVariables", "TestingEnvironmentVariables"]:
                ui[0].setdefault(key, {})["PLANBASE_NOTIFICATION_DELIVERY_AUDIT"] = "1"
            plan = plan.with_name("delivery.xctestrun")
            plan.write_bytes(plistlib.dumps(config))

        selected = ["PlanBaseMobileTests"] if hosted else [
            f"{TEST_BUNDLE}/" + (name if "/" in name else TEST_BUNDLE + "/" + name) for name in methods
        ]
        check(bool(selected), "No test selection")
        command = [
            "xcodebuild", "test-without-building", "-xctestrun", plan, "-destination", destination(sim),
            "-resultBundlePath", self.directory / (label + ".xcresult"), "-parallel-testing-enabled", "NO",
            "-enableCodeCoverage", "NO", "-enablePerformanceTestsDiagnostics", "NO",
            "-test-timeouts-enabled", "YES", "-default-test-execution-time-allowance", "180",
            *["-only-testing:" + name for name in selected],
        ]
        results = {"passed": [], "skipped": [], "failed": []}
        self.tests[label] = results
        suites = set()

        def record(line):
            case = re.search(r"Test Case '-\[\w+\.(\w+) (\w+)\]' "
                             r"(passed|skipped|failed|exceeded execution time allowance)", line)
            if not case:
                return
            suite, method, outcome = case.groups()
            # After a timeout XCTest can restart the runner, omit the usual
            # 'failed' line and print a final summary of zero failures.
            if outcome.startswith("exceeded"):
                outcome = "failed"
            if outcome == "failed" and method in results["failed"]:
                return
            suites.add(suite)
            results[outcome].append(method)
            if not hosted or outcome != "passed":
                completed = sum(map(len, results.values()))
                count = str(completed) if hosted else f"{completed}/{len(selected)}"
                print(f"  {count} {method} {outcome}", flush=True)

        try:
            data = self.log(label, command, on_line=record)
        finally:
            self.capture_runtime_issues(sim, label)
        passed, skipped = results["passed"], results["skipped"]
        check(not results["failed"], f"Failed tests: {results['failed']}")
        check(passed and "** TEST EXECUTE SUCCEEDED **" in data, "No successful tests in " + label)
        missing = {name.split("/")[-1] for name in methods} - set(passed)
        check(not missing, f"Missing UI results: {missing}")
        allowed = {"testExportedFilesUseCompleteProtectionWhenStorageReportsIt"} if hosted else set()
        check(set(skipped) <= allowed, f"Unexpected skip: {skipped}")
        if hosted:
            check("testWatchAndWidgetObserveTheScreenContextAfterStartup" in passed, "Missing startup isolation")
            for suite in ["TaskNotificationSchedulerTests", "RetiredIntentTests",
                          "MobileBackupServiceTests", "MobileTextInputActivityTests",
                          "PlanBaseWidgetSnapshotIntegrationTests", "PlanBaseTaskLiveActivityStateTests"]:
                check(suite in suites, f"No results for {suite}")
        print(f"  {len(passed)} passed, {len(skipped)} skipped", flush=True)

    def hosted(self):
        with self.simulator() as sim:
            self.app_test(sim, "hosted", hosted=True)

    def iphone(self):
        with self.simulator() as sim:
            self.app_test(sim, "iphone", [
                "testArchiveCustomDayRangeKeepsSelectedEnd",
                "testBoardDayPickerPreservesDraftAndCancelsOrApplies",
                "testBoardDayPickerChoosesNonAdjacentCalendarDay",
                "testTaskDayPickerMovesCardOnlyAfterSaving",
                "testCalendarDayPickerKeepsEventRangeOrdered",
                "testTemplateQuickEntryAppliesExactAliasOnSelectedDay",
                "testTemplateShortcutConflictKeepsSavedTaskAndDraft",
                "testSavedTaskShortcutExactInputAndSuggestionsOnSelectedDay",
                "testFeatureHelpReturnsToEachSheet",
                "testRelatedRecoveryReviewsAndRestoresOnlySelection",
                "testRecoveryLargeTextKeepsRetryReachableAndUsesIsolatedStore",
                "testArchiveReviewImageCarouselShowsCanonicalLegacyAndMissingStates",
                "testArchiveShowsTasksWithoutReviewAndOpensDetail",
                "testDailyActivityLoadFailureCanRetryWithoutShowingEmptyState",
                "testDailyActivityWithoutReviewSearchAndDateNavigation",
                "testActivityGraphReopensSameDayAfterReturningToList",
                "testArchivePaneBackgroundContinuity",
                "testDiscoveryReviewReadActivityAndIndependentSearch",
                "testDiscoveryReviewScrollSurvivesPaneSwitch",
                "testUXLargestTextLandscapeCanOpenReview",
                "testReviewComposerIsDirectlyAccessibleFromBoard",
                "testMemoSettingsGroupsPreferencesAndKeepsNewMemoAccessible",
                "testReviewPhotoPickerCancelPreservesDraft",
                "testReviewPhotoAttachmentSaveReopenAndRemove",
                "testChecklistLoadFailureRetryAndReorderPersists",
                "testBoardChecklistsDefaultOpenIndependentlyAcrossStatuses",
                "testChecklistDraftSaveCancelAndProgressChip",
                "testKanbanDeleteRequiresConfirmation",
                "testKanbanStatusDestinationAndCompletionUndo",
                "testStaleCompletionLinkShowsFailureFeedback",
                "testKanbanCompletionUndoWithAccessibilityText",
                "testUXConsecutiveCompletionTargetsAndKeyboard",
                "testSavedTaskShortcutLargeTextPickerAndDuplicateValidation",
                "PlanBaseTypingSyncUITests/testQuickEntryDefersAndCoalescesImportsUntilEditingEnds",
                "PlanBaseTypingSyncUITests/testPendingImportsSurviveBackgroundAndResumeWithQuickEntryDraft",
                "PlanBaseTypingSyncUITests/testQuickEntryKeepsDraftAcrossDateChangeAndSubmitsOnNewDay",
                "testCalendarTodayDeepLinkReturnsFromBackgroundToCurrentDay",
                "testCalendarMonthSwipesMoveOneMonthAndKeepDayTaps",
                "testCalendarMonthSwipeKeepsPlacementAcrossMonths",
                "testCalendarSingleDayWrappingAndLargeTextRoutes",
                "testCalendarConflictPreservesDraftAndSavesIndependentCopy",
                "testCalendarExistingEventEditPersistsAfterReopening",
                "testCalendarDuplicateSaveFailureKeepsDraftAndRetries",
                "testCalendarSaveFailureKeepsDraftAndRetries",
                "testBackupPhotoExclusionExplainsScopeBeforeCreatingAFile",
                "testBackupPickersCanCancelAndReturnToRecords",
                "testBackupExportAndImportCompleteOnLocalDevice",
                "testProtectedBackupRequiresMatchingPasswordAndRetriesWithoutReselectingFile",
                "testNewReminderFailureKeepsTaskAndRetries",
                "testReplacementFailureWarnsAboutOldReminderAndRetries",
                "testDeniedReminderExplainsSettingsAndRecovers",
                "testUnavailableReminderSettingsCanBeCheckedAgain",
                "testReminderCompletionSkipsAlertForNoneAndPast",
                "testFutureReminderCompletionCanCancelAndThenPreservesRecord",
                "testCarryoverBatchConfirmsCountAndCanCancelWithoutChanges",
                "testCarryoverCompletionReportsFutureReminderCount",
                "testCarryoverMoveConfirmsOnlyRemainingTasks",
                "testBookmarkReusesCategoryAndRestoresHiddenOriginal",
                "testBulkClassifyWithNewCategoryAndLinkExistingCard",
                "testDoubleTapBookmarkAndCreateInSelectedCategory",
                "testTaskMenuLibrarySaveFailureCanRetry",
                "testSavedTaskCompletionCountAndUndo",
                "testSavedTaskLibrarySaveReuseAndManage",
                "testTaskEditorPreservesDraftAndSavesEstimateBeforeBookmark",
                "testLegacyFocusOnUpdatePreservesHistoryOnly",
                "testPrimaryTabNavigation",
                "testMemoPreservesEditsAcrossTabsAndBackgroundReturn",
                "testMemoInitialLoadFailureShowsRetryInsteadOfEmptyList",
                "testMemoContentLoadFailurePreventsEditingUntilRetry",
                "testMemoContentLoadFailureRetryWithLargestText",
                "testNewTextMemoLargeTypeKeepsKeyboardActionsReachable",
                "testMemoCooperativeQueryChangesAndTabReturnKeepUnsavedDraft",
                "testMemoTypedTextAndChecklistPersistAcrossRelaunch",
                "testMemoFailedDraftDiscardRequiresConfirmationWithLargeText",
                "testMemoSaveFailureCanRecoverAsNewMemoAndReopen",
                "testMemoLegacyDrawingSurvivesTextAndChecklistEdits",
                "testSavedTaskEditorSwipeAndCancelProtectDraft",
                "testTemplateCreateEditDiscardAndApply",
                "testTemplateCategoryFilterCreationAndPlacement",
                "testBoardTemplateCategoryIsAvailableForCalendarPlacement",
                "testTemplateBulkClassificationSharesCatalogAndCopyKeepsCategory",
                "testTemplateCategoryChangeAndRemovalKeepTheRoutine",
                "testTemplateSaveFailureKeepsDraftAndRetries",
                "testCalendarDayTemplatePlacementSummaryKeepsTasksAtAccessibilityTextSize",
                "testThemeEmojiLargeTextValidationAndSelection",
            ])

    def ipad(self):
        with self.simulator(IPAD) as sim:
            self.app_test(sim, "ipad", [
                "testBoardDayPickerPreservesDraftAndCancelsOrApplies",
                "testFeatureHelpReturnsToEachSheet",
                "testTemplateQuickEntryAppliesExactAliasOnSelectedDay",
                "testAdaptiveBoardKeepsScrolledTaskAndOpenDetailDraft",
                "testAdaptiveBoardRetainsQuickEntryAcrossRotation",
                "testAdaptiveBoardPreservesStatusAcrossColumnChanges",
                "testAdaptiveBoardUsesSingleColumnForAccessibilityText",
                "testReviewComposerIsDirectlyAccessibleFromBoard",
                "testMemoSettingsGroupsPreferencesAndKeepsNewMemoAccessible",
                "testAdaptiveChecklistKeepsInputAcrossColumnChanges",
                "testAdaptiveChecklistResumesAfterHidingSystemKeyboard",
                "testAdaptiveCalendarPreservesEventDraftAndDaySelection",
                "testCalendarHeaderOpensTemplatePlacementDirectly",
                "testIPadCalendarNewYearKeepsFirstWeekBelowWeekdays",
                "testCalendarMonthSwipesMoveOneMonthAndKeepDayTaps",
                "testCalendarMonthSwipeKeepsPlacementAcrossMonths",
                "testAdaptiveMemoDraftAndSelectionSurviveRotation",
                "testAdaptiveMemoSurvivesColumnCollapseAndExpansion",
                "testAdaptiveMemoPreservesChecklistAndDrawingAcrossColumnChanges",
                "testAdaptiveArchiveSelectionSurvivesColumnCollapse",
                "testActivityGraphReopensSameDayAfterReturningToList",
                "testIPadActivityGraphUsesSidebarWidthAndOpensYear",
                "testIPadActivityYearKeepsAllWeeksWhenWindowNarrows",
                "testDailyActivityLargeTextAndIPadLayout",
                "testAdaptiveArchivePreservesReviewDraftAcrossRotation",
                "testAdaptiveSavedTaskRetainsCategoryAndSearchAcrossRotation",
                "testTemplateCategoryFilterCreationAndPlacement",
                "testTemplateCategoryChangeAndRemovalKeepTheRoutine",
                "testBookmarkReusesCategoryAndRestoresHiddenOriginal",
                "testIPadUsesNativeWindowInPortraitAndLandscape",
                "testArchivePaneBackgroundContinuity",
                "testDiscoveryReviewReadActivityAndIndependentSearch",
                "testDiscoveryReviewScrollSurvivesPaneSwitch",
            ])

        # iPadOS can restore a different window size for each orientation.
        # Give the native full-screen checks an untouched simulator and keep
        # actual resizing + Settings tiling on a separate one.
        with self.simulator(IPAD) as sim:
            self.app_test(sim, "ipad-windowing", [
                "testAdaptiveBoardAndBookmarkRetainStateBesideAnotherApp",
                "testAdaptiveCalendarAndArchiveRetainStateBesideAnotherApp",
                "testAdaptiveMemoDraftSurvivesWindowResizeAndTiling",
            ])

    def small(self):
        with self.simulator(SMALL) as sim:
            self.app_test(sim, "small", [
                "testBoardDateAndTemplateHelpWithLargeText",
                "testMemoSettingsGroupsPreferencesAndKeepsNewMemoAccessible",
                "testCarryoverCompletionReportsFutureReminderCount",
                "testCarryoverLastItemKeepsFeedbackAndLargeTextLayout",
                "testActivityGraphReopensSameDayAfterReturningToList",
                "testCalendarDayPickerKeepsEventRangeOrdered",
                "testTemplateQuickEntryAppliesExactAliasOnSelectedDay",
                "testFeatureHelpReturnsToEachSheet",
                "testMemoPreservesEditsAcrossTabsAndBackgroundReturn",
                "testMemoInitialLoadFailureShowsRetryInsteadOfEmptyList",
                "testMemoContentLoadFailureRetryWithLargestText",
                "testMemoFailedDraftDiscardRequiresConfirmationWithLargeText",
                "testMemoCreationChoiceAndEmptyDraftLeaveNoRows",
                "testMemoChecklistLargeTextPreservesTitlesAndCompletion",
                "testMemoCompositeModeMenuKeepsTextAndDrawingWithLargeText",
                "testNewTextMemoLargeTypeKeepsKeyboardActionsReachable",
                "testDailyActivityLargeTextAndIPadLayout",
                "testSavedTaskShortcutLargeTextPickerAndDuplicateValidation",
                "testSavedTaskLibraryLargeTextAndSelectedDate",
                "testBookmarkReusesCategoryAndRestoresHiddenOriginal",
                "testCalendarHeaderOpensTemplatePlacementDirectly",
                "testCalendarMonthSwipesMoveOneMonthAndKeepDayTaps",
                "testTemplateBulkClassificationSharesCatalogAndCopyKeepsCategory",
                "testUXConsecutiveCompletionTargetsAndKeyboard",
            ])

    def delivery(self):
        for label, case in [
            ("notification-allow", "testTaskReminderRequestsPermissionAndDeliversNotification"),
            ("notification-deny", "testTaskReminderDeniedPermissionExplainsAndOpensSettings"),
        ]:
            with self.simulator() as sim:
                self.build(sim)
                simctl("bootstatus", sim, "-b")
                simctl("install", sim, self.products / "Debug-iphonesimulator/PlanBase.app")
                simctl("launch", "--terminate-running-process", sim, PHONE,
                       "--ui-testing", "--ui-testing-empty-board", "--ui-testing-notification-delivery")
                # A newly created simulator may report boot complete before the
                # system notification service answers. No authorization is requested yet.
                predicate = ('process == "PlanBase" AND subsystem == "com.apple.UserNotifications" '
                             'AND eventMessage CONTAINS "Got notification settings"')
                ready = wait_for(lambda: simctl("spawn", sim, "log", "show", "--last", "4m",
                                                "--style", "compact", "--predicate", predicate),
                                 lambda text: "Got notification settings" in text, "notification settings", 180)
                (self.directory / (label + "-ready.log")).write_text(ready)
                self.app_test(sim, label, [case], system=True)

    def package(self, name, *, baseline=False, studies=(), sources=()):
        """Never replace the user's working tree or switch branches to run a comparison."""
        package = self.scratch / name
        package.mkdir()
        if baseline:
            commit = output("git", "rev-parse", "--verify", "4cc1d01^{commit}")
            archive = self.scratch / (name + ".tar")
            output("git", "archive", "--format=tar", "--output", archive, commit, "Package.swift",
                   "shared/Core", "shared/PlanBaseCore")
            output("tar", "-xf", archive, "-C", package)
        else:
            shutil.copy2(ROOT / "Package.swift", package)
            for folder in ["Core", "PlanBaseCore"]:
                shutil.copytree(ROOT / "shared" / folder, package / "shared" / folder)
        tests = package / "shared/Tests"
        tests.mkdir(parents=True)
        for path in [ROOT / "scripts/benchmarks" / (n + ".swift") for n in studies] + list(sources):
            shutil.copy2(path, tests / path.name)
        return package

    def package_test(self, package, label, *, sim=None, testable=False, only=None, on_line=None):
        if sim is None:
            env = dict(os.environ, SDKROOT=output("xcrun", "--sdk", "macosx", "--show-sdk-path"))
            command = ["swift", "test", "-j", "5", "--no-parallel"]
            if only:
                command.extend(["--filter", only])
            data = self.log(label, command, cwd=package, env=env)
        else:
            data = self.log(label, [
                "xcodebuild", "-scheme", "PlanBase", "-configuration", "Release", "-destination",
                destination(sim), "-derivedDataPath", self.scratch / (package.name + "-DD"),
                "-resultBundlePath", self.directory / (label + ".xcresult"),
                *XCODE, "CODE_SIGNING_ALLOWED=NO", *(["ENABLE_TESTABILITY=YES"] if testable else []), "test",
            ], cwd=package, on_line=on_line)
            check("** TEST SUCCEEDED **" in data, "Missing Xcode result")
        passed = re.findall(r"✔ Test (?!run with )(.+?) passed after ", data)
        total = re.search(r"✔ Test run with (\d+) tests? .*passed after", data)
        check(total and int(total[1]) == len(passed) > 0, f"Skipped or incomplete Swift tests in {label}")
        self.tests[label] = {"passed": passed}
        print(f"  {len(passed)} passed", flush=True)
        return data

    def desktop(self):
        package = self.package("Desktop", studies=["DesktopSmoke"], sources=[
            ROOT / "desktop/App/Features/Calendar/DesktopEventEditorSheets.swift",
            ROOT / "desktop/App/Features/Board/DesktopKanbanComponents.swift",
            ROOT / "desktop/App/Features/Board/DesktopTaskDetailSheet.swift",
            ROOT / "shared/Tests/CalendarEventEditingTests.swift",
        ])
        data = self.package_test(package, "desktop")
        for method in ["desktopBookmarkLayoutsPreserveSavedDefinitionAndDatedTask",
                       "desktopTemplateCategoriesFitBoardAndCalendarWithoutApplyingTasks",
                       "desktopConflictAndTransferSheetsKeepTheDraftAndOriginal",
                       "desktopWindowsUseTheExplicitStartupContext"]:
            check(f"✔ Test {method}() passed" in data, f"Missing desktop test: {method}")

    def data(self):
        sources = [ROOT / "shared/Tests" / (name + "Tests.swift") for name in [
            "DeferredRelationship", "CalendarEventEditing", "BackupProtection", "BackupTransfer",
            "CloudKitLogPrivacy", "ImportWorker", "WatchCompanion",
            "SavedTaskBookmark", "LegacyFocusRetirement",
            "DailyActivity", "GoalDailyActivityInterleave", "GoalArchiveCacheValidity",
        ]]
        package = self.package("Data", sources=sources)
        with self.simulator() as sim:
            simctl("bootstatus", sim, "-b")
            stream = self.directory / "privacy-live.log"
            with stream.open("x") as sink:
                process = subprocess.Popen(["xcrun", "simctl", "spawn", sim, "log", "stream", "--style", "compact",
                                            "--level", "info", "--predicate", LOG_FILTER],
                                           stdout=sink, stderr=subprocess.STDOUT)
                try:
                    data = self.package_test(package, "data", sim=sim, testable=True)
                    self.tests["data"]["arrivalCases"] = arrival_cases(data)
                    for source in sources:
                        methods = re.findall(r"@Test(?:\([^\n]*\))?\s+(?:@MainActor\s+)?func (\w+)\(",
                                             source.read_text())
                        check(methods and all("✔ Test " + method + "(" in data for method in methods),
                              f"Missing results from {source.name}")
                    wait_for(stream.read_text, lambda s: "RESULT {" in s and "CloudKit import failed:" in s,
                             "live log markers", 30)
                finally:
                    process.terminate()
                    process.wait(timeout=10)
            saved = self.directory / "privacy-saved.log"
            saved.write_text(simctl("spawn", sim, "log", "show", "--last", "20m", "--style", "compact",
                                    "--predicate", LOG_FILTER))
            for path in [stream, saved]:
                log = path.read_text()
                check("CloudKit import failed: CKErrorDomain(2) <- Other(77) <- NSURLErrorDomain(-1001) "
                      "<- CKErrorDomain(25)" in log and
                      'RESULT {"kind":"event","passed":false,"role":"reader"}' in log,
                      f"Missing positive control in {path.name}")
                canaries = r"PB_PRIVATE_CANARY|A55F234C|file:///|@example.invalid|reason=|recovery="
                check(not re.search(canaries, log, re.I), f"Privacy regression in {path.name}")
                self.tests[path.stem] = {"syncMarker": True, "probeMarker": True, "rawMatches": 0}

    def backup(self):
        package = self.package("Backup", studies=["BackupVolume", "BackupExchange", "BenchmarkPNG"])
        (package / "exchange").mkdir()
        (package / "exchange/benchmark-only").touch()
        first = self.package_test(package, "backup-mac-write")
        with self.simulator() as sim:
            simctl("bootstatus", sim, "-b")
            second = self.package_test(package, "backup-ios", sim=sim)
        third = self.package_test(package, "backup-mac-read", only="exchangeBackupPackages")
        verifies = "sha256=ok links=ok order=ok"
        for data in [first, second]:
            for expected in ["count=36", "count=37", "legacyReader=ok", "excludedMerge=ok retained=37",
                             f"verified=37 pass=1 {verifies}", f"verified=37 pass=2 {verifies}",
                             f"restored=control count=36 {verifies}",
                             *(f"boundary={delta}" for delta in (-1, 0, 1)),
                             *(f"restored=boundary{delta} count=37 {verifies}" for delta in (-1, 0, 1))]:
                check(data.count(f"PB_VOLUME {expected} ") == 1, f"Missing or repeated volume result: {expected}")
        for source, result in [("mac", second), ("ios", third)]:
            for name in ["plain-1", "plain-37", "sealed-1", "sealed-37"]:
                check(f"PB_VOLUME verified-from={source} name={name} sha256=ok links=ok order=ok library=ok" in result,
                      f"Exchange failed: {source} {name}")
        self.tests["exchange"] = {"verified": 8}

    def performance(self):
        measurements = {}
        with self.simulator() as sim:
            simctl("bootstatus", sim, "-b")
            for version in ["before", "after"]:
                package = self.package(version, baseline=version == "before", studies=["ImportResponsiveness"])
                measurements[version] = self.compare_orders(sim, package, version)
                for source in ["ImportOverlap", "BenchmarkPNG"]:
                    shutil.copy2(ROOT / "scripts/benchmarks" / (source + ".swift"), package / "shared/Tests")
                (package / "shared/Tests/Order.swift").write_text("let studyOrder: [Int] = []\n")
                label = version + "-overlap"
                data = self.package_test(package, label, sim=sim)
                gaps = schedule_values(data)
                check(data.count("PB_STUDY OVERLAP_END ") == len(gaps) == 3, "Missing overlap rounds")
                self.tests[label]["maxMainGapMS"] = [s["maxMainGap"] for s in gaps]
        comparison = compare_measurements(measurements["before"], measurements["after"])
        write_json(self.directory / "comparison.json", comparison)
        for size, result in comparison.items():
            print(f"  {size:5d} records: median main gap {result['beforeMS'][1]:.2f} → "
                  f"{result['afterMS'][1]:.2f} ms ({result['medianChangePercent']:+.1f}%)")

    def compare_orders(self, sim, package, version):
        sizes = [20, 500, 1000, 3000, 5000]
        orders = {"ascending": sizes, "descending": sizes[::-1], "mixed": [1000, 20, 3000, 5000, 500]}
        samples = {size: [] for size in sizes}
        loads = []
        thermals = set()
        for name, order in orders.items():
            label = version + "-" + name
            (package / "shared/Tests/Order.swift").write_text(f"let studyOrder = {order}\n")
            host = {"before": host_load(), "samples": []}

            def record(line):
                if line.startswith("PB_STUDY SAMPLE "):
                    host["samples"].append({"time": time.time(), "load": os.getloadavg(), "sample": line.strip()})

            data = self.package_test(package, label, sim=sim, on_line=record)
            host["after"] = host_load()
            write_json(self.directory / (label + ".load.json"), host)
            check(f"PB_STUDY OS=Version {self.runtime}" in data, "Unexpected simulator OS")
            rows = re.findall(r"PB_STUDY SAMPLE n=(\d+) round=(\d+) main=true thermal=(\d+)", data)
            check([(int(n), int(r)) for n, r, _ in rows] == [(n, r) for n in order for r in range(1, 5)],
                  f"Size or order mismatch in {label}")
            check([int(n) for n in re.findall(r"PB_STUDY END n=(\d+) unchanged=true", data)] == order,
                  f"Record verification failed in {label}")
            schedules = schedule_values(data)
            check(len(schedules) == len(host["samples"]) == 20, "Expected 20 measurements per order")
            loads.extend(s["load"][0] for s in host["samples"])
            for (n, _, thermal), schedule in zip(rows, schedules):
                thermals.add(int(thermal))
                samples[int(n)].append(schedule)
        summary = {"columns": ["min", "median", "max", "populationStdDev"], "stats": {},
                   "host1min": statistics_summary(loads), "thermal": sorted(thermals), "runs": samples}
        for size, results in samples.items():
            check(len(results) == 12, "Expected 12 measurements per size")
            stats = {key: statistics_summary([row[key] for row in results]) for key in results[0]}
            print(f"  {version} {size} main gaps (ms): {stats['maxMainGap']}", flush=True)
            summary["stats"][size] = stats
        write_json(self.directory / (version + "-summary.json"), summary)
        return summary


def compare_measurements(before, after):
    comparison = {}
    for size in before["stats"]:
        old, new = [summary["stats"][size]["maxMainGap"] for summary in (before, after)]
        gap_orders = {}
        for i, label in enumerate(["ascending", "descending", "mixed"]):
            gap_orders[label] = [
                round(statistics.median(row["maxMainGap"] for row in summary["runs"][size][4*i:4*i+4]), 2)
                for summary in (before, after)
            ]
        comparison[int(size)] = {"beforeMS": old, "afterMS": new,
                                 "medianChangePercent": round((new[1] / old[1] - 1) * 100, 2),
                                 "orderMedianMS": gap_orders}
    return comparison


def arrival_cases(data):
    expected = {"close", "spaced", "deferred", "parentsFirst", "repeated", "restarted"}
    cases = re.findall(r"argument arrival → \.(\w+) to actualImportOrder\(_:\) started", data)
    check(len(cases) == len(expected) and set(cases) == expected and
          "✔ Test actualImportOrder(_:) with 6 test cases passed" in data,
          f"Incomplete import arrival tests: {cases}")
    return cases


def schedule_values(data):
    values = []
    for line in data.splitlines():
        if line.startswith("PB_STUDY SCHEDULE "):
            fields = line.split()[2:]
            pairs = dict(item.split("=", 1) for item in fields)
            check(len(pairs) == len(fields) and pairs.get("inserted") == "0" and
                  pairs.get("errors") == "false" and pairs.get("completion") == "1",
                  "Missing or duplicated import completion")
            values.append({key: 1000 * float(pairs[key])
                           for key in ["maxMainGap", "firstCPU", "secondCPU", "firstEnd", "secondEnd"]})
            sample = values[-1]
            check(all(math.isfinite(value) for value in sample.values()) and sample["maxMainGap"] > 0
                  and 0 < sample["firstEnd"] <= sample["secondEnd"], "Invalid import measurement")
    return values


def host_load():
    return output("top", "-l", "1", "-n", "0").splitlines()[:9] + output("pmset", "-g", "therm").splitlines()


def statistics_summary(values):
    return [round(fn(values), 2) for fn in [min, statistics.median, max, statistics.pstdev]]


def main():
    groups = {
        "apps": ["hosted", "iphone", "ipad", "small", "desktop"],
        "system": ["delivery", "watch"],
    }
    checks = ["hosted", "iphone", "ipad", "small", "desktop", "data", "watch", "delivery", "performance", "backup"]
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("checks", nargs="+", choices=[*groups, *checks])
    parser.add_argument("--runtime", choices=["26.5", "27.2"], default="27.2")
    args = parser.parse_args()
    os.environ.pop("SDKROOT", None)
    os.umask(0o077)
    plan = list(dict.fromkeys(name for key in args.checks for name in groups.get(key, [key])))
    local = ROOT / ".local"
    local.mkdir(exist_ok=True)
    directory = Path(tempfile.mkdtemp(prefix="stability-", dir=local))
    print("Results:", directory, flush=True)
    details = {"steps": plan, "runtime": args.runtime, "started": datetime.datetime.now().astimezone().isoformat(),
               "gitHead": output("git", "rev-parse", "HEAD"), "xcode": output("xcodebuild", "-version"),
               "completed": [], "passed": False}
    with tempfile.TemporaryDirectory(prefix="PlanBase-", dir="/private/tmp") as scratch:
        runner = Run(directory, Path(scratch), args.runtime)
        details.update(tests=runner.tests, invalidFrames=runner.frames, runtimeFrameEvents=runner.runtime_frames)
        try:
            for name in plan:
                print(f"Running {name}", flush=True)
                getattr(runner, name)()
                details["completed"].append(name)
                write_json(directory / "summary.json", details)
            check(not runner.frames and not runner.runtime_frames,
                  f"Invalid frame dimensions: {len(runner.frames)} XCTest warnings, "
                  f"{len(runner.runtime_frames)} app log events")
            details["passed"] = True
        finally:
            details["finished"] = datetime.datetime.now().astimezone().isoformat()
            write_json(directory / "summary.json", details)
    print("All selected checks passed:", directory)


if __name__ == "__main__":
    main()
