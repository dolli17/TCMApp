# Supabase – Hinweise für Agents

Hier liegen alle Geschäftsregeln: Tabellen mit RLS, RPCs, Edge Functions und pgTAP-Tests.

## Befehle

```bash
pnpm db:start          # lokaler Stack (Docker)
pnpm db:reset          # Migrationen + seed.sql neu einspielen, Grundstand aus der Vorlage
pnpm db:reset:voll     # dasselbe ohne Vorlage (im Zweifel)
pnpm db:test           # pgTAP
pnpm db:types          # packages/core/src/database.types.ts erzeugen
pnpm test:functions    # Edge Functions unter Deno (ohne Stack)
```

`db:reset` behält nichts aus der Datenbank, auch keine Rollen oder Tabellen eines anderen Branches. Der leere Grundstand (Postgres, Auth, Storage, Realtime) liegt als Docker-Volume `supabase_vorlage_<projekt>` bereit und wird bei neuer CLI oder geänderter `config.toml` von selbst neu gebaut (`scripts/db-reset.sh`).

Nach jeder Migration: `pnpm db:reset && pnpm db:types && pnpm --filter @tcm/core build:app-api` und geänderte Dateien einchecken.

## Migrationen

- **Neue Datei, nie eine gemergte ändern.** Format `<Zeitstempel>_<thema>.sql`, Zeitstempel jünger als die neueste Migration auf `main`.
- **Abwärtskompatibel:** Erst erweitern, später aufräumen; keine Spalten/Parameter/Rückgaben entfernen, die Web oder Apps (`docs/native/app-api.json`) noch nutzen; neue Pflichtspalten mit Default oder Backfill.
- **Kopfkommentar:** Was, warum, weshalb abwärtskompatibel.
- **Tabellen & RLS:** RLS einschalten, Policies nur für benötigte Rollen (kein `using (true)` für `authenticated` auf Daten anderer Personen), Rechte einzeln vergeben. Policies nutzen die `private`-Helfer (`private.ist_mitglied`, `private.hat_volle_rechte`, `private.hat_rolle`, `private.handelnde_person`, `private.ist_theke`) statt eigener Vergleiche.
- **Funktionen:** `set search_path = ''`, Namen voll qualifizieren (`public.personen`, `extensions.crypt`), `execute` gezielt vergeben; `security definer` nur mit eigener Rechteprüfung vor dem ersten Schreibzugriff. Identität/Rechte nie blind aus Parametern übernehmen (sondern `private.handelnde_person()`). `raise exception`-Texte enden auf `.`, `!` oder `?` (für `translateDbError`). Zeitpunkte als `timestamptz`, Fristen/Öffnungszeiten in `Europe/Berlin`.

## Tests & Sonstiges

- **pgTAP (`supabase/tests/`):** Dateien definieren nur `tests.test_…`-Funktionen; `scripts/db-test.mjs` führt sie gleichzeitig auf Kopien der Datenbank aus und rollt jede zurück. Einzeln: `pnpm db:test 26_theke` (Datei) oder `pnpm db:test test_austritt` (Funktion). Jeder Name nur einmal, auch über Dateien hinweg. Jede neue Regel braucht Normalfall + abgelehnten Fall als betroffene Rolle.
- **Edge Functions (`functions/_tests/`):** Laufen ohne Stack über `attrappe.ts`. Secrets gehören nie ins Repo oder in `config.toml`.
- **`seed.sql`** enthält nur lokale Testdaten; manuelle Cloud-Skripte gehören nach **`snippets/`** (derzeit keine; nicht ausführen); **`config.toml`** gilt nur lokal (gelockerte E2E-Rate-Limits).
