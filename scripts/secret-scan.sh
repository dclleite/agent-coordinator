#!/bin/bash
# secret-scan.sh [--values] <file>  ->  exit 1 and "line <n>: <kind>" per hit; never prints the matched text
#   --values  "<n><TAB><kind><TAB><matched text>" per hit instead, for public-check.sh to match exceptions
#             against the detected value; never shown to anyone
set -u
. "$(dirname "$0")/lib.sh"
values=0
[ "${1:-}" != --values ] || { values=1; shift; }
[ $# -eq 1 ] && [ -f "$1" ] || die 2 "usage: secret-scan.sh [--values] <file>"
file=$1
export LC_ALL=C
hits=$(
  # scan <pattern> <kind> [second pattern the match must also contain]
  scan() {
    grep -noE -e "$1" "$file" | { if [ -n "${3:-}" ]; then grep -E -e "$3"; else cat; fi; } |
      if [ "$values" -eq 1 ]; then sed "s/:/	$2	/"; else cut -d: -f1 | sed "s/.*/line &: $2/"; fi
  }
  scan '-----BEGIN [A-Z ]*PRIVATE KEY-----' "private key"
  scan 'gl(pat|ptt|dt|rt)-[A-Za-z0-9_-]{20,}' "gitlab token"
  scan '(ghp_|github_pat_)[A-Za-z0-9_]{20,}' "github token"
  scan 'xox[bpaers]-[A-Za-z0-9-]{20,}|xapp-[A-Za-z0-9-]{20,}' "slack token"
  scan '(^|[^A-Za-z0-9_])(sk|rk)_live_[A-Za-z0-9_]{16,}' "stripe key"
  scan 'AIza[A-Za-z0-9_-]{35}' "google api key"
  # A digit is required so that dashed prose and branch names are not taken for keys.
  scan '(^|[^A-Za-z0-9])sk-[A-Za-z0-9_-]{20,}' "api key" 'sk-[A-Za-z_-]*[0-9]'
  scan 'AKIA[A-Z0-9]{16}' "aws key"
  scan 'hooks\.slack\.com/services/[A-Za-z0-9/]{20,}' "chat webhook"
  scan 'Bearer [A-Za-z0-9._-]{20,}' "bearer token" 'Bearer [A-Za-z._-]*[0-9]'
  scan 'eyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{4,}' "jwt"
  scan '://[^/[:space:]:@]+:[^/[:space:]@]+@' "credentials in a url"
  scan '[A-Z0-9_]*(TOKEN|SECRET|PASSWORD|PASSWD|API_KEY|ACCESS_KEY)[A-Z0-9_]*=[^[:space:]"'"'"']{8,}' "credential assignment"
  scan '_authToken[[:space:]]*=[[:space:]]*[A-Za-z0-9][^[:space:]"'"'"']{7,}' "npm token assignment"
  scan '([Pp]assword|[Ss]ecret|[Tt]oken|[Aa]pi_?[Kk]ey)["'"'"']?[[:space:]]*[=:][[:space:]]*["'"'"'][^"'"'"'[:space:]]{8,}["'"'"']' "credential assignment"
)
[ -z "$hits" ] && exit 0
[ "$values" -eq 0 ] || { printf '%s\n' "$hits"; exit 1; }
hits=$(printf '%s\n' "$hits" | sort -t' ' -k2,2n -u)
printf '%s\n' "$hits"
echo "secret scan: $(printf '%s\n' "$hits" | grep -c .) hit(s) in $file" >&2
exit 1
