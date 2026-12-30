# TC Muckensturm – native iOS-App

Swift 6, SwiftUI, iOS 17+, iPhone im Hochformat, Deutsch. Einzige Abhängigkeit: `supabase-swift` (gepinnt in `project.yml`). Design-Maßstab ist [`docs/design/ios-stil.md`](../../docs/design/ios-stil.md), der API-Vertrag [`docs/native/app-api.md`](../../docs/native/app-api.md).

## Voraussetzungen

- Xcode 26 + iOS-Simulator-Runtime
- [XcodeGen](https://github.com/yonaskolb/XcodeGen): `brew install xcodegen`
- Für die Konfiguration `Lokal`: laufender lokaler Supabase-Stack (`pnpm db:start`)

Falls Xcode nicht aktiv gewählt ist, `export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` voranstellen.

## Projekt erzeugen, bauen & testen

`project.yml` ist die Quelle; das `.xcodeproj` wird generiert und nicht eingecheckt.

```bash
cd apps/ios
scripts/lokal-konfigurieren.sh        # einmalig: Konfiguration/Lokal.geheim.xcconfig aus apps/web/.env.local
xcodegen generate                     # nach jeder Änderung an project.yml oder Dateiliste

# Unit- & Bildschirmtests (Konfiguration Lokal, ohne Netz über URLProtocol-Attrappe)
xcodebuild test -project TCMuckensturm.xcodeproj -scheme TCMuckensturm \
  -destination 'platform=iOS Simulator,name=iPhone 17' -derivedDataPath build/DerivedData

# Optimierter Build wie TestFlight (wird von testflight.sh automatisch ausgeführt)
scripts/test-optimiert.sh
```

- **Tests ohne Netz:** `TCMuckensturmTests` prüft die portierte Kernlogik gegen ihre Golden Files (`packages/core/golden`), Datenschicht/Sitzung/Push gegen `Hilfen/Attrappe.swift` (`Antworten/*.json` + `packages/core/src/beispiele/`) sowie alle Bildschirme in Hell/Dunkel (`*BildschirmTests`).
- **UI-Tests gegen lokalen Stack:** Scheme `TCMuckensturm Lokal anmelden` (`LokalAnmeldenUITests`) meldet das Seed-Konto `mitglied@tcm.local` an.
- **CI:** Der Job `ios` (macOS-Runner) läuft bei Änderungen an `apps/ios`, `packages/core/golden` oder `packages/ui/generated`.

## Konfigurationen

| Konfiguration | Supabase | Bundle-ID | App-Name | URL-Schema | SITE_URL |
|---|---|---|---|---|---|
| `Lokal` | `127.0.0.1:54321` (`Lokal.geheim.xcconfig`) | `de.tcmuckensturm.app.lokal` | TCM Lokal | `tcmlokal` | – |
| `Dev` | Dev-Projekt (`Dev.xcconfig`) | `de.tcmuckensturm.app.dev` | TCM Dev | `tcmdev` | `https://dev.tennisclub-muckensturm.de` |
| `Prod` | Prod-Projekt (`Prod.xcconfig`, noch offen) | `de.tcmuckensturm.app` | TC Muckensturm | `tcm` | `https://app.tennisclub-muckensturm.de` |

- In `.xcconfig` leitet `//` Kommentare ein → URLs als `https:/$()/…` schreiben.
- **Entitlements:** App Group `group.<Bundle-ID>` (auch Schlüsselbund-Access-Group für die Widgets), Associated Domains `applinks:app.tennisclub-muckensturm.de` und `applinks:dev.tennisclub-muckensturm.de`, `aps-environment` (`development` für Lokal/Dev, `production` für Prod).
- **Passwort-Links:** Nur über Universal Links (`/passwort-setzen?token_hash=…`), in `Lokal` auch über `tcmlokal://`. `tcm://` und `tcmdev://` nehmen aus Sicherheitsgründen keine Passwort-Links an (nur Widget-Ziele). Ist bereits ein Konto angemeldet, fragt die App vor dem Abmelden nach.

## TestFlight

```bash
ASC_KEY_PATH=~/Documents/Apple/AuthKey_<id>.p8 ASC_KEY_ID=<id> ASC_ISSUER_ID=<issuer> \
  scripts/testflight.sh <buildnummer> [version]
```

Baut aktuell die Prod-Bundle-ID gegen Dev (`Konfiguration/TestFlight.xcconfig`), führt `scripts/test-optimiert.sh` aus und lädt den Build nach App Store Connect hoch. In Xcode muss ein Team-Account (`93Z2KKGMV7`) zum automatischen Signieren angemeldet sein.

## Push & Widgets

- **Push (APNs):** Erlaubnis wird erst beim Einschalten des Schalters im Konto/Onboarding abgefragt. Anmeldung über `push_geraet_anmelden(..., p_anbieter: 'apns')`, Abmeldung zwingend über `Sitzung.abmelden()` (`push_geraet_abmelden`). Im Simulator testbar über `xcrun simctl push booted de.tcmuckensturm.app.lokal nachricht.json`.
- **Widgets (`TCMWidgets`):** *Meine nächsten Spiele*, *Plätze jetzt*, *Nächste Veranstaltung*. Die App schreibt nach dem Laden einen datensparsamen `WidgetSchnappschuss` in die App Group (keine Bankdaten, keine Namen Fremder); das Widget aktualisiert sich per Timeline (`WidgetZeitplan`) über die geteilte Schlüsselbund-Sitzung.

## Letzter Stand

Beim Start steht Home sofort mit dem letzten bekannten Stand da, das Neue kommt still nach (`Daten/LetzterStand.swift`, `Bildschirme/Home/HomeStand.swift`, dieselben Regeln wie Android):

- **Gespeichert** wird je Konto in einer Datei ohne Backup, geschützt wie der `WidgetSchnappschuss`: eigener Name, `mitglied`, eigene Termine, offene Spiele (ohne Mitspieler), Veranstaltungen. Keine Rollen, kein Tagesplan. Gilt höchstens 7 Tage.
- **Erst mit der frischen Antwort:** „Jetzt frei“, die Verwaltung und die Entscheidung über Sperre und Onboarding.
- **Gelöscht** wird an denselben Stellen wie der Schnappschuss (`Sitzung.standVergessen()`), dazu bei Sperre, offenem Onboarding, Theke, fremder Kennung und wenn die Datenbank einen gespeicherten Abschnitt verweigert.
- **Ohne Antwort** bleibt der Stand stehen, darüber steht der Fehler mit dem Zeitpunkt. Ohne Stand bleibt das Logo höchstens 5 Sekunden.

## Aufbau

```
TCMuckensturm/
  App/          Einstieg, Umgebung, Sitzung, StartLogik, Passwortlink/-Ablauf, Push
  Kern/         Reine Logik aus @tcm/core (Golden-File-geprüft, Europe/Berlin)
  Daten/        Supabase-Client, Schlüsselbund, RPC-Aufrufe je Bereich, Gleichzeitig.swift
  Theme/        Farben & Schrift aus packages/ui/generated/Tokens.swift (nicht kopiert)
  Bildschirme/  Anmeldung, Kein Zugang, Onboarding, Home, Plätze, Verein, Konto, Verwaltung, Nachrichten
  Ressourcen/   Assets, Schriften (DM Sans, Space Grotesk – SIL OFL 1.1)
TCMWidgets/
  Gemeinsam/    Schnappschuss, Zeitplan, Laden, Ansichten (mit App geteilt)
  Erweiterung/  Widget-Bundle, Timeline-Provider, Entitlements
TCMuckensturmTests/ & TCMuckensturmUITests/
```

- **Debug-Launch-Argumente (nur `Lokal`):** `-TCMPasswortVergessen`, `-TCMLink <url>`, `-TCMPush <pfad>`, `-TCMTab konto|plaetze|verein|verwaltung`, `-TCMKontoBlatt <name>`, `-TCMVerein <ziel>`, `-TCMVerwaltung <ziel>`, `-TCMOnboardingSchritt <schritt>`.

## Offene Punkte

- Prod-Werte in `Konfiguration/Prod.xcconfig` eintragen und zweite App „TCM Dev“ in App Store Connect anlegen.
- APNs-Schlüssel (`.p8`) im Apple Developer Portal erzeugen und als Edge-Secret hinterlegen (`docs/goLive.md`).
- Nach Umstellung auf `token_hash`-Links überall den alten `#access_token`-Zweig in `Passwortlink.swift` entfernen.
