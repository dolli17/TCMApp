#!/usr/bin/env bash
# Simulator für den CI-Job ios (.github/workflows/ci.yml): wählen und hochfahren.
#
#   scripts/ci-simulator.sh waehlen "iPhone 16e" 26.2   # gibt die UDID aus
#   scripts/ci-simulator.sh hochfahren <udid>           # wartet nicht, bis er bereit ist
#
# Im Runner ist jeder Simulator fabrikneu. Beim ersten Hochfahren richten sich
# rund 160 Dienste ein (Siri, Fotos, Health, Widgets …) und lasten die drei Kerne
# minutenlang aus, während die Tests schon laufen. Die Dienste in der Liste
# braucht kein Test, deshalb starten sie hier gar nicht erst.
#
# An bleibt, was App oder Tests nutzen (Kalender, Kontakte, Benachrichtigungen,
# Tastatur, Bedienungshilfen). An bleiben müssen auch diagnosticd, geod,
# donotdisturbd, ManagedSettingsAgent und alles mit nano…: Ohne sie hing der
# Simulator beim Start, oder ein anderer Dienst lief in einer Endlosschleife.
# Die Liste ist mit iOS 26.2 geprüft. Hängt eine andere Version, erst einmal leeren.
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

case "${1:-}" in
  waehlen)
    GERAET="${2:?Gerät fehlt}" IOS="${3:?iOS-Version fehlt}"
    UDID="$(xcrun simctl list devices available -j | jq -r --arg geraet "$GERAET" --arg ios "iOS-${IOS//./-}" \
      '[.devices | to_entries[] | select(.key | endswith($ios)) | .value[] | select(.name == $geraet)] | first | .udid // empty')"
    if [ -z "$UDID" ]; then
      echo "::error::Im Runner gibt es kein $GERAET mit iOS $IOS mehr. Unten steht, was es gibt; in ci.yml anpassen." >&2
      xcrun simctl list devices available >&2
      exit 1
    fi
    echo "$UDID"
    ;;
  hochfahren)
    xcrun simctl boot "${2:?UDID fehlt}" "${DIENSTE_AUS[@]/#/--disabledJob=com.apple.}"
    ;;
  *)
    sed -n '2,5p' "$0" >&2
    exit 2
    ;;
esac
