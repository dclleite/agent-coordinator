. "$(dirname "$0")/lib.sh"
. "$ROOT/scripts/lib.sh"
eq "json plain" '"abc"' "$(json_str abc)"
eq "json empty" '""' "$(json_str "")"
eq "json quotes and backslash" '"a \"q\" b\\c"' "$(json_str 'a "q" b\c')"
eq "json tab and newline" '"a\tb\nc"' "$(json_str "$(printf 'a\tb\nc')")"
eq "json drops control bytes" '"xy"' "$(json_str "$(printf 'x\001\033y')")"
# A worktree without a data folder resolves DATA to the main checkout's.
if git --version >/dev/null 2>&1; then
  mktask; W=$_TMPROOT/wt; mkdir -p "$W"
  git init -q "$W/main" && mkdir -p "$W/main/.private" "$W/main/scripts"
  cp "$ROOT/scripts/lib.sh" "$W/main/scripts/" && printf '.private/\n' > "$W/main/.gitignore"
  git -C "$W/main" add -A >/dev/null 2>&1
  git -C "$W/main" -c user.name=t -c user.email=t@example.invalid -c core.hooksPath=/dev/null commit -q -m init >/dev/null 2>&1
  git -C "$W/main" worktree add -q "$W/wt" >/dev/null 2>&1
  eq "worktree shares the main data folder" "$W/main/.private" "$(env -u COORD_ROOT -u COORD_DATA bash -c '. "$1/wt/scripts/lib.sh"; echo "$DATA"' _ "$W")"
  eq "main checkout keeps its own" "$W/main/.private" "$(env -u COORD_ROOT -u COORD_DATA bash -c '. "$1/main/scripts/lib.sh"; echo "$DATA"' _ "$W")"
  eq "explicit data folder wins" "/x/y" "$(env -u COORD_ROOT COORD_DATA=/x/y bash -c '. "$1/wt/scripts/lib.sh"; echo "$DATA"' _ "$W")"
  rm -rf "$W"
fi

# The lock helper.
LK=$(mktemp -d "${TMPDIR%/}/coordlk.XXXXXX"); L=$LK/a.lock
# A holder that stays alive: the lock is its own until it ends, however old.
bash -c '. "$1"; lock_take "$2"; sleep 30' _ "$ROOT/scripts/lib.sh" "$L" & HP=$!
i=0; until [ -s "$L/owner" ] || [ $i -ge 50 ]; do sleep 0.1; i=$((i+1)); done; ok "taken" test -d "$L"
fails 1 "a held lock is waited for, then refused" env LOCK_WAIT_SEC=1 bash -c '. "$1"; lock_take "$2"' _ "$ROOT/scripts/lib.sh" "$L"
fails 1 "a misleading mkdir success cannot take a held lock" env LOCK_WAIT_SEC=1 bash -c '
  . "$1"
  mkdir() { [ -d "$1" ] || command mkdir "$@"; }
  lock_take "$2"
' _ "$ROOT/scripts/lib.sh" "$L"
lock_drop "$L"; ok "another process's lock is not dropped" test -d "$L"
read -r tok _ < "$L/owner"; printf '%s %s %s\n' "$tok" "$(( $(date +%s) - 3600 ))" "$(proc_start "$HP")" > "$L/owner"
fails 1 "a live holder keeps an old lock" env LOCK_WAIT_SEC=1 bash -c '. "$1"; lock_take "$2"' _ "$ROOT/scripts/lib.sh" "$L"
kill "$HP" 2>/dev/null; wait "$HP" 2>/dev/null
ok "a dead holder's lock is taken at once" env LOCK_WAIT_SEC=1 bash -c '. "$1"; lock_take "$2"' _ "$ROOT/scripts/lib.sh" "$L"
sleep 30 & HP=$!
printf '%s.1 %s\n' "$HP" "$(( $(date +%s) + 3600 ))" > "$L/owner"
fails 1 "an owner time in the future does not matter while the holder lives" env LOCK_WAIT_SEC=1 bash -c '. "$1"; lock_take "$2"' _ "$ROOT/scripts/lib.sh" "$L"
printf '%s.1 %s %s\n' "$HP" "$(date +%s)" "Thu Jan  1 00:00:00 1970" > "$L/owner"
ok "a reused id with another start time is not the holder" env LOCK_WAIT_SEC=1 bash -c '. "$1"; lock_take "$2"' _ "$ROOT/scripts/lib.sh" "$L"
kill "$HP" 2>/dev/null; wait "$HP" 2>/dev/null
rm -rf "$L"; mkdir "$L"
fails 1 "a lock with no owner yet is waited for" env LOCK_WAIT_SEC=1 bash -c '. "$1"; lock_take "$2"' _ "$ROOT/scripts/lib.sh" "$L"
rm -rf "$L"; lock_take "$L"; ok "own lock" test -d "$L"; lock_drop "$L"; ok "own lock dropped" test ! -e "$L"
lock_drop "$L"; ok "dropping a missing lock is harmless" true
# Taking over a dead owner's lock: in place, by one waiter only, and never a lock that is live again.
lib=$ROOT/scripts/lib.sh; dead='999999.1 0 x'
mkdir "$L"; printf '%s\n' "$dead" > "$L/owner"
ok "a dead owner's lock is taken over in place" bash -c '. "$1"; _lock_claim "$2" && [ "$(_lock_owner "$2")" = "$_LOCK_ME" ]' _ "$lib" "$L"
rm -rf "$L"
# Two recoveries of the same expired claim, interleaved: both waiters judged the same dead owner; the first takes
# the lock and holds it, then the second tries to recover what it believes is the dead owner's lock.
mkdir "$L"; printf '%s\n' "$dead" > "$L/owner"
bash -c '. "$1"; _lock_claim "$2" || exit 1; echo held > "$3"; sleep 30' _ "$lib" "$L" "$LK/held" & HP=$!
i=0; until [ -s "$LK/held" ] || [ $i -ge 50 ]; do sleep 0.1; i=$((i+1)); done
first=$(cat "$L/owner")
fails 1 "the second recovery of the same dead owner does not pass" bash -c '. "$1"; _lock_claim "$2" "$3"' _ "$lib" "$L" "$dead"
eq "the first waiter still holds the lock" "$first" "$(cat "$L/owner")"
eq "and nothing of the second is left" "" "$(cd "$LK" && ls -A | grep -v '^a.lock$' | grep -v '^held$'; cd "$L" && ls -A | grep -v '^owner$' | grep -v '^claim.999999.1$')"
fails 1 "a waiter cannot take the live lock either" env LOCK_WAIT_SEC=1 bash -c '. "$1"; lock_take "$2"' _ "$lib" "$L"
kill "$HP" 2>/dev/null; wait "$HP" 2>/dev/null; rm -rf "$L" "$LK/held"
# Three waiters over a dead owner and an older dead waiter's leftover. X takes the lock and holds it. Y judged the
# same dead owner before X took it and resumes now; while Y acts on the lock, Z tries to take it. Only X holds.
for shape in moved claimed; do
  mkdir "$L"; printf '%s\n' "$dead" > "$L/owner"
  case $shape in
    moved) printf '%s\n' "$dead" > "$L/owner.dead.0999999.1" ;;
    claimed) printf '0999999.1 0 x\n' > "$L/claim.999999.1" ;;
  esac
  bash -c '. "$1"; lock_take "$2"; echo held > "$3"; sleep 30' _ "$lib" "$L" "$LK/held" & HP=$!
  i=0; until [ -s "$LK/held" ] || [ $i -ge 50 ]; do sleep 0.1; i=$((i+1)); done
  first=$(cat "$L/owner")
  bash -c '
    . "$1"; lib=$1 l=$2 took=$3
    mv() { command mv "$@"; local rc=$?; env LOCK_WAIT_SEC=1 bash -c ". \"\$1\"; lock_take \"\$2\" && echo Z >> \"\$3\"" _ "$lib" "$l" "$took" 2>/dev/null; return $rc; }
    _lock_claim "$2" "$4"
  ' _ "$lib" "$L" "$LK/took" "$dead" 2>/dev/null
  env LOCK_WAIT_SEC=1 bash -c '. "$1"; lock_take "$2" && echo Z >> "$3"' _ "$lib" "$L" "$LK/took" 2>/dev/null
  eq "three waiters ($shape leftover): no other waiter takes the live lock" "" "$(cat "$LK/took" 2>/dev/null)"
  eq "three waiters ($shape leftover): the holder's line stays" "$first" "$(cat "$L/owner" 2>/dev/null)"
  kill "$HP" 2>/dev/null; wait "$HP" 2>/dev/null; rm -rf "$L" "$LK/held" "$LK/took"
done
# A waiter that won the recovery and died before taking over: the next one recovers that waiter at once.
mkdir "$L"; printf '%s\n' "$dead" > "$L/owner"; printf '999998.1 0 x\n' > "$L/claim.999999.1"
ok "a lock whose recovering waiter died is taken without waiting a minute" env LOCK_WAIT_SEC=1 bash -c '. "$1"; lock_take "$2"' _ "$lib" "$L"
rm -rf "$L"
# A live waiter's recovery is its own: nobody else takes the lock, and the dead owner's line stays until it does.
sleep 30 & HP=$!
mkdir "$L"; printf '%s\n' "$dead" > "$L/owner"; printf '%s.1 %s %s\n' "$HP" "$(date +%s)" "$(proc_start "$HP")" > "$L/claim.999999.1"
fails 1 "a lock a live waiter is recovering is not taken" env LOCK_WAIT_SEC=1 bash -c '. "$1"; lock_take "$2"' _ "$lib" "$L"
eq "the owner line is untouched" "999999.1" "$(_lock_owner "$L")"
kill "$HP" 2>/dev/null; wait "$HP" 2>/dev/null; rm -rf "$L"
mkdir "$L"; printf 'x\n' > "$L/owner"; chmod 000 "$L/owner"
eq "an unreadable owner file prints no error" "" "$(bash -c '. "$1"; _lock_owner "$2"; _lock_claim "$2"' _ "$lib" "$L" 2>&1 >/dev/null)"
chmod 600 "$L/owner"; rm -rf "$L"
# A lock that cannot be removed is reported, not dropped in silence.
lock_take "$L"; chmod 555 "$LK"
fails 1 "lock_drop reports a lock it cannot remove" lock_drop "$L"
chmod 755 "$LK"; rm -rf "$L"
# Many writers, some of them waiting on stale locks: every increment lands once.
mkdir "$L"; printf '999999.1 0 x\n' > "$L/owner"; echo 0 > "$LK/n"
for i in $(seq 1 12); do bash -c '. "$1"; for k in 1 2 3; do lock_take "$2"; n=$(cat "$3"); echo $((n+1)) > "$3"; lock_drop "$2"; done' _ "$ROOT/scripts/lib.sh" "$L" "$LK/n" & done; wait
eq "contended writers over a stale lock count exactly" 36 "$(cat "$LK/n")"
rm -rf "$LK"

# The hash helper gives the same digest with either tool.
eq "sha256" "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad" "$(printf abc | sha256)"

# Every test reaches fakes, never the machine's own container engine, browser tool or agent programs.
for p in docker dev-browser t3 ollama claude codex gemini; do
  eq "$p is the fake" "$FAKES/$p" "$(command -v "$p")"
done
