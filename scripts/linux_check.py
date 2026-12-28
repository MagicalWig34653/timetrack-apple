#!/usr/bin/env python3
"""The Linux check of every push and pull request, and the verdict of a CI run.

Macs are shared by all repositories: a push or pull request only gets this check, the Mac jobs run in a
started run (bundle, night, release, by hand). Only such a run is named `test-scope (full)`; the others are named
`linux-check (full)`, which is no proof for a merge.

    linux_check.py docs     broken relative links and credentials in the files changed since main
    linux_check.py gate     exit 1 unless the run is green (env NEEDS = toJSON(needs), MAC_RUN = true|false)
"""
import json
import os
import re
import subprocess
import sys
from pathlib import Path

SECRET = re.compile(r"-----BEGIN [A-Z ]*PRIVATE KEY-----|gh[pousr]_[A-Za-z0-9]{36}|github_pat_[A-Za-z0-9_]{50}|"
                    r"sk-(ant|proj)-[A-Za-z0-9_-]{32}|AKIA[0-9A-Z]{16}")


def problems(root, paths):
    out = []
    for name in paths:
        file = Path(root, name)
        if not file.is_file():
            continue
        text = file.read_bytes().decode(errors="ignore")
        if SECRET.search(text):
            out.append(f"{name}: looks like a credential")
        if name.endswith(".md"):
            prose = re.sub(r"```.*?```|`[^`\n]*`", "", text, flags=re.S)
            for target in re.findall(r"\]\(<?([^)>\s#]+)[^)]*\)", prose):
                if not re.match(r"[a-z][a-z0-9+.-]*:", target) and not (file.parent / target).exists():
                    out.append(f"{name}: broken link {target}")
    return out


def gate(needs, mac_run):
    """Problems as text; empty = green. Jobs skipped on purpose are fine outside a Mac run, failed or cancelled never."""
    if "linux" not in needs:
        return ["linux: missing"]
    fine = ("success",) if mac_run else ("success", "skipped")
    return [f"{job}: {info['result']}" for job, info in needs.items()
            if info["result"] not in (("success",) if job == "linux" else fine)]


def main(argv):
    if argv == ["gate"]:
        found = gate(json.loads(os.environ["NEEDS"]), os.environ["MAC_RUN"] == "true")
    elif argv == ["docs"]:
        diff = subprocess.run(["git", "diff", "--name-only", "-z", "origin/main...HEAD"], capture_output=True, check=True)
        found = problems(".", [p for p in diff.stdout.decode().split("\0") if p])
    else:
        print(__doc__, file=sys.stderr)
        return 2
    print("\n".join(found) or "ok")
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
