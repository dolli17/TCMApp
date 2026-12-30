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
  Hinweis. Ausgenommen sind die Plätze (Belegung, Sperren, Serien), damit der
  Platzwart auf der Anlage arbeiten kann (`.ueberall` in `VerwaltungRahmen`).
  Mit einer Buchung können Vorstand und Platzwart dort nur, was jedes Mitglied
  kann, auch unter `/plan`: Umsetzen und fremde Buchungen ändern oder
  stornieren geht erst ab 1024 px (`lib/breite.ts`, 29.12.2026). Eigene
  Buchungen lassen sich dort nach Spielbeginn deshalb nicht mehr öffnen, wie bei
  jedem Mitglied. Ein offenes Blatt behält, was es beim Öffnen konnte. Das ist
  nur Darstellung; die Rechte prüft die Datenbank. Blöcke, die sich nicht öffnen
  lassen, zeigen die Namen umbrochen statt gekürzt.
- **Einstellungen** sind ein eigener Bereich mit zweiter Spalte
  (`EinstellungenNav`), Gruppen Verein, Plätze, Geld, Kommunikation, System
  (`EINSTELLUNGEN` in `EinstellungenNav.tsx`). „Thekengeräte“ steht unter
  Verein direkt nach „Rollen & Zugang“, weil es um Zugänge geht.
  „Rechtstexte“ steht dort nach den Mitgliederfeldern.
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
| Reiter | `.segtoggle.plan-segmente` aus Links mit `aria-current` (graue Schiene, weiße Kapsel), Vorbild `VereinSegmente`, `KontoReiter` | Bereiche einer Seite, z. B. Verein und Konto |
| Ansichten / Filter | `.ansichten` (Kapseln mit Zahl, gewählt in `ink`), `.filter-menue`, `.suchfeld` | Vorbild Mitgliederliste |
| Kennzahlen | `.kennzahlen` mit `.kennzahl` | Summen oben auf einer Übersicht, Zahl in Space Grotesk 32 |
| Marke | `.statusmarke` mit `gelb`/`blau`/`rot`/`gruen`/`grau` | Stand einer Sache. Farben wie in `begriffe.md` |
| Datumskachel | `.datums-kachel` (`.gross`) | Termine, Veranstaltungen, nächster Einzug |
| Knopf | `.knopf` mit `haupt`, `klein`, `gefahr`, `gross`, `block` (`knoepfe-felder.css`) | Haupt blau gefüllt, Zweit weiß mit Rand, Klein grau getönt; alle Kapseln 15/600. Bewegung: „Drücken und Neigen“ unten |
| Knopf mit Laden und Erfolg | `KnopfInhalt` | jeder Knopf, der etwas speichert. Regeln: „Laden und Ergebnis“ unten |
| Fehlergrund am Knopf | `KnopfMitGrund` um den Knopf (oder die Gruppe) | bisher Anmelden, Link anfordern, Passwort speichern. Nie für Feldfehler |
| Blatt | `FensterKnopf` + `BlattKopf`, Klasse `blatt-neu kasten-felder` | Anlegen und Bearbeiten. Titel groß links, rundes ✕ rechts, Hauptknopf unten, der sagt, was passiert („Speichern“, „Platz 2 buchen“) |
| Rückfrage | `Rueckfrage`, `VerwerfenFrage` | vor Zerstörendem. Nie `window.confirm` |
| Formularfelder | Kästen: `.kasten-felder .formraster`, je Feld ein Kasten, `halb` für zwei nebeneinander (`kasten-felder.css`) | jedes Formular, im Blatt und auf der Seite. Regeln unter „Textfeld im Kasten“ |
| Hinweis am Feld | `HinweisFeld` | Format, Beispiel oder was bei leerem Feld passiert: dauerhaft unter dem Wert im Kasten. Ein Fehler (`fehler`) steht rot unter dem Kasten, ein Prüfergebnis (`ergebnis`) grau. Name, Hinweis und Fehler werden je einmal vorgelesen |
| Datum und Zeit | `KapselFeld` | statt eines nackten `type="date"`/`"time"`. `datetime-local` zeigt wie iOS zwei Kapseln, Datum und Uhrzeit, jede mit eigenem Feld (Safari wählt sonst keine Uhrzeit, TCM-90) |
| Ja/Nein | `label.schalter > input[type=checkbox]` | Schalter, auch für Einwilligungen; keine eckigen Häkchen |
| Rückmeldung | `meldungZeigen` (Toast über `ToastOrt`); im Blatt `Rueckmeldung` inline | nach jeder Aktion; kein Banner über der Seite |
| Leer / Fehler | `Leerzustand`, `Fehlerzustand` | ein Satz und, wenn es eine gibt, die eine Handlung, die weiterführt |
| Öffentliche Seite | `AnmeldeBuehne` mit `karte` (`breit` für Formulare) | Anmelden, Passwort, Antrag, Kein Zugang |
| Rechtstext | `Rechtsseite` | Satzung, Beitragsordnung, Datenschutz, Impressum |
| Kündigen und Löschen | `KuendigungKarte`, `KontoLoeschenKarte` (`KontoloeschungFormular.tsx`) | `/konto/loeschen`: oben die Kündigung mit ihrem Stand, darunter das Löschen mit dem, was dagegen steht (Sätze der Datenbank). Rückfrage auf der Seite, Knopf `gefahr-leise` |
| Antrag aus dem Konto | `AntragAusKonto` (`Antragsformular.tsx`) | `/antrag` angemeldet und noch kein Mitglied: Nachricht an den Vorstand und „Antrag stellen“, immer für sich selbst. Wer schon Mitglied ist, sieht den `Leerzustand` „Du bist bereits Mitglied.“ Minderjährige nennen dazu die erziehungsberechtigte Person und deren Zustimmung (Schalter). Ein offener Antrag steht statt des Formulars da. Ohne Anmeldung steht der Weg ins Konto vor dem Gastformular |
| Wieder aufnehmen | `WiederAufnehmen` | Akte eines Ausgetretenen, rechts eine Karte „Ausgetreten“ mit dem Knopf. Blatt mit Beginn (Kapsel) und Beitragsart (Kasten) |
| Antrag zurückziehen | `AntragZurueckziehen` | `/antrag` unter dem eigenen offenen Antrag: `gefahr-link`, danach `Rueckfrage` |
| Schlüssel und Pfand | `SchluesselKarte`, `PfandHinweise` | `/admin/mitglieder/…?teil=mitgliedschaft`: Stand als Satz, Knöpfe nach `schluesselStand`. Offene Hinweise stehen als Liste unter `/admin/mitglieder/pfand`; dorthin führt die Aufgabe im Eingang. Abhaken mit `Rueckfrage` |
| Beitragsgemeinschaft | `BeitragsgemeinschaftBlatt` | am Mitglied unter „Beitrag“: Partner, Beitragsart für Paare, Schalter „Schon ab diesem Jahr“. Solange sie besteht, gibt es keinen einzelnen Wechsel der Beitragsart |
| Anteil im Eintrittsjahr | `StaffelEditor` (`.staffel-zeile`) | im Blatt der Beitragsart: je Zeile zwei Monate, Anteil und ✕; gespeichert wird die ganze Liste |
| Rechtstexte pflegen | `RechtstextePflege` | `/admin/einstellungen/rechtstexte`: je Text eine Gruppe mit der geltenden Fassung, „Text bearbeiten“ (nur ohne Zustimmung), „Neue Fassung“ und den früheren |
| Erklärender Satz im Blatt | `.blatt-erklaerung` | zwischen Feldern und Knopf, 14 `ink-2`, ohne Fläche |
| Monatslauf jetzt starten | `MonatslaufStarten` | Getränkemonate, im Kopf als leiser Knopf, mit `Rueckfrage`; Notweg, kein Hauptknopf |
| Herz-Kapsel | `HerzKapsel` (`.herz-kapsel`) | Stimme für eine Idee (`/konto/ideen`): Kapsel mit Herz und Zahl, Tippziel mindestens 44. Nicht abgestimmt Fläche `chip`, Herz als Umriss, Zahl `ink`; abgestimmt `blueSoft`, Herz gefüllt `blue`, Zahl `blueInk`. Nie Rot. Ein `button` mit `aria-pressed`, der Name nennt Idee und Zahl. Beim Geben springt das Herz (1 → 1,3 → 1, rund 300 ms), beim Zurücknehmen schrumpft es kurz (`bewegung.css`). Die Stimme wechselt sofort; solange die Antwort aussteht, fällt ein weiterer Tipp still weg (wie in den Apps). Lehnt die Datenbank ab oder fehlt die Verbindung, springt die Kapsel zurück und der Toast sagt es. In der Tabelle der Verwaltung nur Herz und Zahl ohne Kapsel |
| Ideen | `IdeenListe` (`.idee-karte`), `RueckmeldungBlatt` | Karte je Idee wie „Offene Spiele“: Titel, ganze Beschreibung, unten links Datum oder „Deine Idee“ mit gelbem Strich, rechts die Herz-Kapsel. Segment „Beliebt \| Neu“ als Links (`?sortierung=neu`). Das Blatt „Idee vorschlagen“/„Fehler melden“ hat oben das Segment „Idee \| Fehler“ (`.segtoggle` mit `aria-pressed`), Titel und Hauptknopf folgen ihm. Im Konto die Gruppe „App“ |
| Regel als Satz | `BuchungsRegeln` (`.regeln-karte .satz`, Ja/Nein als `.satz-schalter`) | Regeln fürs Buchen: je Regel ein Satz mit dem Feld darin, darunter klein Bezeichnung und Erklärung. Ein Ja/Nein ist ein ganzer Satz mit dem Schalter rechts („Mitglieder sehen in der Belegung, wer einen Platz gebucht hat.“). Rechts zeigt „So sieht es ein Mitglied“ die Wirkung, bei den Namen eine fremde Buchung als Kachel (`.vorschau-beleg`) |
| Buchung ohne Namen | `namenVerborgen`, `NAMEN_VERBORGEN_TEXT` aus `@tcm/core` | Belegung, wenn die Namen ausgeschaltet sind (TCM-120): Kachel hellblau wie „belegt“, Text „Gebucht“, vorgelesen mit Zeit und Art. Nur Anzeige, kein Knopf; im Buchungsblatt „Gebucht“ statt des Namens |
| Karte „Offen“ ohne Mandat | `MandatFehlt` in `.konto-geld.ohne-mandat` | `/konto` und `/konto/abrechnung`, wenn etwas offen ist und das Mandat fehlt (`ohneMandatHinweis`, TCM-123): ganze Karte `--red`, der Satz aus `mandatHinweis` und, wenn die Person es selbst kann, der weiße Knopf „Mandat hinzufügen“ zum Blatt |
| Mandat hinzufügen und wechseln | `MandatBlatt`, Felder `MandatFelder` mit `useMandatEingabe` | `/konto/bank` (`?mandat=neu` öffnet es gleich). Dieselben Felder wie im Onboarding; darüber, was sich ändert |
| Platzwahl | `Belegungsplan`, `.zeit-liste` | „Nur freie Zeiten“ gruppiert freie Plätze nach Beginn. Am Telefon bleibt die [gewählte Zeit](bilder/platzwahl-mobil.png) über „Buchen“ sichtbar. |
| Vereinsmotiv | `Vereinsbild` | Dekoratives Panorama im Format 25∶9. `licht` aktiviert den einmaligen Lichtwechsel auf der Detailseite oder nach der Freischaltung. |
| Kontostand | `Abrechnungsstand` | Gemeinsame Anzeige für Konto und Abrechnung. Die Teilbeträge stehen einzeln unter der offenen Gesamtsumme. |
| Bewegung | `Bewegung`, `bewegung.css` | Knöpfe tauchen ein, Blätter fahren ein, Listen blenden ein; `prefers-reduced-motion` schaltet ab |

### Drücken und Neigen

Entschieden am 25.12.2026, Werte in [`bewegung.md`](bewegung.md) (Abschnitt 2). Die Regeln stehen
einmal für alle Knöpfe in `bewegung.css` (Abschnitt 1), den Rest macht `KnopfBewegung.tsx`.

| Was | Drücken | Unter der Maus |
|---|---|---|
| Große Knöpfe mit Fläche: `.knopf`, Knöpfe der `Rueckfrage`, `.geld-knopf`, `.blatt-aktion`, `.kiosk-knopf`, `.kiosk-mehr button` | 2 px tiefer | neigen sich |
| Rote Knöpfe und Knöpfe auf der roten Karte „Offen“; in der Kasse unter 1024 px „Person ändern“, „Zur Kasse“ und „Getränke ändern“ (`.kiosk-mobil`, ihre Spalte rollt) | wie ihre Größe | bleiben still |
| `.knopf.klein`, Knöpfe in Tabellenzeilen und schmalen Leisten; runde Symbolknöpfe (Zurück, Glocke, ✕, Stift, Tagespfeile); Plus und Minus der Begleitpersonen (`.zaehler`); Knopf im Toast und alle übrigen der Liste in `bewegung.css` | 1 px tiefer | bleiben still |
| `.knopf` als Text (`.leerzustand`, `.onboarding-leiste`) | 1 px tiefer, kein Schatten | bleiben still |
| Plus und Minus ohne eigene Fläche (`.stepper`; im Kiosk nur das Minus, das Plus gehört zur Kachel) | nur das Zeichen taucht ein | bleiben still |
| Zeilen, Karten, Textverweise, Reiter, Auswahl, Platzraster | wie bisher (`button` und `summary` kurz blasser) | wie bisher |

- Ein neuer Knopf ohne `.knopf` kommt in die Liste in `bewegung.css`. Keine eigene
  `:active`-Bewegung und kein eigenes `transition` am Knopf.
- **Die Trefferfläche bleibt stehen.** Bis der Knopf wieder ruht, hält sein `::before`
  (durchsichtig) gegen die Bewegung. `::before` ist an diesen Knöpfen deshalb vergeben (auch für
  Trennlinien), und ein Knopf darf kein `overflow: hidden` haben; `transform`, `translate` und
  `scale` gehören der Bewegung.
  Geneigt ragt der Knopf selbst über seinen Platz. Klicks nimmt deshalb nur das `::before` an, das
  sich zurückdreht. Kein `preserve-3d`: Damit wird in Chrome die Schrift unscharf.
  Das `::before` reicht rundum 1 px über den Rand, egal wie dick der Rahmen ist. Weil Browser runden,
  trifft ein bewegter Knopf bis zu 2 px weiter außen als in Ruhe, in WebKit an runden Ecken bis gut
  4 px. Knöpfe brauchen also mindestens 5 px Abstand zu allem, was man sonst anklicken kann. Bekannt
  enger stehen „Zurück zur Anmeldung“ (4 px) und im Onboarding „Überspringen“ (2 px), beide unter
  einer geraden Kante: Nachgemessen geht auf ihnen selbst kein Klick verloren.
  In einem rollenden Rahmen (`overflow`) brauchen sie zur Kante 2 px, geneigte 8 px. Sonst
  erscheint ein Rollbalken, sobald die Maus darüber ist. Playwright blendet Rollbalken aus: dort
  `scrollWidth` und `clientWidth` vergleichen.
  Ragt etwas über seine Form hinaus wie die Zahl an der Glocke, muss es dort mitreichen.
- „Bewegung reduzieren“: kein Eintauchen, keine Neigung. Gedrückt blendet in 120 ms der Schatten
  nach innen ein, am Text-Knopf eine leichte Tönung; Plus und Minus werden kurz blasser, im
  Kontrastmodus (keine Schatten) jeder Knopf.
- Der Schatten nach innen hat auf hellen Flächen 16 %, auf gefüllten und im dunklen Schema 28 %.
- Mit Finger oder Stift taucht der Knopf nach 90 ms ein, damit Scrollen nichts auslöst. Ein kürzerer
  Tipp zeigt sich nach dem Loslassen. Der Klick selbst wird nie verzögert.
- Listen mit Knöpfen brauchen je Zeile einen festen Schlüssel, nie die Position. Sonst übernimmt
  der nachrückende Knopf die Bewegung des entfernten. Sehen die Zeilen gleich aus wie bei den
  Gästen, klappt trotzdem die letzte zu (`ListenBewegung`). So treffen schnelle Klicks dasselbe wie
  vor den festen Schlüsseln (#389).
- Heißt ein Knopf durch den Klick anders („Zurück“ wird „Als bezahlt vermerken“), zählt er als neuer
  Knopf und ruht schon im nächsten Bild. Das macht `KnopfBewegung.tsx` für alle; dafür kein eigener
  `key` und kein `autoFocus`: Beide verschieben Fokus und Scrollposition, und der zweite Klick eines
  Doppelklicks trifft dann etwas anderes. Verglichen wird das `aria-label`, sonst der Text;
  Balken und Kapsel aus `KnopfInhalt` ändern den Namen nicht.

### Laden und Ergebnis

Entschieden am 25.12.2026, Werte in [`bewegung.md`](bewegung.md) (Abschnitt 3 und 4). Den Ablauf macht
`lib/knopf-vorgang.ts`, das Aussehen steht in `bewegung.css` (Abschnitt 2). Schichten für Balken, Kreis
und Kapsel liegen nur während eines Vorgangs im Knopf; in Ruhe sieht er aus wie vorher.

| Fall | Was man sieht |
|---|---|
| `KnopfInhalt laedt` | Beschriftung bleibt bis zum Ergebnis (auch wenn man derweil tippt), Knopf bleibt unten, ab 300 ms der Balken. Gefüllte Knöpfe mit dunklem Grund, alle anderen mit Fläche getönt (`--knopf-balken` in `bewegung.css`) |
| Knöpfe als Text, `.gruppen-zeile`; Knöpfe mit `data-laden` statt `KnopfInhalt` | Kreisel wie bisher |
| `erfolg` mit `amKnopf` | grüner Kreis, Haken, Kapsel. Passt der Text nicht, bleibt es beim Haken |
| `erfolg` mit `danach` | grüner Kreis und Haken, nach 580 ms geht das Blatt zu oder das Formular weicht (`useAbschluss`) |
| neuer `fehler` | roter Kreis mit „!“, dann klappt `KnopfMitGrund` den Grund auf |
| weder noch | der Knopf geht zurück, das Ergebnis steht woanders |

- **Die Kapsel mit Text nur, wenn derselbe Knopf stehen bleibt** und keine Meldung mehr dazu sagt. Dann trägt die
  `Meldung` (`useMeldung`, an `erfolg`) `amKnopf` und bleibt still: eine Rückmeldung je Ergebnis. So ist es bei
  Stammdaten, Notfallkontakt, Tennis, Buchungsregeln, Merkmal, Notiz, Getränkepreis, Thekengerät und „Getränk anlegen“
  (das Blatt bleibt leer für das nächste offen).
- **Gesehen ist der Erfolg erst, wenn der Haken steht** und die Mitte des Knopfs dabei frei liegt. Sonst sagt es die
  Meldung, ein einziges Mal. `KnopfInhalt` prüft das, wenn das Ergebnis kommt (nach Enter im Feld steht der Knopf oft
  unter der festen Navigation) und noch einmal beim fertigen Haken (gedreht, weggescrollt, etwas liegt darüber): Der
  Knopf geht still zurück und gibt dem Formular über `verdeckt` die Meldung ohne `amKnopf`; sie kommt als Toast oder
  im Dialog. Nichts rollt, der Fokus bleibt.
- Geht der Knopf vorher ganz weg (andere Seite, Blatt zu), kommt die Meldung als Toast, dort, wo man dann ist. War
  die Antwort schon da, macht das `KnopfInhalt`, sonst `useMeldung`, dort auch bei einer Ablehnung. Nach dem Haken
  kommt nichts mehr.
- Der Haken steht, wenn seine Animation zu Ende ist, nicht nach einer festen Zeit: Stockt der Rechner, ginge er sonst
  ungesehen vorbei. Erst dann wird der Erfolg auch angesagt, sonst hörte man ihn mit der Meldung doppelt.
- Ein neues Ergebnis nimmt den Toast des vorigen aus demselben Formular weg (`Rueckmeldung`). Sonst stünde
  „Keine Änderungen.“ noch neben dem Haken. Fremde Toasts bleiben, vor allem die mit „Rückgängig“.
- Sagt die Meldung mehr als „hat geklappt“ (Preis gilt erst später, Hinweis zur neuen E-Mail, „Keine Änderungen.“),
  gibt die Server-Aktion `mehr` zurück und der Text bleibt, ohne Kapsel. Sagt sie immer mehr („2 Stunden
  eingetragen.“ im Arbeitsdienst), bekommt der Knopf kein `erfolg`. „Rückgängig“ bleibt im Toast.
- **Schließt das Speichern das Blatt oder verschwindet der Knopf damit** (Leiste „Ungespeicherte Änderungen“, Mandat,
  Beitragsart, Rückfrage), nimmt das Formular `useAbschluss` und gibt mit `abschicken(aktion, danach)` an, was danach
  zugeht. `danach` läuft genau einmal, wenn der Haken steht, und sofort, wenn ihn niemand sehen kann (verdeckt, gedreht,
  aus einem anderen Tab zurück). Dann sagt es der Toast. Nur für Knöpfe mit `KnopfInhalt`, sonst löst es niemand aus.
  - Ein `<form>` bekommt `onSubmit={absenden(aktion, danach)}`, nie `action`: Damit leerte React die Felder auch nach
    einem Fehler.
  - Vom Abschicken bis dahin ruht das Blatt, ohne grau zu werden: Tippen und weitere Klicks ändern nichts, sonst stünde
    der Haken neben Eingaben, die niemand gespeichert hat. Nach einem Fehler geht es mit denselben Eingaben weiter. ✕,
    Escape, der Klick daneben und Links gehen immer und sofort; `danach` entfällt, damit es kein neu geöffnetes Blatt
    schließt. „Abbrechen“ in einer Rückfrage bekommt `{...gesperrt(laeuft, meldung)}`: Sonst sähe es
    aus, als ließe sich das Abgeschickte noch stoppen. Mit dem Haken geht es wieder, auch wenn die Seite noch lädt.
  - **Eine Rückfrage über einem Blatt** („Serie beenden“, „Neue Fassung veröffentlichen?“) gehört zu ihm: Beide ruhen und
    gehen nach dem Haken zusammen zu. Schließt jemand beim Senden nur die Rückfrage, geht das Blatt mit dem Erfolg zu, und
    der Toast sagt es. Ein Fehler steht immer im Blatt; als Toast läge er dahinter.
  - Solange `laeuft` gilt, geht dasselbe Blatt nicht noch einmal auf: Sein Auslöser bekommt `{...gesperrt(laeuft)}`
    (`Listenzeile` und `GruppenZeile`: `gesperrt`). Frei wird er erst mit den neu geladenen Werten. Mit den alten
    überschriebe das nächste Speichern, was gerade gespeichert wurde. Der Hook gehört deshalb zum Auslöser, nicht ins Blatt.
    So lange wechselt das Blatt auch die Adresse nicht (`MandatBlatt`): Next verwirft sonst mit der Antwort die neuen Werte.
  - Geht mit einem Fehler die Rückfrage zu, kommt der Grund als Toast (`undToast`): Die Karte dahinter kann weit außerhalb
    des Bilds liegen. Nur Kündigung und Abmelden von einer Veranstaltung zeigen ihn in ihrer Karte. Mit dem nächsten
    Ergebnis derselben Karte oder Liste geht dieser Toast, fremde bleiben. Kennt `useAbschluss` den Bereich
    (`useAbschluss("Anträge")`), gilt das auch nach einem Umweg über eine andere Seite.
  - Der neue Stand ist mit der Antwort schon geladen. Was sich dadurch im Blatt oder in der Karte ändern würde (Knopfname,
    Zeilen, die ganze Karte), hält `useGehalten` bis zum Wechsel fest. Ob es noch etwas zu zeigen gibt,
    entscheidet deshalb das Bauteil (`WiederAufnehmen`, `SchluesselKarte`), nicht die Seite: Sie nähme es zu früh weg.
  - Gibt die Aktion `mehr` zurück, kommt nach dem Haken der Toast. `sofort` heißt: anders als erwartet („Keine
    Änderungen.“, nur zum Teil gelungen), gleich weiter ohne Haken. So auch, wenn von einer Serie andere oder gar keine
    Termine betroffen sind, wenn „Einladen“ einen Zugang schon vorfindet und wenn beim Thekengerät noch ein Passwort steht.
  - Ohne Haken bleiben kleine Knöpfe in Zeilen und im Kopf, Textknöpfe, reine Navigation und Zwischenschritte.
    Auch „Einladung erneut senden“, weil der Knopf stehen bleibt und die Meldung mehr sagt, und Schalter ohne Rückfrage
    (Rolle „Platzwart“).
  - **Anträge:** Nach „Aufnehmen“ kommt mit dem Haken die Karte mit der Nummer, und die bleibt, bis jemand weitergeht.
    Sofort und ohne Haken kommt sie, wenn es mit der Einladung anders lief als angekündigt. Ein Nein zu den Angaben steht
    über dem Knopf, die Eingaben bleiben. Ist der Antrag schon entschieden oder fehlt die Antwort, kommen der neue Stand
    und der Grund als Toast. Jede Meldung nennt die Person: Liste und Karte zeigen dann oft schon den nächsten Antrag.
    Wurde eine bestehende Person gewählt, steht bei der Aufnahme und bei einem Nein zu den Angaben deren Name da. Ist der
    Antrag schon entschieden oder fehlt die Antwort, bleibt es der aus dem Antrag: Unter dem steht er in der Liste.
  - **Finanzen:** Der Toast nennt Person und Betrag oder die Beitragsart: Er steht oft neben einer anderen Ansicht.
    Er kommt nach dem Haken beim Anlegen einer Forderung, bei „Mehrere auf einmal“, beim Klären einer Rückgabe (gilt
    für die ganze Lastschrift), beim Preis mit Betrag und Jahr (die Liste zeigt nur den nächsten) und bei beiden Läufen.
    Im Detail genügt der Haken, danach stehen dort neuer Stand und Verlauf. Sofort und ohne Haken kommt er, wenn beim
    Nachziehen andere Forderungen entstehen als angekündigt oder Mitgliedschaften ohne Preis ausfallen, und wenn das Blatt
    der Beitragsart offen bleibt, weil in einem anderen Abschnitt noch ein Entwurf steht. Tabelle, Leiste und der Hinweis
    über dem Beitragslauf wechseln erst mit dem Haken (`useGehalten`), sonst rutschte der Knopf weg. Ein Fehler steht
    anders als sonst (`bewegung.md`, Abschnitt 4) über dem Knopf: Darunter läge er dort oft außerhalb des Bilds.
  - **Lastschrift-Einzug:** Nach „Ankündigen“ geht es mit dem Haken zum neuen Einzug, auch wenn jemand die Rückfrage vorher
    schließt: Das Formular dahinter ist erledigt, wie ein Blatt unter seiner Rückfrage. Bis die neue Seite da ist, bleibt
    es stehen, wie es war, sonst fielen die angekündigten Forderungen heraus. Der Toast nennt die Zahlen aus der
    Datenbank; weichen sie von der Rückfrage ab, kommt er sofort und ohne Haken. Im Einzug bleibt nach dem Haken eine
    Zeile stehen, wenn sie mehr sagt als der neue Stand („Jetzt herunterladen und im Onlinebanking einreichen.“, wer
    benachrichtigt ist, was mit den Forderungen wird), bis zum nächsten Ergebnis: Ein Toast ginge nach 4 s. Sie kommt mit
    dem neuen Stand und gilt nur, solange er bleibt: Neben „Eingereicht“ darf nie „Jetzt … einreichen“ stehen. Auch die
    Mängel einer abgelehnten Bankdatei stehen dort. Bei „eingereicht“ und „Datei verwerfen“ genügt der Haken. Die Meldungen
    nennen den Einzug mit Tag und Summe, beim Ankündigen mit dem Tag, oder Person und Betrag.
  - **Hinaus geht nur, was in der Rückfrage des Einzugs stand:** Die Aktion bekommt Stand, Bankdatei, Zahl und Summe mit
    und lehnt ab, wenn es inzwischen anders ist. Sonst verwürfe ein altes Fenster die neue Datei. Angekündigt werden nur
    Arten, die auf der Seite stehen, und nur aus einer vollständigen Vorschau. Kommt bei offener Rückfrage eine neue
    Vorschau an, ändert das weder den Text der Rückfrage noch das, was hinausgeht. Scheitert danach nur das Nachladen,
    bleiben Formular und offenes Blatt mit ihren Eingaben. Erst wenn das Blatt zu ist, steht der Fehler auf der Seite.
  - **Veranstaltungen:** Der Haken gilt für das, was der Knopf angekündigt hat, auch für „Auf die Warteliste“. Wird aus der
    Zusage die Warteliste oder umgekehrt, steht das sofort und ohne Haken da, mit denselben Sätzen wie in den Apps. Kam
    ein Versuch ohne Antwort doch an, ersetzt das Ergebnis den Grund, sobald der neue Stand es zeigt.
    In der Verwaltung kommt nach dem Haken der Toast mit der Zahl der Benachrichtigten oder den Gebühren. Ging die Nachricht
    an die Mitglieder nicht oder vielleicht nicht hinaus, bleibt das als Fehler stehen, denn nachholen lässt sie sich nicht.
    Das Formular führt danach zur Veranstaltung, Löschen zur Liste, beides nur, wenn niemand schon selbst weiterging. Ihre
    Aktionen laden deshalb nicht neu: Knöpfe oder Seite wechselten sonst vor dem Haken. Geht jemand selbst weg, lädt der
    neue Stand dann (`useNachladen`), sonst fehlte die Veranstaltung in der Liste. Bis die nächste Seite da ist, bleiben
    die Knöpfe gesperrt, auch wenn es eine andere ist: Sonst entstünde eine zweite Veranstaltung. Ein Fehler steht unter
    dem langen Formular. Er kommt deshalb ins Bild und nimmt den Fokus: Enter im Titelfeld schickte sonst ungelesen noch
    einmal ab.
  - **Platzplan** (`Belegungsplan`, `BuchungsFenster`): Mitspieler speichern, Stornieren, Termin absagen, Umsetzen, Mitspielen,
    Suche anpassen, Sperren, Ändern und Aufheben zeigen den Haken. Dann geht das Blatt zu, der Block leuchtet auf und
    bekommt den Fokus. Einen Toast danach gibt es, wenn er mehr sagt: Austragen (die Buchung ist storniert), verdrängte
    Buchungen (Zahl aus der Datenbank), Umsetzen auf einen anderen Tag. Buchen hat keinen Haken, dort kommt die
    Bestätigung. Der Schalter „Mitspieler gesucht“ ist kein Knopf: Das Blatt geht gleich zu, der Toast sagt es.
    - Alle gehen durch `sende` mit einem `Auftrag`. Jede Meldung beginnt mit Platz und Zeit, weil sie nach dem
      Weiterklicken neben einer anderen Buchung steht; im eigenen Blatt fällt das weg. Während gesendet wird, geht dieselbe
      Buchung nicht noch einmal auf, jede andere schon. Vom Klick bis zum Haken sieht das Blatt den Plan und die Uhr von
      vorher.
    - Verlegt oder storniert jemand die Buchung derweil, sagt es das Blatt, und nach dem Verlegen beginnt eine offene
      Rückfrage zum Stornieren von vorn. Steht sie gar nicht mehr im Plan, ändert kein Klick mehr etwas: Vielleicht liegt
      sie an einem anderen Tag, und den sieht hier niemand. Ist das Ziel beim Umsetzen inzwischen belegt, fehlt die Wahl,
      statt von selbst weiterzuspringen.
    - **Sperren in zwei Stufen** (`SperrKnopf`): Liegen Buchungen im Weg, ist das weder Haken noch Fehler. Derselbe Knopf
      heißt dann „2 Buchungen verdrängen“; der zweite Klick eines Doppelklicks und eine gehaltene Enter-Taste
      (`nichtGehalten`) zählen nicht. Ändert sich Platz oder Zeit, beginnt es von vorn. Das Fenster „Plätze sperren“ zeigt
      sein Ergebnis noch oben im Fenster.
- **Bleibt die Antwort aus**, sagt `mitAntwort` „Bitte lade die Seite neu und prüfe, …“. Legt ein zweiter Versuch etwas
  doppelt an oder lehnt die Datenbank ihn missverständlich ab, bekommt es als zweiten Wert den eigenen Satz, was zuerst zu
  prüfen ist (Serie, Rechtstext, Einladung, „Konto löschen“, Forderung, Beitragsart, Antrag, Veranstaltung, Getränk). Der
  Satz kommt dann auch, wenn die Verbindung erst zwischen Server und Datenbank abreißt, in den Finanzen, bei Anträgen,
  Veranstaltungen und Getränken auch bei einer Absage von unterwegs (502).
  - Im Platzplan holt `belegungAm` zuerst den Tag. Steht dort, was abgeschickt wurde, gilt es als geklappt, beim Buchen kommt
    die Bestätigung. Neu lädt die Seite nur, wenn sich dort etwas geändert hat, nie nach einem Nein: Reißt das ab, kommt die
    Fehlerseite, und die Eingaben sind weg. Zeigt es erst der nächste neue Plan, geht das Blatt dann zu, mit Toast oder der
    Bestätigung. Hat jemand inzwischen etwas darin geändert, bleibt es offen und sagt es. Was der Plan nicht beweist
    (stornieren, austragen, absagen, aufheben, Sperrung ändern), sagt nur der Satz.
  - Danach muss der neue Stand her, sonst baut der nächste Schritt auf dem alten auf. Ohne Eingaben lädt die Aktion gleich
    neu, und der Grund kommt als Toast: Der übersteht auch die Fehlerseite (`LoginKarte`). Steht ein Entwurf im Blatt,
    lädt die Seite erst, wenn es zugeht, und bis dahin geht keines auf (`RechtstextePflege`). Steht das Formular in der
    Seite selbst, lädt sie trotzdem gleich, aber nur, wenn die Veranstaltung gerade zu lesen ist (`laden` bei
    `mitNeuemStand`): Bei einer Störung ersetzte die Fehlerseite sonst das Formular samt Eingaben (`EventAnmeldung`).
    Ging jemand weiter, gilt `neuLaden`: Eine Aktion, die die andere Seite nicht kennt, lädt dort nichts neu.
  - In den Finanzen, bei Anträgen und Rückmeldungen machen das `mitNeuemStand` und `neuLaden` (`lib/finanzen.ts`) über
    eine Aktion. Nicht mit `router.refresh()`: Ohne Netz landet man damit auf der Fehlerseite des Browsers. Jede Seite
    kennt die Aktion (`Bewegung`): Eine fremde reicht Next nur weiter und lädt dann nichts neu. Kam der neue Stand nicht,
    holt der nächste Klick, der auf dem alten Stand aufbaut (Forderung, Getränkemonat oder Getränk öffnen, „Mehrere auf einmal“,
    exportieren, „Jetzt nachziehen“), die ganze Seite (`istAlt`), bis neue Daten da sind (`useStand` in jeder Seite, die
    `istAlt` benutzt). Bei Anträgen und beim Ankündigen eines Einzugs nicht: Dort ginge ein Entwurf verloren. Ob
    der Antrag noch offen ist, prüft die Datenbank, und die Vorschau des Einzugs die Aktion. Lehnt die Datenbank einen
    Lauf ab, lädt nichts neu: Er hat nichts geändert, und die Vorschau hinge an derselben Sperre. Lädt die Seite
    noch, ruhen Export und „Mehrere auf einmal“. Das Detail einer Forderung
    lädt nach jeder Antwort auch die Akte neu, und nur die jüngste zählt. Sie geht nach der Tabelle hinaus, sonst bliebe
    eine ältere stehen, wenn dazwischen jemand anders bucht. Mit ihr geht es dort weiter, auch wenn die Tabelle fehlt:
    Ein berichtigter Grund ginge sonst verloren. Ohne sie ruhen die Handgriffe, mit „Erneut versuchen“ und dem Fehler
    als Toast.
  - **Eine zweite Aktion in `abschicken` nie bedingungslos abwarten.** Klickt jemand weiter, und die Antwort kommt, während
    die nächste Seite noch lädt, startet Next die zweite nie, und die ganze Oberfläche hinge daran, bis man neu lädt.
    Auf den neuen Stand wartet niemand (`void neuLaden()`): `laeuft` endet auch so erst mit ihm. Auf die Akte wartet der
    Haken nur, solange niemand weiterging (`weitergegangen`), sonst stünde nach ihm noch einmal der alte Stand da.
  - Nach der Antwort sind die Felder wieder frei, auch wenn die Seite noch lädt. Ob etwas ungespeichert ist, vergleicht
    das Blatt deshalb erst beim nächsten Speichern mit der Seite (`BeitragsartenPflege`). Eine Begründung gehört zu
    der einen Buchung, beim Zurücknehmen zur Zahlung: Nach dem Erfolg ist sie leer, nach einem Fehler steht sie noch da.
  - Wer beim Senden weitergeht, liest die Meldung auf der nächsten Seite, auch einen Grund, der sonst am Formular stünde
    (`useAbschluss`). „Konto löschen“, Zugang und Rollen nennen deshalb die Person, der Beitragslauf das Jahr: Die Karte
    gehört nach einem Wechsel sofort zum neuen (`key`). Next verwirft dann den neuen Stand aus der Antwort. `mitNeuemStand`
    lädt ihn deshalb auch nach einem Erfolg, aber nur, wenn jemand weiterging (`instrumentation-client.ts`): Sonst wären
    Tabelle und nächster Schritt später frei.
- Steht vom ersten Versuch noch ein Grund über dem Knopf, bleibt sein Platz beim Haken frei (`Rueckmeldung`): Sonst
  rutschte der Knopf nach oben. Kann das Blatt lang werden, steht der Grund im haftenden Fuß (Rechtstexte), sonst läge er
  außerhalb des Bilds.
- „Eingaben verwerfen?“ fragt nur nach dem, was noch nicht abgeschickt ist (`vermerken`): auch nach dem, was jemand in einem
  Formular mit Kapsel tippt, während es speichert, und nach einem Fehler wieder nach allem. Was ein Knopf nicht mitschickt,
  steht in einer eigenen `<section>` (Passwort des Thekengeräts, Preis des Getränks).
- Der Text der Kapsel entsteht aus dem `ladetext`: „Wird eingetragen…“ wird „Eingetragen“. Der Ladetext selbst
  ist nur noch zu hören.
- Der Knopf bekommt weiter `disabled`, solange `laedt` gilt. Am geklickten macht `knopf-vorgang.ts` daraus
  `aria-disabled` samt Sperre, sonst verlöre er den Fokus. Teilen sich mehrere Knöpfe ein `laedt`, bewegt
  sich nur der geklickte.
- Jedes Ergebnis spielt im Knopf einmal. Blendet React ihn dabei aus und wieder ein (Suspense), ruht er und ist frei;
  war der Haken noch nicht zu sehen, sagt es der Toast.
- Kiosk: Balken ja, denn die Knöpfe sind dieselben und am Tablet dauert es am ehesten; kein Haken, die Ansicht
  danach bestätigt groß.
- **`fehler` kommt aus `useFehlschlag`** und ist je Versuch ein neues Objekt. Beim Absenden bleibt der alte
  Grund stehen, damit nichts springt; ändert sich die Eingabe, verschwindet er. Eine Absage zu einer inzwischen
  geänderten Eingabe erscheint nicht mehr, eine fehlende Antwort schon (wie in den Apps). `erneut` nur, wenn eine
  Wiederholung nicht schadet: Dann heißt der Knopf „Erneut versuchen“, schmal „Noch einmal“, sonst wie immer.
- Liegt der aufgeklappte Grund unter dem Rand, rollt die Seite so weit wie nötig, auch wenn nach Enter im Feld schon
  der Knopf nicht zu sehen war. Wer ihn seit dem Absenden weggescrollt hat, bleibt, wo er ist.
- Ob Auth geantwortet hat, entscheidet `ohneAuthAntwort` (`@tcm/core`). Was nur ein Gateway sagt, erkennt
  `lib/supabase/auth-antwort.ts`, auch mit Status 200. Als Erfolg zählt nur, was die Antwort belegt: beim neuen
  Passwort das Konto aus dem eigenen Zugangstoken, nicht `{}` oder ein fremdes (auth-js schriebe es sonst in die
  Sitzung). Bei 408 und ab 500 zählt nur der Kopf der Antwort, ihr Text endet vielleicht nie. 408 heißt wie in den
  Apps „Keine Verbindung …“.
- `/passwort-setzen` speichert nur für das Konto, das es nennt. Gilt inzwischen ein anderes Konto oder keines mehr
  (anderer Tab), geht nichts hinaus: Der Grund am Knopf bittet um einen neuen Link, darunter steht der Weg dorthin.
- „Bewegung reduzieren“ und Kontrastmodus (`nurBlenden`): kein Kreis, der Grund klappt nicht auf, nur
  Überblenden in 120 ms. Der Balken wächst weiter, im Kontrastmodus als Streifen am unteren Rand.
- **Ältere Browser** (Firefox bis 116, Chrome bis 111, Safari bis 16.4) überspringen verschachteltes CSS. Was für
  Lage und Lesbarkeit nötig ist, steht deshalb unverschachtelt und mit Ersatz für `color-mix`. Mit `var()` darin hilft
  keine zweite Zeile davor, die Fläche würde durchsichtig: Gefüllte Knöpfe nehmen beim Überfahren `--blau-tief` und
  `--rot-tief` (`knoepfe-felder.css`), die ohne `color-mix` bei Blau und Rot bleiben. Dort fehlen
  Eintauchen und Neigen; Chrome 110 und Safari 15 zeigen den Grund ohne Karte, Safari 15 färbt den ganzen Knopf
  statt des Kreises. Geprüft in Firefox 115, Chrome 110 und WebKit 15.4.
- Bei langsamer Antwort selbst ansehen: hell, dunkel, 390 px, 200 % Zoom. Playwright braucht dafür
  verzögerte Antworten (`e2e/knopf-laden.spec.ts`).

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

### Textfeld im Kasten

So setzt das Web Abschnitt 1 und 5 von [`bewegung.md`](bewegung.md) um:

- Im leeren Feld steht der Name groß (Schrift der Eingabe) in `muted` in der Mitte. Beim
  Antippen gleitet er in 200 ms (`--ease-weich`) klein nach oben und wird `blueInk`; der Rand
  wird in 160 ms `blue`, der Ring in 200 ms sichtbar. Leer verlassen gleitet er zurück.
  Mit Wert steht er klein oben, beim Laden, bei Autofill und beim Passwortmanager ohne Bewegung.
- Das Feld trägt dafür `placeholder=" "`. Den Rest macht `kasten-felder.css`, ohne JavaScript.
  Ohne das Kennzeichen bleibt der Name klein oben: Auswahl, Datum, Uhrzeit, dauerhaft gesperrte Felder.
- Das Layout ist immer das mit kleinem Namen, nur die Darstellung wird verschoben. Der Kasten
  ändert seine Höhe nie. Eine neue Kastenart nennt ihre Maße mit `--feld-gross` und `--feld-hub`.
- Im mehrzeiligen Feld und im Kasten mit Hinweis steht der große Name so weit unter dem oberen
  Rand wie im einzeiligen, nicht in der Mitte des hohen Kastens. So stehen Namen nebeneinander auf einer Höhe.
- **Kein Beispiel als Platzhalter.** Wiederholt es nur den Namen, entfällt es. Hilft es
  (Format, was bei leerem Feld passiert), steht es als `HinweisFeld` dauerhaft darunter.
  Suchfelder und Zeilen mit Etikett links (`EinstellungsGruppe`) behalten ihren Platzhalter,
  er blendet beim Antippen in 120 ms aus. Der Kiosk bleibt, wie er ist.
- Ein Fehler steht unter dem Kasten, nicht darin: Der Kasten bekommt nur den roten Rand und bleibt
  gleich hoch. Beides bleibt, bis die Eingabe stimmt, auch beim Tippen. Die Zeile kommt erst mit dem
  Fehler dazu, Platz dafür bleibt nicht frei. `HinweisFeld` sagt ihn beim Erscheinen auch
  der Vorlesefunktion an; deshalb erst nach dem Verlassen prüfen, nicht beim ersten Zeichen.
- „Bewegung reduzieren“: Der Name gleitet nicht, er blendet in 120 ms über.
- Auf Touch-Geräten ist die Eingabe 16 px groß, sonst vergrößert Safari beim Antippen die Seite.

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

**`:has()` am Rahmen steht immer am Ende des Selektors**, also
`.inhalt:has(.leiste)`, nicht `body:has(.leiste) .toast-ort`. Folgt noch etwas,
berechnet jede Änderung im Inhalt das Aussehen der ganzen Seite neu, in der Kasse
14.000 Elemente je Häkchen. Rahmen sind `body`, `main`, `.huelle`, `.inhalt` und
die Wurzel einer Seite (`.neu`). Was darunter liegt, liest eine Variable, die der
Rahmen setzt (`--kopf-lage`). Leisten am unteren Rand melden sich mit
`LeisteUnten` als `body[data-leiste]`. `:has(~ …)` gar nicht verwenden: Chromium
übersieht damit Änderungen. `apps/web/src/lib/css-has.test.ts` prüft beides.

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

- **22.12.2026 (Start und Plätze)**
  Auf der [Startseite](bilder/start-desktop.png) bleibt die Reihenfolge der beiden
  Aktionen gleich. In den ersten 90 Minuten nach einem Spiel bekommt
  „Getränk eintragen“ Vorrang, sofern kein weiteres Spiel läuft.
  Sonst hebt die Seite „Platz buchen“ hervor und nennt, wenn möglich,
  Platz und Beginn. Ein gewählter Zeitpunkt bleibt beim Öffnen des Plans
  erhalten. Ist er inzwischen vergeben, erklärt der Plan das und lässt die
  Person selbst neu wählen. „Nur freie Zeiten“ zeigt mögliche Startzeiten je
  Platz. Im Buchungsblatt entscheidet die Dauer der gewählten Spielart,
  welche Anfangszeiten passen. „Mitspielen“ führt zur gewählten Partie.
  Die Zusage erfolgt dort. Bei eigenen Terminen entfällt die Warnung,
  dass das Spiel nicht mehr offen ist.
  Im Raster kennzeichnen Personensymbol und gestrichelter Rand offene Spiele.
  Eigene Termine sind goldgelb, andere hellblau, Serien grau mit einem
  Streifen. Rote Schraffur zeigt eine Sperrung, Blau die aktuelle Wahl.
  Bei mehreren Ladefehlern gibt es einen gemeinsamen Knopf für den nächsten
  Versuch. Erfolgreich geladene Abschnitte bleiben benutzbar.

- **23.12.2026 (Plätze der Verwaltung am Telefon)**
  Unter 768 px führt das Segment „Belegung | Serien | Sperrungen“
  (`PlaetzeSegmente`, dieselben Ziele wie das Untermenü) statt der einzelnen
  Wechselknöpfe; die Hauptaktion bleibt im Kopf. Schmale Kacheln zeigen den
  Titel vom Wortanfang an. Ob der Platzkopf Name oder Nummer zeigt,
  entscheidet die Breite der Spalte (wie bei den freien Stunden).

- **22.12.2026 (Vereinsmotive)**
  `Vereinsbild` nutzt dieselben zwölf Panoramen wie die Apps. Sie liegen
  in `packages/ui/assets/panoramen/drawable-nodpi`. Die Illustrationen
  entstanden mit Higgsfield nach einer Beschreibung der Anlage. Sandplatz,
  grüner Windschutz, helle Bänke und der Himmel am Abend greifen das
  Vereinsfoto auf. Die Motive sind dekorativ, Text und Aktionen stehen daneben.
  Auf Start wechseln sie je nach Jahreszeit und ab 17 Uhr zum Abendlicht.
  Im [Veranstaltungsdetail](bilder/veranstaltung-mobil.png) richtet sich das
  Bild nach Art und Titel. Im Detail und bei der Freischaltung wird das Bild
  einmal heller. In Listen und bei reduzierter Bewegung steht das Bild still.
  Das Regenmotiv begleitet den gemeinsamen Ladefehler. Platzpflege erscheint
  bei einer Sperrung der entsprechenden Kategorie.

- **22.12.2026 (Getränke, Veranstaltungen und Arbeitsdienst)**
  Der [Getränkekorb](bilder/getraenke-desktop.png) nennt Stückzahl,
  Sorten und Gesamtbetrag. Die Monatssumme ist
  davon getrennt. An der Theke bleiben der Name und die Summe sichtbar.
  Bei jedem Personenwechsel mit vollem Korb steht ein Hinweis an der
  Auswahl. Der Screenreader nennt die neue Person und die übernommene Summe.
  Nach einem Teilfehler bleiben abgelehnte und noch nicht gesendete
  Positionen im Korb. Fehlt bei einem Getränk die Bestätigung, nennt
  der Hinweis Sorte und Menge. Um doppelte Buchungen zu vermeiden,
  ist es danach nicht mehr ausgewählt. Die Getränkekarte lädt „Zuletzt“ neu.
  Der Prüfhinweis steht im Abschnitt „Zuletzt“, damit er auch am Telefon
  das Nachladen nicht verdeckt. Fehlt die Verbindung, bleibt der Korb
  sichtbar. Die Monatssumme wartet auf aktuelle Daten.
  Veranstaltungen unterscheiden Zusage und Warteliste. Beim Zurückkehren
  zum Tab wird der Wartelistenplatz erneut geprüft. Bei einer Zusage
  wechseln Sanduhr und Vorbehalt zu Haken und persönlichem Betrag.
  Nach Anmeldeschluss entfällt der Hinweis auf mögliches Nachrücken.
  Beim Arbeitsdienst zählen
  nur bestätigte Stunden im Balken. Angemeldete künftige Einsätze im selben
  Vereinsjahr stehen separat, ohne Warteliste und abgesagte Termine.
  Fehlende Stunden und ein möglicher Ersatzbetrag kommen aus dem Jahresstand.
  Bei erfülltem Soll zeigt die Karte das Dankeschön-Motiv.

- **23.12.2026 (Einstellungslisten)**
  Beiträge & Preise, Getränke, Rechtstexte und Thekengeräte zeigen ihre
  Liste wie „Allgemein“: Kopf in Kartengröße, Zeilen in derselben Karte,
  kein zweiter Rahmen.

- **22.12.2026 (Konto und Verwaltung)**
  Die Abrechnung ordnet Beträge dem jeweiligen Einzugstermin zu und
  unterscheidet vorgemerkte, laufende und wieder offene Beträge.
  Die Hauptaktion in den Finanzen richtet sich nach dem Stand des Einzugs.
  Nach einem Datumswechsel verschwindet die alte Vorschau, bis das
  passende Ergebnis vorliegt. Die Auswahl im Kopf der Mitgliedertabelle
  gilt für die sichtbare Seite und zeigt auch eine Teilauswahl an.

- **23.12.2026 (Mitgliederakte)**
  Jede Unterseite der Akte nennt unter dem Titel den Namen der Person, die
  Rückfrage beim Löschen den vollen Namen. „Rollen & Zugang“ führt mit
  „Rollen“ zur Karte „Rollen“ unter Mitgliedschaft (`#rollen`).

- **22.12.2026 (Rückmeldung)**
  Nach der Freischaltung beginnt ein eigener Abschnitt „Freiwillige Angaben“
  mit dem Ausstieg „Direkt zum Start“. Bei einer fehlerhaften Eingabe
  erhält das erste betroffene Feld den Fokus. Die Glocke zählt ungelesene
  Nachrichten. Öffnen setzt sie auf gelesen. Ein Schalter blendet die
  Markierungen der neuen Zeilen gemeinsam aus oder wieder ein. Allein das
  Umschalten ändert den Lesestatus nicht.

- **23.12.2026 (Schrift)**
  Die Systemschrift der Apps gibt es im Web nicht mehr. `--font-system` steht
  hier für DM Sans (`neues-design.css`), damit auch die älteren Regeln aus
  `ios-stil*.css` dieselbe Schrift zeigen. Ein E2E-Test prüft jeden sichtbaren Text.

- **22.12.2026 (Vereinsbilder und Bewegung)**
  Die [Anmeldung](bilder/anmeldung-desktop.png) zeigt ab 768 × 900 px den Sandplatz
  im Abendlicht. Der Logoball springt einmal beim Absenden. Die Weiterleitung
  wartet auf die Anmeldung, die Animation darf jederzeit enden. Postfach,
  abgelaufener Link und fehlender Zugang haben je ein ruhendes Motiv.
  Die [Buchungsbestätigung](bilder/gebucht-mobil.png) zeigt Platz, Zeit und
  Aktionen sofort. Der Ball landet
  nach 350 ms und ruht nach 620 ms. Bei reduzierter Bewegung steht das
  Schlussbild von Anfang an. Die SVGs in `packages/ui/assets/motive` sind
  auch die Vorlagen für iOS und Android. Nach Änderungen erzeugt
  `pnpm --filter @tcm/ui build:bilder` die gemeinsamen PNGs für beide Apps.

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
  stehen die Aktionen einer Sperrung unter dem Text und dürfen umbrechen, ihr
  Text nicht. „Wirklich aufheben“ bekommt den Fokus und rückt über die Navigation.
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

- **16.12.2026 (Verein):** Arbeitsdienste stehen nur im Reiter
  Arbeitsdienst, nicht mehr in der Liste der Veranstaltungen und nicht unter
  „Deine Anmeldungen“, wie in iOS und Android. Die Legende dort nennt nur
  noch „Du bist angemeldet“.
- **14.12.2026 (Ideen & Fehler, TCM-99):** Ideen stehen als Karte je Idee
  (Entwurf B) mit der Herz-Kapsel unten rechts, nicht als Zeilen einer Gruppe
  und nicht mit einer Kachel links. Das Herz ist Vereinsblau, nicht Rot; beim
  Tippen springt es kurz. Die Verwaltung sieht Ideen und Fehler als schlichte
  Tabelle in den Einstellungen unter „System“, ohne Detail rechts, ohne Stand
  und ohne Antwort; einzige Aktion ist „Entfernen“.
- **17.12.2026 (Konto):** Persönliche Daten sind von der Übersicht aus
  erreichbar. Die Einstellungen zeigen das Erscheinungsbild. Am Telefon steht
  der Rückweg neben der Glocke, der Titel darunter. Stammdaten nutzen die
  Kästen wie im Onboarding. Löschhindernisse stehen als Liste untereinander.
  Die Geldkarte hat eine einfarbige Fläche ohne Schatten. Vor dem Vorschlagen
  einer Idee steht, wer den Namen sieht. Ab zehn Ideen gibt es eine Suche
  über Titel und Beschreibung.
- **17.12.2026 (Mandat im Konto, TCM-123):** Ohne Mandat ist die ganze Karte
  „Offen“ im Konto und in der Abrechnung rot, mit „Kein Mandat,
  Lastschrifteinzug nicht möglich. Bitte Mandat hinzufügen.“ und dem weißen
  Knopf „Mandat hinzufügen“. Unter „Bankverbindung & Mandat“ fügt die Person ihr
  Mandat im Blatt hinzu oder wechselt es; was sich dabei ändert (altes Mandat
  widerrufen, laufende Einzüge), steht vor dem Formular.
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
  mindestens zwei eigenen, nicht stornierten Entnahmen im laufenden Monat. Am Rechner reicht die Klickfläche des Plus bis an den Kachelrand.
- **18.12.2026 (ohne Familie, TCM-125):** Ein Konto ist eine Person. Im Web
  gibt es weder „Familie“ im Konto noch „Buchen für“, „Mitspielen für“ oder
  „Für“ im Verein; Spiele und Termine sind die eigenen. Der Antrag aus dem
  Konto gilt nur für einen selbst. Wer kein Mitglied ist, sieht auf Start,
  Plätzen und Getränken den Leerzustand mit „Mitglied werden“. Bis die
  Datenbank folgt (TCM-128, TCM-129), bleiben die Verwaltung (Vertretung und
  Zahler in der Akte, Einzug), der Hinweis „Dein Elternteil richtet dein
  Konto ein“, auf der Kontoübersicht („zahlt …“) und in den Hinweisen von
  Abrechnung und Mandat, wer für einen zahlt, und in der Abrechnung die
  Forderungen der Personen, für die man selbst zahlt.
- **18.12.2026 (ohne Vertretung, TCM-128):** Ein Antrag gilt für eine
  Person. Zeigt der Geburtstag im öffentlichen Formular eine minderjährige
  Person, erscheint die Gruppe „Erziehungsberechtigte Person“ mit Name und
  Zustimmung (Schalter); die Adresse heißt dann „E-Mail für Rückfragen“
  (gern die der Eltern), eine eigene ist freiwillig. In den Anträgen steht
  rechts ein Block „Aufnehmen“ mit Ablehnen und „Antrag ist Spam“; die Akte
  zeigt „Erziehungsberechtigt“ und die Kontaktadresse, wenn sie nicht die
  eigene der Person ist. Die Akte eines Mitglieds hat die Karte „Rollen“
  ohne Vertretung. Kinder richten ihr Konto im normalen Onboarding selbst
  ein; „Dein Elternteil richtet dein Konto ein“ und der Zugangsgrund
  „pausiert“ entfallen.
- **18.12.2026 (ohne Zahler, TCM-129):** Jede Person zahlt selbst. Damit
  entfällt der Zwischenstand aus TCM-125: Die Akte hat keinen Block „Wer
  zahlt“ mehr, „Wieder aufnehmen“ fragt nur Beginn und Beitragsart, die
  `Personensuche` ist weg. Kontoübersicht, Abrechnung und Mandat zeigen nur
  die eigene Person, ohne Namen an den Posten. Im Einzug heißt die Karte
  „Lastschriften“ (`.ez-lastschriften`), Vorschau und Liste zählen je
  Person. Auch eine minderjährige Person erteilt ihr Mandat selbst.
- **19.12.2026 (ein Kontotyp):** Das Konto prüft nicht, ob jemand
  minderjährig ist. Das Feld Kontoinhaber ist für jede Person leer, ohne
  Vorschlag und ohne Autofill; darunter steht „So, wie er bei der Bank
  steht. Das Konto kann auch jemand anderem gehören, zum Beispiel einem
  Elternteil.“ (`MANDAT_INHABER_HINWEIS`). Der Knopf bleibt gesperrt, bis
  ein Name dasteht.
- **22.12.2026 (Verwaltung, TCM-134):** Was nur die Datenbank konnte, hat
  jetzt eine Oberfläche: Schlüssel und Pfand, „Sperre aufheben“ am Mandat,
  Beitragsgemeinschaft, „Zahlung zurücknehmen“ und „Erlass zurücknehmen“ im
  Detail der Forderung, „Anteil im Eintrittsjahr“ und Rechtstexte. Die
  Forderungen am Mitglied führen in die Finanzen und öffnen dort das Detail
  (`?forderung=<id>`), damit Verlauf und Handgriffe nur an einer Stelle
  stehen. Ein Blatt aus einer Karte der Mitgliedsseite steht im Code neben
  der Karte, nicht darin; sonst gelten für seine Felder die Regeln der Karte.
- **25.12.2026 (Bewegung der Eingabefelder):** Lucas hat an einer anklickbaren
  Vorschau „rutscht hoch“ gewählt (Regeln unter „Textfeld im Kasten“,
  Abschnitt 3). Mitgezogen: Alle Kästen mit Textfeld haben den Rand
  `--rahmen` (vorher Anmeldung, PLZ/Ort im Antrag, Akte, Buchungsblatt,
  Anträge, Arbeitsdienst und Notiz heller), der kleine Name im Buchungsblatt
  ist 500 statt 600. Der Grund an einer Forderung und die Notiz für den
  Vorstand sind jetzt Kästen mit Namen statt Zeilen mit Platzhalter. Kästen
  neben einem höheren Nachbarn (mit Hinweis) stehen oben bündig, damit die
  Namen auf einer Höhe bleiben. Der Fehler zu IBAN und LK steht unter dem
  Kasten statt darin.
