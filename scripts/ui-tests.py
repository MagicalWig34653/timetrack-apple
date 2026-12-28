#!/usr/bin/env python3
"""Runs the iOS UI tests (Tests/iOSUI), each group against its own freshly seeded throwaway backend.

usage: ui-tests.py <backend-binary> <derived-data> <outdir> [--only NAME ...]
       ui-tests.py --check      (only verify that PLAN covers every test)

The app and the tests must already be built (`xcodebuild build-for-testing`, same derived data path). Loopback only, all
data synthetic. Exit 1 if a test fails, is skipped without being listed in SKIPS, or does not report a result.
"""
import argparse
import json
import os
import pathlib
import re
import shutil
import sqlite3
import subprocess
import sys
import time

ROOT = pathlib.Path(__file__).resolve().parent.parent
TESTS = ROOT / "Tests" / "iOSUI"
APP_ID = "de.linolaske.timetrack"
BUNDLE = "TimetrackIOSUITests"
# Device names as xcrun lists them; the newest installed iOS 27 runtime wins.
DEVICES = {"iphone": "iPhone 18 Pro", "ipad": "iPad Pro 11-inch (M5)"}
# Skips the test decides by itself for reasons outside the app. Anything else that skips is a failure.
SKIPS = {"FocusFilterTests/testFilterListedInSystemSettings"}  # the simulator may have no Focus settings


# The CI simulator stalled: it could not start the app or the test runner, or did not answer a UI query. The group
# runs once more; a real hang or launch bug fails again.
CI_HICCUP = re.compile(r"does not have a process ID|Failed to install or launch the test runner"
                       r"|Timed out while launching application via Xcode|Timed out while evaluating UI query")


def run(label, tests, seed=None, device="iphone", env=None):
    """One xcodebuild invocation. `tests` are "Class" or "Class/method"."""
    return {"label": label, "tests": tests.split(), "seed": seed, "device": device, "env": env or {}}


PLAN = [
    # No backend.
    run("background", "BackgroundLaunchTests"),
    run("calendar", "CalendarIntegrationTests"),
    # Timer tests: no entries today, so a timer can start at any time of day.
    run("smoke", "SmokeTests", "throwaway --no-today"),
    run("nowbar", "NowBarTests", "throwaway --no-today"),
    run("nowbar-large", "NowBarLargeTypeTests NowBarExtremeTypeTests", "throwaway --no-today"),
    run("h3", "H3ShotTests", "throwaway --no-today"),
    run("continue", "ContinueLastTests/testContinueFromHeuteAndFromTheSheet", "throwaway --no-today"),
    run("continue-ipad", "ContinueLastTests/testContinueOnIPad", "throwaway --no-today", "ipad"),
    run("timer-navigation", "RunningTimerSurvivesNavigationTests", "throwaway --no-today"),
    run("today-buttons", "TodayButtonsTests", "throwaway --no-today"),
    run("offline", "OfflineStartStopTests", "offline"),
    # Standard seed.
    run("accent", "AccountAccentTests", "accent"),
    run("appearance", "AppearanceShotTests AppIconSwitchTests", "throwaway"),
    run("adaptive", "AdaptiveShotTests", "throwaway", "ipad"),
    run("screenshots", "ScreenshotTests SettingsShotTests", "throwaway"),
    run("parity", "ParityFlowTests", "throwaway"),
    run("planning-area", "PlanningAreaTests", "throwaway"),
    run("planning-flow", "PlanningFlowTests", "throwaway"),
    run("profile", "ProfileAdjustmentsTests", "throwaway"),
    run("push-feeds", "PushFeedsTests", "throwaway"),
    run("time-calendar", "TimeCalendarTests", "throwaway"),
    run("time-polish", "TimePolishShotTests", "throwaway"),
    run("time-swipe", "TimeSwipeDeleteTests", "throwaway"),
    run("u2", "U2ShotTests", "throwaway"),
    run("week-swipe", "WeekSwipeTests", "throwaway"),
    run("week-vacation", "WeekVacationTests", "throwaway"),
    run("reauth", "ReauthNoticeTests", "reauth"),
    # Own seeds.
    run("vacation-v3", "VacationV3Tests", "vacation"),
    run("attachments", "AttachmentsRequestTests/testAddAndDeleteAnAttachment "
                       "AttachmentsRequestTests/testServerLimitShowsAFailedEntry "
                       "AttachmentsRequestTests/testFillTheVacationRequestAndSaveItAsAttachment", "attachments"),
    run("attachments-no-template", "AttachmentsRequestTests/testNoTemplateIsExplained", "vacation",
        env={"TT_AB1_NO_TEMPLATE": "1"}),
    run("automation", "AutomationFlowTests", "cx1"),
    run("automation-visit", "AutomationVisitOrderTests", "cx1 direct --no-today"),
    run("void-segment", "VoidSegmentTests", "cx1"),
    run("void-title", "VoidSheetTitleTests", "review"),
    run("review", "ReviewTests", "q1"),
    run("suggestions-1", "SuggestionsTrashTests/testSuggestionsAdjustAndAccept", "sg1"),
    run("suggestions-2", "SuggestionsTrashTests/testCancelledBinRestoreConflictAndPurge", "sg1"),
    run("suggestions-3", "SuggestionsTrashTests/testCancelledBulkSelectionRestoreAndPurge", "sg1"),
    run("plan-blocks", "PlanBlocksTests", "p13"),
    run("reports", "ReportsTests", "bh1"),
    run("work-model", "WorkModelStatsTests/testNewVersionAndEnd", "wm2"),
    run("account-stats", "WorkModelStatsTests/testTimeAccountCorrection WorkModelStatsTests/testStatisticsCharts", "wm2"),
    # Notification prompts last: on a freshly booted CI simulator the notification service is not answering for minutes.
    run("reminders", "VacationReminderTests"),
    run("focus", "FocusFilterTests"),
    run("overwork", "OverworkNotificationTests"),
]


def all_tests():
    found = {}
    for file in sorted(TESTS.glob("*.swift")):
        names = re.findall(r"^\s*func (test\w+)\(", file.read_text(), re.M)
        if names:
            found[file.stem] = names
    return found


def expand(tests, found):
    """"Class" means every method of the class."""
    out = []
    for test in tests:
        cls, _, method = test.partition("/")
        out += [f"{cls}/{name}" for name in ([method] if method else found[cls])]
    return out


def check_plan():
    found = all_tests()
    planned = [test for entry in PLAN for test in expand(entry["tests"], found)]
    every = {f"{cls}/{name}" for cls, names in found.items() for name in names}
    missing, unknown = every - set(planned), set(planned) - every
    assert not missing, f"tests in no run of PLAN: {sorted(missing)}"
    assert not unknown, f"PLAN names tests that do not exist: {sorted(unknown)}"
    assert len(planned) == len(set(planned)), "a test is planned twice"
    return found


class Server:
    """A seeded throwaway backend; `env` is what the test runner needs to reach it."""

    def __init__(self, binary, work, seed, port):
        self.pids, self.extra = [], []
        self.env = {}
        if seed is None:
            return
        name, *flags = seed.split()
        script = {"throwaway": "seed-throwaway.py", "offline": "seed-throwaway.py", "accent": "seed-throwaway.py",
                  "reauth": "seed-throwaway.py", "vacation": "seed-throwaway.py", "attachments": "seed-throwaway.py"
                  }.get(name, f"seed-{name}.py")
        if name in ("vacation", "attachments"):
            flags = ["--fixed-vacation"]
        if name == "offline":
            flags, port = ["--no-today"], port + 1300  # latency-proxy.py wants ports >= 19800
        output = self.seed(script, str(binary), str(work), str(port), *flags)
        self.env = dict(re.findall(r"(TT_[A-Z_]+)=(\S+)", output))
        self.pids.append(int((work / "pid").read_text()))
        server, cookie = self.env["TT_DEV_SERVER"], self.env["TT_DEV_COOKIE"]
        if name in ("vacation", "attachments"):
            self.seed("seed-vacation-v3.py", server, cookie, *flags)
        if name == "attachments":
            files = work / "files"
            self.seed("seed-ab1.py", server, cookie, str(files))
            self.env.update(TT_AB1_PDF=str(files / "krankschein.pdf"), TT_AB1_BIG=str(files / "gross.txt"))
        if name == "reauth":  # the server asks for a fresh sign-in once the session is older than ten minutes
            with sqlite3.connect(work / "tt.sqlite") as db:
                db.execute("update sessions set created_at = created_at - 3600")
            self.env["TT_DEV_REAUTH_BACKEND"] = "1"
        if name == "offline":
            outage = work / "outage"
            proxy = subprocess.Popen([sys.executable, str(ROOT / "scripts" / "latency-proxy.py"), str(port + 1),
                                      str(port), "150", str(outage)])
            self.extra.append(proxy)
            time.sleep(1)
            self.env.update(TT_DEV_SERVER=f"http://127.0.0.1:{port + 1}", TT_OUTAGE_FILE=str(outage))

    def seed(self, script, *args):
        result = subprocess.run([sys.executable, str(ROOT / "scripts" / script), *args], capture_output=True, text=True,
                                timeout=180)
        if result.returncode:
            raise RuntimeError(f"{script} failed:\n{result.stdout}\n{result.stderr}")
        if "bootstrap-admin attempt" in result.stderr:  # survived by a retry: still show it
            print(result.stderr[-4000:], flush=True)
        return result.stdout

    def stop(self):
        for process in self.extra:
            process.kill()
        for pid in self.pids:  # only the servers this run started
            try:
                os.kill(pid, 15)
            except ProcessLookupError:
                pass


def simctl(*args, check=True):
    return subprocess.run(["xcrun", "simctl", *args], capture_output=True, text=True, check=check).stdout


def pick_device(name):
    runtimes = json.loads(simctl("list", "devices", "available", "-j"))["devices"]
    matches = [device for runtime, devices in sorted(runtimes.items()) if "iOS-27" in runtime
               for device in devices if device["name"] == name]
    if not matches:
        raise SystemExit(f"no simulator named {name!r} with iOS 27")
    return matches[-1]["udid"]


BOOTED = set()


def prepare(udid, derived, warm_up=False):
    """Boot and reset what a previous run may have left behind."""
    # One simulator at a time: a second booted one only takes memory from the CI Mac.
    for other in BOOTED - {udid}:
        simctl("shutdown", other, check=False)
    if udid not in BOOTED:  # CI: the first boot of a fresh simulator showed no permission prompts, restart it once
        simctl("boot", udid, check=False)
        simctl("bootstatus", udid)
        simctl("shutdown", udid, check=False)
        BOOTED.add(udid)
    simctl("boot", udid, check=False)
    simctl("bootstatus", udid)
    simctl("uninstall", udid, APP_ID, check=False)
    simctl("keychain", udid, "reset", check=False)
    # A permission can only be granted to an installed app; the test run keeps it when it installs over this one.
    simctl("install", udid, str(derived / "Build" / "Products" / "Debug-iphonesimulator" / "Timetrack.app"), check=False)
    simctl("privacy", udid, "grant", "location-always", APP_ID, check=False)
    simctl("ui", udid, "appearance", "light")
    if warm_up:  # CI: the first launch after an install can fail twice in a row; take it outside the test
        simctl("launch", udid, APP_ID, check=False)
        time.sleep(30)
        simctl("terminate", udid, APP_ID, check=False)


def xcodebuild(udid, derived, tests, env, log):
    bundle = log.with_name(f"{log.stem}-{env.get('TT_A8_PHASE', 'run')}.xcresult")
    command = ["xcodebuild", "test-without-building", "-project", str(ROOT / "Timetrack.xcodeproj"),
               "-scheme", "TimetrackIOS", "-destination", f"platform=iOS Simulator,id={udid}",
               "-derivedDataPath", str(derived), "-collect-test-diagnostics", "never",
               "-parallel-testing-enabled", "NO", "-test-timeouts-enabled", "YES",
               "-maximum-test-execution-time-allowance", "600", "-resultBundlePath", str(bundle)]
    command += [f"-only-testing:{BUNDLE}/{test}" for test in tests]
    with open(log, "a") as out:
        try:
            return subprocess.run(command, env={**os.environ, **{f"TEST_RUNNER_{k}": v for k, v in env.items()}},
                                  stdout=out, stderr=subprocess.STDOUT, timeout=900 + 300 * len(tests)).returncode
        except subprocess.TimeoutExpired:
            return 124


def export_failures(outdir, label):
    """Screenshots and view hierarchies of a failed run, readable without Xcode."""
    for bundle in outdir.glob(f"{label}-*.xcresult"):
        subprocess.run(["xcrun", "xcresulttool", "export", "attachments", "--path", str(bundle), "--only-failures",
                        "--output-path", str(outdir / "failures" / label)], capture_output=True)


def results(log):
    """{"Class/method": "passed" | "failed" | "skipped"}; a failure in any phase of a run stays a failure."""
    out = {}
    pattern = rf"Test [Cc]ase '-\[{BUNDLE}\.(\w+) (\w+)\]' (passed|failed|skipped)"
    for cls, method, state in re.findall(pattern, pathlib.Path(log).read_text(errors="replace")):
        if out.get(f"{cls}/{method}") != "failed":
            out[f"{cls}/{method}"] = state
    return out


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("binary", nargs="?")
    parser.add_argument("derived", nargs="?")
    parser.add_argument("outdir", nargs="?")
    parser.add_argument("--only", nargs="+", help="run labels")
    parser.add_argument("--shard", help="i/n: every n-th run, starting at i (from 0)")
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    found = check_plan()
    if args.check:
        print("ok")
        return
    outdir = pathlib.Path(args.outdir).resolve()
    outdir.mkdir(parents=True, exist_ok=True)
    binary, derived = pathlib.Path(args.binary).resolve(), pathlib.Path(args.derived).resolve()
    plan = [entry for entry in PLAN if not args.only or entry["label"] in args.only]
    assert plan, "no run matches --only"
    if args.shard:
        index, count = map(int, args.shard.split("/"))
        plan = plan[index::count]
    udids = {}
    summary, failed = [], False
    for number, entry in enumerate(plan):
        label, started = entry["label"], time.time()
        work = outdir / "servers" / label
        work.mkdir(parents=True, exist_ok=True)
        shots = outdir / "shots" / label
        shots.mkdir(parents=True, exist_ok=True)
        log = outdir / f"{label}.log"
        expected = expand(entry["tests"], found)
        for attempt in (1, 2):
            log.write_text("")
            server = None
            try:
                udid = udids.setdefault(entry["device"], pick_device(DEVICES[entry["device"]]))
                prepare(udid, derived, warm_up=attempt > 1)
                server = Server(binary, work, entry["seed"], 18600 + number * 3)
                env = {**server.env, **entry["env"], "TT_SHOT_DIR": str(shots), "TT_SHOT_PREFIX": label}
                if "TT_PLACE_ID" in env:  # the visit test expects the simulator to stand at the seeded place
                    simctl("location", udid, "set", "51.48,11.97")
                if entry["seed"] == "accent":  # two phases; the second starts without the app's local settings
                    code = xcodebuild(udid, derived, entry["tests"], {**env, "TT_A8_PHASE": "change"}, log)
                    simctl("uninstall", udid, APP_ID, check=False)
                    code = xcodebuild(udid, derived, entry["tests"], {**env, "TT_A8_PHASE": "verify"}, log) or code
                else:
                    code = xcodebuild(udid, derived, entry["tests"], env, log)
                states = results(log)
            except Exception as error:  # a broken seed or simulator fails this run, the others still report
                code, states = 1, {}
                with open(log, "a") as out:
                    out.write(f"\nrunner error: {error}\n")
            finally:
                if server:
                    server.stop()
            if attempt == 2 or not CI_HICCUP.search(log.read_text(errors="replace")):
                break
            log.rename(outdir / f"{label}-first-try.log")
            print(f"retry {label}: the simulator stalled", flush=True)
            for bundle in outdir.glob(f"{label}-*.xcresult"):
                shutil.rmtree(bundle)
        bad = []
        for test in expected:
            state = states.get(test, "no result")
            if state != "passed" and not (state == "skipped" and test in SKIPS):
                bad.append(f"{test}: {state}")
        if code and not bad:
            bad.append(f"xcodebuild exit {code}")
        failed = failed or bool(bad)
        line = f"{'FAIL' if bad else 'ok  '} {label} ({len(expected)} tests, {int(time.time() - started)} s)"
        print(line, flush=True)
        summary.append(line)
        for item in bad:
            print(f"       {item}", flush=True)
            summary.append(f"       {item}")
        if bad:
            export_failures(outdir, label)
            errors = [l for l in log.read_text(errors="replace").splitlines() if re.search(r"error:|runner error", l)]
            print("\n".join(errors[:15]), flush=True)
    (outdir / "summary.txt").write_text("\n".join(summary) + "\n")
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
