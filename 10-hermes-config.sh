#!/usr/bin/env bash
# 10-hermes-config.sh
# Run inside: at-her-clt (192.168.76.94)
# Installs Hermes, repoints it to LiteLLM (local-first), starts gateway.
set -euo pipefail

log() { echo "[at-her-clt] $*"; }

log "Installing Hermes agent..."
pip3 install hermes-agent  # or build from source if preferred

log "Configuring Hermes to use LiteLLM (at-llm-srv:4000)..."
mkdir -p ~/.hermes
cat > ~/.hermes/config.yaml <<'EOF'
model:
  default: at-local-llama
  custom:
    base_url: http://192.168.76.90:4000/v1
  provider: custom
  base_url: http://192.168.76.90:4000/v1
plugins:
  enabled: []
  disabled: []
_config_version: 52
agent:
  max_turns: 150
gateway:
  service_install_choice: install
telemetry:
  shared_metrics:
    enabled: false
    send: false
onboarding:
  seen:
    tool_progress_prompt: true
EOF

log "Creating systemd service at-hermes..."
sudo tee /etc/systemd/system/at-hermes.service > /dev/null <<EOF
[Unit]
Description=AT Hermes general agent (model via LiteLLM local-first)
After=network-online.target at-litellm.service
Wants=network-online.target

[Service]
Type=simple
User=atuser
WorkingDirectory=/home/atuser
Environment=HOME=/home/atuser HERMES_HOME=/home/atuser/.hermes
ExecStart=/usr/local/bin/hermes gateway run
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF

sudo systemctl daemon-reload
sudo systemctl enable --now at-hermes

log "Done. Hermes reachable via its gateway (check Hermes logs for bound port)."
