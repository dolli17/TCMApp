#!/usr/bin/env bash
#
# Alle Prüfungen des CI-Jobs "verify", lokal wie in der CI:
#
#   pnpm verify:ci
#
# .github/workflows/ci.yml ruft genau dieses Skript auf. Was hier steht, ist
# also die eine Liste dessen, was vor dem Merge grün sein muss - eine neue
# Prüfung gehört hierher, nicht in die Workflow-Datei.
#
# Braucht den lokalen Supabase-Stack (pnpm db:start). Der Stand der lokalen
# Datenbank muss zu den Migrationen passen, sonst schlägt die Typen-Prüfung
# fehl: vorher "pnpm db:reset".
#
# Achtung: Der letzte Schritt baut das Web (next build) und überschreibt
# apps/web/.next. Ein "pnpm dev" im selben Worktree vorher beenden.
#
# Umgebung (setzt die CI, lokal reichen die Vorgaben):
#   ZIEL    Branch, gegen den der PR geht      (Vorgabe: origin/main)
#   QUELLE  Name des eigenen Branches          (Vorgabe: der ausgecheckte)
#   UMBAU_PHASE  Phase des Datenmodell-Umbaus  (Vorgabe: 2)
#
# Umbau des Datenmodells (docs/datenmodell-zielbild.md, "Umsetzung"): Auf dem
# Branch umbau wächst die Prüfung in drei Stufen mit den Phasen. Die CI setzt
# den Schalter nicht, es gilt die Vorgabe hier.
#
#   Stufe 1 (UMBAU_PHASE=1)  nur die Datenbank: Namen der Migrationen,
#                            db:reset, pgTAP.
#   Stufe 2 (UMBAU_PHASE=2)  dazu der Kern ohne die Clients: nach db:reset die
#                            Prüfung der database.types.ts, Typecheck und
#                            Vitest von @tcm/core, Typecheck von @tcm/ui,
#                            Typecheck und Vitest von @tcm/import, ESLint über
#                            packages, supabase/functions, tools und scripts,
#                            Deno (docs/umbau/09-kern-grundlage.md, Abschnitt 5).
#                            Seit Phase 3 (W0) dazu der Fortschritt des Webs:
#                            scripts/web-umbau.mjs prüft den Typecheck von
#                            apps/web gegen die Liste apps/web/umbau-offen.txt
#                            (Dateien, die noch Fehler haben dürfen) und ESLint
#                            über alle übrigen Dateien des Webs
#                            (docs/umbau/17-web-grundlage.md, Abschnitt 6).
#                            next build und die Apps ruhen.
#   Stufe 3 (UMBAU_PHASE=3)  alles wie auf main: pnpm verify (Typecheck, Lint
#                            über alles, Vitest, pgTAP), Deno, next build.
#
# Nach dem Merge von umbau nach main entfällt die Unterscheidung wieder.

set -euo pipefail

WURZEL="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$WURZEL"

# Die Buchungsregeln rechnen in Vereinszeit; in UTC scheitern sonst die Tests
# zu Öffnungszeiten.
export TZ="${TZ:-Europe/Berlin}"

ZIEL="${ZIEL:-origin/main}"
UMBAU_PHASE="${UMBAU_PHASE:-2}"
QUELLE="${QUELLE:-$(git branch --show-current)}"

# In GitHub Actions je Abschnitt eine einklappbare Gruppe, lokal eine Überschrift.
OFFEN=0
abschnitt() {
  if [ -n "${GITHUB_ACTIONS:-}" ]; then
    [ "$OFFEN" = 1 ] && echo "::endgroup::"
    echo "::group::$1"
    OFFEN=1
  else
    printf '\n== %s ==\n' "$1"
  fi
}

# --- 1. Zeitstempel neuer Migrationen ---------------------------------------
# Neue Migrationen müssen jünger sein als alles, was im Ziel-Branch schon
# liegt - sonst lehnt "supabase db push" sie in Dev/Prod ab, weil sie vor
# einer bereits eingespielten Migration einsortiert würden. Passiert, wenn
# zwei Branches parallel Migrationen anlegen.
# Ausnahme: die Hotfix-Rückführung production -> main. Deren Migrationen
# laufen schon in Prod und lassen sich nicht mehr umbenennen.
abschnitt "Zeitstempel neuer Migrationen (gegen $ZIEL)"
if [ "$QUELLE" = production ]; then
  echo "Rückführung von production - übersprungen."
elif ! git rev-parse --verify --quiet "$ZIEL" >/dev/null; then
  echo "Abbruch: $ZIEL gibt es hier nicht (git fetch origin)." >&2
  exit 1
else
  LETZTE="$(git ls-tree --name-only "$ZIEL" supabase/migrations/ | sed 's#.*/##' | cut -d_ -f1 | sort | tail -1)"
  FEHLER=0
  for f in $(git diff --name-only --diff-filter=A "$ZIEL"...HEAD -- supabase/migrations/); do
    V="$(basename "$f" | cut -d_ -f1)"
    if [[ ! "$V" > "$LETZTE" ]]; then
      echo "::error file=$f::$V ist nicht jünger als die neueste Migration in $ZIEL ($LETZTE). Datei mit aktuellem Zeitstempel umbenennen."
      FEHLER=1
    fi
  done
  [ "$FEHLER" = 0 ] || exit 1
  echo "ok"
fi

# --- 2. Lokaler Stack --------------------------------------------------------
abschnitt "Lokaler Supabase-Stack"
# Der Exit-Code von "supabase status" taugt nicht als Signal: sind Dienste
# bewusst aus (in der CI z. B. Studio), meldet die CLI das je nach Version als
# Fehler. Entscheidend ist, ob sie Adresse und Schlüssel der API nennt.
API_URL=""
ANON_KEY=""
eval "$(pnpm exec supabase status -o env 2>/dev/null | grep -E '^(API_URL|ANON_KEY)=' || true)"
if [ -z "$API_URL" ] || [ -z "$ANON_KEY" ]; then
  if [ "${CLAUDE_CODE_REMOTE:-}" = "true" ]; then
    echo "Abbruch: der lokale Stack läuft nicht (bash scripts/claude/stack-cloud.sh)." >&2
  else
    echo "Abbruch: der lokale Stack läuft nicht (pnpm db:start)." >&2
  fi
  exit 1
fi
echo "ok ($API_URL)"

# --- 3. database.types.ts passt zu den Migrationen ---------------------------
# Wer eine Migration anlegt und "pnpm db:types" vergisst, bekäme sonst einen
# grünen Typecheck gegen veraltete Typen. Die CLI kommt aus dem Lockfile,
# lokal und in der CI erzeugt also dieselbe Version die Datei.
# Stufe 3 prüft hier gegen den Stand des Stacks (wie auf main), Stufe 2 nach
# ihrem db:reset (unten), Stufe 1 gar nicht.
typen_pruefen() {
  abschnitt "database.types.ts passt zu den Migrationen"
  TYPEN="$(mktemp)"
  trap 'rm -f "$TYPEN"' EXIT
  pnpm exec supabase gen types typescript --local > "$TYPEN"
  if ! diff -u packages/core/src/database.types.ts "$TYPEN"; then
    echo "::error file=packages/core/src/database.types.ts::Die Typen passen nicht zu den Migrationen. Lokal 'pnpm db:reset && pnpm db:types' ausführen und die Datei einchecken (danach 'pnpm --filter @tcm/core build:app-api')."
    exit 1
  fi
  echo "ok"
}

if [ "$UMBAU_PHASE" -ge 3 ]; then
  typen_pruefen
fi

# --- Bash-Wächter der Agenten ------------------------------------------------
# scripts/claude/bash-waechter.mjs hält Agenten von Befehlen gegen Dev und
# Prod ab. Seine Fälle laufen hier mit, damit er nicht unbemerkt kaputtgeht.
abschnitt "Bash-Wächter (scripts/claude)"
node scripts/claude/bash-waechter.test.mjs

# --- Prüfschicht --------------------------------------------------------------
# Risikoklassen und Ablauf der Prüfung (scripts/pruefung, docs/pruefung.md).
abschnitt "Prüfschicht (scripts/pruefung)"
node scripts/pruefung/risiko.test.mjs
node scripts/pruefung/ablauf.test.mjs

# --- Meldung wackelnder E2E-Tests --------------------------------------------
abschnitt "Wackelnde E2E-Tests (scripts/e2e-flaky.mjs)"
node scripts/e2e-flaky.test.mjs

# --- 4. Typecheck, Lint, Vitest, pgTAP ---------------------------------------
if [ "$UMBAU_PHASE" -lt 3 ]; then
  # Stufen 1 und 2: Web und Apps bauen gegen das neue Schema noch nicht.
  # Geprüft wird die Datenbank aus dem Stand der Migrationen und des Seeds,
  # in Stufe 2 dazu der Kern.
  abschnitt "Datenbank neu aufsetzen (db:reset, Umbau Phase $UMBAU_PHASE)"
  pnpm db:reset
  if [ "$UMBAU_PHASE" -ge 2 ]; then
    typen_pruefen
  fi
  abschnitt "pgTAP (db:test)"
  pnpm db:test

  if [ "$UMBAU_PHASE" -lt 2 ]; then
    [ "$OFFEN" = 1 ] && echo "::endgroup::"
    printf '\nAlles grün (Umbau Stufe 1: Typecheck, Lint, Vitest, Deno und next build ruhen).\n'
    exit 0
  fi

  abschnitt "Kern: Typecheck und Vitest (@tcm/core)"
  pnpm --filter @tcm/core typecheck
  pnpm --filter @tcm/core test

  # Phase 3: Das Web wird Paket für Paket grün. Neue Typfehler außerhalb der
  # Liste, verschwundene Einträge und ESLint-Fehler lassen die Stufe scheitern.
  abschnitt "Web im Umbau (scripts/web-umbau.mjs)"
  node --test scripts/web-umbau.test.mjs
  node scripts/web-umbau.mjs

  abschnitt "Design-Tokens: Typecheck (@tcm/ui)"
  pnpm --filter @tcm/ui typecheck

  abschnitt "Import: Typecheck und Vitest (@tcm/import)"
  pnpm --filter @tcm/import typecheck
  pnpm --filter @tcm/import test

  abschnitt "ESLint (packages, supabase/functions, tools, scripts)"
  pnpm exec eslint packages supabase/functions tools scripts

  abschnitt "Edge Functions (Deno)"
  pnpm test:functions

  [ "$OFFEN" = 1 ] && echo "::endgroup::"
  printf '\nAlles grün (Umbau Stufe 2: die Dateien in apps/web/umbau-offen.txt, die Tests von @tcm/ui und apps/web, next build, iOS und Android ruhen).\n'
  exit 0
fi

abschnitt "pnpm verify (Typecheck, Lint, Vitest, pgTAP)"
pnpm verify

# --- 5. Edge Functions --------------------------------------------------------
# Unter Deno, ohne Stack: Deno.serve und fetch sind abgefangen
# (supabase/functions/_tests/attrappe.ts).
abschnitt "Edge Functions (Deno)"
pnpm test:functions

# --- 6. Web bauen -------------------------------------------------------------
abschnitt "Web bauen"
NEXT_PUBLIC_SUPABASE_URL="$API_URL" \
NEXT_PUBLIC_SUPABASE_ANON_KEY="$ANON_KEY" \
  pnpm --filter @tcm/web build

[ "$OFFEN" = 1 ] && echo "::endgroup::"
printf '\nAlles grün.\n'
