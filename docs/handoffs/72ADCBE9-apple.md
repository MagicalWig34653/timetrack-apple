# 72ADCBE9 – Offline gedrücktes Start/Stopp sofort zeigen (23.12.2026)

**Problem:** Ohne Netz liefen die Uhr und der Knopf auf iPhone und iPad nach „Stopp“ weiter. Die Mac-App hatte gar keine Warteschlange, der Druck ging verloren.

**Jetzt:** `TodayStore.running`/`segments` enthalten die noch nicht angekommenen Drücke (`PendingTimer`), auch während die Anfrage noch läuft. Ein zweiter Druck legt nichts doppelt an. Ein wartender Eintrag ist erst nach dem Senden änderbar (Hinweis im „Jetzt“-Blatt). Die Mac-App nutzt die Warteschlange der Mitteilungs-Knöpfe.

**Belege:**
- Kerntest `OfflineTimerDisplayTests`: rot ohne Umsetzung (Commit `2dc6086`, CI-Lauf 51351641156), grün mit Umsetzung (PR #3).
- UI-Test `OfflineStartStopTests` auf iPhone 17 und iPad Pro 11 (Simulator, Wegwerf-Server hinter `scripts/latency-proxy.py`, Ausfall „drop“ = keine Antwort). Bilder `docs/screenshots/72adcbe9-offline-{iphone,ipad}.png` (online, offline gestoppt, offline gestartet, nach dem Senden).

**Nachbesserung (PR #4):** Ein einmal gescheiterter Druck wird immer auf die Tastendruck-Zeit zurückgesetzt (vorher sprang die Uhr, wenn das Netz binnen 20 s zurückkam). Rot: CI-Lauf 51397064439.

**Mac angesehen:** „Heute“ ohne sichtbares Fenster gerendert (Wegwerf-Build, ohne Seitenleiste).

**TestFlight:** 0.1.0 (68, `5d63e14`, iOS) über das Upload-Tor hochgeladen (23.12., 20:39), VALID (Build-ID `51a7dd57-55dc-4e4d-b276-ad90abe21442`), interne Gruppe „Ich“ `IN_BETA_TESTING`, Exportkonformität beantwortet (`usesNonExemptEncryption` false), extern `READY_FOR_BETA_SUBMISSION` (nicht zugewiesen), „Was testen“ de-DE gesetzt und per `asc` gegengelesen.

**Ungeprüft:** echtes Gerät.

**Offen (nicht geändert):**
- Wird die App ganz ohne Netz neu geöffnet, kennt „Heute“ einen auf dem Server laufenden Timer nicht (kein gespeicherter Stand wie auf der Uhr).
- `VacationFormTests.aPDFFilledForOlderInputsIsDiscarded` schlug einmal in der CI fehl und war im nächsten Lauf grün (wackelig).
