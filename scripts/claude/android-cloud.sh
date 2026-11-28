#!/usr/bin/env bash
#
# Android-Toolchain für Cloud-Sitzungen (Ubuntu x86_64, CLAUDE_CODE_REMOTE=true).
# Lokal braucht man es nicht: dort gelten die Befehle aus apps/android/CLAUDE.md.
#
#   bash scripts/claude/android-cloud.sh einrichten
#       Installiert das Android-SDK nach $HOME/android-sdk. JDK 21 bringt die
#       Cloud-Umgebung mit. Darf beliebig oft laufen; Vorhandenes wird
#       übersprungen. Dauert beim ersten Mal etwa 10 s, rund 500 MB.
#
#   bash scripts/claude/android-cloud.sh gradle <Aufgaben …>
#       Richtet bei Bedarf ein und ruft dann ./gradlew in apps/android auf.
#       Scheitert der Lauf am Netz, wiederholt es ihn bis zu zweimal.
#
# Warum die Wiederholung: Maven Central (repo.maven.apache.org) antwortet aus
# der Cloud-Sandbox gelegentlich mit HTTP 429 "Too Many Requests", und
# Robolectric lädt seine Android-Laufzeit erst im Test nach. Im Probelauf am
# 28.11.2026 scheiterten daran einzelne Läufe; der nächste Versuch kam mit dem
# inzwischen gefüllten Cache durch. Ein roter Test bleibt rot: Wiederholt wird
# nur, wenn das Log einen Netzfehler zeigt.
#
# Voraussetzung: Die Netzfreigabe der Cloud-Umgebung erlaubt dl.google.com und
# maven.google.com (SDK und Google Maven). Fehlt sie, bricht "einrichten" mit
# einer Meldung ab.

set -euo pipefail

WURZEL="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
ANDROID_HOME="${ANDROID_HOME:-$HOME/android-sdk}"
JAVA_HOME_CLOUD="/usr/lib/jvm/java-21-openjdk-amd64"

# Stand 28.11.2026, Prüfsumme aus https://dl.google.com/android/repository/repository2-3.xml
CMDLINE_ZIP="commandlinetools-linux-16111833_latest.zip"
CMDLINE_SHA1="e025545c62a8e64c7559119566a569fb1dec5f60"
# Muss zur Liste in apps/android/README.md („Voraussetzungen“) und zum CI-Job passen.
PAKETE=("platform-tools" "platforms;android-37.0" "build-tools;37.0.0")

fehler() { echo "FEHLER: $*" >&2; exit 1; }

java_finden() {
  if [ -n "${JAVA_HOME:-}" ] && "$JAVA_HOME/bin/java" -version 2>&1 | grep -q 'version "21'; then
    return
  fi
  if [ -x "$JAVA_HOME_CLOUD/bin/java" ]; then
    export JAVA_HOME="$JAVA_HOME_CLOUD"
    return
  fi
  fehler "Kein JDK 21 gefunden (erwartet unter $JAVA_HOME_CLOUD). In der Cloud: apt-get install -y openjdk-21-jdk-headless"
}

pakete_da() {
  [ -f "$ANDROID_HOME/platform-tools/package.xml" ] &&
    [ -f "$ANDROID_HOME/platforms/android-37.0/package.xml" ] &&
    [ -f "$ANDROID_HOME/build-tools/37.0.0/package.xml" ]
}

einrichten() {
  java_finden
  echo "==> JDK 21: $JAVA_HOME"

  if pakete_da; then
    echo "==> Android-SDK vorhanden: $ANDROID_HOME"
  else
    local werkzeuge="$ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager"
    if [ ! -x "$werkzeuge" ]; then
      local tmp
      tmp="$(mktemp -d)"
      echo "==> Lade $CMDLINE_ZIP"
      curl -fsS --retry 2 -o "$tmp/werkzeuge.zip" "https://dl.google.com/android/repository/$CMDLINE_ZIP" ||
        fehler "dl.google.com nicht erreichbar. Die Netzfreigabe der Cloud-Umgebung muss dl.google.com und maven.google.com erlauben."
      echo "$CMDLINE_SHA1  $tmp/werkzeuge.zip" | sha1sum -c --quiet - || fehler "Prüfsumme von $CMDLINE_ZIP stimmt nicht."
      mkdir -p "$ANDROID_HOME/cmdline-tools"
      rm -rf "$ANDROID_HOME/cmdline-tools/latest"
      unzip -q "$tmp/werkzeuge.zip" -d "$tmp"
      mv "$tmp/cmdline-tools" "$ANDROID_HOME/cmdline-tools/latest"
      rm -rf "$tmp"
    fi
    echo "==> Installiere ${PAKETE[*]}"
    # Neuere cmdline-tools leiten sdkmanager auf das "android"-CLI um. Dort ist
    # --licenses wirkungslos; die Lizenzdatei entsteht beim Installieren.
    yes | "$werkzeuge" --sdk_root="$ANDROID_HOME" "${PAKETE[@]}" > "$WURZEL/tmp/android-sdk.log" 2>&1 || true
    pakete_da || fehler "SDK-Pakete fehlen nach der Installation, siehe tmp/android-sdk.log."
  fi

  export ANDROID_HOME
  if [ -n "${CLAUDE_ENV_FILE:-}" ] && ! grep -qs "ANDROID_HOME=$ANDROID_HOME" "$CLAUDE_ENV_FILE"; then
    { echo "export JAVA_HOME=$JAVA_HOME"; echo "export ANDROID_HOME=$ANDROID_HOME"; } >> "$CLAUDE_ENV_FILE"
  fi
}

netzfehler() {
  grep -qE 'status code 429|Too Many Requests|Could not (GET|HEAD|download)|Could not resolve|MavenArtifactFetcher|Connection (reset|timed out)|Read timed out' "$1"
}

gradle() {
  [ $# -gt 0 ] || fehler "Welche Gradle-Aufgaben? Beispiel: android-cloud.sh gradle test lint :app:lintLokalDebug"
  einrichten
  local log="$WURZEL/tmp/android-gradle.log"
  local versuch
  for versuch in 1 2 3; do
    echo "==> ./gradlew $* (Versuch $versuch)"
    if (cd "$WURZEL/apps/android" && ./gradlew --console=plain "$@") 2>&1 | tee "$log"; then
      return 0
    fi
    if [ "$versuch" -lt 3 ] && netzfehler "$log"; then
      echo "==> Netzfehler im Log (siehe tmp/android-gradle.log), neuer Versuch in $((versuch * 30)) s."
      sleep $((versuch * 30))
      continue
    fi
    return 1
  done
}

mkdir -p "$WURZEL/tmp"
befehl="${1:-einrichten}"
shift || true
case "$befehl" in
  einrichten) einrichten ;;
  gradle) gradle "$@" ;;
  *) fehler "Unbekannter Befehl '$befehl'. Erlaubt: einrichten, gradle <Aufgaben>" ;;
esac
