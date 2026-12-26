# 973F1DD2 – Mac: ein Weg für Start/Stopp aus der Warteschlange (25.12.2026)

**Schon vorher erledigt (72ADCBE9):** Die Mac-App nutzt ihre Warteschlange auch für die Knöpfe in Fenster und Menüleiste, bindet sie beim Anmelden ans Konto und sendet Wartendes, wenn sie beim Start den Server erreicht.

**Jetzt:**
- `TimerActionQueue.send` ist der gemeinsame Weg für Mitteilungs-Knopf/„Stopp beim Verlassen“ (Mac) und Live Activity (`TimerControlRunner`); „Stopp beim Verlassen“ am iPhone nutzt weiter eigenes `enqueue`/`drain` (`LeaveStopActions.swift`). Ohne gespeicherte Sitzung wird nichts gespeichert (vorher am Mac doch; der Eintrag ging an das nächste Konto).
- Netzrückkehr am Mac: `NWPathMonitor` → `AppModel.connectivityReturned()` (ohne Netz gestartet: anmelden und senden; angemeldet: neu laden und senden).
- Die Mac-Warteschlange merkt sich das Konto neben der Datei (`mac-timer-queue.json.account`). iOS unverändert.

**Tests:** `MacQueueDeliveryTests`; rot mit Platzhaltern (Commit `e1ba565`, CI-Lauf 51703703892: 2 Tests, 5 Befunde).

**Mac-Durchlauf (26.12.):** Debug-Bau der Mac-App als Wegwerf-Kopie (Schlüsselbund und Warteschlangen-Pfad durch Dateien ersetzt; ohne Aktivitätserfassung, Orte, Kurzbefehl; kein sichtbares Fenster), Wegwerf-Backend mit erfundenen Konten. Protokoll `docs/screenshots/973F1DD2/run.log`: Start/Stopp mit Netz; offline gestoppt, Neustart, Netz zurück (Ende = Druckzeit); offline gestartet, beim nächsten App-Start gesendet; anderes Konto sendet nichts.

**Ungeprüft:** echtes Gerät; echtes Ab- und Anschalten des Netzes (der Durchlauf ruft `connectivityReturned()` selbst auf, den `NWPathMonitor` löst nichts aus); Klick auf eine echte Mitteilung (aufgerufen wurde die Funktion dahinter); Menüleisten-Ansicht.

**Bilder:** hell und dunkel in `docs/screenshots/973F1DD2/`, aufgenommen über den Fensterserver (`CGWindowListCreateImage`) von einem Fenster außerhalb aller Bildschirme. Der erste Satz Bilder (`cacheDisplay`) zeichnete die Glasfläche des Timers nicht mit, bei laufendem Timer fehlte die linke Hälfte; die App selbst zeigt sie vollständig. Für Bildschirmfotos mit Glasflächen deshalb nie `cacheDisplay`.
