#!/bin/bash
# Reconcile a T3 worker's handoff and runtime result in its owner's thread.
set -u
. "$(dirname "$0")/lib.sh"
usage() {
  die 2 "usage: worker-complete.sh prepare <task-dir> | bind <task-dir> <receipt> <thread-id> <run-or-task-id> | handoff <task-dir> <handoff-path> [--pending] | exit <task-dir> <receipt> <thread-id> <run-or-task-id> <status> [--pending]"
}

[ $# -ge 2 ] || usage
cmd=$1 dir=$2; shift 2
task_dir "$dir"
dir=$(physical "$dir")
owner=${T3CODE_THREAD_ID:-}
[[ "$owner" =~ ^[^[:space:]]+$ ]] || die 2 "worker completion needs the owner's T3 thread"
receipt="" file="" pending=no runtime_status=-
if [ $# -gt 0 ] && [ "${!#}" = --pending ]; then
  case "$cmd" in handoff|exit) pending=yes; set -- "${@:1:$#-1}" ;; *) usage ;; esac
fi

valid_handoff() {
  local result
  case "$1" in *-to-sub-coordinator.md) ;; *) return 1 ;; esac
  [ -f "$1" ] && [ ! -L "$1" ] || return 1
  result=$("$SCRIPTS/notify-check.sh" "coordinator-notify: handoff $1" 2>/dev/null) || return 1
  [ "${result%/*}" = "$dir/handoffs" ] && [ "$(field "$result" to)" = sub-coordinator ] &&
    [ "$(field "$result" task)" = "${dir##*/}" ]
}

case "$cmd" in
  prepare)
    [ $# -eq 0 ] || usage
    T=$owner awk -F'\t' '$1=="sub-coordinator" && $8==ENVIRON["T"] && $11!~/^(stopped|failed)$/ { found=1 } END { exit !found }' "$dir/agents.tsv" ||
      die 1 "completion owner is not an active sub-coordinator of this task"
    mkdir -p "$dir/runs" || exit 1
    slot=$(mktemp -d "$dir/runs/completion.XXXXXX") || exit 1
    printf '%s\n' "$owner" > "$slot/owner" || exit 1
    printf '%s\n' "${slot##*/}"
    exit 0 ;;
  bind) [ $# -eq 3 ] || usage; receipt=$1 ;;
  handoff)
    [ $# -eq 1 ] || usage
    file=$1
    valid_handoff "$file" || die 1 "invalid worker handoff for this task"
    receipt=$(field "$file" completion)
    if [ -z "$receipt" ]; then printf 'result=legacy\nhandoff=%s\n' "$file"; exit 0; fi ;;
  exit)
    [ $# -eq 4 ] || usage
    receipt=$1 runtime_status=$4
    case "$runtime_status" in
      completed|failed|interrupted|cancelled|rolled_back) ;;
      *) die 2 "no terminal runtime status for this run" ;;
    esac ;;
  *) usage ;;
esac

[[ "$receipt" =~ ^completion\.[a-zA-Z0-9]+$ ]] || die 2 "invalid worker completion receipt"
slot=$dir/runs/$receipt
[ -f "$slot/owner" ] && [ "$(cat "$slot/owner")" = "$owner" ] || die 1 "completion receipt has a different owner or does not exist"
lock=$slot/.lock
tmp=""
trap 'rm -f "$tmp"; lock_drop "$lock"' EXIT
lock_take "$lock"

if [ "$cmd" = bind ]; then
  thread=$2 ref=$3
  [[ "$thread" =~ ^[^[:space:]]+$ && "$ref" =~ ^[^[:space:]]+$ ]] || die 2 "thread and run identifiers must be nonempty and have no whitespace"
else
  [ -s "$slot/binding" ] || die 1 "completion receipt is not yet bound to a recorded worker"
  read -r thread ref < "$slot/binding" || exit 1
  if [ "$cmd" = exit ] && { [ "$2" != "$thread" ] || [ "$3" != "$ref" ]; }; then
    die 1 "runtime result does not match the recorded worker run"
  fi
fi

row=$(T=$thread O=$owner awk -F'\t' '$1~/^(worker|reviewer)$/ && $8==ENVIRON["T"] && $10==ENVIRON["O"] { print; exit }' "$dir/agents.tsv")
[ -n "$row" ] || die 1 "no recorded worker with this thread and owner"
agent_row "$row"
if [ "$cmd" = bind ]; then
  binding="$thread $ref"
  if [ -f "$slot/binding" ]; then
    [ "$(cat "$slot/binding")" = "$binding" ] || die 1 "completion receipt is already bound to a different worker run"
  else
    tmp=$(mktemp "$slot/.binding.XXXXXX") && printf '%s\n' "$binding" > "$tmp" && mv "$tmp" "$slot/binding" || exit 1
  fi
  exit 0
fi

matches() {
  [ "$(field "$1" writer_thread)" = "$thread" ] && [ "$(field "$1" completion)" = "$receipt" ]
}
if [ "$cmd" = handoff ]; then
  matches "$file" || die 1 "handoff does not match the recorded worker run"
fi
if [ -s "$slot/result" ]; then printf 'result=already-handled\n'; exit 0; fi

if [ "$cmd" = exit ]; then
  for candidate in "$dir"/handoffs/*-to-sub-coordinator.md; do
    if valid_handoff "$candidate" && matches "$candidate"; then file=$candidate; break; fi
  done
fi

previous=$F11 state=$F11
if [ -n "$file" ]; then
  result=handoff; target=done
else
  result=missing-handoff
  case "$runtime_status" in cancelled|interrupted) target=stopped ;; *) target=failed ;; esac
fi
if [ "$pending" = no ]; then
  transition=$("$SCRIPTS/agent-set.sh" "$dir" "$thread" state "$target" --if-active) || exit 1
  read -r previous state <<< "$transition"
fi
if [ -z "$file" ] && [ "$previous" = stopped ]; then result=deliberately-stopped; fi
tmp=$(mktemp "$slot/.result.XXXXXX") || exit 1
{
  printf 'result=%s\nthread=%s\nreference=%s\nruntime_status=%s\nstate=%s\npending=%s\n' "$result" "$thread" "$ref" "$runtime_status" "$state" "$pending"
  if [ -n "$file" ]; then printf 'handoff=%s\n' "$file"; fi
} > "$tmp" && mv "$tmp" "$slot/result" || exit 1
cat "$slot/result"
