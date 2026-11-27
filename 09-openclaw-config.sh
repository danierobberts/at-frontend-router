#!/usr/bin/env bash
# 09-openclaw-config.sh
# Run inside: at-ocl-clt (192.168.76.93)
# Installs OpenClaw, repoints it to LiteLLM (local-first), starts gateway.
set -euo pipefail

log() { echo "[at-ocl-clt] $*"; }

log "Installing Node.js 24..."
curl -fsSL https://deb.nodesource.com/setup_24.x | sudo -E bash -
sudo apt-get install -y nodejs

log "Installing OpenClaw CLI..."
sudo npm install -g openclaw@latest

log "Configuring OpenClaw to use LiteLLM (at-llm-srv:4000)..."
mkdir -p ~/.openclaw
cat > ~/.openclaw/openclaw.json <<'EOF'
{
  "provider": "openai-compatible",
  "base_url": "http://192.168.76.90:4000/v1",
  "api_key": "not-needed",
  "model": "at-local-llama",
  "gateway": {
    "mode": "local",
    "bind": "lan"
  }
}
EOF

log "Creating systemd service at-openclaw..."
sudo tee /etc/systemd/system/at-openclaw.service > /dev/null <<EOF
[Unit]
Description=AT OpenClaw always-on agent (model via LiteLLM local-first)
After=network-online.target at-litellm.service
Wants=network-online.target

[Service]
Type=simple
User=atuser
WorkingDirectory=/home/atuser
Environment=HOME=/home/atuser
ExecStart=/usr/bin/openclaw gateway --port 18789
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF

sudo systemctl daemon-reload
sudo systemctl enable --now at-openclaw

log "Waiting for OpenClaw on :18789..."
for i in $(seq 1 30); do
  if curl -sf http://127.0.0.1:18789/ >/dev/null 2>&1; then
    log "  OpenClaw ready on http://127.0.0.1:18789"
    break
  fi
  sleep 2
done

log "Done. OpenClaw reachable at http://192.168.76.93:18789"
