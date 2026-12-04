#!/usr/bin/env python3
"""Build and run the Tendelm external CSV benchmark on macOS."""

import argparse
import os
from pathlib import Path
import platform
import shlex
import subprocess
import tempfile


HERE = Path(__file__).resolve().parent
CORE = Path("Packages/TendelmCore/Sources/TendelmCore")
PRODUCTION_FILES = [
    "Backup/CSV/CSVReader.swift",
    "Backup/CSV/CSVWriter.swift",
    "Backup/CompletionBackup.swift",
    "Backup/ExternalHabitImporter.swift",
    "Backup/HabitBackup.swift",
    "Models/Completion.swift",
    "Models/Frequency.swift",
    "Models/Habit.swift",
    "Models/HabitIcon.swift",
    "Models/HabitType.swift",
    "Models/Persistence/TendelmSchemaV5.swift",
    "Models/TimeSinceTracker.swift",
    "Models/Weekday.swift",
]


def replace(source, old, new, expected=1):
    if source.count(old) != expected:
        raise ValueError(f"Benchmark seam drifted at {old!r}")
    return source.replace(old, new)


def prepare(core, build):
    """Inject a row parser in copies of the two production entry points."""
    files = [core / relative for relative in PRODUCTION_FILES]
    for name in ("ExternalHabitCSV.swift", "ExternalHabitText.swift"):
        source = (core / "Backup" / name).read_text(encoding="utf-8")
        argument = "dateOrder: ImportDateOrder = .automatic"
        source = replace(
            source, argument,
            argument + ",\n                             parseRows: (String) throws -> [[String]] = CSVReader.parse",
        )
        if name == "ExternalHabitCSV.swift":
            source = replace(source, "try CSVReader.parse(text)", "try parseRows(text)")
        else:
            source = replace(source, "dateOrder: dateOrder)", "dateOrder: dateOrder, parseRows: parseRows)", expected=2)
        output = build / name
        output.write_text(source, encoding="utf-8")
        files.append(output)

    # Keep the app's persisted raw color values. Exclude UIKit drawing
    # methods which aren't called by either CSV reader or preview.
    color = (core / "Models" / "HabitColor.swift").read_text(encoding="utf-8")
    marker = "    // MARK: - Authoring"
    if color.count(marker) != 1:
        raise ValueError("HabitColor appearance boundary changed")
    color = color.split(marker, 1)[0].removeprefix("import SwiftUI\nimport UIKit\n") + "}\n"
    output = build / "HabitColor.swift"
    output.write_text(color, encoding="utf-8")
    files.append(output)
    return files


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repo", type=Path, default=HERE.parents[1])
    parser.add_argument("--iterations", type=int, default=9)
    parser.add_argument("--fixture", choices=("streaks-typical", "habitify-multiyear",
                        "simple-spreadsheet", "streaks-50k", "habitify-long-notes"))
    args = parser.parse_args()
    if platform.system() != "Darwin":
        parser.error("macOS is required for the production CryptoKit and SwiftData paths")
    if not 1 <= args.iterations <= 100:
        parser.error("iterations must be between 1 and 100")
    repo = args.repo.resolve()
    rustc = os.environ.get("RUSTC", "rustc")

    for cmd in (["git", "-C", str(repo), "rev-parse", "HEAD"], ["sw_vers"],
                ["uname", "-m"], ["sysctl", "-n", "hw.model"],
                ["xcrun", "swiftc", "--version"], [rustc, "--version"]):
        subprocess.run(cmd, check=True)

    with tempfile.TemporaryDirectory(prefix="tendelm-csv-benchmark-") as temporary:
        build = Path(temporary)
        files = prepare(repo / CORE, build)
        archive = build / "librust_csv.a"
        binary = build / "benchmark"
        rust_build = subprocess.run(
            [rustc, "--edition=2021", "--crate-type=staticlib", "-C", "opt-level=3",
             "-C", "panic=abort", "--print", "native-static-libs", str(HERE / "rust_csv.rs"),
             "-o", str(archive)],
            check=True, stderr=subprocess.PIPE, text=True,
        )
        native_link_args = []
        for line in rust_build.stderr.splitlines():
            if line.startswith("note: native-static-libs: "):
                native_link_args = shlex.split(line.removeprefix("note: native-static-libs: "))
            else:
                print(line, flush=True)
        arch = platform.machine()
        subprocess.run(
            ["xcrun", "swiftc", "-swift-version", "6", "-O", "-whole-module-optimization",
             "-parse-as-library", "-target", f"{arch}-apple-macos15.0",
             "-module-name", "TendelmCSVBenchmark", "-import-objc-header", str(HERE / "benchmark_csv.h"),
             *map(str, files), str(HERE / "Benchmark.swift"), str(archive), *native_link_args,
             "-o", str(binary)],
            check=True,
        )
        command = [str(binary), str(args.iterations)]
        if args.fixture:
            command.append(args.fixture)
        subprocess.run(command, check=True)


if __name__ == "__main__":
    main()
