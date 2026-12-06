# Sourced by every script. COORD_ROOT overrides the root (tests use it).
# Records are owner-only; what the scripts launch for the caller (agents, services) gets CALLER_UMASK back.
CALLER_UMASK=$(umask)
umask 077
SCRIPTS=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)
if [ -n "${COORD_ROOT:-}" ]; then ROOT=$COORD_ROOT; else ROOT=$(cd "$SCRIPTS/.." && pwd -P); fi
die() { local code=$1; shift; echo "$*" >&2; exit "$code"; }

# LOCAL_DATA is the folder's own .private, which git ignores; a git worktree shares the main checkout's.
# DATA is the data root: LOCAL_DATA, or the folder .private/data-root names (scripts/data-root.sh).
# When they differ, LOCAL_DATA keeps only the tasks of scopes open to personal accounts, and DATA all the rest.
# COORD_DATA and COORD_LOCAL_DATA override both; the pointer is then not read, and COORD_DATA alone is refused when it exists.
LOCAL_DATA=$ROOT/.private
if [ ! -d "$LOCAL_DATA" ]; then
  _common=$(cd "$ROOT" 2>/dev/null && git rev-parse --git-common-dir 2>/dev/null) || _common=""
  case "$_common" in /*/.git) [ -d "${_common%/.git}/.private" ] && LOCAL_DATA=${_common%/.git}/.private ;; esac
fi
if [ -n "${COORD_DATA:-}" ]; then
  # Alone, it would read one place and hide the other's tasks from every reader.
  [ -n "${COORD_LOCAL_DATA:-}" ] || [ ! -f "$LOCAL_DATA/data-root" ] ||
    die 2 "COORD_DATA is set without COORD_LOCAL_DATA while $LOCAL_DATA/data-root names the data root: unset COORD_DATA, or set both"
  DATA=$COORD_DATA; LOCAL_DATA=${COORD_LOCAL_DATA:-$COORD_DATA}
elif [ -f "$LOCAL_DATA/data-root" ]; then
  DATA=; read -r DATA < "$LOCAL_DATA/data-root" || true
  # A missing root must stop every script: falling back to the folder would hide every company record.
  case "$DATA" in /*) [ -d "$DATA" ] || die 2 "the data root $DATA named in $LOCAL_DATA/data-root does not exist" ;;
    *) die 2 "$LOCAL_DATA/data-root must hold one absolute path" ;; esac
else
  DATA=$LOCAL_DATA
fi
DATA_ROOTS=("$DATA"); [ "$LOCAL_DATA" = "$DATA" ] || DATA_ROOTS+=("$LOCAL_DATA")

# The configured account kind, or empty if the provider has no valid one.
stated_kind() {
  local providers=$DATA/config/providers.tsv
  [ -f "$providers" ] || return 0
  K=$1 awk -F'\t' '$1==ENVIRON["K"] { k=$2; exit } END { if (k=="company" || k=="personal" || k=="local") print k }' "$providers"
}
kind_of() { local k; k=$(stated_kind "$1"); echo "${k:-personal}"; }

# each_task <name>: that file (a glob is allowed) of every task folder in every data root, one per line.
each_task() {
  local r f
  for r in "${DATA_ROOTS[@]}"; do for f in "$r"/tasks/*/*/$1; do [ -e "$f" ] && printf '%s\n' "$f"; done; done
  return 0
}

# root_of <path>: the data root that holds it; empty when none does.
root_of() {
  local real r p
  real=$(physical "$1"); [ -n "$real" ] || real=$1
  for r in "${DATA_ROOTS[@]}"; do
    p=$(physical "$r"); [ -n "$p" ] || continue
    case "$real/" in "$p"/*) echo "$r"; return 0 ;; esac
  done
}

# task_rel <task-dir>: tasks/<scope>/<task> relative to its data root (its physical path when no root holds it).
task_rel() {
  local real r
  real=$(physical "$1"); r=$(root_of "$1")
  if [ -n "$r" ]; then echo "${real#"$(physical "$r")"/}"; else echo "$real"; fi
}

# task_at <rel> [<root>]: that task folder, in <root> when it is there, else in whichever data root holds it.
task_at() {
  local r
  case "$1" in /*) echo "$1"; return 0 ;; esac
  for r in ${2:+"$2"} "${DATA_ROOTS[@]}"; do [ -d "$r/$1" ] && { echo "$r/$1"; return 0; }; done
  echo "${2:-$DATA}/$1"
}

now() {
  if [ -n "${COORD_NOW:-}" ]; then echo "$COORD_NOW"
  else date +%Y-%m-%dT%H:%M:%S%z | sed -E 's/([0-9]{2})([0-9]{2})$/\1:\2/'; fi
}

# Prints the value of one frontmatter field of a task.md.
field() { awk -v k="$2" 'NR>1 && /^---$/ {exit} index($0, k": ")==1 {print substr($0, length(k)+3)} $0==k":" {print ""}' "$1"; }

# tool_path <name>: the command's path, from PATH or else from a place installers use outside it.
tool_path() {
  local c d
  c=$(command -v "$1" 2>/dev/null) && [ -x "$c" ] && { echo "$c"; return 0; }
  for d in "${HOME:-/nonexistent}/.t3/bin" "${HOME:-/nonexistent}/.local/bin" "${HOME:-/nonexistent}/.docker/bin"; do
    [ -f "$d/$1" ] && [ -x "$d/$1" ] && { echo "$d/$1"; return 0; }
  done
  return 1
}

# t3_cmd: the runtime's command, or nothing. COORD_T3 names it (tests point it at a fake, or at nothing).
t3_cmd() {
  local t
  if [ -n "${COORD_T3+x}" ]; then t=$COORD_T3; else t=$(tool_path t3) || t=""; fi
  [ -n "$t" ] && [ -x "$t" ] && echo "$t"
}

# t3_environment: this machine's T3 environment id from config/t3.conf of the data root, or nothing.
t3_environment() {
  [ -f "$DATA/config/t3.conf" ] || return 0
  awk -F= '$1=="T3_ENVIRONMENT" { v = substr($0, index($0, "=") + 1) } END { print v }' "$DATA/config/t3.conf"
}

# uri_segment <text>: percent-encodes every byte but A-Z a-z 0-9 - _ . ~ (a thread id holds ':' and '%').
uri_segment() {
  printf '%s' "$1" | LC_ALL=C od -An -v -tx1 | LC_ALL=C awk '{ for (i = 1; i <= NF; i++) {
    c = $i; n = index("0123456789abcdef", substr(c, 1, 1)) * 16 + index("0123456789abcdef", substr(c, 2, 1)) - 17
    if ((n >= 48 && n <= 57) || (n >= 65 && n <= 90) || (n >= 97 && n <= 122) || n == 45 || n == 95 || n == 46 || n == 126)
      printf "%c", n; else printf "%%%s", toupper(c) } }'
}

# path_hint <path>: one line saying a command was found outside PATH, with the line that puts it on PATH.
path_hint() {
  local d=${1%/*}
  case "$d" in "${HOME:-/nonexistent}"/*) d='$HOME'${d#"$HOME"} ;; esac
  printf '%s: found at %s, not on PATH; add to your shell profile: export PATH="%s:$PATH"\n' "${1##*/}" "$1" "$d"
}

task_dir() { [ -f "$1/task.md" ] || die 2 "not a task folder: $1"; }

# Physical path of an existing folder; empty when it does not exist.
# bash's pwd -P keeps the macOS data-volume prefix, so one folder could have two spellings.
physical() {
  local p
  p=$(cd -P "$1" 2>/dev/null && pwd -P) || return 0
  case "$p" in /System/Volumes/Data/*) [ "${p#/System/Volumes/Data}" -ef "$p" ] && p=${p#/System/Volumes/Data} ;; esac
  echo "$p"
}

# split_row <line>: sets F1..F11 from a tab-separated line, keeping empty columns in place.
# (read with a tab IFS would collapse them and shift every later column.)
split_row() {
  local IFS=$'\x1f'
  read -r F1 F2 F3 F4 F5 F6 F7 F8 F9 F10 F11 <<< "${1//$'\t'/$'\x1f'}"
}

# agent_row <agents.tsv line>: split_row, with the defaults of a row written before parent and state.
agent_row() { split_row "$1"; F10=${F10:--} F11=${F11:-unknown}; }

# worktree_removable <repo> <worktree> <mr_sha>: prints the reason and returns 1 when it must be kept.
worktree_removable() {
  local repo=$1 wt=$2 sha=$3 real head
  real=$(physical "$wt")
  if [ -n "$real" ] && [ "$real" = "$(physical "$repo")" ]; then echo "the main checkout"; return 1; fi
  if [ -z "$real" ] || ! git -C "$repo" worktree list --porcelain 2>/dev/null | grep -qxF "worktree $real"; then
    echo "not a registered worktree"; return 1; fi
  if [ -n "$(git -C "$real" status --porcelain 2>/dev/null)" ]; then echo "uncommitted changes"; return 1; fi
  head=$(git -C "$real" rev-parse HEAD 2>/dev/null)
  if [ "$head" != "$sha" ] && [ -z "$(git -C "$real" branch -r --contains HEAD 2>/dev/null)" ]; then
    echo "work not on the remote"; return 1; fi
  return 0
}

# json_str <text>: prints <text> as one JSON string literal, quotes included.
json_str() {
  printf '%s' "$1" | LC_ALL=C awk 'BEGIN { ORS=""; print "\"" }
    { if (NR > 1) print "\\n"
      gsub(/\\/, "\\\\"); gsub(/"/, "\\\""); gsub(/\t/, "\\t"); gsub(/\r/, "\\r")
      gsub(/[\001-\010\013\014\016-\037]/, ""); print }
    END { print "\"" }'
}

# sha256 < file: the hex digest, from whichever of shasum and sha256sum exists; both print it first.
sha256() {
  if command -v shasum >/dev/null 2>&1; then shasum -a 256 | cut -d' ' -f1
  elif command -v sha256sum >/dev/null 2>&1; then sha256sum | cut -d' ' -f1
  else echo "no sha256 tool: install shasum or sha256sum" >&2; return 2; fi
}

# lock_take <lock-folder> / lock_drop <lock-folder>: one writer at a time on a record.
# The wait is bounded (LOCK_WAIT_SEC). A lock whose owner process is gone (by id and start time) is taken over
# in place; a live owner keeps it however long it holds. lock_drop removes only a lock this process holds.
_LOCK_ME="$$.$RANDOM$RANDOM"
_lock_owner() { local t=""; [ -f "$1/owner" ] && { read -r t _ < "$1/owner"; } 2>/dev/null; echo "$t"; }
# _lock_gone "<token> <time> <start>": the owner that line names is no longer running.
_lock_gone() {
  local t when start pid now
  read -r t when start <<< "$1"
  pid=${t%%.*}
  case "$pid" in ''|*[!0-9]*) return 1 ;; esac
  now=$(proc_start "$pid")
  [ -z "$now" ] && return 0
  [ -n "$start" ] && [ "$now" != "$start" ]
}
# _lock_orphan <lock>: a lock with no owner line that nobody will finish. Either a writer died between mkdir and
# its owner line, or a waiter died after moving a dead owner aside; one that moved a live owner aside has it put
# back. A lock folder unchanged for a minute counts as abandoned whatever its process ids say (ids are reused).
_lock_orphan() {
  local f pid line old
  old=$(find "$1" -maxdepth 0 -mmin +1 2>/dev/null)
  for f in "$1"/owner.dead.*; do
    [ -f "$f" ] || continue
    pid=${f##*/owner.dead.}; pid=${pid%%.*}
    [ -z "$(proc_start "$pid")" ] || [ -n "$old" ] || return 1
    { IFS= read -r line < "$f"; } 2>/dev/null || line=""
    if [ -n "$line" ] && ! _lock_gone "$line"; then ln "$f" "$1/owner" 2>/dev/null; return 1; fi
    return 0
  done
  [ -n "$old" ]
}
# _lock_claim <lock> [<owner line already judged gone>]: takes over an abandoned lock, true once this process
# holds it. The dead owner's line is moved aside under a name of this process: of two waiters that judged the
# same owner, one rename wins, and a rename that took a newer owner's line puts it back.
_lock_claim() {
  local l=$1 seen=${2-} moved line
  [ $# -ge 2 ] || { IFS= read -r seen < "$l/owner"; } 2>/dev/null || seen=""
  if [ $# -ge 2 ] || [ -e "$l/owner" ]; then
    # An owner file left empty or unreadable is judged by its age, like a missing one.
    if [ -n "$seen" ]; then _lock_gone "$seen" || return 1
    else [ -n "$(find "$l/owner" -maxdepth 0 -mmin +1 2>/dev/null)" ] || return 1; fi
    moved=$l/owner.dead.$_LOCK_ME
    mv "$l/owner" "$moved" 2>/dev/null || return 1
    { IFS= read -r line < "$moved"; } 2>/dev/null || line=""
    if [ "$line" != "$seen" ]; then
      ln "$moved" "$l/owner" 2>/dev/null
      rm -f "$moved"
      return 1
    fi
  else
    [ -d "$l" ] && _lock_orphan "$l" || return 1
  fi
  ( set -C; printf '%s %s %s\n' "$_LOCK_ME" "$(date +%s)" "$(proc_start $$)" > "$l/owner" ) 2>/dev/null
}
lock_take() {
  local l=$1 i=0 max
  max=$(( ${LOCK_WAIT_SEC:-30} * 10 ))
  # mkdir alone is not the claim: uutils mkdir (Ubuntu 26.04) can report success to two racing callers.
  # The owner file, created with noclobber, is: only one writer creates it.
  until mkdir "$l" 2>/dev/null && ( set -C; printf '%s %s %s\n' "$_LOCK_ME" "$(date +%s)" "$(proc_start $$)" > "$l/owner" ) 2>/dev/null; do
    if [ -d "$l" ] && _lock_claim "$l"; then return 0; fi
    i=$((i + 1)); [ "$i" -lt "$max" ] || die 1 "busy: $l is held by another writer"
    sleep 0.1
  done
}
lock_drop() {
  [ -d "$1" ] && [ "$(_lock_owner "$1")" = "$_LOCK_ME" ] || return 0
  rm -rf "$1"
}

# proc_start <pid>: the start time of a process as ps prints it, on one line; empty once it is gone.
proc_start() { LC_ALL=C ps -o lstart= -p "$1" 2>/dev/null | tr -s ' ' | sed 's/^ //; s/ $//'; }

# agent_run_ours <pid>: true only while process group <pid> is still an agent dispatch.sh launch started,
# by the start time it saved in runs/*.start. Ids 0 and 1 would signal the caller's group or every process.
agent_run_ours() {
  local n=$1 rec now
  case "$n" in ''|*[!0-9]*|0*|1) return 1 ;; esac
  kill -0 -- "-$n" 2>/dev/null || return 1
  rec=$(each_task 'runs/*.start' | while IFS= read -r f; do cat "$f"; done 2>/dev/null | awk -F'\t' -v p="$n" '$1==p && $2!="" {print $2}')
  [ -n "$rec" ] || return 1
  now=$(proc_start "$n")
  # The leader is gone and its group lives on: no new process can get an id still used as a group id.
  [ -n "$now" ] || return 0
  grep -qxF -- "$now" <<< "$rec"
}

# run_limited <seconds> <command> [<args>...]: the command's stdout, with stdin and stderr closed off;
# exit 124 at the limit. The command runs in a process group of its own, ended whole when it returns,
# and by a watchdog in another group at the limit or as soon as this script is gone.
run_limited() {
  local t=$1 pid w rc start=$SECONDS; shift
  set -m
  "$@" </dev/null 2>/dev/null &
  pid=$!
  _limit_watch "$t" "$pid" "$$" </dev/null >/dev/null 2>&1 &
  w=$!
  set +m
  wait "$pid" 2>/dev/null; rc=$?
  _group_end "$pid"
  kill -TERM -- "-$w" 2>/dev/null; wait "$w" 2>/dev/null
  if [ "$rc" -gt 128 ] && [ $((SECONDS - start)) -ge "$t" ]; then return 124; fi
  return "$rc"
}
_group_end() { kill -TERM -- "-$1" 2>/dev/null && { sleep 0.2; kill -KILL -- "-$1" 2>/dev/null; }; return 0; }
_limit_watch() { # <seconds> <group> <caller>
  local i=0 max=$(( $1 * 10 ))
  while [ "$i" -lt "$max" ] && kill -0 "$3" 2>/dev/null; do sleep 0.1; i=$((i + 1)); done
  _group_end "$2"
}
