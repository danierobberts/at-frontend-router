#!/usr/bin/env bash
# 13-openwebui-docker.sh
# Run inside: at-webui-srv (192.168.76.95) VMID 435
# Installs Docker and runs Open WebUI via Docker Compose.
# Connects to AT Task Frontend at http://192.168.76.91:3000/v1
set -euo pipefail

log() { echo "[at-webui-srv] $*"; }

log "Installing Docker..."
apt-get update -qq
apt-get install -y -qq ca-certificates curl gnupg lsb-release

# Add Docker's official GPG key
install -m 0755 -d /etc/apt/keyrings
curl -fsSL https://download.docker.com/linux/debian/gpg | gpg --dearmor -o /etc/apt/keyrings/docker.gpg
chmod a+r /etc/apt/keyrings/docker.gpg

# Add Docker repository
echo \
  "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] https://download.docker.com/linux/debian \
  $(. /etc/os-release && echo "$VERSION_CODENAME") stable" | \
  tee /etc/apt/sources.list.d/docker.list > /dev/null

apt-get update -qq
apt-get install -y -qq docker-ce docker-ce-cli containerd.io docker-compose-plugin

# Start Docker
systemctl enable --now docker

log "Creating Open WebUI directory..."
sudo mkdir -p /opt/at-webui

log "Creating Docker Compose file..."
cat > /opt/at-webui/docker-compose.yml <<'EOF'
services:
  open-webui:
    image: ghcr.io/open-webui/open-webui:main
    container_name: at-open-webui
    restart: unless-stopped
    ports:
      - "8080:8080"
    environment:
      - OPENAI_API_BASE_URL=http://192.168.76.91:3000/v1
      - OPENAI_API_KEY=
      - WEBUI_NAME=AT AI Tools
      - WEBUI_URL=http://192.168.76.95:8080
      - ENABLE_SIGNUP=True
      - DEFAULT_MODELS=at-local-llama
    volumes:
      - open-webui-data:/app/backend/data

volumes:
  open-webui-data:
EOF

sudo chown -R atuser:atuser /opt/at-webui

log "Starting Open WebUI via Docker..."
cd /opt/at-webui
docker compose up -d

log "Waiting for Open WebUI on :8080..."
for i in $(seq 1 30); do
  if curl -sf http://127.0.0.1:8080/ >/dev/null 2>&1; then
    log "  Open WebUI ready on http://127.0.0.1:8080"
    break
  fi
  sleep 5
done

log "Done. Open WebUI reachable at: http://192.168.76.95:8080"
log "In Open WebUI: Settings → Connections → OpenAI API Base URL = http://192.168.76.91:3000/v1"
