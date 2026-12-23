# 72ADCBE9 – Offline gedrücktes Start/Stopp sofort zeigen (23.12.2026)

**Problem:** Ohne Netz liefen die Uhr und der Knopf auf iPhone und iPad nach „Stopp“ weiter. Die Mac-App hatte gar keine Warteschlange, der Druck ging verloren.

**Jetzt:** `TodayStore.running`/`segments` enthalten die noch nicht angekommenen Drücke (`PendingTimer`), auch während die Anfrage noch läuft. Ein zweiter Druck legt nichts doppelt an. Ein wartender Eintrag ist erst nach dem Senden änderbar (Hinweis im „Jetzt“-Blatt). Die Mac-App nutzt die Warteschlange der Mitteilungs-Knöpfe.

**Belege:**
- Kerntest `OfflineTimerDisplayTests`: rot ohne Umsetzung (Commit `2dc6086`, CI-Lauf 51351641156), grün mit Umsetzung (PR #3).
- UI-Test `OfflineStartStopTests` auf iPhone 17 und iPad Pro 11 (Simulator, Wegwerf-Server hinter `scripts/latency-proxy.py`, Ausfall „drop“ = keine Antwort). Bilder `docs/screenshots/72adcbe9-offline-{iphone,ipad}.png` (online, offline gestoppt, offline gestartet, nach dem Senden).

**Ungeprüft:** echtes Gerät; Mac nur gebaut (CI) und über die Kerntests, nicht am Bildschirm angesehen.

**Offen (nicht geändert):**
- Wird die App ganz ohne Netz neu geöffnet, kennt „Heute“ einen auf dem Server laufenden Timer nicht (kein gespeicherter Stand wie auf der Uhr).
- `VacationFormTests.aPDFFilledForOlderInputsIsDiscarded` schlug einmal in der CI fehl und war im nächsten Lauf grün (wackelig).
