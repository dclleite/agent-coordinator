. "$(dirname "$0")/lib.sh"; mktask; R="$ROOT/scripts/route.sh"; S="$ROOT/scripts"
printf 'claude\tcompany\tclaudeAgent\t-\t-\t-\ncodex\tpersonal\tcodex\t-\t-\t-\n' > "$COORD_DATA/config/providers.tsv"
printf '%s\tclaude\tcompany\n%s\tclaude\tpersonal\n*\tcodex\tpersonal\n' "$CO" "$PE" > "$COORD_DATA/config/routing.tsv"
P=$($S/task-new.sh personal - blog "Blog")
D=$($S/task-new.sh company - api "API")
F=$COORD_DATA/config/boundary.conf

fails 1 "missing setting defaults to strict" $R check codex "$FIX"
cp "$ROOT/config/boundary.example.conf" "$F"
fails 1 "explicit strict still checks company records" $R check codex "$FIX"
printf 'ACCOUNT_BOUNDARY=unknown\n' > "$F"
fails 2 "invalid mode stops routing" $R check codex "$FIX"
printf 'ACCOUNT_BOUNDARY=light\n' > "$F"

ok "light: codex in the coordinator folder while company records exist" $R check codex "$FIX"
ok "light: codex in the data root" $R check codex "$COORD_DATA/tasks"
ok "light: codex in a parent folder of the data root" $R check codex "$_TMPROOT"
eq "light: pick prefers the wildcard provider for a personal task" codex "$($R pick "$P")"
eq "light: pick prefers the explicitly routed provider for a personal repository" claude "$($R pick "$P" "$PE/app")"
eq "light: candidates for a personal task in the coordinator folder" $'codex\nclaude' "$($R candidates "$P")"
eq "light: candidates for a company task" claude "$($R candidates "$D")"
ok "light: record a personal sub-coordinator in the coordinator folder" $S/agent-add.sh "$P" sub-coordinator codex gpt-6.2-sol medium "$FIX" - - thr_1
fails 1 "light: codex still refused for a company task" $R check-task codex "$D"
fails 1 "light: codex refused as company sub-coordinator" $S/agent-add.sh "$D" sub-coordinator codex gpt-6.2-sol medium "$FIX" - - thr_2
fails 1 "light: codex still refused for a company path" $R check codex "$CO/team/service"

$S/task-set.sh "$P" repositories "$PE/app, $_TMPROOT"
ok "light: codex can run a task naming a repository that holds the data root" $R check-task codex "$P"
$S/task-set.sh "$P" repositories "$PE/app, $CO/team/service"
fails 1 "light: a personal task naming a company path refuses codex" $R check-task codex "$P"
eq "light: pick respects a company path named in a personal task" claude "$($R pick "$P")"
$S/task-set.sh "$P" repositories "$PE/app"

repo=$CO/team/service; wt="$_TMPROOT/external worktree"
git init -q "$repo" && git -C "$repo" -c user.name=t -c user.email=t@example.invalid -c core.hooksPath=/dev/null \
  commit -q --allow-empty -m init && git -C "$repo" worktree add -q --detach "$wt"
ok "fixture: company worktree exists outside the company directory" test -f "$wt/.git"
fails 1 "light: a worktree keeps the scope of its company checkout" $R check codex "$wt/new/file"
eq "light: candidates exclude codex from a company worktree" claude "$($R candidates "$P" "$wt")"
fails 1 "light: recording an agent checks the actual worktree" $S/agent-add.sh "$P" worker codex gpt-6.2-sol medium "$PE/app" "$wt" - thr_3
$S/task-set.sh "$P" repositories "$PE/app, $wt"
fails 1 "light: a company worktree listed in a personal task refuses codex" $R check-task codex "$P"
$S/task-set.sh "$P" repositories "$PE/app"
printf 'personal\tpersonal\ncompany\tcompany\n' > "$COORD_DATA/config/scopes.tsv"
fails 1 "light: pick cannot fall back to a provider refused at the requested repository" $R pick "$P" "$CO"
fails 1 "light: candidates refuse the worktree even when its own scope accepts codex" $R candidates "$P" "$wt"
printf 'ACCOUNT_BOUNDARY=strict\n' > "$F"
fails 1 "strict: a company worktree outside the company path also refuses codex" $R check codex "$wt"

personal_wt="$_TMPROOT/personal worktree"
git -C "$repo" worktree add -q --detach "$personal_wt"
mkdir "$personal_wt/subdir"
printf 'ACCOUNT_BOUNDARY=light\n' > "$F"
mkdir "$_TMPROOT/no-git"
printf '#!/bin/sh\nexit 127\n' > "$_TMPROOT/no-git/git"
chmod +x "$_TMPROOT/no-git/git"
fails 1 "light: a linked worktree is refused when Git cannot run" env PATH="$_TMPROOT/no-git:$PATH" $R check codex "$personal_wt/subdir"
ok "light: an ordinary folder still passes without Git" env PATH="$_TMPROOT/no-git:$PATH" $R check codex "$PE/app"
admin=$(git -C "$personal_wt" rev-parse --absolute-git-dir)
mv "$admin" "$admin.moved"
fails 1 "light: a broken linked worktree is refused from a nested path" $R check codex "$personal_wt/subdir/new"
printf 'ACCOUNT_BOUNDARY=strict\n' > "$F"
fails 1 "strict: a broken linked worktree is refused" $R check codex "$personal_wt"
