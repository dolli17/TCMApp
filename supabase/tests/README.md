# Datenbank-Testsuite (pgTAP)

Prüft Tabellen, RLS-Policies, Grants und RPCs gegen den lokalen Supabase-Stack.

## Ausführen

```bash
pnpm db:start    # lokaler Stack (Docker)
pnpm db:reset    # Migrationen und seed.sql neu einspielen
pnpm db:test     # supabase test db supabase/tests/*.sql
```

## Aufbau & Regeln

- Die Dateien `01_…sql` bis `36_…sql` definieren ausschließlich Testfunktionen `tests.test_…` sowie Bereichs-Helfer im Schema `tests`.
- `99_runtests.sql` führt alle `tests.test_…` aus – jede Funktion läuft in einer eigenen Transaktion und wird danach zurückgerollt.
- **Neue Regel = neue Tests:** Normalfall, mindestens ein abgelehnter Fall als betroffene Rolle (`tests.act_as`), `anon`-Abweisung (`tests.act_as_anon`) und Schutz vor fremdem Zugriff (eine andere Person liest und ändert nichts).

## Stolpersteine

- **Rolle zurücksetzen:** Nach `tests.act_as*` besteht kein Zugriff mehr auf das Schema `tests`. Vor weiteren Helfer-Aufrufen immer zurückschalten:
  ```sql
  perform set_config('role', 'postgres', true);
  ```
- **Umbenannte oder gelöschte Testfunktionen:** `create or replace` entfernt alte Funktionen nicht aus der laufenden DB – danach einmal `pnpm db:reset` ausführen.
