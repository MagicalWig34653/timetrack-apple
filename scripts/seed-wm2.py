#!/usr/bin/env python3
"""Throwaway backend with twelve weeks of entries for the statistics and time account screens.

usage: seed-wm2.py <backend-binary> <workdir> <port>; prints `TT_DEV_SERVER=... TT_DEV_COOKIE=...`.
"""
import datetime as dt
from zoneinfo import ZoneInfo

import seed_common

server, token, call = seed_common.start()
berlin = ZoneInfo("Europe/Berlin")
today = dt.datetime.now(berlin).date()
monday = today - dt.timedelta(days=today.weekday())
for week in range(2, 13):  # weeks 0 and 1 back come from seed-throwaway.py
    for weekday in range(5):
        day = monday - dt.timedelta(weeks=week) + dt.timedelta(days=weekday)
        start = dt.datetime(day.year, day.month, day.day, 8, 0, tzinfo=berlin)
        end = start + dt.timedelta(hours=7, minutes=30 + 15 * (week % 3))
        call("POST", "/time/segments", {"kind": "work", "startedAt": start.isoformat(), "endedAt": end.isoformat(), "note": None})
print(f"TT_DEV_SERVER={server} TT_DEV_COOKIE={token}")
