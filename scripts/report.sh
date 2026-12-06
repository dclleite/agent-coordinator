#!/bin/bash
# report.sh [--peek] [--until <time>]  ->  one line per unseen handoff to the coordinator, its "Needs the developer"
#   section, or "nothing new"; --until leaves later handoffs unseen (the panel sends the newest one it showed)
set -u
. "$(dirname "$0")/lib.sh"
USAGE="usage: report.sh [--peek] [--until <time>]"
peek=0 upto=""
while [ $# -gt 0 ]; do
  case "$1" in
    --peek) peek=1; shift ;;
    --until) [ $# -ge 2 ] || die 2 "$USAGE"; upto=$2; shift 2
      case "$upto" in
        [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T[0-9][0-9]:[0-9][0-9]:[0-9][0-9]Z) ;;
        [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T[0-9][0-9]:[0-9][0-9]:[0-9][0-9][+-][0-9][0-9]:[0-9][0-9]) ;;
        *) die 2 "--until takes a time such as 2026-01-31T09:00:00+00:00" ;;
      esac ;;
    *) die 2 "$USAGE" ;;
  esac
done
# Body lines after the frontmatter.
body() { awk 'NR==1 && $0=="---" { fm=1; next } fm && $0=="---" { fm=0; next } !fm' "$1"; }
needs() { body "$1" | awk '$0=="## Needs the developer" { on=1; print; next } on && /^## / { exit } on' |
  awk '{ l[NR]=$0 } NF { last=NR } END { for (i=1; i<=last; i++) print l[i] }'; }
# Unseen inbox lines, only those written at or before --until when it is given (times compared as instants).
unseen() { awk -F'\t' -v u="$upto" '
  function epoch(t,   y, m, d, s, o, a) {
    if (length(t) != 20 && length(t) != 25) return -1
    y = substr(t, 1, 4) + 0; m = substr(t, 6, 2) + 0; d = substr(t, 9, 2) + 0
    s = substr(t, 12, 2) * 3600 + substr(t, 15, 2) * 60 + substr(t, 18, 2)
    o = 0; if (length(t) == 25) { o = substr(t, 21, 2) * 3600 + substr(t, 24, 2) * 60; if (substr(t, 20, 1) == "+") o = -o }
    y -= (m <= 2); a = (m > 2) ? m - 3 : m + 9
    return (y * 365 + int(y / 4) - int(y / 100) + int(y / 400) + int((153 * a + 2) / 5) + d - 1) * 86400 + s + o }
  BEGIN { lim = (u == "") ? -1 : epoch(u) }
  $5 == "0" && (u == "" || ((e = epoch($1)) >= 0 && e <= lim))' "$1"; }
# The first non-empty line outside the section, without heading marks.
first_line() { body "$1" | awk '$0=="## Needs the developer" { skip=1; next } skip && /^## / { skip=0 }
  !skip && NF { sub(/^#+[ \t]*/, ""); print; exit }'; }

# report_root <data root>: its unseen lines, marked seen unless --peek; prints nothing when it has none.
report_root() {
  # Not local: the EXIT trap runs after the function has returned. Each call runs in a subshell of its own.
  root=$1 inbox=$1/inbox.tsv lock=$1/.inbox.lock seen="" shown=0
  [ -s "$inbox" ] && grep -q $'\t0$' "$inbox" || return 0
  trap 'rm -f "$seen"; lock_drop "$lock"' EXIT
  [ "$peek" = 1 ] || lock_take "$lock"
  seen=$(mktemp "$root/.report.XXXXXX") || die 1 "cannot write in $root"
  while IFS= read -r line || [ -n "$line" ]; do
    split_row "$line"
    [ "${F5:-}" = 0 ] || continue
    rel=$F2 file=$F3 from=$F4
    # A task whose scope moved between data roots keeps its old lines here.
    dir=$(task_at "$F2" "$root") h=$dir/handoffs/$F3
    printf '%s\t%s\n' "$rel" "$file" >> "$seen"
    shown=$((shown + 1))
    if [ ! -f "$h" ]; then echo "$rel · $from: (handoff not found: $file)"; continue; fi
    if [ -f "$dir/task.md" ]; then
      k=$(field "$dir/task.md" key); [ -n "$k" ] && [ "$k" != "-" ] || k=$(basename "$dir")
    else k=$(basename "$dir"); fi
    echo "$k · $from: $(first_line "$h")"
    section=$(needs "$h")
    [ -z "$section" ] || printf '%s\n' "$section"
    [ "$peek" = 0 ] && [ -f "$dir/task.md" ] || continue
    [ "$from" = sub-coordinator ] && [ -n "$section" ] && "$SCRIPTS/task-set.sh" "$dir" needs_developer yes >&2
    # A fast worker (launched by the coordinator itself) is done. A sub-coordinator waits: its thread lives until
    # cleanup, and a done row would stop its workers' handoffs from waking it. An interim handoff changes nothing.
    case "$from" in sub-coordinator) state=waiting ;; worker) state=done ;; *) continue ;; esac
    case "$(first_line "$h")" in Interim:*) continue ;; esac
    thread=$(R=$from awk -F'\t' '$1==ENVIRON["R"] && (ENVIRON["R"]=="sub-coordinator" || NF<10 || $10=="-") &&
      $11!="failed" && $11!="stopped" { t=$8 } END { print t }' "$dir/agents.tsv" 2>/dev/null)
    [ -z "$thread" ] || "$SCRIPTS/agent-set.sh" "$dir" "$thread" state "$state" >&2
  done < <(unseen "$inbox")
  [ "$shown" -gt 0 ] && [ "$peek" = 0 ] || return 0
  tmp=$(mktemp "$root/.inbox.XXXXXX") || die 1 "cannot write in $root"
  awk -F'\t' -v OFS='\t' 'NR==FNR { s[$1 FS $2]=1; next } $5=="0" && (($2 FS $3) in s) { $5="1" } { print }' \
    "$seen" "$inbox" > "$tmp" && mv "$tmp" "$inbox"
}

out=""
for r in "${DATA_ROOTS[@]}"; do
  # A subshell per root: each holds its own lock and cleans up after itself.
  part=$(report_root "$r") || exit $?
  [ -z "$part" ] || out=${out:+$out$'\n'}$part
done
[ -n "$out" ] || { echo "nothing new"; exit 0; }
printf '%s\n' "$out"
[ "$peek" = 0 ] || exit 0
"$SCRIPTS/board.sh" >/dev/null 2>&1 || echo "board not rebuilt"
