# BA2C1345: Titel im Stornoblatt „Eintrag stornieren“ wird abgeschnitten

Aufgefallen bei EA9B6098: Im Stornoblatt (Reiter „Zeit“ › Buchung wischen › „Stornieren“) teilten sich Titel und die Knöpfe „Abbrechen“/„Stornieren“ die Navigationsleiste. Der Titel wurde zu „Eintrag st…“ gekürzt (iPhone SE bei jeder Schriftgröße, 17 Pro Max bei großer Schrift) oder fehlte auf dem SE bei großer Schrift ganz.

- Umsetzung (`Sources/iOS/TimeView.swift`, `VoidSheet`): Der Titel steht jetzt als Überschrift (`TTFont.sectionTitle`, Header-Trait für VoiceOver) über dem Feld „Grund der Änderung“ und bricht bei Bedarf um; die Leiste trägt nur noch die beiden Knöpfe. So sieht das Stornoblatt auf dem Mac schon aus. Andere Blätter unverändert; das Blatt aus „Zu prüfen“ (`ReviewSheet`) nutzt dasselbe `VoidSheet` und profitiert mit.
- Test: `VoidSheetTitleTests` (neu, Wegwerf-Backend aus `scripts/seed-throwaway.py`, wischt „Planung Sprint“ von heute, storniert nichts): Standard- und große Schrift (AccessibilityL); der Titel darf nicht in der Navigationsleiste stehen und muss Platz für den ganzen Text haben (Fläche gegen die Textbreite in title3 semibold). Rot in `1948c20` auf iPhone SE (3. Gen.) und 17 Pro Max (4 von 4 Fällen), grün mit dem Fix (8 von 8: zwei Geräte × hell/dunkel × zwei Schriftgrößen).
- Ebenfalls grün mit dem Fix: `TimeSwipeDeleteTests` (SE), `VoidSegmentTests` 3/4 auf dem SE und `testVoidDoubleTap` auf dem 17 Pro Max, Core 1061, Design 31.
- Vorbestehend, nicht Teil dieses Fixes: `VoidSegmentTests.testVoidDoubleTap` findet auf dem iPhone SE die Buchung „Updates ausgerollt“ der Vorwoche nicht (Zeile 55, vor dem Öffnen des Blatts); ohne Fix identisch rot, auf dem 17 Pro Max grün.
- Bilder vorher/nachher (beschriftet, hell/dunkel, beide Schriftgrößen): `docs/screenshots/ba2c1345-void-title-{se,max}-{light,dark}.png`.
- Nicht geprüft: Gerät, iPad, Schriftgrößen über AccessibilityL, VoiceOver am Gerät. Kein TestFlight-Upload.
