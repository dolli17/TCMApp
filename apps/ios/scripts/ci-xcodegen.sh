#!/usr/bin/env bash
# Holt XcodeGen für die CI-Jobs auf macOS als fertige Binärdatei. Homebrew
# braucht dafür sechs Sekunden statt einer und nimmt immer die neueste Version.
# Neue Version: VERSION und SUMME (shasum -a 256 xcodegen.zip) zusammen ändern.
set -euo pipefail

VERSION=2.49.1
SUMME=85a9fc411a8d0c1679093b9cd56f6cc4d6b360758eb8a0819cc730e10730f63b

cd "${RUNNER_TEMP:?nur im Runner}"
curl -fsSL --connect-timeout 15 --max-time 60 --retry 3 --retry-all-errors -o xcodegen.zip "https://github.com/yonaskolb/XcodeGen/releases/download/$VERSION/xcodegen.zip"
echo "$SUMME  xcodegen.zip" | shasum -a 256 -c -
unzip -q xcodegen.zip
echo "$PWD/xcodegen/bin" >> "$GITHUB_PATH"
xcodegen/bin/xcodegen --version
