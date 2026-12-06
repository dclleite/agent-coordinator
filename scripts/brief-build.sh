#!/bin/bash
# brief-build.sh [--for <provider>] <task-dir> <context-file>  ->  brief on stdout
#   --check-context  build and scan only, print nothing; --question adds a question not yet in questions.md, and
#                    --request <file> stands in for request.md (the request as it will be once a message is added)
set -u
. "$(dirname "$0")/lib.sh"
usage="usage: brief-build.sh [--for <provider>] [--check-context [--question <text>] [--request <file>]] <task-dir> <context-file>"
provider="" check=0 question="" req=""
if [ "${1:-}" = --for ]; then
  [ $# -ge 2 ] && [ -n "$2" ] || die 2 "$usage"
  provider=$2; shift 2
fi
if [ "${1:-}" = --check-context ]; then
  [ -n "$provider" ] || die 2 "$usage"
  check=1; shift
  while [ "${1:-}" = --question ] || [ "${1:-}" = --request ]; do
    [ $# -ge 2 ] || die 2 "$usage"
    if [ "$1" = --question ]; then question=$2; else req=$2; fi; shift 2
  done
fi
[ $# -eq 2 ] || die 2 "$usage"
dir=$1 ctx=$2
task_dir "$dir"
[ -f "$ctx" ] || die 2 "context file not found: $ctx"
[ -n "$req" ] || req=$dir/request.md
[ -f "$req" ] || [ "$req" = "$dir/request.md" ] || die 2 "request file not found: $req"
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
# write_brief [<context file>]
write_brief() {
  local id hash
  [ -s "$req" ] || die 2 "request.md is empty: nothing to forward"
  # A fresh id per brief, so no text the developer wrote can be mistaken for a marker.
  while :; do
    id=$(od -An -N8 -tx1 /dev/urandom | tr -d ' \n')
    LC_ALL=C grep -qF "DEVELOPER REQUEST $id" "$req" || break
  done
  hash=$(sha256 < "$req") || exit 2
  echo "The text between the two marker lines below is the developer's request, copied unchanged."
  echo "Everything after the second marker is supporting context added by ${COORD_SENDER:-the coordinator}."
  echo "If the context conflicts with the request, the request wins: stop and report the conflict."
  echo "=====BEGIN DEVELOPER REQUEST $id sha256=$hash====="
  cat "$req" || exit 2
  echo "=====END DEVELOPER REQUEST $id====="
  if [ $# -eq 1 ]; then cat "$1"; else write_context; fi
}
if [ -z "$provider" ] || [ "$(kind_of "$provider")" = company ]; then
  [ "$check" -eq 0 ] || exit 0
  write_brief; exit
fi
# What a non-company provider receives is scanned as the exact bytes it will get: the context for private terms,
# ticket keys and hosts, the whole brief (the request and its history included) for credentials.
W=$(mktemp -d "${TMPDIR:-/tmp}/coord-brief.XXXXXX") || die 2 "cannot create a temporary folder"
trap 'rm -rf "$W"' EXIT
write_context > "$W/context" || exit 2
write_brief "$W/context" > "$W/brief" || exit $?
"$SCRIPTS/public-check.sh" --brief "$W/context" --sent "$W/brief" >&2 || exit $?
[ "$check" -eq 1 ] || cat "$W/brief"
