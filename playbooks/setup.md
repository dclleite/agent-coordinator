# Setup

Run by any agent the person opens on this folder after a fresh clone or a wiped machine; for a new provider later, by a fast worker the coordinator starts (the coordinator's guard allows it no other script).
`scripts/setup.sh` already did everything a machine can tell on its own; this is the part only the person can settle.

## 1. Run the script

Run `scripts/setup.sh`, and `scripts/setup.sh --check` after it.
Keep its `decide:` lines: they are the agenda below.
It runs `scripts/providers.sh detect --write`, which adds the agent programs it finds (copies off PATH included) to `config/providers.tsv` of the data root with account `unknown`; an existing row's account is never changed. `detect` only notes local model servers that already answer; it never starts one.
Inside a runtime that lists its own providers (`runtimes/t3.md`), write that list to a scratch file and run `scripts/providers.sh import <file>`, which copies it to `config/runtime.tsv` of the data root: each instance, a second login of one program included, becomes a row keyed by its instance id with its `driver`. It is linked to the program's row only when the runtime has one instance of that program and the table one row of it without an instance; otherwise it gets a row of its own with account `unknown`.
A line `<tool>: found at <path>, not on PATH` ends with the line to add to the shell profile: pass it to the person, never edit the profile.
If it says the git config could not be written, the person runs the command it printed; do not work around it.

## 2. Ask once

Put every open decision in one message, each with what the script found and your default, so the person can answer in one reply.

- **Which folders are company.** One row per folder in `config/routing.tsv` of the data root: path, provider, scope.
  Every non-`*` row must have three tab-separated fields and name a folder that exists (`~` is expanded); otherwise every `route.sh` call stops with the line number, and `scripts/setup.sh --check` prints that line.
  Ask for the folders; never infer a company from a path or a remote.
- **The account of each provider.** For each row of `config/providers.tsv` of the data root whose account is `unknown`: `company`, `personal` or `local`. Say that an unanswered provider counts as `personal`, so it can never enter a company folder by omission.
- **Where the coordinator's own worktrees go.** `COORD_WORKTREES` in `config/worktrees.conf` of the data root (`config/worktrees.example.conf`): a folder outside the coordinator's folder, so any account the routing table allows there may change the coordinator. Default `~/coordinator-worktrees`.
- **Launch templates.** A provider whose `launch` column is `-` cannot be started by `dispatch.sh launch` in a plain terminal; propose the template from its `--help`, never a guessed flag.
- **The reaper.** Whether to install the one scheduled job: `scripts/reap.sh install` (on Linux it prints the cron line to add), `scripts/reap.sh --dry-run` first to show what it would do, `scripts/reap.sh uninstall` to remove it. Its ages and limits are in `config/health.conf`. Never install it without the person's yes.
- **Where company records live.** Both boundary modes refuse a personal account in a folder that holds records from a scope restricted to company accounts. Moving the data root out opens the coordinator's folder to personal accounts. With `ACCOUNT_BOUNDARY=light` in the data root's `config/boundary.conf`, eligible folders alongside the records can also host personal agents. For a move, the person picks a folder outside the coordinator's folder, any repository and the worktree home. They run `scripts/data-root.sh move <folder>`, then add `--run` once the dry run looks right. `scripts/data-root.sh undo --run` reverses it. Only the person runs the move, because agents of a moved task lose their path.
- **What a scope accepts.** Only when the routing table has a scope other than the ones in `config/scopes.example.tsv`: which account kinds `config/scopes.tsv` of the data root should let in.
- **Records off the machine.** Where `scripts/backup.sh` writes its archive of `.private/`: a local folder (a mounted disk, or a folder a sync client already uploads), and a recipient to encrypt to (a `gpg` key id, or an `age1…` key when `age` is installed). Never pick the folder or the key yourself.
- **The private terms.** Only while the script asks for them: it stops once the list holds a term it did not discover itself. The script seeded what it could discover and never printed it. Ask for what it cannot know: the company's names, people, repository names, internal hosts and the ticket prefix. They go one per line into `.private/sensitive-terms.txt`.

Do not show the seeded terms back, and do not read company code to find terms.

## 3. Write the answers

Write each answer to the file named above, then run `scripts/setup.sh --check` and `scripts/public-check.sh`; both must exit 0.
`scripts/providers.sh list` shows the result.
A provider nobody tuned needs only a `default` row in `config/models.tsv` of the data root, with a fifth column `untuned`: `model.sh` derives `escalated` and `planning` from it and warns until the person confirms the rows.
A second account of a program needs no rows: `model.sh` uses its driver's. A model column `latest:<glob>` with a pinned id in column 6 follows the newest release in `runtime.tsv`.
A local model is a provider of kind `local`: an agent program pointed at a server on this machine. A loaded model holds memory: it is the `local-models` row of `config/resources.tsv`.
`scripts/providers.sh import <file>` adds what the runtime lists and the rest stays the person's: say which rows it added, and that their account is `unknown` until the person sets it.

### Shell account contexts

Use this optional zsh setup to select credentials and CLI sessions by working directory. Each row in the data root's `config/contexts.tsv` maps one or more routing scopes to a context. Copy `config/contexts.example.tsv`, keep its tab separators, and replace the scope names and paths. Use `-` for a context without an env file. Add config directory columns as needed, one `NAME=path` per column. Check the mapping with `scripts/route.sh context <path>`.

1. Create `~/.config/coordinator/` and private env files there with mode `600`. Move the credential exports out of the global startup files and into the env file for the matching account. A key that opens no company data and serves both accounts may stay global. Use comments, blank lines and one `export NAME=value` per line, the value plain, quoted, or `$NAME` (a name set on an earlier line of the file reads that line's value): the hook reads values as data, never as shell code, and refuses the whole file for a line with a second name or statement, a command, a backslash, a CR, an unquoted `~`, a name zsh keeps for itself (`SECONDS`, `PATH`, `LC_*`) or a reference to anything but a plain variable. Keep `COORD_ACCOUNT_KIND` in the provider settings. Add the company export names, one per line, to the data root's `config/agent-env-unset.conf` so the terminal launcher also strips them before starting a personal or local agent directly.
2. Move any company CLI session out of its default directory into the company directory named in the table. For `glab`, move the company configuration into the company `GLAB_CONFIG_DIR`. For Google Workspace, keep separate `GOOGLE_WORKSPACE_CLI_CONFIG_DIR` directories and run `gws auth login` with the desired account in each. Keep `gws` on the `PATH` used by agent shells. Point `GH_CONFIG_DIR` at the corresponding GitHub configuration. `acli` honors `ACLI_CONFIG_DIR` the same way (it keeps its files in an `acli/` folder inside it); for a tracker used only for company work, name it in the company row only, as the example does, and move its default session aside like the others. For a CLI with one global session, use the company session only from company work or configure an account-specific wrapper if your CLI supports it.
3. A linked worktree takes the context of its main checkout, wherever it is placed, and none when that checkout's scope has no context; only a routing rule for the worktree's own folder that names a company context comes first. A folder listed in the data root's `config/company-roots.txt` (one path per line) gives its other contents the single company context: list the worktree homes reserved for company work there. `config/worktree-roots.txt` is a different list, the folders where cleanup may remove worktrees, and does not choose a context.
4. From the coordinator checkout, generate the hook and source it near the end of `~/.zshenv` (or `$ZDOTDIR/.zshenv` if set).

   ```sh
   scripts/contexts.sh hook --out "$HOME/.config/coordinator/context-hook.zsh"
   ```

   ```zsh
   [[ ! -r "$HOME/.config/coordinator/context-hook.zsh" ]] || source "$HOME/.config/coordinator/context-hook.zsh"
   ```

   Generate the hook again and restart the affected shells after changing routing, context paths or export names. New linked worktrees are detected on entry. The generated file contains paths and variable names. Keep it outside the checkout along with the env files.
5. Set `COORD_ACCOUNT_KIND` per T3 provider instance as described in [the T3 runtime guide](../runtimes/t3.md). New terminal agents launched through `dispatch.sh` already get the account kind from `providers.tsv`. An untagged interactive zsh is treated as the developer's shell and can use the company context in a company directory.
6. Tag the agents you start by hand in a terminal, in `~/.zshrc`. An agent's commands run in non-interactive zsh, which gets the company context only under `COORD_ACCOUNT_KIND=company`; a personal agent started from a company folder would otherwise keep that folder's exported values in its own process. With the example kinds (Claude a company account, Codex a personal one), the export names of your company env file and the company context's config-folder variables:

   ```zsh
   claude() { COORD_ACCOUNT_KIND=company command claude "$@"; }
   codex() { env -u <COMPANY_TOKEN_NAME> -u <COMPANY_CONFIG_DIR_NAME> COORD_ACCOUNT_KIND=personal codex "$@"; }
   ```

   `scripts/agent-env.sh <provider> -- <agent command>` does the same from the tables, with empty CLI folders for a non-company agent.
7. In the personal Codex home, set `shell_snapshot = false` under `[features]` in `config.toml`. After ending the affected sessions, remove or replace old snapshots containing company exports from that home's `shell_snapshots/` directory. Add the company export names to `exclude` under `[shell_environment_policy]` for filtering of inherited variables. Restart Codex after the changes.
8. Run `scripts/verify.sh --contexts <company-path> <personal-path> [<codex-home>]`. It checks non-interactive zsh startup under a personal provider in both directories and scans that Codex home's shell snapshots. It reports variable names only. If several Codex homes are configured, run it once per home.

#### Cutover on a machine already in use

On a machine whose company exports and CLI sessions are already global, the steps above go in this order, so no personal agent starts while company values are still inherited and no company tool loses its session before the new one is proven. Commands name paths and variables, never values.

1. Quit every Codex session (and any other personal agent). It stays closed until step 10.
2. In the personal Codex home's `config.toml`: `shell_snapshot = false` under `[features]`, and the company export names in `exclude` under `[shell_environment_policy]`. Then delete the files in its `shell_snapshots/`.
3. Stage the company env file without touching the global exports yet: create `~/.config/coordinator/company.env` (mode `600`, folder mode `700`) with a copy of each company export, one `export NAME=value` per line. Fill `config/contexts.tsv`, `config/company-roots.txt` and `config/agent-env-unset.conf` in the data root. Before anything reads the env file as shell, generate the hook from it: `scripts/contexts.sh hook --out ~/.config/coordinator/context-hook.zsh` refuses a line the hook would refuse (nothing sources that file until step 8). Then check what a company agent will get, through that hook, in a clean shell with no global export present: `env -i HOME="$HOME" PATH="$PATH" COORD_ACCOUNT_KIND=company zsh -fc 'source ~/.config/coordinator/context-hook.zsh; cd <company-path>; for n in <COMPANY_EXPORT_NAMES>; do [[ -n ${(P)n} ]] || print "empty: $n"; done; npm view <private-package> version'` prints no `empty:` line and the version.
4. Copy each company CLI session into its company folder, leaving the original in place: `cp -Rp <glab default folder> <company glab folder>`, `cp -Rp <gws default folder> <company gws folder>`, and for `acli` (default `~/.config/acli`) `mkdir -p <company acli folder> && cp -Rp ~/.config/acli <company acli folder>/acli`. Confirm each copy with a read-only call that prints the expected company identity, with no ambient token that could answer for a failed copy: `env -u GITLAB_TOKEN -u GITLAB_ACCESS_TOKEN -u OAUTH_TOKEN -u <COMPANY_GITLAB_TOKEN_NAME> GLAB_CONFIG_DIR=<company glab folder> glab api user --hostname <company-gitlab-host>`, `GOOGLE_WORKSPACE_CLI_CONFIG_DIR=<company gws folder> gws auth status` and `ACLI_CONFIG_DIR=<company acli folder> acli jira auth status` (the company site). A copy that does not sign in there gets its own login in that folder with the company account (`gws auth login`, `acli jira auth login`). Only when all three pass, move the defaults aside: `mv <glab default folder> <glab default folder>.moved`, the same for gws, and `mv ~/.config/acli ~/.config/acli.moved`. Then, with no selector set, `glab auth status` and `acli jira auth status` report no sign-in; if one still does, its session is kept outside the folder: stop here, with Codex closed.
5. Sign in the personal folders and test them: `GOOGLE_WORKSPACE_CLI_CONFIG_DIR=<personal gws folder> gws auth login`, then `gws auth status` there names the personal account.
6. In Codex's settings, still closed (`config.toml`, or the app's connector list on first start before any task): the Slack connector is off and the Calendar connector uses the personal account.
7. Set `COORD_ACCOUNT_KIND` on each T3 provider instance: `company` on the company account, `personal` on Codex.
8. Remove the company exports from the shared startup files (keep a key that opens no company data global), add the hook line to `~/.zshenv` and the hand-launch functions (step 6 of the list above) to `~/.zshrc`: `scripts/contexts.sh hook --out ~/.config/coordinator/context-hook.zsh`.
9. Quit T3 and every terminal, so no process keeps the old environment, and start them again.
10. Run `scripts/verify.sh --contexts <company-path> <personal-path> <codex-home>`. It checks shell names and snapshots, not CLI identities, so also open a new T3 session in a company path (with the company provider: the company `glab api user`, a private package install and `acli jira auth status` naming the company site work) and one in a personal path (with Codex: `printenv <COMPANY_TOKEN_NAME>` is empty, `glab auth status` and `acli jira auth status` are not signed in, `gws auth status` names the personal account). Codex may resume once both pass. Delete the `.moved` folders once the company tools have worked for a while.

### Backups

`config/backup.conf` of the data root holds `destination=<absolute folder>` (required, outside `.private/`), `recipient=<key>`, and any number of `exclude=<tar pattern>` lines (`node_modules` is always left out; recorded videos are the bulk of the folder, so `exclude=*.mp4` is the usual one).
`scripts/backup.sh` writes `coordinator-private-<date>.tar.gz.gpg` (or `.age`) there and sends nothing anywhere else. Without a destination it prints how to set one and exits 1; without a recipient it refuses to write a plain archive unless run with `--plain`. Running it on a schedule is the person's choice, like the reaper.

## 4. Say what is lost

On a wiped machine, ask whether a `backup.sh` archive exists; restoring is `tar -xzf` of the decrypted archive in the coordinator's folder, and, when the data root was moved out, its folder from the archive back to the place `.private/data-root` names. Without one, say once that `.private/` was not restored: task records, handoffs, the board and the local tables start empty, and tickets and merge requests remain the record of earlier work.
