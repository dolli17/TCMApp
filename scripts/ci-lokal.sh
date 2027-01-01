#!/usr/bin/env bash
#
# Alle Prüfungen des CI-Jobs "verify", lokal wie in der CI:
#
#   pnpm verify:ci
#
# .github/workflows/ci.yml ruft genau dieses Skript auf. Die beiden Listen unten
# sind also alles, was vor dem Merge grün sein muss - eine neue Prüfung gehört
# dorthin, nicht in die Workflow-Datei. Die Tests zu scripts/ laufen von selbst
# mit, wenn sie auf .test.mjs enden.
#
# Alle Prüfungen laufen gleichzeitig (scripts/straenge.mjs), am Ende stehen alle
# roten. Die CI ruft die Listen einzeln auf: Was keine Datenbank braucht, läuft
# dort schon, während der Stack noch startet. Einzeln geht auch lokal, etwa
# "bash scripts/ci-lokal.sh typen". Die Teile: ohne-datenbank, datenbank,
# zeitstempel, typen, web-bauen, skript-tests.
#
# Braucht die lokale Datenbank (pnpm db:start). Ihr Stand muss zu den
# Migrationen passen, sonst schlägt die Typen-Prüfung fehl: vorher
# "pnpm db:reset".
#
# Achtung: Eine der Prüfungen baut das Web (next build) und überschreibt
# apps/web/.next. Ein "pnpm dev" im selben Worktree vorher beenden.
#
# Umgebung (setzt die CI, lokal reichen die Vorgaben):
#   ZIEL    Branch, gegen den der PR geht      (Vorgabe: origin/main)
#   QUELLE  Name des eigenen Branches          (Vorgabe: der ausgecheckte)

set -euo pipefail

WURZEL="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$WURZEL"

# Die Buchungsregeln rechnen in Vereinszeit; in UTC scheitern sonst die Tests
# zu Öffnungszeiten.
export TZ="${TZ:-Europe/Berlin}"

# Eine Prüfung darf keine Datei schreiben, die eine andere liest.
OHNE_DATENBANK=(
  "bash scripts/ci-lokal.sh zeitstempel"
  "bash scripts/ci-lokal.sh web-bauen"
  "pnpm typecheck"
  "pnpm lint"
  "pnpm test"
  "pnpm test:functions" # Edge Functions unter Deno, Deno.serve und fetch sind abgefangen
  "bash scripts/ci-lokal.sh skript-tests"
)
DATENBANK=(
  "bash scripts/ci-lokal.sh typen"
  "pnpm db:test"
)

# --- Zeitstempel neuer Migrationen -------------------------------------------
# Neue Migrationen müssen jünger sein als alles, was im Ziel-Branch schon
# liegt - sonst lehnt "supabase db push" sie in Dev/Prod ab, weil sie vor
# einer bereits eingespielten Migration einsortiert würden. Passiert, wenn
# zwei Branches parallel Migrationen anlegen.
# Ausnahme: die Hotfix-Rückführung production -> main. Deren Migrationen
# laufen schon in Prod und lassen sich nicht mehr umbenennen.
zeitstempel() {
  ZIEL="${ZIEL:-origin/main}"
  QUELLE="${QUELLE:-$(git branch --show-current)}"
  if [ "$QUELLE" = production ]; then
    echo "Rückführung von production - übersprungen."
    return
  fi
  if ! git rev-parse --verify --quiet "$ZIEL" >/dev/null; then
    echo "Abbruch: $ZIEL gibt es hier nicht (git fetch origin)." >&2
    exit 1
  fi
  LETZTE="$(git ls-tree --name-only "$ZIEL" supabase/migrations/ | sed 's#.*/##' | cut -d_ -f1 | sort | tail -1)"
  NEUE="$(git diff --name-only --diff-filter=A "$ZIEL"...HEAD -- supabase/migrations/)" # eigene Zeile: scheitert git, bricht das Skript ab
  FEHLER=0
  for f in $NEUE; do
    V="$(basename "$f" | cut -d_ -f1)"
    if [[ ! "$V" > "$LETZTE" ]]; then
      echo "::error file=$f::$V ist nicht jünger als die neueste Migration in $ZIEL ($LETZTE). Datei mit aktuellem Zeitstempel umbenennen."
      FEHLER=1
    fi
  done
  [ "$FEHLER" = 0 ] || exit 1
  echo "ok (gegen $ZIEL)"
}

# --- database.types.ts passt zu den Migrationen ------------------------------
# Wer eine Migration anlegt und "pnpm db:types" vergisst, bekäme sonst einen
# grünen Typecheck gegen veraltete Typen. Die CLI kommt aus dem Lockfile,
# lokal und in der CI erzeugt also dieselbe Version die Datei.
typen() {
  TYPEN="$(mktemp)"
  trap 'rm -f "$TYPEN"' EXIT
  # Fehlt der CLI hier ihr Image (kalter Cache in der CI), versucht sie es anders
  # als bei "supabase start" nur einmal und nur bei einer Registry. Sperrt die,
  # hilft die zweite.
  ERZEUGEN=(pnpm exec supabase gen types typescript --local)
  "${ERZEUGEN[@]}" > "$TYPEN" || SUPABASE_INTERNAL_IMAGE_REGISTRY=ghcr.io "${ERZEUGEN[@]}" > "$TYPEN"
  if ! diff -u packages/core/src/database.types.ts "$TYPEN"; then
    echo "::error file=packages/core/src/database.types.ts::Die Typen passen nicht zu den Migrationen. Lokal 'pnpm db:reset && pnpm db:types' ausführen und die Datei einchecken (danach 'pnpm --filter @tcm/core build:app-api')."
    exit 1
  fi
  echo "ok"
}

# --- Tests zu scripts/ --------------------------------------------------------
skript-tests() {
  [ -n "$(find scripts -name '*.test.mjs')" ] || { echo "Abbruch: keine Tests unter scripts/ gefunden." >&2; exit 1; }
  # Nach einem roten laufen die übrigen weiter, am Ende ist der Exit-Code trotzdem rot.
  find scripts -name '*.test.mjs' -print0 |
    xargs -0 -n 1 sh -c 'echo "-- $1"; node "$1" || { echo "ROT: $1"; exit 1; }' sh
}

# --- Web bauen ----------------------------------------------------------------
# Der volle Build: Nur er prüft die Typen der Seiten und Routen gegen Next.
# Adresse und Schlüssel baut er bloß ein, er fragt die API nichts. In der CI
# läuft keine, dort genügen Platzhalter.
web-bauen() {
  NEXT_PUBLIC_SUPABASE_URL="${API_URL:-http://127.0.0.1:54321}" \
  NEXT_PUBLIC_SUPABASE_ANON_KEY="${ANON_KEY:-platzhalter}" \
    pnpm --filter @tcm/web build
}

# --- Alles auf einmal ----------------------------------------------------------
alles() {
  # Der Exit-Code von "supabase status" taugt nicht als Signal: sind Dienste
  # bewusst aus, meldet die CLI das je nach Version als Fehler. Entscheidend
  # ist, ob sie die Adresse der Datenbank nennt.
  DB_URL="" API_URL="" ANON_KEY=""
  eval "$(pnpm exec supabase status -o env 2>/dev/null | grep -E '^(DB_URL|API_URL|ANON_KEY)=' || true)"
  if [ -z "$DB_URL" ]; then
    if [ "${CLAUDE_CODE_REMOTE:-}" = "true" ]; then
      echo "Abbruch: der lokale Stack läuft nicht (bash scripts/claude/stack-cloud.sh)." >&2
    else
      echo "Abbruch: der lokale Stack läuft nicht (pnpm db:start)." >&2
    fi
    exit 1
  fi
  export API_URL ANON_KEY
  node scripts/straenge.mjs "${OHNE_DATENBANK[@]}" "${DATENBANK[@]}"
}

case "${1:-alles}" in
  ohne-datenbank) node scripts/straenge.mjs "${OHNE_DATENBANK[@]}" ;;
  datenbank) node scripts/straenge.mjs "${DATENBANK[@]}" ;;
  alles | zeitstempel | typen | web-bauen | skript-tests) "${1:-alles}" ;;
  *) echo "Unbekannter Teil: $1 (siehe Kopf von scripts/ci-lokal.sh)" >&2; exit 2 ;;
esac
