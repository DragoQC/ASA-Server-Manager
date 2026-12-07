#!/usr/bin/env bash

set -euo pipefail

if [ "${EUID}" -ne 0 ]; then
  echo "This script must be run as root." >&2
  exit 1
fi

if [[ "${1:-}" == --link-wireguard && $# == 1 ]]; then
  config="/opt/asa-node/vpn/wg0.conf"
  system_config="/etc/wireguard/wg0.conf"
  if [[ ! -s "$config" ]]; then
    echo "No saved WireGuard config. Apply the VPN invite from Controller first." >&2
    exit 1
  fi
  if [[ "$(readlink -- "$system_config" || true)" != "$config" ]]; then
    if [[ -e "$system_config" || -L "$system_config" ]]; then
      echo "${system_config} already exists. Move it before using ASA Server Manager's WireGuard configuration." >&2
      exit 1
    fi
    if [[ ! -d /etc/wireguard ]]; then
      install -d -m 0700 -- /etc/wireguard
    fi
    ln -sT -- "$config" "$system_config"
  fi
  exit 0
fi
[[ $# == 0 ]] || exit 1

export DEBIAN_FRONTEND=noninteractive

apt-get update
apt-get install -y \
  wireguard \
  wireguard-tools \
  rpcbind \
  nfs-common

dpkg --configure -a
apt-get install -f -y

systemctl enable --now rpcbind.service
systemctl reset-failed rpc-statd.service || true
systemctl restart rpc-statd.service

if ! systemctl --quiet is-active rpcbind.service; then
  echo "rpcbind failed to start after installing cluster client tools." >&2
  exit 1
fi

if ! systemctl --quiet is-active rpc-statd.service; then
  echo "rpc-statd failed to start after installing cluster client tools." >&2
  exit 1
fi

echo "Installed cluster client tools. This node is ready for WireGuard and NFS configuration."
