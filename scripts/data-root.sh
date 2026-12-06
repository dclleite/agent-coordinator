#!/bin/bash
# data-root.sh                       ->  the data root, then the folder's own .private when the data root is elsewhere
# data-root.sh move <folder> [--run] ->  moves every record of a scope closed to personal accounts, and everything
#                                        else that is not a task, out of the folder's .private into <folder>
# data-root.sh undo [--run]          ->  moves all of it back and removes the pointer
# Both list every move and change nothing without --run. Only the developer runs them: an agent that holds a path
# into a moved task folder loses it.
set -u
. "$(dirname "$0")/lib.sh"
usage="usage: data-root.sh | data-root.sh move <folder> [--run] | data-root.sh undo [--run]"
POINTER=$LOCAL_DATA/data-root

if [ $# -eq 0 ]; then printf '%s\n' "${DATA_ROOTS[@]}"; exit 0; fi
cmd=$1; shift
run=0 dest=""
case "$cmd" in
  move) [ $# -ge 1 ] || die 2 "$usage"; dest=$1; shift ;;
  undo) ;;
  *) die 2 "$usage" ;;
esac
case "${1:-}" in --run) run=1; shift ;; '') ;; *) die 2 "$usage" ;; esac
[ $# -eq 0 ] || die 2 "$usage"
[ -z "${COORD_DATA:-}" ] || die 2 "COORD_DATA is set: unset it, the data root is then read from $POINTER"
[ -d "$LOCAL_DATA" ] || die 1 "no data folder: $LOCAL_DATA"

# A running panel or a held lock still writes to the old place.
busy() { # <data root>
  local pid="" l
  [ -f "$1/panel/pid" ] && read -r pid < "$1/panel/pid"
  case "$pid" in ''|*[!0-9]*) ;; *) ! kill -0 "$pid" 2>/dev/null || die 1 "refused: the panel is running (pid $pid): scripts/panel.sh stop first" ;; esac
  for l in "$1"/.*.lock "$1"/tasks/*/*/.*.lock; do
    [ -d "$l" ] && die 1 "refused: $l is held by a writer: retry once it is gone"
  done
  return 0
}

opens_personal() { case ",$("$SCRIPTS/route.sh" accepts "$1" 2>/dev/null)," in *,personal,*) return 0 ;; esac; return 1; }

PLAN=()   # "src<TAB>dst", in order
plan() { PLAN+=("$1"$'\t'"$2"); echo "move $1 -> $2"; }

do_moves() {
  local row src dst n=0
  for row in ${PLAN[@]+"${PLAN[@]}"}; do
    src=${row%%	*} dst=${row#*	}
    mkdir -p "$(dirname "$dst")" && mv "$src" "$dst" ||
      die 1 "stopped after $n moves: $src was not moved; scripts/data-root.sh ${UNDO_HINT:-undo --run} puts back what moved"
    n=$((n + 1))
  done
  echo "moved $n"
}

if [ "$cmd" = move ]; then
  case "$dest" in "~") dest=$HOME ;; "~/"*) dest=$HOME/${dest#"~/"} ;; /*) ;; *) die 2 "the folder must be an absolute path" ;; esac
  dest=${dest%/}
  case "$dest" in */../*|*/..|*/./*|*/.) die 2 "the folder must not contain . or .. parts" ;; esac
  folder=$(physical "$(dirname "$LOCAL_DATA")"); [ -n "$folder" ] || die 1 "cannot resolve $LOCAL_DATA"
  parent=$(physical "$(dirname "$dest")"); [ -n "$parent" ] || die 1 "the parent of $dest does not exist"
  real=$parent/$(basename "$dest")
  low=$(printf '%s' "$real/" | tr 'A-Z' 'a-z')
  case "$low" in "$(printf '%s' "$folder/" | tr 'A-Z' 'a-z')"*) die 1 "refused: $real is inside the coordinator's folder $folder" ;; esac
  # An agent at work in a repository or a worktree home would have the records within reach.
  top=$(git -C "$parent" rev-parse --show-toplevel 2>/dev/null) && die 1 "refused: $real is inside the repository $top"
  if wh=$("$SCRIPTS/route.sh" worktree-home 2>/dev/null); then
    case "$low" in "$(printf '%s' "$wh/" | tr 'A-Z' 'a-z')"*) die 1 "refused: $real is inside the worktree home $wh" ;; esac
  fi
  if [ "$DATA" != "$LOCAL_DATA" ]; then
    # Already split: only sort scope folders that sit on the wrong side back into the data root.
    [ "$real" = "$(physical "$DATA")" ] || die 1 "refused: the data root is already $DATA; undo first to move it elsewhere"
    UNDO_HINT="move $DATA --run"
    for d in "$LOCAL_DATA"/tasks/*/; do
      [ -d "$d" ] || continue; s=$(basename "$d")
      if opens_personal "$s"; then echo "keep $LOCAL_DATA/tasks/$s"; continue; fi
      [ ! -e "$DATA/tasks/$s" ] || die 1 "refused: $s has task folders in both $LOCAL_DATA/tasks and $DATA/tasks: merge them by hand"
      plan "$LOCAL_DATA/tasks/$s" "$DATA/tasks/$s"
    done
  else
    if [ -e "$real" ]; then
      [ -d "$real" ] && [ -z "$(ls -A "$real")" ] || die 1 "refused: $real exists and is not an empty folder"
    fi
    for e in "$LOCAL_DATA"/* "$LOCAL_DATA"/.[!.]* "$LOCAL_DATA"/..?*; do
      [ -e "$e" ] || [ -L "$e" ] || continue
      n=$(basename "$e")
      if [ "$n" != tasks ] || [ ! -d "$e" ]; then plan "$e" "$real/$n"; continue; fi
      for c in "$e"/* "$e"/.[!.]* "$e"/..?*; do
        [ -e "$c" ] || [ -L "$c" ] || continue
        s=$(basename "$c")
        if [ -d "$c" ] && opens_personal "$s"; then echo "keep $c"; else plan "$c" "$real/tasks/$s"; fi
      done
    done
    echo "pointer $POINTER -> $real"
  fi
  busy "$LOCAL_DATA"
  # What stays must name nothing private: the term list is the public check's own.
  terms=$LOCAL_DATA/sensitive-terms.txt; [ -f "$terms" ] || terms=$DATA/sensitive-terms.txt
  if [ -f "$terms" ]; then
    t=$(mktemp "${TMPDIR:-/tmp}/data-root.XXXXXX") || die 1 "cannot write a temporary file"
    grep -v '^[[:space:]]*#' "$terms" | sed '/^[[:space:]]*$/d' > "$t"
    if [ -s "$t" ]; then
      for d in "$LOCAL_DATA"/tasks/*/*/; do
        [ -d "$d" ] && opens_personal "$(basename "${d%/*/}")" || continue
        c=$(grep -rlFi -f "$t" "$d" 2>/dev/null | wc -l | tr -d ' ')
        [ "$c" = 0 ] || echo "stays, names a private term: ${d%/} ($c files)"
      done
    fi
    rm -f "$t"
  fi
  # A running agent of a moved task holds the old path in its brief.
  for row in ${PLAN[@]+"${PLAN[@]}"}; do
    src=${row%%	*}
    while IFS= read -r a; do
      [ -n "$a" ] && [ "$(field "${a%/agents.tsv}/task.md" status 2>/dev/null)" = open ] || continue
      awk -F'\t' '$11=="running" || $11=="waiting" {f=1} END {exit !f}' "$a" &&
        echo "warn: agents still running or waiting in ${a%/agents.tsv}: they lose this path"
    done < <(find "$src" -maxdepth 3 -name agents.tsv 2>/dev/null)
  done
  if [ "$run" = 0 ]; then echo "dry run: nothing moved; add --run to move"; exit 0; fi
  if [ "$DATA" = "$LOCAL_DATA" ]; then
    mkdir -p "$real/tasks" && chmod 700 "$real" || die 1 "cannot create $real"
    # The pointer goes first, so a move that stops halfway can still be undone.
    printf '%s\n' "$real" > "$POINTER" || die 1 "cannot write $POINTER"
  fi
  do_moves
  echo "undo: scripts/data-root.sh undo --run"
  exit 0
fi

# undo
[ "$DATA" != "$LOCAL_DATA" ] || die 1 "nothing to undo: no data root outside $LOCAL_DATA"
busy "$DATA"
MERGE=0
for e in "$DATA"/* "$DATA"/.[!.]* "$DATA"/..?*; do
  [ -e "$e" ] || [ -L "$e" ] || continue
  n=$(basename "$e")
  if [ "$n" = inbox.tsv ] && [ -f "$LOCAL_DATA/inbox.tsv" ]; then
    MERGE=1; echo "merge $e into $LOCAL_DATA/inbox.tsv"; continue
  fi
  if [ "$n" != tasks ] || [ ! -d "$e" ]; then
    [ ! -e "$LOCAL_DATA/$n" ] || die 1 "refused: $LOCAL_DATA/$n exists, so $e cannot go back"
    plan "$e" "$LOCAL_DATA/$n"; continue
  fi
  for c in "$e"/* "$e"/.[!.]* "$e"/..?*; do
    [ -e "$c" ] || [ -L "$c" ] || continue
    s=$(basename "$c")
    [ ! -e "$LOCAL_DATA/tasks/$s" ] || die 1 "refused: $LOCAL_DATA/tasks/$s exists, so $c cannot go back"
    plan "$c" "$LOCAL_DATA/tasks/$s"
  done
done
echo "remove $POINTER, then $DATA when empty"
if [ "$run" = 0 ]; then echo "dry run: nothing moved; add --run to move"; exit 0; fi
if [ "$MERGE" = 1 ]; then
  # Each inbox is in time order already: a merge keeps it, and the data root's lines come first on a tie.
  m=$(mktemp "$LOCAL_DATA/.inbox.XXXXXX") || die 1 "cannot write in $LOCAL_DATA"
  sort -m -s -t$'\t' -k1,1 "$DATA/inbox.tsv" "$LOCAL_DATA/inbox.tsv" > "$m" && mv "$m" "$LOCAL_DATA/inbox.tsv" &&
    rm -f "$DATA/inbox.tsv" || { rm -f "$m"; die 1 "the inboxes were not merged; nothing moved"; }
fi
do_moves
rm -f "$POINTER"
rmdir "$DATA/tasks" 2>/dev/null; rmdir "$DATA" 2>/dev/null || echo "kept $DATA: not empty"
exit 0
