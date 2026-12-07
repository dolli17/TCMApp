---
name: webdesign
description: Vorgehen bei jeder Änderung an der Oberfläche von apps/web, z. B. neue Seite, Umgestaltung, CSS, Formular, Blatt, Tabelle, Kiosk oder Anmeldeseiten. Sorgt dafür, dass alles im aktuellen Webdesign (docs/design/web.md) gebaut wird. Nicht für reine Logik, RPCs oder die nativen Apps.
---

# Webdesign

Maßstab ist `docs/design/web.md`, Einstieg `docs/design/README.md`. Dieser Skill
sagt, wie man vorgeht; was gilt, steht dort. Weicht etwas im Code davon ab,
gilt `web.md`. Kommentare im Code, die `docs/design/clubhaus` oder `stitch`
nennen, sind veraltet.

## 1. Lesen

1. `docs/design/README.md` und `docs/design/web.md` ganz lesen.
2. Den **Seitentyp** bestimmen (`web.md`, Abschnitt 4) und die **Vorbildseite**
   öffnen: ihre `page.tsx`, die Komponenten und ihren Abschnitt im CSS.
3. Für das Telefon den passenden iOS-Bildschirm suchen
   (`apps/ios/TCMuckensturm/Bildschirme/…`) und dazu `docs/design/ios-stil.md`,
   Abschnitt 4. Für schmale Bildschirme gibt es keine eigenen Entwürfe.
4. Texte gegen `docs/begriffe.md` prüfen.

## 2. Bauen

- Nur Bausteine aus `web.md`, Abschnitt 3. Bevor ein neuer entsteht, in
  `apps/web/src/components` suchen, ob es ihn unter anderem Namen gibt.
- Fehlt ein Muster wirklich: mehrere Lösungen anderer Apps ansehen (Mobbin, wenn
  verbunden: Web für den Schreibtisch, iOS für das Telefon) und eine eigene
  Lösung in den Formen von `web.md` bauen. Nie das Aussehen einer fremden App
  übernehmen.
- Die Seite trägt `neu` (die Verwaltung bekommt es über `VerwaltungRahmen`).
- CSS nur in die Datei aus `web.md`, Abschnitt 6, und nur unter der Klasse der
  Seite. Nichts Neues in `globals.css` oder den älteren `ios-stil*.css`.
- Farben, Schriften, Radien nur als `var(--…)` aus den Tokens. Ein fehlender
  Wert wird Token in `packages/ui/src/tokens.ts`
  (`pnpm --filter @tcm/ui build:css`, danach Agent `gleichstand`).
- Geschäftsregeln gehören nicht in die Oberfläche (`CLAUDE.md`).
- Kein `loading.tsx`, kein `window.confirm`, keine Banner über der Seite für
  Rückmeldungen (Toast über `meldungZeigen`).

## 3. Ansehen

Den Produktions-Build lokal starten. Ein laufender `next dev` teilt sich `.next`
mit dem Build, also vorher beenden:

```bash
cd apps/web && pnpm build && (pnpm exec next start -p 3001 &)
node scripts/fotos.mjs --wer admin /admin/finanzen      # oder --wer mitglied|kiosk|neu|ohne
```

Das Skript macht Fotos bei 1280 und 390 px, hell und dunkel, und meldet Seiten,
die seitlich herausragen (Exit-Code 2). Die Fotos selbst ansehen, mit der
Vorbildseite vergleichen und auf Folgendes achten:

- Titel in Space Grotesk, Text in DM Sans, Karten mit Rand ohne Schatten
- höchstens ein Hauptknopf, Gelb nur für „deins“
- Felder als Kästen, Datum als Kapsel, Ja/Nein als Schalter
- nichts bricht mitten im Wort um, nichts überlappt, Kontrast im Dunkeln

Danach den Server beenden: `lsof -ti tcp:3001 | xargs kill`.

## 4. Absichern

- Einen E2E-Test, der das Aussehen festhält: in den passenden
  `apps/web/e2e/*-ios-stil.spec.ts` (Name aus der Zeit davor) oder in die
  Spezifikation der Seite. Werte über `getComputedStyle` prüfen, etwa
  Schrift des Titels, Rand der Karte, Höhe der Knöpfe.
- `e2e/barrierefreiheit.spec.ts` (axe, hell und dunkel) muss grün bleiben; eine
  neue Seite bekommt dort einen Aufruf `pruefe(page, "/pfad")`.
- Dann „Fertig heißt“ aus `CLAUDE.md` und `web.md`, Abschnitt 7.

## 5. Festhalten

- Ein neuer Baustein oder ein neuer Seitentyp kommt im selben PR in `web.md`.
- Eine Entscheidung von Lucas zum Design kommt mit Datum in `web.md`,
  Abschnitt 8.
- Fotos vom Schreibtisch und vom Telefon gehören in die PR-Beschreibung.
