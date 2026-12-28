#!/usr/bin/env python3
"""Throwaway backend for ReviewTests (Q1): one flagged finished entry and one open automation entry with an end suggestion.

usage: seed-q1.py <backend-binary> <workdir> <port>; prints `TT_DEV_SERVER=... TT_DEV_COOKIE=...`.
The open entry starts yesterday evening with an automation arrival; a second arrival later that night, without a departure, makes
the backend flag it and propose an end.
"""
import datetime as dt
import json
import os
import sqlite3
import sys
import urllib.request
import uuid
from zoneinfo import ZoneInfo

import seed_common

server, token, call = seed_common.start(["--no-today"])
db = sqlite3.connect(os.path.join(sys.argv[2], "tt.sqlite"))
assert db.execute("update work_segments set needs_review = 1 where note = 'Wartung Serverraum'").rowcount == 1
db.commit()
db.close()

berlin = ZoneInfo("Europe/Berlin")
yesterday = dt.datetime.now(berlin).date() - dt.timedelta(days=1)
arrived = dt.datetime(yesterday.year, yesterday.month, yesterday.day, 18, 0, tzinfo=berlin).astimezone(dt.timezone.utc)
place = call("POST", "/places", {"name": "Büro", "kind": "office", "automationMode": "direct", "latitude": 51.48, "longitude": 11.97,
                                 "radiusMeters": 120, "confirmAfterSeconds": 0})
device = call("POST", "/me/device-tokens", {"name": "Q1 seed"})["token"]
# The second arrival, without a departure in between, is what makes the backend propose an end for the open entry.
for kind, at in [("arrival", arrived), ("presence_confirmed", arrived), ("arrival", arrived + dt.timedelta(hours=4))]:
    body = {"eventId": str(uuid.uuid4()), "deviceId": "q1-seed", "type": kind, "placeId": place["id"],
            "occurredAt": at.isoformat().replace("+00:00", "Z")}
    request = urllib.request.Request(server + "/api/v1/automation/events", data=json.dumps(body).encode(), method="POST",
                                     headers={"Content-Type": "application/json", "Authorization": f"Bearer {device}"})
    print(urllib.request.urlopen(request).read().decode(), file=sys.stderr)
print(f"TT_DEV_SERVER={server} TT_DEV_COOKIE={token}")
