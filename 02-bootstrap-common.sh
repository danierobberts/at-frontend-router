#!/usr/bin/env bash
# 02-bootstrap-common.sh
# Run inside: every new AT LXC container (430-434)
# Common OS setup. Nothing reused.
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive

log() { echo "[$(hostname)] $*"; }

log "Updating package index..."
apt-get update -qq

log "Installing base packages..."
apt-get install -y -qq \
  curl ca-certificates gnupg sudo \
  python3 python3-pip python3-venv \
  git vim htop net-tools iproute2

log "Creating atuser (non-root app user)..."
if ! id -u atuser >/dev/null 2>&1; then
  useradd -m -s /bin/bash atuser
  echo "atuser ALL=(ALL) NOPASSWD:ALL" > /etc/sudoers.d/atuser
  chmod 440 /etc/sudoers.d/atuser
  log "  atuser created"
else
  log "  atuser already exists"
fi

log "Common bootstrap complete for $(hostname)."
