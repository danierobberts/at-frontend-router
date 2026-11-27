#!/usr/bin/env bash
# 18-opencode-fixed-auth.sh
# Run inside: at-ocd-clt (192.168.76.92) VMID 432
# Sets up nginx with basic auth in front of OpenCode so you have a fixed password.
# OpenCode keeps listening on 0.0.0.0:4096; nginx listens on 0.0.0.0:8443 with auth.
set -euo pipefail

log() { echo "[at-ocd-clt-fixed-auth] $*"; }

# ── 1. Install nginx ──
log "Installing nginx..."
apt-get update -qq
apt-get install -y -qq nginx apache2-utils 2>&1 | tail -3

# ── 2. Set up fixed username/password ──
WEB_USER="${OPENCODE_WEB_USER:-opencode}"
WEB_PASS="${OPENCODE_WEB_PASS:-opencode123}"

log "Creating htpasswd file for user: $WEB_USER"
htpasswd -cb /etc/nginx/.htpasswd "$WEB_USER" "$WEB_PASS"

# ── 3. Configure nginx on port 8443 ──
log "Creating nginx config..."
cat > /etc/nginx/sites-available/opencode <<'EOF'
server {
    listen 0.0.0.0:8443;
    server_name _;

    location / {
        auth_basic "OpenCode";
        auth_basic_user_file /etc/nginx/.htpasswd;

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
log "OpenCode web UI is now behind nginx basic auth"
log "URL:  http://192.168.76.92:8443"
log "User: $WEB_USER"
log "Pass: $WEB_PASS"
log "============================================================"
log "To change password: htpasswd -cb /etc/nginx/.htpasswd opencode <newpass>"
log "Then: systemctl restart nginx"
log ""
log "Direct API access (no auth needed): http://192.168.76.92:4096/v1/chat/completions"
