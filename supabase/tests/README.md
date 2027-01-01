# Datenbank-Testsuite (pgTAP)

Prüft Tabellen, RLS-Policies, Grants und RPCs gegen den lokalen Supabase-Stack.

## Ausführen

```bash
pnpm db:start    # lokaler Stack (Docker)
pnpm db:reset    # Migrationen und seed.sql neu einspielen
pnpm db:test     # alle Tests, gleichzeitig auf vier Kopien der Datenbank
```

Einzeln: `pnpm db:test 26_theke` (Datei) oder `pnpm db:test test_austritt` (Funktion). Ein Teil des Namens reicht, mehrere Namen gehen auch.

`scripts/db-test.mjs` liest die laufende Datenbank nur: Es startet aus einer Online-Sicherung einen zweiten Container, lädt dort die Testfunktionen und verteilt sie auf mehrere Kopien. Der Container verschwindet mit dem Lauf. Der Stack läuft dabei ungestört weiter, und es genügt, wenn nur die Datenbank läuft.

## Aufbau & Regeln

- Die Dateien `01_…sql` bis `36_…sql` definieren ausschließlich Testfunktionen `tests.test_…` sowie Bereichs-Helfer im Schema `tests`.
- Jede Funktion wird nach ihrem Lauf zurückgerollt. Welche Kopie sie ausführt und was davor lief, ist offen; `pnpm db:test --zufall` würfelt die Reihenfolge.
- **Jeder Name nur einmal**, auch über Dateien hinweg: `create or replace` überschriebe die erste Funktion stumm. `pnpm db:test` bricht dann ab.
- Rot ist ein Lauf auch, wenn eine Funktion fehlt oder weniger Prüfungen ausgibt, als `return next` in ihr stehen (etwa weil eine Schleife leer blieb).
- `99_runtests.sql` ist nur für `supabase test db supabase/tests/*.sql` da: derselbe Umfang nacheinander, direkt in der laufenden Datenbank.
- **Neue Regel = neue Tests:** Normalfall, mindestens ein abgelehnter Fall als betroffene Rolle (`tests.act_as`), `anon`-Abweisung (`tests.act_as_anon`) und Schutz vor fremdem Zugriff (eine andere Person liest und ändert nichts).

## Stolpersteine

- **Rolle zurücksetzen:** Nach `tests.act_as*` besteht kein Zugriff mehr auf das Schema `tests`. Vor weiteren Helfer-Aufrufen immer zurückschalten:
  ```sql
  perform set_config('role', 'postgres', true);
  ```
- **Rot nach einem Monatswechsel:** Die Testdaten aus `seed.sql` gelten für den Monat, in dem sie eingespielt wurden. Danach einmal `pnpm db:reset`.
