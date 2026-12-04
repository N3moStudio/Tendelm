#!/usr/bin/env python3
"""Build once and run independently booted, serial iOS simulator test shards."""

import argparse
import json
import os
from pathlib import Path
import re
import subprocess
import sys


UI_TARGET = "TendelmUITests"
# Build 17 recorded 864 tests. The native Files handoff adds three regressions.
# The expected Observation failure counts toward the recorded total.
MINIMUM_UNIT_TESTS = 867
EXCLUDED = {"ScreenshotTests", "HomeScreenWidgetTests"}
PHONE_CLASSES = {
    "appearance-light": {
        "AppIconPickerTests", "HabitThemePickerTests", "TodayCardSlotTests",
    },
    "settings": {
        "DayStartPickerTests", "PasteImportTests", "SettingsPresentationUITests",
    },
    "review-report": {"ReviewReportUITests"},
    "timers": {"HabitTimerUITests"},
    "archive": {"ArchivedHabitsTests"},
    "completion-history": {"CompletionHistoryTests"},
    "day-edit": {"DayEditPopoverTests"},
    "habit-logging": {
        "DayCompletionCelebrationTests", "LogValueSheetTests", "OverviewDayEditTests",
        "PreStartDayTests",
    },
    "habit-management": {"DevModeSwapTests", "RecentlyDeletedUITests", "ReorderingUITests"},
}
PERSONAL_EDITOR = {
    "testChooseFutureDateThenEditAndRelaunch", "testCreateResetUndoEditAndRelaunch",
    "testCardsPreserveHabitNavigationAndCreation", "testScheduledTrackerStartsAutomatically",
    "testExternalImportEntryAndHelp", "testCapturePersonalScreens", "testCaptureLargeText",
}


def run(*command, timeout, log=None):
    print("$ " + " ".join(str(argument) for argument in command), flush=True)
    if log is None:
        return subprocess.check_output(command, text=True, timeout=timeout)
    try:
        with log.open("w", encoding="utf-8") as stream:
            subprocess.run(command, stdout=stream, stderr=subprocess.STDOUT, check=True, timeout=timeout)
    finally:
        logs = log.read_text(encoding="utf-8", errors="replace").splitlines()
        for i, line in enumerate(logs[:-100]):
            if "error:" in line or ("Test Case" in line and " failed (" in line):
                print("\n".join(logs[max(0, i - 8):i + 1]))
        for line in logs[-100:]:
            print(line)


def simulator_destination(family, evidence):
    # Each hosted job owns its VM. Reuse an installed device so that XCTest
    # does not spend its first app launch initializing a freshly created OS.
    command = ("xcrun", "simctl", "list", "devices", "available", "-j")
    try:
        inventory = run(*command, timeout=150)
    except subprocess.TimeoutExpired:
        print("Retrying the simulator inventory after CoreSimulator startup.", flush=True)
        inventory = run(*command, timeout=150)
    (evidence / "available-devices.json").write_text(inventory)
    runtimes = json.loads(inventory)["devices"]
    ios = sorted(
        (runtime for runtime in runtimes if ".iOS-" in runtime),
        key=lambda runtime: tuple(map(int, re.findall(r"\d+", runtime))),
        reverse=True,
    )
    for runtime in ios:
        candidates = [device for device in runtimes[runtime] if device["name"].startswith(family)]
        if candidates:
            preferred = "iPhone 17 Pro" if family == "iPhone" else "iPad Air"
            device = next((item for item in candidates if item["name"] == preferred), None)
            if device is None:
                device = next((item for item in candidates if item["name"].startswith(preferred)), candidates[0])
            (evidence / "destination.json").write_text(json.dumps(
                {"runtime": runtime, "name": device["name"], "udid": device["udid"]}, indent=2,
            ) + "\n")
            return device["udid"]
    raise RuntimeError(f"No available {family} simulator.")


def prepare_ui_simulator(root, evidence, udid, dark):
    run("xcrun", "simctl", "bootstatus", udid, "-b", timeout=600, log=evidence / "boot.log")
    apps = list((root / "Products").glob("*-iphonesimulator/Tendelm.app"))
    if len(apps) != 1:
        raise RuntimeError(f"Expected a single simulator Tendelm.app, found {apps}.")
    if dark:
        run("xcrun", "simctl", "ui", udid, "appearance", "dark", timeout=120)
        appearance = run("xcrun", "simctl", "ui", udid, "appearance", timeout=120)
        (evidence / "dark-mode-appearance.txt").write_text(appearance)
        if appearance.strip().lower() != "dark":
            raise RuntimeError(f"The simulator reported appearance {appearance.strip()!r}.")
    run("xcrun", "simctl", "install", udid, str(apps[0]), timeout=180, log=evidence / "install.log")
    # Warm the actual app rather than consuming a test case on the first launch.
    # Each XCTest subsequently launches its own fixtures and launch arguments.
    run("xcrun", "simctl", "launch", udid, "com.n3mostudio.tendelm",
        timeout=150, log=evidence / "first-launch.log")
    try:
        run("xcrun", "simctl", "terminate", udid, "com.n3mostudio.tendelm", timeout=90)
    except (subprocess.TimeoutExpired, subprocess.CalledProcessError):
        # A stuck simctl terminate is a runner startup failure, before any XCTest has run.
        print("Restarting the simulator after warmup termination failed.", flush=True)
        run("xcrun", "simctl", "shutdown", udid, timeout=180)
        run("xcrun", "simctl", "bootstatus", udid, "-b", timeout=600, log=evidence / "reboot.log")


def xctestrun(root):
    files = list((root / "Products").glob("*.xctestrun"))
    if len(files) != 1:
        raise RuntimeError(f"Expected one test configuration, found {files}.")
    return files[0]


def test_command(root, udid):
    return [
        "xcodebuild", "test-without-building", "-xctestrun", str(xctestrun(root)),
        "-destination", f"platform=iOS Simulator,id={udid}", "-parallel-testing-enabled", "NO",
    ]


def shard_for(test_class, method):
    if test_class == "TodaySplitLayoutTests":
        return "ipad"
    if "FilesImport" in test_class:
        return "native-files"
    if test_class == "PersonalEditionTests":
        return "personal-editor" if method in PERSONAL_EDITOR else "personal-recovery"
    for lane, classes in PHONE_CLASSES.items():
        if test_class in classes:
            return lane
    if "Picker" in test_class or test_class == "HabitPaletteCaptureTests":
        return "appearance-light"
    return "other"


def discover_ui_tests(source):
    # Xcode's synchronized TendelmUITests group includes the Swift files under this directory.
    # Plan from those declarations so preparing the matrix does not require a running simulator.
    suite_pattern = re.compile(r"^(?:(?:final|public|open|internal)[ \t]+)*(?:class|extension)[ \t]+(\w+)[^{\n]*\{", re.M)
    method_pattern = re.compile(r"^[ \t]*(?:(?:@MainActor|override|public|internal)[ \t]+)*func[ \t]+(test\w+)[ \t]*\(\s*\)", re.M)
    identifiers = set()
    for file in sorted(source.rglob("*.swift")):
        text = file.read_text(encoding="utf-8")
        suites = list(suite_pattern.finditer(text))
        methods = list(method_pattern.finditer(text))
        owned = set()
        for index, suite in enumerate(suites):
            end = suites[index + 1].start() if index + 1 < len(suites) else len(text)
            for method in method_pattern.finditer(text, suite.end(), end):
                identifier = f"{UI_TARGET}/{suite[1]}/{method[1]}"
                if identifier in identifiers:
                    raise RuntimeError(f"Duplicate UI test identifier in {file}: {identifier}")
                identifiers.add(identifier)
                owned.add(method.start())
        if owned != {method.start() for method in methods}:
            raise RuntimeError(f"A UI test declaration in {file} does not belong to an XCTest class.")
    if not identifiers:
        raise RuntimeError("The UI test target contains no XCTest methods.")
    return identifiers


def plan_from_identifiers(identifiers):
    expected = set()
    shards = {}
    excluded = {}
    for identifier in identifiers:
        _, test_class, method = identifier.split("/")
        if test_class in EXCLUDED:
            excluded.setdefault(test_class, set()).add(identifier)
            continue
        expected.add(identifier)
        shards.setdefault(shard_for(test_class, method), set()).add(identifier)

    scheduled = set().union(*shards.values())
    if expected != scheduled or len(scheduled) != sum(map(len, shards.values())):
        raise RuntimeError("Each enabled UI test must belong to exactly one primary shard.")
    if not PHONE_CLASSES.keys() <= shards.keys() or "ipad" not in shards:
        raise RuntimeError(f"An existing regression suite is missing: {sorted(shards)}")
    if EXCLUDED != excluded.keys():
        raise RuntimeError(f"Expected both manually driven suites in enumeration, got {sorted(excluded)}")

    settings = {test for test in expected if "/SettingsPresentationUITests/" in test}
    old_ipad_paste = f"{UI_TARGET}/PasteImportTests/testHistoryPastePreviewCancelAndRepeatImport"
    if not settings or old_ipad_paste not in expected:
        raise RuntimeError("Could not resolve existing dark-mode or iPad checks from XCTest.")
    shards["appearance-dark"] = settings
    shards["ipad"].update(settings | {old_ipad_paste} | shards.get("native-files", set()) | shards["review-report"] | shards["timers"])
    return {
        "shards": {name: sorted(tests) for name, tests in sorted(shards.items())},
        "excluded": {name: sorted(tests) for name, tests in sorted(excluded.items())},
    }


def prepare(root, evidence):
    identifiers = discover_ui_tests(Path(UI_TARGET))
    (evidence / "discovered-ui-tests.txt").write_text("\n".join(sorted(identifiers)) + "\n")
    plan = plan_from_identifiers(identifiers)
    (evidence / "test-plan.json").write_text(json.dumps(plan, indent=2) + "\n")
    run(
        "xcodebuild", "build-for-testing", "-project", "Tendelm.xcodeproj", "-scheme", "Tendelm",
        "-destination", "generic/platform=iOS Simulator", "-derivedDataPath", str(root),
        timeout=1200, log=evidence / "build.log",
    )
    root /= "Build"
    xctestrun(root)
    (root / "test-plan.json").write_text(json.dumps(plan, indent=2) + "\n")
    shots = plan["excluded"]["ScreenshotTests"]
    plan["shards"]["screenshots-dark"] = [method for method in shots if "Dark" in method]
    plan["shards"]["screenshots-light"] = [method for method in shots if "Dark" not in method]
    plan["shards"]["home-widgets"] = plan["excluded"]["HomeScreenWidgetTests"]
    (evidence / "test-plan.json").write_text(json.dumps(plan, indent=2) + "\n")
    (root / "test-plan.json").write_text(json.dumps(plan, indent=2) + "\n")
    phones = [{"name": name} for name in plan["shards"] if name != "ipad"]
    with Path(os.environ["GITHUB_OUTPUT"]).open("a") as output:
        output.write("phone_matrix=" + json.dumps({"include": phones}, separators=(",", ":")) + "\n")
    print("Planned UI tests by shard:")
    for name, tests in plan["shards"].items():
        print(f"  {name}: {len(tests)}")
    run(
        "tar", "-czf", str(evidence / "simulator-products.tar.gz"),
        "-C", str(root), "Products", "test-plan.json", timeout=300,
    )


def write_summary(evidence, result, lane, expected):
    summary = json.loads(run(
        "xcrun", "xcresulttool", "get", "test-results", "summary", "--path", str(result), "--format", "json",
        timeout=60,
    ))
    (evidence / "summary.json").write_text(json.dumps(summary, indent=2) + "\n")
    items = (f"**{lane}**  {summary['passedTests']} passed, {summary['failedTests']} failed, "
             f"{summary['skippedTests']} skipped, {summary['totalTestCount']} recorded")
    if lane == "unit":
        items += f" (minimum {MINIMUM_UNIT_TESTS})"
    elif expected is not None:
        items += f" of {expected} planned"
    print(items)
    for failure in summary.get("testFailures", []):
        print(failure)
    if "GITHUB_STEP_SUMMARY" in os.environ:
        with Path(os.environ["GITHUB_STEP_SUMMARY"]).open("a") as output:
            print(items, file=output)
    if summary["failedTests"] or not summary["totalTestCount"]:
        raise RuntimeError("The test run failed or recorded no tests.")
    if lane == "unit" and (summary["totalTestCount"] < MINIMUM_UNIT_TESTS or summary["skippedTests"]):
        raise RuntimeError(f"The unit result must record at least {MINIMUM_UNIT_TESTS} tests without skips.")
    if expected is not None and (summary["totalTestCount"] != expected or summary["skippedTests"]):
        raise RuntimeError("The UI result does not account for every planned journey.")


def test(root, evidence, lane):
    if lane == "unit":
        selected = ["TendelmTests"]
        expected = None
    else:
        plan = json.loads((root / "test-plan.json").read_text())
        selected = plan["shards"][lane]
        expected = len(selected)
    (evidence / "selected-tests.txt").write_text("\n".join(selected) + "\n")
    udid = simulator_destination("iPad" if lane == "ipad" else "iPhone", evidence)
    if lane != "unit":
        prepare_ui_simulator(root, evidence, udid, dark=lane in {"appearance-dark", "screenshots-dark"})
    # Files journeys also navigate the OS document browser and relaunch the app.
    time_allowance = 600 if lane in {"native-files", "ipad", "home-widgets", "screenshots-dark", "screenshots-light"} else 300
    result = evidence / "Tests.xcresult"
    failure = None
    try:
        run(
            *test_command(root, udid), "-resultBundlePath", str(result), "-test-timeouts-enabled", "YES",
            "-default-test-execution-time-allowance", str(time_allowance),
            "-maximum-test-execution-time-allowance", str(time_allowance + 120),
            "-collect-test-diagnostics", "never",
            *(f"-only-testing:{test}" for test in selected), timeout=3300, log=evidence / "tests.log",
        )
    except (subprocess.CalledProcessError, subprocess.TimeoutExpired) as error:
        failure = error
        print(f"Xcode exited before the result summary: {error}", file=sys.stderr, flush=True)
    if (result / "Info.plist").is_file():
        write_summary(evidence, result, lane, expected)
    elif failure is None:
        raise RuntimeError("Xcode did not finalize a test result bundle.")
    else:
        print("The incomplete XCTest result cannot provide recorded test counts.", file=sys.stderr)
    if failure is not None:
        raise failure


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("lane", help="prepare, unit, ipad, or a phone shard from the generated test plan")
    parser.add_argument("root", type=Path)
    parser.add_argument("evidence", type=Path)
    args = parser.parse_args()
    args.evidence.mkdir(parents=True, exist_ok=True)
    commit = run("git", "rev-parse", "HEAD", timeout=30).strip()
    (args.evidence / "commit.txt").write_text(commit + "\n")
    run("xcodebuild", "-version", timeout=60, log=args.evidence / "toolchain.log")
    if args.lane == "prepare":
        prepare(args.root, args.evidence)
    else:
        test(args.root, args.evidence, args.lane)


if __name__ == "__main__":
    try:
        main()
    except (RuntimeError, subprocess.CalledProcessError, subprocess.TimeoutExpired) as error:
        print(f"Simulator regression failed: {error}", file=sys.stderr)
        sys.exit(1)
