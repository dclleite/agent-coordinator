#!/bin/bash
# task-new.sh <scope> <key> <slug> <title>  ->  prints the new task folder
set -u
. "$(dirname "$0")/lib.sh"
[ $# -eq 4 ] || die 2 "usage: task-new.sh <scope> <KEY-123|-> <slug> <title>"
scope=$1 key=$2 slug=$3 title=$4
cut -f3 "$DATA/config/routing.tsv" 2>/dev/null | grep -qxF -- "$scope" || die 2 "scope must be one from the routing table (third column)"
[[ "$key" == "-" || "$key" =~ ^[A-Z]+-[0-9]+$ ]] || die 2 "key must look like ABC-123, or be -"
[[ "$slug" =~ ^[a-z0-9][a-z0-9-]*$ ]] || die 2 "slug must be lowercase letters, digits and dashes"
case "$title" in *$'\n'*) die 2 "title must be one line" ;; esac
if [ "$key" = "-" ]; then name=$slug; else name=$key-$slug; fi
# With the data root outside the folder, a scope open to personal accounts keeps its tasks in the folder's own .private,
# so a personal agent can run there; every other scope stays in the data root.
root=$DATA
if [ "$LOCAL_DATA" != "$DATA" ] && [ ! -d "$DATA/tasks/$scope" ]; then
  acc=$("$SCRIPTS/route.sh" accepts "$scope") || exit $?
  case ",$acc," in *,personal,*) root=$LOCAL_DATA ;; esac
fi
[ "$root" = "$LOCAL_DATA" ] || [ ! -d "$LOCAL_DATA/tasks/$scope" ] ||
  die 1 "refused: the $scope scope's tasks are in $LOCAL_DATA/tasks but belong in $DATA/tasks: run scripts/data-root.sh move $DATA"
for r in "${DATA_ROOTS[@]}"; do [ ! -e "$r/tasks/$scope/$name" ] || die 1 "task already exists: $r/tasks/$scope/$name"; done
dir=$root/tasks/$scope/$name
mkdir -p "$dir/handoffs"
: > "$dir/request.md"; : > "$dir/ledger.md"; : > "$dir/agents.tsv"
{
  echo "---"
  echo "key: $key"
  printf 'title: %s\n' "$title"
  echo "scope: $scope"
  echo "status: open"
  echo "stage: intake"
  echo "complexity: unknown"
  echo "complexity_reason:"
  echo "waiting_on:"
  echo "needs_developer: no"
  echo "hold_merge: no"
  echo "review_slot: no"
  echo "repositories:"
  echo "merge_requests:"
  echo "created: $(now)"
  echo "---"
} > "$dir/task.md"
echo "$dir"
