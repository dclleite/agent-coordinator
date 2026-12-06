#!/bin/bash
# handoff-write.sh <task-dir> <from> <to> [--completion <receipt>]   (body on stdin)  ->  prints the handoff path
# Then wakes the reader (to coordinator or sub-coordinator) with `t3 thread send`; a failed send only warns.
set -u
. "$(dirname "$0")/lib.sh"
usage="usage: handoff-write.sh <task-dir> <from> <to> [--completion <receipt>] < body"
[ $# -eq 3 ] || { [ $# -eq 5 ] && [ "$4" = --completion ] && [ "$3" = sub-coordinator ]; } || die 2 "$usage"
dir=$1 from=$2 to=$3
task_dir "$dir"
[[ "$from" =~ ^[a-z0-9-]+$ && "$to" =~ ^[a-z0-9-]+$ ]] || die 2 "from and to must be lowercase letters, digits and dashes"
receipt=${5:-} completion_owner=""
if [ $# -eq 5 ]; then
  [[ "$receipt" =~ ^completion\.[a-zA-Z0-9]+$ ]] && [ -s "$dir/runs/$receipt/owner" ] || die 2 "unknown worker completion receipt"
  [[ ${T3CODE_THREAD_ID:-} =~ ^[^[:space:]]+$ ]] || die 2 "worker completion needs a runtime thread id"
  read -r completion_owner < "$dir/runs/$receipt/owner" || die 1 "cannot read completion owner"
fi
mkdir -p "$dir/handoffs"
tmp=$(mktemp "$dir/.handoff.XXXXXX") || die 1 "cannot write in $dir"
# The inbox is the one of the data root holding the task, so a personal task's line never lands beside company ones.
root=$(root_of "$dir"); root=${root:-$DATA}
lock=$root/.inbox.lock
# Until the inbox has its line, a failure removes the claim and the file, so a retry starts clean.
written=0
trap 'rm -f "$tmp" "${out:-}"; [ "$written" = 1 ] || rm -f "${claim:-}" "${file:-}"; lock_drop "$lock"' EXIT
cat > "$tmp"
[ -s "$tmp" ] || die 2 "empty handoff"
"$SCRIPTS/secret-scan.sh" "$tmp" >&2 || die 1 "handoff not written: it contains what looks like a secret"

# The number is claimed with an exclusive create, so two writers never take the same one.
last=$(ls -a "$dir/handoffs" | sed -n -e 's/^\([0-9][0-9]*\)-.*/\1/p' -e 's/^\.claim-\([0-9][0-9]*\)$/\1/p' | sort -n | tail -1)
n=$(( 10#${last:-0} + 1 ))
until ( set -C; : > "$dir/handoffs/.claim-$(printf '%02d' "$n")" ) 2>/dev/null; do n=$((n + 1)); done
claim=$dir/handoffs/.claim-$(printf '%02d' "$n")
n=$(printf '%02d' "$n")
out=$(mktemp "$dir/handoffs/.writing.XXXXXX") || die 1 "cannot write in $dir/handoffs"
{
  echo "---"; echo "from: $from"; echo "to: $to"; echo "task: $(basename "$dir")"; echo "written: $(now)"
  if [ -n "$receipt" ]; then printf 'completion: %s\nwriter_thread: %s\n' "$receipt" "$T3CODE_THREAD_ID"; fi
  echo "---"; echo
  cat "$tmp"
} > "$out" || die 1 "handoff not written"

# report.sh rewrites the inbox under the same lock; an append outside it could be lost.
[ "$to" != coordinator ] || lock_take "$lock"
file=$dir/handoffs/$n-$from-to-$to.md
mv "$out" "$file" || die 1 "handoff not written: $file"
if [ "$to" = coordinator ]; then
  printf '%s\t%s\t%s\t%s\t0\n' "$(now)" "$(task_rel "$dir")" "$(basename "$file")" "$from" >> "$root/inbox.tsv" ||
    die 1 "handoff not written: no inbox line"
  lock_drop "$lock"
fi
written=1
echo "$file"

warn() { echo "warning: $to not notified: $*; the handoff is stored" >&2; }
# The sub-coordinator that launched the writer (its row's parent), else the task's newest one. A done or waiting
# thread is still a target: a send to a finished thread starts a new turn. Stopped and failed ones are not.
sub_thread() {
  local self=${T3CODE_THREAD_ID:-} parent="" line subs=""
  [ -f "$dir/agents.tsv" ] || return 0
  while IFS= read -r line; do
    agent_row "$line"
    [ -n "$self" ] && [ "$F8" = "$self" ] && parent=$F10
    [ "$F1" = sub-coordinator ] || continue
    case "$F11" in stopped|failed) ;; *) subs="$subs $F8" ;; esac
  done < "$dir/agents.tsv"
  case " $subs " in *" $parent "*) [ -n "$parent" ] && [ "$parent" != - ] && { echo "$parent"; return; } ;; esac
  echo "${subs##* }"
}
# The line is fixed so scripts/notify-check.sh can tell it from the developer's words.
notify() {
  local target="" self=${T3CODE_THREAD_ID:-} t3 parent
  case "$to" in
    coordinator) [ -f "$DATA/coordinator-thread" ] && read -r target < "$DATA/coordinator-thread" ;;
    sub-coordinator)
      target=$completion_owner
      if [ -n "$target" ] && T=$target awk -F'\t' '$8==ENVIRON["T"] && $11~/^(stopped|failed)$/ { found=1 } END { exit !found }' "$dir/agents.tsv"; then
        warn "completion owner has stopped or failed"; return 0
      fi
      [ -n "$target" ] || target=$(sub_thread)
      [ -n "$target" ] || { warn "no sub-coordinator thread on record"; return 0; } ;;
    *) return 0 ;;
  esac
  # No thread on record: a terminal runtime, where the inbox is the only return path.
  [ -n "$target" ] || return 0
  [ "$target" != "$self" ] || return 0
  t3=$(t3_cmd) || { warn "no t3 command"; return 0; }
  # A delegated child already wakes its parent when its turn ends; a second wake would find nothing new.
  if [ -n "$self" ]; then
    parent=$(run_limited "${NOTIFY_TIMEOUT_SEC:-10}" "$t3" thread show --messages 0 --json "$self" |
      tr -d '\n' | grep -o '"parentThreadId": *"[^"]*"' | head -1 | sed 's/.*"\([^"]*\)"$/\1/')
    [ "$parent" != "$target" ] || return 0
  fi
  run_limited "${NOTIFY_TIMEOUT_SEC:-10}" "$t3" thread send "$target" "coordinator-notify: handoff $(physical "$dir/handoffs")/$(basename "$file")" >/dev/null ||
    warn "t3 thread send to $target failed"
}
notify
exit 0
