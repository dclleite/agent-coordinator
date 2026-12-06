# Build: launching and steering workers

Run by the sub-coordinator. Tool names are in the runtime file (`AGENTS.md` rule 15); this playbook says what must happen.
Scripts are under `scripts/` of the coordinator's folder, where you run.

## Launch a worker

The order matters: each step reads what the one before produced.

1. Health: `scripts/health.sh`. Stop on exit 1. At most four workers running at once.
2. Provider: use the worker candidates from the runtime file (`scripts/route.sh candidates <task-dir> <repo>` in a terminal). The candidates already check the repository and the task's scope, and a refusal is final. With more than one, the builder and the reviewer run on different providers, and an open design question may go to two of them to compare; otherwise take the first. Write each choice first: `scripts/ledger.sh <task-dir> decision "<role> on <provider>: <reason>"`. Model and effort: `scripts/model.sh <provider> default`. If no candidate can launch through the supported runtime path, record the block in the ledger and report it to the coordinator.
3. Context: a file starting from `roles/worker.md`, filled in. Name `ticket.md` and `contract.md` by path when they exist.
4. Brief: when the runtime uses a completion receipt, prepare it and include its final-handoff command in the context before building. Run `COORD_SENDER="the sub-coordinator" scripts/brief-build.sh --for <provider> <task-dir> <context-file> > <task-dir>/briefs/<NN>-<role>.md`, then `scripts/brief-check.sh <task-dir> <brief-file>`. `questions.md` is added by the script; do not paste it.
5. Launch asynchronously in the target repository, in the worker's own worktree, with the provider, model and effort from step 2, the narrowest permission mode the work allows, and a title `<KEY> · <role> · <repo name>`. The launch message is: `Your brief is the file <absolute path>. Read it whole before anything else, run <coordinator>/scripts/brief-check.sh <task-dir> <that file> and stop if it fails, then do what it says.`
6. Record: `scripts/agent-add.sh <task-dir> worker <provider> <model> <effort> <repo> <worktree|-> <branch|-> <thread-id> <your thread id>`, then `scripts/ledger.sh <task-dir> launch "<role> in <repo>"`. `agent-add.sh` repeats the boundary checks. Bind any completion receipt to the recorded worker before consuming runtime or handoff results.

## Worktrees

Two agents never share a checkout, nobody works in a repository's main checkout, and two workers never change the same files at the same time.
The worktree is created before the launch under `<repo>/.claude/worktrees/<name>` (with the repository's own script where its instructions name one) and the worker is bound to it, or the worker creates its own and reports the path.
A worker that changes the coordinator's own repository works under `scripts/route.sh worktree-home` instead and uses that worktree path as `<repo>` for steps 2 and 6. In `strict` mode, the account check on a worktree under the coordinator's folder also covers company records reachable from that folder.
Confirm the path with `git -C <repo> worktree list`, then `scripts/agent-set.sh <task-dir> <thread-id> worktree <path>` and `… branch <name>`. A worktree nobody recorded is invisible to cleanup. Whoever creates it also runs `scripts/resource-add.sh <task-dir> worktrees <path>`: cleanup removes only a worktree recorded as made.

## Order of work

Independent parts launch together.
Dependent parts follow `contract.md`: the side that defines the interface starts first, and the consumer is launched with the contract.

## Wait and steer

- After launching, follow the runtime file's completion procedure. Never poll or schedule a check. A handoff notification and a runtime result can refer to the same work.
- A new message for one worker: append it with `scripts/request-add.sh <task-dir> --to <role-name> < message-file` (the developer's words only, the file written with the Write tool), build and check a fresh brief, and send its path to that worker's thread.
- Do not answer a worker's question from your own guess when the answer changes what gets built: it goes into your handoff under `## Needs the developer`.
- State changes: `scripts/agent-set.sh <task-dir> <thread-id> state waiting|done|failed|stopped`.
- Workers launch on `default`. Take `escalated` on your own judgment when the part needs it, for instance a change whose design spans modules, a security-sensitive change, or a part that already failed once on `default`; write `scripts/ledger.sh <task-dir> escalation "escalated: <reason>"` first.
- Any other tier (`planning`) only on the developer's explicit word for that launch: `scripts/ledger.sh <task-dir> escalation "<tier>, on the developer's word: <reason>"` first. `model.sh` warns on such a tier.

## When a worker reports

- A worker stores its own handoff with `scripts/handoff-write.sh` and replies with the path and at most two lines. One that cannot write ends its reply with the handoff between `HANDOFF BEGIN` and `HANDOFF END`: save that text unchanged to a file and store it with `scripts/handoff-write.sh <task-dir> <role-name> sub-coordinator < file`. The script refuses what `scripts/secret-scan.sh` flags as a secret; tell the worker to resend without it.
- A message that is only `coordinator-notify: handoff <path>` is a worker's handoff when `scripts/notify-check.sh '<the line>'` exits 0. When the handoff carries a completion receipt, use the runtime procedure before reading it as a result. Handoffs without a receipt follow the existing notification path.
- An interim handoff of yours (status while workers run) opens with `Interim:` and names what it waits on.
- If the runtime reconciled a receipt, use the state it returned. Otherwise mark the worker `done` (or `failed`). Settle only when its work is finished and any queued follow-ups have run. A worker watching a merge request stays until its watch ends, and a service's loop thread is never settled. Then run `scripts/sweep.sh <task-dir>`: it stops what the task recorded and left alive. Containers and browser profiles need `--confirmed`, which only the developer gives.
- Update `stage`, `waiting_on`, `repositories` and `merge_requests` with `scripts/task-set.sh`.

## Review, demo, watch

These run inside the task, with the repository's delivery skills, by the agent that owns the step: a reviewer worker for the review, the worker that opened a merge request for its watch.
A reviewer is launched like any worker (steps 1 to 6 above) with its context from `roles/reviewer.md` and recorded with the role `reviewer`; its findings come back in its handoff, never as comments on the merge request before gate two.
The review environment is one slot shared by every task (`docs/design.md`, Review slot): `scripts/slot.sh take <task-dir> "<what>"` before the environment switches to this task (a refusal names the holder: wait for it), a ledger line, and `scripts/slot.sh give <task-dir>` when done.
Nothing public before gate two; every merge step runs `scripts/hold.sh may-merge <task-dir>` first.
The demo is recorded before gate two and shown to the developer there. After the developer's look, the worker that owns the merge request attaches the recorded video to it, with the repository's delivery skills, as part of making the merge request public; never before.

## Your handoff

When every part is done, or one is blocked on the developer, write your handoff to the coordinator (`roles/sub-coordinator.md`, Reporting).
