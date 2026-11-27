#!/usr/bin/env bash
# 07-task-frontend-service.sh
# Run inside: at-fnd-srv (192.168.76.91)
# Installs FastAPI/uvicorn/httpx, deploys main.py, starts systemd service.
set -euo pipefail

log() { echo "[at-fnd-srv] $*"; }

log "Installing Python dependencies..."
pip3 install fastapi uvicorn httpx pydantic python-multipart

log "Creating app directory..."
sudo mkdir -p /opt/at-fnd
# Copy 06-task-frontend-main.py into /opt/at-fnd/main.py before running this script
if [[ ! -f /opt/at-fnd/main.py ]]; then
  log "WARNING: /opt/at-fnd/main.py not found. Copy 06-task-frontend-main.py there first."
  exit 1
fi
sudo chown -R atuser:atuser /opt/at-fnd

log "Creating systemd service at-frontend..."
sudo tee /etc/systemd/system/at-frontend.service > /dev/null <<'EOF'
[Unit]
Description=AT Task Frontend Router — Option B single chat entry
After=network-online.target at-litellm.service
Wants=network-online.target

[Service]
Type=simple
User=atuser
WorkingDirectory=/opt/at-fnd
ExecStart=/usr/bin/python3 -m uvicorn main:app --host 0.0.0.0 --port 3000
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF

log "Enabling and starting at-frontend..."
sudo systemctl daemon-reload
sudo systemctl enable --now at-frontend

log "Waiting for frontend on :3000..."
for i in $(seq 1 30); do
  if curl -sf http://127.0.0.1:3000/health >/dev/null 2>&1; then
    log "  Frontend ready on http://127.0.0.1:3000"
    break
  fi
  sleep 2
done

log "Health check:"
curl -s http://127.0.0.1:3000/health || true

log "Done. Single chat endpoint: http://192.168.76.91:3000/chat"
