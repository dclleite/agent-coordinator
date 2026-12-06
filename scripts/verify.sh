#!/bin/bash
# verify.sh [<task-dir>|--all]  ->  one line per place a task record disagrees with the tracker or the merge-request host
# verify.sh --contexts <company-path> <personal-path> [<codex-home>]  ->  local shell and snapshot checks
# Open tasks by default; --all adds the closed ones. Read-only: it never writes the tracker, the host or the records.
# Exit 0 when nothing disagrees, 1 when something does; a ticket or MR that could not be asked reads unknown, never a mismatch.
set -u
. "$(dirname "$0")/lib.sh"
if [ "${1:-}" = --contexts ]; then
  shift
  exec "$SCRIPTS/contexts.sh" verify "$@"
fi
usage="usage: verify.sh [<task-dir>|--all] | --contexts <company-path> <personal-path> [<codex-home>]"
[ $# -le 1 ] || die 2 "$usage"
conf=$DATA/config/verify.tsv
secs=${VERIFY_TIMEOUT_SEC:-15}
if command -v timeout >/dev/null 2>&1; then run=(timeout "$secs")
elif command -v gtimeout >/dev/null 2>&1; then run=(gtimeout "$secs")
elif command -v perl >/dev/null 2>&1; then run=(perl -e 'alarm shift @ARGV; exec @ARGV' "$secs")
else run=(env); fi

dirs=()
case "${1:-}" in
  ''|--all)
    while IFS= read -r f <&3; do
      [ -f "$f" ] || continue
      [ "${1:-}" = --all ] || [ "$(field "$f" status)" = open ] || continue
      dirs+=("${f%/task.md}")
    done 3< <(each_task task.md) ;;
  -*) die 2 "$usage" ;;
  *) task_dir "$1"; dirs=("$1") ;;
esac

conf_rows() { [ -f "$conf" ] && awk -F'\t' -v k="$1" '!/^#/ && $1==k' "$conf"; }
mismatches=0 unknowns=0 checked=0 refs=0
mismatch() { mismatches=$((mismatches+1)); printf 'mismatch: %s\n' "$1"; }
unknown() { unknowns=$((unknowns+1)); printf 'unknown: %s\n' "$1"; }
compact() { tr -d '\n' | sed 's/\\"//g'; }
# json_str <key> <text>: the first string value of that key.
json_str() { printf '%s' "$2" | grep -o "\"$1\": *\"[^\"]*\"" | head -1 | sed 's/.*"\([^"]*\)"$/\1/'; }

# Tracker: asked once whether acli is logged in, and to which site.
acli_state=""
acli_site() {
  [ -n "$acli_state" ] && { printf '%s' "$acli_state"; return; }
  if ! command -v acli >/dev/null 2>&1; then acli_state="!acli is not installed"
  else
    local out; out=$("${run[@]}" acli jira auth status </dev/null 2>&1) || out=""
    acli_state=$(printf '%s\n' "$out" | sed -n 's/^ *Site: *//p' | head -1)
    [ -n "$acli_state" ] || acli_state="!acli is not logged in"
  fi
  printf '%s' "$acli_state"
}

# ticket <name> <dir> <key> <status> <stage>
ticket() {
  local name=$1 dir=$2 key=$3 status=$4 stage=$5 site want out cat sname
  want=$(conf_rows tracker | awk -F'\t' -v p="${key%%-*}" '$2==p {print $3; exit}')
  [ -n "$want" ] || { unknown "$name: ticket $key: no tracker row for ${key%%-*} in config/verify.tsv"; return; }
  site=$(acli_site)
  case "$site" in !*) unknown "$name: ticket $key: ${site#!}"; return ;; esac
  [ "$site" = "$want" ] || { unknown "$name: ticket $key: acli is logged in to $site, not $want"; return; }
  if ! out=$("${run[@]}" acli jira workitem view "$key" --fields status --json </dev/null 2>/dev/null); then
    # Logged in to the right site and still refused: the key does not exist there, or is hidden from this account.
    mismatch "$name: ticket $key does not resolve on $want"; return
  fi
  out=$(printf '%s' "$out" | compact)
  cat=$(json_str key "$(printf '%s' "$out" | grep -o '"statusCategory": *{[^}]*}' | head -1)")
  sname=$(json_str name "$(printf '%s' "$out" | grep -o '"status": *{[^{}]*' | head -1)")
  [ -n "$cat" ] || { unknown "$name: ticket $key: no status in the tracker's answer"; return; }
  if [ "$cat" = done ] && [ "$status" = open ]; then
    mismatch "$name: ticket $key is done (${sname:-$cat}) and the task is open; if it is finished: scripts/task-set.sh $dir stage done"
  elif [ "$cat" != done ] && [ "$status" = closed ] && [ "$stage" = done ]; then
    mismatch "$name: the task is done and ticket $key is still ${sname:-$cat}; the ticket is the developer's to move"
  fi
}

# Hosts that did not answer are not asked again in this run.
dead_hosts=""
# mr <name> <dir> <ref> <status> <stage>
mr() {
  local name=$1 dir=$2 ref=$3 status=$4 stage=$5 host path iid out err state pipe
  case "$ref" in
    http://*|https://*)
      host=${ref#*://}; host=${host%%/*}
      path=${ref#*://*/}; iid=${path##*/-/merge_requests/}; path=${path%%/-/merge_requests/*}; iid=${iid%%[!0-9]*} ;;
    *!*) host=$(conf_rows mr-host | awk -F'\t' '{print $2; exit}'); path=${ref%%!*}; iid=${ref#*!}; iid=${iid%%[!0-9]*} ;;
    *) mismatch "$name: merge request '$ref' is neither a URL nor group/project!<n>"; return ;;
  esac
  [ -n "$path" ] && [ -n "$iid" ] && [ "$path" != "$ref" ] || { mismatch "$name: merge request '$ref' is neither a URL nor group/project!<n>"; return; }
  [ -n "$host" ] || { unknown "$name: MR $ref: no mr-host row in config/verify.tsv"; return; }
  conf_rows mr-host | awk -F'\t' -v h="$host" '$2==h {f=1} END {exit !f}' ||
    { unknown "$name: MR $ref: $host is not an mr-host in config/verify.tsv"; return; }
  command -v glab >/dev/null 2>&1 || { unknown "$name: MR $ref: glab is not installed"; return; }
  case " $dead_hosts " in *" $host "*) unknown "$name: MR $ref: $host did not answer"; return ;; esac
  err=$(mktemp "${TMPDIR:-/tmp}/verify.XXXXXX")
  if ! out=$("${run[@]}" glab api --hostname "$host" "projects/${path//\//%2F}/merge_requests/$iid" </dev/null 2>"$err"); then
    if grep -q '404' "$err"; then mismatch "$name: MR $ref does not resolve on $host"
    else
      grep -qE '401|403|[Uu]nauthenticated|[Uu]nauthorized' "$err" || dead_hosts="$dead_hosts $host"
      unknown "$name: MR $ref: $host could not be asked ($(tr -s ' \n' '  ' < "$err" | sed -e 's/^ *ERROR *//' -e 's/^[A-Za-z]* "[^"]*": *//' -e 's/ *$//' | cut -c1-80))"
    fi
    rm -f "$err"; return
  fi
  rm -f "$err"
  out=$(printf '%s' "$out" | compact)
  state=$(json_str state "$out")
  pipe=$(json_str status "$(printf '%s' "$out" | grep -o '"head_pipeline": *{[^{}]*' | head -1)")
  case "$state" in
    merged)
      case "$stage" in intake|align|build|review|demo|developer-review)
        [ "$status" = open ] && mismatch "$name: MR $ref is merged and the task is still at $stage; if so: scripts/task-set.sh $dir stage watch" ;;
      esac ;;
    closed) [ "$status" = open ] && mismatch "$name: MR $ref was closed without merging and the task is open at $stage" ;;
    opened|locked)
      [ "$status" = closed ] && mismatch "$name: MR $ref is still open and the task is closed"
      [ "$status" = open ] && [ "$pipe" = failed ] && printf 'note: %s: MR %s is open and its pipeline failed\n' "$name" "$ref" ;;
    *) unknown "$name: MR $ref: no state in the host's answer" ;;
  esac
}

for d in "${dirs[@]}"; do
  f=$d/task.md; name=$(basename "$d"); checked=$((checked+1))
  key=$(field "$f" key); status=$(field "$f" status); stage=$(field "$f" stage)
  if [ -n "$key" ] && [ "$key" != - ]; then refs=$((refs+1)); ticket "$name" "$d" "$key" "$status" "$stage"; fi
  # A note in parentheses after an MR may hold commas of its own.
  list=$(field "$f" merge_requests | sed 's/([^)]*)//g')
  IFS=, read -r -a mrs <<< "$list"
  for m in "${mrs[@]+"${mrs[@]}"}"; do
    m=$(printf '%s' "$m" | sed 's/^ *//' | cut -d' ' -f1)
    [ -n "$m" ] || continue
    refs=$((refs+1)); mr "$name" "$d" "$m" "$status" "$stage"
  done
done
echo "checked $checked tasks, $refs tickets and merge requests: $mismatches mismatches, $unknowns unknown"
[ "$mismatches" -eq 0 ]
