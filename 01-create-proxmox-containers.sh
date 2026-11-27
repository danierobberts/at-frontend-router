#!/usr/bin/env bash
# 01-create-proxmox-containers.sh
# Run on: Proxmox host 192.168.76.10
# Creates all 5 new AT LXC containers. Nothing is reused.
set -euo pipefail

TEMPLATE="local:vztmpl/debian-13-standard_13.6-1_amd64.tar.zst"
STORAGE="Disk2"
GW="192.168.76.1"
DNS="192.168.76.1"
SEARCH="home.local"

log() { echo "[$(date '+%H:%M:%S')] $*"; }

create_lxc() {
  local vmid="$1" hostname="$2" ip="$3" mem="$4" cores="$5" rootfs="$6" tag="$7"
  log "Creating $hostname (VMID $vmid) @ $ip  [tag: $tag]"
  if pct status "$vmid" >/dev/null 2>&1; then
    log "  VMID $vmid already exists — skipping (all-new build, delete manually if you want to recreate)"
    return 0
  fi
  pct create "$vmid" "$TEMPLATE" \
    --hostname "$hostname" \
    --storage "$STORAGE" \
    --rootfs "${STORAGE}:${rootfs}" \
    --memory "$mem" \
    --cores "$cores" \
    --net0 "name=eth0,bridge=vmbr0,ip=${ip}/24,gw=${GW}" \
    --nameserver "$DNS" \
    --searchdomain "$SEARCH" \
    --onboot 1 \
    --unprivileged 1 \
    --start 1
  pct set "$vmid" -tags "ai-tools,${tag}" >/dev/null 2>&1 || true
  log "  Created $hostname — VMID $vmid, IP $ip, tag ai-tools,${tag}"
  sleep 2
}

# 430 — LiteLLM Proxy (model gateway)
create_lxc 430 at-llm-srv 192.168.76.90 2048 2 16 llm-router
# 431 — Task-frontend (Option B router)
create_lxc 431 at-fnd-srv 192.168.76.91 2048 2 16 frontend
# 432 — OpenCode coding agent
create_lxc 432 at-ocd-clt 192.168.76.92 4096 2 32 coding
# 433 — OpenClaw always-on agent
create_lxc 433 at-ocl-clt 192.168.76.93 4096 2 20 monitoring
# 434 — Hermes general agent
create_lxc 434 at-her-clt 192.168.76.94 4096 2 32 general

log "All 5 AT containers created."
log "Next: run 02-bootstrap-common.sh inside each container, then per-container setup."
