#!/bin/bash
# agent-set.sh <task-dir> <thread-id> worktree|branch|mr_sha|parent|state <value> [--if-active]
# --if-active changes only running/waiting rows and prints the previous and resulting state.
set -u
. "$(dirname "$0")/lib.sh"
usage="usage: agent-set.sh <task-dir> <thread-id> worktree|branch|mr_sha|parent|state <value> [--if-active]"
[ $# -eq 4 ] || { [ $# -eq 5 ] && [ "$3" = state ] && [ "$5" = --if-active ]; } || die 2 "$usage"
dir=$1 thread=$2 col=$3 val=$4
task_dir "$dir"
case "$col" in
  worktree) n=6 ;; branch) n=7 ;; mr_sha) n=9 ;; parent) n=10 ;; state) n=11 ;;
  *) die 2 "column must be worktree, branch, mr_sha, parent or state" ;;
esac
case "$val" in ''|*$'\t'*|*$'\n'*) die 2 "value must not be empty or contain tabs or newlines" ;; esac
if [ "$col" = state ]; then
  case "$val" in running|waiting|done|failed|stopped) ;; *) die 2 "state must be running, waiting, done, failed or stopped" ;; esac
fi
lock=$dir/.agents.lock tmp=""
trap 'rm -f "$tmp"; lock_drop "$lock"' EXIT
lock_take "$lock"
row=$(T=$thread awk -F'\t' '$8""==ENVIRON["T"] {print; exit}' "$dir/agents.tsv")
[ -n "$row" ] || die 1 "no agent with thread id '$thread' on this task"
agent_row "$row"
if [ "${5:-}" = --if-active ]; then
  case "$F11" in running|waiting) ;; *) printf '%s %s\n' "$F11" "$F11"; exit 0 ;; esac
fi
if [ "$col" = worktree ] && [ "$val" != "-" ]; then "$SCRIPTS/route.sh" check "$F2" "$val" || exit 1; fi
tmp=$(mktemp "$dir/.agents.XXXXXX") || die 1 "cannot write in $dir"
# A row written before parent and state gets their defaults when it is rewritten.
T=$thread V=$val awk -F'\t' -v OFS='\t' -v n="$n" '$8""==ENVIRON["T"] {
    if (NF < 10) $10="-"; if (NF < 11) $11="unknown"; $n=ENVIRON["V"] } {print}' \
  "$dir/agents.tsv" > "$tmp" && mv "$tmp" "$dir/agents.tsv" || exit 1
if [ "${5:-}" = --if-active ]; then printf '%s %s\n' "$F11" "$val"; fi
