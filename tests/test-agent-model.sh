. "$(dirname "$0")/lib.sh"; mktask; S="$ROOT/scripts"
# agent-add.sh accepts a model and effort only as a tier of model.sh, with the ledger line that tier needs.
D=$($S/task-new.sh personal - tiers "Tiers")
add() { $S/agent-add.sh "$D" worker "$1" "$2" "$3" "$PE/app" - - "$4"; }
ok "default passes" add claude claude-opus-5-5 medium thr_d
fails 1 "escalated without a ledger line refused" add claude claude-opus-5-5 high thr_e
$S/ledger.sh "$D" escalation "escalated: flaky test needs more thought"
ok "escalated with an escalation line passes" add claude claude-opus-5-5 high thr_e
fails 1 "planning without the developer's word refused" add claude claude-fable-5-2 medium thr_p
$S/ledger.sh "$D" escalation "planning: I think it helps"
fails 1 "planning with an agent's own reason still refused" add claude claude-fable-5-2 medium thr_p
$S/ledger.sh "$D" escalation "planning, on the developer's word: design pass"
ok "planning on the developer's word passes" add claude claude-fable-5-2 medium thr_p
fails 1 "a model outside the table refused" add claude some-other-model medium thr_x
fails 1 "the right model with an effort outside the table refused" add claude claude-opus-5-5 low thr_x
fails 1 "a provider without a table refused" add localmodel m medium thr_x
ok "the refusal says what to run" sh -c "'$S/agent-add.sh' '$D' worker claude nope medium '$PE/app' - - thr_x 2>&1 | grep -q 'model.sh claude default'"
eq "only the accepted rows" "thr_d thr_e thr_p" "$(cut -f8 "$D/agents.tsv" | paste -sd' ' -)"
# The account check still runs first: a personal account on a company task is refused whatever its tier.
C=$($S/task-new.sh company ACME-7 acct "Account")
fails 1 "account check kept" $S/agent-add.sh "$C" worker codex gpt-6.2-sol medium "$CO/team/service" - - thr_c
# A provider tuned only in the local table: escalated derived from default still needs the ledger line.
printf 'fresh\tdefault\tf-1\tmedium\n' > "$COORD_DATA/config/models.tsv"
printf 'fresh\tpersonal\t-\t-\t-\t-\n' >> "$COORD_DATA/config/providers.tsv"
F=$($S/task-new.sh personal - fresh "Fresh")
ok "a local default passes" $S/agent-add.sh "$F" worker fresh f-1 medium "$PE/app" - - thr_f1
fails 1 "a derived escalated without a line refused" $S/agent-add.sh "$F" worker fresh f-1 high "$PE/app" - - thr_f2

# board.sh --live flags a running thread whose runtime model differs from its row.
B=$($S/task-new.sh personal - live "Live")
$S/agent-add.sh "$B" worker claude claude-opus-5-5 medium "$PE/app" - - thr_same
$S/agent-add.sh "$B" worker claude claude-opus-5-5 medium "$PE/app" - - thr_diff
$S/agent-add.sh "$B" worker claude claude-opus-5-5 medium "$PE/app" - - thr_none
T=$_TMPROOT/bin; mkdir -p "$T"
cat > "$T/t3" <<'F'
#!/bin/bash
for a; do id=$a; done
case $id in thr_diff) m='"model":"claude-sonnet-5-5",' ;; thr_none) m="" ;; *) m='"model":"claude-opus-5-5",' ;; esac
printf '{"thread":{"threadId":"%s","status":"running",%s"settled":false},"messages":[]}\n' "$id" "$m"
F
chmod +x "$T/t3"
eq "live model" claude-sonnet-5-5 "$(COORD_T3=$T/t3 $S/live.sh --model thr_diff)"
eq "live model missing: unknown" unknown "$(COORD_T3=$T/t3 $S/live.sh --model thr_none)"
eq "live model without a runtime: unknown" unknown "$(COORD_T3= $S/live.sh --model thr_diff)"
COORD_T3=$T/t3 $S/board.sh --live >/dev/null
M=$COORD_DATA/board.md
ok "a different model is flagged" grep -q '^- model-mismatch: live: worker thr_diff is recorded on claude-opus-5-5 and its thread runs claude-sonnet-5-5$' "$M"
eq "only that thread of the task" 1 "$(grep -c "model-mismatch: live:" "$M")"
$S/board.sh >/dev/null
fails 1 "without --live no model flag" grep -q 'model-mismatch' "$M"
