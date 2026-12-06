. "$(dirname "$0")/lib.sh"; mktask; S="$ROOT/scripts"; T=$_TMPROOT/t; mkdir -p "$T/tools"; cp -R "$ROOT/roles" "$FIX/"
printf '#!/bin/bash\necho "disk_free_gb=40 min=15 ok"\necho healthy\n' > "$T/tools/health.sh"
chmod +x "$T/tools/health.sh"; COORD_TOOLS=$T/tools; COORD_T3=; export COORD_TOOLS COORD_T3
. "$S/lib.sh"
val() { printf '%s\n' "$2" | sed -n "s/^$1=//p"; }

# The message: quotes, backslashes, a dollar sign, tabs and no final newline.
printf '%s\n' "$FIX" > "$COORD_DATA/sensitive-terms.txt"
printf 'say "hi" \\n it'"'"'s $HOME\tthen\ttab\\\\ end' > "$T/m"
out=$($S/dispatch.sh new personal - blog-post 'Blog "post" it'"'"'s' < "$T/m")
D=$(val task_dir "$out")
eq "task created" "$COORD_DATA/tasks/personal/blog-post" "$D"
{ sed -n 1p "$D/request.md"; cat "$T/m"; printf '\n<!-- /msg 1 -->\n'; } > "$T/want"
ok "message stored byte for byte" cmp "$T/want" "$D/request.md"
ok "missing newline recorded" grep -q '| nl: added -->$' "$D/request.md"
B=$(val brief "$out")
eq "brief path" "$D/briefs/01-sub-coordinator.md" "$B"
ok "brief verifies" $S/brief-check.sh "$D" "$B"
eq "role" sub-coordinator "$(val role "$out")"
eq "provider" codex "$(val provider "$out")"
eq "model from the table" "$(cut -f1 <<< "$($S/model.sh codex default)")" "$(val model "$out")"
eq "title names the brief, never the folder" "blog-post · sub-coordinator · brief 01" "$(val title "$out")"
eq "launch message" "Your brief is the file $B. Read it whole before anything else, run $FIX/scripts/brief-check.sh $D $B and stop if it fails, then do what it says." "$(val message "$out")"
ok "role placeholders filled" grep -qF "task blog-post: Blog \"post\" it's, which" "$B"
ok "generated role uses relative paths for a personal launch" grep -qF \
  'The task record is ./.private/tasks/personal/blog-post; the coordinator' "$B"
fails 1 "no placeholder left" grep -qF '[task-dir]' "$B"
ok "launch prepared" test -f "$D/.dispatch"
eq "no temporary left" "" "$(ls -a "$D" "$COORD_DATA" | grep -e '^\.dispatch-' -e '^\.request\.')"
eq "no send_to on a launch" "" "$(val send_to "$out")"

$S/dispatch.sh launched "$D" thr_sub1 >/dev/null
eq "agent recorded" "sub-coordinator	codex	$FIX	-	thr_sub1	-	running" "$(cut -f1,2,5,7,8,10,11 "$D/agents.tsv")"
ok "launch in the ledger" grep -q $'\tlaunch\tsub-coordinator codex' "$D/ledger.md"
ok "board rebuilt" grep -q 'thr_sub1\|blog-post' "$COORD_DATA/board.md"
fails 1 "launched twice refused" $S/dispatch.sh launched "$D" thr_sub1

# add: the task has a sub-coordinator, so the message goes to its thread.
out=$(printf 'second message\n' | $S/dispatch.sh add "$D" --question "Which blog?")
eq "send_to the sub-coordinator" thr_sub1 "$(val send_to "$out")"
eq "second brief" "$D/briefs/02-sub-coordinator.md" "$(val brief "$out")"
ok "second brief verifies" $S/brief-check.sh "$D" "$(val brief "$out")"
ok "question stored aside" grep -q '^msg 2: Which blog?$' "$D/questions.md"
$S/agent-set.sh "$D" thr_sub1 state done
$S/dispatch.sh launched "$D" thr_sub1 >/dev/null
eq "send marks it running again" running "$(cut -f11 "$D/agents.tsv")"
eq "still one agent" 1 "$(grep -c . "$D/agents.tsv")"
ok "steer in the ledger" grep -q $'\tsteer\t' "$D/ledger.md"
out=$(printf 'x\n' | $S/dispatch.sh add "$D"); fails 1 "send prepared for one thread only" $S/dispatch.sh launched "$D" thr_other

# --recorded: a message another agent already appended gets a brief, and no second copy.
n=$(grep -c '^<!-- msg ' "$D/request.md")
out=$($S/dispatch.sh add "$D" --recorded "$n" < /dev/null)
eq "recorded: no new message" "$n" "$(grep -c '^<!-- msg ' "$D/request.md")"
eq "recorded: sent to the live sub-coordinator" thr_sub1 "$(val send_to "$out")"
ok "recorded: the brief verifies" $S/brief-check.sh "$D" "$(val brief "$out")"
ok "recorded: the brief carries that message" grep -q "^<!-- msg $n |" "$(val brief "$out")"
fails 1 "recorded: a number not in request.md" $S/dispatch.sh add "$D" --recorded 99
fails 2 "recorded: not a number" $S/dispatch.sh add "$D" --recorded x
fails 2 "recorded: no --question beside it" $S/dispatch.sh add "$D" --recorded 1 --question "q"

# --fast prepares a worker, not a sub-coordinator.
out=$(printf 'push the branch\n' | $S/dispatch.sh new personal - push-it "Push it" --fast)
F=$(val task_dir "$out")
eq "fast role" worker "$(val role "$out")"
eq "fast brief name" "$F/briefs/01-fast-worker.md" "$(val brief "$out")"
ok "fast worker context" grep -q '^# Context for a fast worker$' "$(val brief "$out")"
eq "fast is trivial" trivial "$(field "$F/task.md" complexity)"
$S/dispatch.sh launched "$F" thr_fast >/dev/null
eq "fast worker row, parent -" "worker	-	running" "$(cut -f1,10,11 "$F/agents.tsv")"
out=$(printf 'and tag it\n' | $S/dispatch.sh add "$F")
eq "add without a sub-coordinator prepares a launch" "sub-coordinator " "$(val role "$out") $(val send_to "$out")"

# A company task picks the company provider and fills instance and effort option.
printf 'claude\tcompany\tclaudeAgent\teffort\t-\t-\n' > "$COORD_DATA/config/providers.tsv"
printf 'codex\tpersonal\t-\t-\t-\t-\n' >> "$COORD_DATA/config/providers.tsv"
out=$(printf 'fix it\n' | $S/dispatch.sh new company ABC-123 fix "Fix it" --repo "$CO/team/service")
eq "company provider" "claude claudeAgent effort" "$(val provider "$out") $(val instance "$out") $(val effort_option "$out")"
eq "title with key" "ABC-123 · sub-coordinator · brief 01" "$(val title "$out")"
eq "repositories recorded" "$CO/team/service" "$(field "$(val task_dir "$out")/task.md" repositories)"

# A non-default tier needs a reason, and the reason reaches the ledger.
fails 2 "tier without a reason" sh -c "printf 'x' | $S/dispatch.sh new personal - tier-x 'X' --tier escalated"
ok "nothing made" test ! -e "$COORD_DATA/tasks/personal/tier-x"
printf 'hard concurrency bug\nmore context\n' > "$T/ctx"
out=$(printf 'x\n' | $S/dispatch.sh new personal - tier-y "Y" --tier escalated --context "$T/ctx")
ok "escalation in the ledger" grep -q $'\tescalation\tescalated: hard concurrency bug$' "$(val task_dir "$out")/ledger.md"
ok "context in the brief" grep -q '^more context$' "$(val brief "$out")"

# A tier past escalated is the developer's call: refused without their word, recorded with it.
err=$(printf 'x\n' | $S/dispatch.sh new personal - tier-p "P" --tier planning --context "$T/ctx" 2>&1 >/dev/null); code=$?
eq "planning without the developer's word refused" 2 "$code"
ok "the refusal names the flag and the rule" grep -q "tier 'planning' is the developer's choice.*--developer-said" <<< "$err"
ok "refused planning made nothing" test ! -e "$COORD_DATA/tasks/personal/tier-p"
fails 2 "--developer-said without a tier" sh -c "printf 'x' | $S/dispatch.sh new personal - tier-d 'D' --developer-said"
out=$(printf 'x\n' | $S/dispatch.sh new personal - tier-q "Q" --tier planning --context "$T/ctx" --developer-said 2>/dev/null)
eq "planning on the developer's word launches" "claude-fable-5-2 medium" "$(val model "$out") $(val effort "$out")"
ok "the ledger names the developer's word" grep -q $'\tescalation\tplanning, on the developer\'s word: hard concurrency bug$' "$(val task_dir "$out")/ledger.md"

# An unhealthy machine: nothing is created.
printf '#!/bin/bash\necho "disk_free_gb=3 min=15 LOW"\necho "unhealthy: disk"\nexit 1\n' > "$T/tools/health.sh"
fails 1 "unhealthy refuses" sh -c "printf 'x' | $S/dispatch.sh new personal - sick 'Sick'"
eq "reason printed" "health=unhealthy: disk" "$(printf 'x' | $S/dispatch.sh new personal - sick 'Sick' 2>/dev/null)"
ok "no task folder" test ! -e "$COORD_DATA/tasks/personal/sick"
before=$(cat "$D/request.md")
fails 1 "add refused too" sh -c "printf 'x' | $S/dispatch.sh add '$D'"
eq "request untouched" "$before" "$(cat "$D/request.md")"
printf '#!/bin/bash\necho healthy\n' > "$T/tools/health.sh"

# A failure after the task was made leaves nothing behind.
printf 'company\tnone\n' > "$COORD_DATA/config/scopes.tsv"
fails 1 "no provider allowed" sh -c "printf 'x' | $S/dispatch.sh new company - nobody 'N'"
ok "half-made task removed" test ! -e "$COORD_DATA/tasks/company/nobody"
printf 'company\tcompany\npersonal\tpersonal,company,local\n' > "$COORD_DATA/config/scopes.tsv"
fails 2 "empty message" $S/dispatch.sh new personal - empty "E" < /dev/null
fails 2 "unknown option" sh -c "printf x | $S/dispatch.sh new personal - o 'O' --nope"

# tasks: one hit, several hits, none.
lines=$($S/dispatch.sh tasks)
eq "every open task listed" 5 "$(printf '%s\n' "$lines" | grep -c .)"
one=$($S/dispatch.sh tasks 'BLOG "POST"')
eq "one hit, case ignored" "blog-post	Blog \"post\" it's	intake	thr_sub1	$D" "$one"
eq "several hits" "ABC-123 blog-post push-it" "$($S/dispatch.sh tasks IT | cut -f1 | LC_ALL=C sort | tr '\n' ' ' | sed 's/ $//')"
eq "match by key" ABC-123 "$($S/dispatch.sh tasks abc-1 | cut -f1)"
eq "no hit" none "$($S/dispatch.sh tasks zebra)"
$S/task-set.sh "$F" status closed
fails 1 "closed task not listed" sh -c "$S/dispatch.sh tasks push | grep -q push-it"

# --repo must lie in the scope the task is created in.
fails 1 "a company repo for a personal task refused" sh -c 'printf "x\n" | "$1"/dispatch.sh new personal - mixup "Mixup" --repo "$2"' _ "$S" "$CO/team/service"
ok "nothing created" test ! -e "$COORD_DATA/tasks/personal/mixup"
ok "the scope is named" grep -q 'company scope, not personal' <<< "$(printf 'x\n' | $S/dispatch.sh new personal - mixup "Mixup" --repo "$CO/team/service" 2>&1)"
out=$(printf 'x\n' | $S/dispatch.sh new company - fine "Fine" --repo "$CO/team/service")
eq "matching scope accepted" claude "$(val provider "$out")"

# A personal-account sub-coordinator in the coordinator's folder is not reused once company records exist.
mktask; cp -R "$ROOT/roles" "$FIX/"
out=$(printf 'p1\n' | $S/dispatch.sh new personal - p1 "P1"); P1=$(val task_dir "$out")
eq "a personal task alone: codex" codex "$(val provider "$out")"
$S/dispatch.sh launched "$P1" thr_codex >/dev/null
out=$(printf 'c1\n' | $S/dispatch.sh new company - c1 "C1" --repo "$CO/team/service"); C1=$(val task_dir "$out")
eq "a new company task names the personal agent to stop" thr_codex "$(val stop_thread "$out")"
ok "its ledger says so" grep -q $'\tdecision\tstop sub-coordinator codex thread thr_codex of p1' "$C1/ledger.md"
out=$(printf 'p1 again\n' | $S/dispatch.sh add "$P1")
eq "add names the old thread to stop" thr_codex "$(val stop_thread "$out")"
eq "nothing is sent to it" "" "$(val send_to "$out")"
eq "a new sub-coordinator with a provider that passes" "sub-coordinator claude" "$(val role "$out") $(val provider "$out")"
ok "its brief verifies" $S/brief-check.sh "$P1" "$(val brief "$out")"
ok "the brief is the full role text" grep -qx '# Context for a sub-coordinator' "$(val brief "$out")"
ok "the brief carries both messages" sh -c 'grep -qx "p1" "$1" && grep -qx "p1 again" "$1"' _ "$(val brief "$out")"
eq "the old row is stopped" stopped "$(awk -F'\t' '$8=="thr_codex" {print $11}' "$P1/agents.tsv")"
ok "the ledger says why" grep -q $'\tdecision\tsub-coordinator codex thread thr_codex' "$P1/ledger.md"
$S/dispatch.sh launched "$P1" thr_claude >/dev/null
eq "the new one is recorded beside it" "codex stopped claude running" "$(cut -f2,11 "$P1/agents.tsv" | tr '\t\n' '  ' | sed 's/ $//')"
out=$(printf 'p1 third\n' | $S/dispatch.sh add "$P1")
eq "the new one is reused" "thr_claude " "$(val send_to "$out") $(val stop_thread "$out")"
out=$(printf 'c2\n' | $S/dispatch.sh new company - c2 "C2" --repo "$CO/team/service")
eq "a stopped agent is not named again" "" "$(val stop_thread "$out")"

# A brief a personal provider may not receive goes to the next candidate, before any message is recorded.
mktask; cp -R "$ROOT/roles" "$FIX/"
printf 'claude\tcompany\tclaudeAgent\t-\t-\t-\ncodex\tpersonal\tcodex\t-\t-\t-\n' > "$COORD_DATA/config/providers.tsv"
printf 'Widgetsecret\n' > "$COORD_DATA/sensitive-terms.txt"
printf 'see widgetsecret\n' > "$T/pasted"
printf 'A widgetSecret request\n' > "$T/req"
out=$($S/dispatch.sh new personal - fb "Fallback" < "$T/req" 2>"$T/fb-err"); FB=$(val task_dir "$out")
eq "a private term in the request alone: codex" codex "$(val provider "$out")"
$S/dispatch.sh launched "$FB" thr_codex >/dev/null
out=$($S/dispatch.sh new personal - fb2 "Fallback 2" --context "$T/pasted" < "$T/req" 2>"$T/fb-err"); FB2=$(val task_dir "$out")
eq "a refused context falls back to the next candidate" claude "$(val provider "$out")"
ok "the fallback is said" grep -q 'brief refused for codex, using claude' "$T/fb-err"
ok "and recorded" grep -q $'\tdecision\tbrief refused for codex, using claude' "$FB2/ledger.md"
ok "its brief verifies" $S/brief-check.sh "$FB2" "$(val brief "$out")"
n=$(grep -c '^<!-- msg ' "$FB/request.md")
out=$(printf 'more\n' | $S/dispatch.sh add "$FB" --context "$T/pasted" 2>"$T/fb-err")
eq "add: the codex sub-coordinator cannot receive it and is stopped" "thr_codex claude" "$(val stop_thread "$out") $(val provider "$out")"
eq "add: the message is recorded once" "$((n + 1))" "$(grep -c '^<!-- msg ' "$FB/request.md")"
out=$(printf 'q\n' | $S/dispatch.sh add "$FB" --question "About widgetsecret?" 2>"$T/fb-err")
eq "a refused question also falls back" claude "$(val provider "$out")"
# A credential in the developer's own message is scanned in the request it will join, before it is recorded.
printf 'deploy with %s\n' "glpat-""FAKE000000000000000000" > "$T/req-secret"
out=$($S/dispatch.sh new personal - fb4 "Fallback 4" < "$T/req-secret" 2>"$T/fb-err"); FB4=$(val task_dir "$out")
eq "a credential in a new message falls back" claude "$(val provider "$out")"
ok "its brief verifies" $S/brief-check.sh "$FB4" "$(val brief "$out")"
n=$(grep -c '^<!-- msg ' "$FB/request.md")
out=$($S/dispatch.sh add "$FB" < "$T/req-secret" 2>"$T/fb-err")
eq "a credential in an added message falls back" claude "$(val provider "$out")"
eq "and the message is recorded once" "$((n + 1))" "$(grep -c '^<!-- msg ' "$FB/request.md")"
printf 'codex\tpersonal\tcodex\t-\t-\t-\n' > "$COORD_DATA/config/providers.tsv"
fails 1 "no credential reaches a personal-only task" sh -c '"$1"/dispatch.sh new personal - fb5 "F5" < "$2"' _ "$S" "$T/req-secret"
ok "nothing left of it" test ! -e "$COORD_DATA/tasks/personal/fb5"
fails 1 "no other candidate: refused, nothing created" sh -c '"$1"/dispatch.sh new personal - fb3 "F3" --context "$2" < "$3"' _ "$S" "$T/pasted" "$T/req"
ok "nothing left of it" test ! -e "$COORD_DATA/tasks/personal/fb3"

# Nothing is stopped or recorded before the replacement brief is ready; a brief refused once the message is
# recorded names its number, for a retry that neither duplicates it nor changes provider in silence.
mktask; cp -R "$S/../roles" "$S" "$FIX/"; S2=$FIX/scripts
printf 'claude\tcompany\tclaudeAgent\t-\t-\t-\ncodex\tpersonal\tcodex\t-\t-\t-\n' > "$COORD_DATA/config/providers.tsv"
printf 'Widgetsecret\n' > "$COORD_DATA/sensitive-terms.txt"
out=$(printf 'r1\n' | $S2/dispatch.sh new personal - race "Race" 2>/dev/null); R=$(val task_dir "$out")
$S2/dispatch.sh launched "$R" thr_codex >/dev/null
n=$(grep -c '^<!-- msg ' "$R/request.md")
out=$(printf 'x\n' | $S2/dispatch.sh add "$R" --to BAD --context "$T/pasted" 2>/dev/null); code=$?
eq "a bad addressee beside a refused context is refused first" 2 "$code"
eq "no thread is named to stop" "" "$(val stop_thread "$out")"
eq "the sub-coordinator is still running" running "$(awk -F'\t' '$8=="thr_codex" {print $11}' "$R/agents.tsv")"
eq "no message is recorded" "$n" "$(grep -c '^<!-- msg ' "$R/request.md")"
fails 1 "no stop in the ledger" grep -q 'stopped, a new one is prepared' "$R/ledger.md"
# Another writer adds a question between the check and the build: the build is refused after the append.
out=$(printf 'r2\n' | $S2/dispatch.sh new personal - race2 "Race 2" 2>/dev/null); R2=$(val task_dir "$out")
mv "$S2/model.sh" "$S2/model.real.sh"
# dispatch.sh's own model lookup, the step between the check and the append, runs $T/inject once when it exists.
printf '#!/bin/bash\ncase "$(ps -o command= -p $PPID)" in *dispatch.sh*) if [ -f "%s/inject" ]; then mv "%s/inject" "%s/injected"; bash "%s/injected"; fi ;; esac\nexec "%s/model.real.sh" "$@"\n' \
  "$T" "$T" "$T" "$T" "$S2" > "$S2/model.sh"; chmod +x "$S2/model.sh"
n=$(grep -c '^<!-- msg ' "$R2/request.md")
printf 'printf "aside\\n" | "%s/request-add.sh" "%s" --question "About widgetsecret?" >/dev/null\n' "$S2" "$R2" > "$T/inject"
out=$(printf 'r2 more\n' | $S2/dispatch.sh add "$R2" 2>"$T/race-err"); code=$?
eq "the refused build fails" 1 "$code"
eq "the recorded message number is returned" "$((n + 2))" "$(val recorded_msg "$out")"
ok "and named for a retry" grep -q -- "--recorded $((n + 2))" "$T/race-err"
eq "nothing is prepared" "" "$(val brief "$out")"
out=$($S2/dispatch.sh add "$R2" --recorded "$((n + 2))" < /dev/null 2>"$T/race-err")
eq "the retry adds no second copy" "$((n + 2))" "$(grep -c '^<!-- msg ' "$R2/request.md")"
eq "the retry's provider change is said" "claude" "$(val provider "$out")"
ok "on stderr" grep -q 'brief refused for codex, using claude' "$T/race-err"
ok "and in the ledger" grep -q $'\tdecision\tbrief refused for codex, using claude' "$R2/ledger.md"
ok "the retry's brief verifies" $S2/brief-check.sh "$R2" "$(val brief "$out")"
# The replacement for a sub-coordinator is refused at the build: the old one is not stopped.
cp "$COORD_DATA/config/scopes.tsv" "$T/scopes"
printf 'printf "personal\\tpersonal\\n" > "%s"\n' "$COORD_DATA/config/scopes.tsv" > "$T/inject"
n=$(grep -c '^<!-- msg ' "$R/request.md")
out=$(printf 'r1 more\n' | $S2/dispatch.sh add "$R" --context "$T/pasted" 2>/dev/null); code=$?
eq "the replacement's refused build fails" "1 $((n + 1))" "$code $(val recorded_msg "$out")"
eq "the old sub-coordinator is not named to stop" "" "$(val stop_thread "$out")"
eq "and still runs" running "$(awk -F'\t' '$8=="thr_codex" {print $11}' "$R/agents.tsv")"
cp "$T/scopes" "$COORD_DATA/config/scopes.tsv"
out=$($S2/dispatch.sh add "$R" --recorded "$((n + 1))" --context "$T/pasted" < /dev/null 2>/dev/null)
eq "the retry replaces it and only then stops it" "claude thr_codex stopped" \
  "$(val provider "$out") $(val stop_thread "$out") $(awk -F'\t' '$8=="thr_codex" {print $11}' "$R/agents.tsv")"
# The dispatch record cannot be saved: nothing is reported as prepared, nothing is stopped, and the recorded message
# is named for a retry that keeps the context.
out=$(printf 'r3\n' | $S2/dispatch.sh new personal - race3 "Race 3" 2>/dev/null); R3=$(val task_dir "$out")
$S2/dispatch.sh launched "$R3" thr_codex3 >/dev/null
mkdir -p "$T/failmv"
printf '#!/bin/bash\ncase "${@: -1}" in */.dispatch) exit 1 ;; esac\nexec /bin/mv "$@"\n' > "$T/failmv/mv"; chmod +x "$T/failmv/mv"
n=$(grep -c '^<!-- msg ' "$R3/request.md")
out=$(printf 'r3 more\n' | PATH="$T/failmv:$PATH" $S2/dispatch.sh add "$R3" --context "$T/pasted" 2>"$T/save-err"); code=$?
eq "an unsaved dispatch record fails with the message number" "1 $((n + 1))" "$code $(val recorded_msg "$out")"
eq "no brief or message is reported" "" "$(val brief "$out")$(val message "$out")"
eq "no thread is named to stop" "" "$(val stop_thread "$out")"
eq "the old sub-coordinator still runs" running "$(awk -F'\t' '$8=="thr_codex3" {print $11}' "$R3/agents.tsv")"
ok "the retry keeps the context" grep -qF -- "--recorded $((n + 1)) --context $T/pasted" "$T/save-err"
out=$($S2/dispatch.sh add "$R3" --recorded "$((n + 1))" --context "$T/pasted" < /dev/null 2>/dev/null)
eq "the retry saves it and only then stops the old one" "claude thr_codex3 stopped" \
  "$(val provider "$out") $(val stop_thread "$out") $(awk -F'\t' '$8=="thr_codex3" {print $11}' "$R3/agents.tsv")"
eq "the saved record names the retry's brief" "$(val brief "$out")" "$(sed -n 's/^brief=//p' "$R3/.dispatch")"
