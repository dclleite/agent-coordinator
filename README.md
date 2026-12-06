# Agent Coordinator

Agent Coordinator gives one developer a single thread for running multiple AI-assisted tasks across repositories.
It forwards your requests verbatim, routes work to eligible agents, and keeps task records on your machine so you can resume work across sessions.

Use it if you run several tasks at once, want to combine agent programs or accounts, or need to keep work and personal projects on different accounts.
It runs in T3 Code or a terminal and works with a single agent program too.

- Send one request and get a short receipt while agents work in their own threads or terminals.
- Use different providers for implementation and review when the task and repository allow both.
- Review the result before publication and put a merge on hold by saying “do not merge.”
- See open tasks, decisions, and resource use on a local board.

## Contents

- [Quick start](#quick-start)
- [How the work flows](#how-the-work-flows)
- [Providers and models](#providers-and-models)
- [Work and personal accounts](#work-and-personal-accounts)
- [Local board and maintenance](#local-board-and-maintenance)
- [Where things live](#where-things-live)
- [Limits](#limits)
- [License](#license)

## Quick start

Requirements include macOS or Linux, Bash 3.2 or later, Git, standard POSIX tools, either `shasum` or `sha256sum`, and an agent you can run in T3 Code or from a terminal.
Python 3 enables the local web panel.

```sh
git clone https://github.com/dclleite/agent-coordinator.git coordinator
cd coordinator
scripts/setup.sh
```

Setup creates the local files, installs the Git hooks, and looks for agent CLIs.
Use `scripts/setup.sh --check` to inspect setup without making changes.

Open the cloned folder in [T3 Code](runtimes/t3.md) or a [terminal agent](runtimes/terminal.md) and say “set up the coordinator.”
The [setup guide](playbooks/setup.md) covers the choices the agent needs from you, including which folders are for work and which accounts it may use.
For a terminal coordinator, launch its session with `COORD_ROLE=coordinator` so the guard can identify it.

In that same thread, describe your first task or paste a ticket.
Ask “What is running?” to see the board.

## How the work flows

```mermaid
flowchart TD
  you([You]) -->|request or decision| C[Coordinator]
  C -->|one per task| S[Sub-coordinator]
  C -->|one specified action| F[Fast worker]
  S -->|repository A| W1[Worker]
  S -->|repository B| W2[Worker]
  S --> R[Reviewer]
  W1 & W2 & R -.->|handoff| S
  S -.->|handoff| C
  F -.->|handoff| C
  C -->|status or decision needed| you
```

The coordinator is the thread you talk to.
It records your request and sends it unchanged to a sub-coordinator, who scopes the task, selects workers, and collects their results.
A fast worker handles a fully specified action such as fetching a link.
Each worker writes a handoff to the task record, which wakes the receiving thread.

1. **Before complex work starts**, the sub-coordinator asks you to agree to its proposal.
2. **Before the result goes public**, you review a demo or a running version of the work.

Between those gates, agents proceed on their own.
Every merge step checks for a hold.

Write only in the coordinator's thread.
A message typed into a sub-coordinator's or worker's thread is still recorded, and the reply links you back to the main thread.

## Providers and models

A provider is one account of an agent program, such as Claude Code or Codex, or a local model launcher.
Two logins for the same program can be separate provider instances in T3 Code.
`scripts/providers.sh detect --write` looks for installed CLIs, and `scripts/providers.sh import` registers instances from the runtime catalog.
You classify each account as `company`, `personal`, or `local`.

`scripts/route.sh candidates <task-dir> [<repo>]` lists eligible providers for the task and path.
The sub-coordinator chooses among them and records its reasons.
When multiple providers qualify, the [build playbook](playbooks/build.md) assigns implementation and review to different providers and can send an open design question to two for comparison.

Models start at the `default` tier.
A sub-coordinator can use `escalated` with a reason in the ledger, and other tiers require your approval.
A model entry such as `latest:gpt-*-sol` picks the highest matching version in the imported runtime catalog and uses a pinned fallback if it finds no match.
See [routing and models](docs/design.md#routing-and-models) for the tables and precedence rules.

## Work and personal accounts

`config/scopes.tsv` in the data root sets which account kinds each scope accepts.
Routing checks the task and its repositories, and an unclassified provider counts as personal.
For a company-only project, set its scope to accept only company accounts.

| `ACCOUNT_BOUNDARY` mode | Where agents can start |
|---|---|
| `strict` (default) | A personal agent cannot start in any folder from which company task records are reachable. |
| `light` | Only the folders that hold company records or restricted routes refuse a personal agent; the folders beside them accept it. |

Set the mode in the data root's `config/boundary.conf`.
If company records in the default data root block a personal provider from starting in the coordinator's checkout, you can move the data root outside the checkout with `scripts/data-root.sh`.
Follow the [setup guide](playbooks/setup.md#2-ask-once) for the dry run and move.

### What goes into a brief

A personal provider can receive a request that names a company or describes work status.
A side job on a company task receives only its own question, with company code, secrets, and the task record kept out of the assignment.
For briefs sent to personal or local providers, `scripts/secret-scan.sh` scans the whole brief for credentials, including request history.
The brief check also scans added context and questions for private terms, ticket keys, and company hosts.
When a brief fails the scan during dispatch, the coordinator tries the next eligible provider and stops if none can accept it.

### Shell account contexts

Optional [shell account contexts](playbooks/setup.md#shell-account-contexts) select tokens and CLI configuration by account and working directory.
They require zsh and use the data root's `config/contexts.tsv`, `config/company-roots.txt`, and `config/agent-env-unset.conf`.

| Agent and folder | Configured shell access |
|---|---|
| Company account in a company folder | Company exports and company CLI profiles, such as GitLab, Google Workspace, and Jira. |
| Personal or local account | Personal CLI profiles where configured, with company context exports and profiles excluded. |

Use `scripts/contexts.sh hook` to generate the shell hook and set `COORD_ACCOUNT_KIND` on each [T3 provider instance](runtimes/t3.md).
Terminal launches use `scripts/agent-env.sh` to set the account kind, filter the environment, and supply empty CLI config folders to non-company agents where no profile applies.
For T3 launches, move company CLI sessions out of the tools' default folders as part of setup.
`scripts/verify.sh --contexts` checks shell behavior and, when given a Codex home, scans its shell snapshots.
The [cutover guide](playbooks/setup.md#cutover-on-a-machine-already-in-use) covers moving existing exports and CLI sessions and verifying the accounts in fresh sessions.

## Local board and maintenance

| Command | Purpose |
|---|---|
| `scripts/status.sh` | Show tasks, pending decisions, and agents in the terminal. |
| `scripts/panel.sh start` | Start a localhost board with task details, agent links, resource readings, and controls for registered services. |
| `scripts/panel.sh stop` | Stop the local board. |
| `scripts/sweep.sh --orphans` | List resources that no open task claims. |

The board prints a keyed URL at startup and exits after its configured idle timeout.
See [visibility](docs/design.md#visibility) for panel controls and language settings.

`scripts/health.sh` checks disk, memory, containers, and configured resources before a launch.
A container engine that does not answer reads `containers=unknown` and stops no launch.
Agents record what they start and clean up task resources before handoff.
See the design for [resource cleanup](docs/design.md#machine-health-and-resources), [registered services](docs/design.md#services), and the [coordinator guard](docs/design.md#security).

## Where things live

| Path | Contents |
|---|---|
| [`AGENTS.md`](AGENTS.md) | The rules each coordinator session follows. |
| [`playbooks/`](playbooks/) and [`roles/`](roles/) | Instructions for each stage and agent role. |
| [`runtimes/`](runtimes/) | How to launch and steer agents in T3 Code or a terminal. |
| [`config/`](config/) | Tracked defaults and configuration examples. |
| `.private/` | Untracked task records, local configuration, and the board by default. |
| `.private/data-root` | Pointer to the new data root after a move, with eligible personal task records still under `.private/tasks/`. |

Git hooks run `scripts/public-check.sh` before commits and pushes to catch patterns and listed private terms.
Everything under `.private/` is lost if you wipe the machine without a backup, along with any data root you moved elsewhere on that machine.
See [publishing and restoring](docs/design.md#publishing-and-restoring) for the check and encrypted backups.

## Limits

- The brief scan relies on credential shapes and listed terms. Customer email addresses and sensitive prose can pass.
- Routing trusts the account kinds you declare. Agents still have their operating-system user's file permissions, and CLI redirects do not isolate credentials kept in a keychain.
- The coordinator guard requires runtime hook support, and terminal launchers vary by agent program.

## License

[MIT](LICENSE).
