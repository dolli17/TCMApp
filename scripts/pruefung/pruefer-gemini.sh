#!/usr/bin/env bash
# Startet den Prüfer Gemini mit der Antigravity-CLI (agy) unter dem Abo von
# Lucas (docs/pruefung.md, „Gemini auf dem Entwicklungsserver“).
#
# Installiert als /usr/local/bin/pruefer-gemini (root:root, 0755). Der Runner
# (Nutzer tcm-runner) ruft es über sudo als Nutzer tcm-gemini auf, der die
# Anmeldung von agy hält:
#   sudo -n -u tcm-gemini /usr/local/bin/pruefer-gemini <verzeichnis> <modell> < auftrag
#
# Die Einschränkungen stehen hier und nicht im Aufrufer: Auf dem Runner kann
# jeder Workflow aus einem Branch des Repos laufen (ci.yml bei pull_request),
# nicht nur die Prüfung aus main. Auch der bekommt agy nur so.
# - Arbeitsverzeichnis nur unter /tmp/pruefung-gemini-*. Enthält es irgendwo
#   Agenten-Konfiguration oder Symlinks, läuft agy nicht: agy lädt etwa
#   .agents/mcp_config.json und startet den Befehl darin sofort.
# - Keine Shell, kein Schreiben, kein MCP, kein Netz über Werkzeuge.
# - Ausgabe als JSON nach urteil.schema.json im Arbeitsverzeichnis.
set -euo pipefail

AGY=/home/tcm-gemini/.local/bin/agy
# Das Verzeichnis des Aufrufers (etwa das Home des Runners) ist für
# tcm-gemini nicht lesbar; find und cp scheitern sonst daran.
cd /

ort=${1:-}
modell=${2:-}
[[ $ort =~ ^/tmp/pruefung-gemini-[A-Za-z0-9]+$ && -d $ort && ! -L $ort ]] || { echo "Ungültiges Verzeichnis: $ort" >&2; exit 64; }
[[ $modell =~ ^[a-z0-9][a-z0-9.-]{0,63}$ ]] || { echo "Ungültiges Modell: $modell" >&2; exit 64; }
[[ -f $ort/urteil.schema.json && ! -L $ort/urteil.schema.json ]] || { echo "Schema fehlt" >&2; exit 64; }

# Eine eigene Kopie, die nur tcm-gemini gehört: Der Aufrufer könnte sonst
# nach der Prüfung unten noch Dateien in sein Verzeichnis legen. Symlinks
# bleiben Symlinks (-P) und fallen dann bei der Prüfung auf.
kopie=$(mktemp -d /tmp/pruefer-gemini-kopie.XXXXXXXX)
trap 'chmod -R u+w "$kopie" 2>/dev/null; rm -rf "$kopie"' EXIT
cp -RP "$ort/." "$kopie/"

# Dieselbe Liste wie AGY_KONFIGURATION in ablauf.mjs.
verboten=$(find "$kopie" \( -type l -o -iname .agents -o -iname .agent -o -iname .gemini -o -iname .antigravity \
  -o -iname AGENTS.md -o -iname GEMINI.md -o -iname mcp_config.json -o -iname hooks.json \
  -o -iname plugin.json -o -iname plugins.json -o -iname skills.json \) -print -quit)
[[ -z $verboten ]] || { echo "Nicht erlaubt im Arbeitsverzeichnis: ${verboten#"$kopie"/}" >&2; exit 65; }
chmod -R a-w "$kopie"

auftrag=$(cat)
[[ -n $auftrag ]] || { echo "Leerer Auftrag" >&2; exit 64; }

einstellungen='{"permissions":{"deny":["write_file(*)","command(*)","mcp(*)","read_url(*)","browser(*)"]},"enableTerminalSandbox":true,"allowNonWorkspaceAccess":false}'

cd "$kopie"
# Kein exec: Die Kopie wird danach entfernt (trap). Bricht der Job ab, geht
# das Signal an agy weiter, statt es verwaist laufen zu lassen.
set +e
env -i \
  HOME=/home/tcm-gemini USER=tcm-gemini LOGNAME=tcm-gemini \
  PATH=/home/tcm-gemini/.local/bin:/usr/local/bin:/usr/bin:/bin \
  TZ=Europe/Berlin LANG=C.UTF-8 AGY_CLI_DISABLE_AUTO_UPDATE=true \
  "$AGY" -p "$auftrag" \
  --model "$modell" \
  --output-format json \
  --json-schema "$kopie/urteil.schema.json" \
  --settings "$einstellungen" \
  --print-timeout 24m \
  </dev/null &
kind=$!
trap 'kill -TERM "$kind" 2>/dev/null' TERM INT HUP
wait "$kind"; status=$?
while kill -0 "$kind" 2>/dev/null; do wait "$kind"; status=$?; done
exit "$status"
