#!/usr/bin/env bash

set -euo pipefail

CONFIG_FILE="/opt/asa-node/nfs/client.mount.conf"
FSTAB_FILE="/etc/fstab"
refresh_existing=false
if [[ $# == 1 && "$1" == --refresh-existing ]]; then
  refresh_existing=true
elif (($# != 0)); then
  exit 1
fi

if [ "${EUID}" -ne 0 ]; then
  echo "This script must be run as root." >&2
  exit 1
fi

if [ ! -f "${CONFIG_FILE}" ]; then
  if "$refresh_existing"; then exit 0; fi
  echo "NFS client config is missing at ${CONFIG_FILE}." >&2
  exit 1
fi

CONFIG_LINE="$(grep -Ev '^[[:space:]]*($|#)' "${CONFIG_FILE}" | head -n 1 || true)"
if [ -z "${CONFIG_LINE}" ]; then
  if "$refresh_existing"; then exit 0; fi
  echo "NFS client config does not contain a valid fstab line." >&2
  exit 1
fi

CONFIG_LINE="$(printf '%s\n' "${CONFIG_LINE}" | awk '
{
  if (NF < 4) {
    print
    next
  }

  option_count = split($4, options, ",")
  filtered = ""
  for (option_index = 1; option_index <= option_count; option_index++) {
    option = options[option_index]
    if (option == "auto" || option == "noauto" || option == "x-systemd.automount" ||
        option == "x-systemd.requires=wg-quick@wg0.service") {
      continue
    }

    filtered = filtered option ","
  }

  $4 = filtered "noauto"
  print
}')"

read -r SHARE_PATH MOUNT_PATH FILESYSTEM _ <<< "$CONFIG_LINE"
if [[ "$SHARE_PATH" != *:/* || "$MOUNT_PATH" != /* || ! "$FILESYSTEM" =~ ^nfs4?$ ]]; then
  if "$refresh_existing"; then exit 0; fi
  echo "NFS client config must specify an NFS share and an absolute mount path." >&2
  exit 1
fi

if "$refresh_existing"; then
  if ! findmnt --fstab --tab-file "$FSTAB_FILE" --noheadings --source "$SHARE_PATH" --mountpoint "$MOUNT_PATH" \
      --types nfs,nfs4 >/dev/null; then
    exit 0
  fi
else
  mkdir -p "${MOUNT_PATH}"
fi

TEMP_FILE="$(mktemp)"
trap 'rm -f -- "$TEMP_FILE"' EXIT
export CONFIG_LINE

awk -v mount_path="${MOUNT_PATH}" -v share_path="${SHARE_PATH}" -v refresh_existing="${refresh_existing}" '
BEGIN { replaced = 0 }
{
  if ($0 ~ /^[[:space:]]*#/ || $0 ~ /^[[:space:]]*$/) {
    print
    next
  }

  line = $0
  gsub(/^[[:space:]]+/, "", line)
  field_count = split(line, parts, /[[:space:]]+/)
  if (field_count >= 3 && parts[2] == mount_path &&
      (refresh_existing == "false" || (parts[1] == share_path && parts[3] ~ /^nfs4?$/))) {
    if (!replaced) {
      print ENVIRON["CONFIG_LINE"]
      replaced = 1
    }
    next
  }

  print
}
END {
  if (!replaced && refresh_existing == "false") {
    print ENVIRON["CONFIG_LINE"]
  }
}
' "${FSTAB_FILE}" > "${TEMP_FILE}"

if ! cmp -s "${TEMP_FILE}" "${FSTAB_FILE}"; then
  install -m 0644 "${TEMP_FILE}" "${FSTAB_FILE}"
fi

if "$refresh_existing"; then exit 0; fi

systemctl daemon-reload
systemctl enable asa-cluster-mount.timer
systemctl restart asa-cluster-mount.timer
systemctl start asa-cluster-mount.service || true

echo "Updated /etc/fstab for ${MOUNT_PATH}."
