#!/usr/bin/env bash
# 16-opencode-repoint.sh
# Run inside: at-ocd-clt (192.168.76.92) VMID 432
# Repoint OpenCode to use the local proxy at 127.0.0.1:4097 instead of the external LiteLLM.
set -euo pipefail

log() { echo "[at-ocd-clt-repoint] $*"; }

log "Stopping OpenCode service..."
sudo systemctl stop at-opencode 2>/dev/null || true

log "Updating OpenCode config to point at local proxy..."
mkdir -p /home/atuser/.config/opencode
cat > /home/atuser/.config/opencode/opencode.json <<'EOF'
{
  "$schema": "https://opencode.ai/config.json",
  "model": {
    "provider": "openai",
    "base_url": "http://127.0.0.1:4097/v1",
    "api_key": "not-needed",
    "model": "at-local-llama"
  },
  "server": {
    "port": 4096,
    "hostname": "0.0.0.0"
  }
}
EOF
chown -R atuser:atuser /home/atuser/.config/opencode

log "Restarting OpenCode service..."
sudo systemctl start at-opencode
sleep 3
sudo systemctl is-active at-opencode

log "Done. OpenCode now routes through local proxy at http://127.0.0.1:4097/v1"
log "Test: curl -X POST http://127.0.0.1:4097/v1/chat/completions -d '{\"model\":\"at-local-llama\",\"messages\":[{\"role\":\"user\",\"content\":\"hi\"}]}'"
