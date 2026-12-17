# Android-App – Hinweise für Agents

Kotlin und Jetpack Compose (minSdk 26). Details: `apps/android/README.md`.

## Befehle

```bash
cd apps/android
export JAVA_HOME=/opt/homebrew/opt/openjdk@21/libexec/openjdk.jdk/Contents/Home
export ANDROID_HOME=$HOME/Library/Android/sdk
cp lokal.properties.example lokal.properties   # einmalig, Key aus `supabase status`
./gradlew test lint                            # alle Tests + Lint (lokalDebug: :app:lintLokalDebug)
```

- **Cloud-Sitzung:** `bash scripts/claude/android-cloud.sh gradle test lint :app:lintLokalDebug` (aus Repo-Wurzel; keine `lokal.properties` anlegen).
- `gradle.properties` setzt `android.builder.sdkDownload=false`: fehlende SDK-Pakete brechen ab (Liste in `README.md`).

## Aufbau

- `kern/` – reines Kotlin/JVM: portierte Logik aus `@tcm/core`, geprüft gegen `packages/core/golden`
- `app/…/daten/` – Supabase-Client und RPC-Aufrufe je Bereich
- `app/…/bildschirme/` – Oberfläche, je Tab ein Paket mit `<Tab>Graph.kt`
- `app/…/theme/` – `TcmTheme` aus `packages/ui/generated/Tokens.kt`
- `app/…/widgets/` – Glance-Widgets im Modul `:app`

## Regeln

- **Keine eigene Geschäftslogik:** Nur RPCs (`docs/native/app-api.md`) oder aus `@tcm/core` nach `kern/` portierte, Golden-File-geprüfte Logik.
- **Gleichstand mit iOS:** Verhaltensänderungen auch in `apps/ios` nachziehen (oder im PR als offen benennen).
- **Navigation:** Neue Ziele kommen in den `<Tab>Graph.kt` ihres Tabs; `navigation/HauptTabs.kt` bleibt unberührt.
- **Tokens nicht von Hand ändern:** Quelle ist `packages/ui/src/tokens.ts` (`pnpm --filter @tcm/ui build:native`).
- **Abhängigkeiten:** Versionen in `gradle/libs.versions.toml` gepinnt; neue Versionen erst nach mindestens zwei Wochen.
