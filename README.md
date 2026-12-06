# Agent Coordinator

You talk to one AI agent thread; it hands each request to other agents and keeps a written record of every task.
It exists for one developer running many tasks at once across a few repositories, so the state of every task lives in files instead of in the developer's head and a dozen terminal tabs.
It passes your words on unchanged, and stops for you only at two gates: agreeing a complex task before work starts, and reviewing the result before anything goes public.
It is a folder of instructions, shell scripts and tests, not a service: any agent that reads `AGENTS.md` can be the coordinator, and nothing keeps running unless you start it.

## Quick start

```sh
git clone https://github.com/dclleite/agent-coordinator.git coordinator
cd coordinator
scripts/setup.sh --check   # what is missing; changes nothing
scripts/setup.sh           # creates .private/, sets the git hooks, finds your agent CLIs
```

Then open the folder in your agent (a T3 Code thread, or any terminal agent) and say "set up the coordinator".
The `coordinator-setup` skill finishes what only you can decide, in one message: which folders are company work, which account each agent CLI is signed in with, and the private terms the public check must never let out (`playbooks/setup.md`).

From then on, describe a task or paste a ticket in that same thread.
It answers in a few lines: which task, who was started, where.
"What is running?" prints the board.

Requirements: bash 3.2 or later, git, the usual POSIX tools and `shasum` or `sha256sum`.
Optional: Python 3 (the panel), Docker (container readings), the T3 Code app (`runtimes/t3.md`), a browser automation tool (`scripts/browser.sh` wraps it), and at least one agent CLI.
A tool installed outside PATH (such as `~/.t3/bin`) is found anyway; setup prints the line for your shell profile and never edits it.

## How the work flows

```mermaid
flowchart TD
  you([You]) -->|a request, a ticket, an answer| C[Coordinator · main thread<br/>records, routes, launches, reports]
  C -->|one per task, a child thread| S[Sub-coordinator<br/>judges the effort, plans, launches]
  C -->|one action, no decision| F[Fast worker]
  S -->|its own thread, in repository A| W1[Worker]
  S -->|its own thread, in repository B| W2[Worker]
  S --> R[Reviewer]
  W1 & W2 & R -.->|handoff file + wake| S
  S -.->|handoff, with what needs you| C
  F -.->|handoff| C
  C -->|one line per task| you
```

- **Coordinator**: the only thread you talk to. It finds the task your message belongs to, appends the message exactly as written, starts or messages one agent, answers with a receipt of at most three lines and is free again. It never writes product code; a hook (`scripts/guard.sh`) tells it when it tries.
- **Sub-coordinator**: one per task, reused for every later message of that task. In T3 Code it is a child thread under the coordinator. It reads the ticket, judges the effort, writes the questions for gate one, launches workers and collects their results.
- **Worker**: an agent in its own thread and its own worktree inside one repository, doing one part of the work. A **reviewer** is a worker that only reviews. A **fast worker** is one the coordinator starts directly for a single, fully specified action (a push, finding a link).
- At most three levels: coordinator, sub-coordinator, worker.

Every result comes back as a **handoff**, a file in the task's record.
Writing it wakes whoever reads it, so nobody polls and nothing is scheduled to check on an agent.
A worker closes (settles) its own thread after its final handoff, so finished work leaves the sidebar.

### The two gates

1. **Before work starts**, for a complex task: the sub-coordinator's proposal lists the open decisions with a recommendation each, and nothing that builds is launched until you answer.
2. **Before anything goes public**: you see the result (a realistic demo, or the running flow). Until then there is no announcement and no reviewer on a merge request.

Everything between the gates runs without asking you.
Saying "do not merge", in any wording, puts a hold on the task that every merge step checks.

### Talking to it

Write only in the main thread, titled `Coordinator · main thread` and pinned in T3 Code.
If you type into a sub-coordinator's or a worker's thread anyway, its reply opens with a line saying so and a link back to the main thread; a message about another task is passed to that task.
Answers to a gate go to the main thread too; the panel's "Open the conversation" button takes you there.

## The panel

`scripts/panel.sh start` serves the board as a page on this machine and prints its address with a key; `panel.sh url` prints it again, `panel.sh stop` ends it.

- On the left, open tasks grouped by what they ask of you: your decisions (oldest first), running, other, still for 7 days or more, closed.
- On the right, the chosen task: what you need to decide, a stage stepper, its tree of agents (each with a link to its thread), the last ledger steps and the task's own actions.
- In the top bar, the machine's readings; registered services show as cards with their loops.

Buttons run only a fixed list of actions (`config/panel-actions.tsv`); one marked "asks first" names its command and waits for your yes.
The page speaks English; `PANEL_LANG=pt-BR` (or `auto`) in `config/panel.conf` of the data root switches it, and a new language is one more file in `panel/locales/`.
It listens on `127.0.0.1` only, with a fresh key per start, refuses requests from any other site, logs every press in `.private/panel/log`, and exits on its own after `PANEL_IDLE_MIN` idle minutes (`config/panel.conf`).
Without Python 3, `scripts/status.sh` prints the same board as text.

## Where things live

| Path | What | Tracked |
|---|---|---|
| `AGENTS.md` | The rules every agent follows on every turn (`CLAUDE.md` imports it) | yes |
| `playbooks/` | The steps for each moment: intake, align, build, status, cleanup, setup | yes |
| `roles/` | The context each kind of agent is briefed with | yes |
| `runtimes/` | Which tool does each job in T3 Code and in a plain terminal | yes |
| `scripts/`, `tests/` | Every rule a script can check, and its tests | yes |
| `config/` | Defaults and `*.example.*` tables | yes |
| `docs/` | The design, what T3 Code offers, the trial records | yes |
| `.private/tasks/<scope>/<task>/` | One task: the request, state, agents, ledger, briefs, handoffs | never |
| `.private/config/` | Your routing, providers, scopes, models and other local tables | never |
| `.private/` (rest) | The board, the inbox, service bindings, the private term list | never |
| data root | Once `scripts/data-root.sh` moves it out of the folder: everything above except the tasks of scopes open to personal accounts; `.private/data-root` names it | never |

The repository is public, so tracked files use placeholders (`<company-repo>`, `ABC-123`, `acme`, `example.invalid`).
`scripts/public-check.sh` runs in the `pre-commit` and `pre-push` hooks and refuses a private term, a home path, your user or host name, an email address, a chat-system id, a real ticket key, an internal-looking host, a secret or binary content, in file contents, file names and commit messages.
A deliberate exception is the exact string in `.private/public-allow.txt`.

### Backups

Everything under `.private/` is lost with the machine unless it was backed up.
`scripts/backup.sh` writes a dated, encrypted archive of it to a folder you name in `config/backup.conf` of the data root (a mounted disk, or a folder a sync client uploads); it sends nothing anywhere else, and running it on a schedule is your choice.
Without a backup, a wiped machine restores from a clone and `scripts/setup.sh`, and tickets and merge requests remain the only record of earlier work.

## Without T3 Code

The records, scripts and rules are the same in every runtime; only launching, waking, reading and steering an agent change.
`runtimes/t3.md` covers the T3 Code app; `runtimes/terminal.md` covers any other terminal: the `t3` command from outside, or each agent's own headless mode.
Start a terminal coordinator with `COORD_ROLE=coordinator` so the guard checks that session.

## Providers and models

Each account of an agent program is a provider: a row in `config/providers.tsv` of the data root with its account kind (`company`, `personal` or `local`), its runtime instance id, its effort option, a headless launch template and its driver (the program).
`scripts/providers.sh detect --write` proposes rows for what is installed, and `scripts/providers.sh import` for the runtime's own instances (two logins of one program are two rows); neither decides the account.
`scripts/route.sh candidates` lists every provider a task may use at a path, so non-company work can spread across providers.
A folder's scope (`config/scopes.tsv` of the data root) lists the account kinds it accepts, and `scripts/route.sh` refuses any other: a provider nobody classified counts as `personal`, so it never enters a company folder by omission.

Models come in tiers (`config/models.tsv`, overridden by `config/models.tsv` of the data root): agents start on `default`, may take `escalated` with a reason in the ledger, and use `planning`, or any other tier, only on your explicit word.
A tier may name a family (`latest:gpt-*-sol`) instead of a model: it follows the newest release in the runtime's catalog, with a pinned fallback.
Recording an agent refuses a model that matches none of those, and `status.sh --live` flags a running thread whose model differs from its record.
A local model is a provider of kind `local`; a loaded model holds memory, so treat it as a resource with an unload command.

## Machine health and cleanup

`scripts/health.sh` runs before every launch and refuses new work while disk, memory, containers or any resource in `config/resources.tsv` is past its limit.
A container engine that does not answer reads `containers=unknown` within `CONTAINER_TIMEOUT_SEC` and stops no launch.
Whoever starts something (a worktree, a browser, a server, a container) records it with `scripts/resource-add.sh`, and `scripts/sweep.sh` stops what a task recorded when the task ends; `sweep.sh --orphans` lists what no open task claims, without stopping it.
`scripts/reap.sh` is the one periodic job, for browsers nobody owns and old temporary files: `--dry-run` shows what it would do, and `reap.sh install` adds it to the system scheduler only when you run it.
One local environment serves demos and reviews; `scripts/slot.sh` lets one task hold it at a time.
`scripts/verify.sh` compares the task records with the ticket tracker and the merge-request host and prints each disagreement, changing nothing.

## Services

A service is something long-running that is not a task, such as a team bot.
Describe it in `.private/services/<name>.conf` (see `config/services.example.conf`): its scope, a status command, its verbs with a class (`auto`, or `confirm` for anything that needs your word) and optional labels per language, the threads and folders that belong to it, and its own panel's address.
`scripts/service.sh status --all` shows every service on the board, `scripts/service.sh run <name> <verb>` runs a verb, and cleanup never touches what a service protects.

## The guard

`scripts/guard.sh` is a hook (wired for Claude Code in `.claude/settings.json`) that checks every tool call of the coordinator's own session and of no other: the thread recorded by `guard.sh claim`, or a terminal started with `COORD_ROLE=coordinator`.
It allows the coordinator's own scripts, read-only shell commands on its folder and the runtime's launch, send and read tools, and flags anything else.
`GUARD_MODE` in `config/guard.conf` is `warn` (shipped: the call goes through with a note naming the rule), `block` or `off`.
Lifting a hold or running a confirmed service verb always gets one reminder line: only with your explicit word, in this conversation.
Every note is appended to `.private/guard.log` without the tool's input; `guard.sh replay` re-judges saved inputs to tune the list.

## Limits

- The public check is pattern matching plus your term list: it catches the usual shapes of a leak, not every one. Read a diff before you publish it.
- The account boundary depends on the account kinds you declare; the scripts cannot verify whose account a provider is signed in with, and an agent started outside the scripts is bound only by the written rule.
- `runtimes/terminal.md` has not been exercised end to end in every agent; flags not copied from a tool's own help are marked.
- The guard exists only where the agent runtime calls hooks.
- The scripts run on macOS and Linux; Windows is not supported.

## License

MIT, see `LICENSE`.
