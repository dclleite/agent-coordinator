#!/bin/bash
# slot.sh take <task-dir> [<what>]   takes the one review slot for that task; refused while another open task holds it
# slot.sh give <task-dir>            gives it back; only the holder can
# slot.sh show                       the holder (task, what, since) or "free"
set -u
. "$(dirname "$0")/lib.sh"
usage() { die 2 "usage: slot.sh take <task-dir> [<what>] | give <task-dir> | show"; }
SLOT=$DATA/review-slot
holder() { [ -f "$SLOT" ] && cut -f1 "$SLOT" | head -1; }
# A holder whose task is closed or gone left the slot behind; the next taker frees it.
held_by_open() { local h; h=$(holder); [ -n "$h" ] && [ -f "$h/task.md" ] && [ "$(field "$h/task.md" status)" = open ]; }
same() { [ "$(physical "$1")" = "$(physical "$2")" ]; }

[ $# -ge 1 ] || usage
case "$1" in
show)
  [ $# -eq 1 ] || usage
  if held_by_open; then IFS=$'\t' read -r t what since < "$SLOT"; printf 'held by %s · %s · since %s\n' "$t" "$what" "$since"
  else echo free; fi ;;
take)
  [ $# -ge 2 ] && [ $# -le 3 ] || usage
  task_dir "$2"; d=$(physical "$2"); what=${3:-review}
  case "$what" in *$'\t'*|*$'\n'*) die 2 "what must be one line without tabs" ;; esac
  [ "$(field "$d/task.md" status)" = open ] || die 1 "not taken: $2 is closed"
  mkdir -p "$DATA" || die 1 "cannot write in $DATA"
  lock=$DATA/.review-slot.lock; trap 'lock_drop "$lock"' EXIT; lock_take "$lock"
  if held_by_open && ! same "$(holder)" "$d"; then
    IFS=$'\t' read -r t w since < "$SLOT"
    die 1 "refused: the review slot is held by $t ($w, since $since); wait for slot.sh give"
  fi
  h=$(holder); if [ -n "$h" ] && ! same "$h" "$d"; then echo "freed: $h left the slot behind (closed or gone)"; "$SCRIPTS/task-set.sh" "$h" review_slot no 2>/dev/null; fi
  printf '%s\t%s\t%s\n' "$d" "$what" "$(now)" > "$SLOT.tmp" && mv "$SLOT.tmp" "$SLOT" || die 1 "cannot write $SLOT"
  "$SCRIPTS/task-set.sh" "$d" review_slot yes || die 1 "slot taken but task.md not updated"
  echo "taken: $d ($what)" ;;
give)
  [ $# -eq 2 ] || usage
  task_dir "$2"; d=$(physical "$2")
  lock=$DATA/.review-slot.lock; trap 'lock_drop "$lock"' EXIT; lock_take "$lock"
  h=$(holder)
  [ -n "$h" ] && same "$h" "$d" || die 1 "not given: ${h:-nobody} holds the slot, not $2"
  rm -f "$SLOT"; "$SCRIPTS/task-set.sh" "$d" review_slot no
  echo "given back: $d" ;;
*) usage ;;
esac
