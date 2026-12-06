#!/bin/bash
# agent-env.sh <provider> -- <command> [arg ...]  ->  run a terminal agent with its account environment
set -u
. "$(dirname "$0")/lib.sh"
[ $# -ge 3 ] && [ -n "$1" ] && [ "$2" = -- ] || die 2 "usage: agent-env.sh <provider> -- <command> [arg ...]"
provider=$1; shift 2
account_kind=$(kind_of "$provider")
launch=("$@")
context_unset=() empty_names=(GLAB_CONFIG_DIR ACLI_CONFIG_DIR)
. "$SCRIPTS/context-config.sh"
if [ -e "$CONTEXTS" ] || [ -L "$CONTEXTS" ]; then
  context_config
  command -v zsh >/dev/null 2>&1 || die 2 "zsh is required for terminal launches with contexts"
  # The template may use Bash or start its CLI directly. Resolve the context first, in its working directory.
  cd -- "${AGENT_DIR:-$PWD}" || die 2 "cannot enter the agent's working directory"
  launch=(zsh -c 'exec "$@"' coord-agent "$@")
  for dirs in "${CONTEXT_DIRS[@]}"; do
    while IFS= read -r entry; do
      [ -z "$entry" ] || context_unset+=(-u "${entry%%=*}") empty_names+=("${entry%%=*}")
    done <<< "$dirs"
  done
fi
if [ "$account_kind" = company ]; then
  umask "$CALLER_UMASK"
  exec env ${context_unset[@]+"${context_unset[@]}"} COORD_ACCOUNT_KIND="$account_kind" "${launch[@]}"
fi

list=$DATA/config/agent-env-unset.conf
unset_args=(-u BASH_ENV -u ENV ${context_unset[@]+"${context_unset[@]}"})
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
# One empty folder per CLI selector; the context hook gives them back where no eligible context applies.
for name in "${empty_names[@]}"; do
  [ -d "$config_dir/$name" ] || mkdir "$config_dir/$name" || die 2 "cannot create private CLI configuration directories"
done
umask "$CALLER_UMASK"
env "${unset_args[@]}" COORD_ACCOUNT_KIND="$account_kind" COORD_EMPTY_CONFIG_DIR="$config_dir" \
  GLAB_CONFIG_DIR="$config_dir/GLAB_CONFIG_DIR" ACLI_CONFIG_DIR="$config_dir/ACLI_CONFIG_DIR" "${launch[@]}"
