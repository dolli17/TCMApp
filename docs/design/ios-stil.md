# Design: iOS-Stil für alle Oberflächen

Stand 22.12.2026. Maßstab für iOS, Android und Web ist die iOS-App, wie sie seit
PR #146 („App im nativen Apple-Stil“) gebaut ist. Diese Datei beschreibt sie und
legt fest, wie Android und das Web am Telefon sie übernehmen. Für das Web am
Schreibtisch gilt `web.md`; Einstieg ist `README.md`.

Grundsatz: **gleiches Aussehen, gleiche Gliederung, Bedienung der Plattform.**
Android behält Zurück-Geste, Systemleisten und Rückmeldung beim Antippen. Das Web
behält am Schreibtisch die Seitenleiste. Entschiedene Abläufe stehen in
Abschnitt 5.

Farben kommen aus `packages/ui/src/tokens.ts`. Was noch als fester Wert steht,
wird Token, bevor Android und Web es übernehmen.

## 1. Grundlagen

**Schrift.** Die Systemschrift trägt fast alles: Titel, Listen, Nebentext.

| Plattform | Systemschrift | Größen |
|---|---|---|
| iOS | SF Pro, Textstile (`.largeTitle` … `.caption2`), Dynamic Type | wie unten |
| Android | Roboto (Standard von Compose), keine eigene `FontFamily` für diese Rollen | sp, folgt der Schriftgröße des Systems |
| Web | `system-ui, -apple-system, "Segoe UI", Roboto, sans-serif` | rem |

Space Grotesk und DM Sans bleiben nur dort, wo iOS sie nutzt: Belegungsraster und
Legende, der Knopf „Buchen“ in der Buchen-Leiste, Marken („Du bist dabei“, „läuft
noch“). Alle anderen Knöpfe und alle Feldbeschriftungen stehen in der Systemschrift
(Abschnitt 5).

| Rolle | iOS | Ungefähr (pt/sp/px) |
|---|---|---|
| Großer Titel | `.largeTitle` bold, Navigationsleiste | 34 / 700 |
| Abschnittskopf | `.footnote`, `muted`, normale Schreibung (keine Versalien) | 13 / 400 |
| Zeile | `.body`, `ink` | 17 / 400 |
| Wichtige Zeile | `.headline` | 17 / 600 |
| Nebentext | `.subheadline` bzw. `.footnote`, `muted` oder `ink2` | 15 bzw. 13 |
| Große Zahl | `.largeTitle` bold, Ziffern gleich breit | 34 / 700 |
| Summe | `.title2` bold | 22 / 700 |

**Grund und Flächen.**

- Bildschirmgrund: hell `bg` mit `surf3` zu 50 % darüber (kühles Grau), dunkel `bg`.
- Gruppen und Zeilen: `surf`. Trennlinien: `line2`, eingerückt ab dem Text.
- Akzent für Auswahl und Links: `blue`, Linktext `blueInk`.

**Maße.** Gruppen haben den Radius und die Einzüge von `.insetGrouped`, Zeilen
mindestens 44 hoch, Abstand zwischen Gruppen 20 (`listSectionSpacing`). Radius
und Rand der Gruppen setzt das System (bei 402 pt Breite: Rand 16, Eckradius
etwa 25; iOS rundet „continuous“, im Web und in Android reicht ein normaler
Radius).

## 2. Bausteine

| Baustein | iOS (Quelle) | So aussehen |
|---|---|---|
| Kopf | System-Navigationsleiste, großer Titel | Titel links groß, beim Scrollen klein in der Leiste. Rechts höchstens Glocke oder ein Symbol (Schloss, Plus), ohne Kreis. Kein Kicker „TC MUCKENSTURM“. |
| Glocke | `Nachrichten/Glocke.swift` | Symbol 19, Fläche 44. Abzeichen gelbe Kapsel (`gold`/`onGold`), mind. 18, oben rechts, nicht angeschnitten. |
| Gruppierte Liste | `Gruppenliste.swift` | Eine Gruppe je Abschnitt, Kopf darüber, Fußtext darunter in `muted`. |
| Zeile | `gruppenZeile`, `ZeilenPfeil` | Titel links, Wert rechts in `muted`, Chevron in `line2`. Externe Links mit Pfeil schräg nach oben. |
| Symbol-Kachel | `IconKachel` | 29×29, Radius 7, weißes Symbol 15 auf `blue`; `muted` für Rechtliches, `red` bei Gefahr. |
| Segment-Schalter | `Picker(.segmented)` | Steht als eigene Zeile ohne Gruppe unter dem Titel. Android und Web bauen das iOS-Segment nach (graue Schiene, weiße Fläche mit leichtem Schatten). |
| Datumsleiste | `PlaetzeBildschirm.swift` `Tagesleiste` | Wochentag klein darüber, Zahl im Kreis 38. Gewählt: Kreis `blue`, Zahl `onBrand`. Heute: Text `blueInk`. Keine Kacheln mit Rand. |
| Belegungsraster | `PlatzRaster.swift` | Siehe Abschnitt 3. |
| Marken | `DeinMarker`, `BlaueMarke`, `StatusmarkeAnsicht` | Kapsel, Höhe 24. Gelb nur für „du“ (Dein Spiel, Angemeldet). Blau `blueSoft`/`blueInk` für Mitspieler gesucht. Grau `surf2`/`ink2` für „läuft noch“. Rot `red` 14 % für Rückläufer. |
| Knöpfe | System-Knöpfe mit `.buttonBorderShape(.capsule)`: `BreiterKnopf`, `LeiserVerweis` (`Anmeldung/AnmeldeSeite.swift`), Home, Veranstaltung | Kapsel, Systemschrift 17/600 (`.headline`). Drei Stufen: **Haupt** gefüllt `blue`/`onBrand`, breit mindestens 50 hoch (`.borderedProminent`). **Zweit** getönte Fläche `blueSoft`/`blueInk` **ohne Rand** (`.bordered`). **Leise** nur Text in `blueInk`, 15/500, ohne Fläche (`LeiserVerweis`). Klein (in Zeilen, Rückfragen): 15/600, etwa 34 hoch. Gesperrt `surf3`/`muted`. Gefahr: als Haupt-Knopf `red`; sonst eine Zeile mit rotem Text in eigener Gruppe („Abmelden“, „Mitgliedschaft kündigen“). Keine weiße Pille mit Rand. In Listen lieber eine Zeile mit Text in `blueInk` als ein Knopf. `Knoepfe.swift` (Space Grotesk) gilt nur noch für „Buchen“. |
| Knopf mit Ergebnis | `BreiterKnopf(vorgang:)`, `Vorgang` (`Entwurf/KnopfVorgang.swift`), `VorgangSeite` und `MitGrund` (`Entwurf/VorgangSeite.swift`) | Laden, Fehler und Haken nach `bewegung.md`, Abschnitt 3 bis 5. Der `Vorgang` sperrt, vibriert und sagt an, je Ergebnis einmal; daneben keine eigene Ansage und kein `sensoryFeedback`. Nur die Leiste dahinter liest dieselbe Meldung nicht noch einmal vor, solange sie schon dasteht (4 s). Als Erfolg zählt nur, was die Datenbank schickt (`Rpc.versuche`): eine Kennung, oder nichts und `null`, wo sie keine hat. `VorgangSeite` hält den Knopf unten fest (`fuss`), sonst steht er in `MitGrund` im Inhalt. Bei den Schriftgrößen der Bedienungshilfen und bei wenig Platz über der Tastatur (unter 260, wächst mit der Schrift) rollt die Leiste mit. Wächst sie selbst nicht mit der Schrift, bleibt sie mit `fussBleibt` stehen (Veranstaltung). Das steht vorher fest, ein Fehler wechselt die Lage nicht. Passt der Grund nicht ganz ins Bild, stehen Knopf und Anfang des Grundes oben. Sonst kommt der Grund ganz ins Bild, und wer am Ende der Seite steht, bleibt am Ende. Wer selbst weggescrollt hat, wird nicht zurückgeholt; nur ein Fehler an einem Feld holt das Feld immer ins Bild. Liegt der Knopf beim Fehler nicht im Bild, steht der Grund im Tab Plätze und in der Verwaltung statt am Knopf fest unten (`Fehlschlag.unten`), in der Liste in der Leiste. Per Tastatur abgeschickt, kommt ein Knopf außerhalb des Bildes ins Bild. „Erneut versuchen“ wird auf schmalen Knöpfen zu „Noch einmal“. Eine Absage zu einer inzwischen geänderten Eingabe wird nicht mehr gezeigt, eine fehlende Antwort schon. Täte ein zweiter Versuch dann vielleicht etwas doppelt (`ohneAntwort` ohne `wiederholbar`), nimmt der Knopf erst wieder etwas an, wenn der Grund aufgeklappt ist und danach 400 ms dastand (`knopfZu`). Er wird dabei nicht grau, Eingaben und Schließen sind sofort frei. Anmelden meldet keinen Erfolg: Der Balken läuft, bis der Bildschirm wechselt. `gelungen(lauf) { haken in … }` zeigt Kreis und Haken und ruft den Block genau einmal: nach 580 ms, beim Verlassen davor oder sofort, wenn den Haken niemand sähe. Schließen nur bei `haken.schliesst`, die Leiste dahinter kommt aus `haken.leiste(…)`. Gesehen ist der Haken nur, wenn die Mitte des Knopfs im Bild ist. Ein anderer Tab davor ist kein Verlassen: Der Knopf bleibt gesperrt, bis die Antwort da ist, und eine Absage wird erst beim Wiederkommen vorgelesen. Der Grund bleibt dabei stehen. Kommt die Antwort, während die App im Hintergrund liegt, folgen Haken oder Grund beim Wiederkommen. Hatte der Haken davor schon begonnen, geht es dann gleich weiter. Neu geladen wird schon vor dem Wechsel, das Blatt behält dabei seinen Inhalt. `eingabenStehen(vorgang.gesperrt)` sperrt die Eingaben ab dem Absenden, auch für VoiceOver. Nur das `RahmenFeld` mit dem Cursor bleibt aktiv, sonst ginge die Tastatur zu und der Knopf führe nach unten. Aus demselben Grund beim Absenden nicht selbst den Fokus nehmen. ✕ und Wegwischen fragen nach `bestaetigt` nicht mehr nach. Zeigt eine eigene Seite den Erfolg, nimmt man `sofortGelungen`; ging doch nichts hinaus, `ohneErgebnis`. „Erneut versuchen“ (`wiederholbar`) nur, wo danach derselbe Stand gilt, also beim Anmelden, beim Anmelden zu einer Veranstaltung und beim Ändern dieser Anmeldung, bei „Meine Daten“, Notfallkontakt und Tennis im Konto und im Onboarding bei „Weiter“ und „Fertig“ außer beim Setzen des Passworts und beim Mandat selbst. Sonst bleibt der Name, und der Grund sagt, was zuerst zu prüfen ist. Schickt er auf eine andere Seite, lädt die vorher neu. Das gilt nicht beim Passwort, davon steht im Konto nichts, und nicht bei „Fehler melden“ aus dem Konto, auch wenn man dort auf „Idee“ wechselt. Das Mandat sieht vor einem zweiten Versuch selbst nach, auch aus einem neu geöffneten Formular. Es sendet nur, wenn kein neues da ist oder das Formular schon auf dem neuen beruht, noch derselbe Mandatstext gilt und die Seite offen ist (`vorgang.nochOffen`). Das Häkchen gilt nur für den Text und das bisherige Mandat, die dabei zu sehen waren. Was in „Meine Daten“, Notfallkontakt oder Tennis einmal ohne Antwort hinausging, geht danach immer mit, auch zurückgestellt. Ein Entwurf merkt sich nur, was vom gespeicherten Stand abweicht: So ziehen die übrigen Felder beim Nachladen mit. Ein neu geöffnetes Formular im Konto wartet mit dem Ladekreis, bis die Änderung davor nachgeladen ist. Dafür genügt auch ein jüngeres Laden, wenn das erste hängt. Scheitert ein Nachladen, bleibt ein offenes Formular stehen. In einer Liste hält `VorgangSeite(alsListe: true)` die Leiste unten fest. Steht dazu ein zweiter Knopf im Inhalt, kommt er mit `imInhalt` dazu, damit auch sein Grund ins Bild rollt. Neben einem Knopf ohne Vorgang bekommt `VorgangKnopf` mit `wieNebenan` dessen Schrift und Höhe. Ein kleiner Knopf neben einer Zeile ist `VorgangKnopf(klein: true)`, `MitGrund(mitKarte: false)` zeigt den Grund darunter über die ganze Zeile. Im Tab Plätze folgt auf „Platz 5 buchen“ statt des Hakens sofort die Bestätigung, auf „Mitspielen“ in der Liste die Marke und die Leiste. Ohne Antwort sehen Buchen, Sperren, Mitspielen, Mitspieler und Suche im neu geladenen Plan nach. Die Mitspieler ersetzen die ganze Besetzung, darum sieht nach einem offenen Versuch oder einem Teilerfolg der nächste schon vor dem Senden nach. Solange aus einem Blatt etwas hinausgeht, ruhen die Blätter in beiden Ansichten des Tabs (`PlaetzeZustand.laeuft`). Als Beleg zählt nur, was dabei gerade geladen wurde, nicht der alte Stand. Als eigene Buchung oder Sperrung zählt nur, was vor dem ersten Versuch noch nicht dort stand und in allem stimmt. Ein Nein bleibt ein Nein, außer derselbe Versuch blieb davor ohne Antwort. Beim Absagen und beim Ändern einer Sperrung beweist der Plan nichts, dort bleibt es offen. Im Onboarding macht `.fuss(…)` aus einem Schritt seine Seite. „Weiter“ und „Überspringen“ haben je einen eigenen Vorgang, der Grund steht über beiden (rollt die Leiste mit, darunter). Solange einer davon sendet, stehen Eingaben und „Zurück“. „Überspringen“ behält nach einem Fehler seinen Namen. Einen Haken gibt es nur für das eigene, gerade erteilte Mandat samt Freischaltung und bei „Fertig“, sonst ist gleich der nächste Schritt da. Wer beim Haken von „Fertig“ zurückgeht, liest im Schritt davor oben „Gespeichert.“. Kommt die Freischaltung ohne Haken, meldet sie `sofortGelungen`. Passwort, Mandat, Einwilligungen und „Fertig“ sehen vor einem zweiten Versuch erst nach (`Onboardingdaten.nachsehen`): Dasselbe noch einmal lehnte die Datenbank ab, oder es ersetzte das gerade Erteilte. Gespeichert wird nur, was beim Tippen zu lesen war: Steht dabei etwas anderes zur Wahl, geht nichts hinaus, die Seite zeigt den neuen Stand, und der Grund sagt es. Scheitert nach dem Mandat nur die Freischaltung, holt der nächste Tipp nur sie nach. Der Grund kommt dann ohne roten Kreis (`Fehlschlag.sofort`), denn das Mandat selbst hat geklappt. „Abmelden“ verwirft dort die Vorgänge schon beim Tipp (`verwirf`). Bei den Getränken schwebt die Leiste ohne `VorgangSeite` über der Karte (`vorgangSchwebt`). Der Vorgang gehört dort zum `GetraenkeZustand`, nicht zur Seite: Was unterwegs ist, läuft beim Wechsel von Reiter, Tab oder „Zuletzt“ zu Ende, und beim Wiederkommen steht das Ergebnis da. Steht mehr als ein Wort im Knopf, kommt es als `inhalt`. Täte der nächste Tipp nach einem Nein etwas anderes als der letzte (neuer Preis), nimmt der Knopf mit `erstLesen` ebenfalls erst nach dem Lesen wieder etwas an. Jetzt haben das Anmeldung, Onboarding, Konto, Rückmeldung, Tab Plätze, Verwaltung, Getränke und bei Veranstaltungen Anmelden, Ändern und Abmelden. Liegen beim Sperren Buchungen im Weg, ist das weder Erfolg noch Fehler: Der Knopf ist gleich wieder frei, und ein Action Sheet fragt. Das Ja gilt für genau einen Versuch. Tut derselbe Knopf nach der Antwort etwas anderes (Vorschau, dann Anlegen), nimmt er erst nach 400 ms wieder etwas an (`umbenannt`). In der Verwaltung steht die Meldung auch nach dem Haken auf der Seite, denn sie nennt mehr: wie viele Plätze oder Termine und wie viele Verdrängte. Ein ✓ in der Kopfleiste (Mitspieler und Suche, Sperren) hat keinen Balken, keinen Kreis und keine Karte: An seiner Stelle dreht sich der Kreisel, nach dem Erfolg schließt das Blatt sofort, und die Leiste dahinter meldet es (`gelungen(ohneHaken:)`). Sein Grund steht immer fest unten (`grundUnten`, in der `VorgangSeite` mit `imKopf`). `vorgangImKopf` gehört an den `NavigationStack` des Blatts, damit der Vorgang den Weg zurück von einer Unterseite übersteht. Die Kapsel mit Text gibt es noch nicht, denn bisher bleibt kein solcher Knopf nach dem Erfolg stehen. |
| Eingabefeld | `RahmenFeld` (`Entwurf/EntwurfBausteine.swift`), `FormFeld` (`Konto/KontoBlaetter.swift`) | Kasten 58 hoch, Radius 14, `surf` mit Rand `rahmen`. Leer steht der Name groß (17, `muted`) in der Mitte. Beim Antippen gleitet er in 200 ms klein (12, `blueInk`) nach oben, der Rand wird `blue`, dazu ein Ring 3 in `blueSoft`; leer verlassen gleitet er zurück. Mit Inhalt steht er klein oben in `ink2`, vorbelegt sofort und ohne Bewegung. Der Kasten bleibt immer gleich hoch und wächst nur mit der Schriftgröße. Kein Platzhalter im Feld: Beispiele und „Freiwillig“ stehen als Hinweis (`.footnote`, `ink2`) darunter. Gesperrt: `chip` mit Schloss. „Bewegung reduzieren“: 120 ms überblenden statt gleiten. |
| Anmeldefeld | `AnmeldeFeld` (`Anmeldung/AnmeldeSeite.swift`) | Dasselbe Feld im Stil `.grau` (Fläche `chip`, 56 hoch, in Ruhe ohne Rand). Passwort mit Auge-Symbol (`muted`) zum Anzeigen; der Cursor bleibt dabei im Feld. |
| Mehrzeilig | `RahmenFeld(zeilen:)` | Dasselbe Feld, wächst mit dem Text. |
| Datum und Uhrzeit | `DatePicker` kompakt; als eigenes Feld `WaehlerFeld` (`Entwurf/EntwurfBausteine.swift`) | Zeile mit Etikett links, rechts eine graue Kapsel (`surf2`, Text `ink`) mit dem Wert in deutscher Schreibweise („18.11.2026“, „18:30“). Antippen öffnet Kalender bzw. Uhrzeit. Kein Freitext „TT.MM.JJJJ“. Wo ein eigenes Feld statt der Zeile steht (Sperren, Serie, Geburtsdatum), ist es ein Knopf und zeigt den Systemwähler in einem Popover mit „Fertig“: Kalender, Uhrzeit oder Räder. Keinen unsichtbaren `DatePicker` über ein Feld legen, er nimmt unter iOS 26 keine Tipps an (TCM-113). Web: eigenes Aussehen über dem nativen Feld. |
| Auswahl | `Picker(.menu)` | Zeile mit Etikett links, rechts der Wert in `muted` und ⌃⌄. Öffnet ein Menü. Zwei bis drei Werte: Segment. |
| Ja/Nein | `Toggle` | Schalter rechts in der Zeile, an `blue`. Keine eckigen Häkchen. Einfachauswahl in einer Liste: Zeilen mit blauem Haken rechts. |
| Suche | `.searchable`, `SuchEingabe` | Graue Fläche `surf2` mit Lupe, in Ruhe ohne Rand; in einem Blatt als Zeile der Gruppe. Der Platzhalter gleitet nicht, er blendet beim Antippen in 120 ms aus. |
| Feldfehler | `RahmenFeld(fehler:)` | Roter Rand und der Grund in `.footnote`/`redInk` unter dem Feld, bis er behoben ist. Keine rote Fläche. |
| Hinweis im Formular | `FormMeldung` | Zeile in der Gruppe mit Symbol: Warnsymbol in `redInk` bzw. Haken in `greenInk`. |
| Rückfrage | `confirmationDialog` | Aktionsblatt von unten mit der zerstörenden Aktion in `red` und „Abbrechen“. Web am Schreibtisch: kleines Blatt bzw. Dialog in derselben Form. Kein `window.confirm`, keine Material-`AlertDialog` mit Textknöpfen. |
| Blatt | `Buchungsblatt.swift`, `FormBlatt` | Von unten, gruppierte Liste darin (Inhalt in Gruppen, nicht frei auf dem Grund), Titel klein in der Mitte, Abbrechen oben links. Bestätigen: in Android und Web Haupt-Knopf unten, in iOS Haken oben rechts (Abschnitt 5). |
| Mengen-Stepper | `GetraenkeAnsicht.swift` | Ohne Menge ein gefülltes Plus in `blue`. Mit Menge eine `blueSoft`-Kapsel −/Zahl/+. |
| Datumskachel | `EventKarte.swift` | 46×50, Radius 10, Monatsband `blue` oben, Tag darunter. |
| Leer / Fehler / Laden | `Gruppenliste.swift` `FehlerZeile` | Leer: eine Zeile in `muted`. Fehler: Zeile mit Warnsymbol in `redInk` und „Erneut versuchen“. Laden: Kreisel ohne Gruppe. |
| Rückmeldung | Toast, `bestaetigung` (`Gruppenliste.swift`) | Kapsel unten über dem Inhalt: Grund `surf` mit Schatten (iOS: Material), Symbol und Text in `greenInk` bzw. `redInk`. Keine volle Farbfläche, kein ✕. |
| Navigation | System-`TabView` | Start, Plätze, Verein, Konto, Verwaltung (nur mit Rechten). Umriss-Symbole, Akzent `blue`. Android: Navigationsleiste von Material 3 im iOS-Look (kein Pillen-Indikator, Akzent `blue`). Web Telefon: Leiste unten, Web Schreibtisch: Seitenleiste. |

## 3. Belegungsraster

- 64 je Stunde, Kopf 38, Zeitspalte 48, Spalten mindestens 34, Blöcke Radius 5.
- Grund `surf2`, Rahmen `line`, Radius 24. Jetzt-Linie rot 1,5 mit Punkt.
- Passen nicht alle Plätze, wischt man waagerecht; der Kopf mit den Nummern bleibt stehen.
- Legende bricht um und zeigt alle Arten, auch „gesperrt“ und „vorbei“.

| Art | Fläche | Streifen links 3 / Rand | Zeichen |
|---|---|---|---|
| eigen | `goldSoft` | `gold` | „Du“ |
| belegt | `blueSoft` | – | – |
| sucht Mitspieler | `surf` | `blue`, gestrichelter Rand | Person mit Plus |
| Serie / Training | `surf3` | dunkler, grauer Streifen | – |
| gesperrt | schwach rot mit Schrägstrichen | – | – |
| ausgewählt | blau | abgerundeter Rand | Beginn |

## 4. Gliederung der Bildschirme

Reihenfolge der Abschnitte. Die Texte stehen in `docs/begriffe.md`.

- **Start:** großer Titel „Hallo, Vorname“, darunter Datum · TC Muckensturm
  1. Nächster Termin mit Uhrzeit und Mitspielern oder ein saisonales Vereinsbild
  2. „Platz buchen“ und „Getränk eintragen“ in fester Reihenfolge. Bis 90 Minuten nach Spielende ist die zweite Aktion hervorgehoben, sofern kein weiteres Spiel läuft.
  3. Jetzt frei (höchstens 3 Zeilen, „Alle N anzeigen“)
  4. Offene Spiele. Bei großer Schrift stehen Zeit, Spiel und Aktion untereinander.
  5. Demnächst im Verein
- **Plätze:** Titel mit Unterzeile „N Plätze · 08 bis 21 Uhr“ → Segment „Belegung | Meine & offene Spiele“ → Datumsleiste → Kontingent → Raster mit Legende oder Liste „Nur freie Zeiten“ → Buchen-Leiste unten.
  Spiele: Deine Termine, Offene Spiele.
- **Verein:** Segment „Getränke | Veranstaltungen | Arbeitsdienst“.
  - Getränke: Dein Monat (eine Zeile mit Summe, führt zu „Zuletzt“) → je Kategorie eine Gruppe mit Steppern → Korbleiste unten.
  - Veranstaltungen: Gruppen je Monat → „Vergangene Veranstaltungen“.
  - Arbeitsdienst mit bestätigten, fehlenden und geplanten Stunden → Kommende Einsätze → Geleistet.
- **Konto:** Profilzeile (Avatar 60, Name, Marken; führt zu „Persönlich“ und „Einstellungen“) → Abrechnung („Gesamt offen · N Posten“ mit Teilbeträgen je Einzugstermin oder Status, führt zu den Posten) → Arbeitsdienst (Stunden mit Balken) → Datenschutz, Impressum → Abmelden → Mitgliedschaft kündigen.
- **Verwaltung (App):** Segment „Plätze | Serien“ → Jetzt / Laufend → Hinweis aufs Web.

## 5. Entschiedene Abläufe

- **Übergänge im Vereinsalltag (22.12.2026)**
  Die gewählte Startzeit und das gewählte Spiel bleiben vom Start bis zum
  Ziel erhalten. Im Raster ändert sich nur der betroffene Platz. Auswahl
  und Häkchen benötigen etwa 180 bis 220 ms, das Freigeben bis zu 250 ms.
  Im Getränkekorb wechselt die Anzahl innerhalb von 140 ms, der Betrag ist
  sofort aktuell. „Jetzt eintragen“ lädt zuerst die Karte und bucht nur zu dem
  Betrag, der am Knopf stand. Fehlt die Bestätigung, nennt die App Sorte und
  Menge über der Leiste und bietet „Entnahmen ansehen“ an, nie „Erneut
  versuchen“: Ein zweiter Versuch kostete vielleicht doppelt. Der Hinweis geht
  erst, wenn man danach unter „Zuletzt“ eine neu geladene Liste gesehen hat. Der
  Korb behält nur abgelehnte und noch nicht gesendete Positionen. Die Monatszeile
  erscheint erst wieder, wenn die Entnahmen aktuell sind, und nie unter einem
  anderen Monat. Bricht „Rückgängig“ ab, steht da, was zurückgenommen ist und was
  nicht. Kommt beim Zurücknehmen keine Antwort, entscheidet die neu geladene Liste. Bleibt
  es offen, steht so lange keine Summe da. Die Leiste unten wächst nur bis zur ersten
  Bedienungshilfen-Schrift und nimmt höchstens zwei Drittel der Seite ein, sonst rollt sie.
  Nur bestätigte Arbeitsstunden bewegen den Balken (350 ms).
  Bei Veranstaltungen zeigt der Knopf Haken oder Grund (`VorgangSeite`). Kommt
  es anders als angekündigt, etwa Warteliste statt Zusage, geht das Blatt ohne
  Haken zu, und die Seite sagt es, bei der Warteliste mit Sanduhr. Ohne Antwort
  zählt, was neu geladen dasteht, aber nie der eigene alte Stand. Ist man beim
  Ändern inzwischen abgemeldet, geht das Blatt zu: Derselbe Knopf meldete sonst
  neu an. Bis die Seite neu geladen ist, steht statt der freien Plätze „…“ da. Beim
  Zurückkehren in die App wird ein Wartelistenplatz neu geprüft. Wer nachrückt,
  sieht die Zusage nach einem Wechsel von 300 ms.
  Nach dem Speichern steht der Haken am Knopf, dann schließt das
  Profilformular (seit 26.12.2026). Die Markierungen der neuen Nachrichten
  wechseln gemeinsam in 200 ms. Bei reduzierter Bewegung stehen die
  Endzustände sofort da.
- **Freischaltung und Vereinsbilder (22.12.2026)**
  Die freiwilligen Angaben haben einen eigenen Fortschritt. Wer sie später
  machen möchte, kommt direkt zum Start. Die Clubhausillustration und die
  Veranstaltungsbilder nutzen denselben einmaligen Lichtwechsel wie im Web.
  Listenbilder bleiben statisch. Eine Übersicht der Bildquellen und
  Einsatzorte steht in [Webdesign, Abschnitt 8](web.md#8-entschieden).

- **Bestätigen im Blatt:** In Android und im Web ein großer Haupt-Knopf unten,
  der sagt, was passiert („Platz 2 buchen“, „Speichern“), kein Haken oben
  rechts. iOS behält den Haken oben rechts. Abbrechen steht überall oben links.
- **Knöpfe:** Maßstab sind die System-Knöpfe der iOS-Bildschirme, nicht
  `Knoepfe.swift`. Systemschrift, drei Stufen (Haupt gefüllt, Zweit getönt
  ohne Rand, Leise als Text). Space Grotesk nur noch für „Buchen“.
  Beim Drücken tauchen sie ein ([`bewegung.md`](bewegung.md), Abschnitt 2), in
  iOS mit `.buttonStyle(.eintauchend(auf: <Grund>))` aus `Entwurf/KnopfBewegung.swift`.
  Zeilen, Karten, Verweise und Auswahl bleiben bei `.plain`.
- **Abschnittsköpfe:** Normale Schreibung wie in iOS, keine Versalien. Keine
  Kicker-Etiketten über Feldern; das Etikett steht in der Formularzeile.
- **Raster am Telefon:** Spalten mindestens 34 breit; passen nicht alle Plätze,
  wischt man waagerecht, Zeitspalte und Kopf bleiben stehen.
