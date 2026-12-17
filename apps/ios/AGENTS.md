# iOS-App – Hinweise für Agents

SwiftUI (iOS 17+), einzige Abhängigkeit: `supabase-swift` (gepinnt in `project.yml`). Details: `apps/ios/README.md`.

## Befehle

```bash
cd apps/ios
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
scripts/lokal-konfigurieren.sh        # einmalig: Konfiguration/Lokal.geheim.xcconfig
xcodegen generate                     # nach Änderungen an project.yml oder neuen/gelöschten Dateien
xcodebuild test -project TCMuckensturm.xcodeproj -scheme TCMuckensturm \
  -destination 'platform=iOS Simulator,name=iPhone 17' -derivedDataPath build/DerivedData
```

- `project.yml` ist die Quelle; `.xcodeproj` wird generiert und nicht eingecheckt.
- Bauen und Testen geht nur auf einem Mac, nicht in Cloud-Sitzungen.
- `scripts/test-optimiert.sh` prüft den optimierten Build (wie TestFlight); `scripts/testflight.sh` ruft es vor dem Upload auf.

## Aufbau

- `TCMuckensturm/Kern/` – reine Logik aus `@tcm/core`, geprüft gegen `packages/core/golden`
- `TCMuckensturm/Daten/` – Supabase-Client und RPC-Aufrufe je Bereich
- `TCMuckensturm/Bildschirme/` – Oberfläche je Tab
- `TCMuckensturm/Theme/` – Farben/Schrift aus `packages/ui/generated/Tokens.swift`
- `TCMWidgets/` – WidgetKit-Erweiterung (`Gemeinsam/` mit der App geteilt)

## Regeln

- **Keine eigene Geschäftslogik:** Nur RPCs (`docs/native/app-api.md`) oder aus `@tcm/core` nach `Kern/` portierte, Golden-File-geprüfte Logik.
- **Gleichstand mit Android:** Verhaltensänderungen auch in `apps/android` nachziehen (oder im PR als offen benennen).
- **Tokens nicht von Hand ändern:** Quelle ist `packages/ui/src/tokens.ts` (`pnpm --filter @tcm/ui build:native`).
- **Abmelden** nur über `Sitzung.abmelden()`.
- **Parallele Aufrufe:** `gleichzeitig(…)` aus `Daten/Gleichzeitig.swift` statt mehrerer `async let` (Absturzgefahr im optimierten Build, TCM-107).
- **Abhängigkeiten:** Neue Versionen erst nach mindestens zwei Wochen.
- **Schlüssel:** `Konfiguration/*.xcconfig` nur Publishable Keys; `*.geheim.xcconfig` bleibt gitignored.
- **Simulator** nie über AppleScript/System Events steuern – für Abläufe UI-Tests nutzen.
