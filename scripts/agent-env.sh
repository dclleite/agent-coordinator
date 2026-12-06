#!/bin/bash
# agent-env.sh <provider> -- <command> [arg ...]  ->  run a terminal agent with its account environment
set -u
. "$(dirname "$0")/lib.sh"
[ $# -ge 3 ] && [ -n "$1" ] && [ "$2" = -- ] || die 2 "usage: agent-env.sh <provider> -- <command> [arg ...]"
provider=$1; shift 2
[ "$(kind_of "$provider")" != company ] || exec "$@"

list=$DATA/config/agent-env-unset.conf
unset_args=(-u BASH_ENV -u ENV)
if [ -e "$list" ] || [ -L "$list" ]; then
  [ -f "$list" ] && [ -r "$list" ] || die 2 "cannot read $list"
  line=0
  while IFS= read -r name || [ -n "$name" ]; do
    line=$((line + 1))
    case "$name" in ''|'#'*) continue ;; esac
    [[ "$name" =~ ^[A-Za-z_][A-Za-z_0-9]*$ ]] || die 2 "$list line $line: expected a variable name"
    unset_args+=(-u "$name")
  done < "$list"
fi

config_dir=$(mktemp -d "${TMPDIR:-/tmp}/coord-agent-config.XXXXXX") || die 2 "cannot create temporary agent configuration"
trap 'rm -rf -- "$config_dir"' EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM
mkdir "$config_dir/glab" "$config_dir/acli" || die 2 "cannot create private CLI configuration directories"
env "${unset_args[@]}" GLAB_CONFIG_DIR="$config_dir/glab" ACLI_CONFIG_DIR="$config_dir/acli" "$@"
