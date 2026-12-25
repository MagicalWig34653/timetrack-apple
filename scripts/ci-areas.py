#!/usr/bin/env python3
"""Which CI steps a change needs, so drafts and branch pushes only take a Mac for those.

    ci-areas.py --base <ref>   areas changed since the merge base with <ref>
    ci-areas.py --all          everything (main, ready pull requests)
    ci-areas.py --none         nothing (a push whose pull request already runs)

Prints `mac_job=`, `core=`, `design=`, `ios=`, `mac=`, `watch=` in the format of $GITHUB_OUTPUT. A file that no rule
names selects everything, so a new file is never skipped by accident.
"""
import argparse
import re
import subprocess

ALL = ("core", "design", "ios", "mac", "watch")

# Files no CI step reads.
IGNORED = r"docs/|[^/]*\.md$|\.github/(?!workflows/)|scripts/(?!ci-areas)|LICENSE$|\.gitignore$"

# First match wins. "core" also covers the files the core tests read from the checkout (LiveActivityWatchConfigTests).
RULES = [
    # Only the XcodeGen drift check, which runs in every Mac job.
    (r"Tests/iOSUI/|Timetrack\.xcodeproj/", ()),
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
    """(whether a Mac job is needed, the areas it has to run)"""
    job, areas = False, set()
    for path in paths:
        if re.match(IGNORED, path):
            continue
        job = True
        areas.update(next((names for pattern, names in RULES if re.match(pattern, path)), ALL))
    return job, areas


def main():
    parser = argparse.ArgumentParser()
    choice = parser.add_mutually_exclusive_group(required=True)
    choice.add_argument("--base")
    choice.add_argument("--all", action="store_true")
    choice.add_argument("--none", action="store_true")
    args = parser.parse_args()
    if args.base:
        diff = subprocess.run(["git", "diff", "--name-only", "--no-renames", f"{args.base}...HEAD"],
                              check=True, capture_output=True, text=True).stdout
        job, areas = affected(diff.splitlines())
    else:
        job, areas = args.all, set(ALL) if args.all else set()
    print(f"mac_job={str(job).lower()}")
    for name in ALL:
        print(f"{name}={str(name in areas).lower()}")


if __name__ == "__main__":
    main()
