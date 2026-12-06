#!/usr/bin/env bash

set -euo pipefail

register=false
if [[ "${1:-}" == --install ]]; then
  register=true
  shift
fi

role="${1:-}"
case "$role" in
  node)
    updater="Node/update-asa-server-webapp.sh"
    default_url="http://127.0.0.1:8000"
    previous_publish="/opt/asa-node/webapp/publish-prev"
    ;;
  controller)
    updater="Controller/update-asa-server-controller.sh"
    default_url="http://127.0.0.1:8010"
    previous_publish="/opt/asa-controller/webapp/publish-prev"
    ;;
  *)
    printf 'Run update on the installed VM or host. Usage: bash update.sh node|controller [--verbose]\n' >&2
    exit 1
    ;;
esac
shift

if [[ "$EUID" != 0 ]]; then
  printf 'Run update on the installed VM or host.\n' >&2
  exit 1
fi

script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
if [[ "$register" == true ]]; then
  [[ $# == 6 ]] || exit 1
  repo_url="$1"
  branch="$2"
  requirements="$3"
  app_url="$4"
  named_command="$5"
  short_command="$6"
  installed_dir="/usr/local/lib/asa-server-manager/$role"

  # The runtime checkout belongs to the app user. Run the updater itself from
  # root-owned copies of the scripts that started this installation.
  install -D -m 0755 -- "$script_dir/update.sh" "$installed_dir/update.sh"
  install -D -m 0755 -- "$script_dir/$updater" "$installed_dir/$updater"
  install -m 0644 -- "$requirements" "$installed_dir/system-packages.txt"

  for command_path in "$named_command" "$short_command"; do
    {
      printf '#!/usr/bin/env bash\n'
      if [[ "$short_command" == /usr/local/bin/update ]]; then
        printf 'if (( EUID != 0 )); then exec sudo -n -- /usr/local/bin/update "$@"; fi\n'
      fi
      printf 'REPO_URL=%q REPO_BRANCH=%q SYSTEM_PACKAGES_FILE=%q APP_URL=%q exec bash %q %q "$@"\n' \
        "$repo_url" "$branch" "$installed_dir/system-packages.txt" "$app_url" "$installed_dir/update.sh" "$role"
    } > "$command_path"
    chmod 0755 "$command_path"
  done

  if [[ "$short_command" == /usr/local/bin/update ]]; then
    policy="$(mktemp /etc/sudoers.d/.asa-server-manager-update.XXXXXXXX)"
    trap 'rm -f -- "$policy"' EXIT
    printf '%%sudo ALL=(root) NOPASSWD: NOSETENV: /usr/local/bin/update "", /usr/local/bin/update -v, /usr/local/bin/update --verbose\n' > "$policy"
    chmod 0440 "$policy"
    visudo -cf "$policy"
    mv -f -- "$policy" /etc/sudoers.d/asa-server-manager-update
  fi
  exit 0
fi

if (($# > 1)) || [[ $# == 1 && "$1" != -v && "$1" != --verbose ]]; then
  printf 'Usage: update [--verbose]\n' >&2
  exit 1
fi

install -d -m 0755 -- /run/asa-server-manager
exec 9>"/run/asa-server-manager/${role}.lock"
if ! flock --nonblock 9; then
  printf 'An update for %s is already running.\n' "$role" >&2
  exit 1
fi

bash "$script_dir/$updater" "$@"

panel_url="${APP_URL:-$default_url}"
panel_url="${panel_url%%;*}"
panel_url="${panel_url/0.0.0.0/127.0.0.1}"
for ((attempt = 0; attempt < 30; attempt++)); do
  if curl --fail --silent --max-time 3 --output /dev/null "$panel_url"; then
    rm -rf -- "$previous_publish"
    printf 'The %s panel is responding.\n' "$role"
    exit 0
  fi
  sleep 2
done
printf 'The %s panel did not respond after restart. The previous publish is at %s.\n' "$role" "$previous_publish" >&2
exit 1
