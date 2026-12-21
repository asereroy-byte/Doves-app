#!/usr/bin/env bash
# Installs the whole Doves server on a fresh Ubuntu machine, in one go.
# Usually run for you by cloud-init.yaml when the server is created.
# Can also be run by hand as root:
#   DOVES_DOMAIN=chat.example.com bash setup.sh
#
# Settings (environment variables):
#   DOVES_DOMAIN        required, e.g. chat.example.com (its DNS must point to this server)
#   OTPIQ_API_KEY             from app.otpiq.com (sends WhatsApp/SMS codes)
#   FIREBASE_PROJECT_ID       optional, Firebase project ID
#   WHATSAPP_TOKEN            optional now, can be added later in /opt/doves/server/.env
#   WHATSAPP_PHONE_NUMBER_ID  optional now
#   DOVES_TEST_CODE     optional, 6 digits: lets +9647000000001 sign in with this code
set -euo pipefail

: "${DOVES_DOMAIN:?Set DOVES_DOMAIN to your domain, e.g. chat.example.com}"
REPO="https://github.com/asereroy-byte/Doves-app.git"
DIR=/opt/doves

log() { echo "==> $*"; }

log "Installing Docker and tools"
export DEBIAN_FRONTEND=noninteractive
apt-get update -y
apt-get install -y git curl openssl python3
command -v docker >/dev/null || curl -fsSL https://get.docker.com | sh

# Small servers (under 3 GB RAM): add a swap file so the chat server has room to breathe.
MEM_MB=$(awk '/MemTotal/ {print int($2/1024)}' /proc/meminfo)
if [ "$MEM_MB" -lt 3000 ] && ! swapon --show | grep -q .; then
  log "Small server (${MEM_MB} MB RAM): adding 2 GB of swap"
  fallocate -l 2G /swapfile || dd if=/dev/zero of=/swapfile bs=1M count=2048
  chmod 600 /swapfile && mkswap /swapfile && swapon /swapfile
  grep -q '/swapfile' /etc/fstab || echo '/swapfile none swap sw 0 0' >> /etc/fstab
  sysctl -w vm.swappiness=10 >/dev/null
fi

log "Getting the Doves code"
if [ -d "$DIR/.git" ]; then git -C "$DIR" pull --ff-only; else git clone --depth 1 "$REPO" "$DIR"; fi
cd "$DIR/server"

if [ ! -f .env ]; then
  log "Creating .env with new random secrets"
  TEST_NUMBERS=""
  if [[ "${DOVES_TEST_CODE:-}" =~ ^[0-9]{6}$ ]]; then TEST_NUMBERS="+9647000000001:${DOVES_TEST_CODE}"; fi
  umask 077
  cat > .env <<EOF
DOVES_DOMAIN=${DOVES_DOMAIN}
POSTGRES_PASSWORD=$(openssl rand -hex 24)
JWT_SECRET=$(openssl rand -hex 32)
PHONE_HASH_SECRET=$(openssl rand -hex 32)
OTPIQ_API_KEY=${OTPIQ_API_KEY:-}
OTPIQ_SENDER_ID=
FIREBASE_PROJECT_ID=${FIREBASE_PROJECT_ID:-}
WHATSAPP_TOKEN=${WHATSAPP_TOKEN:-}
WHATSAPP_PHONE_NUMBER_ID=${WHATSAPP_PHONE_NUMBER_ID:-}
WHATSAPP_TEMPLATE=doves_code
WHATSAPP_TEMPLATE_LANG=en_US
TEST_NUMBERS=${TEST_NUMBERS}
EOF
fi
set -a; . ./.env; set +a

if [ ! -f synapse-data/homeserver.yaml ]; then
  log "Creating the chat server settings for ${DOVES_DOMAIN}"
  docker compose run --rm -e SYNAPSE_SERVER_NAME="${DOVES_DOMAIN}" -e SYNAPSE_REPORT_STATS=no synapse generate
  python3 - "$POSTGRES_PASSWORD" "$JWT_SECRET" <<'PY'
import re, sys
pg, jwt = sys.argv[1], sys.argv[2]
path = "synapse-data/homeserver.yaml"
conf = open(path).read()
# Drop the default SQLite "database:" block (it runs until the next top-level key).
conf = re.sub(r"(?m)^database:\n(?:[ \t]+.*\n|\n)*", "", conf)
extra = open("homeserver-additions.yaml").read()
extra = extra.replace("SAME_AS_POSTGRES_PASSWORD_IN_.env", pg).replace("SAME_AS_JWT_SECRET_IN_.env", jwt)
open(path, "w").write(conf.rstrip() + "\n\n" + extra)
PY
fi

log "Starting Doves"
docker compose up -d --build

log "Done. In a few minutes, open https://${DOVES_DOMAIN}/auth/health in a browser."
