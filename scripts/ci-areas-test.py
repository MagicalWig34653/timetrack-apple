#!/usr/bin/env python3
"""Self-check for ci-areas.py: run it without arguments."""
import importlib.util
import pathlib

spec = importlib.util.spec_from_file_location("ci_areas", pathlib.Path(__file__).with_name("ci-areas.py"))
ci = importlib.util.module_from_spec(spec)
spec.loader.exec_module(ci)

ALL = {"core", "design", "ios", "mac", "watch"}


def check(paths, areas, job=True):
    got_job, got_areas = ci.affected(paths)
    assert (got_job, got_areas) == (job, set(areas)), f"{paths}: {got_job} {sorted(got_areas)}"


# Nothing Xcode sees: no Mac job at all.
check(["docs/STATUS.md", "README.md", ".github/CODEOWNERS", "scripts/seed-throwaway.py", "LICENSE"], [], job=False)
check([], [], job=False)
# Only the drift check can fail for these.
check(["Tests/iOSUI/SmokeTests.swift"], [])
check(["Timetrack.xcodeproj/project.pbxproj"], [])
# One platform.
check(["Sources/Mac/RootView.swift"], ["mac"])
check(["Sources/WidgetMac/Widgets.swift"], ["mac"])
check(["Sources/Focus/Filter.swift"], ["ios"])
check(["Sources/Widget/ComplicationView.swift"], ["watch"])
# The core tests read these files from the checkout.
check(["Sources/iOS/Info.plist"], ["core", "ios"])
check(["Sources/Watch/Info.plist"], ["core", "watch"])
check(["Sources/WidgetIOS/TimetrackWidgetIOS.swift"], ["core", "ios"])
check(["Sources/WidgetShared/LiveActivityViews.swift"], ["core", "ios", "mac"])
# Shared folders.
check(["Sources/Week/WeekHub.swift"], ["ios", "mac"])
check(["Sources/Location/LocationService.swift"], ["ios", "mac"])
check(["Sources/Common/UX3.xcstrings"], ["ios", "mac", "watch"])
# Packages.
check(["Packages/TimetrackCore/Sources/TimetrackCore/Sync/TimerActionQueue.swift"], ALL)
check(["Packages/TimetrackCore/Tests/TimetrackCoreTests/APIClientTests.swift"], ["core"])
check(["Packages/TimetrackDesign/Sources/TimetrackDesign/Ring.swift"], ["design", "ios", "mac", "watch"])
check(["Packages/TimetrackDesign/Tests/TimetrackDesignTests/DesignTests.swift"], ["design"])
# Unknown or global files select everything.
for path in ["project.yml", "Icons/TimetrackTeal.icon/icon.json", ".github/workflows/ci.yml", "scripts/ci-areas.py",
             "Sources/NewFolder/A.swift", "something-new"]:
    check([path], ALL)
# Areas add up.
check(["docs/STATUS.md", "Sources/Mac/A.swift", "Sources/Focus/B.swift"], ["ios", "mac"])
print("ok")
