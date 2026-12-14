#!/usr/bin/env bash
# Startet den Prüfer Gemini mit der Antigravity-CLI (agy) unter dem Abo von
# Lucas (docs/pruefung.md, „Gemini auf dem Entwicklungsserver“).
#
# Installiert als /usr/local/bin/pruefer-gemini (root:root, 0755). Der Runner
# (Nutzer tcm-runner) ruft es über sudo als Nutzer tcm-gemini auf, der die
# Anmeldung von agy hält:
#   sudo -n -u tcm-gemini /usr/local/bin/pruefer-gemini <verzeichnis> <modell> < auftrag
#
# Die Einschränkungen stehen hier und nicht im Aufrufer: Auch ein Runner, der
# etwas anderes ausführt als den Workflow aus main, bekommt agy nur so.
# - Arbeitsverzeichnis nur unter /tmp/pruefung-gemini-*, vom Runner angelegt
#   und bereinigt (keine Agenten-Konfiguration, keine Symlinks).
# - Keine Shell, kein Schreiben, kein MCP, kein Netz über Werkzeuge.
# - Ausgabe als JSON nach urteil.schema.json im Arbeitsverzeichnis.
set -euo pipefail

AGY=/home/tcm-gemini/.local/bin/agy

ort=${1:-}
modell=${2:-}
[[ $ort =~ ^/tmp/pruefung-gemini-[A-Za-z0-9]+$ && -d $ort && ! -L $ort ]] || { echo "Ungültiges Verzeichnis: $ort" >&2; exit 64; }
[[ $modell =~ ^[a-z0-9][a-z0-9.-]{0,63}$ ]] || { echo "Ungültiges Modell: $modell" >&2; exit 64; }
[[ -f $ort/urteil.schema.json && ! -L $ort/urteil.schema.json ]] || { echo "Schema fehlt" >&2; exit 64; }

auftrag=$(cat)
[[ -n $auftrag ]] || { echo "Leerer Auftrag" >&2; exit 64; }

einstellungen='{"permissions":{"deny":["write_file(*)","command(*)","mcp(*)","read_url(*)","browser(*)"]},"enableTerminalSandbox":true,"allowNonWorkspaceAccess":false}'

cd "$ort"
exec env -i \
  HOME=/home/tcm-gemini USER=tcm-gemini LOGNAME=tcm-gemini \
  PATH=/home/tcm-gemini/.local/bin:/usr/local/bin:/usr/bin:/bin \
  TZ=Europe/Berlin LANG=C.UTF-8 AGY_CLI_DISABLE_AUTO_UPDATE=true \
  "$AGY" -p "$auftrag" \
  --model "$modell" \
  --output-format json \
  --json-schema "$ort/urteil.schema.json" \
  --settings "$einstellungen" \
  --print-timeout 24m \
  </dev/null
