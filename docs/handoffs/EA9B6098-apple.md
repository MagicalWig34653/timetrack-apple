# EA9B6098: Buchung im Reiter „Zeit“ per Wischgeste löschen

TestFlight-Rückmeldung AFPK9e4eQ1Tn8GMVopgBtCY (Build 63): In der Wochenansicht ließ sich eine Buchung nicht per Wischgeste stornieren.

- Ursache: Die Wochenseiten liegen in einem horizontalen Paging-Scrollview (`WeekPages`, U2). Ein Wischen nach links auf einer Buchung gewann dort gegen die Wischaktionen der Liste und blätterte stattdessen zur nächsten Woche (reproduziert im Simulator, `TimeSwipeDeleteTests`, rot in `61303db`).
- Umsetzung: `RowSwipePriority` (`Sources/Week/RowSwipePriority.swift`) lässt den Pager auf die Wischaktions-Erkennung der Liste warten (`require(toFail:)`). Auf Zeilen mit Wischaktionen („Stornieren“, „Bearbeiten“, links „Als geprüft markieren“) greift die Liste; auf Kopfzeilen, Wochenkarte und leeren Tagen blättert weiter der Pager (ebenso Pfeile und der Streifen). Stornieren läuft unverändert über dieselbe Logik und das Grundblatt (`actions.void`).
- Tests: `TimeSwipeDeleteTests` (neu: Wischen, Grund, Storno, andere Buchungen der Woche bleiben), `WeekSwipeTests` (Wochenwechsel jetzt per Wisch auf die Wochenkarte), `VoidSegmentTests` (suchen nur auf der sichtbaren Seite). Alle gegen Wegwerf-Backend (`scripts/seed-cx1.py`).
- Bilder hell/dunkel: `docs/screenshots/ea9b6098-swipe-void-{light,dark}-{swiped,confirm,after}.png`.
- Nicht geprüft: Gerät (echter Finger, Haptik).
- Offen aus derselben Rückmeldung: Der Hinweis „Buchung an Urlaubstag …“ liegt unter der Starten-Leiste (Footer des Tages am Listenende); nicht Teil dieses Fixes.

## Upload Build 64 (01.12.2026)

- Archiv von `160189d` (Release, App/Widget/Watch 64, Xcode 27.2), Upload über das Upload-Tor des Orchestrators (21:11 Uhr, Exit 0).
- App Store Connect: VALID, Build-ID `00e37b70-54d3-4c02-8a32-dfe0af5c260d`, intern `IN_BETA_TESTING` (Gruppe „Ich“), extern `READY_FOR_BETA_SUBMISSION`, `usesNonExemptEncryption` false. „Was testen“ (de-DE) gesetzt und zurückgelesen.
- Gerätetest steht aus.
