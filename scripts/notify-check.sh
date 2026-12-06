#!/bin/bash
# notify-check.sh '<message>'  ->  exit 0 and the handoff path when the message is a notify handoff-write.sh sent;
#   exit 1 otherwise, and the message is then the developer's words (AGENTS.md rule 3).
set -u
. "$(dirname "$0")/lib.sh"
[ $# -eq 1 ] || die 2 "usage: notify-check.sh '<message>'"
msg=${1%$'\n'}
case "$msg" in *$'\n'*) die 1 "not a notify: more than one line" ;; esac
case "$msg" in "coordinator-notify: handoff /"*) ;; *) die 1 "not a notify: not the fixed line" ;; esac
f=${msg#coordinator-notify: handoff }
[ -f "$f" ] || die 1 "not a notify: no file $f"
hdir=$(physical "${f%/*}"); name=${f##*/}
root=$(root_of "$hdir")
case "$hdir" in "$(physical "${root:-/nonexistent}")"/tasks/*/*/handoffs) ;; *) die 1 "not a notify: $f is not in a task's handoffs" ;; esac
[[ "$name" =~ ^[0-9]+-[a-z0-9-]+-to-([a-z0-9-]+)\.md$ ]] || die 1 "not a notify: $name is not a handoff name"
to=${BASH_REMATCH[1]}
if [ "$to" = coordinator ]; then
  rel=$(task_rel "${hdir%/handoffs}")
  # A line written before the data root moved stays in the inbox it was written to.
  for r in "${DATA_ROOTS[@]}"; do cat "$r/inbox.tsv" 2>/dev/null; done | awk -F'\t' -v r="$rel" -v n="$name" '$2==r && $3==n {f=1} END {exit !f}' ||
    die 1 "not a notify: $name has no inbox line"
fi
echo "$hdir/$name"
