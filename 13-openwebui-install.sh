#!/usr/bin/env bash
# 13-openwebui-install.sh
# Run inside: at-webui-srv (192.168.76.95) VMID 435
# Installs Open WebUI via pip, configures to connect to task-frontend at-llm-srv via at-fnd-srv.
set -euo pipefail

log() { echo "[at-webui-srv] $*"; }

log "Installing Open WebUI via pip..."
pip3 install --break-system-packages --ignore-installed open-webui 2>&1 | tail -3

log "Creating Open WebUI directory..."
sudo mkdir -p /opt/at-webui
sudo chown -R atuser:atuser /opt/at-webui

log "Creating .env for Open WebUI..."
sudo tee /opt/at-webui/.env > /dev/null <<'EOF'
# Open WebUI connects to AT Task Frontend (OpenAI-compatible)
OPENAI_API_BASE_URL=http://192.168.76.91:3000/v1
OPENAI_API_KEY=
WEBUI_NAME=AT AI Tools
WEBUI_URL=http://192.168.76.95:8080
ENABLE_SIGNUP=True
DEFAULT_MODELS=at-local-llama
EOF
sudo chown atuser:atuser /opt/at-webui/.env
sudo chmod 600 /opt/at-webui/.env

log "Creating systemd service at-openwebui..."
sudo tee /etc/systemd/system/at-openwebui.service > /dev/null <<'SVCEOF'
[Unit]
Description=AT Open WebUI — chat interface for task-frontend router
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=atuser
WorkingDirectory=/opt/at-webui
EnvironmentFile=-/opt/at-webui/.env
ExecStart=/usr/local/bin/open-webui serve --host 0.0.0.0 --port 8080
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
SVCEOF

sudo chown atuser:atuser /etc/systemd/system/at-openwebui.service

log "Enabling and starting at-openwebui..."
sudo systemctl daemon-reload
sudo systemctl enable --now at-openwebui

log "Waiting for Open WebUI on :8080..."
for i in $(seq 1 30); do
  if curl -sf http://127.0.0.1:8080/ >/dev/null 2>&1; then
    log "  Open WebUI ready on http://127.0.0.1:8080"
    break
  fi
  sleep 5
done

log "Done. Open WebUI reachable at: http://192.168.76.95:8080"
log "Configure in Open WebUI: Settings → Connections → OpenAI API Base URL = http://192.168.76.91:3000/v1"
