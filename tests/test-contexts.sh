. "$(dirname "$0")/lib.sh"; mktask; S=$ROOT/scripts
T=$_TMPROOT; WT="$T/external worktree"; WR="$T/runtime/worktrees"; XD="$T/zsh profile"
mkdir -p "$WR/nested" "$XD" "$T/codex home/shell_snapshots"
git -C "$CO" init -q
git -C "$CO" -c user.name=Fixture -c user.email=fixture@example.invalid commit --allow-empty -qm initial
git -C "$CO" worktree add -qd "$WT"
ln -s "$CO" "$T/company-alias"
printf '%s\n' "$WR" > "$COORD_DATA/config/company-roots.txt"
git -C "$PE" init -q
git -C "$PE" -c user.name=Fixture -c user.email=fixture@example.invalid commit --allow-empty -qm initial
git -C "$PE" worktree add -qd "$WR/personal-wt"
mkdir -p "$T/cleanup-only"; printf '%s\n' "$T/cleanup-only" > "$COORD_DATA/config/worktree-roots.txt"
# A checkout routed to a scope with no context row, with a worktree under the company root; and a personal
# checkout's worktree placed inside the company-routed folder.
mkdir -p "$T/side"; printf '%s\tcodex\tside\n' "$T/side" >> "$COORD_DATA/config/routing.tsv"
git -C "$T/side" init -q
git -C "$T/side" -c user.name=Fixture -c user.email=fixture@example.invalid commit --allow-empty -qm initial
git -C "$T/side" worktree add -qd "$WR/side-wt"
git -C "$PE" worktree add -qd "$CO/personal-wt"
company_env="$T/company env"; personal_env="$T/personal's env"
printf '  export FIXTURE_COMPANY_TOKEN="company test value"\n' > "$company_env"
printf 'export FIXTURE_PERSONAL_TOKEN="personal test value"\n' > "$personal_env"
for pair in claude:company codex:personal localmodel:local missing:personal; do
  eq "terminal launch marks ${pair%%:*}" "${pair#*:}" \
    "$(COORD_ACCOUNT_KIND=incorrect "$S/agent-env.sh" "${pair%%:*}" -- printenv COORD_ACCOUNT_KIND)"
done
{
  printf 'work\tcompany\t%s\tcompany\tGLAB_CONFIG_DIR=%s\tGOOGLE_WORKSPACE_CLI_CONFIG_DIR=%s\n' \
    "$company_env" "$T/company glab" "$T/company gws"
  printf 'home\tpersonal\t%s\tpersonal\tGLAB_CONFIG_DIR=%s\tGOOGLE_WORKSPACE_CLI_CONFIG_DIR=%s\n' \
    "$personal_env" "$T/personal glab" "$T/personal gws"
} > "$COORD_DATA/config/contexts.tsv"

eq 'a company folder uses its named context' work "$("$S/route.sh" context "$CO/team")"
eq 'a symlink follows the physical company path' work "$("$S/route.sh" context "$T/company-alias/team")"
eq 'a detached worktree follows its main checkout' work "$("$S/route.sh" context "$WT/subfolder")"
eq 'a configured company worktree home applies to its descendants' work "$("$S/route.sh" context "$WR/nested")"
eq 'a personal worktree under a company root follows its origin' home "$("$S/route.sh" context "$WR/personal-wt")"
fails 1 'a worktree whose main checkout has no context gets none, not the company root' "$S/route.sh" context "$WR/side-wt"
eq "an explicit company route for the worktree's own folder still wins" work "$("$S/route.sh" context "$CO/personal-wt")"
eq "cleanup's worktree roots do not make a folder company" home "$("$S/route.sh" context "$T/cleanup-only")"
eq 'personal folder' home "$("$S/route.sh" context "$PE/app")"
eq 'the coordinator folder follows its routed scope' home "$("$S/route.sh" context "$FIX")"
eq 'prefix uses directory boundaries' home "$("$S/route.sh" context "$CO-other")"

if ! command -v zsh >/dev/null 2>&1; then echo 'zsh unavailable, skipping the shell startup checks'; exit; fi
if "$S/contexts.sh" hook --out "$XD/hook.zsh"; then
  eq 'the hook is written whole, owner-only' 600 "$(stat -f %Lp "$XD/hook.zsh" 2>/dev/null || stat -c %a "$XD/hook.zsh")"
  ok 'generated hook contains no fixture values' sh -c '! grep -q "test value" "$1"' _ "$XD/hook.zsh"
else
  ok 'generated hook' false
  exit
fi
printf 'source %q\n' "$XD/hook.zsh" > "$XD/.zshenv"
cp "$XD/.zshenv" "$XD/pristine"

probe() {
  local at=$1 kind=$2 opts=$3; shift 3
  (cd "$at" && export ZDOTDIR="$XD" FIXTURE_COMPANY_TOKEN='inherited company value' &&
    unset COORD_ACCOUNT_KIND &&
    if [ "$kind" = unset ]; then zsh "$opts" "$@"; else COORD_ACCOUNT_KIND=$kind zsh "$opts" "$@"; fi)
}
show='print -r -- "${FIXTURE_COMPANY_TOKEN-unset}|${FIXTURE_PERSONAL_TOKEN-unset}|${GLAB_CONFIG_DIR-unset}|${GOOGLE_WORKSPACE_CLI_CONFIG_DIR-unset}"'
company="company test value|unset|$T/company glab|$T/company gws"
personal="unset|personal test value|$T/personal glab|$T/personal gws"
empty='unset|unset|unset|unset'

eq 'company shell in company folder' "$company" "$(probe "$CO/team" company -c "$show")"
eq 'company shell in personal folder' "$personal" "$(probe "$PE" company -c "$show")"
eq 'company shell in a detached worktree' "$company" "$(probe "$WT" company -c "$show")"
eq 'company shell in a configured worktree home' "$company" "$(probe "$WR/nested" company -c "$show")"
eq 'company shell in a personal worktree under a company root' "$personal" "$(probe "$WR/personal-wt" company -c "$show")"
eq 'personal shell in a personal worktree under a company root' "$personal" "$(probe "$WR/personal-wt" personal -c "$show")"
eq 'company shell in a worktree whose main checkout has no context' "$empty" "$(probe "$WR/side-wt" company -c "$show")"
eq 'company shell in a personal worktree inside a company-routed folder' "$company" "$(probe "$CO/personal-wt" company -c "$show")"
eq 'untagged interactive shell in company folder' "$company" "$(probe "$CO" unset -ic "$show")"
eq 'untagged non-interactive shell in company folder' "$empty" "$(probe "$CO" unset -c "$show")"
for kind in personal local; do
  eq "$kind shell in company folder" "$empty" "$(probe "$CO" "$kind" -c "$show")"
  eq "$kind shell in company worktree" "$empty" "$(probe "$WT" "$kind" -c "$show")"
  eq "$kind shell in personal folder" "$personal" "$(probe "$PE" "$kind" -c "$show")"
  eq "$kind interactive shell cannot bypass the veto" "$empty" "$(probe "$CO" "$kind" -ic "$show")"
done
eq 'company shell switches contexts on cd' "$company
$personal
$company" "$(probe "$CO" company -c "$show; cd \"\$1\"; $show; cd \"\$2\"; $show" _ "$PE" "$WT")"
eq 'personal shell clears and restores personal config on cd' "$personal
$empty
$personal" "$(probe "$PE" personal -c "$show; cd \"\$1\"; $show; cd \"\$2\"; $show" _ "$CO" "$FIX")"
launch() {
  ZDOTDIR="$XD" AGENT_DIR="$1" FIXTURE_COMPANY_TOKEN='inherited company value' \
    GOOGLE_WORKSPACE_CLI_CONFIG_DIR="$T/company gws" "$S/agent-env.sh" "$2" -- \
    bash -c 'printf "%s|%s|%s\n" "$COORD_ACCOUNT_KIND" "${FIXTURE_COMPANY_TOKEN-unset}" "${GOOGLE_WORKSPACE_CLI_CONFIG_DIR-unset}"'
}
eq 'the company terminal launcher activates company credentials before Bash' "company|company test value|$T/company gws" "$(launch "$CO" claude)"
eq 'the personal terminal launcher applies personal config before Bash' "personal|unset|$T/personal gws" "$(launch "$PE" codex)"
out=$(launch "$CO" codex)
eq 'the personal terminal launcher clears company values before Bash' 'personal|unset' "${out%|*}"
case "${out##*|}" in */GOOGLE_WORKSPACE_CLI_CONFIG_DIR) PASS=$((PASS+1)) ;; *) FAIL=$((FAIL+1)); echo "FAIL: a personal launch in a company folder keeps the launcher's empty folder (${out##*|})" ;; esac
glab_at() { ZDOTDIR="$XD" AGENT_DIR="$1" GLAB_CONFIG_DIR="$T/company glab" "$S/agent-env.sh" "$2" -- \
  bash -c 'd=${GLAB_CONFIG_DIR-unset}; [ -d "$d" ] && [ -z "$(ls -A "$d")" ] && echo "empty ${d##*/}" || echo "$d"'; }
eq 'a personal launch in a company folder: glab sees an empty folder' 'empty GLAB_CONFIG_DIR' "$(glab_at "$CO" codex)"
eq 'a personal launch in a personal folder: the personal glab folder' "$T/personal glab" "$(glab_at "$PE" codex)"
eq 'a personal agent that moves to a company folder gets the empty folder back' 'empty GLAB_CONFIG_DIR' \
  "$(ZDOTDIR="$XD" AGENT_DIR="$PE" "$S/agent-env.sh" codex -- zsh -c 'cd "$1"; d=$GLAB_CONFIG_DIR; [ -d "$d" ] && echo "empty ${d##*/}"' _ "$CO")"
eq 'a company launch in a company folder: the company glab folder' "$T/company glab" "$(glab_at "$CO" claude)"


verify() { ZDOTDIR="$XD" "$S/verify.sh" --contexts "$CO" "$PE" "$T/codex home"; }
ok 'verify passes on a clean startup and snapshot' verify
printf 'export FIXTURE_COMPANY_TOKEN="snapshot fixture only"\n' > "$T/codex home/shell_snapshots/saved.sh"
fails 1 'verify rejects a snapshot leak' verify
eq 'snapshot check prints the name only' 'mismatch: Codex shell snapshot names FIXTURE_COMPANY_TOKEN' "$(verify)"
rm "$T/codex home/shell_snapshots/saved.sh"
printf 'export FIXTURE_COMPANY_TOKEN="startup fixture only"\n' >> "$XD/.zshenv"
fails 1 'verify rejects an export after the hook' verify
out=$(verify)
eq 'startup check prints the names only' 'mismatch: personal shell in the company path carries FIXTURE_COMPANY_TOKEN
mismatch: personal shell in the personal path carries FIXTURE_COMPANY_TOKEN' "$out"
cp "$XD/pristine" "$XD/.zshenv"

# An env-file line is one plain assignment: a second name, a second statement, a command or a CR refuses the
# whole context, in the hook, the generator and verify.
cp "$company_env" "$T/company env.orig"
sneak='print -r -- "${FIXTURE_SNEAK-unset}"'
tk=FIXTURE_COMPANY_TOKEN
for bad in "export $tk=one FIXTURE_SNEAK=two" "export $tk=one; export FIXTURE_SNEAK=two" \
  "export $tk=\$(touch '$T/ran')" "export $tk=\"\${FIXTURE_SNEAK:=two}\"" "export $tk=crlf"$'\r'; do
  { cat "$T/company env.orig"; printf '%s\n' "$bad"; } > "$company_env"
  eq "hook refuses: $(printf '%s' "$bad" | tr -d '\r')" "$empty|unset" "$(probe "$CO/team" company -c "$show; $sneak" | paste -sd'|' -)"
  fails 1 "generator refuses: $(printf '%s' "$bad" | tr -d '\r')" "$S/contexts.sh" hook
  fails 1 "verify refuses: $(printf '%s' "$bad" | tr -d '\r')" verify
done
ok 'no command ran' test ! -e "$T/ran"
cp "$XD/hook.zsh" "$XD/hook.before"
fails 1 'a refused env file writes no hook' "$S/contexts.sh" hook --out "$XD/hook.zsh"
ok 'the previous hook is kept' cmp "$XD/hook.before" "$XD/hook.zsh"
eq 'no temporary is left beside it' "" "$(ls -A "$XD" | grep '^\.context-hook')"
fails 2 'hook --out needs a file' "$S/contexts.sh" hook --out
# The second guard: even a line the pattern lets through cannot export a name the hook does not manage.
sed 's/^\(  typeset -g _coord_context_line=\).*/\1'"'"'^export ([A-Z_]+)=.*$'"'"'/' "$XD/hook.zsh" > "$XD/loose.zsh"
printf 'source %q\n' "$XD/loose.zsh" > "$XD/.zshenv"
{ cat "$T/company env.orig"; printf 'export %s=one FIXTURE_SNEAK=two\n' "$tk"; } > "$company_env"
eq 'a name exported beside a managed one is removed and the context refused' "$empty|unset" "$(probe "$CO/team" company -c "$show; $sneak" | paste -sd'|' -)"
cp "$XD/pristine" "$XD/.zshenv"
for name in REPLY MATCH MBEGIN MEND; do
  { cat "$T/company env.orig"; printf 'export %s=x\n' "$name"; } > "$company_env"
  fails 2 "reserved hook local $name" "$S/contexts.sh" hook
done
printf '%s\n' "export FIXTURE_COMPANY_TOKEN='company test value'" '# a comment with \ and `' > "$company_env"
eq 'single quotes and any comment are accepted' "$company" "$(probe "$CO/team" company -c "$show")"
cp "$T/company env.orig" "$company_env"

# Values are data and names are plain: zsh's own parameters, a typed name, an expansion or an equals or tilde
# word never reaches the shell as code.
{ cat "$T/company env.orig"; printf 'export SECONDS=SECONDS+100000\n'; } > "$company_env"
fails 2 'generator refuses a zsh special name' "$S/contexts.sh" hook
fails 2 'verify refuses a zsh special name' verify
sed 's/^\(  _coord_context_names\[work\]=\).*/\1$'"'"'FIXTURE_COMPANY_TOKEN\\nSECONDS'"'"'/' "$XD/hook.zsh" > "$XD/special.zsh"
printf 'source %q\n' "$XD/special.zsh" > "$XD/.zshenv"
counter='export SECONDS; cd "$1"; print -r -- "$(( SECONDS < 1000 ))|${FIXTURE_COMPANY_TOKEN-unset}"; cd "$2"; print -r -- "$(( SECONDS < 1000 ))"'
eq 'a hook that still names SECONDS refuses it, and the counter keeps its value' $'1|unset\n1' \
  "$(probe "$PE" company -c "$counter" _ "$CO/team" "$PE")"
cp "$XD/pristine" "$XD/.zshenv"
{ cat "$T/company env.orig"; printf 'export FIXTURE_TYPED=changed\n'; } > "$company_env"
"$S/contexts.sh" hook --out "$XD/typed.zsh"
printf 'source %q\n' "$XD/typed.zsh" > "$XD/.zshenv"
eq 'a name the shell already holds with a type is refused' 'keep|unset' \
  "$(probe "$PE" company -c 'typeset -rx FIXTURE_TYPED=keep; cd "$1" 2>/dev/null; print -r -- "$FIXTURE_TYPED|${FIXTURE_COMPANY_TOKEN-unset}"' _ "$CO/team")"
cp "$XD/pristine" "$XD/.zshenv"
printf 'export FIXTURE_COMPANY_TOKEN="$RANDOM"\n' > "$company_env"
eq 'a reference to a special parameter is refused' "$empty" "$(probe "$CO/team" company -c "$show")"
printf 'export FIXTURE_COMPANY_TOKEN==ls\n' > "$company_env"
eq 'an equals word is kept as data' '=ls' "$(probe "$CO/team" company -c 'print -r -- "$FIXTURE_COMPANY_TOKEN"')"
printf 'export FIXTURE_COMPANY_TOKEN=x"$HOME"'"'"'$HOME'"'"'\n' > "$company_env"
eq 'quotes are removed and only a plain reference is read' "x$HOME\$HOME" "$(probe "$CO/team" company -c 'print -r -- "$FIXTURE_COMPANY_TOKEN"')"
printf 'export FIXTURE_COMPANY_TOKEN=~/x\n' > "$company_env"
fails 1 'generator refuses a tilde word' "$S/contexts.sh" hook
# A reference to an earlier line of the same file reads the value that line set, as sourcing the file does.
printf '%s\n' 'export FIXTURE_COMPANY_TOKEN=one' 'export FIXTURE_ALIAS="$FIXTURE_COMPANY_TOKEN-${FIXTURE_COMPANY_TOKEN}"' > "$company_env"
"$S/contexts.sh" hook --out "$XD/alias.zsh"
printf 'source %q\n' "$XD/alias.zsh" > "$XD/.zshenv"
sourced=$(env -i HOME="$HOME" PATH="$PATH" zsh -fc 'set -a; . "$1"; print -r -- "$FIXTURE_COMPANY_TOKEN|$FIXTURE_ALIAS"' _ "$company_env")
eq 'sourcing the two-line fixture' 'one|one-one' "$sourced"
eq 'the hook gives an aliased value what sourcing gives' "$sourced" \
  "$(probe "$CO/team" company -c 'print -r -- "$FIXTURE_COMPANY_TOKEN|${FIXTURE_ALIAS-unset}"')"
cp "$XD/pristine" "$XD/.zshenv"
# The after-check: whatever sets a name the hook did not mean to set, its old value comes back and the context is refused.
cp "$T/company env.orig" "$company_env"
sed 's/^_coord_context_refs() {$/&\
  typeset -gx FIXTURE_COUNTER=changed; typeset -g FIXTURE_NEWNAME=x/' "$XD/hook.zsh" > "$XD/leaky.zsh"
printf 'source %q\n' "$XD/leaky.zsh" > "$XD/.zshenv"
eq 'a changed export is restored and a new name removed' '1|unset|unset' \
  "$(probe "$PE" company -c 'export FIXTURE_COUNTER=1; cd "$1"; print -r -- "$FIXTURE_COUNTER|${FIXTURE_NEWNAME-unset}|${FIXTURE_COMPANY_TOKEN-unset}"' _ "$CO/team")"
cp "$XD/pristine" "$XD/.zshenv"
cp "$T/company env.orig" "$company_env"

printf 'export FIXTURE_NEW_TOKEN="new fixture only"\n' >> "$company_env"
eq 'a stale hook never adds an export it cannot later clear' "$empty" "$(probe "$CO" company -c "$show")"
# Rows with different selector sets: a selector the chosen row omits stays the launcher's empty folder.
cp "$T/company env.orig" "$company_env"
{
  printf 'work\tcompany\t%s\tcompany\tGLAB_CONFIG_DIR=%s\tGOOGLE_WORKSPACE_CLI_CONFIG_DIR=%s\n' \
    "$company_env" "$T/company glab" "$T/company gws"
  printf 'home\tpersonal\t%s\tpersonal\tGOOGLE_WORKSPACE_CLI_CONFIG_DIR=%s\n' "$personal_env" "$T/personal gws"
} > "$COORD_DATA/config/contexts.tsv"
"$S/contexts.sh" hook --out "$XD/hook.zsh"
eq 'a personal launch in a personal folder: a selector its row omits stays empty' 'empty GLAB_CONFIG_DIR' "$(glab_at "$PE" codex)"
eq 'and the selector its row names is set' "personal|unset|$T/personal gws" "$(launch "$PE" codex)"
eq 'a personal launch in a company folder: glab is empty' 'empty GLAB_CONFIG_DIR' "$(glab_at "$CO" codex)"
eq 'a personal agent that moves from a company to a personal folder keeps glab empty' 'empty GLAB_CONFIG_DIR' \
  "$(ZDOTDIR="$XD" AGENT_DIR="$CO" "$S/agent-env.sh" codex -- zsh -c 'cd "$1"; d=$GLAB_CONFIG_DIR; [ -d "$d" ] && echo "empty ${d##*/}" || echo "$d"' _ "$PE")"
eq 'a company launch in a company folder keeps the company glab folder' "$T/company glab" "$(glab_at "$CO" claude)"

printf 'work\tpersonal\t-\tcompany\n' > "$COORD_DATA/config/contexts.tsv"
fails 2 'a company-only scope cannot use a personal context' "$S/contexts.sh" hook

# The shipped example keeps the tracker CLI company-only. A personal provider's shell started directly (a T3
# session, no launcher) gets no folder for it, so the cutover moves its default session aside and checks both sides.
H="$T/example home"; mkdir -p "$H/.config/coordinator"
: > "$H/.config/coordinator/company.env"; : > "$H/.config/coordinator/personal.env"
grep -v '^#' "$ROOT/config/contexts.example.tsv" > "$COORD_DATA/config/contexts.tsv"
HOME="$H" "$S/contexts.sh" hook --out "$XD/example.zsh"
printf 'source %q\n' "$XD/example.zsh" > "$XD/.zshenv"
acli_show='print -r -- "${ACLI_CONFIG_DIR-unset}"'
eq 'example: a company shell in a company folder uses the company acli folder' "$H/.config/coordinator/company/acli" \
  "$(HOME="$H" probe "$CO/team" company -c "$acli_show")"
eq 'example: a personal shell in a personal folder names no acli folder' unset "$(HOME="$H" probe "$PE" personal -c "$acli_show")"
eq 'example: a personal shell in a company folder names no acli folder' unset "$(HOME="$H" probe "$CO/team" personal -c "$acli_show")"
cp "$XD/pristine" "$XD/.zshenv"
ok 'the cutover verifies the company acli copy before moving the default aside' \
  grep -qE 'ACLI_CONFIG_DIR=<company acli folder> acli jira auth status.*Only when all three pass.*mv ~/.config/acli ~/.config/acli.moved' "$ROOT/playbooks/setup.md"
ok 'the final checks ask acli in the company and the personal session' \
  grep -qE 'company path .*acli jira auth status.* personal path .*acli jira auth status` are not signed in' "$ROOT/playbooks/setup.md"
