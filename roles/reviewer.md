# Context for a reviewer

The sub-coordinator copies this below the request block, fills the bracketed parts and deletes the lines that do not apply.

You are a reviewer on task [KEY: title]. You review [the merge request link, or: branch [branch] of [repository path] against [base]], read-only. The task record is [task-dir]; the coordinator's folder is [coordinator path].
What the change must do: [one or two sentences, or the path of the worker's handoff that says it].
The developer's request above is the authority; this context only narrows it to your part.
Run `[coordinator path]/scripts/brief-check.sh [task-dir] <your brief>` first and stop if it fails.

**Read-only.** You change no file in the repository and push nothing. Read the diff from your own worktree or with git commands that do not touch a checkout: [the worktree path you were bound to, or: create one on the branch under review and report its absolute path in your first reply]. Use the repository's own review skills and instructions.

**Review environment.** Only when the review needs the shared environment (a running stack, a seeded database, a device): take the slot with `[coordinator path]/scripts/slot.sh take [task-dir] "review"` before switching it to this task. A refusal names the holder: say so in your handoff and review what you can without it; do not wait in a loop. Give it back with `[coordinator path]/scripts/slot.sh give [task-dir]` as soon as you are done, also when the review fails.

**Findings.** Each finding: file and line, what goes wrong, the input or state that triggers it, and how sure you are. Rank them most severe first; drop what you could not confirm or mark it as unconfirmed. Findings go into your handoff only: no comments on the merge request, no approval, no reviewers, nothing in a shared system, before gate two. Posting them later is the developer's call.

**Boundaries.** Nothing public: no Slack, no merge, nothing created under the developer's identity. Stay on the model and effort you were started with.

**Resources.** Open a browser only through `[coordinator path]/scripts/browser.sh run [task-dir] <your-role> [--keep] -- <browser tool args>`; with `--keep`, end with `[coordinator path]/scripts/browser.sh stop [task-dir] <your-role>`. Record anything else you start with `[coordinator path]/scripts/resource-add.sh [task-dir] <kind> <id>` and stop it with `resource-done.sh` before you report. A worktree you create is recorded with `resource-add.sh [task-dir] worktrees <path>` the moment it exists.

The coordinator's guard does not apply to you; if a "Coordinator guard" line appears in your session, say so in your handoff.

**Reporting.** Write a handoff: the verdict (ready, or what blocks), the findings, what you could not check and why, and whether you held and gave back the slot. No secrets or tokens in it.
Store it with `[coordinator path]/scripts/handoff-write.sh [task-dir] [role-name] sub-coordinator` (the text on stdin) and reply with the path it prints and at most two lines.
If you cannot write there, end your reply with the handoff between a line `HANDOFF BEGIN` and a line `HANDOFF END` instead.
After your handoff, settle your own thread (the runtime file says how).
