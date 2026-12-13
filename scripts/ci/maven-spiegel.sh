#!/usr/bin/env bash
#
# Leitet Gradle von Maven Central auf Googles Spiegel um, für Plugins und
# Abhängigkeiten (Init-Skript in ~/.gradle/init.d). Für die CI, als
# --aufraeumen von scripts/ci/bei-sperre-wiederholen.sh: Der erste Versuch geht
# an Maven Central, jede Wiederholung nach einer Sperre an den Spiegel.
#
# Warum: Maven Central sperrt mit HTTP 429 über Minuten bis Stunden
# ("Retry-After" bis rund 21 h, siehe scripts/claude/android-cloud.sh). Im
# Lauf 49153357223 (13.12.2026) scheiterten vier Versuche über vier Minuten an
# der Android-Laufzeit von Robolectric. Der Spiegel liefert dieselben Dateien;
# Gradle prüft sie wie sonst auch (Prüfsummen aus dem Spiegel).
# Dasselbe für Cloud-Sitzungen macht scripts/claude/android-cloud.sh.

set -euo pipefail

SPIEGEL="https://maven-central.storage-download.googleapis.com/maven2"
mkdir -p "$HOME/.gradle/init.d"
cat > "$HOME/.gradle/init.d/tcm-maven-spiegel.gradle" <<GROOVY
// Erzeugt von scripts/ci/maven-spiegel.sh (nur CI, nach einer Sperre).
def spiegel = '$SPIEGEL'
def umleiten = { repos ->
    repos.withType(MavenArtifactRepository).configureEach { r ->
        if (r.url.host in ['repo.maven.apache.org', 'repo1.maven.org']) {
            r.url = spiegel
        }
    }
}
beforeSettings { settings ->
    umleiten(settings.pluginManagement.repositories)
    umleiten(settings.dependencyResolutionManagement.repositories)
}
GROOVY
echo "Maven Central ab jetzt über Googles Spiegel ($SPIEGEL)."
