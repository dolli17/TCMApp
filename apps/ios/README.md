# TC Muckensturm – native iOS-App

Grundgerüst der nativen App (Swift 6, SwiftUI, iOS 17+, nur iPhone, Hochformat, Deutsch).
Sie hat die frühere Expo-App abgelöst (gleiche Bundle-ID). Web und Supabase bleiben.

Die Expo-App (`apps/mobile`) ist aus dem Repo entfernt. Verweise wie „wie `apps/mobile/…`“ hier
und in den Quelltexten nennen die Vorlage der Portierung; nachlesen lässt sie sich in der
Git-Historie (`git show 9097399:apps/mobile/…`).

| Anmeldung | Home, hell | Home, dunkel |
|---|---|---|
| ![Anmeldung](docs/anmelden.png) | ![Home hell](docs/home-leer-hell.png) | ![Home dunkel](docs/home-leer-dunkel.png) |

Home zeigt das Seed-Konto `mitglied@tcm.local` ohne eigene Buchungen (Leerzustand „Noch nichts
geplant“).

## Design „Stitch“

Der Name stammt von den Entwürfen „Stitch“ (inzwischen gelöscht). Maßstab ist heute die App selbst,
beschrieben in `docs/design/ios-stil.md` (Repo-Wurzel); die Farben und Größen kommen aus
`packages/ui` (`Tokens.swift`). Die Regeln, die über jedem einzelnen Entwurf stehen:

- **Weißer Grund**, auch auf den Anmeldeseiten; hell oder dunkel folgt dem Erscheinungsbild.
- **Kräftiges Blau genau einmal pro Screen:** die eine Hauptaktion, der gewählte Tag, ein Fortschrittsbalken.
- **Hellblau** (`blueSoft` mit `blueInk`) für Zweitknöpfe, Ausgewähltes, Zähler, „Mitspieler gesucht“.
- **Gelb heißt „deins“** und steht nur im `DeinMarker`, am eigenen Chip, im eigenen Block des
  Belegungsplans und am Zähler der Glocke – nie als Knopf, Auswahl oder Status.
- **Rot nur fürs Zerstörende;** rot gefüllt nur als Bestätigung neben einem neutralen „Doch nicht“.
- **Knöpfe** sind überall dieselben Pillen aus `Bildschirme/Knoepfe.swift`: `Knopf` bzw.
  `.buttonStyle(.knopf(…))` in den Stufen `haupt`, `zweit`, `leise`, `gefahr`, `gefahrLeise` und den
  Höhen 40, 52, 56. Dort liegen auch `DeinMarker`, `BlaueMarke`, `auswahlPille` und `SegmentLeiste`.
- **Schrift:** Space Grotesk (`Schrift.display`) für Titel, Uhrzeiten, Zahlen, Kicker und Knöpfe,
  DM Sans (`Schrift.text`) für Fließtext.

Die Startseite zeigt nur noch: nächster eigener Termin, „Platz buchen“ und „Getränk eintragen“,
„Jetzt frei“, „Offene Spiele“ und einen Streifen zur nächsten Veranstaltung.

> Die Bildschirmfotos weiter unten stammen bis auf Anmeldung, Home und Belegungsplan noch aus der
> Zeit vor dem Design „Stitch“; die Abläufe stimmen, das Aussehen nicht mehr.

## Voraussetzungen

- Xcode 26 (getestet mit 26.3, Simulator-Runtime iOS 26.3)
- [XcodeGen](https://github.com/yonaskolb/XcodeGen): `brew install xcodegen`
- Für die Konfiguration „Lokal“: der lokale Supabase-Stack (`pnpm db:start` im Repo)

Ist Xcode nicht per `xcode-select` aktiv, vor jeden Xcode-Befehl
`DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` setzen (unten immer mit angegeben).

## Projekt erzeugen

`project.yml` ist die Quelle. Das `.xcodeproj` wird erzeugt und nicht eingecheckt:

```bash
cd apps/ios
scripts/lokal-konfigurieren.sh   # einmalig: Konfiguration/Lokal.geheim.xcconfig anlegen
xcodegen generate
open TCMuckensturm.xcodeproj     # optional
```

Nach jeder Änderung an `project.yml` oder an neuen/gelöschten Dateien erneut `xcodegen generate`.

## Bauen und testen

```bash
cd apps/ios
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
xcrun simctl list devices available          # ein iPhone auswählen

# Tests (Konfiguration Lokal)
xcodebuild test -project TCMuckensturm.xcodeproj -scheme TCMuckensturm \
  -destination 'platform=iOS Simulator,name=iPhone 17' -derivedDataPath build/DerivedData

# Dieselben Tests im optimierten Build, so wie TestFlight baut
scripts/test-optimiert.sh

# Dev-Build für den Simulator, installieren und starten
xcodebuild build -project TCMuckensturm.xcodeproj -scheme "TCMuckensturm Dev" -configuration Dev \
  -destination 'platform=iOS Simulator,name=iPhone 17' -derivedDataPath build/DerivedData
xcrun simctl boot "iPhone 17"
xcrun simctl install booted build/DerivedData/Build/Products/Dev-iphonesimulator/TCMuckensturm.app
xcrun simctl launch booted de.tcmuckensturm.app.dev
xcrun simctl io booted screenshot docs/anmelden.png
```

Die Tests laufen in der App als Host. Sie decken ab: `Umgebung` (Info.plist-Werte, Rückleitung), den
Schlüsselbund-Speicher gegen den echten Simulator-Schlüsselbund (eigener Test-Dienst, auch mit
App Group), die Zuordnung der Anmeldefehler (dieselben Fälle wie
`packages/core/src/anmeldefehler.test.ts`), die Start-Logik als reine Funktion, die Auswertung der
Passwort-Links (dieselben Fälle wie `apps/mobile/src/lib/passwortlink.test.ts`), Passwortregeln und
den Ablauf beim Öffnen eines Links, die Token-Farben hell/dunkel und das Laden der Schriften.
Dazu der Swift-Kern gegen **jeden Fall** der Golden Files
in `packages/core/golden/` (`KernGoldenTests`, Ordner als Testressource eingebunden), weitere
Kern-Fälle aus den Vitest-Tests (`KernTests`), das Decoding der Home-Modelle mit Beispiel-JSON
(`StartdatenTests`), die View-Logik von Home, Glocke und Neuigkeiten (`HomeLogikTests`), das Konto (`KontoTests`),
das Onboarding (`OnboardingTests`) und Push (`PushTests`).

**Screens, Datenschicht und Push ohne Netz.** Alles Weitere läuft gegen eine Attrappe statt gegen
Supabase (`TCMuckensturmTests/Hilfen/Attrappe.swift`): ein `URLProtocol` in der `URLSession` des
Supabase-Clients beantwortet jede RPC aus `TCMuckensturmTests/Antworten/<rpc>.json`, sonst mit dem Beispiel aus
`packages/core/src/beispiele` (im Test-Bundle als `beispiele`), schreibt die Anfragen mit und lässt sich je Test umstellen (Fehler der Datenbank, kein Netz, hängt, abgelaufene
Sitzung). Die eigenen Antworten sind von Hand gepflegt, mit denselben Namen und Feldern wie die Beispiele;
ihre Daten wandern beim Lesen mit, sodass der Aufnahmetag
immer „heute“ ist.

- `Bildschirme/*BildschirmTests`: jeder Screen und jedes Blatt gerendert, hell und dunkel, in den
  Zuständen geladen, leer, Fehler und lädt – das Gegenstück zu den Roborazzi-Tests in
  `apps/android`. `Hilfen/Buehne.swift` hängt die Ansicht in ein eigenes Fenster (402 × 874),
  wartet auf die erwarteten Texte im Accessibility-Baum und prüft, dass das Bild nicht leer und
  dunkel dunkler als hell ist. Es gibt bewusst **keinen Referenzbild-Vergleich** (keine neue
  Abhängigkeit, kein Flattern zwischen Simulator-Versionen); die Bilder hängen als Anhang am
  Testergebnis und landen mit `TEST_RUNNER_TCM_SCREENSHOTS=<Ordner>` zusätzlich als PNG dort.
- `Daten/DatenschichtTests`: jede Abfrage aus `Daten/` und `Verwaltungsdaten` – RPC-Name, Parameter,
  Dekodierung, Fehlerfälle (PostgREST-Fehler, Netz, kaputte Antwort, abgelaufenes Token).
- `Daten/SitzungTests`: die Weiche (Tabs, Onboarding, kein Zugang), abgelaufene Sitzung mit und
  ohne Erneuerung, An- und Abmelden, Passwortlink.
- `Daten/PushAnmeldungTests`: Marke an- und abmelden, auffrischen, Tippen auf eine Mitteilung –
  über die Naht `PushGeraet` ohne Systemdialog und ohne APNs; `PushNavigationTests` öffnet die
  Ziele in den echten `HauptTabs`.

Abdeckung messen: dieselbe Zeile mit `-enableCodeCoverage YES`, danach
`xcrun xccov view --report --json <Ergebnis.xcresult>`.

### Screenshots gegen den lokalen Stack

Ohne den Simulator von Hand zu bedienen: Das Scheme `TCMuckensturm Lokal anmelden` (UI-Test
`LokalAnmeldenUITests`) meldet die Konfiguration Lokal mit dem Seed-Konto an
(`mitglied@tcm.local`, Passwort aus `supabase/seed.sql`; andere Werte über `TCM_EMAIL` /
`TCM_PASSWORT`). Die Sitzung bleibt im Schlüsselbund, danach geht der Rest mit `simctl`:

```bash
xcodebuild test -project TCMuckensturm.xcodeproj -scheme "TCMuckensturm Lokal anmelden" \
  -destination 'platform=iOS Simulator,name=iPhone 17' -derivedDataPath build/DerivedData
xcrun simctl ui booted appearance dark       # oder light
xcrun simctl launch booted de.tcmuckensturm.app.lokal
xcrun simctl io booted screenshot docs/home-leer-dunkel.png
```

`pnpm verify` im Repo-Wurzelverzeichnis berührt `apps/ios` nicht. Die Unit-Tests laufen im CI-Job `ios` (macOS-Runner),
sobald ein PR `apps/ios`, die Golden Files oder die Tokens ändert.

## Konfigurationen

| Konfiguration | Supabase | Bundle-ID | Name auf dem Home-Bildschirm | URL-Schema | SITE_URL |
|---|---|---|---|---|---|
| `Lokal` | lokaler Stack (`127.0.0.1:54321`), Werte aus `Konfiguration/Lokal.geheim.xcconfig` (gitignored) | `de.tcmuckensturm.app.lokal` | TCM Lokal | `tcmlokal` | – |
| `Dev` | Dev-Projekt, Werte in `Konfiguration/Dev.xcconfig` (öffentlicher Publishable Key) | `de.tcmuckensturm.app.dev` | TCM Dev | `tcmdev` | `https://dev.tennisclub-muckensturm.de` |
| `Prod` | **TODO** – Werte fehlen noch, der Build zeigt den Hinweis „Konfiguration fehlt“ | `de.tcmuckensturm.app` | TC Muckensturm | `tcm` | `https://app.tennisclub-muckensturm.de` |

- Werte stehen in `Konfiguration/*.xcconfig` und kommen über die `Info.plist` (`TCMSupabaseURL`,
  `TCMSupabaseKey`, `TCMSiteURL`, `TCMAppGroup`, `TCMURLSchema`) in die App (`App/Umgebung.swift`).
- In xcconfig beginnt mit `//` ein Kommentar. Adressen deshalb als `https:/$()/beispiel.de`.
- `scripts/lokal-konfigurieren.sh` liest `apps/web/.env.local` und nimmt die Werte nur, wenn die
  Adresse lokal ist. „Lokal“ läuft so nie gegen Dev oder Prod. Von
  Hand geht es mit `Konfiguration/Lokal.geheim.xcconfig.example`.
- Schemes: `TCMuckensturm` (Run/Test mit Lokal, Archive mit Dev), `TCMuckensturm Dev` (Run/Archive mit Dev).
- Team `93Z2KKGMV7`, automatisches Signieren.
- Entitlements (`TCMuckensturm/TCMuckensturm.entitlements`): App Group `group.<Bundle-ID der App>`
  (für Prod also `group.de.tcmuckensturm.app`, auch in der Widget-Erweiterung), zugleich Access Group des Schlüsselbunds;
  Associated Domains `applinks:app.tennisclub-muckensturm.de` und `applinks:dev.tennisclub-muckensturm.de`.

## Passwort vergessen und setzen

| Passwort vergessen | Passwort festlegen | Anderes Konto angemeldet |
|---|---|---|
| ![Passwort vergessen](docs/passwort-vergessen.png) | ![Passwort festlegen](docs/passwort-setzen.png) | ![Rückfrage](docs/passwort-rueckfrage.png) |

Wie `apps/mobile/app/passwort-vergessen.tsx` und `passwort-setzen.tsx`, Texte wortgleich.

- **Anfordern** (`Bildschirme/Anmeldung/PasswortVergessenBildschirm.swift`): `resetPasswordForEmail`
  mit `redirectTo` = `<SITE_URL>/passwort-setzen` (Universal Link), ohne SITE_URL (Lokal)
  `<URL-Schema>://passwort-setzen`. Die Erfolgsmeldung ist immer dieselbe, egal ob es die Adresse
  gibt. Nur Störungen (kein Netz, Server) werden gemeldet, „zu viele Versuche“ nicht – das meldet
  Auth nur für Adressen, die es gibt. Das Ziel muss in der **Redirect-Allowlist** des
  Supabase-Projekts stehen (lokal: `supabase/config.toml`, Cloud: Dashboard).
- **Link** (`App/Passwortlink.swift`, reine Funktion): angenommen werden
  `https://app.tennisclub-muckensturm.de/passwort-setzen…`, `https://dev.…/passwort-setzen…` und nur
  in `Lokal` (ohne SITE_URL) `tcmlokal://passwort-setzen`. Über `tcm://` und `tcmdev://` nimmt die App
  keinen Passwort-Link an: Diese Schemata kann jede andere App auch anmelden, der Link mit Token
  landete womöglich dort (Security-Audit). Ausgewertet wie `passwortlink.ts`:
  `?token_hash=…&type=invite|recovery`, übergangsweise die Sitzung im Fragment (S20), Fehler im Link.
  Universal Links brauchen die `apple-app-site-association` im Web (Spur N3).
- **Einlösen und setzen** (`App/Sitzung.swift`, `App/PasswortAblauf.swift`,
  `Bildschirme/Anmeldung/PasswortSetzenBildschirm.swift`): `verifyOTP(tokenHash:type:)` bzw.
  `setSession` mit 15 s Frist, dann neues Passwort (mindestens acht Zeichen, zweimal gleich),
  `update(user:)`, danach in die Weiche. Solange ein Link offen ist, liegt „Passwort festlegen“
  über der Weiche. Jeder neue Link beginnt dort von vorn (`Sitzung.linkRunde`).
- **Ohne neues Passwort nicht in die App:** Der Link meldet schon an. „Zurück“ meldet deshalb ab und
  führt zur Anmeldung; nach einem Neustart steht „Passwort festlegen“ wieder da. Die Sperre
  (`LinkSperre`) liegt neben der Sitzung im Schlüsselbund der App Group und übersteht wie diese auch
  eine Neuinstallation; solange sie steht, laden und zeigen die Widgets nichts.
- **Anderes Konto angemeldet** (Security-Audit, Login-CSRF): Die App meldet nicht still ab, sondern
  fragt „Du bist als … angemeldet. Mit diesem Link meldest du dich ab und setzt das Passwort für ein
  anderes Konto. Fortfahren?“. Abbrechen verwirft den Link, Fortfahren meldet über
  `Sitzung.abmelden()` ab. Ein `token_hash` verrät das Konto nicht, deshalb fragt die App bei jeder
  bestehenden Anmeldung. Beim Fragment-Link ebenso: Die Nutzer-ID darin ist ungeprüft, ein Angreifer
  kann die des Opfers hineinschreiben.
- Der Client nutzt `flowType: .implicit` wie supabase-js in der Expo-App. Mit PKCE (Vorgabe von
  supabase-swift) hinge der Link an einem Schlüssel auf dem anfordernden Gerät.

Bildschirmfotos ohne Klicks (nur Debug, also `Lokal`): `-TCMPasswortVergessen` öffnet „Passwort
vergessen“, `-TCMLink <url>` öffnet einen Link wie `onOpenURL`. `xcrun simctl openurl` geht auch,
iOS fragt beim eigenen Schema aber erst „In ‚TCM Lokal‘ öffnen?“.

```bash
xcrun simctl launch booted de.tcmuckensturm.app.lokal -TCMPasswortVergessen
# token_hash aus Mailpit (http://127.0.0.1:54324) nach "Passwort vergessen"
xcrun simctl launch booted de.tcmuckensturm.app.lokal -TCMLink "tcmlokal://passwort-setzen?token_hash=<hash>&type=recovery"
```

## Konto

| Konto, hell | Konto, dunkel | Einstellungen, hell | Einstellungen, dunkel |
|---|---|---|---|
| ![Konto hell](docs/konto-hell.png) | ![Konto dunkel](docs/konto-dunkel.png) | ![Einstellungen hell](docs/konto-einstellungen-hell.png) | ![Einstellungen dunkel](docs/konto-einstellungen-dunkel.png) |
| ![Meine Daten hell](docs/konto-daten-hell.png) | ![Meine Daten dunkel](docs/konto-daten-dunkel.png) | ![Kündigung dunkel](docs/konto-kuendigen-dunkel.png) | |
| ![Tennis hell](docs/konto-tennis-hell.png) | ![Tennis dunkel](docs/konto-tennis-dunkel.png) | ![Tennis gespeichert hell](docs/konto-tennis-uebersicht-hell.png) | ![Tennis gespeichert dunkel](docs/konto-tennis-uebersicht-dunkel.png) |

| Ohne Mandat, hell | Ohne Mandat, dunkel | Mandat wechseln |
|---|---|---|
| ![Ohne Mandat hell](docs/mandat-konto-ohne-hell.png) | ![Ohne Mandat dunkel](docs/mandat-konto-ohne-dunkel.png) | ![Mandat wechseln](docs/mandat-wechseln-hell.png) |

Wie `apps/mobile/app/(tabs)/konto.tsx` mit seinen Blättern, Texte wortgleich (`Bildschirme/Konto/`).
Gelesen und geschrieben wird nur über RPCs (`Daten/Kontodaten.swift`): `mein_profil`, `meine_forderungen`,
`mein_beitrag`, `mein_mandat`, `mandat_vorschau`, `mandat_erteilen`, `meine_lastschriften`, `meine_entnahmen`, `mein_arbeitsdienst`, `meine_merkmale`,
`person_aendern` (nur geänderte Felder, `""` leert; auch Notfallkontakt und Tennis), `merkmal_setzen`,
`merkmal_entfernen`, `kuendigen`, `kuendigung_zuruecknehmen`, `konto_loeschen_pruefen`, `konto_loeschen`.

- **Für wen?** (`Bildschirme/Umschalter.swift`, `Daten/Handeln.swift`): Hat `ich` weitere Personen
  (`vertretung` oder `zahler`), steht oben im Konto der Umschalter. Die Wahl geht als Kopf `x-tcm-person`
  an die RPCs mit `kopf.wirkt` aus `docs/native/app-api.json`; bei `zahler` nur an `mein_beitrag` und
  `meine_forderungen` („Nur Abrechnung“). Darunter „Du handelst für …“ mit „Zurück zu mir“. Lehnt die
  Datenbank den Kopf ab, springt die App auf die eigene Person zurück und lädt `ich` neu. Plätze, Verein,
  Konto und Onboarding folgen der Wahl. Ohne eigene Mitgliedschaft (Elternteil, ausgetreten) fragt die
  Startseite keine RPCs für Mitglieder und zeigt statt Schnellaktionen, Jetzt frei und Offene Spiele den
  Hinweis „Plätze buchen und Getränke eintragen können nur Mitglieder.“ Die Startseite zeigt die eigene Person und dazu die nächsten
  Termine der vertretenen Kinder („Für Kai“), je Kind mit Kopf abgefragt, nur für Kinder mit laufender
  Mitgliedschaft. Unter der Karte steht je Person höchstens ein Termin; eine Veranstaltung mehrerer
  Geschwister steht einmal da („Für Kai (Warteliste), Lina“). Geprüft in `KopfTests`,
  `UmschalterTests`, `HomeVertretenTests`, `UmschalterBildschirmTests` und `SchlussBildschirmTests`.

| Für mich | Für ein Kind | Startseite mit Kindern |
|---|---|---|
| ![Für mich](docs/umschalter-konto-ich-hell.png) | ![Für Kai](docs/umschalter-konto-kai-hell.png) | ![Startseite](docs/umschalter-start-kinder-hell.png) |

- **Mandat (TCM-123):** Fehlt es und ist etwas offen, ist die Karte „Offen“ rot und führt zum Formular
  (`Kern/Mandatregeln.swift`, geprüft gegen die Golden Files). Unter „Bankverbindung & Mandat“ fügt die
  Person ihr Mandat hinzu oder wechselt es, mit den Feldern des Onboardings (`MandatFelder`). Das Mandat ist
  immer das eigene: Von der Seite eines Kindes führt der Knopf ins eigene Konto (`MandatBildschirmTests`).
- **Profilkopf, Abrechnung, Arbeitsdienst:** jede Quelle lädt für sich, Fehler mit „Erneut versuchen“,
  Pull-to-refresh, stilles Nachladen beim Zurückkehren auf den Tab.
- **Meine Daten, Notfallkontakt:** vor dem Senden geprüft wie `memberProfileSchema` (`Kern/Profil.swift`,
  Fälle aus `schemas.test.ts` in `KontoTests`); der Fehler steht am Feld. Abweichung: Für zu lange Eingaben
  zeigt zod einen englischen Text, nativ steht „Höchstens N Zeichen.“
- **Tennis:** LK und nuLiga-ID. Die Zeile zeigt den Stand („LK14,5 · nuLiga 12345678“ oder „Noch keine
  Angaben“), gespeichert über `person_aendern`. Prüfung in `TennisLogik` (`TennisLogikTests`), gegen den
  lokalen Stack in `KontoTennisUITests`.
- **Einwilligungen** (`meine_merkmale`, nur selbst pflegbare), **Bankverbindung & Mandat** (siehe oben,
  IBAN nur mit den letzten vier Stellen), **Mitgliedschaft kündigen beantragen** (`Kern/Kontoloeschung.swift`).
- **Passwort ändern:** neu gegenüber der Expo-App, mit denselben Regeln wie „Passwort festlegen“
  (`PasswortRegeln`, `Sitzung.passwortSpeichern(_:imKonto:)`). Ist die Sitzung weg (401,
  `session_not_found`), steht hier „Bitte melde dich neu an und versuch es dann noch einmal.“ statt
  des Satzes vom abgelaufenen Mail-Link.
- **Erscheinungsbild** System/Hell/Dunkel in `UserDefaults` (`erscheinungsbild`), gesetzt in `StartAnsicht`.
- **Abmelden** mit Rückfrage über `Sitzung.abmelden()`.
- **Ideen & Fehler** (TCM-102, Gruppe „App“, nur im eigenen Konto): „Ideen“ öffnet die Liste
  (`IdeenBildschirm`): „Beliebt | Neu“, je Idee eine Karte mit ganzer Beschreibung, Datum oder „Deine Idee“
  und der Herz-Kapsel. Die Stimme wechselt sofort und springt bei einer Ablehnung zurück
  (`IdeenLogik`). „Idee vorschlagen“ und „Fehler melden“ öffnen dasselbe Blatt (`RueckmeldungBlatt`)
  mit „Idee | Fehler“. RPCs `ideen`, `idee_stimme_setzen`, `rueckmeldung_anlegen` (mit `p_plattform`
  `ios` und der Version der App) in `Daten/Ideendaten.swift`, immer ohne Kopf. Geprüft in
  `IdeenLogikTests`, `IdeendatenTests` und `IdeenBildschirmTests` (auch große Schrift), dazu am
  14.12.2026 im Simulator gegen den lokalen Stack. Das Herz springt per Symbol-Effekt (`.bounce`);
  ein `keyframeAnimator` blieb dort ohne sichtbare Bewegung. Die Bilder unten stammen aus
  `IdeenBildschirmTests` (Attrappe, `TEST_RUNNER_TCM_SCREENSHOTS`).

  | Ideen, hell | Ideen, dunkel | Blatt, hell | Blatt, dunkel |
  |---|---|---|---|
  | ![Ideen hell](docs/ideen-hell.png) | ![Ideen dunkel](docs/ideen-dunkel.png) | ![Blatt hell](docs/ideen-blatt-hell.png) | ![Blatt dunkel](docs/ideen-blatt-dunkel.png) |
- `CHARGE_KIND_LABEL` und `merkmalBeschreibung` sind gegen die Golden Files geprüft (`KontoTests`).

Bildschirmfotos ohne Klicks (nur Debug): `-TCMTab konto` öffnet den Tab, `-TCMKontoBlatt daten|notfall|tennis|einwilligungen|bank|passwort|loeschen`
ein Blatt, `-TCMKontoRollen einstellungen` rollt zu den Einstellungen.

```bash
xcrun simctl launch booted de.tcmuckensturm.app.lokal -TCMTab konto -TCMKontoBlatt daten
```

## Plätze

| Belegungsplan | Buchen | Eigene Buchung |
|---|---|---|
| ![Raster hell](docs/plaetze-raster-hell.png) | ![Buchen hell](docs/plaetze-buchen-hell.png) | ![Eigene Buchung hell](docs/plaetze-eigene-buchung-hell.png) |
| ![Raster dunkel](docs/plaetze-raster-dunkel.png) | ![Buchen dunkel](docs/plaetze-buchen-dunkel.png) | ![Eigene Buchung dunkel](docs/plaetze-eigene-buchung-dunkel.png) |

| Spiele | Offene zuerst | Leer |
|---|---|---|
| ![Spiele hell](docs/plaetze-spiele-hell.png) | ![Offene zuerst hell](docs/plaetze-spiele-offen-hell.png) | ![Leer hell](docs/plaetze-spiele-leer-hell.png) |
| ![Spiele dunkel](docs/plaetze-spiele-dunkel.png) | ![Offene zuerst dunkel](docs/plaetze-spiele-offen-dunkel.png) | ![Leer dunkel](docs/plaetze-spiele-leer-dunkel.png) |

Wie `apps/mobile/app/(tabs)/plaetze/`, Texte wortgleich (`Bildschirme/Plaetze/`).

- **Belegungsplan:** die einzige Übersicht – Tagesleiste bis `vorlauf_tage`, darunter das Raster
  (Plätze als Spalten, Uhrzeiten als Zeilen); ein Tipp auf eine freie Fläche wählt Platz und Beginn,
  gebucht wird über die Leiste unten. Pull-to-refresh, stilles Neuladen beim
  Zurückkehren in den Vordergrund. Realtime über den Kanal `plan-<datum>`, höchstens einmal pro
  Sekunde neu geladen.
- **Buchen** (`Buchungsblatt.swift`): Art, Mitspieler aus `verzeichnis`, Gäste, „Mitspieler
  gesucht“, Kontingent (`mein_kontingent`), Fehler über `translateDbError`.
- **Eigene Buchung:** Mitspieler ändern, stornieren mit Grund (zweistufig), Serientermin absagen,
  Mitspielersuche umschalten; offene Spiele anderer: mitspielen.
- **Buchung ohne Namen** (TCM-120): Verbirgt der Verein die Namen, liefert `tagesplan` fremde Buchungen ohne
  Bucher und Mitspieler (`Platzplan.namenVerborgen`). VoiceOver liest im Raster „gebucht, Einzel“, das Blatt
  zeigt „Gebucht · Einzel“ ohne den Abschnitt „Spieler“. Wer Namen sieht, entscheidet nur die Datenbank.
- **Meine & offene Spiele** (`SpieleBildschirm.swift`, Umschalter oben unter dem Titel): „Deine Termine“
  aus `meine_buchungen` – als Bucher stornieren (`buchung_stornieren`), als Mitspieler austragen (`buchung_austragen`),
  beides nur bis Spielbeginn, über das Menü „…“ mit Rückfrage. Austragen storniert die ganze Buchung, das
  sagt die Rückfrage („Austragen und Buchung stornieren?“). „Offene Spiele“ aus `offene_spiele` mit
  Mitspielen (`buchung_mitspielen`). Danach laden beide Listen neu. Wer über „Mitspielen“ oder „Alle“ bei den
  offenen Spielen auf Home kommt, sieht die offenen Spiele oben (`PlaetzeZustand`, `zuPlaetze`). Logik in
  `SpieleLogik.swift` (`SpieleLogikTests`, Golden File `offenesSpielText`). Bildschirmfotos ohne Klicks:
  `-TCMTab plaetze -TCMPlaetze spiele|offen`.
- **Mitspielersuche „Nur für …“** (`Kern/Suchfilter.swift`, `SuchfilterTests`): Unter „Mitspieler
  gesucht“ lässt sich die Suche auf einen LK-Bereich (zwei Räder, 1,0–25,0 in 0,1-Schritten) und auf
  Alle/Damen/Herren einschränken – beim Buchen (`buchung_anlegen`, `p_partner_lk_von/_bis/_fuer`) und an
  der eigenen Buchung (`buchung_suche_setzen`, „Filter speichern“). Grenzen 1 und 25 gehen als `null`;
  ohne Einschränkung schickt die App die neuen Parameter gar nicht. Den aktuellen Filter liefert
  `tagesplan`, offene Spiele zeigen ihn als Zusatz („LK 10–16 · Herren“, auch auf Home). Durchgesetzt
  wird er in der Datenbank (`offene_spiele`, `buchung_mitspielen`). Bilder: UI-Test `SuchfilterUITests`, braucht
  heute um 17:00 Platz 1 frei. `testBuchungsblattMitFilter` bucht nichts; `testBuchenMitFilter` bucht nur
  mit `TEST_RUNNER_TCM_BUCHEN=1` wirklich, prüft den Filter bei den offenen Spielen und an der eigenen
  Buchung (aus `tagesplan`) und storniert danach wieder.

  | Nur für …, hell | dunkel | Offene Spiele, hell | dunkel |
  |---|---|---|---|
  | ![Suchfilter hell](docs/plaetze-suchfilter-hell.png) | ![Suchfilter dunkel](docs/plaetze-suchfilter-dunkel.png) | ![Spiele mit Filter hell](docs/plaetze-spiele-suchfilter-hell.png) | ![Spiele mit Filter dunkel](docs/plaetze-spiele-suchfilter-dunkel.png) |
- **Sperren und Umsetzen** (mit Platzrechten): zweistufig, wenn Buchungen im Weg liegen
  (`sperrung_anlegen`/`sperrung_aendern`, `buchung_umsetzen`).
- **Logik:** neue Kernfunktionen in `Kern/Platzplan.swift` (aus `@tcm/core`, gegen die Golden Files
  `freeGaps`, `startInGap`, `occupancyLabel`, `namenVerborgen`, `blockingLabel`, `checkPlayers`, `missingPlayers`,
  `otherPlayersLabel`, `umsetzZiele` geprüft: `PlatzplanGoldenTests`), Ansichtslogik als reine
  Funktionen in `PlaetzeLogik.swift` (`PlaetzeLogikTests`). RPCs in `Daten/Platzdaten.swift`.

Die Bilder macht der UI-Test `PlaetzeUITests` (bucht nichts). Er erwartet im lokalen Stack für den
Folgetag ein offenes Doppel auf Platz 3 um 17:00 und eine eigene Buchung des Seed-Kontos um 18:00
auf Platz 1 (beides per `buchung_anlegen`, nur lokal):

```bash
xcrun simctl ui <geraet> appearance dark    # oder light
TEST_RUNNER_TCM_DARSTELLUNG=dunkel TEST_RUNNER_TCM_SCREENSHOTS=$PWD/docs \
  xcodebuild test -project TCMuckensturm.xcodeproj -scheme "TCMuckensturm Lokal anmelden" \
  -destination 'id=<geraet>' -derivedDataPath build/DerivedData \
  -only-testing:TCMuckensturmUITests/PlaetzeUITests
```

## Verein

| Getränke | Zuletzt | Veranstaltungen | Angemeldet | Anmelden |
|---|---|---|---|---|
| ![Getränke hell](docs/verein-getraenke-korb-hell.png) | ![Zuletzt hell](docs/verein-getraenke-zuletzt-hell.png) | ![Veranstaltungen hell](docs/verein-veranstaltungen-hell.png) | ![Angemeldet hell](docs/verein-veranstaltung-angemeldet-hell.png) | ![Anmelden hell](docs/verein-veranstaltung-anmelden-hell.png) |
| ![Getränke dunkel](docs/verein-getraenke-korb-dunkel.png) | ![Zuletzt dunkel](docs/verein-getraenke-zuletzt-dunkel.png) | ![Veranstaltungen dunkel](docs/verein-veranstaltungen-dunkel.png) | ![Angemeldet dunkel](docs/verein-veranstaltung-angemeldet-dunkel.png) | ![Anmelden dunkel](docs/verein-veranstaltung-anmelden-dunkel.png) |

Wie `apps/mobile/app/(tabs)/verein/`, Texte wortgleich (`Bildschirme/Verein/`). Zwei Reiter unter
dem großen Kopf, gemerkt unter `tcm-verein-reiter` (beim ersten Mal Getränke). Nur RPCs
(`Daten/Vereinsdaten.swift`).

- **Getränke:** laufender Monat (`meine_entnahmen`), Karte als Kacheln (`getraenkekarte`) mit Zähler,
  gesammelt im Korb und über die Leiste unten eingetragen – je Artikel ein `entnahme_buchen`,
  nacheinander. Was scheitert, bleibt im Korb, die Meldung nennt es (`drinkBatchReport`).
  „Zuletzt“ mit Zurücknehmen (`entnahme_stornieren`) nur bis `stornierbar_bis` der Zeile; der Hinweis
  nennt keine Minuten („kurz nach dem Eintragen“). Ein Takt alle 30 Sekunden blendet den Knopf rechtzeitig aus.
- **Korb** (U17): liegt im `VereinZustand`, den `HauptTabs` hält – er übersteht Reiter- und
  Tab-Wechsel und ist mit dem Abmelden weg. Wer die Getränke mit vollem Korb verlässt, bekommt
  „Noch nicht eingetragen“ mit „Zu den Getränken“.
- **Veranstaltungen:** nach Monat, Schalter für Vergangenes (`veranstaltungen_fuer_mich`).
- **Detail:** Ist der große Titel hinausgescrollt, steht er klein in der Leiste
  (`useKompakterTitel`). Eckdaten, Belegung nur als Zahl, Beschreibung; anmelden mit Begleitpersonen und
  Bemerkung (`veranstaltung_anmelden`), ändern (`anmeldung_aendern`), abmelden mit Rückfrage
  (`veranstaltung_abmelden`), Warteliste mit eigenem Platz (`mein_wartelistenplatz`). Der Betrag kommt
  aus `meine_forderung_cents`/`meine_forderung_status`, nicht aus `charges`.
- **Sprünge:** `zuVerein` (`Bildschirme/Navigation.swift`) öffnet einen Reiter oder gleich eine
  Veranstaltung – von Home („Getränk eintragen“, „Demnächst im Verein“), aus den
  Neuigkeiten und der Glocke („Zur Veranstaltung ›“).
- **Logik:** `Kern/Veranstaltungen.swift` (Liste und Detail) und `Kern/Getraenke.swift` (Korb, Storno),
  geprüft gegen die Golden Files `eventMonatsGruppen`, `event*`, `changeBasket`, `basket*`,
  `drinkBatchReport`, `canVoidSelf` (`VereinGoldenTests`); Texte der Bildschirme in
  `VereinLogik.swift` (`VereinLogikTests`).

Bildschirmfotos ohne Klicks (nur Debug): `-TCMVerein getraenke|veranstaltungen|<event-id>` öffnet
Reiter oder Detail, `-TCMVereinKorb` legt zwei Artikel in den Korb, `-TCMVereinRollen zuletzt` rollt
dorthin. Die Bilder oben zeigen das Seed-Konto mit vier Veranstaltungen, Anmeldungen und Entnahmen,
die nur im lokalen Stack angelegt wurden (SQL bzw. `veranstaltung_anmelden`, `entnahme_buchen`).

```bash
xcrun simctl launch booted de.tcmuckensturm.app.lokal -TCMTab verein -TCMVerein getraenke -TCMVereinKorb
```

| Detail oben | Detail gescrollt, hell | Detail gescrollt, dunkel |
|---|---|---|
| ![Detail hell](docs/verein-veranstaltung-anmelden-hell.png) | ![Gescrollt hell](docs/verein-veranstaltung-gescrollt-hell.png) | ![Gescrollt dunkel](docs/verein-veranstaltung-gescrollt-dunkel.png) |

Die beiden gescrollten Bilder macht der UI-Test `VerwaltungUITests` (wischt nur, ändert nichts):

```bash
TEST_RUNNER_TCM_DARSTELLUNG=hell TEST_RUNNER_TCM_SCREENSHOTS=$PWD/docs \
  xcodebuild test -project TCMuckensturm.xcodeproj -scheme "TCMuckensturm Lokal anmelden" \
  -destination 'id=<geraet>' -derivedDataPath build/DerivedData \
  -only-testing:TCMuckensturmUITests/VerwaltungUITests
```

## Verwaltung

| Plätze | Serien | Plätze sperren | Serie anlegen |
|---|---|---|---|
| ![Plätze hell](docs/verwaltung-plaetze-hell.png) | ![Serien hell](docs/verwaltung-serien-hell.png) | ![Sperren hell](docs/verwaltung-sperren-hell.png) | ![Serie anlegen hell](docs/verwaltung-serie-anlegen-hell.png) |
| ![Plätze dunkel](docs/verwaltung-plaetze-dunkel.png) | ![Serien dunkel](docs/verwaltung-serien-dunkel.png) | ![Sperren dunkel](docs/verwaltung-sperren-dunkel.png) | ![Serie anlegen dunkel](docs/verwaltung-serie-anlegen-dunkel.png) |

Wie `apps/mobile/app/(tabs)/verwaltung/`, Texte wortgleich (`Bildschirme/Verwaltung/`). Der fünfte
Tab erscheint nur mit Platzrechten (`ich().platz_rechte` bzw. `admin`, `VerwaltungZugang` in
`HauptTabs`); das ist wie im Web nur die Oberfläche, die RPCs prüfen selbst.

- **Plätze:** alle aus `plaetze_uebersicht` mit dem Stand von jetzt aus `tagesplan` (frei, „gesperrt
  bis …“, „Serie bis …“, stillgelegt). Fällt nur der Tagesplan aus, fehlt bloß der Stand. Eine
  Sperrung führt per Tippen in den Tab Plätze, wo sie bearbeitet und aufgehoben wird.
- **Plätze sperren:** mehrere Plätze, Tag (`TT.MM.JJJJ`), Von/Bis (`HH:MM`, Vorgabe Öffnung und Schluss
  aus `tagesplan`), Kategorie (`belegungsarten_aktiv('sperrung')`), Grund. Zweistufig über
  `sperrung_anlegen`: erst zählen, dann „n Buchungen verdrängen“.
- **Serien:** Liste aus `serien_uebersicht`; anlegen mit Vorschau (`serie_vorschau`, dann `serie_anlegen`),
  ändern (Uhrzeit, Titel, Enddatum, zweistufig über `serie_aendern`) und beenden mit Rückfrage
  (`serie_beenden`).
- **Web:** Admins führt die Karte unten auf `SITE_URL/admin`, den Platzwart auf `/admin/plaetze`
  (`openURL`). Ohne Webadresse (lokal) steht nur der Satz da.
- **Logik:** reine Funktionen in `VerwaltungLogik.swift` (`normZeit`, `deutschZuIso`, `zustandJetzt`,
  `pruefeSerie` wie `seriesSchema`, Meldungen) mit den Fällen aus `plaetze.test.ts` (`VerwaltungTests`).
  RPCs in `Verwaltungsdaten.swift`, nur aus `docs/native/app-api.md`.

Bildschirmfotos ohne Klicks (nur Debug): `-TCMTab verwaltung` öffnet den Tab (sobald `ich()` die
Rechte bestätigt), `-TCMVerwaltung serien|sperren|serie-anlegen` ein Segment oder Blatt. Die Bilder
zeigen `admin@tcm.local` (Anmeldung mit `TEST_RUNNER_TCM_EMAIL=admin@tcm.local` über
`LokalAnmeldenUITests`) mit einer Sperrung auf Platz 2, die nur im lokalen Stack per
`sperrung_anlegen` angelegt wurde.

```bash
xcrun simctl launch booted de.tcmuckensturm.app.lokal -TCMTab verwaltung -TCMVerwaltung sperren
```

## Onboarding

| Deine Daten | Mandat | Freigeschaltet | App-Einstellungen |
|---|---|---|---|
| ![Deine Daten](docs/onboarding-stammdaten-hell.png) | ![Mandat](docs/onboarding-mandat-hell.png) | ![Freigeschaltet](docs/onboarding-freigeschaltet-hell.png) | ![App-Einstellungen](docs/onboarding-einstellungen-hell.png) |

Wie `apps/mobile/app/onboarding.tsx`, Texte wortgleich (`Bildschirme/Onboarding/`). Die Weiche
schickt hierher, wenn `ich()` `onboarding_offen` meldet (nicht bei einem Thekenkonto). Mit dem
Umschalter läuft der Assistent für die gewählte Person; den Schritt Mandat gibt es für ein Kind nicht
(„Wechsle dafür oben zu dir.“). Fehlt der `mandatstext` aus `mandat_vorschau`, steht „Die Lastschrift ist
noch nicht eingerichtet. Bitte wende dich an den Vorstand.“ und der Knopf ist gesperrt.

- **Schritte:** Reihenfolge, Titel und Pflicht aus `Kern/Onboarding.swift` (`onboardingSchritte`,
  `naechsterPflichtschritt`, `mandatstext`, IBAN-Prüfung aus `iban.ts`), erledigt laut `mein_onboarding()`.
  Bei Minderjährigen ist der Notfallkontakt Pflicht.
- **RPCs** (`Daten/Onboardingdaten.swift`): `mein_onboarding`, `onboarding_stammdaten_speichern`,
  `meine_zustimmungen`, `rechtstexte_zustimmen`, `mandat_vorschau`, `mandat_erteilen`, `person_aendern`
  (Notfallkontakt, Tennis), `onboarding_abschliessen`; Einwilligungen und `mailbenachrichtigung` über `merkmal_setzen`/`merkmal_entfernen`, das Passwort über `update(user:)`.
  Optionale Parameter fehlen statt `null`.
- **Prüfungen vorher** wie `pruefeOnboardingStammdaten` & Co. in `daten.ts` (`OnboardingLogik`), der
  Fehler steht am Feld. Das Geburtsdatum hat einen Datumswähler (1900 bis heute), der Wert bleibt `TT.MM.JJJJ`.
- **Kind mit eigenem Zugang:** Statt der Schritte steht „Dein Elternteil richtet dein Konto ein.“ mit
  „Noch einmal prüfen“ und „Abmelden“ (`Onboarding.wartetAufElternteil`, Regel und Texte aus
  `packages/core/src/onboarding.ts`). Ein offener Passwort-Schritt kommt vorher. Ob der Verein Kindern
  mehr erlaubt, kann die App noch nicht lesen (TCM-116).
- **Tennis:** Feld „LK oder geschätzte LK“ mit Hinweis darunter. Erlaubt sind leer oder eine Zahl 1–25 mit
  höchstens einer Nachkommastelle (Komma oder Punkt, optional „LK“ davor); gespeichert wird normalisiert,
  etwa `LK14,5` (`LkEingabe` in `Kern/Suchfilter.swift`). Später pflegt man sie im Konto unter „Tennis“.
- **Freischalten:** Wer das Mandat verlässt, ruft `complete_onboarding()`. Fehlt noch etwas, springt der
  Assistent zum ersten Schritt aus dem DETAIL der Meldung. Danach sind Einwilligungen, Tennis und
  App-Einstellungen freiwillig, zurück in die Pflicht geht es nicht mehr. Fertig (oder ohne Mitglied wie
  beim Kiosk): `Sitzung.onboardingVerlassen()` wechselt in die Tabs, ohne die Weiche
  noch einmal zu fragen. Nach dem Freischalten lädt der Assistent `ich` neu, damit die Mitgliedschaft
  sofort gilt.
- Unten stehen Datenschutz, Impressum und Abmelden.

`-TCMOnboardingSchritt sepa` springt in Debug-Builds zu einem Schritt. Den Rundgang oben macht
`OnboardingUITests`. Er schließt ein Onboarding ab und läuft deshalb nur mit einem eigenen Konto, nie
mit `neu@`/`kind@`. Ein frisches Konto legt man lokal an, indem man den Onboarding-Block aus
`supabase/seed.sql` mit neuer E-Mail und neuen UUIDs gegen den lokalen Stack ausführt. Bleibt ein solches
Konto offen (Test abgebrochen), schlägt `test_onboarding_bestand_ist_freigeschaltet` in `pnpm db:test` fehl:
dann das Konto wieder löschen (`members` und `auth.users`, nur lokal).

```bash
TEST_RUNNER_TCM_ONBOARDING_EMAIL=n11@tcm.local TEST_RUNNER_TCM_SCREENSHOTS=$PWD/docs \
  xcodebuild test -project TCMuckensturm.xcodeproj -scheme "TCMuckensturm Lokal anmelden" \
  -destination 'id=<geraet>' -derivedDataPath build/DerivedData \
  -only-testing:TCMuckensturmUITests/OnboardingUITests
```

## Push

| Nachricht bei offener App | Getippt: Veranstaltung |
|---|---|
| ![Banner](docs/push-banner-hell.png) | ![Veranstaltung](docs/push-veranstaltung-hell.png) |

Wie `apps/mobile/src/lib/push.ts`, aber direkt über APNs (`App/PushAnmeldung.swift`, `Daten/Pushdaten.swift`).

- **Erlaubnis** fragt die App erst, wenn jemand „Mitteilungen aufs Handy“ einschaltet (Konto oder
  Onboarding-Schritt App-Einstellungen, `App/PushSchalter.swift`), nie vor dem Login.
- **Anmelden:** `registerForRemoteNotifications`, Marke als Hex (`Pushmarke.hex`), dann
  `register_push_token(p_token, p_platform 'ios', p_device_name, p_provider 'apns')`. Die zuletzt
  angemeldete Marke steht in `UserDefaults` (`tcm-push-marke`). Vergibt APNs später eine andere,
  meldet `auffrischen` beim Öffnen der Tabs die neue an und die alte ab.
- **Status** des Schalters über `push_geraet_aktiv`. Hat jemand Mitteilungen in den iOS-Einstellungen
  abgeschaltet, steht er auf aus.
- **Abmelden:** `Sitzung.abmelden()` ruft vorher `push_geraet_abmelden`, sonst bekäme das Gerät die
  Nachrichten des Vorbesitzers.
- **Tippen:** Der App-Delegate (`PushAppDelegate`) gibt `ziel` und `art` an `PushZiel.aus`
  (reine Funktion, nur eigene Pfade wie `sichererWeiterPfad`). `/nachrichten` öffnet die Neuigkeiten als
  Blatt, `/verein/veranstaltung/<id>` das Detail im Verein, `/plaetze` die Belegung, `/plaetze/spiele`,
  `/plaetze/meine` und `/plaetze/offen` (auch `/plan/…` aus dem Web) die Spiele, `/konto` usw. den
  Tab. Das Ziel
  wartet, bis die Tabs stehen, also auch beim Kaltstart (`App/PushNavigation.swift`).
- **Entitlement** `aps-environment` = `APS_UMGEBUNG`: `development` für Lokal und Dev, `production`
  für Prod (`Konfiguration/*.xcconfig`). Marken aus `development` gelten nur mit `APNS_UMGEBUNG=sandbox`
  an der Edge Function (`docs/native-apps.md`, Push).

Im Simulator testen (Apple-Silicon-Macs bekommen dort eine echte Marke):

```bash
# Zustellung bei offener App (Banner)
xcrun simctl push booted de.tcmuckensturm.app.lokal nachricht.json   # {"aps":{"alert":{…}},"ziel":"/nachrichten"}
# Tippen nachstellen (Debug): wie eine angetippte Nachricht mit diesem Ziel
xcrun simctl launch booted de.tcmuckensturm.app.lokal -TCMPush /verein/veranstaltung/<id>
```

## TestFlight

```sh
ASC_KEY_PATH=~/Documents/Apple/AuthKey_<id>.p8 ASC_KEY_ID=<id> ASC_ISSUER_ID=<issuer> \
  scripts/testflight.sh <buildnummer> [version]
```

Baut die Konfiguration Prod (Bundle `de.tcmuckensturm.app`, dieselbe App wie die früheren Expo-Builds bis 16) gegen das Dev-Projekt (`Konfiguration/TestFlight.xcconfig`), und lädt sie zu App Store Connect hoch. Die Buildnummer muss höher sein als jede bisherige. Die Version (`MARKETING_VERSION` in `project.yml`, oder als zweites Argument) darf nicht unter der letzten in TestFlight liegen: TestFlight bietet als Update immer die höchste Version an, ein Build mit niedrigerer Version erscheint nur unter den älteren.

- **Tests zuerst:** Das Skript ruft vor dem Bauen `scripts/test-optimiert.sh` auf und bricht ab, wenn ein Test scheitert oder abstürzt. Die Tests laufen sonst nur als Debug-Build. Fehler, die erst der Optimierer hervorbringt, fallen dort nicht auf: Build 27 stürzte beim Öffnen des Kontos ab, während alle Tests grün waren (TCM-107).
- **Signieren:** Ein Apple-Konto des Teams muss in Xcode unter Settings → Accounts angemeldet sein. Xcode legt dann Zertifikat und Profile an und meldet App Group, Associated Domains und Push an. Der API-Schlüssel allein reicht dafür nicht (App Groups gibt es in der API nicht, das automatische Signieren lehnt ihn ab).
- **Hochladen:** mit dem API-Schlüssel von App Store Connect, über die Umgebung, nicht im Repo.
- **Lizenz:** Hat Apple die Program License Agreement erneuert, scheitert das Signieren mit „PLA Update available“, bis der Account Holder zugestimmt hat.

## Widgets

| Hell | Dunkel |
|---|---|
| ![Widgets hell](docs/widgets-hell.png) | ![Widgets dunkel](docs/widgets-dunkel.png) |

Erweiterung `TCMWidgets` (WidgetKit), Bundle-ID `<App>.widgets` je Konfiguration
(`de.tcmuckensturm.app.widgets`, `.dev.widgets`, `.lokal.widgets`), dieselbe App Group wie die App.

- **Meine nächsten Spiele** (klein, mittel, Sperrbildschirm rechteckig und über der Uhr): die nächsten
  eigenen Buchungen aus `meine_buchungen` mit Kicker wie auf Home (`bookingKicker`, „Heute · in 4 Stunden“),
  Uhrzeit, Platz, Art und Mitspielern (`HomeLogik.mitText`).
- **Plätze jetzt** (mittel, groß): je Platz der Stand jetzt („frei bis 15:00“, „belegt bis 17:30“,
  „frei ab 20:00“) aus `freeCourtsNow`, dazu eine Zeitleiste mit Belegung und den freien Lücken
  (`Platzplan.freeGaps`) grün; groß zusätzlich die Lücken als Text. Mittel zeigt die freien Plätze zuerst.
- **Nächste Veranstaltung** (klein, mittel): aus `veranstaltungen_fuer_mich` (`eventDemnaechst`), mit Datumskachel
  und eigener Marke („Angemeldet“, „Warteliste“, „Anmelden“).
- **Daten:** Home legt nach jedem Laden einen Schnappschuss (JSON, `WidgetSchnappschuss`) im Container der
  App Group ab und ruft `WidgetCenter.reloadAllTimelines()` – nur, wenn sich etwas geändert hat. Das Widget
  liest ihn und lädt im Zeitplan selbst nach (`WidgetLaden`, dieselben RPCs wie Home) mit der Sitzung aus
  dem geteilten Schlüsselbund, ohne Realtime. Was dabei nicht lädt, bleibt aus dem alten Schnappschuss stehen.
  Darin stehen nur eigene Termine mit den Namen der Mitspieler, die Belegung ohne Namen (nur die Art) und die
  nächsten Veranstaltungen – keine Bankdaten, keine Nachrichten. Abmelden löscht den Schnappschuss.
- **Zeitplan** (`WidgetZeitplan`, reine Funktionen): neu laden eine Minute nach dem Ende des nächsten eigenen
  Spiels, um Mitternacht in Berlin, spätestens nach 30 Minuten (Plätze) bzw. 60 Minuten (Spiele, Veranstaltung).
  Dazwischen ein Eintrag je Viertelstunde und zu Beginn und Ende der Spiele, damit Kicker und freie Plätze
  ohne Netz weiterrücken. Ohne Daten erneut nach 15 Minuten.
- **Ohne Sitzung:** „In der App anmelden“. Vor dem ersten Entsperren ist der Schlüsselbund nicht lesbar; das
  Widget zeigt deshalb einen vorhandenen Schnappschuss noch bis zu 12 Stunden weiter.
- **Tippen** öffnet die App über das eigene Schema (`tcm://plaetze/spiele` bei „Meine nächsten Spiele“,
  `tcm://plaetze`, `tcm://verein/veranstaltung/<id>`,
  `WidgetLink`); die App führt dorthin wie bei einer Push-Nachricht (`PushZiel.ausPfad`, `PushNavigation`).
  Zum Testen ohne Klicks: `xcrun simctl launch booted de.tcmuckensturm.app.lokal -TCMLink tcmlokal://plaetze`.
- **Geteilter Code:** `TCMWidgets/Gemeinsam/` gehört zu App und Erweiterung; die Erweiterung bekommt dazu
  `Kern/`, `Startdaten`, `Schluesselbund`, `SupabaseVerbindung`, `Umgebung`, `Theme`, `HomeLogik`, die Tokens
  und die Schriften – in `project.yml` mehrfach zugeordnet, nicht kopiert.
- **Hell, dunkel, getönt:** Farben aus den Tokens folgen dem System; im getönten Modus färbt das System ein,
  hervorgehoben ist, was `widgetAccentable` trägt (Uhrzeit, Datumskachel, freie Lücken).
- **Tests:** `WidgetTests` (Kodierung, Zusammenführen, Ablage, Zeitplan inkl. Zeitumstellung, Aufbereitung,
  Links, keine Namen Fremder im Schnappschuss), `WidgetBilderTests` (die Bilder oben per `ImageRenderer`,
  Home-Screen-Widgets lassen sich ohne Klicks nicht platzieren). `testLadenGegenDenLokalenStack` lädt wie das
  Widget, nur mit `TEST_RUNNER_TCM_LOKAL_STACK=1` nach `LokalAnmeldenUITests`, sonst übersprungen:

```bash
TEST_RUNNER_TCM_SCREENSHOTS=$PWD/docs TEST_RUNNER_TCM_LOKAL_STACK=1 \
  xcodebuild test -project TCMuckensturm.xcodeproj -scheme TCMuckensturm \
  -destination 'platform=iOS Simulator,name=iPhone 17' -derivedDataPath build/DerivedData \
  -only-testing:TCMuckensturmTests/WidgetTests -only-testing:TCMuckensturmTests/WidgetBilderTests
```

## Aufbau

```
TCMuckensturm/
  App/            Einstieg, Umgebung, Sitzung (Weiche, An-/Abmelden, Passwort-Links),
                  StartLogik, Passwortlink, PasswortAblauf (reine Funktionen),
                  Push (Anmeldung, App-Delegate, Ziel, Navigation, Schalter)
  Daten/          Supabase-Client, Schlüsselbund-Speicher, Anmeldefehler, Zugang (ich)
  Kern/           Rechenlogik aus @tcm/core als reine Funktionen (Zeit in Europe/Berlin, Startseite,
                  freie Plätze, Geld, translateDbError, Veranstaltungen, Getränke, Onboarding) – geprüft gegen die Golden Files
  Daten/          (siehe oben), Startdaten (Home, Glocke, Neuigkeiten), Kontodaten (Konto-Tab), Platzdaten, Vereinsdaten,
                  Onboardingdaten, Pushdaten
  Theme/          Farben und Schrift für SwiftUI auf Basis der erzeugten Tokens
  Bildschirme/    Anmeldung (mit Passwort vergessen/setzen), Kein Zugang, Home, Konto, Nachrichten (Glocke, Neuigkeiten), Onboarding, Plätze, Verein, Verwaltung, Bausteine; die Tabs in Platzhalter.swift
  Ressourcen/     Assets (App-Icon, Startgrund), Schriften (DM Sans, Space Grotesk, OFL)
TCMWidgets/
  Gemeinsam/      Schnappschuss, Zeitplan und Aufbereitung, Laden, Ansichten (in App und Erweiterung)
  Erweiterung/    Widget-Bundle, Zeitplan-Anbieter, Info.plist, Entitlements
TCMuckensturmTests/
```

- **Abhängigkeiten:** nur `supabase-swift`, exakt gepinnt auf 2.55.4 (in `project.yml`). Neue
  Versionen erst, wenn sie mindestens zwei Wochen alt sind.
- **Sitzung:** im Schlüsselbund mit `kSecAttrAccessibleAfterFirstUnlock` (`Daten/Schluesselbund.swift`),
  wie `apps/mobile/src/lib/supabase.ts`. Anders als expo-secure-store gibt es keine 2-KB-Grenze,
  das Teilen in Stücke entfällt.
- **Start-Logik** wie `apps/mobile/app/index.tsx`: ohne Sitzung → Anmelden; mit Sitzung →
  `ich()`: kein Zugang → „Kein Zugang mehr“ (meldet ab), Onboarding offen → Onboarding,
  sonst Tabs Home / Plätze / Verein / Konto, mit Platzrechten dazu Verwaltung.
- **Abmelden** nur in `Sitzung.abmelden()`.
- **Tokens:** `packages/ui/generated/Tokens.swift` (erzeugt aus `packages/ui/src/tokens.ts` mit
  `pnpm --filter @tcm/ui build:native`) ist in `project.yml` als Quelle eingebunden, nicht kopiert.
  `Farbe.ink` liest `Tokens.farben` (hell/dunkel nach Erscheinungsbild), Maße als
  `Tokens.Abstand.rand`, `Tokens.Radius.feld`, `Tokens.Schrift.seitentitel`.
- **Kern:** Zeitpunkte bleiben in den Modellen Text wie in der Expo-App; `Zeit.datum(_:)` liest
  PostgREST (`+00:00`, Mikrosekunden) wie JavaScript (`Z`). Wochentage und Monate stehen als feste
  deutsche Namen im Code, unabhängig von der Gerätesprache.
- **Home:** wie `apps/mobile/app/(tabs)/home.tsx`, jeder Abschnitt lädt für sich (Fehler mit
  „Erneut versuchen“), Pull-to-refresh, stilles Nachladen beim Zurückkehren. Was auf Bildschirme
  zeigt, die es nativ noch nicht gibt (Buchen), wechselt vorerst auf den passenden Tab
  (`Bildschirme/Navigation.swift`, `zuTab`); Getränke und Veranstaltungen öffnet `zuVerein` gezielt.
- **Schrift:** DM Sans und Space Grotesk als TTF, Lizenz SIL OFL 1.1 in `Ressourcen/Schriften/OFL.txt`.

## Was noch fehlt

- Prod-Werte (`Konfiguration/Prod.xcconfig`) und ein App-Store-Eintrag für die native App
- Plätze: Sprünge aus Home direkt ins
  Buchungsblatt (`?buchen=jetzt`, `?buchung=…`)
- Bildschirmfotos in `docs/` nach dem Design „Stitch“ neu aufnehmen (bisher nur Anmeldung, Home, Belegungsplan)
- Schwebende Tab-Leiste und kompakte Kopfzeile wie in der Expo-App (heute die System-TabView)
- Fragment-Zweig der Passwort-Links entfernen, sobald die Cloud-Vorlagen token_hash schicken (S20, gemeinsam mit Android und Web)
- Widgets: auf einem echten Gerät ungetestet (braucht die Registrierung unten); interaktive Widgets
  (App Intents) und Live Activities für laufende Spiele
- Widgets: Bundle-IDs der Erweiterung (`de.tcmuckensturm.app.widgets`, `.dev.widgets`, `.lokal.widgets`) im
  Apple Developer Portal registrieren und der jeweiligen App Group zuordnen
- Push auf einem echten Gerät: braucht die Fähigkeit Push Notifications für die App-IDs (`.lokal`, `.dev`) im
  Apple Developer Portal und den APNs-Schlüssel als Edge-Secret (`docs/native-apps.md`, Push). Getestet ist
  bisher nur im Simulator (Marke, `push_geraet_anmelden`, `simctl push`, Ziele)
- Onboarding: Bildschirmfotos dunkel
- App Groups und Associated Domains im Apple Developer Portal für `.dev`/`.lokal` registrieren (für Geräte-Builds)
- `Package.resolved` ist nicht eingecheckt (liegt im erzeugten `.xcodeproj`): die transitiven Pakete von supabase-swift werden beim ersten Bauen aufgelöst
- Wiederaufnahme (kommt später, gemeinsam mit Android). „Zugang pausieren“ für ein Kind ist da
  (`kinderzugang_pausieren`, ohne Kopf, seit Teil 23 im Vertrag; `Handeln.nichtImVertrag` ist leer)
