# 0AA3C550 – iOS-Oberflächentests repariert und in der CI (27.12.2026)

## Stand
- `scripts/ui-tests.py` plant jede Testmethode genau einmal (`--check` in der CI), befüllt je Gruppe ein eigenes Wegwerf-Backend (nur erfundene Daten).
- `ci.yml`: Job `ui-tests` in drei Teilen. Bilder, Protokolle und Absturzberichte im Artefakt `ui-tests-<n>`.
- Lokal eine Gruppe: `xcodebuild build-for-testing …`, dann `scripts/ui-tests.py <Backend-Binary> <DerivedData> <Ausgabe> --only <Gruppe>` (in der Simulator-Sperre).

## App-Fehler, die die Tests gefunden haben
- Wochenplaner leer: `WeekPlannerView` lud in `.task(id: store.isLoading)`; der Ladebeginn änderte die ID und brach das eigene Laden ab.
- Wochenpfeile im Planer ohne Wirkung (`TimeHub`).

## Nur auf dem CI-Rechner aufgetreten
- Standort-Test: Ankunft kam, bevor der Ort geladen war; der Test startet die App jetzt einmal vorab.
- Mitteilungs-Nachfragen: erschienen auf dem frisch gestarteten Simulator nicht; diese Gruppen laufen zuletzt.
- PDF-Vorschau: Schließen-Knopf kommt verzögert (`closeQuickLook`).

## Ungeprüft
Echtes Gerät. Kein TestFlight.
