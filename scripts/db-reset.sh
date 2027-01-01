#!/usr/bin/env bash
#
# Setzt die lokale Datenbank zurück: Grundstand, alle Migrationen, seed.sql.
#
#   pnpm db:reset         # Grundstand aus der Vorlage
#   pnpm db:reset:voll    # "supabase db reset", baut auch den Grundstand neu
#
# Den Grundstand (leeres Postgres plus die Tabellen von Auth, Storage und
# Realtime) baut "supabase db reset" jedes Mal neu, obwohl er nur von der CLI
# und ihrer Konfiguration abhängt. Hier liegt er als Kopie des ganzen
# Datenverzeichnisses im Docker-Volume supabase_vorlage_<projekt>. Mit ihm
# verschwindet alles, was in der Datenbank stand, auch Rollen und Rechte aus
# den Migrationen eines anderen Branches.
#
# Migrationen und seed.sql stecken NICHT in der Vorlage, sie laufen immer
# frisch (der Seed rechnet mit dem heutigen Datum). Passt die Vorlage nicht
# mehr (siehe schluessel) oder scheitert das Zurückspielen, baut die CLI den
# Grundstand neu. "pnpm db:reset:voll" und "supabase stop --no-backup" werfen die
# Vorlage weg.
#
# Mit Schaltern (--no-seed, --version …) läuft unverändert "supabase db reset".

set -euo pipefail

WURZEL="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$WURZEL"

# Sonst schreibt die CLI nach jedem Reset einen Katalog der Datenbank für
# "supabase db diff" (45 bis 80 s). Fehlt er, baut "db diff" ihn selbst. Ein
# alter könnte von einem anderen Grundstand stammen.
export SUPABASE_EXPERIMENTAL_PGDELTA_ENABLED=false
rm -f supabase/.temp/pgdelta/catalog-local-migrations-*

PROJEKT="$(sed -n 's/^project_id = "\(.*\)"$/\1/p' supabase/config.toml)"
DB="supabase_db_$PROJEKT"
VORLAGE="supabase_vorlage_$PROJEKT"

voll() { exec pnpm exec supabase db reset "$@"; }

if [ "${1:-}" = --voll ]; then
  shift
  docker volume rm -f "$VORLAGE" >/dev/null
  voll "$@"
fi
[ "$#" = 0 ] || voll "$@"
# Buckets und Vault-Geheimnisse aus der config.toml behandelt nur die CLI
# richtig (heute gibt es keine). Und ein anderes Projekt aus der Umgebung gälte
# für die CLI, aber nicht für die Docker-Befehle hier. Im Zweifel also die CLI.
if grep -qE '^[^#]*\b(buckets|vault)\b' supabase/config.toml ||
  grep -qswE 'SUPABASE_(PROJECT_ID|WORKDIR)' <(env) .env* supabase/.env*; then voll; fi
# Ohne Container sagt die CLI, was fehlt.
BILD="$(docker inspect "$DB" --format '{{.Image}}' 2>/dev/null)" || voll

# Alles, was den Grundstand bestimmt: dieses Skript, die CLI (mit ihr das
# Grundschema und die Images), ihre Konfiguration samt Umgebung und der
# Container, in dem die Datenbank läuft.
schluessel() {
  {
    cat scripts/db-reset.sh node_modules/supabase/package.json supabase/config.toml
    cat supabase/roles.sql supabase/.temp/*-version supabase/.temp/storage-migration \
      supabase/.env* .env* 2>/dev/null || true
    env | grep '^SUPABASE_' | sort
    docker inspect "$DB" --format '{{.Image}} {{json .Config.Env}} {{json .Config.Entrypoint}} {{json .Config.Cmd}}'
  } | git hash-object --stdin
}

# Die Dienste mit eigener Verbindung zur Datenbank, je Zeile "Adresse /Name",
# nach Adresse sortiert.
dienste() {
  docker ps -a --filter "label=com.supabase.cli.project=$PROJEKT" --format '{{.Names}}' |
    grep -E '^supabase_(auth|pooler|realtime|rest|storage)_' |
    xargs docker inspect --format '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}} {{.Name}}' 2>/dev/null |
    sort -t. -k4n || true
}
VORHER="$(dienste)"
DIENSTE="$(cut -d/ -f2 <<<"$VORHER")"

# Verworfen wird ohnehin alles, also ohne Rücksicht auf offene Verbindungen.
# shellcheck disable=SC2086
anhalten() { docker kill "$@" $DIENSTE >/dev/null 2>&1 || true; }

# In der Reihenfolge ihrer alten Adressen: Docker vergibt immer die kleinste
# freie, so behält jeder Dienst seine.
# shellcheck disable=SC2086
dienste_starten() { [ -z "$DIENSTE" ] || docker start $DIENSTE >/dev/null; }

# Auch nach einem Fehler (etwa in einer Migration) soll der Stack laufen.
trap 'docker start "$DB" $DIENSTE >/dev/null 2>&1 || true' EXIT

# Kopiert in einem Wegwerf-Container: im_container <volume:ziel> <volume:ziel> <befehl>
im_container() {
  docker run --rm --network none --entrypoint sh -v "$1" -v "$2" "$BILD" -c "$3"
}

# warten <was> <befehl …>
warten() {
  local was="$1" ende=$((SECONDS + 90))
  shift
  until "$@" >/dev/null 2>&1; do
    if [ "$SECONDS" -ge "$ende" ]; then
      echo "Abbruch: $was antwortet nach 90 s nicht (docker ps -a, docker logs)." >&2
      return 1
    fi
    sleep 0.1
  done
}

db_starten() {
  docker start "$DB" >/dev/null &&
    warten "die Datenbank" docker exec "$DB" pg_isready -U postgres -h 127.0.0.1
}

vorlage_einspielen() {
  [ "$(docker volume inspect "$VORLAGE" --format '{{index .Labels "tcm.schluessel"}}' 2>/dev/null)" = "$(schluessel)" ] || {
    echo "Die Vorlage fehlt oder ist veraltet."
    return 1
  }
  anhalten "$DB"
  [ "$(docker inspect "$DB" --format '{{.State.Running}}')" = false ] &&
    im_container "$DB:/daten" "$VORLAGE:/vorlage:ro" \
      '[ -d /vorlage/daten ] && find /daten -mindepth 1 -delete && cp -a /vorlage/daten/. /daten/' &&
    db_starten
}

vorlage_anlegen() {
  # Mehr Migrationen zurück, als es gibt: Dann spielt die CLI keine ein.
  pnpm exec supabase db reset --last 100000 --no-seed
  anhalten
  docker exec "$DB" psql -U supabase_admin -h 127.0.0.1 -d postgres -qc checkpoint
  docker kill "$DB" >/dev/null
  # "daten" heißt der Ordner erst, wenn die Kopie vollständig ist. Der Schlüssel
  # gilt für den Container, den die CLI eben angelegt hat.
  if ! { docker volume rm -f "$VORLAGE" &&
    docker volume create --label "com.supabase.cli.project=$PROJEKT" --label "tcm.schluessel=$(schluessel)" "$VORLAGE" &&
    im_container "$DB:/daten:ro" "$VORLAGE:/vorlage" 'cp -a /daten /vorlage/neu && mv /vorlage/neu /vorlage/daten'; } >/dev/null; then
    echo "Die Vorlage ließ sich nicht sichern, der nächste Reset baut sie neu." >&2
    docker volume rm -f "$VORLAGE" >/dev/null || true
  fi
  db_starten
}

if ! vorlage_einspielen; then
  echo "Der Grundstand wird neu gebaut (rund 40 s, danach liegt er bereit) …"
  vorlage_anlegen
fi

# "supabase db reset" spielt Migrationen und Seed mit dem Go-Teil der CLI ein.
# "db push --local" tut dasselbe, aber nur dort so schnell: Die TypeScript-
# Fassung, die "pnpm exec supabase" startet, braucht viermal so lange.
CLI=(pnpm exec supabase)
for GO in "$(cd node_modules/supabase && pwd -P)"/../@supabase/cli-*/bin/supabase-go; do
  if [ -x "$GO" ]; then
    CLI=("$GO")
    break
  fi
done
"${CLI[@]}" db push --local --include-seed --yes

dienste_starten

# Kong merkt sich die Adressen und antwortet mit 502, wenn ein Dienst doch eine
# andere bekam. Neu starten, nicht "kong reload": Danach fehlten die
# Mail-Vorlagen.
KONG="supabase_kong_$PROJEKT"
if [ "$VORHER" != "$(dienste)" ]; then
  docker restart -t 1 "$KONG" >/dev/null 2>&1 || true
fi

# Fertig ist der Stack erst, wenn alle antworten. Dass Docker die Datenbank als
# "healthy" führt, verlangen "supabase status" und damit "pnpm verify:ci".
gesund() { [ "$(docker inspect "$DB" --format '{{.State.Health.Status}}')" = healthy ]; }
warten "die Datenbank" gesund
# Realtime antwortet kurz auch, während die Bash mit run.sh noch Tabellen
# füllt, und ist danach noch einmal für Sekunden weg.
antwortet() { [[ "$(docker top "$1")" != *"bash "*"/run.sh"* ]] && docker exec "$1" sh -c "$2"; }
for DIENST in $DIENSTE; do
  PRUEFUNG="$(docker inspect "$DIENST" --format '{{with .Config.Healthcheck}}{{index .Test 1}}{{end}}')"
  [ -z "$PRUEFUNG" ] || warten "$DIENST" antwortet "$DIENST" "$PRUEFUNG"
done
# PostgREST hat keine eigene Prüfung, es antwortet nur über Kong.
PORT="$(docker port "$KONG" 8000/tcp 2>/dev/null | sed -n '1s/.*://p')" || true
if [ -n "$PORT" ] && grep -q _rest_ <<<"$DIENSTE"; then
  warten "PostgREST" curl -sf "http://127.0.0.1:$PORT/rest-admin/v1/ready"
fi

echo "Datenbank zurückgesetzt nach $SECONDS s."
