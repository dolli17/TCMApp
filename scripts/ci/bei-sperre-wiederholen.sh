#!/usr/bin/env bash
#
# Wiederholt einen Befehl, wenn er an der Sperre eines fremden Dienstes
# scheitert (HTTP 429, "Rate exceeded", Zeitüberschreitung), und wartet
# zwischen den Versuchen immer länger. Ein Fehler im Code bleibt ein Fehler:
# Wiederholt wird nur, wenn die Ausgabe eine der Meldungen unten zeigt.
#
#   bash scripts/ci/bei-sperre-wiederholen.sh <art> [--aufraeumen "<befehl>"] -- <befehl …>
#
#   art  maven   Gradle gegen Maven Central und Google Maven
#        docker  Images aus einer Registry (public.ecr.aws, ghcr.io, Docker Hub)
#
#   --aufraeumen  läuft vor jeder Wiederholung, z. B. "supabase stop --no-backup"
#
# Umgebung: VERSUCHE (Vorgabe 4), WARTEN (erste Wartezeit in s, Vorgabe 30;
# sie verdoppelt sich je Versuch: 30, 60, 120 s).
#
# Exit-Code: 0 bei Erfolg, 75 wenn auch der letzte Versuch an einer Sperre
# scheiterte, sonst 1 (der Befehl selbst ist rot, etwa ein Test).
# cache-waermen.yml unterscheidet damit "Tests rot, Cache trotzdem vollständig"
# von "Abhängigkeiten fehlen, Cache nicht speichern".
#
# Gebraucht von .github/workflows/ci.yml und cache-waermen.yml (über
# .github/actions/supabase-start). Für Cloud-Sitzungen gibt es dasselbe für
# Gradle in scripts/claude/android-cloud.sh.

set -euo pipefail

fehler() { echo "::error::$*" >&2; exit 2; }

[ $# -ge 3 ] || fehler "Aufruf: bei-sperre-wiederholen.sh <maven|docker> [--aufraeumen \"<befehl>\"] -- <befehl …>"

art="$1"
shift
case "$art" in
  # Wie netzfehler() in scripts/claude/android-cloud.sh, dazu die Meldung von
  # Robolectric. "Could not resolve" allein passt auch auf eine falsche Version.
  # Bei Plugins verschweigt Gradle den HTTP-Status und meldet nur "was not found
  # in any of the following sources" (Lauf 49133861446, kalter Cache, Plugin
  # vorhanden). Ein Tippfehler im Plugin kostet damit drei Wartezeiten.
  # Lädt der Wrapper Gradle selbst, heißt es "HTTP response code: 503".
  maven) muster='(status|response) code:? (429|5[0-9][0-9])|Too Many Requests|Connection (reset|refused|timed out)|Read timed out|SocketTimeoutException|UnknownHostException|Remote host terminated|Failed to fetch maven artifact|was not found in any of the following sources' ;;
  docker) muster='Rate exceeded|toomanyrequests|TOOMANYREQUESTS|Too Many Requests|status(: | code )429|i/o timeout|TLS handshake timeout|connection reset by peer|unexpected EOF|net/http: request canceled' ;;
  *) fehler "Unbekannte Art '$art'. Erlaubt: maven, docker" ;;
esac

aufraeumen=""
if [ "${1:-}" = "--aufraeumen" ]; then
  aufraeumen="$2"
  shift 2
fi
[ "${1:-}" = "--" ] || fehler "Vor dem Befehl fehlt '--'."
shift

versuche="${VERSUCHE:-4}"
warten="${WARTEN:-30}"
log="$(mktemp)"
trap 'rm -f "$log"' EXIT

for ((versuch = 1; versuch <= versuche; versuch++)); do
  echo "==> $* (Versuch $versuch von $versuche)"
  if "$@" 2>&1 | tee "$log"; then
    exit 0
  fi
  if grep -qE "$muster" "$log"; then
    if [ "$versuch" -eq "$versuche" ]; then
      echo "::error::Auch nach $versuche Versuchen gesperrt ($(grep -oE "$muster" "$log" | head -1))."
      exit 75
    fi
    echo "::warning::Sperre oder Netzfehler eines fremden Dienstes ($(grep -oE "$muster" "$log" | head -1)). Neuer Versuch in $warten s."
    if [ -n "$aufraeumen" ]; then
      bash -c "$aufraeumen" || true
    fi
    sleep "$warten"
    warten=$((warten * 2))
    continue
  fi
  exit 1
done
