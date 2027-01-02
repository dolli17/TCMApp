#!/usr/bin/env bash
# Wählt den Simulator für den CI-Job ios (.github/workflows/ci.yml), schaltet dort
# Dienste ab, die kein Test braucht, und gibt die UDID aus. Nur für den Runner.
#
#   scripts/ci-simulator.sh "iPhone 16e" 26.2
#
# Im Runner ist jeder Simulator fabrikneu. Beim ersten Hochfahren richten sich
# rund 160 Dienste ein (Siri, Fotos, Health, Widgets …) und lasten die drei Kerne
# minutenlang aus, während die Tests schon laufen. Die Dienste in der Liste
# starten deshalb gar nicht erst.
#
# An bleibt, was die Tests brauchen (Kalender, Kontakte, Benachrichtigungen,
# Tastatur, Bedienungshilfen, Schlüsselbund). Echte Push-Nachrichten (apsd) und das
# Neuladen der Widgets (chronod) gehen hier ins Leere; kein Test prüft sie.
# An bleiben müssen auch diagnosticd, geod, donotdisturbd, ManagedSettingsAgent
# und alles mit nano…: Ohne sie hing der Simulator beim Start, oder ein anderer
# Dienst lief in einer Endlosschleife.
# Geprüft mit iOS 26.2. Hängt eine andere Version, zuerst DIENSTE_AUS=() setzen.
set -euo pipefail

DIENSTE_AUS=(
  # Siri, KI und Suche
  siriactionsd siriinferenced siriknowledged siri.context.service sirittsd
  assistant_cdmd corespeechd voicebankingd intelligenceplatformd
  generativeexperiencesd modelcatalogd modelmanagerd textunderstandingd suggestd
  searchd spotlightknowledged parsecd parsec-fbf triald
  # Widgets, Hintergrundbilder, Fotos, Medien
  chronod PosterBoard liveactivitiesd assetsd photoanalysisd mediaanalysisd
  medialibraryd avatarsd tvremoted
  # Health, Fitness, Watch, Zuhause, Auto, Spiele
  healthd fitcore fitnesscoachingd fitnessintelligenced activityawardsd
  activitysharingd wcd homed homeeventsd carkitd GameController.gamecontrollerd
  # Apple-Konto, iCloud, Familie, Push, Nachrichten
  appleaccountd akd cdpd cloudd syncdefaultsd ind identityservicesd ids_simd apsd
  StatusKitAgent rapportd replicatord familycircled familynotification
  askpermissiond followupd email.maild icloudmailagent
  telephonyutilities.callservicesd sociallayerd peopled businessservicesd
  findmy.findmylocated
  # Store, Werbung, Bezahlen
  appstored itunesstored itunescloudd amsaccountsd amsengagementd ap.adprivacyd
  ap.promotedcontentd passd financed ClipServices.clipserviced
  # Nachladen, Nutzung, Einrichtung
  mobileassetd assetsubscriptiond managedassetsd jetpackassetd ScreenTimeAgent
  UsageTrackingAgent diagnosticextensionsd deviceaccessd countryd purplebuddy.budd
  # Karten, Wetter, Safari
  navd weatherd SafariBookmarksSyncAgent WebBookmarks.webbookmarksd
)

GERAET="${1:?Gerät fehlt}" IOS="${2:?iOS-Version fehlt}"
UDID="$(xcrun simctl list devices available -j | jq -r --arg geraet "$GERAET" --arg ios "iOS-${IOS//./-}" \
  '[.devices | to_entries[] | select(.key | endswith($ios)) | .value[] | select(.name == $geraet)] | first | .udid // empty')"
if [ -z "$UDID" ]; then
  echo "::error::Im Runner gibt es kein $GERAET mit iOS $IOS mehr. Unten steht, was es gibt; in ci.yml anpassen." >&2
  xcrun simctl list devices available >&2
  exit 1
fi

# launchd im Simulator liest diese Datei bei jedem Start, auch wenn xcodebuild ihn
# hochfährt. Dasselbe kann „simctl boot --disabledJob=…“, braucht für so viele
# Dienste aber über 100 Sekunden. Apple beschreibt die Datei nicht: Wirkt sie
# eines Tages nicht mehr, laufen die Tests nur langsamer.
if [ "${#DIENSTE_AUS[@]}" -gt 0 ]; then
  ORDNER="/private/var/tmp/com.apple.CoreSimulator.SimDevice.$UDID"
  mkdir -p "$ORDNER"
  {
    echo '<?xml version="1.0" encoding="UTF-8"?>'
    echo '<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">'
    echo '<plist version="1.0"><dict>'
    printf '<key>com.apple.%s</key><true/>\n' "${DIENSTE_AUS[@]}"
    echo '</dict></plist>'
  } > "$ORDNER/disabled.plist"
  plutil -lint "$ORDNER/disabled.plist" >&2
fi
echo "$UDID"
