# 0591FA72: PR #11 (28.12.2026)

- **Stand (01.01.2027):** PR #11 ist gemergt (`e7a247d`); Mac-Lauf 52971237168 auf `58a8266` war grün (`test-scope (full)`). Kein Deploy, kein TestFlight.
- **Geprüft auf f67673f:** `swift test` TimetrackCore 1081 grün; iOS-Simulator gegen ein Wegwerf-Backend: Heute mit laufender Zeit (hell) und `VacationV3Tests` hell und dunkel grün. Bilder: `docs/screenshots/0591FA72-pr11/`.
- **Nebenfund, nicht behoben:** `VacationV3Tests` wird zum Jahresende rot, weil `scripts/seed-throwaway.py` und `scripts/seed-vacation-v3.py` Abwesenheiten relativ zu heute anlegen und die App nur das laufende Jahr zeigt. Für den grünen Lauf war „heute“ in Kopien der Skripte auf den 15.09.2026 gesetzt.
- **Ungeprüft:** echtes Gerät, iPad, Mac und Watch (auf diesem Stand nicht gebaut; das macht der Mac-Lauf).
