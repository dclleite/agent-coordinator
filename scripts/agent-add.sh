#!/bin/bash
# agent-add.sh <task-dir> <role> <provider> <model> <effort> <repo> <worktree> <branch> <thread-id> [<parent>]
set -u
. "$(dirname "$0")/lib.sh"
[ $# -eq 9 ] || [ $# -eq 10 ] || die 2 "usage: agent-add.sh <task-dir> <role> <provider> <model> <effort> <repo> <worktree> <branch> <thread-id> [<parent>]"
dir=$1; shift
task_dir "$dir"
case "$1" in sub-coordinator|worker|reviewer) ;; *) die 2 "role must be sub-coordinator, worker or reviewer" ;; esac
for a in "$@"; do
  case "$a" in ''|*$'\t'*|*$'\n'*) die 2 "arguments must not be empty or contain tabs or newlines (use - for unknown)" ;; esac
done
parent=${9:--}
"$SCRIPTS/route.sh" check-task "$2" "$dir" || exit 1
"$SCRIPTS/route.sh" check "$2" "$5" || exit 1
[ "$6" = "-" ] || "$SCRIPTS/route.sh" check "$2" "$6" || exit 1
# The model and effort must be a tier of model.sh: default, escalated with an escalation line in the
# ledger, any other tier only with a ledger line "<tier>, on the developer's word" (what dispatch.sh writes).
tiers=$(for f in "$DATA/config/models.tsv" "$ROOT/config/models.tsv"; do
  [ -f "$f" ] && P=$2 awk -F'\t' '$1==ENVIRON["P"] { print $2 }' "$f"; done; printf 'default\nescalated\nplanning\n')
tier=""
for t in $(printf '%s\n' "$tiers" | awk '!seen[$0]++'); do
  [ "$("$SCRIPTS/model.sh" "$2" "$t" 2>/dev/null)" = "$3	$4" ] || continue
  case "$t" in default) tier=default; break ;; escalated) tier=escalated ;; *) [ -n "$tier" ] || tier=$t ;; esac
done
said() { awk -F'\t' -v t="$1" '$2=="escalation" && index($3, t", on the developer'"'"'s word")==1 {f=1} END {exit !f}' "$dir/ledger.md" 2>/dev/null; }
case "$tier" in
  "") die 1 "refused: $2 $3 $4 is not a tier of model.sh $2 (config/models.tsv); launch with: scripts/model.sh $2 default" ;;
  default) ;;
  escalated) awk -F'\t' '$2=="escalation" {f=1} END {exit !f}' "$dir/ledger.md" 2>/dev/null || said escalated ||
    die 1 "refused: $2 $3 $4 is the escalated tier and the ledger has no escalation line; first run: scripts/ledger.sh $dir escalation \"escalated: <reason>\"" ;;
  *) said "$tier" || die 1 "refused: $2 $3 $4 is the $tier tier, the developer's choice only; the ledger needs: escalation \"$tier, on the developer's word: <reason>\", written only on their explicit word" ;;
esac
lock=$dir/.agents.lock
trap 'lock_drop "$lock"' EXIT
lock_take "$lock"
printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t-\t%s\trunning\n' "$1" "$2" "$3" "$4" "$5" "$6" "$7" "$8" "$parent" >> "$dir/agents.tsv"
