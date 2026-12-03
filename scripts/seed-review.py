#!/usr/bin/env python3
"""Seed a throwaway backend whose "Zu prüfen" list holds today's "Lernfeld 5".

usage: seed-review.py <backend-binary> <workdir> <port>
Runs seed-throwaway.py and flags that synthetic booking `needs_review` directly in the throwaway SQLite file
(the API sets the flag only through the automation). Used by VoidSheetTitleTests (BA2C1345).
"""
import os
import pathlib
import sqlite3
import subprocess
import sys

binary, workdir, port = sys.argv[1:4]
base_seed = pathlib.Path(__file__).with_name("seed-throwaway.py")
result = subprocess.run([sys.executable, str(base_seed), binary, workdir, port], capture_output=True, text=True)
if result.returncode:
    raise SystemExit(result.stderr.strip() or f"base seed failed with status {result.returncode}")
db = sqlite3.connect(os.path.join(workdir, "tt.sqlite"))
flagged = db.execute("update work_segments set needs_review = 1 where note = 'Lernfeld 5'").rowcount
db.commit()
db.close()
if flagged != 1:
    raise SystemExit(f"expected one 'Lernfeld 5' booking, flagged {flagged}")
print(result.stdout.strip())
