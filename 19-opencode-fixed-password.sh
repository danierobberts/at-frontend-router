#!/usr/bin/env bash
# 19-opencode-fixed-password.sh
# Run inside: at-ocd-clt (192.168.76.92) VMID 432
# Removes nginx reverse proxy, binds OpenCode to 0.0.0.0:4096,
# sets a static password via OPENCODE_PASSWORD env var.
set -euo pipefail

log() { echo "[at-ocd-clt-fixed-password] $*"; }

# ── 1. Remove nginx ──
log "Removing nginx..."
systemctl stop nginx 2>/dev/null || true
systemctl disable nginx 2>/dev/null || true
apt-get remove -y -qq nginx apache2-utils 2>&1 | tail -3 || true
rm -f /etc/nginx/sites-enabled/opencode
rm -f /etc/nginx/sites-available/opencode
log "Nginx removed."

# ── 2. Configure OpenCode to bind to 0.0.0.0:4096 ──
log "Configuring OpenCode to bind to 0.0.0.0:4096..."
mkdir -p /home/atuser/.config/opencode
cat > /home/atuser/.config/opencode/opencode.json <<'EOF'
{
  "$schema": "https://opencode.ai/config.json",
  "providers": [
    {
      "id": "local-proxy",
      "type": "openai",
      "baseUrl": "http://127.0.0.1:4097/v1",
      "apiKey": "not-needed",
      "models": [
        "at-local-llama",
        "at-free-nvidia",
        "at-free-gemini-flash",
        "at-paid-gemini-flash",
        "at-paid-openrouter"
      ]
    }
  ],
  "defaultModel": "at-local-llama",
  "server": {
    "port": 4096,
    "hostname": "0.0.0.0"
  }
}
EOF
chown -R atuser:atuser /home/atuser/.config/opencode

# ── 3. Set static password via OPENCODE_PASSWORD env var ──
OPENCODE_PASSWORD="${OPENCODE_PASSWORD:-opencode123}"
log "Setting OPENCODE_PASSWORD..."

# Update systemd service to include OPENCODE_PASSWORD
cat > /etc/systemd/system/at-opencode.service <<SVCEOF
[Unit]
Description=AT OpenCode coding agent (model via LiteLLM local-first)
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=atuser
WorkingDirectory=/home/atuser
Environment=HOME=/home/atuser
Environment=OPENCODE_PASSWORD=${OPENCODE_PASSWORD}
ExecStart=/usr/local/bin/opencode serve --port 4096 --hostname 0.0.0.0
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
SVCEOF

log "Restarting OpenCode service..."
systemctl daemon-reload
systemctl restart at-opencode
sleep 5
systemctl is-active at-opencode

log "============================================================"
log "OpenCode is accessible directly on port 4096"
log "URL:   http://192.168.76.92:4096"
log "User:  (leave blank)"
log "Pass:  $OPENCODE_PASSWORD"
log ""
log "Direct API access (no auth needed):"
log "  http://192.168.76.92:4096/v1/chat/completions"
log ""
log "To change password: edit OPENCODE_PASSWORD in"
log "  /etc/systemd/system/at-opencode.service"
log "  then: systemctl daemon-reload && systemctl restart at-opencode"
