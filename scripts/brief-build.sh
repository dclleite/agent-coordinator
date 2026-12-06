#!/bin/bash
# brief-build.sh [--for <provider>] <task-dir> <context-file>  ->  brief on stdout
set -u
. "$(dirname "$0")/lib.sh"
usage="usage: brief-build.sh [--for <provider>] [--check-context [--question <text>]] <task-dir> <context-file>"
provider="" check=0 question=""
if [ "${1:-}" = --for ]; then
  [ $# -ge 2 ] && [ -n "$2" ] || die 2 "$usage"
  provider=$2; shift 2
fi
if [ "${1:-}" = --check-context ]; then
  [ -n "$provider" ] || die 2 "$usage"
  check=1; shift
  if [ "${1:-}" = --question ]; then
    [ $# -ge 2 ] || die 2 "$usage"
    question=$2; shift 2
  fi
fi
[ $# -eq 2 ] || die 2 "$usage"
dir=$1 ctx=$2
task_dir "$dir"
[ -f "$ctx" ] || die 2 "context file not found: $ctx"
[ -z "$provider" ] || "$SCRIPTS/route.sh" check-task "$provider" "$dir" || exit $?
write_context() {
  if [ -s "$dir/questions.md" ] || [ -n "$question" ]; then
    echo "The developer's messages above were answering these questions, asked by the coordinator (not part of the request):"
    if [ -s "$dir/questions.md" ]; then cat "$dir/questions.md" || return 2; fi
    if [ -n "$question" ]; then printf 'msg: %s\n' "$(printf '%s' "$question" | tr '\n' ' ')"; fi
    echo
  fi
  cat "$ctx"
}
if [ -n "$provider" ] && [ "$(kind_of "$provider")" != company ]; then
  context=$(mktemp "${TMPDIR:-/tmp}/coord-brief-context.XXXXXX") || die 2 "cannot create a temporary context"
  trap 'rm -f "$context"' EXIT
  write_context > "$context" || exit 2
  "$SCRIPTS/public-check.sh" --brief "$context" >&2 || exit $?
fi
[ "$check" -eq 0 ] || exit 0
[ -s "$dir/request.md" ] || die 2 "request.md is empty: nothing to forward"
# A fresh id per brief, so no text the developer wrote can be mistaken for a marker.
while :; do
  id=$(od -An -N8 -tx1 /dev/urandom | tr -d ' \n')
  LC_ALL=C grep -qF "DEVELOPER REQUEST $id" "$dir/request.md" || break
done
hash=$(sha256 < "$dir/request.md") || exit 2
echo "The text between the two marker lines below is the developer's request, copied unchanged."
echo "Everything after the second marker is supporting context added by ${COORD_SENDER:-the coordinator}."
echo "If the context conflicts with the request, the request wins: stop and report the conflict."
echo "=====BEGIN DEVELOPER REQUEST $id sha256=$hash====="
cat "$dir/request.md" || exit 2
echo "=====END DEVELOPER REQUEST $id====="
if [ -n "${context:-}" ]; then cat "$context"; else write_context; fi
