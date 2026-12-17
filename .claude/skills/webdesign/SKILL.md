---
name: webdesign
description: Vorgehen bei Änderungen an der Oberfläche von apps/web (Seiten, CSS, Formulare, Blätter, Tabellen, Kiosk, Anmeldung). Sorgt für Einhaltung von docs/design/web.md.
---

# Webdesign

Maßstab ist `docs/design/web.md` (Einstieg: `docs/design/README.md`).

## 1. Lesen
1. `docs/design/README.md` und `docs/design/web.md` lesen.
2. Passenden Seitentyp und Vorbildseite aus `web.md` (Abschnitt 4) im Code öffnen.
3. Für Mobilansichten `docs/design/ios-stil.md` (Abschnitt 4) und den entsprechenden iOS-Bildschirm prüfen.
4. Texte gegen `docs/begriffe.md` abgleichen.

## 2. Bauen
- Vorhandene Bausteine aus `web.md` (Abschnitt 3) und `apps/web/src/components` wiederverwenden.
- Seite trägt Klasse `neu`; neues CSS nur in die passende Datei aus `web.md` (Abschnitt 6), nie in `globals.css` oder alte `ios-stil*.css`.
- Werte nur über Tokens (`var(--…)` aus `packages/ui/src/tokens.ts`; neue Tokens per `pnpm --filter @tcm/ui build:css` und `build:native` erzeugen, iOS/Android mitziehen).
- Kein `loading.tsx`, kein `window.confirm`, Rückmeldungen über Toast (`meldungZeigen`), keine Geschäftsregeln in der UI.

## 3. Ansehen
Produktions-Build lokal starten (`next dev` vorher beenden) und Fotos bei 1280/390 px, hell und dunkel prüfen:

```bash
cd apps/web && pnpm build && (pnpm exec next start -p 3001 &)
node scripts/fotos.mjs --wer admin /pfad   # oder --wer mitglied|kiosk|neu|ohne
# danach: lsof -ti tcp:3001 | xargs kill
```

Fotos gegen Vorbildseite, Kontrast, Überlauf (Exit-Code 2) und `web.md`-Grundsätze prüfen.

## 4. Absichern & Festhalten
- Aussehen per E2E-Test absichern (`apps/web/e2e/*-ios-stil.spec.ts` oder Seiten-Spec) und neue Seiten in `e2e/barrierefreiheit.spec.ts` (axe) ergänzen.
- Neue Bausteine, Seitentypen oder Design-Entscheidungen im selben PR in `docs/design/web.md` dokumentieren; Desktop- und Mobil-Fotos in die PR-Beschreibung legen.
