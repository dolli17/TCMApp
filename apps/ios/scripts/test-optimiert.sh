#!/usr/bin/env bash
# Laesst die Tests mit Optimierung laufen, so wie TestFlight und der Store bauen (TCM-107).
#
#   scripts/test-optimiert.sh [weitere Argumente fuer xcodebuild]
#
# Sonst laufen die Tests nur als Debug-Build (Konfiguration Lokal). Fehler, die
# erst der Optimierer hervorbringt, fallen dort nicht auf: Build 27 stuerzte
# beim Oeffnen des Kontos ab, waehrend alle Tests gruen waren. Dieses Skript
# baut dieselbe Konfiguration mit -O und ganzem Modul und laesst dieselben
# Tests laufen. scripts/testflight.sh ruft es vor jedem Upload auf.
#
# Anderer Simulator: TCM_SIMULATOR="platform=iOS Simulator,name=iPhone 17 Pro".
# Einzelne Tests: scripts/test-optimiert.sh -only-testing:TCMuckensturmTests/KontoBildschirmTests
set -euo pipefail

hier="$(cd "$(dirname "$0")/.." && pwd)"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
ziel="${TCM_SIMULATOR:-platform=iOS Simulator,name=iPhone 17}"
log="$hier/build/test-optimiert.log"

cd "$hier"
mkdir -p build
xcodegen generate --quiet

# Eigene DerivedData: sonst baut jeder Wechsel zwischen Debug und optimiert alles neu.
xcodebuild test \
  -project TCMuckensturm.xcodeproj \
  -scheme TCMuckensturm \
  -destination "$ziel" \
  -derivedDataPath build/DerivedDataOptimiert \
  -skipPackagePluginValidation -skipMacroValidation \
  "$@" \
  SWIFT_OPTIMIZATION_LEVEL=-O \
  SWIFT_COMPILATION_MODE=wholemodule \
  > "$log" 2>&1 || true

grep -E "^(\*\*|.*( error:|Executed).*)" "$log" | tail -20 || true

# Ein Absturz beendet nur den laufenden Test; xcodebuild startet neu und macht weiter.
if grep -q "Restarting after unexpected exit" "$log"; then
  echo "Abgestuerzt sind:" >&2
  awk '/Test Case .* started/ { t = $0 } /Restarting after unexpected exit/ { print t }' "$log" \
    | sed -E "s/.*-\[([^]]+)\].*/  \1/" | sort -u >&2
  echo "Log: $log" >&2
  exit 1
fi
if ! grep -q "\*\* TEST SUCCEEDED \*\*" "$log"; then
  echo "Die Tests im optimierten Build sind nicht gruen. Log: $log" >&2
  exit 1
fi
echo "Die Tests im optimierten Build sind gruen."
