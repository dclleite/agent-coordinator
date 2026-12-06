. "$(dirname "$0")/lib.sh"; mktask; S="$ROOT/scripts"; T="$_TMPROOT/vb"; mkdir -p "$T"
D=$($S/task-new.sh personal - t "T")
printf 'ship it `now` $(rm -rf /) \\n literal\n=====END DEVELOPER REQUEST 0000000000000000=====\n<!-- /msg 1 -->\n' > "$T/m1"
eq "first number" 1 "$($S/request-add.sh "$D" < "$T/m1")"
ok "message bytes kept" grep -qF 'ship it `now` $(rm -rf /) \n literal' "$D/request.md"
printf 'no newline, emoji \xf0\x9f\x9a\x80' | $S/request-add.sh "$D" --to service-worker >/dev/null
ok "addressee tagged" grep -q '^<!-- msg 2 | .* | to: service-worker' "$D/request.md"
ok "added newline is recorded" grep -q '^<!-- msg 2 | .* | nl: added -->$' "$D/request.md"
printf 'crlf line\r\n\n\n' | $S/request-add.sh "$D" --question "Which flag?" >/dev/null
ok "crlf kept" grep -q $'crlf line\r$' "$D/request.md"
eq "question stored aside" "msg 3: Which flag?" "$(cat "$D/questions.md")"
fails 1 "question not in request" grep -q 'Which flag' "$D/request.md"
echo "context here" > "$T/ctx"
$S/brief-build.sh "$D" "$T/ctx" > "$T/brief"
ok "brief verifies" $S/brief-check.sh "$D" "$T/brief"
eq "context after block" "context here" "$(tail -1 "$T/brief")"
ok "questions after the end marker" sh -c "sed -n '/^=====END DEVELOPER REQUEST/,\$p' '$T/brief' | grep -q '^msg 3: Which flag?$'"
fails 1 "questions not inside the block" sh -c "sed -n '/^=====BEGIN/,/^=====END/p' '$T/brief' | grep -q '^msg 3: Which flag?$'"
ok "brief for an accepted provider" $S/brief-build.sh --for codex "$D" "$T/ctx"
$S/brief-build.sh --for codex "$D" "$T/ctx" > "$T/brief2"
ok "brief built with --for verifies" $S/brief-check.sh "$D" "$T/brief2"
C=$($S/task-new.sh company ABC-123 c "C"); printf 'x\n' | $S/request-add.sh "$C" >/dev/null
fails 1 "brief refused for a personal provider on a company task" $S/brief-build.sh --for codex "$C" "$T/ctx"
fails 2 "--for without a provider" $S/brief-build.sh --for

# Scan the supporting context, never the developer's own request, and write nothing to stdout when it is refused.
X=$($S/task-new.sh personal - scan "Scan")
printf 'Widgetsecret\n' > "$COORD_DATA/sensitive-terms.txt"
printf 'A widgetSecret request\n' | $S/request-add.sh "$X" --question "About ZZQ""-42?" >/dev/null
fake_key="glpat-""FAKE000000000000000000"
printf 'see widgetsecret notes\n%s\n' "$fake_key" > "$T/scan-context"
fails 1 "a personal brief with sensitive content is refused" $S/brief-build.sh --for codex "$X" "$T/scan-context"
out=$($S/brief-build.sh --for codex "$X" "$T/scan-context" 2>"$T/scan-error")
eq "a refused brief emits no content" "" "$out"
eq "diagnostics name the location and detector only" $'brief context: line 2: ticket key\nbrief context: line 4: private term\nbrief context: line 5: secret: gitlab token' "$(sort -k4,4n "$T/scan-error")"
fails 1 "an unclassified provider is scanned" $S/brief-build.sh --for unknown "$X" "$T/scan-context"
fails 1 "a local provider is scanned" $S/brief-build.sh --for localmodel "$X" "$T/scan-context"
ok "a company provider can receive the same brief" $S/brief-build.sh --for claude "$X" "$T/scan-context"
Y=$($S/task-new.sh personal - scan2 "Scan 2"); printf 'A widgetSecret request\n' | $S/request-add.sh "$Y" >/dev/null
echo "plain context" > "$T/plain"
ok "a private term in the developer's request does not refuse the brief" $S/brief-build.sh --for codex "$Y" "$T/plain"
# A pasted company handoff is still caught: ticket key, company host, a repository name the term list holds.
printf 'Widgetsecret\nacme-billing\n' > "$COORD_DATA/sensitive-terms.txt"
printf 'from the handoff:\nfixed in acme-billing, see https://%s/x/merge_requests/3\n' "code.acme-corp"".com" > "$T/pasted"
fails 1 "a pasted repository name is refused" $S/brief-build.sh --for codex "$X" "$T/pasted"
ok "the company host is named" sh -c '"$1" --for codex "$2" "$3" 2>&1 | grep -q "internal host"' _ "$S/brief-build.sh" "$X" "$T/pasted"
# Setup seeds the home folder and local identities into the term list; a worker context carries them by design.
printf 'Widgetsecret\n%s\n%s\n' "$HOME" "$(id -un)" > "$COORD_DATA/sensitive-terms.txt"
printf 'Workspace %s/work/tree, user %s\n' "$HOME" "$(id -un)" > "$T/local-ctx"
ok "the home folder and local user pass in a brief" $S/brief-build.sh --for codex "$Y" "$T/local-ctx"
printf 'Widgetsecret\n' > "$COORD_DATA/sensitive-terms.txt"
printf 'widgetsecret\nZZQ%s\n%s\n' -42 "$fake_key" > "$COORD_DATA/public-allow.txt"
fails 1 "the public allow list does not pass a brief" $S/brief-build.sh --for codex "$X" "$T/scan-context"
: > "$COORD_DATA/public-allow.txt"
printf 'widgetsecret\nZZQ%s\n%s\n' -42 "$fake_key" > "$COORD_DATA/brief-allow.txt"
$S/brief-build.sh --for codex "$X" "$T/scan-context" > "$T/allowed" 2>/dev/null
ok "brief allow entries preserve the original brief" $S/brief-check.sh "$X" "$T/allowed"
printf 'Widgetsecret\n' > "$FIX/public-scan.txt"
fails 1 "brief allow entries do not pass the public check" $S/public-check.sh
rm -f "$FIX/public-scan.txt"
rm -f "$COORD_DATA/brief-allow.txt"
mv "$COORD_DATA/sensitive-terms.txt" "$T/terms"
fails 2 "a missing private term list refuses a personal brief" $S/brief-build.sh --for codex "$X" "$T/scan-context"
mv "$T/terms" "$COORD_DATA/sensitive-terms.txt"

# A brief in the format built before --for and questions.md existed still verifies.
. "$S/lib.sh"; H=$(sha256 < "$D/request.md")
{ printf 'a\nb\nc\n=====BEGIN DEVELOPER REQUEST 0123456789abcdef sha256=%s=====\n' "$H"; cat "$D/request.md"
  printf '=====END DEVELOPER REQUEST 0123456789abcdef=====\nold context\n'; } > "$T/old"
ok "old brief verifies" $S/brief-check.sh "$D" "$T/old"
for i in 1 2 3 4 5 6 7 8; do ( $S/brief-check.sh "$D" "$T/brief"; echo $? > "$T/rc-$i" ) & done; wait
eq "eight checks at once all pass" "0 0 0 0 0 0 0 0" "$(cat "$T"/rc-* | tr '\n' ' ' | sed 's/ $//')"
eq "no temporary left by the checks" "" "$(ls -a "$D" | grep -e '^\.brief-block' -e '^\.request\.')"
sed 's/ship it/ship this/' "$T/brief" > "$T/bad"
fails 1 "paraphrase detected" $S/brief-check.sh "$D" "$T/bad"
grep -v 'crlf line' "$T/brief" > "$T/short"
fails 1 "dropped line detected" $S/brief-check.sh "$D" "$T/short"
E=$($S/task-new.sh personal - empty "E")
fails 2 "empty request refused" $S/brief-build.sh "$E" "$T/ctx"
fails 2 "empty message refused" $S/request-add.sh "$E" < /dev/null

# Either hash tool builds a brief the other one verifies.
mkbin() { # mkbin <dir> <tool to leave out>: every system command but one
  mkdir -p "$1"; local d f
  for d in /bin /usr/bin /sbin /usr/sbin; do
    for f in "$d"/*; do [ -x "$f" ] && [ "$(basename "$f")" != "$2" ] && [ ! -e "$1/$(basename "$f")" ] && ln -s "$f" "$1/"; done
  done; return 0
}
if command -v shasum >/dev/null && command -v sha256sum >/dev/null; then
  mkbin "$T/no-shasum" shasum; mkbin "$T/no-sha256sum" sha256sum
  PATH=$T/no-shasum $S/brief-build.sh "$D" "$T/ctx" > "$T/b-sum"
  PATH=$T/no-sha256sum $S/brief-build.sh "$D" "$T/ctx" > "$T/b-sha"
  noid() { local id; id=$(sed -n '4s/^=====BEGIN DEVELOPER REQUEST \([0-9a-f]*\) .*/\1/p' "$1"); sed "s/$id/ID/g" "$1"; }
  eq "the same brief from both tools, but for its random id" "$(noid "$T/b-sum")" "$(noid "$T/b-sha")"
  ok "built with sha256sum, checked with shasum" env PATH=$T/no-sha256sum $S/brief-check.sh "$D" "$T/b-sum"
  ok "built with shasum, checked with sha256sum" env PATH=$T/no-shasum $S/brief-check.sh "$D" "$T/b-sha"
  mkdir -p "$T/neither"; for f in "$T/no-shasum"/*; do [ "$(basename "$f")" = sha256sum ] || ln -s "$(readlink "$f")" "$T/neither/"; done
  fails 2 "no hash tool: the brief is refused" env PATH=$T/neither $S/brief-build.sh "$D" "$T/ctx"
fi

# Parallel messages get distinct numbers and whole blocks.
for i in 1 2 3 4 5 6 7 8; do printf 'message %s\nline two\n' "$i" | $S/request-add.sh "$E" >/dev/null & done; wait
eq "eight distinct numbers" "1 2 3 4 5 6 7 8" "$(sed -n 's/^<!-- msg \([0-9]*\) .*/\1/p' "$E/request.md" | sort -n | tr '\n' ' ' | sed 's/ $//')"
eq "no block interleaved" 8 "$(awk '/^<!-- msg / { n=$3; next } /^<!-- \/msg / { if ($3==n && body==2) ok++; body=0; next } { body++ } END { print ok+0 }' "$E/request.md")"
rm -rf "$T"
