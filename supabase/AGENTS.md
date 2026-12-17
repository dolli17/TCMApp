# Supabase – Hinweise für Agents

Hier liegen alle Geschäftsregeln: Tabellen mit RLS, RPCs, Edge Functions und pgTAP-Tests.

## Befehle

```bash
pnpm db:start          # lokaler Stack (Docker)
pnpm db:reset          # Migrationen + seed.sql neu einspielen
pnpm db:test           # pgTAP
pnpm db:types          # packages/core/src/database.types.ts erzeugen
pnpm test:functions    # Edge Functions unter Deno (ohne Stack)
```

Nach jeder Migration: `pnpm db:reset && pnpm db:types && pnpm --filter @tcm/core build:app-api` und geänderte Dateien einchecken.

## Migrationen

- **Neue Datei, nie eine gemergte ändern.** Format `<Zeitstempel>_<thema>.sql`, Zeitstempel jünger als die neueste Migration auf `main`.
- **Abwärtskompatibel:** Erst erweitern, später aufräumen (alte Apps und altes Web laufen kurz weiter).
- **Kopfkommentar:** Was, warum, weshalb abwärtskompatibel.
- **Tabellen:** RLS einschalten, Policies anlegen, Rechte einzeln vergeben (kein automatischer Zugriff für `anon`/`authenticated`).
- **Funktionen:** `set search_path = ''`, Namen voll qualifizieren, `execute` gezielt vergeben; `security definer` nur mit eigener Rechteprüfung vor dem ersten Schreibzugriff; `raise exception`-Texte enden auf `.`, `!` oder `?` (damit `translateDbError` sie durchreicht).

## Tests & Sonstiges

- **pgTAP (`supabase/tests/`):** Dateien definieren nur `tests.test_…`-Funktionen; `99_runtests.sql` führt jede in eigener Transaktion aus. Jede neue Regel braucht Normalfall + abgelehnten Fall als betroffene Rolle.
- **Edge Functions (`functions/_tests/`):** Laufen ohne Stack über `attrappe.ts`. Secrets gehören nie ins Repo oder in `config.toml`.
- **`seed.sql`** enthält nur lokale Testdaten; **`snippets/`** sind manuelle Cloud-Skripte (nicht ausführen); **`config.toml`** gilt nur lokal (gelockerte E2E-Rate-Limits).
