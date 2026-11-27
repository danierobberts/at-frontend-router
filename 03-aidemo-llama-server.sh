#!/usr/bin/env bash
# 03-aidemo-llama-server.sh
# Run on: aidemo PC 192.168.76.104 (bare metal, RTX 4000 Ada CUDA)
# Installs llama-server CUDA build + Qwen2.5-Coder-14B GGUF, starts as systemd service.
# Nothing reused — fresh install.
set -euo pipefail

LOG=/tmp/at-llama-server-install.log
log() { echo "[$(date '+%H:%M:%S')] $*" | tee -a "$LOG"; }

INSTALL_DIR="/opt/at-llama-server"
MODEL_FILE="qwen2.5-coder-14b-instruct-q4_k_m.gguf"
LLAMA_VER="12651"

log "Install directory: $INSTALL_DIR"
sudo mkdir -p "$INSTALL_DIR"

log "Downloading llama-server CUDA build ($LLAMA_VER, ubuntu-cuda-12.8-x64)..."
cd /tmp
MAIN_ASSET="llama-b${LLAMA_VER}-bin-ubuntu-cuda-12.8-x64.tar.gz"
CUDART_ASSET="cudart-${MAIN_ASSET}"

if [[ ! -f "/tmp/${MAIN_ASSET}" ]]; then
  wget -q "https://github.com/ggml-org/llama.cpp/releases/download/b${LLAMA_VER}/${MAIN_ASSET}" -O "/tmp/${MAIN_ASSET}"
fi
log "  Extracting main build..."
sudo tar xzf "/tmp/${MAIN_ASSET}" -C "$INSTALL_DIR" --strip-components=1

if [[ ! -f "/tmp/${CUDART_ASSET}" ]]; then
  wget -q "https://github.com/ggml-org/llama.cpp/releases/download/b${LLAMA_VER}/${CUDART_ASSET}" -O "/tmp/${CUDART_ASSET}"
fi
log "  Extracting cudart..."
sudo tar xzf "/tmp/${CUDART_ASSET}" -C "$INSTALL_DIR" --strip-components=1 2>/dev/null || log "  cudart not separate (may be bundled)"

sudo chmod +x "$INSTALL_DIR/llama-server"
log "  llama-server ready: $INSTALL_DIR/llama-server"

log "Downloading Qwen2.5-Coder-14B GGUF (Q4_K_M, ~9GB)..."
if [[ ! -f "$INSTALL_DIR/$MODEL_FILE" ]]; then
  wget -q "https://huggingface.co/Qwen/Qwen2.5-Coder-14B-Instruct-GGUF/resolve/main/${MODEL_FILE}" -O "$INSTALL_DIR/$MODEL_FILE"
fi
log "  Model ready: $INSTALL_DIR/$MODEL_FILE"

log "Creating systemd service at-llama-server..."
sudo tee /etc/systemd/system/at-llama-server.service > /dev/null <<EOF
[Unit]
Description=AT llama-server — local LLM inference (aidemo RTX 4000 Ada)
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=danier
WorkingDirectory=$INSTALL_DIR
ExecStart=$INSTALL_DIR/llama-server \\
  -m $INSTALL_DIR/$MODEL_FILE \\
  -c 8192 \\
  --host 0.0.0.0 \\
  --port 8080 \\
  --gpu-layers 33 \\
  --parallel 4\
Restart=always
RestartSec=5
Environment=LLAMA_LOG_LEVEL=1

[Install]
WantedBy=multi-user.target
EOF

log "Enabling and starting at-llama-server..."
sudo systemctl daemon-reload
sudo systemctl enable --now at-llama-server

log "Waiting for llama-server on :8080..."
for i in $(seq 1 60); do
  if curl -sf http://127.0.0.1:8080/v1/models >/dev/null 2>&1; then
    log "  llama-server ready on http://127.0.0.1:8080/v1"
    break
  fi
  sleep 5
done

log "Verifying models endpoint:"
curl -s http://127.0.0.1:8080/v1/models | head -20 || true

log "Done. llama-server reachable from Proxmox at: http://192.168.76.104:8080/v1"
