# 973F1DD2 – Mac: ein Weg für Start/Stopp aus der Warteschlange (25.12.2026)

**Schon vorher erledigt (72ADCBE9):** Die Mac-App nutzt ihre Warteschlange auch für die Knöpfe in Fenster und Menüleiste, bindet sie beim Anmelden ans Konto und sendet Wartendes, wenn sie beim Start den Server erreicht.

**Jetzt:**
- `TimerActionQueue.send` ist der gemeinsame Weg für Mitteilungs-Knopf/„Stopp beim Verlassen“ (Mac) und Live Activity (`TimerControlRunner`); „Stopp beim Verlassen“ am iPhone nutzt weiter eigenes `enqueue`/`drain` (`LeaveStopActions.swift`). Ohne gespeicherte Sitzung wird nichts gespeichert (vorher am Mac doch; der Eintrag ging an das nächste Konto).
- Netzrückkehr am Mac: `NWPathMonitor` → `AppModel.connectivityReturned()` (ohne Netz gestartet: anmelden und senden; angemeldet: neu laden und senden).
- Die Mac-Warteschlange merkt sich das Konto neben der Datei (`mac-timer-queue.json.account`). iOS unverändert.

**Tests:** `MacQueueDeliveryTests`; rot mit Platzhaltern (Commit `e1ba565`, CI-Lauf 51703703892: 2 Tests, 5 Befunde).

**Offen (Stand 25.12. 05:12):** Grüner Testlauf und Builds sind noch nicht bestätigt: PR #9 wartet auf GitHub-Runner; lokal lief kein Bau (keine freien Plätze, ab 04:51 Stau-Sperre). Kein Mac-Durchlauf, kein Bild. Erst bei grüner CI zusammenführen.

**Ungeprüft:** echtes Gerät; echtes Ab- und Anschalten des Netzes (den `NWPathMonitor` selbst löst kein Test aus).
