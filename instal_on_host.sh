#!/usr/bin/env bash

set -euo pipefail
shopt -s inherit_errexit
export LC_ALL=C

readonly GIB=$((1024 * 1024 * 1024))
# Public Steam build 27074209 (2026-12-02): server depot plus Windows redistributables.
readonly SERVER_BYTES=12316809867
readonly SERVER_GIB=$(((SERVER_BYTES + GIB - 1) / GIB))
readonly SYSTEM_GIB=8
readonly SAVE_GIB=8
readonly CONTROLLER_GIB=12
readonly IMAGE_GIB=3
readonly IMAGE_NAME="debian-13-genericcloud-amd64.qcow2"
readonly IMAGE_URL="https://cloud.debian.org/images/cloud/trixie/latest"
readonly GUEST_STATE="/var/lib/asa-bootstrap"
readonly GUEST_LOG="/var/log/asa-provision.log"

fail() {
  printf 'Error: %s\n' "$*" >&2
  exit 1
}

dialog() {
  whiptail --backtitle "ASA Server Manager | Proxmox VE" "$@" 3>&1 1>&2 2>&3
}

ipv4_address() {
  perl -MSocket=AF_INET,inet_pton -e 'exit !defined inet_pton(AF_INET, $ARGV[0]);' -- "$1"
}

number_input() {
  local title="$1" min="$2" max="$3" value="$4"
  while :; do
    value="$(dialog --title "$title" --inputbox "Enter a whole number from ${min} to ${max}." 9 76 "$value")" ||
      return 1
    if [[ "$value" =~ ^(0|[1-9][0-9]{0,8})$ ]] && ((value >= min && value <= max)); then
      printf '%s\n' "$value"
      return
    fi
    dialog --msgbox "Enter a number from ${min} to ${max}." 8 76
  done
}

storage_inventory() {
  pvesh get "/nodes/${pve_node}/storage" --content "$1" --enabled 1 --format 1 --output-format json |
    ASA_STORAGE_CONTENT="$1" perl -MJSON::PP -0777 -ne '
      my $content = $ENV{ASA_STORAGE_CONTENT};
      for my $store (@{decode_json($_)}) {
        next unless $store->{active} && !$store->{select_existing};
        next if $store->{type} =~ /^(iscsi|iscsidirect|nvmeof)$/;
        next unless grep { $_ eq $content } split /,/, ($store->{content} // "");
        print join("\t", @$store{qw(storage type avail)}), "\n";
      }
    '
}

cleanup() {
  local status=$?
  if [[ -n "${work_dir:-}" ]]; then
    rm -rf -- "$work_dir"
  fi
  if ((status == 0)); then
    return
  fi
  if [[ -n "${created_vm:-}" ]]; then
    printf '\nProvisioning stopped during %s. VM %s was kept for inspection.\n' "$stage" "$vmid" >&2
    if [[ -n "${started_vm:-}" ]]; then
      printf 'Check the VM console and %s inside the guest.\n' "$GUEST_LOG" >&2
    fi
  else
    if [[ -n "${seed_path:-}" ]]; then
      rm -f -- "$seed_path"
    fi
    printf '\nProvisioning stopped during %s. No VM was created.\n' "$stage" >&2
  fi
}

cache_image() (
  local iso_dir="$1" cache_dir="$1/.asa-server-manager"
  local image="${cache_dir}/${IMAGE_NAME}" checksum="${cache_dir}/${IMAGE_NAME}.sha512"
  local cache_lock download_dir hash

  mkdir -p -- "$cache_dir" || fail "Cannot create the Debian image cache at ${cache_dir}."
  exec {cache_lock}<>"$cache_dir/image.lock" || fail "Cannot open the lock for ${cache_dir}."
  flock -x "$cache_lock" || fail "Cannot lock the Debian image cache."

  if [[ -f "$image" && -f "$checksum" ]] &&
     (cd -- "$cache_dir" && sha512sum --check --status "$(basename -- "$checksum")"); then
    printf 'Using cached Debian 13 image.\n' >&2
    printf '%s\n' "$image"
    return
  fi

  download_dir="$(mktemp -d "${cache_dir}/download.XXXXXXXX")"
  trap 'rm -rf -- "$download_dir"' EXIT
  curl -fsSL --retry 3 "$IMAGE_URL/SHA512SUMS" -o "$download_dir/SHA512SUMS"
  hash="$(awk -v image="$IMAGE_NAME" '$2 == image || $2 == "*" image {print $1; exit}' "$download_dir/SHA512SUMS")"
  [[ "$hash" =~ ^[[:xdigit:]]{128}$ ]] || fail "Debian did not publish a checksum for ${IMAGE_NAME}."
  printf '%s  %s\n' "$hash" "$IMAGE_NAME" > "$download_dir/checksum"
  if [[ -f "$iso_dir/$IMAGE_NAME" ]] &&
     (cd -- "$iso_dir" && sha512sum --check --status "$download_dir/checksum"); then
    printf 'Using the existing Debian 13 cloud image in %s.\n' "$iso_dir" >&2
    printf '%s\n' "$iso_dir/$IMAGE_NAME"
    return
  fi

  printf 'Downloading Debian 13 cloud image to %s.\n' "$cache_dir" >&2
  curl -fL --retry 3 "$IMAGE_URL/$IMAGE_NAME" -o "$download_dir/$IMAGE_NAME"
  (cd -- "$download_dir" && sha512sum --check --status checksum) ||
    fail "Debian image checksum mismatch. Run the wizard again to retry the download."
  mv -f -- "$download_dir/$IMAGE_NAME" "$image"
  mv -f -- "$download_dir/checksum" "$checksum"
  printf '%s\n' "$image"
)

write_guest_bootstrap() {
  printf 'repo_url=%q\nbranch=%q\nrole=%q\nport=%q\n' "$repo_url" "$branch" "$role" "$port"
  cat <<'GUEST_SCRIPT'
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
state=/var/lib/asa-bootstrap
exec > >(tee -a /var/log/asa-provision.log) 2>&1
rm -f -- "$state/exit-code"
trap 'status=$?; printf "%s\n" "$status" > "$state/exit-code.tmp"; mv "$state/exit-code.tmp" "$state/exit-code"' EXIT

apt-get -o Acquire::Retries=3 update
apt-get -o Acquire::Retries=3 install -y ca-certificates curl git qemu-guest-agent
systemctl start qemu-guest-agent.service

checkout="$(mktemp -d)"
trap 'status=$?; rm -rf -- "$checkout"; printf "%s\n" "$status" > "$state/exit-code.tmp"; mv "$state/exit-code.tmp" "$state/exit-code"' EXIT
git clone --quiet --branch "$branch" -- "$repo_url" "$checkout"
REPO_URL="$repo_url" REPO_BRANCH="$branch" bash "$checkout/install.sh" "$role" --verbose

for ((attempt = 0; attempt < 30; attempt++)); do
  if curl -fsS --max-time 3 "http://127.0.0.1:${port}/" >/dev/null; then
    exit 0
  fi
  sleep 2
done
printf 'The web panel did not answer on port %s.\n' "$port"
exit 1
GUEST_SCRIPT
}

guest_output() {
  local response
  response="$(qm guest exec "$vmid" --timeout 5 -- "$@" 2>/dev/null)" || return
  perl -MJSON::PP -0777 -ne '
    my $result = decode_json($_);
    exit 1 unless $result->{exited} && ($result->{exitcode} // 1) == 0;
    print $result->{"out-data"} // "";
  ' <<< "$response"
}

if [[ "${1:-}" == --help || "${1:-}" == -h ]]; then
  printf 'Usage: bash instal_on_host.sh\nRun as root in an interactive Proxmox VE node shell.\n'
  exit 0
fi
[[ $# == 0 ]] || fail "Unknown argument: $1"
[[ $EUID == 0 ]] || fail "Run this script as root on the Proxmox VE host."
[[ -t 0 && -t 1 ]] || fail "Open an interactive Proxmox VE shell (use SSH with a TTY if remote)."
[[ "$(uname -m)" == x86_64 ]] || fail "This wizard requires an amd64 Proxmox host."
for command in qm pvesh pvesm whiptail curl genisoimage flock perl; do
  command -v "$command" >/dev/null || fail "Required command not found: ${command}"
done
pve_node="$(hostname -s)"

role="$(dialog --title 'Install role' --menu 'What should this Debian 13 VM run?' 13 76 2 \
  node 'Node: run one ARK: Survival Ascended server' \
  controller 'Controller: manage Nodes from one panel')" || exit 0

if [[ "$role" == node ]]; then
  recommended=$((SYSTEM_GIB + SERVER_GIB + SERVER_GIB + SAVE_GIB))
  disk_note="Official maps share about ${SERVER_GIB} GiB of server files. Allow space for Debian, tools, updates, and growing saves."
  cores=4
  memory=16384
  port=8000
else
  recommended=$CONTROLLER_GIB
  disk_note='Debian, Controller, updates, and data. No ARK game files.'
  cores=2
  memory=2048
  port=8010
fi

inventory="$(storage_inventory images)"
storage_options=()
declare -A free_gib=()
while IFS=$'\t' read -r name type available; do
  [[ -n "$name" && "$available" =~ ^[0-9]+$ ]] || continue
  free_gib[$name]=$((available / GIB))
  description="${type}: ${free_gib[$name]} GiB free"
  ((free_gib[$name] >= IMAGE_GIB)) || description+=' (Debian image will not fit)'
  storage_options+=("$name" "$description")
done <<< "$inventory"
((${#storage_options[@]} > 0)) || fail "No active storage on ${pve_node} can allocate VM disks."

while :; do
  storage="$(dialog --title 'VM disk storage' --menu \
    "Choose where to put the VM disk. Recommended: ${recommended} GiB." 18 76 9 "${storage_options[@]}")" || exit 0
  if ((free_gib[$storage] >= IMAGE_GIB)); then
    break
  fi
  dialog --msgbox "The ${IMAGE_GIB} GiB Debian image will not fit on ${storage}. Choose another storage or cancel." 9 76
done

default_disk=$recommended
((default_disk <= free_gib[$storage])) || default_disk=${free_gib[$storage]}
while :; do
  disk="$(dialog --title 'VM disk size' --inputbox \
    "${disk_note}\n\nRecommended ${recommended} GiB. Available on ${storage}: ${free_gib[$storage]} GiB.\nDebian image: ${IMAGE_GIB} GiB. Enter a whole number of GiB:" \
    13 76 "$default_disk")" || exit 0
  if [[ "$disk" =~ ^[1-9][0-9]{0,5}$ ]] && ((disk >= IMAGE_GIB && disk <= free_gib[$storage])); then
    break
  fi
  dialog --msgbox "Enter ${IMAGE_GIB} to ${free_gib[$storage]} GiB." 8 76
done

network="$(pvesh get "/nodes/${pve_node}/network" --output-format json)"
bridge_names="$(perl -MJSON::PP -0777 -ne '
  for my $iface (@{decode_json($_)}) {
    print "$iface->{iface}\n" if $iface->{active} && $iface->{type} =~ /^(bridge|OVSBridge)$/;
  }
' <<< "$network")"
bridge_options=()
while IFS= read -r name; do
  [[ -n "$name" ]] && bridge_options+=("$name" 'Network bridge')
done <<< "$bridge_names"
((${#bridge_options[@]} > 0)) || fail "No active Proxmox network bridge was found."
bridge="$(dialog --title 'VM network' --menu 'Choose a bridge with internet access.' 15 76 6 \
  "${bridge_options[@]}")" || exit 0

iso_inventory="$(storage_inventory iso)"
iso_storage="$(awk -F '\t' 'NR == 1 { first = $1 } $1 == "local" { local_store = $1 }
  END {print local_store ? local_store : first}' <<< "$iso_inventory")"
[[ -n "$iso_storage" ]] || fail "Enable ISO content on a Proxmox storage for the guest's cloud-init media."

branch="${REPO_BRANCH:-main}"
repo_url="${REPO_URL:-https://github.com/DragoQC/ASA-Server-Manager.git}"
[[ "$repo_url" =~ ^https://[a-zA-Z0-9.-]+(:[0-9]+)?/[^[:space:]?#]+$ ]] ||
  fail "Use REPO_URL with an HTTPS Git URL reachable by the guest without credentials."

vmid="$(pvesh get /cluster/nextid)"
[[ "$vmid" =~ ^[1-9][0-9]{2,8}$ ]] || fail "Proxmox did not return a valid VM ID."
vm_name="asa-${role}-${vmid}"
network_mode=dhcp
vlan=0
if dialog --title 'VM settings' --yes-button Advanced --no-button Defaults --defaultno --yesno \
  "Use ${cores} vCPU, $((memory / 1024)) GiB RAM, automatic VM ID, and DHCP?\nChoose Advanced to customize them." 10 76; then
  vmid="$(number_input 'VM ID' 100 999999999 "$vmid")" || exit 0
  pvesh get /cluster/nextid --vmid "$vmid" >/dev/null || fail "VM ID ${vmid} is already in use."
  while :; do
    vm_name="$(dialog --title 'VM hostname' --inputbox 'Enter a hostname for the VM.' 9 76 "asa-${role}-${vmid}")" || exit 0
    [[ "$vm_name" =~ ^[a-zA-Z0-9]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?$ ]] && break
    dialog --msgbox 'Use up to 63 letters, numbers, or hyphens, with no leading or trailing hyphen.' 9 76
  done
  cores="$(number_input 'VM CPU cores' 1 128 "$cores")" || exit 0
  memory_gib="$(number_input 'VM RAM (GiB)' 2 1024 "$((memory / 1024))")" || exit 0
  memory=$((memory_gib * 1024))
  vlan="$(number_input 'VM VLAN tag (0 = untagged)' 0 4094 "$vlan")" || exit 0
  network_mode="$(dialog --title 'IPv4 settings' --menu 'How should the VM get its IP address?' 12 76 2 \
    dhcp 'Automatic address from DHCP' static 'Manually enter an address, gateway, and DNS')" || exit 0
fi

network_note='DHCP'
if [[ "$network_mode" == static ]]; then
  while :; do
    cidr="$(dialog --title 'Static IPv4 address' --inputbox 'Enter the address with its prefix, e.g. 192.168.1.50/24.' 9 76)" || exit 0
    prefix="${cidr##*/}"
    if [[ "$prefix" =~ ^([1-9]|[12][0-9]|3[0-2])$ ]] && ipv4_address "${cidr%/*}"; then
      break
    fi
    dialog --msgbox 'Enter a valid IPv4 address and prefix length (1–32).' 8 76
  done
  while :; do
    gateway="$(dialog --title 'IPv4 gateway' --inputbox 'Enter the default gateway IPv4 address.' 9 76)" || exit 0
    ipv4_address "$gateway" && break
    dialog --msgbox 'Enter a valid IPv4 address.' 8 76
  done
  while :; do
    dns="$(dialog --title 'IPv4 DNS server' --inputbox 'Enter a DNS server IPv4 address.' 9 76 "$gateway")" || exit 0
    ipv4_address "$dns" && break
    dialog --msgbox 'Enter a valid IPv4 address.' 8 76
  done
  network_note="${cidr}, gateway ${gateway}, DNS ${dns}"
fi
((vlan == 0)) || network_note+="; VLAN ${vlan}"

guest_ssh_key=''
if [[ -n "${ASA_SSH_PUBLIC_KEY_FILE:-}" ]]; then
  guest_ssh_key="$(cat -- "$ASA_SSH_PUBLIC_KEY_FILE")"
  [[ "$guest_ssh_key" =~ ^(ssh-ed25519|ssh-rsa|ecdsa-sha2-nistp(256|384|521))[[:blank:]][a-zA-Z0-9+/=]+([[:blank:]][^[:cntrl:]]*)?$ ]] ||
    fail "ASA_SSH_PUBLIC_KEY_FILE must contain one OpenSSH public key."
  ssh-keygen -lf "$ASA_SSH_PUBLIC_KEY_FILE" >/dev/null || fail "Unable to validate the guest SSH public key."
fi

dialog --title 'Confirm VM creation' --defaultno --yesno \
  "Create ${vm_name} (${vmid})?\n\nRole: ${role}\nDebian 13   ${cores} vCPU   $((memory / 1024)) GiB RAM\nDisk: ${disk} GiB on ${storage} (${recommended} GiB recommended)\nNetwork: ${bridge} — ${network_note}\nPanel port: ${port}   Cloud-init media: ${iso_storage}\nGuest source: branch ${branch}" \
  19 76 || exit 0

stage='locating ISO storage'
trap cleanup EXIT
iso_inventory="$(storage_inventory iso)"
awk -F '\t' -v store="$iso_storage" '$1 == store {found = 1} END {exit !found}' <<< "$iso_inventory" ||
  fail "ISO storage ${iso_storage} is no longer active."
seed_id="$(cat /proc/sys/kernel/random/uuid)"
seed_volume="${iso_storage}:iso/asa-${vmid}-${seed_id}.iso"
seed_path="$(pvesm path "$seed_volume")"

stage='preparing the Debian image'
image="$(cache_image "$(dirname -- "$seed_path")")"

stage='preparing cloud-init'
work_dir="$(mktemp -d)"
seed_dir="$work_dir/seed"
mkdir -- "$seed_dir"
mac_bytes="${seed_id//-/}"
mac="02:${mac_bytes:0:2}:${mac_bytes:2:2}:${mac_bytes:4:2}:${mac_bytes:6:2}:${mac_bytes:8:2}"
nic="virtio=${mac},bridge=${bridge}"
((vlan == 0)) || nic+=",tag=${vlan}"
printf 'instance-id: asa-%s\nlocal-hostname: %s\n' "$seed_id" "$vm_name" > "$seed_dir/meta-data"
if [[ "$network_mode" == static ]]; then
  cat > "$seed_dir/network-config" <<NETWORK_CONFIG
version: 2
ethernets:
  asa:
    match:
      macaddress: "$mac"
    dhcp4: false
    addresses: ["$cidr"]
    routes:
      - to: default
        via: "$gateway"
    nameservers:
      addresses: ["$dns"]
NETWORK_CONFIG
fi
{
  cat <<'CLOUD_CONFIG'
#cloud-config
disable_root: true
ssh_pwauth: false
users:
  - name: debian
    groups: [sudo]
    shell: /bin/bash
    lock_passwd: true
CLOUD_CONFIG
  if [[ -n "$guest_ssh_key" ]]; then
    printf '    ssh_authorized_keys:\n      - '
    perl -MJSON::PP -e 'print encode_json($ARGV[0]), "\n";' -- "$guest_ssh_key"
  fi
  cat <<'CLOUD_CONFIG'
write_files:
  - path: /var/lib/asa-bootstrap/install-role.sh
    permissions: '0700'
    content: |
CLOUD_CONFIG
  write_guest_bootstrap | sed 's/^/      /'
  printf 'runcmd:\n  - [/bin/bash, /var/lib/asa-bootstrap/install-role.sh]\n'
} > "$seed_dir/user-data"
genisoimage -quiet -output "$work_dir/seed.iso" -volid cidata -joliet -rock "$seed_dir"

iso_inventory="$(storage_inventory iso)"
awk -F '\t' -v store="$iso_storage" '$1 == store {found = 1} END {exit !found}' <<< "$iso_inventory" ||
  fail "ISO storage ${iso_storage} is no longer active."
install -m 0644 -- "$work_dir/seed.iso" "$seed_path"

inventory="$(storage_inventory images)"
available="$(awk -F '\t' -v store="$storage" '$1 == store {print $3}' <<< "$inventory")"
if [[ ! "$available" =~ ^[0-9]+$ ]] || ((available < disk * GIB)); then
  fail "${storage} no longer has ${disk} GiB free. Run the wizard again to choose storage."
fi

stage='creating the VM'
printf 'Creating %s on %s.\n' "$vm_name" "$storage"
if ! qm create "$vmid" --name "$vm_name" --ostype l26 --cpu host --cores "$cores" --memory "$memory" \
  --balloon 0 --net0 "$nic" --scsihw virtio-scsi-pci --serial0 socket --vga serial0 --agent enabled=1; then
  fail "Proxmox could not create VM ${vmid}; check for an ID collision or configuration error."
fi
created_vm=1
stage='importing the Debian disk'
qm set "$vmid" --scsi0 "${storage}:0,import-from=${image}"
qm disk resize "$vmid" scsi0 "${disk}G"
qm set "$vmid" --boot order=scsi0 --ide2 "${seed_volume},media=cdrom"

stage="installing ${role} inside the guest"
printf 'Starting VM %s. Waiting for Debian and the %s installer (up to 20 minutes).\n' "$vmid" "$role"
qm start "$vmid"
started_vm=1
deadline=$((SECONDS + 1200))
guest_status=''
while ((SECONDS < deadline)); do
  if guest_status="$(guest_output /bin/cat "${GUEST_STATE}/exit-code")" && [[ "$guest_status" =~ ^[0-9]+$ ]]; then
    break
  fi
  sleep 5
done
[[ "$guest_status" =~ ^[0-9]+$ ]] || fail "Guest setup did not report completion before the timeout."
if ((guest_status != 0)); then
  guest_output /usr/bin/tail -n 25 "$GUEST_LOG" >&2 || true
  fail "The installer inside VM ${vmid} returned ${guest_status}."
fi

addresses="$(guest_output /bin/hostname -I || true)"
printf '\n%s is ready in VM %s on web port %s.\n' "$role" "$vmid" "$port"
printf 'Guest addresses: %s\n' "${addresses:-see the VM summary in Proxmox}"
if [[ "$role" == node ]]; then
  printf 'Select your map and finish installing ARK from the Node panel.\n'
fi
