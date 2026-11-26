#!/usr/bin/env bash

set -euo pipefail

usage() {
  printf '%s\n' 'Usage: bash install.sh [node|controller] [--verbose]'
}

script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"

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
  node) exec bash "$script_dir/Node/setup-server-webapp.sh" "$@" ;;
  controller) exec bash "$script_dir/Controller/setup-asa-server-controller.sh" "$@" ;;
esac
