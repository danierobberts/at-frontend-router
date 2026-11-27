#!/usr/bin/env bash
# 08-opencode-config.sh
# Run inside: at-ocd-clt (192.168.76.92)
# Installs OpenCode, repoints it to LiteLLM (local-first), starts server.
set -euo pipefail

log() { echo "[at-ocd-clt] $*"; }

log "Installing Node.js 24..."
curl -fsSL https://deb.nodesource.com/setup_24.x | sudo -E bash -
sudo apt-get install -y nodejs

log "Installing OpenCode CLI..."
sudo npm install -g @opencode/opencode

log "Configuring OpenCode to use LiteLLM (at-llm-srv:4000)..."
mkdir -p ~/.config/opencode
cat > ~/.config/opencode/opencode.json <<'EOF'
{
  "$schema": "https://opencode.ai/config.json",
  "model": {
    "provider": "openai",
    "base_url": "http://192.168.76.90:4000/v1",
    "api_key": "not-needed",
    "model": "at-local-llama"
  },
  "server": {
    "port": 4096,
    "hostname": "0.0.0.0"
  }
}
EOF

log "Creating systemd service at-opencode..."
sudo tee /etc/systemd/system/at-opencode.service > /dev/null <<EOF
[Unit]
Description=AT OpenCode coding agent (model via LiteLLM local-first)
After=network-online.target at-litellm.service
Wants=network-online.target

[Service]
Type=simple
User=atuser
WorkingDirectory=/home/atuser
Environment=HOME=/home/atuser
ExecStart=/usr/bin/opencode server --port 4096 --host 0.0.0.0
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF

sudo systemctl daemon-reload
sudo systemctl enable --now at-opencode

log "Waiting for OpenCode on :4096..."
for i in $(seq 1 30); do
  if curl -sf http://127.0.0.1:4096/ >/dev/null 2>&1; then
    log "  OpenCode ready on http://127.0.0.1:4096"
    break
  fi
  sleep 2
done

log "Done. OpenCode reachable at http://192.168.76.92:4096"
