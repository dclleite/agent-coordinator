. "$(dirname "$0")/lib.sh"; mktask; S="$ROOT/scripts"; W=$S/browser.sh
# A fake browser tool, process table and node: the tool "opens" a browser by adding a process line,
# node "stops" it by removing the line. No real browser or daemon is ever started.
B=$FIX/bin; BH=$FIX/bh; PS=$FIX/ps.txt; mkdir -p "$B" "$BH/browsers" "$BH/tmp"; : > "$PS"; : > "$BH/daemon.sock"
export BROWSER_HOME=$BH PS LOG=$FIX/log.txt
cat > "$B/ps" <<'F'
#!/bin/sh
case "$*" in *etime*) cat "$PS" ;; *) cut -d' ' -f2- "$PS" ;; esac
F
cat > "$B/dev-browser" <<'F'
#!/bin/bash
echo "tool $*" >> "$LOG"; [ "$1" = --browser ] || exit 3
grep -q "browsers/$2/" "$PS" || echo "00:05 /chromium --user-data-dir=$BROWSER_HOME/browsers/$2/chromium-profile" >> "$PS"
mkdir -p "$BROWSER_HOME/browsers/$2"; read -r line && echo "stdin $line" >> "$LOG"; exit 0
F
cat > "$B/node" <<'F'
#!/bin/bash
echo "node-stop $B" >> "$LOG"; grep -v "browsers/$B/" "$PS" > "$PS.n"; mv "$PS.n" "$PS"
F
chmod +x "$B"/*; export PATH="$B:$PATH"
D=$($S/task-new.sh personal - web "Web")

eq "name" "web-worker-1" "$($W name "$D" "worker 1")"
eq "nothing running" 0 "$($W count)"
OUT=$(echo "go" | $W run "$D" worker -- --headless); rc=$?
eq "run exit" 0 "$rc"
ok "tool got the name" grep -qx 'tool --browser web-worker --headless' "$LOG"
ok "stdin passed" grep -qx 'stdin go' "$LOG"
ok "own browser stopped" grep -qx 'node-stop web-worker' "$LOG"
eq "nothing left" 0 "$($W count)"
eq "record closed" "browsers web-worker closed" "$(awk -F'\t' '{print $1, $2, ($5=="-" ? "open" : "closed")}' "$D/resources.tsv")"

: > "$LOG"; echo x | $W run "$D" keeper --keep >/dev/null
eq "keep leaves it running" "keeper" "$($W list | sed 's/^web-//')"
ok "no stop on keep" test -z "$(grep node-stop "$LOG")"
ok "record open" grep -q $'^browsers\tweb-keeper\t.*\t-$' "$D/resources.tsv"
eq "age" 5 "$($W age web-keeper)"
ok "stop by agent" $W stop "$D" keeper
eq "stopped" 0 "$($W count)"
ok "record closed after stop" test -z "$(awk -F'\t' '$5=="-"' "$D/resources.tsv")"
eq "stop-name of a stopped browser" "not running: web-keeper" "$($W stop-name web-keeper)"

# The limit counts every running browser; a browser already running under the same name is reused.
printf 'browsers\t"$SCRIPTS"/browser.sh count\t2\t"$SCRIPTS"/browser.sh list\t-\tauto\n' > "$COORD_DATA/config/resources.tsv"
printf '1-02:00:00 /c --user-data-dir=%s/browsers/a/chromium-profile\n00:01 /c --type=renderer --user-data-dir=%s/browsers/b/chromium-profile\n' "$BH" "$BH" > "$PS"
eq "count by profile" 2 "$($W count)"
eq "age with days" 93600 "$($W age a)"
fails 1 "past the limit" sh -c "echo x | $W run '$D' third"
ok "refusal says why" grep -q 'browser limit reached (2 of 2' <<< "$(echo x | $W run "$D" third 2>&1)"
echo "00:01 /c --user-data-dir=$BH/browsers/web-third/chromium-profile" >> "$PS"
printf 'browsers\t"$SCRIPTS"/browser.sh count\t3\t"$SCRIPTS"/browser.sh list\t-\tauto\n' > "$COORD_DATA/config/resources.tsv"
ok "same name reused at the limit" sh -c "echo x | $W run '$D' third"
fails 2 "--browser refused" $W run "$D" w --browser other
fails 2 "bad name refused" $W stop-name ../x

# Profiles and temporary files.
: > "$PS"; mkdir -p "$BH/browsers/old" "$BH/browsers/live"
echo "00:01 /c --user-data-dir=$BH/browsers/live/chromium-profile" > "$PS"
ok "profiles listed" grep -qx old <<< "$($W profiles)"
fails 1 "running profile kept" $W profile-rm live
ok "idle profile removed" $W profile-rm old
fails 1 "gone" test -d "$BH/browsers/old"
touch "$BH/tmp/new.jpg"; touch -t 202001010000 "$BH/tmp/old.jpg"
eq "tmp count" 2 "$($W tmp-count)"
eq "dry run" "tmp_old=1 would delete" "$($W tmp-clean 2 --dry-run)"
ok "dry run kept it" test -f "$BH/tmp/old.jpg"
eq "clean" "tmp_old=1 deleted" "$($W tmp-clean 2)"
ok "new kept" test -f "$BH/tmp/new.jpg"; fails 1 "old gone" test -f "$BH/tmp/old.jpg"

# Tool missing: the wrapper says so and exits 2; reading still works.
rm "$B/dev-browser"
NOTOOL=$(printf '%s' "$PATH" | tr ':' '\n' | while read -r d; do [ -x "$d/dev-browser" ] || echo "$d"; done | paste -sd: -)
fails 2 "not installed" env PATH="$NOTOOL" $W run "$D" w
ok "message" grep -q 'browser tool not installed' <<< "$(env PATH="$NOTOOL" $W run "$D" w 2>&1)"
eq "count works without the tool" 1 "$(env PATH="$NOTOOL" $W count)"

# A daemon that does not answer: the browser's processes are stopped, the wedged daemon's group too, and its socket cleared.
# The fake ps hands per-process questions to the real one, so the fake daemon below is really started and stopped.
cat > "$B/ps" <<'F'
#!/bin/sh
case "$*" in *-p*) exec /bin/ps "$@" ;; *etime*) cat "$PS" ;; *) cut -d' ' -f2- "$PS" ;; esac
F
cat > "$B/node" <<'F'
#!/bin/bash
echo "node-stop $B" >> "$LOG"; case "${NODE_MODE:-}" in wedged) exit 3 ;; refused) exit 1 ;; esac
grep -v "browsers/$B/" "$PS" > "$PS.n"; mv "$PS.n" "$PS"
F
cat > "$B/pkill" <<'F'
#!/bin/bash
for a; do pat=$a; done; echo "pkill $1" >> "$LOG"
[ -n "${PKILL_DEAF:-}" ] || { grep -vF -- "$pat" "$PS" > "$PS.n"; mv "$PS.n" "$PS"; }
F
printf '#!/bin/sh\nsleep 300 &\nwait\n' > "$BH/daemon.mjs"
printf '#!/bin/sh\nsleep 300 &\nwait\n' > "$FIX/other.sh"
printf '#!/bin/sh\nexit 0\n' > "$B/dev-browser"; chmod +x "$B"/*
gone_pid() { local i=0; while kill -0 "$1" 2>/dev/null; do [ $i -lt 30 ] || return 1; sleep 0.1; i=$((i+1)); done; }
start_group() { perl -e 'setpgrp(0, 0); exec @ARGV' sh "$1" </dev/null >/dev/null 2>&1 & echo $!; }
dp=$(start_group "$BH/daemon.mjs"); echo "$dp" > "$BH/daemon.pid"; : > "$BH/daemon.sock"
echo "00:01 /c --user-data-dir=$BH/browsers/stuck/chromium-profile" > "$PS"
: > "$LOG"; out=$(NODE_MODE=wedged $W stop-name stuck 2>&1); rc=$?
eq "wedged: stop still succeeds" 0 "$rc"
ok "wedged: says how it was stopped" grep -q '^stopped: stuck (its processes' <<< "$out"
ok "wedged: the daemon is named" grep -q "browser daemon $dp gave no answer: stopped" <<< "$out"
ok "wedged: the daemon is gone" gone_pid "$dp"
ok "wedged: its child is gone" sh -c "! pgrep -g $dp >/dev/null"
fails 1 "wedged: socket cleared" test -e "$BH/daemon.sock"
fails 1 "wedged: pid file cleared" test -e "$BH/daemon.pid"
eq "wedged: the browser is gone" 0 "$($W count)"
# A daemon that answered with an error is not wedged: it stays, only the browser's processes are stopped.
dp=$(start_group "$BH/daemon.mjs"); echo "$dp" > "$BH/daemon.pid"; : > "$BH/daemon.sock"
echo "00:01 /c --user-data-dir=$BH/browsers/stuck/chromium-profile" > "$PS"
out=$(NODE_MODE=refused $W stop-name stuck 2>&1)
ok "refused: browser stopped by its processes" grep -q '^stopped: stuck (its processes' <<< "$out"
ok "refused: the daemon is kept" kill -0 "$dp"
ok "refused: socket kept" test -e "$BH/daemon.sock"
kill -TERM -- "-$dp" 2>/dev/null; gone_pid "$dp"
# A pid file that names some other process: that process is never touched, and the stale files are cleared.
op=$(start_group "$FIX/other.sh"); echo "$op" > "$BH/daemon.pid"; : > "$BH/daemon.sock"
echo "00:01 /c --user-data-dir=$BH/browsers/stuck/chromium-profile" > "$PS"
NODE_MODE=wedged $W stop-name stuck >/dev/null 2>&1
ok "stale pid file: the other process is untouched" kill -0 "$op"
fails 1 "stale pid file: cleared" test -e "$BH/daemon.pid"
kill -TERM -- "-$op" 2>/dev/null; gone_pid "$op"
# Processes that do not stop: the stop fails and says so.
echo "00:01 /c --user-data-dir=$BH/browsers/stuck/chromium-profile" > "$PS"
fails 1 "processes that never stop: failure" env NODE_MODE=wedged PKILL_DEAF=1 $W stop-name stuck
