# TC Muckensturm – native Android-App

Grundgerüst der nativen App (Kotlin, Jetpack Compose, Android 8.0+ / API 26, nur Telefon,
Hochformat, Deutsch). Gegenstück zu `apps/ios` (Spur N2). Sie hat die frühere Expo-App abgelöst
(gleiches Package). Web und Supabase bleiben.

Die Expo-App (`apps/mobile`) ist aus dem Repo entfernt. Verweise wie „wie `apps/mobile/…`“ hier
und in den Quelltexten nennen die Vorlage der Portierung; nachlesen lässt sie sich in der
Git-Historie (`git show 9097399:apps/mobile/…`).

| Anmelden (helles System) | Anmelden (dunkles System) | Kein Zugang | Tabs, hell | Tabs, dunkel |
|---|---|---|---|---|
| ![Anmelden hell](docs/anmelden-hell.png) | ![Anmelden dunkel](docs/anmelden-dunkel.png) | ![Kein Zugang](docs/kein-zugang.png) | ![Tabs hell](docs/tabs-hell.png) | ![Tabs dunkel](docs/tabs-dunkel.png) |

| Anmeldefehler | Passwort vergessen | Schau in dein Postfach | Passwort festlegen | Link abgelaufen | Start | Emulator, angemeldet |
|---|---|---|---|---|---|---|
| ![Anmeldefehler](docs/anmelden-fehler.png) | ![Passwort vergessen](docs/passwort-vergessen.png) | ![Postfach](docs/passwort-postfach.png) | ![Passwort festlegen](docs/passwort-setzen.png) | ![Link abgelaufen](docs/passwort-abgelaufen.png) | ![Start](docs/start-laedt.png) | ![Rauchtest](docs/rauchtest-angemeldet.png) |

### Home, Glocke, Neuigkeiten

| Home, hell | Home, dunkel | Leer | Fehler | Neuigkeiten | Glocke |
|---|---|---|---|---|---|
| ![Home hell](docs/home-hell.png) | ![Home dunkel](docs/home-dunkel.png) | ![Home leer](docs/home-leer.png) | ![Home Fehler](docs/home-fehler.png) | ![Neuigkeiten](docs/neuigkeiten-dunkel.png) | ![Glocke](docs/glocke-hell.png) |

| Mit Kindern, hell | Mit Kindern, dunkel |
|---|---|
| ![Home mit Kindern](docs/home-kinder-hell.png) | ![Home mit Kindern dunkel](docs/home-kinder-dunkel.png) |

Wer Kinder vertritt (`art = vertretung`), sieht auf Home auch deren nächste Buchungen und
Veranstaltungen, mit dem Namen am Termin. Abgefragt wird je Kind mit seinem Kopf
(`HomeModell.ladeVertretene`), zusammengeführt nach dem Golden File `termineImKreis`:
Spielen Geschwister im selben Termin, steht er einmal da („Kai, Lina“). Ein Tipp stellt den
Umschalter auf das Kind. Zahler (`art = zahler`) erscheinen nicht; Getränke, offene Spiele
und Widgets bleiben die eigenen.

Mit Beispieldaten (`HomeBildschirmfotoTest`, `Beispiele`), JETZT ist Montag, 28.09.2026, 14:00.

### Schrift 200 % und Gerät

| Home 200 % | Plätze 200 % | Verein 200 % | Konto 200 % | Gerät: Home | Gerät: Plätze | Gerät: Verein | Gerät: Konto |
|---|---|---|---|---|---|---|---|
| ![Home 200 %](docs/home-schrift-200.png) | ![Plätze 200 %](docs/plaetze-schrift-200.png) | ![Verein 200 %](docs/verein-schrift-200.png) | ![Konto 200 %](docs/konto-schrift-200.png) | ![Gerät Home](docs/geraet-home.png) | ![Gerät Plätze](docs/geraet-plaetze.png) | ![Gerät Verein](docs/geraet-verein.png) | ![Gerät Konto](docs/geraet-konto.png) |

Die ersten vier aus Robolectric mit `fontScale = 2f`, die `geraet-*.png` aus dem Emulator
(`tcm-pixel`, Variante `lokal`, `mitglied@tcm.local` gegen den lokalen Stack).

### Plätze

| Belegungsplan | Belegungsplan, dunkel | Wie auf dem Telefon | Buchen |
|---|---|---|---|
| ![Raster hell](docs/plaetze-raster-hell.png) | ![Raster dunkel](docs/plaetze-raster-dunkel.png) | ![Raster Telefon](docs/plaetze-raster-telefon.png) | ![Buchen hell](docs/plaetze-buchen-hell.png) |

| Buchen, dunkel | Eigene Buchung | Eigene Buchung, dunkel | Mitspielen | Sperrung |
|---|---|---|---|---|
| ![Buchen dunkel](docs/plaetze-buchen-dunkel.png) | ![Eigene Buchung hell](docs/plaetze-eigene-buchung-hell.png) | ![Eigene Buchung dunkel](docs/plaetze-eigene-buchung-dunkel.png) | ![Mitspielen](docs/plaetze-mitspielen.png) | ![Sperrung](docs/plaetze-sperrung.png) |

Das Buchungsblatt folgt im Aufbau den Entwürfen `blatt-*`: großer Titel, Abschnitte mit Kicker,
Pillengitter, die Hauptaktion unten fest. Stornieren, Umsetzen und Sperren sind eigene Ansichten
im Blatt:

| Stornieren | Umsetzen | Umsetzen dunkel | Sperrung bearbeiten | Stattdessen sperren |
| --- | --- | --- | --- | --- |
| ![Stornieren](docs/plaetze-stornieren-bestaetigen.png) | ![Umsetzen](docs/plaetze-umsetzen-hell.png) | ![Umsetzen dunkel](docs/plaetze-umsetzen-dunkel.png) | ![Sperrung bearbeiten](docs/plaetze-sperrung-bearbeiten.png) | ![Sperren](docs/plaetze-sperren.png) |

Beispieldaten aus `PlatzAttrappe` (`PlaetzeBildschirmfotoTest`), ohne Netz. Das Buchungsblatt
erscheint in den Bildern ohne das Fenster des `ModalBottomSheet`.

#### Mitspielersuche mit Filter (Spur A10)

| Buchen mit Filter | Buchen, dunkel | Eigene Suche | Suche ändern, dunkel |
|---|---|---|---|
| ![Buchen hell](docs/plaetze-suchfilter-buchen-hell.png) | ![Buchen dunkel](docs/plaetze-suchfilter-buchen-dunkel.png) | ![Eigene Suche](docs/plaetze-suchfilter-eigene-hell.png) | ![Suche ändern](docs/plaetze-suchfilter-aendern-dunkel.png) |

„Nur für …“ unter „Mitspieler gesucht“: LK-Bereich von–bis (Schieber, fein mit Minus/Plus in
0,1-Schritten) und Alle/Damen/Herren. Standard LK 1–25 und Alle heißt keine Einschränkung; dann
gehen die Parameter gar nicht erst an `buchung_anlegen`/`buchung_suche_setzen`. Offene Spiele
(Home) und das Mitspielen-Blatt zeigen den Zusatz („LK 10–16 · Herren“). Logik in
`kern/Suchfilter.kt`; `offene_spiele` und `buchung_mitspielen` filtern in der Datenbank.

### Verein

Getränke mit Korb, Veranstaltungen, Arbeitsdienst, Detail mit Anmeldung und Warteliste im iOS-Stil (`VereinBildschirmfotoTest`, Beispieldaten, JETZT ist Dienstag, 20.10.2026, 12:00):

| Getränke, hell | Getränke, dunkel | Zuletzt und Meldung | Zuletzt, dunkel | Erinnerung an den Korb |
|---|---|---|---|---|
| ![Getränke hell](docs/verein-getraenke-hell.png) | ![Getränke dunkel](docs/verein-getraenke-dunkel.png) | ![Zuletzt](docs/verein-getraenke-zuletzt.png) | ![Zuletzt dunkel](docs/verein-getraenke-zuletzt-dunkel.png) | ![Erinnerung](docs/verein-erinnerung.png) |

| Reiter Arbeitsdienst, hell | Reiter Arbeitsdienst, dunkel | Mit Ladefehler |
|---|---|---|
| ![Arbeitsdienst hell](docs/verein-arbeitsdienst-reiter-hell.png) | ![Arbeitsdienst dunkel](docs/verein-arbeitsdienst-reiter-dunkel.png) | ![Arbeitsdienst Fehler](docs/verein-arbeitsdienst-reiter-fehler.png) |

| Veranstaltungen, hell | Veranstaltungen, dunkel | Angemeldet, hell | Angemeldet, dunkel | Anmelden | Warteliste | Arbeitsdienst |
|---|---|---|---|---|---|---|
| ![Liste hell](docs/verein-veranstaltungen-hell.png) | ![Liste dunkel](docs/verein-veranstaltungen-dunkel.png) | ![Detail hell](docs/verein-veranstaltung-hell.png) | ![Detail dunkel](docs/verein-veranstaltung-dunkel.png) | ![Anmelden](docs/verein-veranstaltung-anmelden.png) | ![Warteliste](docs/verein-veranstaltung-warteliste.png) | ![Arbeitsdienst](docs/verein-arbeitsdienst.png) |

Die Bilder bis auf das letzte entstehen ohne Gerät (Robolectric + Roborazzi, `BildschirmfotoTest`).
Die Anmeldeseiten sind seit dem Design „Stitch“ hell und folgen wie der Rest dem System (dunkel). Das letzte Bild ist der Rauchtest im Emulator: Variante `lokal`, angemeldet als
`mitglied@tcm.local` gegen den lokalen Stack (vorher: `docs/rauchtest-anmelden.png`). Gebaut mit
targetSdk 36, gelaufen auf dem API-35-Emulator.

### Konto (Spur A4)

| Konto, hell | Konto, dunkel | Persönlich und Einstellungen | Abrechnung | Meine Daten | Einwilligungen | Mandat | Passwort | Kündigung |
|---|---|---|---|---|---|---|---|---|
| ![Konto hell](docs/konto-hell.png) | ![Konto dunkel](docs/konto-dunkel.png) | ![Einstellungen](docs/konto-einstellungen-hell.png) | ![Abrechnung](docs/konto-abrechnung-hell.png) | ![Meine Daten](docs/konto-daten-dunkel.png) | ![Einwilligungen](docs/konto-einwilligungen-hell.png) | ![Mandat](docs/konto-bank-hell.png) | ![Passwort](docs/konto-passwort-hell.png) | ![Kündigung](docs/konto-kuendigung-hell.png) |

| Ohne Mandat, hell | Ohne Mandat, dunkel | Mandat wechseln | Nach dem Wechsel |
|---|---|---|---|
| ![Ohne Mandat hell](docs/konto-ohne-mandat-hell.png) | ![Ohne Mandat dunkel](docs/konto-ohne-mandat-dunkel.png) | ![Mandat wechseln](docs/konto-mandat-wechseln-hell.png) | ![Nach dem Wechsel](docs/konto-bank-gewechselt-hell.png) |

Fehlt das Mandat und ist etwas offen, ist die Karte „Offen“ rot und führt zum Formular (TCM-123,
`kern/Mandatregeln.kt`). Unter „Bankverbindung & Mandat“ fügt die Person ihr Mandat hinzu oder wechselt es.

Weitere Bilder (je hell und dunkel, mit Ladefehler, beim Laden) unter `docs/konto-*.png`, aus
`KontoBildfotoTest` mit Beispieldaten ohne Netz.

#### Ideen & Fehler (TCM-103)

| Ideen, hell | Ideen, dunkel | Leer | Ladefehler | Idee vorschlagen | Fehler melden, dunkel |
|---|---|---|---|---|---|
| ![Ideen hell](docs/ideen-hell.png) | ![Ideen dunkel](docs/ideen-dunkel.png) | ![Ideen leer](docs/ideen-leer-hell.png) | ![Ideen Fehler](docs/ideen-fehler-hell.png) | ![Blatt Idee](docs/ideen-blatt-hell.png) | ![Blatt Fehler](docs/ideen-blatt-fehler-dunkel.png) |

Im eigenen Konto (nicht unter „Familie“) die Gruppe „App“: „Ideen“ führt zur Liste
(`konto/IdeenBildschirm.kt`, Ziel `KontoIdeen`), „Fehler melden“ öffnet das Blatt mit
„Fehler“ (`konto/IdeenBlatt.kt`). Die Liste sortiert nach „Beliebt“ oder „Neu“; die
Herz-Kapsel schaltet die eigene Stimme sofort um und geht zurück, wenn die Datenbank ablehnt.
`daten/Ideendaten.kt` ruft `ideen`, `idee_stimme_setzen` und `rueckmeldung_anlegen` immer ohne
Kopf (es handelt die angemeldete Person) und schickt `p_plattform = android` und `versionName`
mit. Beispieldaten aus `IdeenBildfotoTest`.

#### Tennis im Konto

| Tennis, hell | Tennis, dunkel | Ohne Angaben |
|---|---|---|
| ![Tennis hell](docs/konto-tennis-hell.png) | ![Tennis dunkel](docs/konto-tennis-dunkel.png) | ![Tennis leer](docs/konto-tennis-leer.png) |

Unter „Notfallkontakt“ steht der Eintrag „Tennis“ mit dem Stand („LK14,5 · nuLiga 12345678“
oder „Noch keine Angaben“). Das Blatt prüft LK und nuLiga-ID mit `kern/Profil.kt`
(`tennisEingabePruefen`), gelesen aus `mein_profil()`, geschrieben über `person_aendern`.

#### Für wen? (Umschalter)

| Zu, eigene Person | Für Ben, hell | Für Ben, dunkel | Blatt offen | Kopf abgelehnt |
|---|---|---|---|---|
| ![Zu](docs/konto-umschalter-zu-hell.png) | ![Für Ben](docs/konto-umschalter-ben-hell.png) | ![Für Ben dunkel](docs/konto-umschalter-ben-dunkel.png) | ![Offen](docs/konto-umschalter-offen-hell.png) | ![Abgelehnt](docs/handeln-abgelehnt-hell.png) |

| Zugang pausieren | dunkel | Abrechnung mit Zahler | dunkel | Ohne Mandat | dunkel |
|---|---|---|---|---|---|
| ![Zugang](docs/konto-zugang-kind-hell.png) | ![Zugang dunkel](docs/konto-zugang-kind-dunkel.png) | ![Zahler](docs/konto-abrechnung-zahler-hell.png) | ![Zahler dunkel](docs/konto-abrechnung-zahler-dunkel.png) | ![Ohne Mandat](docs/konto-bank-ohne-mandat-hell.png) | ![Ohne Mandat dunkel](docs/konto-bank-ohne-mandat-dunkel.png) |

Ist ein vertretenes, minderjähriges Kind mit eigenem Zugang gewählt, gibt es „Zugang
pausieren“ (`kinderzugang_pausieren`, ohne Kopf). Die Abrechnung einer anderen Person zeigt,
wer zahlt und ob dieser Zahler ein Mandat hat (`mein_beitrag.zahler`).

Wer für Kinder handeln oder für andere zahlen darf, wählt oben im Tab Konto die Person
(`bildschirme/Umschalter.kt`, der einzige neue Baustein des Umbaus). Zur Wahl stehen
`IchLogik.abrechnungsPersonen` aus dem Kern; wer nur zahlt, steht unter „Nur Abrechnung“ und
ändert nur die Abrechnung. Die Wahl hält `daten/Handeln.kt` und merkt sie im DataStore; beim
Abmelden ist sie weg. Den Kopf `x-tcm-person` setzt `Rpc` nur für die RPCs, die ihn laut
`docs/native/app-api.json` lesen (`KopfTest`), `mein_beitrag` und `meine_forderungen` mit
`abrechnungKopf`. Ist eine andere Person gewählt, steht in Plätze, Verein, Konto und Onboarding
„Du handelst für …“ mit „Zurück zu mir“. Lehnt die Datenbank den Kopf ab, geht die App auf die
eigene Person zurück, lädt `ich()` neu und zeigt einmal den Satz der Datenbank. Widgets und Push
zeigen immer die angemeldete Person.

#### Nur für Mitglieder

| Buchen | Getränke, dunkel |
|---|---|
| ![Buchen](docs/nur-mitglieder-buchen-hell.png) | ![Getränke](docs/nur-mitglieder-getraenke-dunkel.png) |

Wer (für die gewählte Person) kein Mitglied ist, sieht in Buchen und Getränke statt der Liste
einen Leerzustand mit „Mitglied werden“; der Knopf öffnet den Antrag im Web (`/antrag`), ohne
Webadresse (lokal) gibt es ihn nicht (`bildschirme/NurMitglieder.kt`).

### Verwaltung (Spur A7)

| Plätze | Plätze, dunkel | Serien | Serien, dunkel | Sperren | Serie anlegen | Serie ändern | Schrift 200 % |
|---|---|---|---|---|---|---|---|
| ![Plätze hell](docs/verwaltung-plaetze-hell.png) | ![Plätze dunkel](docs/verwaltung-plaetze-dunkel.png) | ![Serien hell](docs/verwaltung-serien-hell.png) | ![Serien dunkel](docs/verwaltung-serien-dunkel.png) | ![Sperren](docs/verwaltung-sperren-dunkel.png) | ![Serie anlegen](docs/verwaltung-serie-anlegen-hell.png) | ![Serie ändern](docs/verwaltung-serie-hell.png) | ![Schrift 200 %](docs/verwaltung-plaetze-schrift-200.png) |

Beispieldaten aus `VerwaltungAttrappe` (`VerwaltungBildschirmfotoTest`), ohne Netz; weitere unter
`docs/verwaltung-*.png`.

### Onboarding und Push (Spur A6)

| Deine Daten | Rechtliches | Mandat, dunkel | Lastschrift nicht eingerichtet | Freigeschaltet | App-Einstellungen | Push-Schalter |
|---|---|---|---|---|---|---|
| ![Stammdaten](docs/onboarding-stammdaten-hell.png) | ![Rechtliches](docs/onboarding-rechtliches-hell.png) | ![Mandat](docs/onboarding-mandat-dunkel.png) | ![Lastschrift nicht eingerichtet](docs/onboarding-mandat-gesperrt-hell.png) | ![Freigeschaltet](docs/onboarding-freigeschaltet-hell.png) | ![Einstellungen](docs/onboarding-einstellungen-dunkel.png) | ![Push](docs/push-schalter-hell.png) |

Weitere Schritte (Passwort, Einwilligungen, Notfallkontakt, Tennis, Lastschrift nicht eingerichtet in dunkel, Ladefehler) unter
`docs/onboarding-*.png`, aus `OnboardingBildfotoTest` mit Beispieldaten ohne Netz.

### Widgets

| Hell | Dunkel |
|---|---|
| ![Widgets hell](docs/widgets-hell.png) | ![Widgets dunkel](docs/widgets-dunkel.png) |

„Meine nächsten Spiele“ (klein, mittel), „Nächste Veranstaltung“ (klein, mittel), „Plätze jetzt“
(mittel, groß), unten die Hinweise ohne Anmeldung und ohne Daten. Glance rechnet die Ansicht in
RemoteViews um, Robolectric bläst sie auf (`WidgetBildschirmfotoTest`, Beispieldaten aus
`WidgetBeispiel`, JETZT ist Montag, 28.09.2026, 14:00).

## Voraussetzungen

Gebaut mit AGP 9.4.1 (Kotlin ist darin eingebaut, kein Plugin `org.jetbrains.kotlin.android`),
Kotlin 2.4.21, `compileSdk` 37, `targetSdk` 36 (Mindestwert von Google Play), `minSdk` 26.
Versionen stehen gepinnt in `gradle/libs.versions.toml` und sind mindestens zwei Wochen alt.

- **JDK 21** (z. B. `brew install openjdk@21`). Gradle lädt sich selbst über den Wrapper (9.8.1).
- **Android SDK** mit genau diesen Paketen (`sdkmanager`):
  `platform-tools`, `platforms;android-37.0`, `build-tools;37.0.0` (`build-tools;36.0.0` ist die
  Vorgabe von AGP 9.4, die App setzt 37.0.0), für den Emulator zusätzlich `emulator` und
  `system-images;android-35;google_apis;arm64-v8a` (AVD z. B. `tcm-pixel`).
  `gradle.properties` setzt `android.builder.sdkDownload=false`: Fehlt etwas, bricht der Build ab,
  statt still weitere Pakete zu laden.
- Für die Variante `lokal`: der lokale Supabase-Stack (`pnpm db:start` im Repo).

```bash
export JAVA_HOME=/opt/homebrew/opt/openjdk@21/libexec/openjdk.jdk/Contents/Home
export ANDROID_HOME=$HOME/Library/Android/sdk
```

## Bauen und testen

```bash
cd apps/android
cp lokal.properties.example lokal.properties   # einmalig, Key aus `supabase status` (Publishable)
./gradlew test lint                            # alle Tests und Lint
./gradlew :app:assembleLokalDebug              # APK für den Emulator
./gradlew :app:installLokalDebug               # auf ein laufendes Gerät/Emulator
./gradlew :app:recordRoborazziLokalDebug       # Bildschirmfotos nach docs/ neu schreiben
```

`pnpm verify` im Repo-Wurzelverzeichnis berührt `apps/android` nicht (kein Teil des
pnpm-Workspace). Eine CI für Android gibt es noch nicht.

### Rauchtest im Emulator

```bash
$ANDROID_HOME/emulator/emulator -avd tcm-pixel -no-window -no-audio -no-snapshot &
adb wait-for-device
./gradlew :app:installLokalDebug
adb shell am start -n de.tcmuckensturm.app.lokal/de.tcmuckensturm.app.HauptActivity
# E-Mail und Passwort per `adb shell input tap/text` eintragen (Seed: mitglied@tcm.local, Passwort aus supabase/seed.sql)
adb exec-out screencap -p > docs/rauchtest-angemeldet.png   # je Tab: docs/geraet-<tab>.png
adb emu kill
```

Der Emulator erreicht den lokalen Stack des Rechners unter `http://10.0.2.2:54321`. Klartext-HTTP
ist nur in der Variante `lokal` und nur für `10.0.2.2`, `127.0.0.1` und `localhost` erlaubt
(`src/lokal/res/xml/netzwerk.xml`).

## Varianten

| Variante | Supabase | Paket | Name | URL-Schema | SITE_URL |
|---|---|---|---|---|---|
| `lokal` (nur Debug) | lokaler Stack, Werte aus `lokal.properties` (gitignored, Vorlage `lokal.properties.example`) | `de.tcmuckensturm.app.lokal` | TCM Lokal | `tcmlokal` | – |
| `dev` | Dev-Projekt, Werte wie `apps/ios/Konfiguration/Dev.xcconfig` (öffentlicher Publishable Key) | `de.tcmuckensturm.app.dev` | TCM Dev | `tcmdev` | `https://dev.tennisclub-muckensturm.de` |
| `prod` | **TODO** – Werte fehlen noch, die App zeigt „Konfiguration fehlt“ | `de.tcmuckensturm.app` | TC Muckensturm | `tcm` | `https://app.tennisclub-muckensturm.de` |

- Die Werte kommen als `BuildConfig` (`SUPABASE_URL`, `SUPABASE_KEY`, `SITE_URL`, `URL_SCHEMA`) in
  `start/Umgebung.kt`. Fehlt etwas, zeigt die App den Hinweis statt abzustürzen.
- **Prod-Paket gegen das Dev-Backend** (wie `TestFlight.xcconfig` in iOS):
  `./gradlew :app:bundleProdRelease -Ptcm.prodBackend=dev`.
- **Versionsnummer:** `-Ptcm.versionCode=<n>` (Standard 1).
- **Signieren:** Debug mit dem Debug-Schlüssel von Android. Release nur, wenn ein Keystore angegeben
  ist, über Gradle-Properties oder Umgebung: `tcm.keystore`/`TCM_KEYSTORE`,
  `tcm.keystorePasswort`/`TCM_KEYSTORE_PASSWORT`, `tcm.keyAlias`/`TCM_KEY_ALIAS`,
  `tcm.keyPasswort`/`TCM_KEY_PASSWORT`. Keystores (`*.keystore`, `*.jks`) sind gitignored.
- **App Links:** `autoVerify` für `https://app.tennisclub-muckensturm.de/passwort-setzen` und
  `https://dev.tennisclub-muckensturm.de/passwort-setzen`. Die Prüfung gelingt erst, wenn das Web
  unter `/.well-known/assetlinks.json` die Fingerprints liefert (`ANDROID_APP_FINGERPRINTS`, Spur
  N3); bis dahin öffnet der Link das Web, und die App kommt über das eigene Schema an den Link.

## Push (FCM)

Die App meldet ihre FCM-Marke über `register_push_token(p_token, p_platform 'android',
p_device_name, p_provider 'fcm')` an; versandt wird von der Edge Function `notification-pushes`
(`supabase/functions/notification-pushes/fcm.ts`, HTTP v1 mit `notification` und `data`). Es gibt
**kein `google-services.json` und kein Gradle-Plugin google-services**: `TcmApp` richtet FirebaseApp
von Hand aus vier BuildConfig-Werten ein (`push/PushFirebase.kt`). Fehlt einer, bleibt Push aus, der
Schalter im Konto sagt „In dieser Version der App sind Mitteilungen noch nicht eingerichtet.“, und der
Rest der App läuft normal.

**Im Firebase-Projekt anzulegen** (Firebase-Konsole, ein Projekt für alle Varianten):

1. Projekt anlegen (Google Analytics nicht nötig) und Cloud Messaging (HTTP v1) aktiv lassen.
2. Je Variante eine Android-App mit dem Paketnamen: `de.tcmuckensturm.app.lokal`,
   `de.tcmuckensturm.app.dev`, `de.tcmuckensturm.app`. SHA-Fingerabdrücke braucht FCM nicht.
3. Aus „Projekteinstellungen → Allgemein“ (bzw. der `google-services.json`, die man dort laden kann,
   aber nicht einchecken muss) die Werte ablesen: Projekt-ID (`project_id`), Absender-ID / Projektnummer
   (`project_number`), Web-API-Schlüssel (`api_key.current_key`) und je App die App-ID
   (`mobilesdk_app_id`, Form `1:<nummer>:android:<hex>`). Diese Werte sind nicht geheim; sie stecken in
   jeder ausgelieferten App.
4. Für den Versand: „Projekteinstellungen → Dienstkonten → Neuen privaten Schlüssel generieren“ und das
   JSON als Secret `FCM_SERVICE_ACCOUNT` der Edge Function setzen (Supabase, nicht im Repo).

**Properties** (Gradle-Property `-P…`/`~/.gradle/gradle.properties`, Umgebung oder für `lokal` auch
`lokal.properties`):

| BuildConfig | Gradle-Property | Umgebung | lokal.properties |
|---|---|---|---|
| `FIREBASE_PROJECT_ID` | `tcm.firebase.projectId` | `FIREBASE_PROJECT_ID` | `firebase.projectId` |
| `FIREBASE_SENDER_ID` | `tcm.firebase.senderId` | `FIREBASE_SENDER_ID` | `firebase.senderId` |
| `FIREBASE_API_KEY` | `tcm.firebase.apiKey` | `FIREBASE_API_KEY` | `firebase.apiKey` |
| `FIREBASE_APP_ID` (je Variante) | `tcm.firebase.appId.lokal` / `.dev` / `.prod` | `FIREBASE_APP_ID_LOKAL` / `_DEV` / `_PROD` | `firebase.appId.lokal` |

Verhalten wie in iOS (`App/Push*.swift`): Gefragt wird erst, wenn jemand den Schalter „Mitteilungen
aufs Handy“ umlegt (Konto oder Onboarding-Schritt „App-Einstellungen“); ab Android 13 kommt dann der
Systemdialog `POST_NOTIFICATIONS`. Vorher erzeugt Firebase keine Marke (`firebase_messaging_auto_init_enabled`
aus). Den Status zeigt `push_token_aktiv` für die zuletzt angemeldete Marke (in den Einstellungen der
App gespeichert). Eine neue Marke (`onNewToken`, beim Start der Tabs `auffrischen`) wird angemeldet und
die alte abgemeldet. `Sitzung.abmelden()` meldet vorher `remove_push_token` und verwirft die Marke bei
FCM. Der Kanal heißt „Mitteilungen“ (`mitteilungen`, im Manifest als Standard für FCM). Ist die App im
Hintergrund, zeigt das System die Nachricht; ist sie vorne, zeigt `PushDienst` sie selbst. Ein Tippen
öffnet `HauptActivity` mit `ziel`/`kind`/`event_id` aus `data`; `push/PushZiel.kt` macht daraus einen
Tab, „Neuigkeiten“ oder das Detail einer Veranstaltung (Logik wie `PushZiel.swift`), `PushNavigation.kt` öffnet es, sobald die Tabs stehen.

## Aufbau

```
apps/android
├── kern/          reines Kotlin/JVM, ohne Android: portierte Logik aus @tcm/core
├── app/           die App (Compose)
│   └── src/main/kotlin/de/tcmuckensturm/app/
│       ├── start/        Umgebung, Sitzung (Weiche), StartLogik, Passwortlink, PasswortAblauf
│       ├── daten/        Supabase-Client, Sitzungsspeicher, Verschluesselung, Fehlerform, Zugangsdaten
│       ├── theme/        TcmTheme aus packages/ui/generated/Tokens.kt, Schriften, Erscheinungsbild
│       ├── navigation/   HauptTab (die Tabs), HauptTabs (ein NavHost)
│       ├── push/         PushZentrale, Firebase/FCM, PushSchalter, PushZiel, PushNavigation
│       ├── bildschirme/  anmeldung, keinzugang, onboarding, home, plaetze, verein, konto, verwaltung
│       └── widgets/      die drei Glance-Widgets, Schnappschuss, WidgetArbeit (WorkManager)
└── docs/          Bildschirmfotos
```

Für parallele Spuren gilt:

- **Je Tab ein Paket** unter `bildschirme/` mit einer Datei `<Tab>Graph.kt`: ein
  `@Serializable data object <Tab>Graph` (Ziel des Tabs), ein Startziel und
  `NavGraphBuilder.<tab>Graph(nav)`. Weitere Ziele eines Tabs kommen in dessen Paket und Graph.
  `navigation/HauptTabs.kt` bindet die Graphen ein und muss dafür nicht angefasst werden.
- **Datenzugriff je Bereich in einer eigenen Datei** unter `daten/` (wie `Zugangsdaten.kt`):
  `Platzdaten.kt`, `Startdaten.kt`, `Vereinsdaten.kt`, `Kontodaten.kt` … Nur RPCs aus
  `docs/native/app-api.md`, Fehlertexte über `translateDbError` bzw. `Meldung`.
- **Kernlogik** nach `kern/` (Paket `de.tcmuckensturm.kern`), je Thema eine Datei, geprüft gegen die
  Golden Files.
- Sprung in einen anderen Tab: `LocalZuTab.current(HauptTab.VEREIN)`. Sitzung und Client:
  `LocalSitzung.current`.
- Die Widgets liegen im Paket `widgets/` von `:app`, nicht in einem eigenen Modul: Sie laufen
  im Prozess der App und brauchen deren Client, `Startdaten`/`Vereinsdaten`, `HomeLogik` und die
  Tokens. Ein Modul `:widgets` hätte das alles erst in ein drittes Modul verschieben müssen.

## Was schon da ist

- **Start-Logik** (`start/StartLogik.kt`, wie `StartLogik.swift`): ohne Sitzung „Anmelden“, sonst
  `ich()` (ein jsonb-Objekt, gelesen von `kern/Ich.kt`): kein Zugang (`zugangsGrund`) → „Kein
  Zugang“ (meldet ab), Onboarding offen → Onboarding, sonst Tabs Home, Plätze, Verein, Konto und
  „Verwaltung“ bei Platzrechten (`rollen`, `volle_rechte`). Die Weiche (`start/Sitzung.kt`) folgt `sessionStatus` von supabase-kt.
- **Sitzung** (`daten/Sitzungsspeicher.kt`): als JSON, AES-256-GCM-verschlüsselt mit einem Schlüssel
  im Android Keystore (Alias `tcm-sitzung`), abgelegt in einem DataStore. Kein
  `EncryptedSharedPreferences` (abgekündigt). Was nicht entschlüsselt werden kann (neuer Schlüssel
  nach Neuinstallation, Sicherung), gilt als abgemeldet und wird gelöscht. Keine Cloud-Sicherung
  (`allowBackup=false`).
- **Anmelden, Passwort vergessen, Passwort festlegen** wie in iOS, Texte wortgleich mit der
  Expo-App: Autofill über `ContentType` (Benutzername/E-Mail, Passwort, neues Passwort), Fehler über
  `kern/Anmeldefehler.kt`, Link-Auswertung `start/Passwortlink.kt` (`token_hash` + `type`,
  übergangsweise Sitzung im Fragment, Fehler im Link), Rückfrage, wenn schon ein anderes Konto
  angemeldet ist, 15 s Frist beim Einlösen. Der Client nutzt `FlowType.IMPLICIT` wie supabase-js.
- **Kein Zugang** wie iOS (`kern/Zugang.kt`).
- **Abmelden** zentral in `Sitzung.abmelden()` (global, ohne Netz nur lokal).
- **Theme:** Farben, Abstände, Radien und Schrift aus `packages/ui/generated/Tokens.kt` (als
  Quellverzeichnis eingebunden, nicht kopiert), Hell/Dunkel/System in einem DataStore
  (`erscheinungsbild`), Space Grotesk (Titel, Zahlen, Knöpfe) und DM Sans (Fließtext) unter `res/font` (Lizenz:
  `assets/lizenzen/OFL-Schriften.txt`).
- **Design „Stitch“** (Entwürfe gelöscht, Maßstab heute `docs/design/ios-stil.md`): weißer Grund, kräftiges Blau einmal je Screen (die
  Hauptaktion, der gewählte Tag, ein Fortschrittsbalken), Hellblau für Zweitknöpfe und Ausgewähltes,
  Gelb nur für „deins“ (`DeinMarker`, eigener Block im Plan, Zähler an der Glocke), Rot nur
  destruktiv. Alle Knöpfe kommen aus `bildschirme/Bausteine.kt`: `Knopf` mit `Knopfstufe`
  (HAUPT, ZWEIT, LEISE, GEFAHR, GEFAHR_LEISE) und `Knopfgroesse` (40/52/56), Kurzformen
  `Hauptknopf`, `Zweitknopf`, `LeiserKnopf`.
- **Home** (`bildschirme/home`, `bildschirme/nachrichten`, `daten/Startdaten.kt`): Kicker und
  „Hallo, Vorname“ mit Glocke (Zähler, Blatt, gelesen markieren), Karte mit dem nächsten eigenen
  Termin, „Platz buchen“ und „Getränk eintragen“, „Jetzt frei“ als Liste, offene Spiele
  („Mitspielen“ bzw. „Du bist dabei“) und ein Streifen zur nächsten Veranstaltung
  (`veranstaltungen_fuer_mich`). Der laufende Monat steht im Konto, Neuigkeiten hinter der Glocke.
  Herunterziehen zum Aktualisieren. Jeder Abschnitt lädt für sich (`Abschnitt`), Texte als reine
  Funktionen in `HomeLogik`.
- **Plätze** (`bildschirme/plaetze`, `daten/Platzdaten.kt`, wie iOS): Tagwahl über `vorlauf_tage`,
  eine Ansicht: der Belegungsplan (Plätze als Spalten, Zeit senkrecht), belegt/frei/eigene/
  Sperre, Pull-to-refresh, Realtime-Kanal `plan-<datum>` auf `belegungen` (höchstens ein Nachladen je
  Sekunde) und Nachladen beim Zurückkommen in den Vordergrund. Buchungsblatt mit Art, Mitspielern
  (Mitgliedersuche), Gästen, „Mitspieler gesucht“ und Kontingent; eigene Buchung (Mitspieler ändern,
  stornieren mit Grund, Mitspielersuche, Serientermin absagen), Mitspielen; mit Platzrechten Sperren
  und Umsetzen mit Rückfrage vor dem Verdrängen. Reine Ansichtslogik in `PlaetzeLogik.kt`.
- **Kern** (`kern/`): Zeit (`berlinTime`, `dayTag`, `minutesOf`, `timeToMinutes`, `minutesToTime`,
  `dayLabel` …), Startseite (`upcomingBookings`, `bookingKicker`, `relativeTimeLabel`,
  `groupNotifications`, `occupancyKind`, Zeitleiste …), Belegung (`canStartAt`, `freeCourtsNow`),
  Platzplan (`freeSlotsOfDay`, `freeGaps`, `bookingActions`, `checkPlayers`, `umsetzZiele` …),
  offene Spiele, `Geld.formatCents`,
  `translateDbError`, Anmeldefehler, `zugangsGrund`, `sichererWeiterPfad`, für das Konto
  `memberProfileSchema` (`Profil.kt`), Kündigung (`Kontoloeschung.kt`), `CHARGE_KIND_LABEL` und
  `merkmalBeschreibung` (`Merkmaltexte.kt`), `Zahlen.deutsch`.
- **Konto** (`bildschirme/konto/`, wie `Bildschirme/Konto/` in iOS): oben rechts die Glocke, der
  Name groß mit Avatar (führt zu Meine Daten), blau „Offen · N Posten“ mit „Abrechnung ansehen“
  (Ziel `KontoAbrechnung`: Einzugskarte mit den Stufen, Posten mit Datumskachel; `meine_forderungen` plus
  laufende Getränke, zurückgebuchte Lastschriften rot), die Karte „Persönlich“ (Meine Daten,
  Notfallkontakt, Tennis, Bankverbindung & Mandat, Einstellungen), Datenschutz,
  Impressum, Abmelden, abgesetzt die Kündigung. Einstellungen (Ziel `KontoEinstellungen`):
  Erscheinungsbild als Vorschau, Mitteilungen, Einwilligungen, Passwort. Alle Unterseiten teilen das
  `KontoModell` von `KontoStart`. Die Formulare sind eigene Seiten (Ziel `KontoFormular`, mit
  Änderungen fragt Zurück erst nach, „Speichern“ unten fest): Meine Daten und Notfallkontakt (geprüft mit `kern/Profil.kt`, dann
  `person_aendern` nur mit geänderten Feldern), Einwilligungen
  (`meine_merkmale`, nur selbst pflegbare), Bankverbindung & Mandat (`mein_mandat`, hinzufügen und wechseln mit `mandat_erteilen`, IBAN nur mit den
  letzten vier Stellen), Passwort ändern (`Sitzung.passwortSpeichern(imKonto = true)`: ohne Sitzung
  „neu anmelden“ statt „Link abgelaufen“), Mitgliedschaft kündigen (`kuendigen`,
  zurücknehmen mit `kuendigung_zuruecknehmen`) bzw. ohne Mitgliedschaft Konto löschen
  (`konto_loeschen_pruefen`, `konto_loeschen`; Texte aus `kern/Kontoloeschung.kt`). Erscheinungsbild System/Hell/Dunkel wirkt sofort und bleibt
  gespeichert. Abmelden mit Rückfrage über `Sitzung.abmelden()`. Gespeichert meldet eine Snackbar.
  Datenzugriff nur über RPCs (`daten/Kontodaten.kt`, Getränke und Arbeitsdienst aus
  `daten/Startdaten.kt`). Stunden sind ganze Zahlen („6 / 10 h“). Der
  Inhalt liegt im `KontoModell` (ViewModel) und lädt beim Zurückkehren in den Tab still nach. Dazu der
  Push-Schalter „Mitteilungen aufs Handy“ (`push/PushSchalter.kt`), oben rechts die Glocke aus
  `bildschirme/nachrichten`.
- **Onboarding** (`bildschirme/onboarding/`, wie `Bildschirme/Onboarding/` in iOS): alle Schritte
  (Passwort, Deine Daten, Satzung und Datenschutz, Notfallkontakt, SEPA-Mandat, Einwilligungen,
  Tennis, App-Einstellungen). Welche Schritte es gibt und was Pflicht ist, liefert `mein_onboarding()`
  (`schritte`, gelesen von `kern/Onboarding.kt`); die App ordnet nur ein. Je Schritt die RPC aus
  `daten/Onboardingdaten.kt` (`onboarding_stammdaten_speichern`, `rechtstexte_zustimmen`,
  `person_aendern`, `mandat_erteilen` ohne Kopf, `merkmal_setzen`). Nach dem letzten Pflichtschritt
  `onboarding_abschliessen()`; lehnt die Datenbank ab, springt der Assistent zum ersten offenen
  Pflichtschritt. Im Schritt Mandat für ein Kind steht der Hinweis, zu sich zu wechseln: das Mandat
  gilt immer für das angemeldete Konto. Danach sind die Schritte freiwillig, fertig geht es über
  `Sitzung.onboardingVerlassen()` in die Tabs. Geburtsdatum per Material-Datumswähler (deutsch, 1900 bis
  heute), Zurück-Geste einen Schritt zurück, unten Datenschutz, Impressum, Abmelden. Der Ablauf liegt im
  `OnboardingModell` (ViewModel).
- **Verwaltung** (`bildschirme/verwaltung/`, `daten/Verwaltungsdaten.kt`, wie
  `Bildschirme/Verwaltung/` in iOS): Tab nur mit Platzrechten oder Admin (`ich()`), Segmente
  „Plätze“ und „Serien“ als Reiter. Plätze zum Lesen mit dem Zustand von jetzt (frei,
  gesperrt bis …, Serie bis …, stillgelegt als Pille; aus `plaetze_uebersicht` und `tagesplan`); eine
  Sperrung führt in den Tab Plätze. Blätter: Plätze sperren (`sperrung_anlegen`, zweistufig mit
  Rückfrage vor dem Verdrängen), Serie anlegen (`serie_vorschau` als Vorschau, dann
  `serie_anlegen`), Serie ändern (`serie_aendern`, zweistufig) oder beenden (`serie_beenden`, mit
  Rückfrage). Die Blätter wie in iOS: ✕ links, der Knopf unten fest, Plätze und Wochentage als
  runde Knöpfe. Die Hauptaktion ist das blaue Plus oben rechts (sperren bzw. Serie anlegen), die
  Meldung danach über der Liste. Unten der Weg ins Web als Karte (Admins
  `SITE_URL/admin`, Platzwart `SITE_URL/admin/plaetze`) als Custom Tab (`androidx.browser`),
  ohne Webadresse (lokal) ohne Verweis. Uhrzeit und Datum stehen in grauen Feldern und öffnen Uhr
  bzw. Kalender (`ZeitFeld`, `DatumFeld`); reine Logik in `VerwaltungLogik.kt`.
- **Gemeinsame Bausteine** (`bildschirme/Bausteine.kt`): `GrosserKopf` (Titel, Glocke, Avatar
  auf allen Tabs gleich), `Hauptknopf` (groß oder `kompakt`, `rot`, gesperrt neutral mit Grund),
  `LeiserKnopf`, `Leise`, `Hinweis`, `Erneut`, `ImVordergrund`, `randlos`. Für große Schrift:
  `grosseSchrift()`, `NebeneinanderOderUntereinander`, `GedeckelteSchrift` (Datumskacheln,
  Segmente, Zähler) und `mitTrennung()` (deutsche Silbentrennung). Initialen in
  `daten/Startdaten.kt` (`Initialen`), lenientes `ZahlOderText` und `formatiert()` (Ziffern immer
  deutsch, unabhängig von der Gerätesprache) in `kern/Zahlen.kt`.
- **Release:** R8 mit Ressourcen-Schrumpfen, Regeln für die `@Serializable`-Klassen
  und die fehlenden JVM-Klassen von Ktor (slf4j, `java.lang.management`) in `app/proguard-rules.pro`.
  `assembleProdRelease -Ptcm.prodBackend=dev` ergibt unsigniert rund 5,0 MB. Launcher-Icon
  adaptiv (`mipmap-anydpi/ic_launcher.xml`: das Vereinslogo wie auf iOS, Hintergrund im Blau des
  Logos, Vordergrund und monochrom als Vektor, nachgezeichnet aus dem iOS-Icon); PNGs entfallen,
  da `minSdk` 26.
- **Ränder:** Edge-to-Edge mit deckender Fläche unter der Statusleiste (`HauptTabs`), Tastatur über
  `imePadding()` (die Tab-Leiste wird über `consumeWindowInsets` abgezogen).

### Tab Verein (`bildschirme/verein`, wie `Bildschirme/Verein` in iOS)

- **Reiter** Getränke, Veranstaltungen und Arbeitsdienst unter dem Kopf mit dem Segment, gemerkt unter
  `tcm-verein-reiter` (SharedPreferences), beim ersten Mal Getränke. Darüber eine Veranstaltung im
  Detail (`VeranstaltungZiel`), Zurück-Pfeil und -Geste über den NavHost.
- **Getränke:** „Dein Monat“ als eine Zeile mit der Summe (`sumOpenDrinks`), je Kategorie eine
  Gruppe mit Mengen-Steppern (`VereinZeilen.kt`), Korb erst mit
  „Eintragen“ gebucht (je Artikel `entnahme_buchen`, nacheinander), Rückmeldung als Snackbar
  (`drinkBatchReport`), Fehlgeschlagenes bleibt im Korb. „Zuletzt“ hinter „Dein Monat“ (Ziel
  `GetraenkeZuletzt`, mit dem Modell des Reiters) mit Zurücknehmen, solange die Zeile
  `stornierbar_bis` nennt (Takt alle 30 s).
- **Arbeitsdienst:** Dein Stand (`mein_arbeitsdienst`, Balken), Kommende Einsätze (Veranstaltungen der Art
  `arbeitseinsatz`), Geleistet (`meine_arbeitsstunden`); jede Quelle lädt für sich. Stunden sind
  ganze Zahlen.
- **Korb** in `VereinZustand`, gehalten von `VereinTab` in `HauptTabs`: übersteht Reiter- und
  Tab-Wechsel, ist mit dem Abmelden weg. Wer die Getränke mit vollem Korb verlässt, bekommt die
  Rückfrage „Noch nicht eingetragen“ mit dem Weg zurück.
- **Veranstaltungen** als Gruppen je Monat, jede Zeile mit Datumskachel (`EventZeile`),
  ohne Arbeitsdienste, Vergangenes umschaltbar; **Detail** mit Eckdaten, Belegung als
  Zahl, Anmelden mit Begleitpersonen und Bemerkung, Ändern, Abmelden mit Rückfrage, Warteliste mit
  Platz, eigene Gebühr aus `meine_gebuehr_cent` und `meine_forderung_stand`.
- **Sprung von außen:** `LocalZuVerein.current(VereinZiel.Veranstaltung(id))` (auch `Getraenke`,
  `Veranstaltungen`, `Arbeitsdienst`) wechselt den Tab und öffnet das Ziel.
- Laden und Schreiben: `daten/Vereinsdaten.kt` (eigene Getränke und Name über `Startdaten`), Kern:
  `kern/Veranstaltungen.kt`, `Getraenke.kt`, Forderungsarten aus `Merkmaltexte.kt` (Konto).
  Kopf, Karte, Leerzustand und Fehlerzeile aus `bildschirme/Bausteine.kt`, die Glocke aus `nachrichten`.

- **Widgets** (`widgets/`, wie `apps/ios/TCMWidgets`): „Meine nächsten Spiele“, „Plätze jetzt“
  und „Nächste Veranstaltung“ mit Glance 1.2. Alle lesen einen Schnappschuss
  (`WidgetSchnappschuss`, JSON unter `noBackupFilesDir`, nur eigene Termine mit Mitspielern,
  Belegung ohne Namen, Veranstaltungen). Home und die Veranstaltungsliste legen ihn nach jedem
  Laden ab (`WidgetBruecke`); dazu lädt die `WidgetArbeit` (WorkManager, eine Kette
  `tcm-widgets`) selbst: alle 30 Minuten, zu Beginn und kurz nach Ende des nächsten eigenen
  Spiels und um Mitternacht in Berlin (`WidgetZeitplan`), nur solange ein Widget liegt. Sie nimmt
  den einen Supabase-Client der App (`TcmApp.sitzung`); das Token erneuert nur supabase-kt, es
  gibt keinen zweiten Client, der mit demselben Refresh-Token um die Wette läuft. Ohne Sitzung
  oder Zugang wird der Schnappschuss gelöscht und das Widget zeigt „In der App anmelden“; beim
  Abmelden ebenso (`Sitzung(nachAbmelden)`). Ein Tippen öffnet die App über das eigene Schema
  (`tcmlokal://plaetze`, `…://verein/veranstaltung/<id>`), `HauptActivity` gibt den Pfad an die
  `PushZentrale`, `PushZiel.ausPfad` führt hin wie bei einer Push-Nachricht. Farben aus den Tokens (hell/dunkel nach System), Material
  You bewusst nicht. Barlow geht in RemoteViews nicht; statt Barlow Semi Condensed steht
  `sans-serif-condensed`. Vorschau in der Auswahl: ab Android 12 `layout/vorschau_*.xml`, davor
  die Bilder `drawable-nodpi/vorschau_*.png` (aus dem Bildschirmfoto-Test).

## Tests

- `:kern` (JUnit 5): ein generischer Lader für `packages/core/golden/*.json` (als Testressource
  eingebunden) prüft jede Datei auf Lesbarkeit und jeden Fall der portierten Funktionen
  (`KernGoldenTest`, `StartseiteGoldenTest`, `KontoGoldenTest`, für den Verein `VereinGoldenTest`: alle `event*`,
  `basket*`, `changeBasket`, `canVoidSelf`, `drinkBatchReport`, `formatCents`), dazu `StartseiteTest`,
  `AnmeldefehlerTest` mit den Fällen aus `anmeldefehler.test.ts`, `ProfilTest` (Fälle aus `schemas.test.ts` und
  `kontoloeschung.test.ts`) und `ZahlenTest`.
- `:app` (JUnit 4, Robolectric, nur Variante `lokalDebug`): `StartLogikTest`, `PasswortlinkTest`
  (Fälle aus `apps/mobile/src/lib/passwortlink.test.ts`), `PasswortAblaufTest`, `UmgebungTest`,
  `SitzungsspeicherTest` (Verschlüsselung, Unlesbares, Löschen), `FehlerformTest`, `StartdatenTest`, `HomeLogikTest`, `ThemeTest`
  (Schriften, Farbschema) `BildschirmfotoTest`, `HomeBildschirmfotoTest`, für das Konto
  `KontoLogikTest` (Fälle aus `KontoTests.swift`), `ErscheinungsbildSpeicherTest` und `KontoBildfotoTest`, für Plätze
  `PlaetzeLogikTest`, `PlaetzeModellTest` (gegen `PlatzAttrappe`, inkl. Drossel) und
  `PlaetzeBildschirmfotoTest`, für den Verein `VereinLogikTest` (Texte, Decoding, Korb und Erinnerung)
  und `VereinBildschirmfotoTest`, für die Verwaltung `VerwaltungLogikTest` (Fälle aus
  `VerwaltungTests.swift`), `VerwaltungModellTest` (gegen `VerwaltungAttrappe`) und
  `VerwaltungBildschirmfotoTest` (inkl. Sprung in den Tab Plätze und Web-Link je nach Rechten); für Onboarding und Push `OnboardingLogikTest` und `OnboardingModellTest`
  (Ablauf mit Ersatzdaten, Fälle aus `OnboardingTests.swift`), `PushZielTest` (Fälle aus `PushTests.swift`),
  `PushZentraleTest` (An-/Abmelden, neue Marke, ohne Erlaubnis) und `OnboardingBildfotoTest`. Für
  den Umschalter `KopfTest` (gegen `docs/native/app-api.json`), die Servertests je Bereich
  (`*datenServerTest` gegen eine Attrappe von PostgREST) und die Fotos in `KontoBildfotoTest`. In `:kern`
  `OnboardingTest` (Fälle aus `onboarding.test.ts` und `iban.test.ts`; Golden Files gibt es dafür nicht).
- Widgets: `WidgetLogikTest` (Fälle aus `WidgetTests.swift`: Kodierung, Zeitplan, Plätze,
  Links, dazu Zeitleiste und Ziele), `WidgetLadenTest` (Ablage, Laden und Lauf gegen eine
  Attrappe) und `WidgetBildschirmfotoTest`.
- Der Android Keystore fehlt in Robolectric. Die Tests des Sitzungsspeichers nehmen deshalb einen
  Software-Schlüssel; der echte Keystore läuft im Emulator-Rauchtest.

## Was fehlt

- Widgets: Generated Previews (Android 15, `providePreview`) und ein Rauchtest auf dem Gerät
  (Hinlegen, Tippen, Laden im Hintergrund) stehen aus.
- Push: das Firebase-Projekt selbst und seine Werte (siehe „Push (FCM)“); ohne sie ist Push aus.
- Prod-Werte (Supabase-URL und -Key), Release-Keystore, Fingerprints in `assetlinks.json`.
- Emulator-Image für API 36/37: Der Rauchtest läuft auf API 35, das Verhalten unter targetSdk 36
  auf einem Android-16-Gerät ist noch nicht geprüft.
