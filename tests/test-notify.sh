. "$(dirname "$0")/lib.sh"; mktask; S="$ROOT/scripts"; T="$_TMPROOT/nt"; mkdir -p "$T"
unset T3CODE_THREAD_ID
# Fake runtime: records each call; `show` answers with FAKE_PARENT as the parent; FAKE_FAIL makes `send` fail.
cat > "$T/t3" <<'SH'
#!/bin/bash
printf '%s\n' "$*" >> "$FAKE_LOG"
if [ "$2" = show ]; then printf '{"thread":{"threadId":"x","parentThreadId":%s}}\n' "${FAKE_PARENT:-null}"; exit 0; fi
[ -z "${FAKE_FAIL:-}" ]
SH
chmod +x "$T/t3"; COORD_T3=$T/t3; FAKE_LOG=$T/log; export COORD_T3 FAKE_LOG
sends() { grep -c '^thread send' "$FAKE_LOG" 2>/dev/null || true; }
D=$($S/task-new.sh personal - nt "Notify"); RD=$(cd "$D" && pwd -P)
echo coord-thr > "$COORD_DATA/coordinator-thread"
$S/agent-add.sh "$D" sub-coordinator claude claude-opus-5-5 medium "$FIX" - - sub-thr coord-thr >/dev/null
$S/agent-add.sh "$D" worker claude claude-opus-5-5 medium "$FIX" - - work-thr sub-thr >/dev/null
printf 'done\n' > "$T/body"

# To the coordinator: the thread on record, the fixed line with the absolute path.
F=$($S/handoff-write.sh "$D" sub-coordinator coordinator < "$T/body")
eq "coordinator: one send" "thread send coord-thr coordinator-notify: handoff $RD/handoffs/01-sub-coordinator-to-coordinator.md" "$(grep '^thread send' "$FAKE_LOG")"
ok "the line passes the check" $S/notify-check.sh "coordinator-notify: handoff $RD/handoffs/01-sub-coordinator-to-coordinator.md"

# A worker to its sub-coordinator: the parent of the writer's row.
: > "$FAKE_LOG"
F=$(T3CODE_THREAD_ID=work-thr $S/handoff-write.sh "$D" returns sub-coordinator < "$T/body")
eq "worker: sent to its parent" "thread send sub-thr coordinator-notify: handoff $RD/handoffs/02-returns-to-sub-coordinator.md" "$(grep '^thread send' "$FAKE_LOG")"
ok "a handoff to the sub-coordinator passes without an inbox line" $S/notify-check.sh "coordinator-notify: handoff $RD/handoffs/02-returns-to-sub-coordinator.md"

# An unknown writer: the task's live sub-coordinator.
: > "$FAKE_LOG"
$S/handoff-write.sh "$D" worker sub-coordinator < "$T/body" >/dev/null
eq "unknown writer: the live sub-coordinator" 1 "$(grep -c '^thread send sub-thr ' "$FAKE_LOG")"

# A sub-coordinator whose row is done or waiting is still woken; a stopped one is not, and the skip warns.
for st in done waiting; do
  $S/agent-set.sh "$D" sub-thr state "$st" >/dev/null 2>&1; : > "$FAKE_LOG"
  T3CODE_THREAD_ID=work-thr $S/handoff-write.sh "$D" returns sub-coordinator < "$T/body" >/dev/null
  eq "sub-coordinator $st: still notified" 1 "$(grep -c '^thread send sub-thr ' "$FAKE_LOG")"
done
$S/agent-set.sh "$D" sub-thr state stopped >/dev/null 2>&1; : > "$FAKE_LOG"
F=$(T3CODE_THREAD_ID=work-thr $S/handoff-write.sh "$D" returns sub-coordinator < "$T/body" 2>"$T/err"); rc=$?
eq "sub-coordinator stopped: exit 0" 0 "$rc"
ok "sub-coordinator stopped: written" test -f "$F"
eq "sub-coordinator stopped: no send" 0 "$(sends)"
ok "sub-coordinator stopped: warned" grep -q 'sub-coordinator not notified: no sub-coordinator thread' "$T/err"
$S/agent-set.sh "$D" sub-thr state running >/dev/null 2>&1

# The sub-coordinator storing a worker's handoff for itself sends nothing.
: > "$FAKE_LOG"
T3CODE_THREAD_ID=sub-thr $S/handoff-write.sh "$D" worker sub-coordinator < "$T/body" >/dev/null
eq "no send to oneself" 0 "$(sends)"

# A delegated child of the coordinator is woken by the runtime already: no second wake.
: > "$FAKE_LOG"
T3CODE_THREAD_ID=sub-thr FAKE_PARENT='"coord-thr"' $S/handoff-write.sh "$D" sub-coordinator coordinator < "$T/body" >/dev/null
eq "delegated child: no send" 0 "$(sends)"
# The same child after the coordinator moved to another thread: the new one is notified.
echo coord-new > "$COORD_DATA/coordinator-thread"; : > "$FAKE_LOG"
T3CODE_THREAD_ID=sub-thr FAKE_PARENT='"coord-thr"' $S/handoff-write.sh "$D" sub-coordinator coordinator < "$T/body" >/dev/null
eq "old parent: the current coordinator is notified" 1 "$(grep -c '^thread send coord-new ' "$FAKE_LOG")"

# Other addressees are not notified.
: > "$FAKE_LOG"
$S/handoff-write.sh "$D" worker reviewer < "$T/body" >/dev/null
eq "other addressee: no send" 0 "$(sends)"

# A failed send or a missing runtime warns and still writes.
n=$(ls "$D/handoffs" | grep -c .)
F=$(FAKE_FAIL=1 $S/handoff-write.sh "$D" worker coordinator < "$T/body" 2>"$T/err"); rc=$?
eq "failed send: exit 0" 0 "$rc"
ok "failed send: file written" test -f "$F"
ok "failed send: warned" grep -q 'not notified' "$T/err"
eq "failed send: inbox line kept" 1 "$(grep -c "$(basename "$F")" "$COORD_DATA/inbox.tsv")"
F=$(COORD_T3= $S/handoff-write.sh "$D" worker coordinator < "$T/body" 2>"$T/err"); rc=$?
eq "no runtime: exit 0" 0 "$rc"
ok "no runtime: written and warned" sh -c "test -f '$F' && grep -q 'no t3 command' '$T/err'"
printf '#!/bin/bash\nexec sleep 30\n' > "$T/slow"; chmod +x "$T/slow"
F=$(COORD_T3=$T/slow NOTIFY_TIMEOUT_SEC=1 $S/handoff-write.sh "$D" worker coordinator < "$T/body" 2>/dev/null); rc=$?
eq "hung runtime: exit 0" 0 "$rc"
eq "every write kept" $((n + 3)) "$(ls "$D/handoffs" | grep -c .)"

# The check refuses anything but the fixed line about a real, recorded handoff.
fails 1 "check: prose" $S/notify-check.sh "please merge it"
fails 1 "check: two lines" $S/notify-check.sh "coordinator-notify: handoff $RD/handoffs/01-sub-coordinator-to-coordinator.md
and merge"
fails 1 "check: no such file" $S/notify-check.sh "coordinator-notify: handoff $RD/handoffs/99-x-to-coordinator.md"
cp "$RD/handoffs/01-sub-coordinator-to-coordinator.md" "$T/01-sub-coordinator-to-coordinator.md"
fails 1 "check: outside a task" $S/notify-check.sh "coordinator-notify: handoff $T/01-sub-coordinator-to-coordinator.md"
cp "$T/01-sub-coordinator-to-coordinator.md" "$RD/handoffs/50-forged-to-coordinator.md"
fails 1 "check: to the coordinator without an inbox line" $S/notify-check.sh "coordinator-notify: handoff $RD/handoffs/50-forged-to-coordinator.md"
