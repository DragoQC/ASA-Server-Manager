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

wizard_screen() {
  # Keep the terminal UI in the script so the curl entry point works on its own.
  python3 -c '
import curses
import os
import sys
import textwrap

kind, title, prompt, value, back, error, *items = sys.argv[1:]
options = list(zip(items[::2], items[1::2]))
buttons = [(1, "[ OK ]"), (2, "[ Back ]"), (3, "[ Cancel ]")]
actions = [0, 1] + ([2] if back else []) + [3]


def show(screen, value):
    selected = next((i for i, (key, _) in enumerate(options) if key == value), 0)
    cursor = len(value)
    focus = 3 if kind == "confirm" else 0
    scroll = 0
    curses.set_escdelay(100)
    curses.mousemask(curses.BUTTON1_CLICKED)

    while True:
        screen.erase()
        height, width = screen.getmaxyx()

        def draw(row, column, text, attributes=0):
            screen.addnstr(row, column, text, width - column - 1, attributes)

        if height < 10 or width < 38:
            draw(0, 0, "Enlarge the terminal. Esc cancels.")
            if screen.get_wch() == "\x1b":
                return 10, ""
            continue

        draw(0, 2, "ASA Server Manager | Proxmox VE", curses.A_BOLD)
        draw(2, 2, title, curses.A_BOLD)
        lines = [line for part in prompt.splitlines() for line in (textwrap.wrap(part, width - 4) or [""])]
        body_end = height - (4 if error else 3)
        prompt_rows = body_end - (3 if kind == "confirm" else 5)
        scroll = min(scroll, max(0, len(lines) - prompt_rows))
        for row, line in enumerate(lines[scroll:scroll + prompt_rows], 3):
            draw(row, 2, line)

        row = min(4 + len(lines), body_end - 1)
        if kind == "menu":
            visible = max(1, body_end - row)
            top = max(0, selected - visible + 1)
            for i in range(top, min(len(options), top + visible)):
                draw(row + i - top, 4, options[i][1],
                     curses.A_REVERSE if i == selected else 0)
        if error:
            draw(body_end, 2, error, curses.A_BOLD)

        button_row = height - 2
        column = 2
        button_ranges = {}
        for action, label in buttons:
            button_ranges[action] = range(column, column + len(label))
            attributes = curses.A_DIM if action not in actions else 0
            if action == focus or (focus == 0 and action == 1):
                attributes |= curses.A_REVERSE | curses.A_BOLD
            draw(button_row, column, label, attributes)
            column += len(label) + 3
        draw(height - 1, 2, "Tab: buttons   Enter: accept   Esc: cancel", curses.A_DIM)

        editing = kind == "input" and focus == 0
        try:
            curses.curs_set(int(editing))
        except curses.error:
            pass
        if kind == "input":
            offset = max(0, cursor - (width - 7))
            draw(row, 4, value[offset:])
            if editing:
                screen.move(row, 4 + cursor - offset)
        screen.refresh()

        key = screen.get_wch()
        if key == "\x1b":
            return 10, ""
        if key == curses.KEY_MOUSE:
            _, x, y, _, event = curses.getmouse()
            if event & curses.BUTTON1_CLICKED and y == button_row:
                clicked = next((a for a in actions if x in button_ranges.get(a, ())), None)
                if clicked is not None:
                    focus = clicked
                    key = "\n"

        if key in ("\n", "\r", curses.KEY_ENTER) or (key == " " and focus):
            if focus == 3:
                return 10, ""
            if focus == 2:
                return 11, ""
            return 0, options[selected][0] if kind == "menu" else value
        if key in ("\t", curses.KEY_BTAB):
            direction = -1 if key == curses.KEY_BTAB else 1
            focus = actions[(actions.index(focus) + direction) % len(actions)]
        elif key in (curses.KEY_UP, curses.KEY_DOWN):
            focus = 0
            direction = -1 if key == curses.KEY_UP else 1
            if kind == "menu":
                selected = max(0, min(len(options) - 1, selected + direction))
            else:
                scroll = max(0, scroll + direction)
        elif key in (curses.KEY_LEFT, curses.KEY_RIGHT):
            direction = -1 if key == curses.KEY_LEFT else 1
            if editing:
                cursor = max(0, min(len(value), cursor + direction))
            else:
                focus = actions[(actions.index(focus) + direction) % len(actions)]
        elif editing:
            if key in (curses.KEY_BACKSPACE, "\x7f", "\b") and cursor:
                value = value[:cursor - 1] + value[cursor:]
                cursor -= 1
            elif key == curses.KEY_DC:
                value = value[:cursor] + value[cursor + 1:]
            elif key == curses.KEY_HOME:
                cursor = 0
            elif key == curses.KEY_END:
                cursor = len(value)
            elif key == "\x15":
                value = ""
                cursor = 0
            elif isinstance(key, str) and key.isascii() and key.isprintable():
                value = value[:cursor] + key + value[cursor:]
                cursor += 1


try:
    status, result = curses.wrapper(show, value)
except KeyboardInterrupt:
    sys.exit(10)
except curses.error as exception:
    print(f"Unable to open the installer screen: {exception}", file=sys.stderr)
    sys.exit(3)

if status == 0:
    with os.fdopen(3, "w") as output:
        print(result, file=output)
sys.exit(status)
' "$@" 3>&1 </dev/tty >/dev/tty
}

ask() {
  local back='' last
  ((${#history[@]} == 0)) || back=1
  if answer="$(wizard_screen "$@" "$back" "$feedback" "${menu_items[@]}")"; then
    feedback=''
    return 0
  else
    case $? in
      10) exit 0 ;;
      11)
        last=$((${#history[@]} - 1))
        step="${history[last]}"
        unset 'history[last]'
        feedback=''
        return 1
        ;;
      *) fail "Unable to open the Proxmox installer screen." ;;
    esac
  fi
}

advance() {
  history+=("$step")
  step="$1"
}

ipv4_address() {
  perl -MSocket=AF_INET,inet_pton -e 'exit !defined inet_pton(AF_INET, $ARGV[0]);' -- "$1"
}

ask_number() {
  local title="$1" min="$2" max="$3" value="$4"
  ask input "$title" "Enter a whole number from ${min} to ${max}." "$value" || return 1
  if [[ "$answer" =~ ^(0|[1-9][0-9]{0,8})$ ]] && ((answer >= min && answer <= max)); then
    return 0
  fi
  feedback="Enter a whole number from ${min} to ${max}."
  return 1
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

prepare_guest_image() {
  local base_image="$1" guest_image="$2" seed_dir="$3"
  local guest_seed="/var/lib/cloud/seed/nocloud"
  local args=(
    --no-network --format qcow2 -a "$guest_image"
    --mkdir "$guest_seed" --chmod "0700:$guest_seed"
    --upload "$seed_dir/meta-data:$guest_seed/meta-data"
    --upload "$seed_dir/user-data:$guest_seed/user-data"
  )
  if [[ -f "$seed_dir/network-config" ]]; then
    args+=(--upload "$seed_dir/network-config:$guest_seed/network-config")
  fi

  cp --reflink=auto --sparse=always -- "$base_image" "$guest_image"
  virt-customize "${args[@]}"
}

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
apt-get -o Acquire::Retries=3 install -y ca-certificates curl git openssh-server qemu-guest-agent
systemctl start qemu-guest-agent.service
systemctl enable --now ssh.service
systemctl reload ssh.service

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
  printf 'Usage: bash install_on_host.sh\nRun as root in an interactive Proxmox VE node shell.\n'
  exit 0
fi
[[ $# == 0 ]] || fail "Unknown argument: $1"
[[ $EUID == 0 ]] || fail "Run this script as root on the Proxmox VE host."
[[ -t 0 && -t 1 ]] || fail "Open an interactive Proxmox VE shell (use SSH with a TTY if remote)."
[[ "$(uname -m)" == x86_64 ]] || fail "This wizard requires an amd64 Proxmox host."
for command in qm pvesh pvesm python3 curl flock perl openssl; do
  command -v "$command" >/dev/null || fail "Required command not found: ${command}"
done
command -v virt-customize >/dev/null ||
  fail "Install libguestfs-tools on the Proxmox node to prepare the VM disk: apt install libguestfs-tools"
python3 -c 'import curses' || fail "The standard Python curses module is required for the installer screens."
pve_node="$(hostname -s)"

branch="${REPO_BRANCH:-main}"
repo_url="${REPO_URL:-https://github.com/DragoQC/ASA-Server-Manager.git}"
[[ "$repo_url" =~ ^https://[a-zA-Z0-9.-]+(:[0-9]+)?/[^[:space:]?#]+$ ]] ||
  fail "Use REPO_URL with an HTTPS Git URL reachable by the guest without credentials."

guest_ssh_key=''
if [[ -n "${ASA_SSH_PUBLIC_KEY_FILE:-}" ]]; then
  guest_ssh_key="$(cat -- "$ASA_SSH_PUBLIC_KEY_FILE")"
  [[ "$guest_ssh_key" =~ ^(ssh-ed25519|ssh-rsa|ecdsa-sha2-nistp(256|384|521))[[:blank:]][a-zA-Z0-9+/=]+([[:blank:]][^[:cntrl:]]*)?$ ]] ||
    fail "ASA_SSH_PUBLIC_KEY_FILE must contain one OpenSSH public key."
  ssh-keygen -lf "$ASA_SSH_PUBLIC_KEY_FILE" >/dev/null || fail "Unable to validate the guest SSH public key."
fi

step=role
history=()
feedback=''
role='' storage='' disk='' bridge=''
settings_mode=defaults
next_vmid='' vmid='' vm_name=''
network_mode=dhcp vlan=0 cidr='' gateway='' dns=''
storage_options=()
bridge_options=()
declare -A free_gib=()

while :; do
  menu_items=()
  case "$step" in
    role)
      menu_items=(node 'Node: run one ARK: Survival Ascended server'
        controller 'Controller: manage Nodes from one panel')
      ask menu 'Install role' 'What should this Debian 13 VM run?' "$role" || continue
      if [[ "$answer" != "$role" ]]; then
        role="$answer"
        disk='' vm_name=''
        if [[ "$role" == node ]]; then
          recommended=$((SYSTEM_GIB + SERVER_GIB + SERVER_GIB + SAVE_GIB))
          disk_note="Official maps share about ${SERVER_GIB} GiB of server files. Allow space for Debian, tools, updates, and saves."
          default_cores=4 default_ram=16 port=8000
        else
          recommended=$CONTROLLER_GIB
          disk_note='Debian, Controller, updates, and data. No ARK game files.'
          default_cores=2 default_ram=2 port=8010
        fi
        cores=$default_cores memory_gib=$default_ram
      fi
      advance storage
      ;;
    storage)
      if ((${#storage_options[@]} == 0)); then
        inventory="$(storage_inventory images)"
        while IFS=$'\t' read -r name type available; do
          [[ -n "$name" && "$available" =~ ^[0-9]+$ ]] || continue
          free_gib[$name]=$((available / GIB))
          description="${name} (${type}): ${free_gib[$name]} GiB free"
          ((free_gib[$name] >= IMAGE_GIB)) || description+=' (Debian image will not fit)'
          storage_options+=("$name" "$description")
        done <<< "$inventory"
        ((${#storage_options[@]} > 0)) || fail "No active storage on ${pve_node} can allocate VM disks."
      fi
      menu_items=("${storage_options[@]}")
      ask menu 'VM disk storage' "Choose where to put the VM disk. Recommended: ${recommended} GiB." "$storage" || continue
      storage="$answer"
      if ((free_gib[$storage] < IMAGE_GIB)); then
        feedback="The ${IMAGE_GIB} GiB Debian image will not fit. Choose another storage."
        continue
      fi
      advance disk
      ;;
    disk)
      available=${free_gib[$storage]}
      default_disk=$recommended
      ((default_disk <= available)) || default_disk=$available
      value=${disk:-$default_disk}
      ((value <= available)) || value=$default_disk
      ask input 'VM disk size' \
        "${disk_note}"$'\n\n'"Recommended: ${recommended} GiB. Available on ${storage}: ${available} GiB."$'\n'"Debian image: ${IMAGE_GIB} GiB. Enter a whole number of GiB:" \
        "$value" || continue
      if [[ ! "$answer" =~ ^[1-9][0-9]{0,5}$ ]] || ((answer < IMAGE_GIB || answer > available)); then
        feedback="Enter ${IMAGE_GIB} to ${available} GiB."
        continue
      fi
      disk="$answer"
      advance bridge
      ;;
    bridge)
      if ((${#bridge_options[@]} == 0)); then
        network="$(pvesh get "/nodes/${pve_node}/network" --output-format json)"
        bridge_names="$(perl -MJSON::PP -0777 -ne '
          for my $iface (@{decode_json($_)}) {
            print "$iface->{iface}\n" if $iface->{active} && $iface->{type} =~ /^(bridge|OVSBridge)$/;
          }
        ' <<< "$network")"
        while IFS= read -r name; do
          [[ -n "$name" ]] && bridge_options+=("$name" "$name")
        done <<< "$bridge_names"
        ((${#bridge_options[@]} > 0)) || fail "No active Proxmox network bridge was found."
      fi
      menu_items=("${bridge_options[@]}")
      ask menu 'VM network' 'Choose a bridge with internet access.' "$bridge" || continue
      bridge="$answer"
      advance settings
      ;;
    settings)
      if [[ -z "$next_vmid" ]]; then
        next_vmid="$(pvesh get /cluster/nextid)"
        [[ "$next_vmid" =~ ^[1-9][0-9]{2,8}$ ]] || fail "Proxmox did not return a valid VM ID."
      fi
      menu_items=(defaults "Defaults: ${default_cores} vCPU, ${default_ram} GiB RAM, automatic VM ID, and DHCP"
        advanced 'Advanced: customize VM resources and networking')
      ask menu 'VM settings' 'Use the defaults or customize the VM?' "$settings_mode" || continue
      settings_mode="$answer"
      if [[ "$settings_mode" == defaults ]]; then
        vmid="$next_vmid" vm_name="asa-${role}-${next_vmid}"
        cores=$default_cores memory_gib=$default_ram vlan=0 network_mode=dhcp
        advance confirm
      else
        advance vmid
      fi
      ;;
    vmid)
      ask_number 'VM ID' 100 999999999 "${vmid:-$next_vmid}" || continue
      if ! pvesh get /cluster/nextid --vmid "$answer" >/dev/null 2>&1; then
        feedback="VM ID ${answer} is unavailable. Choose another ID."
        continue
      fi
      if [[ -z "$vm_name" || "$vm_name" == "asa-${role}-${vmid}" ]]; then
        vm_name="asa-${role}-${answer}"
      fi
      vmid="$answer"
      advance hostname
      ;;
    hostname)
      ask input 'VM hostname' 'Enter a hostname for the VM.' "$vm_name" || continue
      if [[ ! "$answer" =~ ^[a-zA-Z0-9]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?$ ]]; then
        feedback='Use up to 63 letters, numbers, or hyphens. Start and end with a letter or number.'
        continue
      fi
      vm_name="$answer"
      advance cores
      ;;
    cores)
      ask_number 'VM CPU cores' 1 128 "$cores" || continue
      cores="$answer"
      advance memory
      ;;
    memory)
      ask_number 'VM RAM (GiB)' 2 1024 "$memory_gib" || continue
      memory_gib="$answer"
      advance vlan
      ;;
    vlan)
      ask_number 'VM VLAN tag (0 = untagged)' 0 4094 "$vlan" || continue
      vlan="$answer"
      advance ipv4
      ;;
    ipv4)
      menu_items=(dhcp 'Automatic address from DHCP'
        static 'Manually enter an address, gateway, and DNS')
      ask menu 'IPv4 settings' 'How should the VM get its IP address?' "$network_mode" || continue
      network_mode="$answer"
      if [[ "$network_mode" == static ]]; then
        advance cidr
      else
        advance confirm
      fi
      ;;
    cidr)
      ask input 'Static IPv4 address' 'Enter the address with its prefix, e.g. 192.168.1.50/24.' "$cidr" || continue
      prefix="${answer##*/}"
      if [[ ! "$prefix" =~ ^([1-9]|[12][0-9]|3[0-2])$ ]] || ! ipv4_address "${answer%/*}"; then
        feedback='Enter a valid IPv4 address and prefix length (1 to 32).'
        continue
      fi
      cidr="$answer"
      advance gateway
      ;;
    gateway|dns)
      if [[ "$step" == gateway ]]; then
        ask input 'IPv4 gateway' 'Enter the default gateway IPv4 address.' "$gateway" || continue
      else
        ask input 'IPv4 DNS server' 'Enter a DNS server IPv4 address.' "${dns:-$gateway}" || continue
      fi
      if ! ipv4_address "$answer"; then
        feedback='Enter a valid IPv4 address.'
        continue
      fi
      if [[ "$step" == gateway ]]; then
        gateway="$answer"
        advance dns
      else
        dns="$answer"
        advance confirm
      fi
      ;;
    confirm)
      network_note=DHCP
      [[ "$network_mode" != static ]] || network_note="${cidr}, gateway ${gateway}, DNS ${dns}"
      ((vlan == 0)) || network_note+="; VLAN ${vlan}"
      printf -v summary '%s\n' \
        "Create ${vm_name} (${vmid}) as ${role}?" \
        "Debian 13    ${cores} vCPU    ${memory_gib} GiB RAM" \
        "Disk: ${disk} GiB on ${storage} (${recommended} GiB recommended)" \
        "Network: ${bridge} — ${network_note}" \
        "Panel port: ${port}" \
        "Guest source: branch ${branch}" \
        "Proxmox console: automatic root login" \
        "Guest SSH: root on port 22; password shown after setup" \
        "" "Select OK to create and start the VM."
      ask confirm 'Confirm VM creation' "$summary" '' || continue
      memory=$((memory_gib * 1024))
      break
      ;;
  esac
done

stage='preparing the Debian image'
trap cleanup EXIT
iso_inventory="$(storage_inventory iso)"
iso_storage="$(awk -F '\t' 'NR == 1 { first = $1 } $1 == "local" { local_store = $1 }
  END {print local_store ? local_store : first}' <<< "$iso_inventory")"
image_dir=/var/cache/asa-server-manager
if [[ -n "$iso_storage" ]]; then
  # Resolve the ISO directory for the reusable qcow2 without creating an ISO.
  example_volume_path="$(pvesm path "${iso_storage}:iso/asa-cache.iso")"
  image_dir="$(dirname -- "$example_volume_path")"
fi
image="$(cache_image "$image_dir")"

stage='preparing the guest disk'
work_dir="$(mktemp -d)"
seed_dir="$work_dir/seed"
mkdir -- "$seed_dir"
seed_id="$(cat /proc/sys/kernel/random/uuid)"
root_password="$(openssl rand -base64 6)"
root_password_hash="$(openssl passwd -6 -stdin <<< "$root_password")"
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
disable_root: false
ssh_pwauth: true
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
  printf 'chpasswd:\n  expire: false\n  users:\n    - name: root\n      type: hash\n      password: "%s"\n' "$root_password_hash"
  cat <<'CLOUD_CONFIG'
write_files:
  - path: /etc/ssh/sshd_config.d/00-asa-vm.conf
    permissions: '0644'
    content: |
      Port 22
      PermitRootLogin yes
      PasswordAuthentication yes
  - path: /etc/systemd/system/serial-getty@ttyS0.service.d/asa-console.conf
    permissions: '0644'
    content: |
      [Service]
      ExecStart=
      ExecStart=-/sbin/agetty --autologin root --noreset --noclear --keep-baud 115200,57600,38400,9600 - ${TERM}
  - path: /var/lib/asa-bootstrap/install-role.sh
    permissions: '0700'
    content: |
CLOUD_CONFIG
  write_guest_bootstrap | sed 's/^/      /'
  cat <<'CLOUD_CONFIG'
runcmd:
  - [systemctl, daemon-reload]
  - [systemctl, enable, 'serial-getty@ttyS0.service']
  - [systemctl, restart, 'serial-getty@ttyS0.service']
  - [/bin/bash, /var/lib/asa-bootstrap/install-role.sh]
CLOUD_CONFIG
} > "$seed_dir/user-data"
guest_image="$work_dir/$IMAGE_NAME"
prepare_guest_image "$image" "$guest_image" "$seed_dir"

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
qm set "$vmid" --scsi0 "${storage}:0,import-from=${guest_image}"
qm disk resize "$vmid" scsi0 "${disk}G"
qm set "$vmid" --boot order=scsi0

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
printf 'Open the Proxmox VM console for a root shell.\n'
printf 'Guest SSH: root on port 22\nRoot password: %s\n' "$root_password"
if [[ "$role" == node ]]; then
  printf 'Select your map and finish installing ARK from the Node panel.\n'
fi
