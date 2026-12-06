. "$(dirname "$0")/lib.sh"; mktask; R="$ROOT/scripts/route.sh"; S="$ROOT/scripts"
COORD_T3=; export COORD_T3
H=$_TMPROOT/home; L=$FIX/.private

# Split by environment: the data root outside the folder, the folder's .private for scopes open to personal accounts.
mkdir -p "$H"; mv "$L/config" "$H/config"
COORD_DATA=$H COORD_LOCAL_DATA=$L; export COORD_DATA COORD_LOCAL_DATA
eq "both roots listed" "$H"$'\n'"$L" "$($S/data-root.sh)"
D=$($S/task-new.sh company ACME-1 api "API")
P=$($S/task-new.sh personal - blog "Blog")
eq "a company task goes to the data root" "$H/tasks/company/ACME-1-api" "$D"
eq "a personal task stays in the folder" "$L/tasks/personal/blog" "$P"
fails 1 "the same task name in either root is refused" $S/task-new.sh personal - blog "Again"

ok "codex in the coordinator folder while company records exist only in the data root" $R check codex "$FIX"
ok "codex in the folder's .private" $R check codex "$L/tasks/personal"
fails 1 "codex refused inside the data root" $R check codex "$H/tasks"
fails 1 "codex still refused for the company task" $R check-task codex "$D"
eq "pick: a personal task's sub-coordinator may be codex" codex "$($R pick "$P")"
eq "pick: a company task's sub-coordinator stays company" claude "$($R pick "$D")"
awk -F'\t' -v OFS='\t' '{ $3 = $1 } 1' "$H/config/providers.tsv" > "$H/p" && mv "$H/p" "$H/config/providers.tsv"
ok "candidates in the folder include codex" grep -qx codex <<< "$($R candidates "$P" 2>/dev/null)"
# A folder above the data root reaches its records: the folder holding it, a home, a repository.
fails 1 "codex refused at a folder that holds the data root" $R check codex "$_TMPROOT"
ok "a folder beside the data root still accepts codex" $R check codex "$PE"
$S/task-set.sh "$P" repositories "$_TMPROOT" >/dev/null
fails 1 "check-task: a repository that holds the data root refuses codex" $R check-task codex "$P"
$S/task-set.sh "$P" repositories "$FIX" >/dev/null
ok "check-task: the coordinator's folder is judged where the agent runs" $R check-task codex "$P"
$S/task-set.sh "$P" repositories "" >/dev/null

# A company task folder in the coordinator's folder blocks it again, and task-new refuses to add to it.
mkdir -p "$L/tasks/company/ACME-2-x"; cp "$D/task.md" "$L/tasks/company/ACME-2-x/task.md"
fails 1 "codex refused once a company task sits in the folder" $R check codex "$FIX"
eq "pick falls back to company" claude "$($R pick "$P")"
mv "$L/tasks/company" "$_TMPROOT/stray"
mkdir -p "$L/tasks/other/x"; cp "$D/task.md" "$L/tasks/other/x/task.md"
printf 'other\tcompany\n' >> "$H/config/scopes.tsv"; printf '%s/o\tclaude\tother\n' "$_TMPROOT" >> "$H/config/routing.tsv"
mkdir -p "$_TMPROOT/o"
fails 1 "task-new refuses a closed scope whose folder is in the folder" $S/task-new.sh other - y "Y"
rm -r "$L/tasks/other"

# Inbox, report, board and status read both roots.
printf 'Company done.\n' | $S/handoff-write.sh "$D" worker coordinator >/dev/null
printf 'Blog done.\n' | $S/handoff-write.sh "$P" worker coordinator >/dev/null
eq "the company line goes to the data root's inbox" 1 "$(grep -c 'tasks/company/ACME-1-api' "$H/inbox.tsv")"
eq "the personal line goes to the folder's inbox" 1 "$(grep -c 'tasks/personal/blog' "$L/inbox.tsv")"
ok "no company line in the folder's inbox" test "$(grep -c company "$L/inbox.tsv")" = 0
ok "notify-check accepts a personal handoff" $S/notify-check.sh "coordinator-notify: handoff $P/handoffs/01-worker-to-coordinator.md"
ok "notify-check accepts a company handoff" $S/notify-check.sh "coordinator-notify: handoff $D/handoffs/01-worker-to-coordinator.md"
out=$($S/report.sh --peek)
ok "report shows the company handoff" grep -q '^ACME-1 · worker: Company done.' <<< "$out"
ok "report shows the personal handoff" grep -q '^blog · worker: Blog done.' <<< "$out"
$S/board.sh >/dev/null
ok "the board lists the company task" grep -q 'ACME-1' "$H/board.md"
ok "the board lists the personal task" grep -q 'blog' "$H/board.md"
eq "the board's inbox holds both lines" 2 "$(grep -o '"seen": ' "$H/board.json" | wc -l | tr -d ' ')"
ok "no board in the folder" test ! -e "$L/board.md"
st=$($S/status.sh)
ok "status reports both" grep -q 'Blog done' <<< "$st"
ok "status board lists both" grep -q 'ACME-1' <<< "$st"
eq "report marked both inboxes" "0 0" "$(grep -c $'\t0$' "$H/inbox.tsv") $(grep -c $'\t0$' "$L/inbox.tsv")"
eq "every task is seen" 2 "$($S/dispatch.sh tasks | wc -l | tr -d ' ')"
rm -r "$_TMPROOT/stray"
echo t > "$_TMPROOT/token"
keys=$(python3 -B - "$ROOT/scripts/panel-server.py" "$H" "$L" "$_TMPROOT/token" <<'PY'
import importlib.util, sys, types
spec = importlib.util.spec_from_file_location("panel", sys.argv[1]); m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)
a = types.SimpleNamespace(data=sys.argv[2], folder_data=sys.argv[3], scripts="", page="", actions="", locales="", lang="en",
                          idle_min="1", refresh_sec="1", token_file=sys.argv[4])
print(" ".join(sorted(m.Panel(a).open_tasks())))
PY
)
eq "the panel lists the open tasks of both roots" "company/ACME-1-api personal/blog" "$keys"

# The pointer: read when COORD_DATA is not set; a missing or relative root stops every script.
unset COORD_DATA COORD_LOCAL_DATA
printf '%s\n' "$H" > "$L/data-root"
eq "the pointer names the data root" "$H"$'\n'"$L" "$($S/data-root.sh)"
fails 2 "COORD_DATA alone while a pointer exists stops" env COORD_DATA=$H $R check codex "$FIX"
ok "the stop says to set both" sh -c "COORD_DATA='$H' '$R' check codex '$FIX' 2>&1 | grep -q 'without COORD_LOCAL_DATA'"
eq "COORD_DATA with COORD_LOCAL_DATA still reads both" "$H"$'\n'"$L" "$(COORD_DATA=$H COORD_LOCAL_DATA=$L $S/data-root.sh)"
ok "codex in the folder through the pointer" $R check codex "$FIX"
printf '%s\n' "$_TMPROOT/gone" > "$L/data-root"
fails 2 "a missing data root stops scripts" $S/data-root.sh
printf 'relative/x\n' > "$L/data-root"
fails 2 "a relative data root stops scripts" $S/data-root.sh
rm "$L/data-root"

# The guard follows the pointer: the claimed thread lives in the data root.
printf '%s\n' "$H" > "$L/data-root"; echo thr_main > "$H/coordinator-thread"
w=$(printf '{"session_id":"s","cwd":"%s","hook_event_name":"PreToolUse","tool_name":"Write","tool_input":{"file_path":"%s","content":"x"}}' \
  "$FIX" "$L/messages/m.md" | T3CODE_THREAD_ID=thr_main "$S/guard.sh")
ok "the guard checks the claimed thread through the pointer" grep -q "Coordinator guard" <<< "$w"
ok "the guard names the data root's messages folder" grep -q "inside its data root, $H" <<< "$w"
rm "$L/data-root"

# Migration: a fresh folder holding everything, as before the split.
mktask; unset COORD_DATA; L=$FIX/.private; H=$_TMPROOT/data
cfg() { printf 'acme\n' > "$L/sensitive-terms.txt"; }
D=$($S/task-new.sh company ACME-3 api "API"); P=$($S/task-new.sh personal - notes "Notes")
$S/agent-add.sh "$D" sub-coordinator claude claude-opus-5-5 medium "$FIX" - - thr_s
printf 'Done.\n' | $S/handoff-write.sh "$D" sub-coordinator coordinator >/dev/null
printf 'mentions acme\n' > "$P/request.md"
mkdir -p "$L/messages" "$L/archive/x"; printf 'words\n' > "$L/messages/m-1.md"; : > "$L/tasks/cleanup-pending.tsv"
echo thr_main > "$L/coordinator-thread"; cfg; $S/board.sh >/dev/null
snap() { (cd "$L" && find . -print | LC_ALL=C sort && find . -type f -exec cksum {} + | LC_ALL=C sort); }
before=$(snap)

dry=$($S/data-root.sh move "$H")
eq "dry run changes nothing" "$before" "$(snap)"
ok "dry run writes no pointer" test ! -e "$L/data-root"
ok "dry run creates no data root" test ! -e "$H"
want=$( (cd "$L" && for e in * .[!.]*; do [ -e "$e" ] || continue; [ "$e" = tasks ] && continue; echo "$e"; done
  echo tasks/cleanup-pending.tsv; echo tasks/company) | LC_ALL=C sort)
got=$(sed -n "s|^move $L/\(.*\) -> $H/.*|\1|p" <<< "$dry" | LC_ALL=C sort)
eq "dry run lists every move" "$want" "$got"
ok "dry run keeps the personal scope" grep -qx "keep $L/tasks/personal" <<< "$dry"
ok "dry run names the pointer" grep -qx "pointer $L/data-root -> $H" <<< "$dry"
ok "dry run flags a kept task naming a private term" grep -qx "stays, names a private term: $P (1 files)" <<< "$dry"
ok "dry run warns about running agents" grep -q "^warn: agents still running.*ACME-3-api" <<< "$dry"

fails 2 "refused while COORD_DATA is set" env COORD_DATA=$L $S/data-root.sh move "$H"
fails 1 "refused inside the coordinator's folder" $S/data-root.sh move "$FIX/elsewhere"
if git --version >/dev/null 2>&1; then
  git init -q "$_TMPROOT/repo"
  fails 1 "refused inside a repository" $S/data-root.sh move "$_TMPROOT/repo/data"
  ok "the refusal names the repository" sh -c "'$S/data-root.sh' move '$_TMPROOT/repo/data' 2>&1 | grep -q 'inside the repository'"
fi
mkdir -p "$_TMPROOT/wts"; printf 'COORD_WORKTREES=%s/wts\n' "$_TMPROOT" > "$L/config/worktrees.conf"
fails 1 "refused inside the worktree home" $S/data-root.sh move "$_TMPROOT/wts/data"
ok "the refusal names the worktree home" sh -c "'$S/data-root.sh' move '$_TMPROOT/wts/data' 2>&1 | grep -q 'inside the worktree home'"
rm "$L/config/worktrees.conf"
mkdir -p "$_TMPROOT/full"; : > "$_TMPROOT/full/x"
fails 1 "refused into a folder that is not empty" $S/data-root.sh move "$_TMPROOT/full"
mkdir -p "$L/panel"; sleep 30 & sp=$!; echo "$sp" > "$L/panel/pid"
fails 1 "refused while the panel runs" $S/data-root.sh move "$H" --run
kill "$sp"; wait "$sp" 2>/dev/null; rmdir "$L/panel" 2>/dev/null || rm -r "$L/panel"; rm -f "$L/panel/pid"
eq "nothing moved by the refusals" "$before" "$(snap)"

ok "move runs" $S/data-root.sh move "$H" --run
eq "the folder keeps only the pointer and the personal scope" "./data-root ./tasks ./tasks/personal" \
  "$(cd "$L" && find . -maxdepth 2 -mindepth 1 | LC_ALL=C sort | tr '\n' ' ' | sed 's/ $//')"
eq "the data root holds the company task" "$H/tasks/company/ACME-3-api" "$(cd "$H/tasks/company" && echo "$PWD/ACME-3-api")"
ok "the term list moved" test -f "$H/sensitive-terms.txt"
ok "codex in the folder after the move" $R check codex "$FIX"
ok "report still finds the company handoff" grep -q '^ACME-3 · sub-coordinator: Done.' <<< "$($S/report.sh --peek)"
eq "data-root.sh prints both" "$H"$'\n'"$L" "$($S/data-root.sh)"
fails 1 "a second move elsewhere is refused" $S/data-root.sh move "$_TMPROOT/other"
ok "a second move to the same root sorts nothing" $S/data-root.sh move "$H" --run

udry=$($S/data-root.sh undo)
ok "undo dry run changes nothing" test -f "$L/data-root"
eq "undo dry run lists every move back" "$(wc -l <<< "$got" | tr -d ' ')" "$(grep -c "^move $H/" <<< "$udry")"
ok "undo runs" $S/data-root.sh undo --run
eq "move then undo restores the folder" "$before" "$(snap)"
ok "undo removes the empty data root" test ! -e "$H"
fails 1 "nothing left to undo" $S/data-root.sh undo

# A personal handoff written after the move goes to the folder's inbox, and undo merges it back.
$S/data-root.sh move "$H" --run >/dev/null
# What writes config/ follows the pointer: nothing recreates .private/config once the data root is elsewhere.
printf 'codex\tcodex\tenabled\treasoningEffort\tgpt-6.2-sol\n' > "$_TMPROOT/runtime.tsv"
ok "import after the move" $S/providers.sh import "$_TMPROOT/runtime.tsv"
ok "the catalog lands in the data root" cmp "$_TMPROOT/runtime.tsv" "$H/config/runtime.tsv"
ok "claim with an environment after the move" env T3CODE_THREAD_ID=thr_main $S/guard.sh claim env-1
ok "t3.conf lands in the data root" grep -qx T3_ENVIRONMENT=env-1 "$H/config/t3.conf"
ok "no .private/config recreated" test ! -e "$L/config"
printf 'Notes done.\n' | $S/handoff-write.sh "$P" worker coordinator >/dev/null
ok "undo with a new line in the folder's inbox" $S/data-root.sh undo --run
eq "the inboxes merge into one" 2 "$(wc -l < "$L/inbox.tsv" | tr -d ' ')"
ok "the new line is last" grep -q 'tasks/personal/notes' <<< "$(tail -1 "$L/inbox.tsv")"
