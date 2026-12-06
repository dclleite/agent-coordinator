#!/bin/bash
# thread-link.sh [--app] [<thread-id>]  ->  the link to a thread (default: the coordinator's main thread)
#   plain: t3-thread://v2/<environment>/<thread>, which the runtime's chat renders as a link
#   --app: t3code://threads/<environment>/<thread>, which a browser or `open` hands to the desktop app
# thread-link.sh env  ->  the environment id on record
# The environment id is recorded by `guard.sh claim <environment-id>`, in config/t3.conf of the data root.
set -u
. "$(dirname "$0")/lib.sh"
usage="usage: thread-link.sh [--app] [<thread-id>] | thread-link.sh env"
app=0
[ "${1:-}" != --app ] || { app=1; shift; }
[ $# -le 1 ] || die 2 "$usage"
env=$(t3_environment)
if [ "${1:-}" = env ]; then
  [ "$app" = 0 ] || die 2 "$usage"
  [ -n "$env" ] || die 1 "no T3 environment on record: run scripts/guard.sh claim <environment-id>"
  echo "$env"; exit 0
fi
thread=${1:-}
[ -n "$thread" ] || { [ -f "$DATA/coordinator-thread" ] && read -r thread < "$DATA/coordinator-thread"; }
[ -n "$thread" ] || die 1 "no thread given and no coordinator thread on record"
case "$thread" in pid:*) die 1 "$thread is a headless agent: it has no thread to link" ;; esac
[ -n "$env" ] || die 1 "no T3 environment on record: run scripts/guard.sh claim <environment-id>"
if [ "$app" = 1 ]; then
  printf 't3code://threads/%s/%s\n' "$(uri_segment "$env")" "$(uri_segment "$thread")"
else
  printf 't3-thread://v2/%s/%s\n' "$env" "$thread"
fi
