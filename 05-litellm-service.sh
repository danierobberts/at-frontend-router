#!/usr/bin/env bash
# 05-litellm-service.sh
# Run inside: at-llm-srv (192.168.76.90)
# Installs LiteLLM, deploys config, starts systemd service.
set -euo pipefail

log() { echo "[at-llm-srv] $*"; }

log "Installing LiteLLM..."
pip3 install litellm

log "Creating config directory..."
sudo mkdir -p /opt/at-llm
# Copy 04-litellm-config.yaml into /opt/at-llm/config.yaml before running this script
if [[ ! -f /opt/at-llm/config.yaml ]]; then
  log "WARNING: /opt/at-llm/config.yaml not found. Copy 04-litellm-config.yaml there first."
  exit 1
fi
sudo chown -R atuser:atuser /opt/at-llm

log "Creating systemd service at-litellm..."
sudo tee /etc/systemd/system/at-litellm.service > /dev/null <<'EOF'
[Unit]
Description=AT LiteLLM Proxy — model gateway (local-first, paid fallback capped at $6/day)
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=atuser
WorkingDirectory=/opt/at-llm
EnvironmentFile=-/opt/at-llm/.env
ExecStart=/usr/local/bin/litellm --config /opt/at-llm/config.yaml --port 4000 --host 0.0.0.0
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF

log "Creating .env template (fill in your keys)..."
sudo tee /opt/at-llm/.env > /dev/null <<'EOF'
OPENROUTER_API_KEY=your-openrouter-key-here
NVIDIA_API_KEY=your-nvidia-key-here
EOF
sudo chown atuser:atuser /opt/at-llm/.env
sudo chmod 600 /opt/at-llm/.env

log "Enabling and starting at-litellm..."
sudo systemctl daemon-reload
sudo systemctl enable --now at-litellm

log "Waiting for LiteLLM to become ready on :4000..."
for i in $(seq 1 30); do
  if curl -sf http://127.0.0.1:4000/v1/models >/dev/null 2>&1; then
    log "  LiteLLM ready on http://127.0.0.1:4000/v1"
    break
  fi
  sleep 2
done

log "Verifying models:"
curl -s http://127.0.0.1:4000/v1/models | head -30 || true

log "Done. Other containers reach LiteLLM at: http://192.168.76.90:4000/v1"
