#!/usr/bin/env python3
"""Throwaway backend with Berichtsheft data: two learning fields, four entries in the current week, one source.

usage: seed-bh1.py <backend-binary> <workdir> <port>; prints `TT_DEV_SERVER=... TT_DEV_COOKIE=...`.
"""
import datetime as dt
from zoneinfo import ZoneInfo

import seed_common

server, token, call = seed_common.start()
today = dt.datetime.now(ZoneInfo("Europe/Berlin")).date()
monday = today - dt.timedelta(days=today.weekday())
networks = call("POST", "/reports/learning-fields", {"number": 3, "name": "Netzwerke planen"})
systems = call("POST", "/reports/learning-fields", {"number": 2, "name": "Arbeitsplätze ausstatten"})
for offset, field, notes in [(0, systems, "Rechner installiert und Benutzerkonten angelegt."),
                             (1, networks, "Subnetze für die Werkstatt berechnet."),
                             (2, networks, "Switch konfiguriert."), (3, systems, "Drucker im Büro eingerichtet.")]:
    call("POST", "/reports/entries", {"date": (monday + dt.timedelta(days=offset)).isoformat(), "learningFieldId": field["id"],
                                      "learningField": field["name"], "durationSeconds": 5400, "notes": notes})
iso = monday.isocalendar()
call("POST", "/reports/sources", {"year": iso.year, "week": iso.week, "note": "Skript Netzwerktechnik"})
print(f"TT_DEV_SERVER={server} TT_DEV_COOKIE={token}")
