. "$(dirname "$0")/lib.sh"; mktask; S=$ROOT/scripts
C=$S/worker-complete.sh
D=$($S/task-new.sh personal - demo "Worker completion demo")
owner() { T3CODE_THREAD_ID=owner "$C" "$@"; }
record() { "$S/agent-add.sh" "$D" "$1" codex gpt-6.2-sol medium "$PE/app" - - "$2" "${3:--}"; }
state() { awk -F '\t' -v thread="$1" '$8==thread {print $11}' "$D/agents.tsv"; }
value() { sed -n "s/^$1=//p" <<< "$2"; }
COORD_T3=$FAKES/t3; FAKE_LOG=$_TMPROOT/notifications; export COORD_T3 FAKE_LOG
cat > "$COORD_T3" <<'SH'
#!/bin/bash
case "$2" in
  show) printf '{"thread":{"parentThreadId":%s}}\n' "${FAKE_PARENT:-null}" ;;
  send) printf '%s\t%s\n' "$3" "$4" >> "$FAKE_LOG" ;;
esac
SH

fails 1 "only a sub-coordinator prepares a receipt" owner prepare "$D"
record sub-coordinator owner
record sub-coordinator other-owner
R=$(owner prepare "$D")
printf 'Acknowledge this harmless demo.\n' | "$S/request-add.sh" "$D" >/dev/null
printf 'Use --completion %s for the final handoff.\n' "$R" > "$_TMPROOT/context"
mkdir -p "$D/briefs"
"$S/brief-build.sh" --for codex "$D" "$_TMPROOT/context" > "$D/briefs/01-worker.md"
ok "harmless brief passes its check" "$S/brief-check.sh" "$D" "$D/briefs/01-worker.md"
F=$("$S/brief-check.sh" "$D" "$D/briefs/01-worker.md" &&
  printf 'Acknowledged the checked brief.\n' | T3CODE_THREAD_ID=fast "$S/handoff-write.sh" "$D" worker sub-coordinator --completion "$R")
eq "early handoff reaches its reserved owner before worker row exists" "owner	coordinator-notify: handoff $F" "$(cat "$FAKE_LOG")"
fails 1 "reconciliation waits for binding" owner handoff "$D" "$F"
record worker fast owner
ok "bind the recorded run" owner bind "$D" "$R" fast run-first
fails 1 "the binding cannot change" owner bind "$D" "$R" fast run-next
fails 1 "an unrelated owner cannot consume it" env T3CODE_THREAD_ID=other-owner "$C" handoff "$D" "$F"
fails 1 "a different run cannot consume it" owner exit "$D" "$R" fast run-next completed
out=$(owner exit "$D" "$R" fast run-first completed)
eq "matching terminal result finds the checked handoff" "$F" "$(value handoff "$out")"
eq "successful worker state" done "$(state fast)"
eq "the queued handoff notification cannot complete it twice" already-handled "$(value result "$(owner handoff "$D" "$F")")"
eq "a repeated terminal result cannot complete it twice" already-handled "$(value result "$(owner exit "$D" "$R" fast run-first completed)")"

R=$(owner prepare "$D")
record worker missing owner
owner bind "$D" "$R" missing run-missing
printf 'Wrong worker.\n' | T3CODE_THREAD_ID=fast "$S/handoff-write.sh" "$D" worker sub-coordinator --completion "$R" > "$_TMPROOT/wrong"
fails 1 "another worker's handoff does not count" owner handoff "$D" "$(cat "$_TMPROOT/wrong")"
fails 2 "a timeout or question leaves the worker active" owner exit "$D" "$R" missing run-missing waiting
eq "worker stays active while the runtime waits" running "$(state missing)"
out=$(owner exit "$D" "$R" missing run-missing completed)
eq "terminal run without handoff is visible to owner" missing-handoff "$(value result "$out")"
eq "terminal result preserves the runtime status" completed "$(value runtime_status "$out")"
eq "terminal run without handoff updates the row" failed "$(state missing)"
eq "terminal result is stored for the owner" "$out" "$(cat "$D/runs/$R/result")"

for spec in 'cancelled running missing-handoff stopped' 'interrupted stopped deliberately-stopped stopped' 'failed running missing-handoff failed'; do
  read -r status before result after <<< "$spec"
  R=$(owner prepare "$D")
  record worker "$status" owner
  "$S/agent-set.sh" "$D" "$status" state "$before"
  owner bind "$D" "$R" "$status" run-first
  out=$(owner exit "$D" "$R" "$status" run-first "$status")
  eq "$status is distinguished" "$result/$status/$after" "$(value result "$out")/$(value runtime_status "$out")/$(state "$status")"
done

R=$(owner prepare "$D")
record worker delegated owner
owner bind "$D" "$R" delegated task-first
: > "$FAKE_LOG"
F=$(printf 'Delegated.\n' | T3CODE_THREAD_ID=delegated FAKE_PARENT='"owner"' "$S/handoff-write.sh" "$D" worker sub-coordinator --completion "$R")
ok "native completion does not send a second wake" test ! -s "$FAKE_LOG"
(owner handoff "$D" "$F" --pending > "$_TMPROOT/from-handoff") &
(owner exit "$D" "$R" delegated task-first completed --pending > "$_TMPROOT/from-runtime") &
wait
eq "concurrent signals produce one completed handoff" 1 "$(grep -hxc 'result=handoff' "$_TMPROOT/from-handoff" "$_TMPROOT/from-runtime" | awk '{ n+=$1 } END { print n }')"
eq "queued follow-up keeps the worker running" running "$(state delegated)"
R=$(owner prepare "$D")
owner bind "$D" "$R" delegated task-later
F=$(printf 'Follow-up.\n' | T3CODE_THREAD_ID=delegated "$S/handoff-write.sh" "$D" worker sub-coordinator --completion "$R")
eq "an earlier receipt does not consume a queued handoff" handoff "$(value result "$(owner handoff "$D" "$F")")"
F=$(printf 'Legacy service report.\n' | T3CODE_THREAD_ID=service "$S/handoff-write.sh" "$D" service sub-coordinator)
eq "legacy handoffs retain their normal path" legacy "$(value result "$(owner handoff "$D" "$F")")"

if [ "${1:-}" = --demo ] && [ "$FAIL" -eq 0 ]; then
  printf 'Fixture: harmless brief checked; handoff arrived before worker registration; one result, worker %s.\n' "$(state fast)"
  printf 'Fixture: run completed without a matching handoff; owner received result=missing-handoff, worker %s.\n' "$(state missing)"
fi
