# Umbau, Teil 19: Web, Schlusspaket (Phase 3, Paket W7)

W0 bis W6 sind nach `umbau` gemergt, `apps/web/umbau-offen.txt` ist leer. Geprüft ist bisher nur Typecheck und Lint: Kein Paket hat gebaut, einen E2E-Test ausgeführt oder eine Seite im Browser gesehen. Dieses Paket holt das nach und stellt die Prüfungen wieder auf den Stand von `main`.

Es gelten `17-web-grundlage.md`, Abschnitt 1, und `18-web-bereiche.md`. Dieses Paket ist das einzige, das gerade die lokale Datenbank benutzt: `pnpm db:reset`, `pnpm db:test` und `pnpm e2e` sind erlaubt und verlangt.

## 1. Reihenfolge

1. **Seed** (`supabase/seed.sql`, keine Migration):
   - ein minderjähriges Konto mit offenem Onboarding, vertreten von einem Elternteil (z. B. `lina@tcm.local`); in `e2e/hilfen.ts` als `NUTZER.kind_neu` o. ä. eintragen;
   - die Sperrung auf Platz 8, die mit den Testfenstern der E2E kollidiert, verlegen oder entfernen;
   - `minderjaehrige.erlaubt` sortiert ablegen (W6, Frage 3);
   - was die E2E sonst an Bestand brauchen. Erfundene Daten, Adressen auf `@tcm.local` oder `@example.com`.
   Danach `pnpm db:reset && pnpm db:types && pnpm --filter @tcm/core build:app-api`; `database.types.ts` darf sich dadurch nicht ändern.
2. **Aufräumen im Web:**
   - `scripts/web-umbau.mjs`, `scripts/web-umbau.test.mjs` und `apps/web/umbau-offen.txt` löschen, den Aufruf aus `scripts/ci-lokal.sh` nehmen;
   - `apps/web/src/lib/veranstaltungen.ts` entfernen, wenn niemand es mehr einbindet; ebenso den Alias `monatAbrechnen` (`admin/finanzen/aktionen.ts`), `alt:`/`typ:` in `BuchungsRegeln.tsx`, `finanzen/einstellungswerte.ts` zugunsten von `lib/einstellungen.ts`, soweit ohne Umbau der Seiten möglich;
   - `knoepfe-felder.css`: Selektoren mit alten Feldnamen (`wert:postcode` …) auf die neuen;
   - Testadressen `@example.org` in den E2E auf `@example.com`.
3. **`pnpm --filter @tcm/web build`** grün.
4. **Übergreifende E2E-Dateien umziehen:** `ablaeufe`, `barrierefreiheit`, `bewegung`, `darstellung`, `lesbarkeit`, `formulare-ios-stil`, `knoepfe-ios-stil`, `reste-ios-stil`, `verwaltung-ios-stil`, dazu alle übrigen, die noch alte Helfer, Konten oder Texte nutzen (`anmeldung-ios-stil`, `kein-zugang`, `kiosk-ios-stil`, `menue-schliessen`, `sicherheit`, `well-known`, `aufraeumen.ts`, `testbestand-zuruecksetzen.ts`, `onboarding-zuruecksetzen.ts`, `lokale-db.ts`). `e2e/` kommt wieder in den Typecheck.
5. **Alle E2E ausführen** (`pnpm e2e`) und rot nach grün bringen. Bei jedem roten Test zuerst klären, wer recht hat:
   - der Test ist veraltet → Test anpassen;
   - die Seite ist falsch → Seite korrigieren (jeder Bereich ist jetzt erlaubt);
   - die Datenbank oder der Kern ist falsch oder es fehlt etwas → **nicht hier beheben**, keine Migration in diesem Paket. Den Test mit `test.fixme` und einem Satz Begründung stilllegen und im PR unter „Fehlt“ nennen.
   Neue Tests, die fehlen: Thekengeräte (anlegen, stilllegen), Wiederholung des W6-Befunds (gesperrte Merkmalsart), das Stundenfeld beim Arbeitseinsatz läuft schon in `veranstaltungen.spec.ts`.
6. **Prüfungen auf Stufe 3:** `UMBAU_PHASE` in `scripts/ci-lokal.sh` auf Vorgabe 3; `pnpm verify:ci` grün. Scheitert Stufe 3 an etwas außerhalb von Web, Kern und Datenbank (iOS, Android, Golden-Abgleich der Apps), bleibt dieser Teil ausgenommen und steht im PR.
7. **`.github/workflows/ci.yml`** (für dieses Paket ausdrücklich freigegeben, sonst nichts unter `.github/`):
   - Job `e2e`: die Bedingung `github.base_ref != 'umbau'` entfernen, die Zeilen `DEV_USER_*` entfernen;
   - Jobs `android` und `ios`: **unverändert lassen**. Die Apps sind noch nicht umgestellt; die Bedingung fällt mit den App-Paketen;
   - den Kopfkommentar entsprechend berichtigen.
8. **Fotos** (Skill `webdesign`): je Bereich eine Aufnahme am Schreibtisch und am Telefon, hell, in den PR. Pflicht sind: Plan, Konto mit Umschalter (als Elternteil, einmal für sich, einmal für das Kind, mit „Du handelst für …“), Onboarding, Antrag angemeldet, Akte eines Mitglieds, Anträge, Finanzen (Forderungen, ein Einzug), Einstellungen (Thekengeräte unter „Verein“), Teilnehmerliste eines Arbeitseinsatzes mit Stundenfeld, Theke.

## 2. Was dieses Paket nicht tut

- Keine Migration, keine Änderung an `packages/core/src` außer an Beispielen oder Tests, falls ein E2E-Befund das verlangt (dann im PR nennen). Was fehlt, geht in die zweite Sammel-Migration.
- Keine neuen Funktionen, kein neues Design. Die offenen Fragen an Lucas aus W1 bis W6 (Wörter, Knöpfe) bleiben, wie sie gemergt sind.
- Kein Rebase, kein Force-Push: `origin/umbau` wird in den Branch gemergt.

## 3. PR

PR nach `umbau`, Titel „Umbau W7: Web, Schlusspaket“. Er nennt:

- je roter E2E-Datei, was die Ursache war (Test, Seite, Datenbank) und was geändert wurde;
- alle `test.fixme` mit Grund;
- „Fehlt“ für die zweite Sammel-Migration;
- die Fotos;
- ehrlich, was nicht lief. Nach drei erfolglosen Versuchen an derselben Stelle berichten statt weiter probieren.

Der Check `e2e` läuft danach in der CI für PRs nach `umbau` mit und muss in diesem PR grün sein.
