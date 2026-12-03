# BA2C1345: Titel im Stornoblatt „Eintrag stornieren“ wird abgeschnitten

Aufgefallen bei EA9B6098: Im Stornoblatt (Reiter „Zeit“ › Buchung wischen › „Stornieren“) teilten sich Titel und die Knöpfe „Abbrechen“/„Stornieren“ die Navigationsleiste. Der Titel wurde zu „Eintrag st…“ gekürzt (iPhone SE bei jeder Schriftgröße, 17 Pro Max bei großer Schrift) oder fehlte auf dem SE bei großer Schrift ganz.

- Umsetzung (`Sources/iOS/TimeView.swift`, `VoidSheet`): Der Titel steht jetzt als Überschrift (`TTFont.sectionTitle`, Header-Trait für VoiceOver) über dem Feld „Grund der Änderung“ und bricht bei Bedarf um; die Leiste trägt nur noch die beiden Knöpfe. So sieht das Stornoblatt auf dem Mac schon aus. Andere Blätter unverändert; das Blatt aus „Zu prüfen“ (`ReviewSheet`) nutzt dasselbe `VoidSheet` und profitiert mit.
- Test: `VoidSheetTitleTests` (neu, Wegwerf-Backend aus `scripts/seed-throwaway.py`, wischt „Planung Sprint“ von heute, storniert nichts): Standard- und große Schrift (AccessibilityL); der Titel darf nicht in der Navigationsleiste stehen und muss Platz für den ganzen Text haben (Fläche gegen die Textbreite in title3 semibold). Rot in `1948c20` auf iPhone SE (3. Gen.) und 17 Pro Max (4 von 4 Fällen), grün mit dem Fix (8 von 8: zwei Geräte × hell/dunkel × zwei Schriftgrößen).
- Ebenfalls grün mit dem Fix: `TimeSwipeDeleteTests` (SE), `VoidSegmentTests` 3/4 auf dem SE und `testVoidDoubleTap` auf dem 17 Pro Max, Core 1061, Design 31.
- Vorbestehend, nicht Teil dieses Fixes: `VoidSegmentTests.testVoidDoubleTap` findet auf dem iPhone SE die Buchung „Updates ausgerollt“ der Vorwoche nicht (Zeile 55, vor dem Öffnen des Blatts); ohne Fix identisch rot, auf dem 17 Pro Max grün.
- Bilder vorher/nachher (beschriftet, hell/dunkel, beide Schriftgrößen): `docs/screenshots/ba2c1345-void-title-{se,max}-{light,dark}.png`.
- Nicht geprüft: Gerät, iPad, VoiceOver am Gerät (Schriftgrößen: Standard, AX L und AX XXXL geprüft, siehe unten). Kein TestFlight-Upload.

## Nachforderung nach Abnahme (03.12.2026, Urteil „Needs changes“)

- B2 größte Schrift: `VoidSheetTitleTests` prüft jetzt auch Bedienungshilfen XXXL. Dort brach der Titel zwar um, schob aber das Feld „Grund der Änderung“ aus dem halbhohen Blatt. Das Blatt öffnet sich bei Bedienungshilfen-Größen deshalb in voller Höhe (`presentationDetents`, sonst unverändert halbhoch); der Test verlangt, dass das Feld erreichbar ist.
- B3 Einstieg „Zu prüfen“: zwei neue Fälle öffnen das Blatt über „1 zu prüfen“ › „Löschen“ (Standard- und große Schrift). Neues Seed `scripts/seed-review.py` markiert dafür „Lernfeld 5“ von heute als „zu prüfen“. Ohne Fix rot (Titel in der Leiste bzw. fehlt), mit Fix grün.
- B4: Überschrift mit demselben Einzug wie die Abschnittsbeschriftung darunter.
- Test-Infrastruktur: Mit dem „zu prüfen“-Hinweis über der Woche bleibt auf dem SE nur ein schmaler Streifen der Wochenliste (bei AX XXXL rund ein Fünftel des Bildschirms); Wischen schleuderte die Buchung daran vorbei. Der Test springt jetzt über den Tagesstreifen (`strip.<Datum>`) zu heute, sucht mit kurzen Ziehgesten und zieht die Zeile in den sichtbaren Streifen.
- Belege: `VoidSheetTitleTests` 5/5 grün auf dem iPhone SE hell und dunkel (dunkel ein Absturz des xctest-Prozesses beim Start, Einzelwiederholung grün); `TimeSwipeDeleteTests` auf dem SE grün.
- Bilder: `docs/screenshots/ba2c1345-void-title-se-{largest,review}-{light,dark}.png`.
- B1 (Bilder an der Karte): Todolino war in dieser Session abgemeldet; die Bilder liegen im Repo, das Anhängen bleibt beim Brain bzw. nach erneuter Anmeldung.

## Zweite Nachforderung (03.12.2026, Urteil „Needs changes“)

- Die vier Woche-Tafeln `docs/screenshots/ba2c1345-void-title-{se,max}-{light,dark}.png` sind jetzt am Stand `48a3c82` neu aufgenommen. Sie zeigen den ganzen Bildschirm, damit das Blatt bei AX L in voller Höhe sichtbar ist. Der Stand steht in der Tafel.
- iPhone 17 Pro Max mit `48a3c82`: `VoidSheetTitleTests` Standard- und große Schrift (AX L), hell und dunkel, grün. Auf dem iPhone SE dieselben 4 Fälle ebenfalls grün (Wegwerf-Backend aus `scripts/seed-throwaway.py`).
- Möglicher Folgepunkt, nicht Teil dieser Karte: In „Zu prüfen“ heißt der Knopf „Eintrag löschen“, er öffnet aber das Blatt „Eintrag stornieren“ (zwei Wörter für dieselbe Handlung).
