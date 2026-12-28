# 0AA3C550 – iOS-Oberflächentests repariert und in der CI (27.12.2026)

## Stand
- `scripts/ui-tests.py` plant jede Testmethode genau einmal (`--check` in der CI), befüllt je Gruppe ein eigenes Wegwerf-Backend (nur erfundene Daten).
- `ci.yml`: Job `ui-tests` in drei Teilen, nur im gestarteten Lauf (`bundle/**`, Nacht, Release, von Hand) und Teil des Sammel-Jobs `test-scope (full)`. Bilder, Protokolle und Absturzberichte im Artefakt `ui-tests-<n>`.
- Lokal eine Gruppe: `xcodebuild build-for-testing …`, dann `scripts/ui-tests.py <Backend-Binary> <DerivedData> <Ausgabe> --only <Gruppe>` (in der Simulator-Sperre).

## Offen (28.12.2026, 03:25)
- PR #18 ist nicht zusammengeführt. Letzter CI-Lauf 52159016038 (Commit `1fe07cf`): Teil 1 grün, Teil 2 14 von 15, Teil 3 14 von 15 Gruppen. Die zwei roten (`time-swipe`: UI-Abfrage hing, `time-calendar`: Knopf der Nachbarwoche getippt) sind behoben und lokal grün, in der CI noch nicht gelaufen.
- Nächster Schritt: grünen Mac-Lauf von `bundle/2026-12-28-1` abwarten (startet `tools/mac_queue.py` im Orchestrator), dann PR #18 mergen.
- `config/mac_queue.json` im Orchestrator führt timetrack-apple mit `mac_jobs: 1`; mit den drei Testteilen sind es 4.

## App-Fehler, die die Tests gefunden haben
- Wochenplaner leer: `WeekPlannerView` lud in `.task(id: store.isLoading)`; der Ladebeginn änderte die ID und brach das eigene Laden ab.
- Wochenpfeile im Planer ohne Wirkung (`TimeHub`).

## Nur auf dem CI-Rechner aufgetreten
- Standort-Test: Ankunft kam, bevor der Ort geladen war; der Test startet die App jetzt einmal vorab.
- Mitteilungs-Nachfragen: erschienen auf dem frisch gestarteten Simulator nicht; diese Gruppen laufen zuletzt.
- PDF-Vorschau: Schließen-Knopf kommt verzögert (`closeQuickLook`).
- App-Start oder UI-Abfrage hängen vereinzelt („no process ID“, Zeitüberschreitung): die Gruppe läuft einmal neu, vorher startet `ui-tests.py` die App außerhalb des Tests.
- Wegwerf-Backend: `App bootstrap-admin` bricht vereinzelt ab (SIGTRAP, Fehler aus `main` geworfen); `seed-throwaway.py` versucht es bis zu dreimal. Ursache im Backend offen.

## Ungeprüft
Echtes Gerät. Kein TestFlight.
