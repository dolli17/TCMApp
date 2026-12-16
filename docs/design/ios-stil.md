# Design: iOS-Stil für alle Oberflächen

Stand 02.12.2026. Maßstab für iOS, Android und Web ist die iOS-App, wie sie seit
PR #146 („App im nativen Apple-Stil“) gebaut ist. Diese Datei beschreibt sie und
legt fest, wie Android und das Web am Telefon sie übernehmen. Für das Web am
Schreibtisch gilt `web.md`; Einstieg ist `README.md`.

Grundsatz: **gleiches Aussehen, gleiche Gliederung, Bedienung der Plattform.**
Android behält Zurück-Geste, Systemleisten und Rückmeldung beim Antippen. Das Web
behält am Schreibtisch die Seitenleiste. Abläufe (etwa wie eine Buchung bestätigt
wird) werden einzeln entschieden und in Abschnitt 6 nachgetragen; dort weicht
auch iOS vom heutigen Stand ab.

Farben kommen weiter aus `packages/ui/src/tokens.ts`. Was iOS heute als festen
Wert nutzt, wird Token, bevor Android und Web es übernehmen (Abschnitt 5).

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
(Entscheidung 02.12.2026, Abschnitt 6).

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
und Rand der Gruppen setzt das System. Gemessen am Foto `apps/ios/docs/konto-hell.png`
(402 pt breit): Rand 16, Eckradius etwa 25 (iOS rundet „continuous“, im Web und in
Android reicht ein normaler Radius).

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
| Knöpfe | System-Knöpfe mit `.buttonBorderShape(.capsule)`: `BreiterKnopf`, `LeiserVerweis` (`Anmeldung/AnmeldeSeite.swift`), Home, Veranstaltung, Mannschaft | Kapsel, Systemschrift 17/600 (`.headline`). Drei Stufen: **Haupt** gefüllt `blue`/`onBrand`, breit mindestens 50 hoch (`.borderedProminent`). **Zweit** getönte Fläche `blueSoft`/`blueInk` **ohne Rand** (`.bordered`). **Leise** nur Text in `blueInk`, 15/500, ohne Fläche (`LeiserVerweis`). Klein (in Zeilen, Rückfragen): 15/600, etwa 34 hoch. Gesperrt `surf3`/`muted`. Gefahr: als Haupt-Knopf `red`; sonst eine Zeile mit rotem Text in eigener Gruppe („Abmelden“, „Mitgliedschaft kündigen“). Keine weiße Pille mit Rand. In Listen lieber eine Zeile mit Text in `blueInk` als ein Knopf. `Knoepfe.swift` (Space Grotesk) gilt nur noch für „Buchen“. |
| Formularzeile | `FormFeld` (`Konto/KontoBlaetter.swift`) | Zeile in einer Gruppe wie in Kontakte: Etikett links in der Systemschrift (17, `ink`, mindestens 96 breit), Eingabe rechts ohne eigene Fläche und ohne Rand, Platzhalter `muted`. Bei großer Schrift Etikett über dem Feld. Kein Etikett in Versalien darüber, keine Pille. Web: Fokus zeigt weiter einen sichtbaren Ring (Barrierefreiheit), der Rand der Gruppe trägt den Kontrast. |
| Anmeldefeld | `AnmeldeFeld` (`Anmeldung/AnmeldeSeite.swift`) | Zeile in einer Gruppe, Beschriftung nur als Platzhalter. Passwort mit Auge-Symbol (`muted`) zum Anzeigen. |
| Mehrzeilig | `TextField(axis: .vertical)` | Zeile in der Gruppe, wächst mit dem Text. |
| Datum und Uhrzeit | `DatePicker` kompakt; als eigenes Feld `WaehlerFeld` (`Entwurf/EntwurfBausteine.swift`) | Zeile mit Etikett links, rechts eine graue Kapsel (`surf2`, Text `ink`) mit dem Wert in deutscher Schreibweise („18.11.2026“, „18:30“). Antippen öffnet Kalender bzw. Uhrzeit. Kein Freitext „TT.MM.JJJJ“. Wo ein eigenes Feld statt der Zeile steht (Sperren, Serie, Geburtsdatum), ist es ein Knopf und zeigt den Systemwähler in einem Popover mit „Fertig“: Kalender, Uhrzeit oder Räder. Keinen unsichtbaren `DatePicker` über ein Feld legen, er nimmt unter iOS 26 keine Tipps an (TCM-113). Web: eigenes Aussehen über dem nativen Feld. |
| Auswahl | `Picker(.menu)` | Zeile mit Etikett links, rechts der Wert in `muted` und ⌃⌄. Öffnet ein Menü. Zwei bis drei Werte: Segment. |
| Ja/Nein | `Toggle` | Schalter rechts in der Zeile, an `blue`. Keine eckigen Häkchen. Einfachauswahl in einer Liste: Zeilen mit blauem Haken rechts. |
| Suche | `.searchable`, Suchzeile im Buchungsblatt | Graue Fläche `surf2` ohne Rand mit Lupe; in einem Blatt als Zeile der Gruppe. |
| Feldfehler | `FormFeld` | Roter Text `.footnote` in `redInk` unter der Zeile. Kein roter Rand, keine rote Fläche. |
| Hinweis im Formular | `FormMeldung`, `AnmeldeHinweis` | Zeile in der Gruppe mit Symbol: Warnsymbol in `redInk` bzw. Haken in `greenInk`. |
| Rückfrage | `confirmationDialog` | Aktionsblatt von unten mit der zerstörenden Aktion in `red` und „Abbrechen“. Web am Schreibtisch: kleines Blatt bzw. Dialog in derselben Form. Kein `window.confirm`, keine Material-`AlertDialog` mit Textknöpfen. |
| Blatt | `Buchungsblatt.swift`, `FormBlatt` | Von unten, gruppierte Liste darin (Inhalt in Gruppen, nicht frei auf dem Grund), Titel klein in der Mitte, Abbrechen oben links. Bestätigen: in Android und Web Haupt-Knopf unten, in iOS Haken oben rechts (Abschnitt 6). |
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
| eigen | `gold` 32 % | `gold` | „Du“ |
| belegt | `blueSoft` | `blue` 55 % | – |
| sucht Mitspieler | `blueSoft` | `blue`, gestrichelter Rand | „+“ |
| Serie / Training | `surf3` | `ink2` 60 % | – |
| gesperrt | `surf3`, Schrägstriche | `rahmen` | – |

## 4. Gliederung der Bildschirme

Reihenfolge der Abschnitte. Die Texte stehen in `docs/begriffe.md`.

- **Start:** großer Titel „Hallo, Vorname“, darunter Datum · TC Muckensturm
  1. Heute: nächster Termin oder „Noch nichts geplant“
  2. Zwei Knöpfe „Platz buchen“, „Getränk“
  3. Jetzt frei (höchstens 3 Zeilen, „Alle N anzeigen“)
  4. Offene Spiele
  5. Demnächst im Verein
- **Plätze:** Titel mit Unterzeile „N Plätze · 08 bis 21 Uhr“ → Segment „Belegung | Meine & offene Spiele“ → Datumsleiste → Kontingent → Legende → Raster → Buchen-Leiste unten.
  Spiele: Deine Termine, Offene Spiele.
- **Verein:** Segment „Getränke | Veranstaltungen | Arbeitsdienst“.
  - Getränke: Dein Monat (eine Zeile mit Summe, führt zu „Zuletzt“) → je Kategorie eine Gruppe mit Steppern → Korbleiste unten.
  - Veranstaltungen: Gruppen je Monat → „Vergangene Veranstaltungen“.
  - Arbeitsdienst: Dein Stand → Kommende Einsätze → Geleistet.
- **Konto:** Profilzeile (Avatar 60, Name, Marken; führt zu „Persönlich“ und „Einstellungen“) → Abrechnung (eine Zeile „Offen · N Posten“, führt zu den Posten) → Arbeitsdienst (Stunden mit Balken) → Datenschutz, Impressum → Abmelden → Mitgliedschaft kündigen.
- **Verwaltung (App):** Segment „Plätze | Serien“ → Jetzt / Laufend → Hinweis aufs Web.

### Nur im Web

> Maßgeblich für das Web ist jetzt `web.md`. Der Abschnitt bleibt als Hintergrund.

> **Abgelöst für das Web am Schreibtisch (Dezember 2026):** Seiten der
> Mitglieder und die Verwaltung folgen dem Board „TCM Web – neues Design“
> (Seitenleiste mit Unterpunkten, Tabellen mit Seitenblatt, Einstellungen als
> eigene Seiten). Seit dem 07.12.2026 auch der Kiosk: hell wie die übrigen
> Seiten (Kacheln und Kasse als weiße Karten mit Rand). Was unten steht, gilt
> weiter für das Web am Telefon, das sich nach iOS richtet.

Verwaltung am Schreibtisch und Kiosk gibt es in der App nicht. Sie übernehmen die
Bausteine aus Abschnitt 2:

- **Verwaltung:** großer Titel, gruppierte Listen statt Karten, Segment statt
  Reiter, Tabellen als Gruppe mit Zeilen. Breite Inhalte (Tabellen, Raster)
  dürfen die volle Breite nutzen, Listen höchstens 720.
- **Kiosk:** dreispaltig, Kacheln und Knöpfe in den Formen von Abschnitt 2.
  Bis Dezember 2026 immer dunkel, jetzt im hellen neuen Design.
- **Schreibtisch allgemein:** Seitenleiste wie die Seitenleiste von iPadOS
  (gruppierte Liste auf dem Grund), Inhalt mittig mit höchstens 720 Breite,
  wo es nur Listen sind.

## 5. Neue Tokens

iOS nutzt diese Werte heute fest im Code. Sie kommen nach `tokens.ts`, iOS
liest sie danach ebenfalls aus `Tokens.swift`.

| Wert | Heute in iOS | Token (Vorschlag) |
|---|---|---|
| Grund hell `surf3` 50 % über `bg` | `Gruppenliste.swift` | Farbe `gruppenGrund` (hell/dunkel) |
| Radius Gruppe 25 (gemessen), Symbol-Kachel 7, Datumskachel 10, Rasterblock 5 | fest bzw. System | `radius.gruppe`, `radius.kachel`, `radius.block` |
| Abstand zwischen Gruppen 20, Rand 16 (gemessen) | fest bzw. System | `abstand.gruppe`, `abstand.gruppenRand` |
| Zeilenhöhe mindestens 44 | System | `groesse.zeile` |
| Schriftgrößen der Textstile | System | `schrift.rolle.*` (nur für Android und Web; iOS bleibt bei den Textstilen) |
| Schatten `black` 12–25 % | fest | bestehende `schatten`-Tokens |

`schrift.groesse.seitentitel` und `hero` nutzt iOS nicht mehr; sie fallen weg,
sobald Android und Web umgestellt sind.

## 6. Entschiedene Abläufe

- **Bestätigen im Blatt (28.11.2026, geändert 02.12.2026):** In Android und im
  Web ein großer Haupt-Knopf unten, der sagt, was passiert („Platz 2 buchen“,
  „Speichern“), kein Haken oben rechts. iOS behält den Haken oben rechts, wie
  es heute gebaut ist. Abbrechen steht überall oben links.
- **Knöpfe (02.12.2026):** Maßstab sind die System-Knöpfe der iOS-Bildschirme,
  nicht `Knoepfe.swift`. Systemschrift, drei Stufen (Haupt gefüllt, Zweit
  getönt ohne Rand, Leise als Text). Space Grotesk nur noch für „Buchen“.
- **Abschnittsköpfe (02.12.2026):** normale Schreibung wie in iOS, keine
  Versalien. Gilt auch für Kicker-Etiketten über Feldern: die gibt es nicht mehr,
  das Etikett steht in der Formularzeile.
- **Raster am Telefon (28.11.2026):** Spalten mindestens 34 breit; passen nicht
  alle Plätze, wischt man waagerecht, Zeitspalte und Kopf bleiben stehen.

## 7. Bildschirmfotos zum Vergleich

- iOS: UI-Tests mit `TEST_RUNNER_TCM_SCREENSHOTS`, siehe `apps/ios/README.md`.
- Android: `./gradlew :app:recordRoborazziLokalDebug`, Bilder in `apps/android/docs`.
- Web: keine festen Fotos (siehe `web.md`, Abschnitt 7). Jeder PR legt Fotos vom Telefon und vom
  Schreibtisch, hell und dunkel, in die PR-Beschreibung.
