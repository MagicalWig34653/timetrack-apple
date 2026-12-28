#!/usr/bin/env python3
"""Which CI steps a change needs, so a draft pull request holds its Mac only for those.

    ci-areas.py --base <ref>   areas changed since the merge base with <ref>
    ci-areas.py --all          everything (main, ready pull requests)

Prints `core=`, `design=`, `ios=`, `mac=`, `watch=` in the format of $GITHUB_OUTPUT. A file that no rule
names selects everything, so a new file is never skipped by accident.
"""
import argparse
import re
import subprocess

ALL = ("core", "design", "ios", "mac", "watch")

# Files no CI step reads.
IGNORED = r"docs/|[^/]*\.md$|\.github/(?!workflows/)|scripts/(?!ci-areas|ui-tests|seed|latency-proxy)|LICENSE$|\.gitignore$"

# First match wins. "core" also covers the files the core tests read from the checkout (LiveActivityWatchConfigTests).
RULES = [
    # Only the XcodeGen drift check, which runs in every Mac job.
    (r"Timetrack\.xcodeproj/", ()),
    # The UI tests, their runner and the data they are seeded with.
    (r"Tests/iOSUI/|scripts/(ui-tests|seed|latency-proxy)", ("ios",)),
    (r"Packages/TimetrackCore/Tests/", ("core",)),
    (r"Packages/TimetrackDesign/Tests/", ("design",)),
    (r"Packages/TimetrackDesign/", ("design", "ios", "mac", "watch")),
    (r"Sources/(Mac|WidgetMac)/", ("mac",)),
    (r"Sources/(Focus|Fonts)/", ("ios",)),
    (r"Sources/Widget/", ("watch",)),
    (r"Sources/iOS/", ("core", "ios")),
    (r"Sources/WidgetIOS/", ("core", "ios")),
    (r"Sources/Watch/", ("core", "watch")),
    (r"Sources/WidgetShared/", ("core", "ios", "mac")),
    (r"Sources/Common/", ("ios", "mac", "watch")),
    (r"Sources/(Calendar|Location|Planning|Reminders|Reports|Settings|Statistics|Suggestions|Week)/", ("ios", "mac")),
]


def affected(paths):
    """The areas these files need; the drift check runs regardless."""
    areas = set()
    for path in paths:
        if not re.match(IGNORED, path):
            areas.update(next((names for pattern, names in RULES if re.match(pattern, path)), ALL))
    return areas


def main():
    parser = argparse.ArgumentParser()
    choice = parser.add_mutually_exclusive_group(required=True)
    choice.add_argument("--base")
    choice.add_argument("--all", action="store_true")
    args = parser.parse_args()
    areas = set(ALL)
    if args.base:
        diff = subprocess.run(["git", "diff", "--name-only", "--no-renames", f"{args.base}...HEAD"],
                              check=True, capture_output=True, text=True).stdout
        areas = affected(diff.splitlines())
    for name in ALL:
        print(f"{name}={str(name in areas).lower()}")


if __name__ == "__main__":
    main()
