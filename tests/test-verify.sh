. "$(dirname "$0")/lib.sh"; mktask; S="$ROOT/scripts"
# verify.sh compares task records with fake acli and glab on PATH; nothing here reaches a real tracker or host.
T=$_TMPROOT/bin; mkdir -p "$T"; LOG=$_TMPROOT/calls; : > "$LOG"
printf 'tracker\tABC\tacme.example.invalid\nmr-host\tgit.example.invalid\n' > "$COORD_DATA/config/verify.tsv"
cat > "$T/acli" <<F
#!/bin/bash
echo "acli \$*" >> "$LOG"
[ "\$2 \$3" = "auth status" ] && { [ -n "\${ACLI_OUT:-}" ] && exit 1; echo "  Site: \${ACLI_SITE:-acme.example.invalid}"; exit 0; }
case \$4 in
  ABC-1) c=done n=Done ;; ABC-2) c=indeterminate n="In Progress" ;; ABC-3) c=new n=Open ;;
  *) echo "Error: not found" >&2; exit 1 ;;
esac
printf '{"fields":{"status":{"description":"x","name":"%s","statusCategory":{"id":3,"key":"%s","name":"y"}}},"key":"%s"}\n' "\$n" "\$c" "\$4"
F
cat > "$T/glab" <<F
#!/bin/bash
echo "glab \$*" >> "$LOG"
for a; do p=\$a; done
case \$p in
  */merge_requests/1) s=merged ;; */merge_requests/2) s=opened ;; */merge_requests/3) s=closed ;;
  */merge_requests/4) s=opened pf=failed ;;
  */merge_requests/5) echo "ERROR Get \"https://x/api\": dial tcp: i/o timeout" >&2; exit 1 ;;
  *) echo "ERROR 404 Not Found" >&2; exit 1 ;;
esac
printf '{"iid":1,"description":"says \\\\"state\\\\": \\\\"merged\\\\"","state":"%s","head_pipeline":{"id":9,"status":"%s","detailed_status":{"x":1}},"author":{"state":"active"}}\n' "\$s" "\${pf:-success}"
F
chmod +x "$T/acli" "$T/glab"; PATH=$T:$PATH
new() { $S/task-new.sh personal "$1" "$2" "$2"; }
V() { $S/verify.sh "$@" 2>&1; }

A=$(new ABC-1 done-open); $S/task-set.sh "$A" stage build
eq "ticket done, task open" "mismatch: ABC-1-done-open: ticket ABC-1 is done (Done) and the task is open; if it is finished: scripts/task-set.sh $A stage done" "$(V "$A" | grep '^mismatch')"
fails 1 "a mismatch exits 1" $S/verify.sh "$A"
B=$(new ABC-3 closed-open); $S/task-set.sh "$B" stage done
ok "task closed, ticket open" sh -c "'$S/verify.sh' '$B' | grep -q '^mismatch: ABC-3-closed-open: the task is done and ticket ABC-3 is still Open'"
C=$(new ABC-2 fine); $S/task-set.sh "$C" stage build
ok "agreeing records exit 0" $S/verify.sh "$C"
eq "agreeing records: only the summary" "checked 1 tasks, 1 tickets and merge requests: 0 mismatches, 0 unknown" "$(V "$C")"
X=$(new ABC-404 missing)
ok "a key that does not resolve" sh -c "'$S/verify.sh' '$X' | grep -q '^mismatch: ABC-404-missing: ticket ABC-404 does not resolve on acme.example.invalid'"

M=$(new - mrs); $S/task-set.sh "$M" stage build
$S/task-set.sh "$M" merge_requests "https://git.example.invalid/team/app/-/merge_requests/1 (merged abc), team/app!3,https://git.example.invalid/team/app/-/merge_requests/4,team/app!77"
out=$(V "$M")
ok "MR merged, task still building" grep -q "^mismatch: mrs: MR https://git.example.invalid/team/app/-/merge_requests/1 is merged and the task is still at build; if so: scripts/task-set.sh $M stage watch$" <<< "$out"
ok "MR closed, task open" grep -q '^mismatch: mrs: MR team/app!3 was closed without merging' <<< "$out"
ok "an open MR with a failed pipeline is a note" grep -q '^note: mrs: MR https://git.example.invalid/team/app/-/merge_requests/4 is open and its pipeline failed$' <<< "$out"
ok "an MR that does not resolve" grep -q '^mismatch: mrs: MR team/app!77 does not resolve on git.example.invalid$' <<< "$out"
eq "summary" "checked 1 tasks, 4 tickets and merge requests: 3 mismatches, 0 unknown" "$(tail -1 <<< "$out")"
ok "the project path is encoded and the host named" grep -q 'glab api --hostname git.example.invalid projects/team%2Fapp/merge_requests/3' "$LOG"
N=$(new - closed-mr); $S/task-set.sh "$N" merge_requests "team/app!2"; $S/task-set.sh "$N" status closed
ok "MR open, task closed" sh -c "'$S/verify.sh' '$N' | grep -q '^mismatch: closed-mr: MR team/app!2 is still open and the task is closed'"
W=$(new - watching); $S/task-set.sh "$W" stage watch; $S/task-set.sh "$W" merge_requests "team/app!1"
ok "MR merged while watching agrees" $S/verify.sh "$W"
K=$(new - noted); $S/task-set.sh "$K" stage watch; $S/task-set.sh "$K" merge_requests "team/app!1 (ready, awaiting review),team/app!1"
eq "a note with a comma is not a reference" "checked 1 tasks, 2 tickets and merge requests: 0 mismatches, 0 unknown" "$(V "$K")"
G=$(new - garbage); $S/task-set.sh "$G" merge_requests "see the thread"
ok "a reference that is not an MR" sh -c "'$S/verify.sh' '$G' | grep -q \"^mismatch: garbage: merge request 'see' is neither\""

# Unknown: never a mismatch.
H=$(new - slow); $S/task-set.sh "$H" merge_requests "team/app!5,team/app!5"
: > "$LOG"
ok "an unreachable host is unknown, exit 0" $S/verify.sh "$H"
eq "the host is asked once" 1 "$(grep -c 'merge_requests/5' "$LOG")"
eq "two unknown lines" 2 "$(V "$H" | grep -c '^unknown: slow: MR team/app!5: git.example.invalid')"
ok "the reason is the error, not the URL" sh -c "'$S/verify.sh' '$H' | grep -q 'could not be asked (dial tcp: i/o timeout)'"
O=$(new - other-host); $S/task-set.sh "$O" merge_requests "https://elsewhere.invalid/a/b/-/merge_requests/1"
ok "a host outside the table is unknown and not asked" sh -c "'$S/verify.sh' '$O' | grep -q '^unknown: other-host: MR .*elsewhere.invalid is not an mr-host'"
eq "elsewhere never asked" 0 "$(grep -c elsewhere "$LOG")"
ok "logged out: unknown" sh -c "ACLI_OUT=1 '$S/verify.sh' '$A' | grep -q '^unknown: ABC-1-done-open: ticket ABC-1: acli is not logged in'"
ok "logged out exits 0" env ACLI_OUT=1 $S/verify.sh "$A"
ok "another site: unknown" sh -c "ACLI_SITE=other.invalid '$S/verify.sh' '$A' | grep -q 'acli is logged in to other.invalid, not acme.example.invalid'"
Z=$(new ACME-1 no-row)
ok "a prefix with no tracker row: unknown" sh -c "'$S/verify.sh' '$Z' | grep -q 'no tracker row for ACME'"
# Without the CLIs at all (PATH without the fakes).
NOP=$_TMPROOT/nop; mkdir -p "$NOP"; for c in bash sh awk sed grep head cut tr mktemp rm basename dirname cat date env timeout gtimeout perl; do
  p=$(command -v $c 2>/dev/null) && ln -s "$p" "$NOP/$c"; done
ok "no acli: unknown" sh -c "PATH='$NOP' '$S/verify.sh' '$A' | grep -q '^unknown: ABC-1-done-open: ticket ABC-1: acli is not installed'"
ok "no glab: unknown" sh -c "PATH='$NOP' '$S/verify.sh' '$M' | grep -q '^unknown: mrs: MR team/app!3: glab is not installed'"
ok "no CLIs exits 0" env PATH="$NOP" $S/verify.sh "$M"

# Default: open tasks only; --all adds the closed ones. Nothing is written.
before=$(cat "$COORD_DATA"/tasks/*/*/task.md | cksum)
ok "the default skips closed tasks" sh -c "! '$S/verify.sh' | grep -q closed-mr"
ok "--all includes them" sh -c "'$S/verify.sh' --all | grep -q '^mismatch: closed-mr'"
eq "records unchanged" "$before" "$(cat "$COORD_DATA"/tasks/*/*/task.md | cksum)"
fails 1 "acli was never asked to write" grep -qvE '^acli (jira auth status|jira workitem view [A-Z]+-[0-9]+ --fields status --json)$' <(grep '^acli' "$LOG")
fails 2 "usage" $S/verify.sh --bogus
fails 2 "not a task" $S/verify.sh "$_TMPROOT"
