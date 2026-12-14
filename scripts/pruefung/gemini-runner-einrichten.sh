#!/usr/bin/env bash
# Richtet auf dem Entwicklungsserver (tcm-dev) den Runner für den Prüfer
# Gemini ein (docs/pruefung.md, „Gemini auf dem Entwicklungsserver“).
# Einmal als root ausführen, aus dem Repo heraus:
#
#   sudo bash scripts/pruefung/gemini-runner-einrichten.sh <registrierungs-token>
#
# Das Token für die Registrierung gilt eine Stunde. Erzeugen, vom Mac:
#   gh api -X POST repos/dolli17/TCMApp/actions/runners/registration-token --jq .token
#
# Legt zwei Nutzer ohne sudo, ohne Docker und ohne Login-Passwort an:
#   tcm-runner  der GitHub-Runner (Label tcm-pruefer-gemini), als systemd-Dienst
#   tcm-gemini  hält die Anmeldung von agy; nur über /usr/local/bin/pruefer-gemini
# Darf mehrfach laufen. Danach einmal von Hand anmelden (siehe Ende).
set -euo pipefail

[ "$(id -u)" = 0 ] || { echo "Bitte mit sudo ausführen." >&2; exit 1; }
TOKEN=${1:-}
HIER=$(cd "$(dirname "$0")" && pwd)
RUNNER_VERSION=2.338.2
RUNNER_SHA=baebf204307bac6193480852732f0aba2ae97b6c5597c244f4d5558390147c40
REPO_URL=https://github.com/dolli17/TCMApp
LABEL=tcm-pruefer-gemini

# --- Nutzer ----------------------------------------------------------------------
for n in tcm-runner tcm-gemini; do
  id "$n" >/dev/null 2>&1 || useradd --create-home --shell /bin/bash "$n"
  passwd -l "$n" >/dev/null
  chmod 750 "/home/$n"
done
# Keiner der beiden in sudo, docker oder anderen Gruppen von dev.
for g in sudo docker adm kvm; do
  for n in tcm-runner tcm-gemini; do gpasswd -d "$n" "$g" >/dev/null 2>&1 || true; done
done

# --- agy für tcm-gemini ------------------------------------------------------------
if [ ! -x /home/tcm-gemini/.local/bin/agy ]; then
  sudo -u tcm-gemini -H bash -c 'curl -fsSL https://antigravity.google/cli/install.sh | bash'
fi
# Getestet ist das Verhalten mit 1.5.28 und 1.5.30 (docs/pruefung.md, „Pflege“).
echo "agy: $(sudo -u tcm-gemini -H env AGY_CLI_DISABLE_AUTO_UPDATE=true /home/tcm-gemini/.local/bin/agy --version)"

# --- Aufruf über sudo ------------------------------------------------------------
install -o root -g root -m 0755 "$HIER/pruefer-gemini.sh" /usr/local/bin/pruefer-gemini
cat >/etc/sudoers.d/tcm-pruefer-gemini <<'EOF'
# Der Runner darf nur diesen einen Befehl als tcm-gemini ausführen (docs/pruefung.md).
tcm-runner ALL=(tcm-gemini) NOPASSWD: /usr/local/bin/pruefer-gemini
EOF
chmod 0440 /etc/sudoers.d/tcm-pruefer-gemini
visudo -cf /etc/sudoers.d/tcm-pruefer-gemini >/dev/null

# --- GitHub-Runner ---------------------------------------------------------------
R=/home/tcm-runner/actions-runner
if [ ! -x "$R/config.sh" ]; then
  sudo -u tcm-runner -H bash -s <<EOF
set -euo pipefail
mkdir -p "$R" && cd "$R"
curl -fsSLo runner.tar.gz https://github.com/actions/runner/releases/download/v$RUNNER_VERSION/actions-runner-linux-x64-$RUNNER_VERSION.tar.gz
echo "$RUNNER_SHA  runner.tar.gz" | sha256sum -c -
tar xzf runner.tar.gz && rm runner.tar.gz
EOF
fi
# Vor config.sh: Der Runner braucht etwa libicu, sonst startet config.sh nicht.
# Meldungen zu fehlenden libicu-Fassungen sind harmlos, wenn eine andere da ist.
"$R/bin/installdependencies.sh" >/dev/null || true
if [ ! -f "$R/.runner" ]; then
  [ -n "$TOKEN" ] || { echo "Registrierungs-Token fehlt (siehe Kopf der Datei)." >&2; exit 1; }
  sudo -u tcm-runner -H bash -c "cd '$R' && ./config.sh --unattended --url $REPO_URL --token '$TOKEN' --name tcm-dev-gemini --labels $LABEL --no-default-labels --work _work --replace"
fi
# svc.sh legt .service an; daran erkennt ein zweiter Lauf den Dienst.
if [ ! -f "$R/.service" ]; then
  (cd "$R" && ./svc.sh install tcm-runner && ./svc.sh start)
fi

cat <<EOF

Fertig. Noch von Hand:
  1. agy als tcm-gemini anmelden (Link öffnen, Code einfügen), dann mit /exit beenden:
       sudo -iu tcm-gemini /home/tcm-gemini/.local/bin/agy
  2. Probe:
       sudo -iu tcm-gemini /home/tcm-gemini/.local/bin/agy usage
  3. GitHub, Settings → Actions → General → "Approval for running fork pull request
     workflows from contributors": "Require approval for all external contributors".
EOF
