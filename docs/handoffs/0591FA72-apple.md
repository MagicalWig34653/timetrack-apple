# 0591FA72: PR #11 (28.12.2026)

- **Stand:** `main` ist in PR #11 eingearbeitet (einziger Konflikt: `docs/STATUS.md`). **Noch nicht gemergt:** der Mac-Lauf für `bundle/2026-12-28-0591fa72` wartet in der Startreihenfolge (`tools/mac_queue.py`, Stufe 3 mit Risiko, also nur GitHub).
- **Nächster Schritt:** ist der Lauf `test-scope (full)` grün, PR #11 mergen (kein Deploy, TestFlight nur von Hand), dann die Zweige `bundle/2026-12-28-0591fa72` und `brain/0591fa72-shots` löschen.
- **Geprüft auf f67673f:** `swift test` TimetrackCore 1081 grün; iOS-Simulator gegen ein Wegwerf-Backend: Heute mit laufender Zeit (hell) und `VacationV3Tests` hell und dunkel grün. Bilder: `docs/screenshots/0591FA72-pr11/`.
- **Nebenfund, nicht behoben:** `VacationV3Tests` wird zum Jahresende rot, weil `scripts/seed-throwaway.py` und `scripts/seed-vacation-v3.py` Abwesenheiten relativ zu heute anlegen und die App nur das laufende Jahr zeigt. Für den grünen Lauf war „heute“ in Kopien der Skripte auf den 15.09.2026 gesetzt.
- **Ungeprüft:** echtes Gerät, iPad, Mac und Watch (auf diesem Stand nicht gebaut; das macht der Mac-Lauf).
