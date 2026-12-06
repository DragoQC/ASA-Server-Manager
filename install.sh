#!/usr/bin/env bash

set -euo pipefail

usage() {
  printf '%s\n' 'Usage: bash install.sh [node|controller] [--verbose]'
}

case "${1:-}" in
  -h|--help)
    usage
    exit 0
    ;;
  node|controller)
    role="$1"
    shift
    ;;
  ''|-v|--verbose)
    while true; do
      printf '%s\n' 'ASA Server Manager' \
        '  1) Node       — manage one ARK: Survival Ascended server' \
        '  2) Controller — manage multiple Nodes from one panel' \
        '  q) Quit'
      printf 'Choose what to install: '
      if ! IFS= read -r choice; then
        printf '\nNo role selected. Pass node or controller to install without a prompt.\n' >&2
        exit 1
      fi
      case "$choice" in
        1|node) role=node; break ;;
        2|controller) role=controller; break ;;
        q|Q) exit 0 ;;
        *) printf 'Enter 1, 2, or q.\n' >&2 ;;
      esac
    done
    ;;
  *)
    printf 'Unknown role: %s\n' "$1" >&2
    usage >&2
    exit 1
    ;;
esac

case "$role" in
  node) setup_script="Node/setup-server-webapp.sh" ;;
  controller) setup_script="Controller/setup-asa-server-controller.sh" ;;
esac

if [[ -n "${BASH_SOURCE[0]:-}" ]]; then
  script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
  exec bash "$script_dir/$setup_script" "$@"
fi

# When run with bash -c, the launcher has no checkout beside it.
if [[ -z "${REPO_URL:-}" ]]; then
  printf 'Set REPO_URL to the ASA Server Manager Git URL when running the downloaded installer.\n' >&2
  exit 1
fi

checkout="$(mktemp -d)"
trap 'rm -rf -- "$checkout"' EXIT
git clone --quiet --depth 1 --branch "${REPO_BRANCH:-main}" -- "$REPO_URL" "$checkout"
bash "$checkout/$setup_script" "$@"
