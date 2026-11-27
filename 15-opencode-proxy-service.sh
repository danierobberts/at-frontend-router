#!/usr/bin/env bash
# 15-opencode-proxy-service.sh
# Run inside: at-ocd-clt (192.168.76.92) VMID 432
# Installs FastAPI/uvicorn/httpx, deploys the OpenCode-side proxy, starts systemd service.
set -euo pipefail

log() { echo "[at-ocd-clt-proxy] $*"; }

log "Installing Python dependencies..."
pip3 install --break-system-packages fastapi uvicorn httpx pydantic python-multipart 2>&1 | tail -3

log "Creating app directory..."
sudo mkdir -p /opt/at-opencode-proxy
# Copy 14-opencode-proxy-main.py into /opt/at-opencode-proxy/main.py before running this script
if [[ ! -f /opt/at-opencode-proxy/main.py ]]; then
  log "WARNING: /opt/at-opencode-proxy/main.py not found. Copy 14-opencode-proxy-main.py there first."
  exit 1
fi
sudo chown -R atuser:atuser /opt/at-opencode-proxy

log "Creating .env with API keys (PLACEHOLDERS - edit before use)..."
sudo tee /opt/at-opencode-proxy/.env > /dev/null <<'EOF'
OPENROUTER_API_KEY=your-openrouter-key-here
NVIDIA_API_KEY=your-nvidia-key-here
GEMINI_API_KEY=
EOF
sudo chown atuser:atuser /opt/at-opencode-proxy/.env
sudo chmod 600 /opt/at-opencode-proxy/.env

log "IMPORTANT: Edit /opt/at-opencode-proxy/.env with your actual API keys:"
log "  - OPENROUTER_API_KEY from https://openrouter.ai/keys"
log "  - NVIDIA_API_KEY from https://build.nvidia.com/settings/api-keys"
log "  - GEMINI_API_KEY from https://aistudio.google.com/app/apikey"

log "Creating systemd service at-opencode-proxy..."
sudo tee /etc/systemd/system/at-opencode-proxy.service > /dev/null <<'SVCEOF'
[Unit]
Description=AT OpenCode Proxy — local model router for OpenCode
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=atuser
WorkingDirectory=/opt/at-opencode-proxy
EnvironmentFile=-/opt/at-opencode-proxy/.env
ExecStart=/usr/bin/python3 -m uvicorn main:app --host 127.0.0.1 --port 4097
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
SVCEOF

sudo chown atuser:atuser /etc/systemd/system/at-opencode-proxy.service

log "Enabling and starting at-opencode-proxy..."
sudo systemctl daemon-reload
sudo systemctl enable --now at-opencode-proxy

log "Waiting for proxy on :4097..."
for i in $(seq 1 30); do
  if curl -sf http://127.0.0.1:4097/health >/dev/null 2>&1; then
    log "  Proxy ready on http://127.0.0.1:4097"
    break
  fi
  sleep 2
done

log "Done. OpenCode should point to: http://127.0.0.1:4097/v1"
