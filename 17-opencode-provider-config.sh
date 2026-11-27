#!/usr/bin/env bash
# 17-opencode-provider-config.sh
# Run inside: at-ocd-clt (192.168.76.92) VMID 432
# Update OpenCode config to use providers array format for v2 settings page.
set -euo pipefail

log() { echo "[at-ocd-clt-provider-config] $*"; }

log "Stopping OpenCode service..."
sudo systemctl stop at-opencode 2>/dev/null || true

log "Updating OpenCode config with providers array..."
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

log "Restarting OpenCode service..."
sudo systemctl start at-opencode
sleep 3
sudo systemctl is-active at-opencode

log "Done. OpenCode providers should now appear in settings."
log "Test: curl -X POST http://127.0.0.1:4096/v1/chat/completions -d '{\"model\":\"at-local-llama\",\"messages\":[{\"role\":\"user\",\"content\":\"hi\"}]}'"
