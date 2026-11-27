#!/usr/bin/env bash
# 18-opencode-fixed-auth.sh
# Run inside: at-ocd-clt (192.168.76.92) VMID 432
# Sets up nginx as a reverse proxy in front of OpenCode.
# OpenCode generates a random password on each restart — check journalctl for current password.
set -euo pipefail

log() { echo "[at-ocd-clt-fixed-auth] $*"; }

log "Installing nginx..."
apt-get update -qq
apt-get install -y -qq nginx 2>&1 | tail -3

log "Creating nginx config..."
cat > /etc/nginx/sites-available/opencode <<'EOF'
server {
    listen 0.0.0.0:8443;
    server_name _;

    # Pure reverse proxy — OpenCode handles its own authentication
    location / {
        proxy_pass http://127.0.0.1:4096;
        proxy_http_version 1.1;
        proxy_set_header Upgrade $http_upgrade;
        proxy_set_header Connection "upgrade";
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
        proxy_read_timeout 300s;
        proxy_connect_timeout 75s;
    }
}
EOF

ln -sf /etc/nginx/sites-available/opencode /etc/nginx/sites-enabled/opencode
rm -f /etc/nginx/sites-enabled/default

nginx -t 2>&1
systemctl restart nginx
systemctl enable nginx

log "============================================================"
log "OpenCode web UI is accessible via nginx reverse proxy"
log "URL:  http://192.168.76.92:8443"
log ""
log "OpenCode generates a random password on each restart."
log "Get the current password with:"
log "  ssh root@192.168.76.10 'pct exec 432 -- bash -c \"journalctl -u at-opencode --no-pager -n 5 | grep \\\"server password\\\"\"'"
log ""
log "Direct API access (no auth needed): http://192.168.76.92:4096/v1/chat/completions"
