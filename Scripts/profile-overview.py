#!/usr/bin/env python3
"""Compare native iPhone Simulator Overview performance on two Tendelm revisions."""
import argparse
from contextlib import ExitStack
import json
from pathlib import Path
import platform
import re
import shutil
import statistics
import subprocess
import tempfile


FIXTURES = Path(__file__).resolve().parent / "OverviewPerformance"
HOST_TEST = "TendelmTests/OverviewDataPerformanceTests/testProfileOverviewData"
UI_TEST = "TendelmUITests/OverviewNativePerformanceTests/testProfileOverview"
ATTACHMENTS = {
    "data": "overview-data-performance.json",
    "native": "overview-native-performance.json",
}
MARKERS = {
    "data": "TENDELM_OVERVIEW_DATA ",
    "native": "TENDELM_OVERVIEW_NATIVE ",
}


def run(*args, cwd=None):
    return subprocess.check_output(args, cwd=cwd, text=True).strip()


def install_fixture(checkout, only):
    support = checkout / "Tendelm/Support/UITestSupport.swift"
    needle = "        if ProcessInfo.processInfo.arguments.contains(Argument.seedForScreenshots) {"
    source = support.read_text(encoding="utf-8")
    if source.count(needle) != 1:
        raise RuntimeError(f"Could not find the simulator seed branch in {support}")
    source = source.replace(needle, """        if ProcessInfo.processInfo.arguments.contains("-uiTestSeedOverviewPerformance") {
            do { try OverviewPerformanceFixture.seed(in: context) }
            catch { fatalError("Overview profile seed failed: \\(error)") }
        } else if ProcessInfo.processInfo.arguments.contains(Argument.seedForScreenshots) {""")
    support.write_text(source, encoding="utf-8")
    shutil.copyfile(FIXTURES / "OverviewPerformanceFixture.swift",
                    checkout / "Tendelm/Support/OverviewPerformanceFixture.swift")
    if only != "ui":
        shutil.copyfile(FIXTURES / "OverviewDataPerformanceTests.swift",
                        checkout / "TendelmTests/OverviewDataPerformanceTests.swift")
    if only != "data":
        shutil.copyfile(FIXTURES / "OverviewNativePerformanceTests.swift",
                        checkout / "TendelmUITests/OverviewNativePerformanceTests.swift")


def load_measurements(output, label, result, expect):
    log = (output / f"{label}.log").read_text(encoding="utf-8", errors="replace")
    measurements = {}
    for kind in expect:
        found = re.findall(re.escape(MARKERS[kind]) + r"(\{[^\n]*\})", log)
        if found:
            measurements[kind] = json.loads(found[-1])
    if measurements.keys() == set(expect):
        return measurements

    target = output / f"{label}-attachments"
    target.mkdir()
    run("xcrun", "xcresulttool", "export", "attachments", "--path", str(result),
        "--output-path", str(target))
    for test in json.loads((target / "manifest.json").read_text(encoding="utf-8")):
        for item in test.get("attachments", []):
            suggested = item["suggestedHumanReadableName"]
            for kind in set(expect) - measurements.keys():
                if suggested.startswith(ATTACHMENTS[kind].removesuffix(".json")):
                    path = target / item["exportedFileName"]
                    measurements[kind] = json.loads(path.read_text(encoding="utf-8"))
    if measurements.keys() != set(expect):
        raise RuntimeError(f"Missing {label} metrics in {result}")
    return measurements


def measure(checkout, output, device, label, only):
    install_fixture(checkout, only)
    settings = ("DEBUG TENDELM_PROFILE_CANDIDATE" if label == "candidate" else "DEBUG")
    result = output / f"{label}.xcresult"
    command = [
        "xcodebuild", "test", "-project", "Tendelm.xcodeproj", "-scheme", "Tendelm",
        "-configuration", "Release", "-destination", f"platform=iOS Simulator,id={device}",
        "-parallel-testing-enabled", "NO", "-derivedDataPath", str(checkout / ".profile-products"),
        "-resultBundlePath", str(result), "ENABLE_TESTABILITY=YES",
        f"SWIFT_ACTIVE_COMPILATION_CONDITIONS=$(inherited) {settings}",
    ]
    tests = []
    expect = []
    if only != "ui":
        tests.append(HOST_TEST)
        expect.append("data")
    if only != "data":
        tests.append(UI_TEST)
        expect.append("native")
    command.extend(f"-only-testing:{test}" for test in tests)
    log = output / f"{label}.log"
    print(f"Running {label} on {device} ({only})", flush=True)
    try:
        with log.open("w", encoding="utf-8") as stream:
            subprocess.run(command, cwd=checkout, stdout=stream, stderr=subprocess.STDOUT, check=True)
    except subprocess.CalledProcessError:
        print("\n".join(log.read_text(encoding="utf-8", errors="replace").splitlines()[-100:]))
        raise
    return load_measurements(output, label, result, expect)


def worktree(stack, repo, checkout, revision):
    run("git", "-C", str(repo), "worktree", "add", "--detach", str(checkout), revision)
    stack.callback(
        run, "git", "-C", str(repo), "worktree", "remove", "--force", str(checkout)
    )


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--device", required=True, help="UDID of a booted iPhone Simulator")
    parser.add_argument("--output", required=True, type=Path, help="new directory for logs and result bundles")
    parser.add_argument("--baseline-ref", default="v1.0.14")
    parser.add_argument("--candidate-ref", default="HEAD")
    parser.add_argument("--only", choices=["data", "ui", "both"], default="both")
    args = parser.parse_args()
    if platform.system() != "Darwin":
        parser.error("The Overview profile needs macOS, Xcode, and an iPhone Simulator.")
    repo = Path(run("git", "rev-parse", "--show-toplevel", cwd=FIXTURES))
    versions = {
        "baseline": run("git", "rev-parse", args.baseline_ref, cwd=repo),
        "candidate": run("git", "rev-parse", args.candidate_ref, cwd=repo),
    }
    output = args.output.resolve()
    output.mkdir(parents=True)
    with tempfile.TemporaryDirectory(prefix="tendelm-overview-profile-") as directory, ExitStack() as stack:
        measurements = {}
        for label, revision in versions.items():
            checkout = Path(directory) / label
            worktree(stack, repo, checkout, revision)
            measurements[label] = measure(checkout, output, args.device, label, args.only)
    report = {
        "xcode": run("xcodebuild", "-version"),
        "simulator": args.device,
        "revision": versions,
        "sample_ms": measurements,
    }
    (output / "comparison.json").write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    for kind, samples in measurements["baseline"].items():
        for metric, before_samples in samples.items():
            after_samples = measurements["candidate"][kind][metric]
            before = statistics.median(before_samples)
            after = statistics.median(after_samples)
            print(f"{metric:35s} {before:9.2f} ms -> {after:9.2f} ms ({(after / before - 1):+.1%})")


if __name__ == "__main__":
    main()
