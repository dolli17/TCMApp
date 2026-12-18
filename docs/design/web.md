# Design: das Web

Stand 17.12.2026. Gilt für alle Seiten von `apps/web`. Am Telefon
richten sich Gliederung und Bedienung nach der iOS-App (`ios-stil.md`), das
Aussehen nach dieser Datei. Einstieg und Abgrenzung: `README.md`.

## 1. Grundsätze

- **Hell und ruhig.** Grund `bg` (weiß bzw. im Dunkeln fast schwarz), Inhalte in
  Karten `surf` mit einer feinen Linie `line`, ohne Schatten. Radius 20 bis 24
  für Karten und Gruppen, Kapseln für Knöpfe, Marken und Reiter.
- **Vereinsblau ist der einzige Akzent.** `blue` für die eine Hauptaktion einer
  Seite, `blueSoft`/`blueInk` für Ausgewähltes, Zweites und Hinweise.
  **Gelb (`gold`) heißt „das ist deins“** (eigenes Spiel, eigene Anmeldung) und
  ist nie Knopf, Auswahl oder Schmuck. Rot nur für Fehler, Rückläufer und
  zerstörende Aktionen, Grün nur für Erledigtes.
- **Zwei Schriften.** Space Grotesk (`--font-display`) für Titel, Abschnittsköpfe
  und große Zahlen; DM Sans (`--font-text`) für alles andere, auch für Knöpfe und
  Feldbeschriftungen. Keine Versalien außer im kleinen Kicker über dem Titel.
- **Eine Aktion vorn.** Je Seite oder Blatt höchstens ein Hauptknopf. Alles
  andere ist Zweitknopf, leiser Verweis oder steht im Blatt der Zeile.
- **Bearbeiten im Blatt.** Seiten zeigen; geändert wird in einem Blatt (Dialog),
  das ein Knopf oder ein Klick auf die Zeile öffnet. Ausnahmen: Einstellungen
  und Assistenten, die selbst Formulare sind.
- **Werte nur aus Tokens.** Farben, Schriften, Radien und Abstände kommen aus
  `packages/ui/src/tokens.ts` (im CSS als `var(--…)`). Ein fehlender Wert wird
  Token, bevor er benutzt wird, und dann auch in iOS und Android verfügbar.
- **Texte nach `docs/begriffe.md`.** Kurze Sätze, Du-Form, Datum deutsch
  („18.11.2026“, „18:30“).

## 2. Rahmen

- **Schreibtisch (ab 768 px):** Seitenleiste links, 248 breit, oben das
  Vereinslogo als Link zur Startseite (im Dunkeln die weiße Fassung).
  Mitglieder sehen fünf Einträge (Start, Plätze, Verein, Konto, Verwaltung mit
  Rechten). In `/admin` zeigt sie nur die Bereiche der Verwaltung mit
  Unterpunkten, oben „Zur App“, unten abgesetzt „Einstellungen“ und wer
  angemeldet ist (`components/Navigation.tsx`).
- **Telefon:** Leiste unten wie die Tab-Leiste in iOS.
- **Glocke** als runder Knopf oben rechts in der Zeile des Titels, Zahl als
  blaue Kapsel.
- **Verwaltung am Telefon:** unter 1024 px steht statt der Verwaltung ein
  Hinweis. Ausgenommen sind die Plätze (Belegung, Sperren), damit der Platzwart
  auf der Anlage arbeiten kann (`.ueberall` in `VerwaltungRahmen`). Das ist nur
  Darstellung; die Rechte prüft die Datenbank.
- **Einstellungen** sind ein eigener Bereich mit zweiter Spalte
  (`EinstellungenNav`), Gruppen Verein, Plätze, Geld, Kommunikation, System
  (`EINSTELLUNGEN` in `EinstellungenNav.tsx`). „Thekengeräte“ steht unter
  Verein direkt nach „Rollen & Zugang“, weil es um Zugänge geht.
- **Kein `loading.tsx`.** Es macht jeden Prefetch zum vollen Render des Layouts.

## 3. Bausteine

Erst nachsehen, ob es den Baustein gibt. Komponenten liegen in
`apps/web/src/components`.

| Baustein | Komponente / Klasse | Wann |
|---|---|---|
| Seite im neuen Design | äußeres Element mit Klasse `neu` (Verwaltung: kommt über `VerwaltungRahmen`) | jede Seite. Ohne `neu` greifen alte Regeln. |
| Großer Titel | `h1.pagetitle` | 34, am Schreibtisch 44, in der Verwaltung 36. Darüber höchstens `.kicker-datum`. |
| Kopf der Verwaltung | `VerwaltungsKopf` | Titel, Unterzeile, rechts die Aktionen; mit `zurueck` für Unterseiten |
| Abschnittskopf | `.abschnitt-kopf` mit `h2` und `.kopf-verweis` | Titel 20/22 links, blauer Verweis rechts („Alle anzeigen“) |
| Karte / Gruppe | `.karte`, `.liste-gruppe`, `.gruppe` | Inhalt auf weißer Fläche mit Rand |
| Listenzeile | `Listenzeile` in `.liste-gruppe`, `Gruppenkopf` | Liste von Dingen, die ganze Zeile ist das Ziel |
| Tabelle | `<table>` in `.verwaltung-rahmen.neu` | viele Zeilen mit Spalten; Kopf 12 `muted`, Zeilen 14 |
| Detail rechts | `<aside>` neben der Tabelle, Vorbild `ForderungsTabelle` (`.fz-detail`) | Klick auf eine Zeile zeigt Stand und Aktionen, ohne die Seite zu verlassen |
| Reiter | `BereichSegmente` (graue Schiene, weiße Kapsel) | Bereiche einer Seite, z. B. Finanzen |
| Ansichten / Filter | `.ansichten` (Kapseln mit Zahl, gewählt in `ink`), `.filter-menue`, `.suchfeld` | Vorbild Mitgliederliste |
| Kennzahlen | `.kennzahlen` mit `.kennzahl` | Summen oben auf einer Übersicht, Zahl in Space Grotesk 32 |
| Marke | `.statusmarke` mit `gelb`/`blau`/`rot`/`gruen`/`grau` | Stand einer Sache. Farben wie in `begriffe.md` |
| Datumskachel | `.datums-kachel` (`.gross`) | Termine, Veranstaltungen, nächster Einzug |
| Knopf | `.knopf` mit `haupt`, `klein`, `gefahr`, `gross`, `block` (`knoepfe-felder.css`) | Haupt blau gefüllt, Zweit weiß mit Rand, Klein grau getönt; alle Kapseln 15/600 |
| Knopf mit Laden und Erfolg | `KnopfInhalt` | jeder Knopf, der etwas speichert |
| Blatt | `FensterKnopf` + `BlattKopf`, Klasse `blatt-neu kasten-felder` | Anlegen und Bearbeiten. Titel groß links, rundes ✕ rechts, Hauptknopf unten, der sagt, was passiert („Speichern“, „Platz 2 buchen“) |
| Rückfrage | `Rueckfrage`, `VerwerfenFrage` | vor Zerstörendem. Nie `window.confirm` |
| Formularfelder | Kästen: `.kasten-felder .formraster`, je Feld ein Kasten, `halb` für zwei nebeneinander (`kasten-felder.css`) | jedes Formular, im Blatt und auf der Seite. Beschriftung klein oben im Kasten, blauer Ring beim Tippen |
| Datum und Zeit | `KapselFeld` | statt eines nackten `type="date"`/`"time"`. `datetime-local` zeigt wie iOS zwei Kapseln, Datum und Uhrzeit, jede mit eigenem Feld (Safari wählt sonst keine Uhrzeit, TCM-90) |
| Ja/Nein | `label.schalter > input[type=checkbox]` | Schalter, auch für Einwilligungen; keine eckigen Häkchen |
| Rückmeldung | `meldungZeigen` (Toast über `ToastOrt`); im Blatt `Rueckmeldung` inline | nach jeder Aktion; kein Banner über der Seite |
| Leer / Fehler | `Leerzustand`, `Fehlerzustand` | ein Satz und, wenn es eine gibt, die eine Handlung, die weiterführt |
| Öffentliche Seite | `AnmeldeBuehne` mit `karte` (`breit` für Formulare) | Anmelden, Passwort, Antrag, Kein Zugang |
| Rechtstext | `Rechtsseite` | Satzung, Beitragsordnung, Datenschutz, Impressum |
| Familie (Konto) | Gruppe „Familie“ auf `/konto` (`.familie-kuerzel`, `.mein-konto`) | nur wenn ein Konto für mehr als eine Person handelt oder zahlt: je Person eine Zeile mit Kürzel, sie führt auf `/konto/familie/<id>` (Anmeldung offen: auf deren Onboarding). Wer nur zahlt, trägt „Nur Abrechnung“. Oben auf der Seite der Person „‹ Mein Konto“ und „Konto von Kai“; dort kein „Abmelden“ |
| Kündigen und Löschen | `KuendigungKarte`, `KontoLoeschenKarte` (`KontoloeschungFormular.tsx`) | `/konto/loeschen`: oben die Kündigung mit ihrem Stand, darunter das Löschen mit dem, was dagegen steht (Sätze der Datenbank). Rückfrage auf der Seite, Knopf `gefahr-leise` |
| Antrag aus dem Konto | `AntragAusKonto` (`Antragsformular.tsx`) | `/antrag` angemeldet: Schalter je Person („Ich werde Mitglied“, Kinder), weitere Kinder als Kästen. Wer schon Mitglied ist und keine Kinder zur Auswahl hat, startet über „Kind hinzufügen“ im `Leerzustand`. Ohne Anmeldung steht der Weg ins Konto vor dem Gastformular |
| Wieder aufnehmen | `WiederAufnehmen` | Akte eines Ausgetretenen, rechts eine Karte „Ausgetreten“ mit dem Knopf. Blatt mit Beginn (Kapsel), Beitragsart (Kasten) und Zahler (`Personensuche`, vorbelegt mit dem bisherigen Zahler) |
| Zugang pausieren | `ZugangPausieren` | Konto › Einstellungen bei gewähltem Kind: ein Schalter in `.einwilligungs-karten`, wirkt sofort, Toast als Rückmeldung |
| Antrag zurückziehen | `AntragZurueckziehen` | `/antrag` unter dem eigenen offenen Antrag: `gefahr-link`, danach `Rueckfrage` |
| Monatslauf jetzt starten | `MonatslaufStarten` | Getränkemonate, im Kopf als leiser Knopf, mit `Rueckfrage`; Notweg, kein Hauptknopf |
| Buchen für | `FuerWahl` in `BuchungsFenster.tsx` (`.fuer-wahl`, Kapseln `wahl-kapsel`) | im Buchungsblatt über „Beginn“, wenn man für mehr als sich selbst buchen kann; dieselbe Wahl als „Mitspielen für“ beim offenen Spiel, in „Offene Spiele“ als Knöpfe je Person (`.mitspielen-fuer`). „Ich“ zuerst und vorgewählt; ist das Kontingent der gewählten Person aus, steht es als Fußnote darunter |
| Für (Seite) | `FuerZeile` (`.fuer-zeile`, `.fuer-kapsel`) | oben auf Getränke, Veranstaltungen, Arbeitsdienst und im Detail einer Veranstaltung („Anmelden für“): Kapseln „Ich“ und die vertretenen Personen als Links mit `?fuer=`. Erst ab zwei Personen; ohne Parameter die erste (man selbst, wenn möglich). Bei den Getränken nur Personen mit Mitgliedschaft |
| Termin einer anderen Person | `TerminLink`, `.termin-fuer` | Start: Termine des Kreises. Ein Termin eines Vertretenen trägt den Vornamen als Kapsel über der Zeit (Veranstaltungen: „Kai: Angemeldet“); der Link nimmt die Person mit (`?fuer=` unter `/verein`), Plätze zeigen das Spiel ohnehin für sie |
| Herz-Kapsel | `HerzKapsel` (`.herz-kapsel`) | Stimme für eine Idee (`/konto/ideen`): Kapsel mit Herz und Zahl, Tippziel mindestens 44. Nicht abgestimmt Fläche `chip`, Herz als Umriss, Zahl `ink`; abgestimmt `blueSoft`, Herz gefüllt `blue`, Zahl `blueInk`. Nie Rot. Ein `button` mit `aria-pressed`, der Name nennt Idee und Zahl. Beim Geben springt das Herz (1 → 1,3 → 1, rund 300 ms), beim Zurücknehmen schrumpft es kurz (`bewegung.css`). Die Stimme wechselt sofort; solange die Antwort aussteht, fällt ein weiterer Tipp still weg (wie in den Apps). Lehnt die Datenbank ab oder fehlt die Verbindung, springt die Kapsel zurück und der Toast sagt es. In der Tabelle der Verwaltung nur Herz und Zahl ohne Kapsel |
| Ideen | `IdeenListe` (`.idee-karte`), `RueckmeldungBlatt` | Karte je Idee wie „Offene Spiele“: Titel, ganze Beschreibung, unten links Datum oder „Deine Idee“ mit gelbem Strich, rechts die Herz-Kapsel. Segment „Beliebt \| Neu“ als Links (`?sortierung=neu`). Das Blatt „Idee vorschlagen“/„Fehler melden“ hat oben das Segment „Idee \| Fehler“ (`.segtoggle` mit `aria-pressed`), Titel und Hauptknopf folgen ihm. Im Konto die Gruppe „App“, nur im eigenen Konto |
| Kind wartet aufs Elternteil | `OnboardingWartet` (`.onboarding-wartet`) | `/onboarding` statt der Schritte, wenn ein minderjähriges Kind sein eigenes Onboarding offen hat (`wartetAufElternteil` in `@tcm/core`, TCM-111): Leiste des Assistenten ohne Fortschritt, rechts „Abmelden“; Kicker „Konto einrichten“, Titel „Dein Elternteil richtet dein Konto ein.“, ein Satz, Hauptknopf „Noch einmal prüfen“. Ist das Elternteil fertig, leitet die Seite in die App, sonst steht darunter leise „Dein Konto ist noch nicht eingerichtet.“ |
| Regel als Satz | `BuchungsRegeln` (`.regeln-karte .satz`, Ja/Nein als `.satz-schalter`) | Regeln fürs Buchen: je Regel ein Satz mit dem Feld darin, darunter klein Bezeichnung und Erklärung. Ein Ja/Nein ist ein ganzer Satz mit dem Schalter rechts („Mitglieder sehen in der Belegung, wer einen Platz gebucht hat.“). Rechts zeigt „So sieht es ein Mitglied“ die Wirkung, bei den Namen eine fremde Buchung als Kachel (`.vorschau-beleg`) |
| Buchung ohne Namen | `namenVerborgen`, `NAMEN_VERBORGEN_TEXT` aus `@tcm/core` | Belegung, wenn die Namen ausgeschaltet sind (TCM-120): Kachel grau wie „belegt“, Text „Gebucht“, vorgelesen mit Zeit und Art. Nur Anzeige, kein Knopf; im Buchungsblatt „Gebucht“ statt des Namens |
| Karte „Offen“ ohne Mandat | `MandatFehlt` in `.konto-geld.ohne-mandat` | `/konto` und `/konto/abrechnung`, wenn etwas offen ist und das Mandat fehlt (`ohneMandatHinweis`, TCM-123): ganze Karte `--red`, der Satz aus `mandatHinweis` und, wenn die Person es selbst kann, der weiße Knopf „Mandat hinzufügen“ zum Blatt |
| Mandat hinzufügen und wechseln | `MandatBlatt`, Felder `MandatFelder` mit `useMandatEingabe` | `/konto/bank` (`?mandat=neu` öffnet es gleich). Dieselben Felder wie im Onboarding; darüber, was sich ändert |
| Bewegung | `Bewegung`, `bewegung.css` | Blätter fahren ein, Listen blenden ein; `prefers-reduced-motion` schaltet ab |

### Gemeinsame Maße und Bedienung

- Der Seitenkopf reserviert rechts einmal `--glocken-platz` (48 px Glocke
  plus 12 px Abstand, ab 768 px plus 16 px). Stehen die Reiter darunter,
  reserviert nur `.kopf-text` den Platz. In der Verwaltung ab 1024 px
  entfallen Glocke und Abstand zusammen. Links steht der `ZurueckKnopf`
  in `.titel-mit-zurueck` mit 12 px Abstand. Lange Titel dürfen umbrechen.
- Am Telefon sind Rückweg, einzelne Segmente und Abschnittslinks mindestens
  44 px hoch (`--size-zeile`). Der Rückweg und kurze Abschnittslinks wie
  „Alle“ sind auch mindestens 44 px breit. Fokus am einzelnen Ziel zeigen.
- Kästen bekommen den Feldrand `--rahmen`, beim Bearbeiten einen blauen Ring.
  Für Ja/Nein das ganze Label anklickbar machen. Die Spur des Schalters ist
  aus `--rahmen`, an `--blue`, der Knauf `--on-brand`. Der Tastaturfokus
  bleibt auf dem Schalter sichtbar.
- `KapselFeld` zeigt Datum und Zeit deutsch. Bei `datetime-local` bekommt
  die Uhrzeit ein eigenes `zeitLabel` (etwa „Uhrzeit Beginn“). Beim Bearbeiten
  bleibt das native Zeitfeld für Safari sichtbar, mit Platz für AM/PM bei
  englischer Systemsprache. Im Ruhezustand steht dort wieder „18:30“.
  Bei wenig Platz rutscht die Uhrzeit vollständig unter das Datum.

## 4. Seitentypen

Je Typ gibt es eine Seite, die als Vorbild gilt. Eine neue Seite derselben Art
wird nach dem Vorbild gebaut.

| Typ | Vorbild | Aufbau |
|---|---|---|
| Mitgliederseite | Start `app/page.tsx` | `neu`, Kicker mit Datum, großer Titel, dann Abschnitte mit `.abschnitt-kopf`. Am Schreibtisch zwei Spalten, wo es passt (Konto, Verein) |
| Übersicht der Verwaltung | `/admin/finanzen` | `VerwaltungsKopf`, Reiter, Band oder Kennzahlen oben, darunter die Tabelle |
| Tabelle mit Detail | `/admin/finanzen` (Forderungen), `/admin/arbeitsdienst` | Filter über der Tabelle, Klick auf die Zeile öffnet das Detail rechts, Stapelaktionen in einer Leiste |
| Einfache Liste | `/admin/mitglieder/antraege` | Kopf mit Unterzeile, eine Karte mit Kopfzeile und Zeilen als Links |
| Einzelnes Ding | `/admin/mitglieder/[id]` | Rückweg im Kopf, Abschnitte als Karten, Bearbeiten im Blatt |
| Einstellungen | `/admin/einstellungen/buchen` | `EinstellungsSeite` bzw. Karten mit Feld rechts, ein Knopf speichert nur Geändertes; rechts eine Vorschau, wo sie hilft |
| Formular im Blatt | Mitglied anlegen (`MitgliedAnlegenFenster`) | `FensterKnopf`, `BlattKopf`, Kästen, Hauptknopf unten |
| Öffentliche Seite | `/login`, `/antrag` | `AnmeldeBuehne karte`, Logo oben, Titel, Kästen, breiter Hauptknopf, leise Verweise unten |
| Assistent | `/onboarding` (`OnboardingAssistent`) | Leiste mit Zurück und Schritten, Kicker „Schritt n von m“, Titel, Kästen, Hauptknopf unten (am Telefon klebend). Vorlage ist der Assistent der iOS-App |
| Kiosk | `/kiosk` (`KioskOberflaeche`) | Ab 1024 px drei Spalten, darunter dieselben Schritte einzeln (Person, Getränke, Kasse). „Person ändern“ und „Getränke ändern“ behalten den Korb, „Von vorn“ leert ihn. Name blau hinterlegt, Gesamtbetrag groß, Hinweis auf weitere Getränke neben „Was?“, Tippziele mindestens 52 px. |

## 5. Telefon

- Keine eigenen Entwürfe. Die Seite folgt dem passenden iOS-Bildschirm:
  Reihenfolge der Abschnitte (`ios-stil.md`, Abschnitt 4), Blätter von unten,
  Hauptknopf unten im Blatt, Leiste unten.
- Spalten fallen untereinander, Tabellen werden zu Listen oder wischen
  waagerecht, das Detail rechts wird zum Blatt.
- Tippziele mindestens 44, Text mindestens 15.

## 6. CSS: wohin neue Regeln gehören

Die Dateien laden in dieser Reihenfolge (`app/layout.tsx`): `globals.css`,
`ios-stil*.css`, `neues-design.css`, `knoepfe-felder.css`, `kasten-felder.css`,
`neue-seiten.css`, `bewegung.css`. Spätere gewinnen.

| Regel für | Datei |
|---|---|
| Rahmen, Mitgliederseiten, Verwaltung, Einstellungen (je Seite ein Abschnitt, Kommentar mit dem Namen der Seite) | `neues-design.css` |
| Knöpfe, Eingabefelder, Schalter | `knoepfe-felder.css` |
| Formulare als Kästen, Blätter | `kasten-felder.css` |
| Öffentliche Seiten, Rechtstexte, Onboarding, einzelne neue Verwaltungsseiten | `neue-seiten.css` |
| Kiosk | `ios-stil-kiosk.css` (Abschnitt „Neues Design“) |
| Bewegung | `bewegung.css` |

**Nicht** in `globals.css` und den übrigen `ios-stil*.css` erweitern: Das sind
ältere Schichten, die später entfernt werden. Wer dort eine Regel ändern muss,
überschreibt sie in der passenden Datei oben. Regeln gelten nur unter der
Klasse ihrer Seite (`.neu`, `.verwaltung-rahmen.neu`, `.kasten-felder` …), nie
global auf Elemente.

## 7. Fertig heißt (zusätzlich zu `AGENTS.md`)

1. Die Seite trägt `neu` und nutzt die Bausteine aus Abschnitt 3; es gibt keinen
   zweiten Baustein für dasselbe.
2. Angesehen bei 1280 und 390 px Breite, hell und dunkel
   (`node apps/web/scripts/fotos.mjs --wer admin /pfad`). Nichts ragt seitlich
   heraus, nichts bricht mitten im Wort um.
3. Barrierefreiheit: `e2e/barrierefreiheit.spec.ts` (axe) ohne schwere
   Verstöße, Kontrast mindestens 4,5:1, Tippziele mindestens 44, Icon-Knöpfe mit
   `aria-label`, Fokus sichtbar.
4. Ein E2E-Test hält das Aussehen fest (Schrift des Titels, Rand der Karte,
   Kästen statt Zeilen). Die Tests heißen aus der Zeit davor noch
   `*-ios-stil.spec.ts`; neue Prüfungen kommen in den passenden.
5. Fotos vom Schreibtisch und vom Telefon in der PR-Beschreibung.

## 8. Entschieden

- **17.12.2026 (Öffentliche Seiten):** Bei Anmeldung und Passwort-Hilfe
  bleibt der deutsche Hinweis am ersten ungültigen Feld lesbar. Das Feld
  bekommt den Fokus und verweist mit `aria-describedby` auf den Hinweis.
  Die vier Rechtstexte sind bei 390 px in zwei Reihen erreichbar, damit
  der aktive Reiter auch beim direkten Aufruf sichtbar ist.

- **04.12.2026:** Das Web am Telefon folgt der iOS-App; es gibt keine eigenen
  Entwürfe für schmale Bildschirme.
- **06.12.2026:** Verwaltung am Telefon gesperrt außer Plätze.
- **07.12.2026:** Der Kiosk ist hell wie die übrigen Seiten, nicht mehr immer
  dunkel.
- **07.12.2026:** Einwilligungen im Onboarding sind Schalter wie in iOS.
- **10.12.2026:** „Thekengeräte“ steht in den Einstellungen unter „Verein“
  nach „Rollen & Zugang“, nicht unter „System“ (#249).
- **10.12.2026:** Kündigen und Konto löschen teilen sich eine Seite; der Eintrag im Konto
  heißt nach dem Stand der Mitgliedschaft.
- **17.12.2026 (Anträge):** Bei weniger als 780 px Inhaltsbreite stehen
  Liste, Akte und Entscheidung untereinander. Ab 780 px steht die Liste
  links neben Akte und Entscheidung. Ab 1140 px stehen alle drei nebeneinander.
  So bleiben der Akte mindestens 500 px, auch neben der Verwaltungsnavigation.
- **10.12.2026 (Umbau W4):** In den Anträgen wird je Person entschieden: rechts
  steht für jede offene Person ein eigener Block „Aufnehmen“ mit Ablehnen,
  darunter „Ganzer Antrag ist Spam“. Die Liste links führt per Link
  (`?antrag=…`), nicht per Zustand. Die Gefahrenzone der Akte heißt „Konto
  löschen“ und hat nur noch diesen einen Weg, mit getipptem Nachnamen als
  Rückfrage; Archivieren gibt es nicht mehr.
- **17.12.2026 (Platzverwaltung):** Bei bis zu 860 px Listenbreite steht
  jede Serie in mehreren Zeilen mit „Bearbeiten“ rechts oben. „Neue Serie“
  öffnet unter 1024 px ein modales Blatt, darüber das Seitenblatt. Datum
  und Zeit nutzen `KapselFeld` mit dem bisherigen Halbstundenraster.
  Schmale Platzköpfe zeigen die freien Stunden als „13,5h“, „×“ bedeutet
  ganztägig gesperrt. Die Legende erklärt beide Zeichen. Unter 560 px
  stehen die Aktionen einer Sperrung unter dem Text und dürfen umbrechen.
- **17.12.2026 (Verwaltung):** Dringende Aufgaben stehen im Eingang zuerst.
  In der Akte führen kurze Links oben zu Telefon, Geld und Zugang. Die
  Verlaufsreiter dürfen umbrechen. Bei bis zu 650 px Tabellenbreite im
  Arbeitsdienst stehen Name, Beitragsart und Stunden untereinander, damit
  das Detail neben der Liste sichtbar bleibt.
- **10.12.2026:** Beim Arbeitseinsatz steht in der Teilnehmerliste neben dem
  Haken „da“ ein kleines Zahlfeld für die Stunden (`.tn-da .klein-zahl`),
  vorbelegt mit den Stunden des Einsatzes bzw. den bestätigten. Geänderte
  bestätigte Stunden sichert ein kleiner Knopf „Sichern“ in der Zeile.
- **17.12.2026 (Start und Plätze)** Die beiden Schnellaktionen stehen gleichwertig
  nebeneinander. „Jetzt frei“ zeigt eine wischbare Reihe mit Randverläufen.
  Passt erst später eine Buchung, nennt Start die nächste Lücke im Tagesplan.
  Ist der Tag voll, führt „Morgen ansehen“ zur Belegung, sofern der Vorlauf reicht.
  Im Mitgliederbereich scrollt nur das Zeitraster beim Aufrufen von heute zur
  Uhrzeit. Der Fokus bleibt stehen. Platznummern und Zeitspalte bleiben beim
  Scrollen sichtbar. Ab 768 px nutzt der Plan die Resthöhe unter dem Kopf.
  Ab 1024 px mit präzisem Zeiger ist eine Stunde je nach Platz 44 bis 56 px
  hoch, bei engem Zeitraster mindestens 24 px je Start. Auf Touchgeräten
  bleiben je Start mindestens 44 × 44 px. Die gemeinsame Schließzeit steht
  einmal unter dem Titel. Vergangene Zeiten sind mit 7 % Textfarbe hinterlegt,
  damit sie den Plan abends optisch weniger dominieren. Eine gepunktete Kontur
  unterscheidet „vorbei“ von „frei“ in der Legende. Das seitliche Buchungsblatt
  scrollt innerhalb der verfügbaren Höhe neben dem Raster. Die Verwaltung
  behält ihr eigenes Raster. Gold kennzeichnet eigene Termine, offene Spiele
  nennen Tag und Zeitspanne.

- **13.12.2026:** Auf den Plätzen gibt es keinen Umschalter mehr. Für wen
  gebucht wird, wählt das Buchungsblatt („Buchen für“, vorgewählt „Ich“);
  Spiele der Kinder stehen in Belegung und Terminen wie eigene, mit ihrem
  Namen („Spiel von Kai“), und jede Aktion daran läuft für das Kind. Kein
  Hinweis „Du handelst für …“ auf `/plan`. Verein und Konto folgen in
  eigenen PRs.
- **13.12.2026 (Verein):** Getränke, Veranstaltungen und Arbeitsdienst folgen
  nicht mehr dem Umschalter. Oben steht „Für“ (`FuerZeile`), die Wahl lebt nur
  in der Adresse; jede Aktion nennt die Person ausdrücklich. Kein Hinweis „Du
  handelst für …“ unter `/verein`. Zur Wahl stehen nur Personen mit
  Mitgliedschaft (`buchbarePersonen`), denn die RPCs der Veranstaltungen
  verlangen sie für die betroffene Person; vorgewählt ist man selbst, sonst das
  erste Kind. In Android hat der Tab Verein seine eigene Wahl (`VereinFuer`).
- **16.12.2026 (Verein):** Arbeitsdienste stehen nur im Reiter
  Arbeitsdienst, nicht mehr in der Liste der Veranstaltungen und nicht unter
  „Deine Anmeldungen“, wie in iOS und Android. Die Legende dort nennt nur
  noch „Du bist angemeldet“.
- **13.12.2026 (Konto):** Den Umschalter gibt es nicht mehr, auch nicht den
  Hinweis „Du handelst für …“. Im Konto steht die Gruppe „Familie“ mit einer
  Seite je Person (`/konto/familie/<id>`, Unterseiten wie beim eigenen Konto).
  Die Person steht in der Adresse, nicht in einem Cookie; die Routen unter
  `app/konto/familie/[id]` nehmen dieselben Seiten, die Middleware gibt die
  Kennung als Kopf weiter (kein Umschreiben: der Router des Browsers gäbe
  sonst die zwischengespeicherte Seite `/konto` wieder). Android baut dasselbe
  mit eigenen Zielen (`KontoFamilie…`).
- **14.12.2026 (Ideen & Fehler, TCM-99):** Ideen stehen als Karte je Idee
  (Entwurf B) mit der Herz-Kapsel unten rechts, nicht als Zeilen einer Gruppe
  und nicht mit einer Kachel links. Das Herz ist Vereinsblau, nicht Rot; beim
  Tippen springt es kurz. Die Verwaltung sieht Ideen und Fehler als schlichte
  Tabelle in den Einstellungen unter „System“, ohne Detail rechts, ohne Stand
  und ohne Antwort; einzige Aktion ist „Entfernen“.
- **17.12.2026 (Konto):** Familie steht direkt unter der Profilzeile.
  Persönliche Daten sind von der Übersicht aus erreichbar. Die Einstellungen
  zeigen Zugang und Erscheinungsbild. Am Telefon stehen Rückweg und Name neben
  der Glocke, der Titel darunter. Stammdaten nutzen die Kästen wie im Onboarding.
  Löschhindernisse stehen als Liste untereinander. Kündigung und Löschung nennen die vertretene Person auch in der Rückfrage.
  Die Geldkarte hat eine einfarbige Fläche ohne Schatten. Vor dem Vorschlagen
  einer Idee steht, wer den Namen sieht. Ab zehn Ideen gibt es eine Suche
  über Titel und Beschreibung.
- **17.12.2026 (Mandat im Konto, TCM-123):** Ohne Mandat ist die ganze Karte
  „Offen“ im Konto und in der Abrechnung rot, mit „Kein Mandat,
  Lastschrifteinzug nicht möglich. Bitte Mandat hinzufügen.“ und dem weißen
  Knopf „Mandat hinzufügen“. Er führt immer ins eigene Konto, auch von der
  Seite eines Kindes. Unter „Bankverbindung & Mandat“ fügt die Person ihr
  Mandat im Blatt hinzu oder wechselt es; was sich dabei ändert (altes Mandat
  widerrufen, laufende Einzüge, bisheriger Zahler), steht vor dem Formular.
- **17.12.2026 (Finanzen):** Unter 1040 px Inhaltsbreite öffnet sich die
  Forderung über der Tabelle und erhält den Fokus. Unter 940 px füllen drei
  und zwei Kennzahlen jeweils eine Zeile. Die Vorschau zeigt die Summe der
  Ausnahmen getrennt von den Lastschriften.
- **17.12.2026 (Einstellungen):** Das Untermenü bleibt beim Scrollen sichtbar
  und scrollt bei geringer Höhe selbst. Bis 1300 px Fensterbreite wird
  nur das Untermenü schmaler und die Buchungsvorschau folgt unter den Regeln.
  Rechte Minderjähriger und Versandwege sind einzelne Schalter. Bei der
  Auswahl mehrerer Forderungsarten bleiben die Häkchen. „Entfernen“ in
  der Rückmeldungstabelle bleibt dezent bis zur roten Rückfrage.
- **17.12.2026 (Verein):** Zwischen 768 und 1023 px steht die Seitenleiste
  links, die drei Vereinsreiter stehen unter dem Titel. Bis zur zweiten
  Inhaltsspalte bei 1024 px bleiben Korbleiste und Zeitraumzeile sichtbar
  (`.nur-einspaltig`). Ab 1024 px übernehmen Korbkarte und Zeitraumreiter
  (`.nur-rechner`). Sind die Reiter zusammen zu breit, rutscht der letzte
  als Ganzes in die nächste Zeile.
- **17.12.2026 (Vereinsseiten):** Eigene Anmeldungen stehen einspaltig als
  aufklappbare Liste über den Terminen. Die Marke steht unter dem Titel,
  bei eigener Anmeldung bleibt die ganze Datumskachel gelb. Absagen folgen
  in eigenen Monatsgruppen mit Jahr. Im Detail steht die Zeit einmal im Kopf und die Anmeldung
  einspaltig vor den Eckdaten. Beim Arbeitsdienst kommen Reststunden und
  möglicher Ersatzbetrag aus `mein_arbeitsdienst`.
  „Häufig gewählt“ zeigt bis zu drei eindeutig zuordenbare Artikel mit
  mindestens zwei nicht stornierten Entnahmen der gewählten Person im laufenden
  Monat. Am Rechner reicht die Klickfläche des Plus bis an den Kachelrand.
