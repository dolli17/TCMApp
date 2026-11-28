#!/usr/bin/env bash
#
# Android-Toolchain für Cloud-Sitzungen (Ubuntu x86_64, CLAUDE_CODE_REMOTE=true).
# Lokal braucht man es nicht: dort gelten die Befehle aus apps/android/CLAUDE.md.
#
#   bash scripts/claude/android-cloud.sh einrichten
#       Installiert das Android-SDK nach $HOME/android-sdk. JDK 21 bringt die
#       Cloud-Umgebung mit. Darf beliebig oft laufen; Vorhandenes wird
#       übersprungen. Lädt außerdem zwei große Archive vorab (siehe VORRAT).
#       Dauert beim ersten Mal etwa eine Minute, rund 900 MB.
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

# Große Archive, die Maven Central aus der Sandbox nicht am Stück ausliefert
# (HTTP 429 bei jedem vollständigen Abruf, Probelauf 28.11.2026). Stückweise
# Abrufe mit Range gehen durch. Das Skript lädt sie deshalb vorab in Stücken:
#   - nativeruntime-dist-compat (159 MB) braucht Gradle für die JVM-Tests. Es
#     landet in einem eigenen Verzeichnis, das ein Init-Skript Gradle als
#     erstes Repository für genau dieses Modul vorsetzt.
#   - android-all-instrumented (200 MB) lädt Robolectric erst im Test nach,
#     in ~/.m2/repository. Liegt die Datei dort, lädt es nichts.
# Ändert sich eine Version in gradle/libs.versions.toml oder das SDK in
# app/src/test/resources/robolectric.properties, die Zeilen hier anpassen.
# Bis dahin lädt Gradle bzw. Robolectric wie bisher selbst (und scheitert
# vielleicht am 429).
# Format: Pfad im Maven-Layout | SHA-1 | Größe in Bytes | Ziel (gradle oder m2)
# Die Größe steht fest, weil schon eine HEAD-Anfrage auf die großen Archive
# mit 429 beantwortet werden kann.
VORRAT=(
  "org/robolectric/nativeruntime-dist-compat/1.0.19/nativeruntime-dist-compat-1.0.19.jar|1f6befcda5c961e02c19419b61ea94260e896615|159144356|gradle"
  "org/robolectric/nativeruntime-dist-compat/1.0.19/nativeruntime-dist-compat-1.0.19.pom|7cf210fd6cf287c66ad0a78528777cc5815bc166|1334|gradle"
  "org/robolectric/android-all-instrumented/15-robolectric-13954326-i7/android-all-instrumented-15-robolectric-13954326-i7.jar|d684f4e55d30465793a4a9e783f50266097b84df|200643142|m2"
  "org/robolectric/android-all-instrumented/15-robolectric-13954326-i7/android-all-instrumented-15-robolectric-13954326-i7.pom|a368858be683431361bc5b2b1eaf16b2dc5e3fe2|1391|m2"
)
VORRAT_GRADLE="$HOME/.cache/tcm-maven-vorrat"
MAVEN="https://repo1.maven.org/maven2"
STUECK=$((16 * 1024 * 1024))

fehler() { echo "FEHLER: $*" >&2; exit 1; }

# Lädt ein Stück. Eigene Wiederholung statt "curl --retry": Maven Central
# antwortet aus der Sandbox mal mit 200, mal mit 429 und "Retry-After" von
# rund 21 Stunden (Prüflauf 28.11.2026), und daran hielte sich curl.
stueck_laden() {
  local url="$1" von="$2" bis="$3" ausgabe="$4" versuch
  for versuch in $(seq 1 30); do
    if curl -fsS --max-time 180 -r "$von-$bis" -o "$ausgabe" "$url" 2>/dev/null &&
      [ "$(stat -c %s "$ausgabe")" -eq $((bis - von + 1)) ]; then
      return 0
    fi
    sleep $((versuch < 5 ? 2 : 10))
  done
  return 1
}

# Lädt eine Datei in Stücken zu 16 MB und prüft danach die SHA-1.
stueckweise_laden() {
  local url="$1" ziel="$2" sha1="$3" groesse="$4"
  if [ -f "$ziel" ] && [ "$(sha1sum "$ziel" | cut -c1-40)" = "$sha1" ]; then
    return 0
  fi
  echo "    $(basename "$ziel") ($((groesse / 1024 / 1024)) MB)"
  mkdir -p "$(dirname "$ziel")"
  local teil="$ziel.teil" von=0 bis
  : > "$teil"
  while [ "$von" -lt "$groesse" ]; do
    bis=$((von + STUECK - 1))
    [ "$bis" -lt "$groesse" ] || bis=$((groesse - 1))
    stueck_laden "$url" "$von" "$bis" "$teil.stueck" ||
      fehler "Stück $von-$bis von $url auch nach 30 Versuchen nicht ladbar (Maven Central, HTTP 429?)."
    cat "$teil.stueck" >> "$teil"
    rm -f "$teil.stueck"
    von=$((bis + 1))
  done
  [ "$(sha1sum "$teil" | cut -c1-40)" = "$sha1" ] || { rm -f "$teil"; fehler "Prüfsumme von $url stimmt nicht."; }
  mv "$teil" "$ziel"
}

vorrat_laden() {
  local eintrag pfad sha1 groesse art ziel
  for eintrag in "${VORRAT[@]}"; do
    IFS='|' read -r pfad sha1 groesse art <<< "$eintrag"
    if [ "$art" = "gradle" ]; then ziel="$VORRAT_GRADLE/$pfad"; else ziel="$HOME/.m2/repository/$pfad"; fi
    stueckweise_laden "$MAVEN/$pfad" "$ziel" "$sha1" "$groesse"
    # Robolectric legt neben jede Datei ihre SHA-512 ab; dieselbe Form hier.
    if [ "$art" = "m2" ] && [ ! -f "$ziel.sha512" ]; then
      sha512sum "$ziel" | cut -c1-128 | tr -d '\n' > "$ziel.sha512"
    fi
  done

  # Init-Skript: der Vorrat als erstes Repository, nur für die Module darin.
  # Fehlt eine Datei (andere Version), sucht Gradle in den übrigen weiter.
  # Die POM muss mit hinein: Findet Gradle nur das Archiv, sucht es in den
  # übrigen Repositories weiter nach Metadaten und lädt dann auch von dort.
  mkdir -p "$HOME/.gradle/init.d"
  cat > "$HOME/.gradle/init.d/tcm-maven-vorrat.gradle" <<GROOVY
// Erzeugt von scripts/claude/android-cloud.sh (nur Cloud-Sitzungen).
settingsEvaluated { settings ->
    def repos = settings.dependencyResolutionManagement.repositories
    def vorrat = repos.maven {
        name = 'TcmVorrat'
        url = new File('$VORRAT_GRADLE').toURI()
        content { includeModule('org.robolectric', 'nativeruntime-dist-compat') }
    }
    repos.remove(vorrat)
    repos.addFirst(vorrat)
}
GROOVY
}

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

  echo "==> Große Archive vorab laden (Maven Central, in Stücken)"
  vorrat_laden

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

if [ "${CLAUDE_CODE_REMOTE:-}" != "true" ]; then
  fehler "Nur für Cloud-Sitzungen (CLAUDE_CODE_REMOTE=true). Das Skript schreibt nach ~/.gradle/init.d; lokal gelten die Befehle aus apps/android/CLAUDE.md."
fi

mkdir -p "$WURZEL/tmp"
befehl="${1:-einrichten}"
shift || true
case "$befehl" in
  einrichten) einrichten ;;
  gradle) gradle "$@" ;;
  *) fehler "Unbekannter Befehl '$befehl'. Erlaubt: einrichten, gradle <Aufgaben>" ;;
esac
