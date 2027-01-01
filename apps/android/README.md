# TC Muckensturm – native Android-App

Kotlin, Jetpack Compose, Android 8.0+ (`minSdk 26`, `targetSdk 36`, `compileSdk 37`), Telefon im Hochformat, Deutsch. Design-Maßstab ist [`docs/design/ios-stil.md`](../../docs/design/ios-stil.md), der API-Vertrag [`docs/native/app-api.md`](../../docs/native/app-api.md).

## Voraussetzungen

- **JDK 21** (Gradle 9.8.1 via Wrapper), AGP 9.4.1, Kotlin 2.4.21 (Versionen gepinnt in `gradle/libs.versions.toml`)
- **Android SDK** (`sdkmanager`): `platform-tools`, `platforms;android-37.0`, `build-tools;37.0.0` (für Emulator zusätzlich `emulator` und `system-images;android-35;google_apis;arm64-v8a`, AVD `tcm-pixel`). `gradle.properties` setzt `android.builder.sdkDownload=false`.
- Für Variante `lokal`: laufender lokaler Supabase-Stack (`pnpm db:start`)

## Bauen & testen

```bash
cd apps/android
cp lokal.properties.example lokal.properties   # einmalig, Publishable Key aus `supabase status`
./gradlew test lint                            # alle Unit-Tests (:kern + :app/Robolectric) & Lint
./gradlew :app:assembleLokalDebug              # APK für Emulator
./gradlew :app:installLokalDebug               # auf Gerät/Emulator installieren
```

- **Cloud-Sitzungen:** `bash scripts/claude/android-cloud.sh gradle test lint :app:lintLokalDebug` (aus Repo-Wurzel; ohne `lokal.properties`).
- **Emulator-Verbindung:** Der Emulator erreicht den lokalen Stack unter `http://10.0.2.2:54321` (Klartext-HTTP nur in `lokal` erlaubt via `src/lokal/res/xml/netzwerk.xml`).
- **Mehrere Test-JVMs:** Die Testklassen von `:app` laufen auf bis zu vier JVMs verteilt (`app/build.gradle.kts`), je knapp 1 GB. Mit weniger: `./gradlew test --max-workers=1`.
- **CI:** Der Job `android` (`./gradlew test`) läuft bei Änderungen an `apps/android`, `packages/core/golden` oder `packages/ui/generated`.
- **Gradle in der CI:** Den Gradle-Cache legt nur `main` an (`cache-waermen.yml`), PRs laden ihn bloß. Kotlin übersetzt dort in jedem Lauf alles neu, ohne Build-Cache. Schrittweise oder mit Build-Cache übersieht Kotlin 2.4.21 manche Änderung, vor allem an `inline`-Funktionen, und ein Test bliebe zu Unrecht grün. Lokal übersetzt Kotlin schrittweise: Ist die CI rot und lokal alles grün, hilft `./gradlew test --rerun-tasks`.

## Varianten & Release

| Variante | Supabase | Paket | App-Name | URL-Schema | SITE_URL |
|---|---|---|---|---|---|
| `lokal` (Debug) | `10.0.2.2:54321` (`lokal.properties`) | `de.tcmuckensturm.app.lokal` | TCM Lokal | `tcmlokal` | – |
| `dev` | Dev-Projekt | `de.tcmuckensturm.app.dev` | TCM Dev | `tcmdev` | `https://dev.tennisclub-muckensturm.de` |
| `prod` | Prod-Projekt (noch offen) | `de.tcmuckensturm.app` | TC Muckensturm | `tcm` | `https://app.tennisclub-muckensturm.de` |

- **Prod-Paket gegen Dev-Backend:** `./gradlew :app:bundleProdRelease -Ptcm.prodBackend=dev -Ptcm.versionCode=<n>`
- **Signieren (Release):** Über Gradle-Properties oder Umgebungsvariablen `tcm.keystore`/`TCM_KEYSTORE`, `tcm.keystorePasswort`/`TCM_KEYSTORE_PASSWORT`, `tcm.keyAlias`/`TCM_KEY_ALIAS`, `tcm.keyPasswort`/`TCM_KEY_PASSWORT` (`*.keystore`/`*.jks` sind gitignored).
- **App Links:** `autoVerify` für `https://app.tennisclub-muckensturm.de/passwort-setzen` und `https://dev.…` (erfordert `ANDROID_APP_FINGERPRINTS` im Web für `/.well-known/assetlinks.json`).

## Push (FCM)

Es gibt bewusst **kein `google-services.json`** und kein `google-services`-Plugin. `PushFirebase.kt` initialisiert `FirebaseApp` aus vier BuildConfig-Werten; fehlt einer, bleibt Push sauber deaktiviert.

| BuildConfig | Gradle-Property | Umgebung | `lokal.properties` |
|---|---|---|---|
| `FIREBASE_PROJECT_ID` | `tcm.firebase.projectId` | `FIREBASE_PROJECT_ID` | `firebase.projectId` |
| `FIREBASE_SENDER_ID` | `tcm.firebase.senderId` | `FIREBASE_SENDER_ID` | `firebase.senderId` |
| `FIREBASE_API_KEY` | `tcm.firebase.apiKey` | `FIREBASE_API_KEY` | `firebase.apiKey` |
| `FIREBASE_APP_ID` | `tcm.firebase.appId.lokal`/`.dev`/`.prod` | `FIREBASE_APP_ID_LOKAL`/`_DEV`/`_PROD` | `firebase.appId.lokal` |

- Anmeldung über `push_geraet_anmelden(..., p_anbieter = "fcm")` erst nach Aktivieren des Schalters im Konto/Onboarding (`firebase_messaging_auto_init_enabled` aus); Status über `push_geraet_aktiv`; Abmeldung in `Sitzung.abmelden()` über `push_geraet_abmelden`.
- Versand-Secret `FCM_SERVICE_ACCOUNT` für die Edge Function siehe [`docs/goLive.md`](../../docs/goLive.md).

## Aufbau & Tests

```
apps/android/
  kern/    reines Kotlin/JVM ohne Android – portierte Logik aus @tcm/core (JUnit 5 + Golden Files)
  app/     Jetpack Compose App (JUnit 4 + Robolectric)
    start/        Umgebung, Sitzung (Weiche), StartLogik, Passwortlink/-Ablauf
    daten/        Supabase-Client, Sitzungsspeicher (AES-256-GCM + Android Keystore), RPCs je Bereich
    theme/        TcmTheme aus packages/ui/generated/Tokens.kt, Schriften (SIL OFL)
    navigation/   HauptTab, HauptTabs (bindet je Tab <Tab>Graph.kt ein)
    push/         PushZentrale, PushFirebase, PushSchalter, PushZiel, PushNavigation
    bildschirme/  anmeldung, keinzugang, onboarding, home, plaetze, verein, konto, verwaltung, nachrichten
    widgets/      Glance-Widgets (Meine nächsten Spiele, Plätze jetzt, Nächste Veranstaltung) + WorkManager
```

- **Sitzungsspeicher:** JSON, AES-256-GCM-verschlüsselt mit Android-Keystore-Schlüssel (`tcm-sitzung`) in DataStore (`allowBackup=false`). In Robolectric-Tests läuft ein Software-Schlüssel.
- **Widgets:** Lesen einen lokalen `WidgetSchnappschuss` (`noBackupFilesDir`, ohne Bankdaten/fremde Namen) und aktualisieren sich per WorkManager (`tcm-widgets`) über den gemeinsamen `supabase-kt`-Client.

## Offene Punkte

- Firebase-Projekt anlegen und Werte + `FCM_SERVICE_ACCOUNT` eintragen.
- Prod-Supabase-Werte, Release-Keystore, Google Play Console und Fingerprints in `assetlinks.json`.
- Widgets: Generated Previews (Android 15) und Test auf echtem Android-16-Gerät (`targetSdk 36`).
