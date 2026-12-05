. "$(dirname "$0")/lib.sh"; mktask; S="$ROOT/scripts"; . "$S/lib.sh"
A=$($S/task-new.sh personal - a "Task A"); B=$($S/task-new.sh personal - b "Task B")
eq "free at first" free "$($S/slot.sh show)"
ok "A takes it" $S/slot.sh take "$A" "demo recording"
eq "task.md marks the holder" yes "$(field "$A/task.md" review_slot)"
ok "show names the holder" grep -q "^held by $A · demo recording · since " <<< "$($S/slot.sh show)"
ok "taking it again is fine for the holder" $S/slot.sh take "$A"
fails 1 "a second holder is refused" $S/slot.sh take "$B"
ok "the refusal names the holder" grep -q "held by $A" <<< "$($S/slot.sh take "$B" 2>&1)"
eq "B not marked" no "$(field "$B/task.md" review_slot)"
fails 1 "only the holder gives it back" $S/slot.sh give "$B"
ok "A gives it back" $S/slot.sh give "$A"
eq "free again" free "$($S/slot.sh show)"
eq "A unmarked" no "$(field "$A/task.md" review_slot)"
ok "B takes it" $S/slot.sh take "$B"
# A holder that closed without giving it back: the next taker frees it.
$S/task-set.sh "$B" status closed
eq "a closed holder shows as free" free "$($S/slot.sh show)"
ok "A takes it over" grep -q "^freed: .*/$(basename "$B") left the slot behind" <<< "$($S/slot.sh take "$A")"
eq "the closed task unmarked" no "$(field "$B/task.md" review_slot)"
fails 1 "a closed task cannot take it" $S/slot.sh take "$B"
fails 2 "not a task" $S/slot.sh take /nonexistent
fails 2 "bad usage" $S/slot.sh
# Two takers at once: exactly one wins.
$S/slot.sh give "$A" >/dev/null; C=$($S/task-new.sh personal - c "Task C")
( $S/slot.sh take "$A" >/dev/null 2>&1; echo $? > "$_TMPROOT/ra" ) & ( $S/slot.sh take "$C" >/dev/null 2>&1; echo $? > "$_TMPROOT/rc" ) & wait
eq "race: one winner" 1 "$(cat "$_TMPROOT/ra" "$_TMPROOT/rc" | grep -c '^0$')"
eq "race: one task marked" 1 "$(cat "$A/task.md" "$C/task.md" | grep -c '^review_slot: yes$')"
