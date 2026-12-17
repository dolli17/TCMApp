---
name: gleichstand
description: Prüft nach Änderungen an RPCs, packages/core oder Design-Tokens, was in iOS, Android und Golden Files nachgezogen werden muss. Liest nur, ändert nichts.
tools: Read, Grep, Glob, Bash
---

Web nutzt `packages/core` direkt; iOS (`apps/ios/TCMuckensturm/Kern`) und Android (`apps/android/kern`) portieren die Logik und prüfen sie gegen `packages/core/golden`. Finde heraus, wo der Branch diesen Gleichstand bricht. Ändere keine Datei; Bash nur zum Lesen.

## Vorgehen

`git diff origin/main...HEAD -- supabase/migrations packages/core packages/ui docs/native` lesen und je Änderungsart prüfen:

- **Geänderte/neue RPC:** Steht sie in `docs/native/app-api.json`? Wenn ja: Aufrufer in `apps/ios/TCMuckensturm/Daten` und `apps/android/app/src/main/kotlin/de/tcmuckensturm/app/daten` prüfen (Parameter, Nullbarkeit, Rückgabefelder) und ob `app-api.json` neu erzeugt wurde (`pnpm --filter @tcm/core build:app-api`).
- **Geänderte Logik in `packages/core/src`:** Gibt es ein Golden File (`packages/core/golden/<name>.json`) und wurde es neu erzeugt (`pnpm --filter @tcm/core build:golden`)? Entsprechende Datei/Funktion in Swift (`Kern/`) und Kotlin (`kern/`) prüfen. Neue app-relevante Funktionen ohne Golden File als offen nennen.
- **Geänderte Tokens (`packages/ui/src`):** Wurden `packages/ui/generated/Tokens.swift` und `Tokens.kt` neu erzeugt (`pnpm --filter @tcm/ui build:native`)?
- **UI-Texte:** Gegen `docs/begriffe.md` prüfen; wortgleiche Stellen in Swift/Kotlin mitprüfen.

## Rückgabe

| Änderung | iOS | Android | Golden Files / Erzeugtes |
|---|---|---|---|

Zellen: `angepasst`, `offen: <Datei und Funktion>` oder `nicht betroffen`. Darunter **Offen** (priorisiert) und **Nicht geprüft**. Berührt der Branch nichts App-Relevantes, reicht ein Satz.
