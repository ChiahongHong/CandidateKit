#!/usr/bin/env python3
"""Shows what a change makes slower in CandidateKit, and what it makes faster.

    compare.py                  the last commit against the working tree
    compare.py OLD              a commit against the working tree
    compare.py OLD NEW          two commits

Every version runs the same benchmark from this folder. The old version runs twice in every round,
which shows how much the numbers change by chance. Scenarios that look slower are measured again,
and only the ones that are slower again count. The exit status is 1 if there are any.

Candidate windows flash in the corner of the screen the whole time. The Mac can be used, but heavy
work changes the numbers.
"""

import argparse
import json
import shutil
import subprocess
import sys
import time
from collections import defaultdict
from pathlib import Path
from statistics import median

__copyright__ = "Copyright 2026 and onwards Chiahong Hong"
__license__ = "MIT"

HERE = Path(__file__).resolve().parent
PACKAGE = HERE.parent

PARTS = ["paused", "continuous", "animation", "server"] + [
    f"memory/{panel}"
    for panel in (
        "expandable/9", "expandable/200", "expandable/469",
        "paged/469", "paged/1000", "horizontal/200",
    )
]

# A difference must be at least this large in all of these ways:
CHANGE = 0.03  # of the old median
AGREEMENT = 0.9  # of all pairs of an old and a new run point the same way
SMALLEST = {"memory shown": 0.2, "memory used": 0.2}  # MB
SMALLEST_OTHER = 5  # microseconds, thousands of instructions or cycles, or ms/s


def export(ref, name):
    """Puts a version of the package, with the benchmark of the working tree, in the build folder."""
    folder = HERE / ".build" / "versions" / name / "CandidateKit"
    folder.mkdir(parents=True, exist_ok=True)
    for item in ("Package.swift", "Sources", "Tests", "Benchmarks"):
        path = folder / item
        if item == "Benchmarks":
            # Keeps the build products, which makes the next build faster.
            shutil.rmtree(path / "Sources", ignore_errors=True)
        elif path.is_dir():
            shutil.rmtree(path)
        elif path.exists():
            path.unlink()
    if ref is None:
        shutil.copy(PACKAGE / "Package.swift", folder)
        for item in ("Sources", "Tests"):
            shutil.copytree(PACKAGE / item, folder / item)
    else:
        archive = subprocess.run(
            ["git", "archive", ref, "Package.swift", "Sources", "Tests"],
            cwd=PACKAGE, check=True, stdout=subprocess.PIPE).stdout
        subprocess.run(["tar", "-x", "-C", str(folder)], input=archive, check=True)
    (folder / "Benchmarks").mkdir(exist_ok=True)
    shutil.copy(HERE / "Package.swift", folder / "Benchmarks")
    shutil.copytree(HERE / "Sources", folder / "Benchmarks" / "Sources")
    return folder / "Benchmarks"


def read(command):
    return subprocess.run(command, check=True, stdout=subprocess.PIPE, text=True).stdout


def build(folder):
    command = ["swift", "build", "-c", "release", "--package-path", str(folder)]
    result = subprocess.run(command, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    if result.returncode != 0:
        sys.exit(f"{result.stdout}\nThe benchmark does not build with {folder.parent}.")
    program = Path(read(command + ["--show-bin-path"]).strip()) / "CandidateKitBenchmark"
    # AppKit draws differently for programs that were linked with an older SDK. Swift packages name
    # their oldest system as the SDK, but Xcode builds the input method with its own.
    sdk = read(["xcrun", "--show-sdk-version"]).strip()
    stamped = program.with_name("CandidateKitBenchmark-stamped")
    subprocess.run(
        ["vtool", "-set-build-version", "macos", "13.0", sdk, "-replace",
         "-output", str(stamped), str(program)],
        check=True, stderr=subprocess.DEVNULL)
    subprocess.run(
        ["codesign", "-f", "-s", "-", str(stamped)], check=True, stderr=subprocess.DEVNULL)
    return stamped


def measure(programs, parts, rounds):
    """Returns the values of every run by scenario and metric, then by version."""
    values = defaultdict(lambda: defaultdict(list))
    turns = ["old", "new", "old"]
    started = time.monotonic()
    for index in range(rounds):
        for part, scenarios in parts.items():
            # Another version goes first in every round, so warming up favors none of them.
            for turn in range(len(turns)):
                version = turns[(index + turn) % len(turns)]
                for line in read([str(programs[version]), part, *scenarios]).splitlines():
                    result = json.loads(line)
                    for metric, value in result["metrics"].items():
                        values[result["scenario"], metric][version].append(value)
        minutes = (time.monotonic() - started) / 60
        print(f"  round {index + 1} of {rounds}, {minutes:.1f} minutes", flush=True)
    return values


def compare(metric, old, new):
    """Returns 1 for a larger new value, which is always worse, -1 for a smaller one, or 0."""
    difference = median(new) - median(old)
    if abs(difference) < max(CHANGE * median(old), SMALLEST.get(metric, SMALLEST_OTHER)):
        return 0
    direction = 1 if difference > 0 else -1
    agreeing = sum((b - a) * direction > 0 for a in old for b in new)
    return direction if agreeing >= AGREEMENT * len(old) * len(new) else 0


def changes(values, direction):
    found = [
        (scenario, metric, median(runs["old"]), median(runs["new"]))
        for (scenario, metric), runs in values.items()
        if compare(metric, runs["old"], runs["new"]) == direction
    ]
    return sorted(found, key=lambda change: change[3] / max(change[2], 0.001), reverse=direction > 0)


def show(title, found, limit=None):
    """Prints a line for every scenario, with its largest change first."""
    scenarios = defaultdict(list)
    for scenario, metric, old, new in found:
        scenarios[scenario].append((metric, old, new))
    print(f"\n{title}: {f'{len(found)} numbers in {len(scenarios)} scenarios' if found else 'none'}")
    for scenario, numbers in list(scenarios.items())[:limit]:
        texts = [f"{metric} {old:,.1f} -> {new:,.1f} ({new / max(old, 0.001) - 1:+.0%})"
                 for metric, old, new in numbers[:2]]
        texts += [metric for metric, _, _ in numbers[2:]]
        print(f"  {scenario:48} {', '.join(texts)}")
    if limit and len(scenarios) > limit:
        print(f"  and {len(scenarios) - limit} more scenarios")


def main():
    parser = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument(
        "old", nargs="?", default="HEAD", help="commit to compare with (default: HEAD)")
    parser.add_argument("new", nargs="?", help="commit to check (default: the working tree)")
    parser.add_argument(
        "--rounds", type=int, default=4, help="rounds of the first pass (default: 4)")
    options = parser.parse_args()

    print(f"Building {options.old} and {options.new or 'the working tree'}")
    programs = {"old": build(export(options.old, "old")), "new": build(export(options.new, "new"))}

    print("Measuring every scenario")
    first = measure(programs, {part: [] for part in PARTS}, options.rounds)
    suspects = changes(first, 1)
    confirmed = []
    if suspects:
        parts = defaultdict(list)
        for scenario in sorted({change[0] for change in suspects}):
            # Every memory scenario is a part of its own.
            part = scenario if scenario in PARTS else scenario.split("/")[0]
            parts[part].append(scenario)
        print(f"Measuring {sum(map(len, parts.values()))} scenarios again that look slower")
        second = measure(programs, parts, options.rounds + 2)
        numbers = {change[:2] for change in suspects}
        confirmed = [change for change in changes(second, 1) if change[:2] in numbers]

    print(f"\nCompared {len(first)} numbers in {len({key[0] for key in first})} scenarios.")
    print("Times are in microseconds, instructions and cycles in thousands, memory in MB, and server")
    print("load in milliseconds of CPU time per second.")
    show("Better", changes(first, -1), limit=20)
    again = {change[:2] for change in confirmed}
    unconfirmed = [change for change in suspects if change[:2] not in again]
    show("Worse at first, but not again", unconfirmed, limit=20)
    show("WORSE", confirmed)
    sys.exit(1 if confirmed else 0)


if __name__ == "__main__":
    main()
