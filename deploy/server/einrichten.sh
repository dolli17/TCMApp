#!/bin/bash
# Richtet einen frischen Server (Ubuntu 24.04) für das Web ein: Grundschutz,
# Docker, Traefik und das Verzeichnis einer Umgebung.
#
# Aufruf vom eigenen Rechner aus, als root auf dem Server:
#
#   ssh root@SERVER "ACME_MAIL=… bash -s -- dev" < deploy/server/einrichten.sh
#
# Das Skript darf beliebig oft laufen: Was schon da ist, bleibt, wie es ist.
# Für die zweite Umgebung denselben Aufruf mit "prod" wiederholen.
#
# Werte aus der Umgebung:
#   ACME_MAIL      Adresse für Let's Encrypt (Hinweise zum Ablauf der
#                  Zertifikate). Pflicht beim ersten Lauf, danach steht sie in
#                  /docker/traefik/.env.
#   TCM_REF        Stand, aus dem tcm-deploy und die Traefik-Datei kommen.
#                  Default: origin/main. Beide Dateien gelten für den ganzen
#                  Server, also für Dev und Prod zugleich. Einen anderen Stand
#                  nur angeben, um einen Branch vor dem Merge zu erproben -
#                  nie einen älteren Tag, sonst fällt tcm-deploy für beide
#                  Umgebungen auf den alten Stand zurück.
#   DEPLOY_PUBKEY  Öffentlicher Schlüssel, der deployen darf (GitHub Actions).
#                  Er wird mit Forced-Command eingetragen und kann damit nur
#                  /usr/local/bin/tcm-deploy aufrufen.
#
# Nicht Sache dieses Skripts: die Werte in /docker/tcm-web-<umgebung>/.env
# (stehen nicht im Repo), der DNS-Eintrag und das Environment in GitHub
# (CONTRIBUTING.md, „Einrichtung“).
set -euo pipefail

REPO=https://github.com/dolli17/TCMApp.git

# Alles steht in einer Funktion, damit die Shell das Skript ganz gelesen hat,
# bevor der erste Befehl läuft. Sonst liest bei "bash -s < einrichten.sh" ein
# Befehl wie apt oder git den Rest des Skripts von der Standardeingabe weg.
haupt() {
  local umgebung="${1:-}"
  local ref="${TCM_REF:-origin/main}"
  local ziel="/docker/tcm-web-$umgebung"

  case "$umgebung" in
    dev|prod) ;;
    *) echo "Aufruf: einrichten.sh dev|prod" >&2; exit 2 ;;
  esac
  if [ "$(id -u)" != 0 ]; then
    echo "Das Skript muss als root laufen." >&2
    exit 1
  fi
  # shellcheck disable=SC1091 # Datei des Systems
  . /etc/os-release
  if [ "${ID:-}" != ubuntu ]; then
    echo "Gedacht für Ubuntu, gefunden: ${PRETTY_NAME:-unbekannt}." >&2
    exit 1
  fi

  schritt "Pakete und Sicherheitsupdates"
  export DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a
  apt-get update -q
  apt-get upgrade -y -q -o Dpkg::Options::=--force-confold
  apt-get install -y -q ca-certificates curl git ufw fail2ban unattended-upgrades
  cat > /etc/apt/apt.conf.d/20auto-upgrades <<'EOF'
APT::Periodic::Update-Package-Lists "1";
APT::Periodic::Unattended-Upgrade "1";
EOF

  schritt "SSH nur mit Schlüssel"
  # Erst sperren, wenn ein Schlüssel für root da ist - sonst sperrt man sich aus.
  if [ ! -s /root/.ssh/authorized_keys ]; then
    echo "In /root/.ssh/authorized_keys steht kein Schlüssel. Erst eintragen, dann neu starten." >&2
    exit 1
  fi
  # sshd nimmt je Einstellung den ersten Wert. "00-" steht vor den Dateien,
  # die das Abbild des Anbieters mitbringt (etwa 50-cloud-init.conf).
  cat > /etc/ssh/sshd_config.d/00-tcm.conf <<'EOF'
PasswordAuthentication no
KbdInteractiveAuthentication no
PermitRootLogin prohibit-password
EOF
  sshd -t
  systemctl reload ssh || systemctl restart ssh
  # Ohne -q: grep liest die Ausgabe zu Ende. Mit -q bricht es beim Treffer ab,
  # sshd bekommt SIGPIPE, und unter pipefail gilt die Prüfung als gescheitert.
  if ! sshd -T | grep -x 'passwordauthentication no' >/dev/null; then
    echo "sshd erlaubt weiterhin Passwörter - /etc/ssh/sshd_config prüfen." >&2
    exit 1
  fi

  schritt "Firewall: nur 22, 80 und 443"
  # Hinweis: Ports, die Docker veröffentlicht, gehen an ufw vorbei. Deshalb
  # veröffentlicht nur Traefik welche (80, 443); die Web-Container hängen
  # allein im Docker-Netz traefik-public.
  ufw default deny incoming >/dev/null
  ufw default allow outgoing >/dev/null
  ufw allow 22/tcp >/dev/null
  ufw allow 80/tcp >/dev/null
  ufw allow 443/tcp >/dev/null
  ufw --force enable >/dev/null
  ufw status

  schritt "fail2ban für SSH"
  cat > /etc/fail2ban/jail.d/tcm.local <<'EOF'
[sshd]
enabled = true
EOF
  systemctl enable -q --now fail2ban
  systemctl restart fail2ban

  schritt "Docker"
  if ! command -v docker >/dev/null; then
    install -m 0755 -d /etc/apt/keyrings
    curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
    chmod a+r /etc/apt/keyrings/docker.asc
    echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu ${VERSION_CODENAME} stable" \
      > /etc/apt/sources.list.d/docker.list
    apt-get update -q
    apt-get install -y -q docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
  fi
  # Ohne Grenze wachsen die Logs der Container, bis die Platte voll ist.
  if [ ! -e /etc/docker/daemon.json ]; then
    cat > /etc/docker/daemon.json <<'EOF'
{
  "log-driver": "json-file",
  "log-opts": { "max-size": "10m", "max-file": "3" }
}
EOF
    systemctl restart docker
  fi
  docker network inspect traefik-public >/dev/null 2>&1 || docker network create traefik-public >/dev/null
  docker --version

  schritt "Benutzer deploy"
  # Die Gruppe docker kommt root gleich. Deshalb darf der Schlüssel aus
  # Actions nur tcm-deploy aufrufen (Forced-Command, weiter unten).
  id deploy >/dev/null 2>&1 || useradd --create-home --shell /bin/bash deploy
  usermod -aG docker deploy
  install -d -m 700 -o deploy -g deploy /home/deploy/.ssh
  [ -e /home/deploy/.ssh/authorized_keys ] || install -m 600 -o deploy -g deploy /dev/null /home/deploy/.ssh/authorized_keys

  schritt "Checkout unter $ziel/src"
  install -d -o deploy -g deploy "$ziel"
  if [ ! -d "$ziel/src/.git" ]; then
    runuser -u deploy -- git clone -q "$REPO" "$ziel/src"
  fi
  # Nur holen, nichts auschecken: Welcher Stand in src liegt, bestimmt allein
  # tcm-deploy. Ein weiterer Lauf dieses Skripts lässt den Checkout also so,
  # wie der laufende Container gebaut wurde.
  runuser -u deploy -- git -C "$ziel/src" fetch -q origin
  runuser -u deploy -- git -C "$ziel/src" log -1 --format='liegt auf %h %s'
  # Vorab prüfen, dass der Stand beide serverweiten Dateien enthält. Sonst
  # wäre tcm-deploy schon ersetzt, wenn die Traefik-Datei fehlt.
  local pfad
  for pfad in deploy/web/server-deploy.sh deploy/traefik/docker-compose.yml; do
    if ! runuser -u deploy -- git -C "$ziel/src" cat-file -e "$ref:$pfad" 2>/dev/null; then
      echo "$pfad gibt es beim Stand $ref nicht." >&2
      exit 1
    fi
  done

  if [ ! -e "$ziel/.env" ]; then
    install -m 600 -o deploy -g deploy /dev/null "$ziel/.env"
    cat > "$ziel/.env" <<'EOF'
# Werte dieser Umgebung. Die NEXT_PUBLIC_*-Werte werden beim Bauen ins Abbild
# eingebacken: nach einer Änderung neu deployen.
APP_DOMAIN=
NEXT_PUBLIC_SUPABASE_URL=
NEXT_PUBLIC_SUPABASE_ANON_KEY=
# Optional, für Android App Links (/.well-known/assetlinks.json).
ANDROID_APP_FINGERPRINTS=
EOF
  fi

  schritt "tcm-deploy ($ref)"
  aus_repo "$ziel/src" "$ref" deploy/web/server-deploy.sh /usr/local/bin/tcm-deploy 755

  schritt "Traefik ($ref)"
  install -d -m 700 /docker/traefik /docker/traefik/letsencrypt
  aus_repo "$ziel/src" "$ref" deploy/traefik/docker-compose.yml /docker/traefik/docker-compose.yml 644
  if [ ! -e /docker/traefik/.env ]; then
    if [ -z "${ACME_MAIL:-}" ]; then
      echo "ACME_MAIL fehlt (Adresse für Let's Encrypt)." >&2
      exit 1
    fi
    install -m 600 /dev/null /docker/traefik/.env
    printf 'ACME_MAIL=%s\n' "$ACME_MAIL" > /docker/traefik/.env
  fi
  docker compose --project-directory /docker/traefik up -d --wait

  if [ -n "${DEPLOY_PUBKEY:-}" ]; then
    schritt "Deploy-Schlüssel"
    # Genau eine Zeile "typ schlüssel [name]" - sonst ließen sich über den Wert
    # weitere Zeilen oder Optionen in authorized_keys schmuggeln.
    if ! [[ "$DEPLOY_PUBKEY" =~ ^ssh-ed25519\ [A-Za-z0-9+/=]+(\ [A-Za-z0-9@._-]+)?$ ]]; then
      echo "DEPLOY_PUBKEY ist kein öffentlicher ed25519-Schlüssel in einer Zeile." >&2
      exit 1
    fi
    local koerper
    koerper="$(cut -d' ' -f2 <<<"$DEPLOY_PUBKEY")"
    if grep -qF "$koerper" /home/deploy/.ssh/authorized_keys; then
      echo "Schlüssel ist schon eingetragen."
    else
      printf 'command="/usr/local/bin/tcm-deploy",restrict %s\n' "$DEPLOY_PUBKEY" >> /home/deploy/.ssh/authorized_keys
      echo "Schlüssel eingetragen."
    fi
  fi

  echo
  echo "Fertig. $umgebung liegt unter $ziel."
  if ! grep -q '^APP_DOMAIN=.' "$ziel/.env"; then
    echo "Noch offen: $ziel/.env ausfüllen, dann als deploy bauen:"
    echo "  runuser -u deploy -- /usr/local/bin/tcm-deploy $umgebung <commit-sha>"
  fi
}

# Legt eine Datei aus dem Repo beim Stand <ref> auf dem Server ab, ohne den
# Checkout anzufassen. git läuft als deploy, dem das Repo gehört (root
# verweigert git den Zugriff auf ein fremdes Repo).
#   aus_repo <repo> <ref> <pfad-im-repo> <ziel> <modus>
aus_repo() {
  local tmp
  tmp="$(mktemp)"
  if ! runuser -u deploy -- git -C "$1" show "$2:$3" > "$tmp"; then
    rm -f "$tmp"
    echo "$3 gibt es beim Stand $2 nicht." >&2
    exit 1
  fi
  install -m "$5" -o root -g root "$tmp" "$4"
  rm -f "$tmp"
}

schritt() {
  printf '\n== %s\n' "$1"
}

haupt "$@"
