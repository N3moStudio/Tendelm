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
EXCLUDED = {"ScreenshotTests", "HomeScreenWidgetTests"}
PHONE_CLASSES = {
    "appearance-light": {
        "AppIconPickerTests", "HabitThemePickerTests", "TodayCardSlotTests",
    },
    "settings": {
        "DayStartPickerTests", "PasteImportTests", "SettingsPresentationUITests",
    },
    "habit-history": {
        "ArchivedHabitsTests", "CompletionHistoryTests", "DayEditPopoverTests",
    },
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
        for line in logs[-100:]:
            print(line)


def boot_simulator(device, appearance, evidence):
    inventory = run("xcrun", "simctl", "list", "devices", "available", "-j", timeout=60)
    (evidence / "available-devices.json").write_text(inventory)
    runtimes = json.loads(inventory)["devices"]
    preferred = ("16e", "17e", "17 Pro", "SE") if device == "iPhone" else ("Air", "Pro")
    for runtime in sorted(runtimes, key=lambda name: tuple(map(int, re.findall(r"\d+", name))), reverse=True):
        if ".iOS-" not in runtime:
            continue
        devices = [candidate for candidate in runtimes[runtime] if candidate["name"].startswith(device)]
        if not devices:
            continue
        simulator = next(
            (candidate for name in preferred for candidate in devices if name in candidate["name"]),
            devices[0],
        )
        (evidence / "destination.json").write_text(
            json.dumps({"runtime": runtime, "appearance": appearance, **simulator}, indent=2) + "\n"
        )
        udid = simulator["udid"]
        run("xcrun", "simctl", "bootstatus", udid, "-b", timeout=240, log=evidence / "boot.log")
        run("xcrun", "simctl", "ui", udid, "appearance", appearance, timeout=60)
        return udid
    raise RuntimeError(f"No available {device} simulator.")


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


def plan_from_enumeration(text):
    expected = set()
    shards = {}
    excluded = {}
    identifiers = re.findall(rf"\b{UI_TARGET}/\w+/test\w+(?:\(\))?", text)
    if not identifiers:
        raise RuntimeError("Xcode did not enumerate any UI test methods.")
    for identifier in identifiers:
        identifier = identifier.removesuffix("()")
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
    shards["ipad"].update(settings | {old_ipad_paste} | shards.get("native-files", set()))
    return {
        "shards": {name: sorted(tests) for name, tests in sorted(shards.items())},
        "excluded": {name: sorted(tests) for name, tests in sorted(excluded.items())},
    }


def prepare(root, evidence):
    run(
        "xcodebuild", "build-for-testing", "-project", "Tendelm.xcodeproj", "-scheme", "Tendelm",
        "-destination", "generic/platform=iOS Simulator", "-derivedDataPath", str(root),
        timeout=1200, log=evidence / "build.log",
    )
    root /= "Build"
    udid = boot_simulator("iPhone", "light", evidence)
    enumerated = evidence / "enumerated-ui-tests.txt"
    run(
        *test_command(root, udid), "-enumerate-tests", "-test-enumeration-style", "flat",
        "-test-enumeration-format", "text", "-test-enumeration-output-path", str(enumerated),
        f"-only-testing:{UI_TARGET}", timeout=600, log=evidence / "enumeration.log",
    )
    plan = plan_from_enumeration(enumerated.read_text())
    (root / "test-plan.json").write_text(json.dumps(plan, indent=2) + "\n")
    (evidence / "test-plan.json").write_text(json.dumps(plan, indent=2) + "\n")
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
    items = (f"**{lane}** � {summary['passedTests']} passed, {summary['failedTests']} failed, "
             f"{summary['skippedTests']} skipped, {summary['totalTestCount']} recorded")
    if expected is not None:
        items += f" of {expected} planned"
    print(items)
    for failure in summary.get("testFailures", []):
        print(failure)
    if "GITHUB_STEP_SUMMARY" in os.environ:
        with Path(os.environ["GITHUB_STEP_SUMMARY"]).open("a") as output:
            print(items, file=output)
    if summary["failedTests"] or not summary["totalTestCount"]:
        raise RuntimeError("The test run failed or recorded no tests.")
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
    udid = boot_simulator(
        "iPad" if lane == "ipad" else "iPhone",
        "dark" if lane == "appearance-dark" else "light",
        evidence,
    )
    if any("/NativeFilesImportUITests/" in test for test in selected):
        run("xcrun", "simctl", "launch", udid, "com.apple.DocumentsApp",
            timeout=90, log=evidence / "files-launch.log")
        run("xcrun", "simctl", "terminate", udid, "com.apple.DocumentsApp",
            timeout=60, log=evidence / "files-terminate.log")
    result = evidence / "Tests.xcresult"
    failure = None
    try:
        run(
            *test_command(root, udid), "-resultBundlePath", str(result), "-test-timeouts-enabled", "YES",
            "-default-test-execution-time-allowance", "180", "-maximum-test-execution-time-allowance", "300",
            *(f"-only-testing:{test}" for test in selected), timeout=3300, log=evidence / "tests.log",
        )
    except (subprocess.CalledProcessError, subprocess.TimeoutExpired) as error:
        failure = error
    if result.is_dir():
        write_summary(evidence, result, lane, expected)
    elif failure is None:
        raise RuntimeError("Xcode did not produce a test result bundle.")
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
