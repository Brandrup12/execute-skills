# Isolated workspace (Setup step 1)

Every execute skill runs its work in a fresh linked git worktree on its own branch, so the user's checkout is never touched. Condensed from superpowers-extended-cc `using-git-worktrees` (MIT, see `prompts/LICENSE-superpowers`).

1. **Inspect the invoking checkout.** Record its toplevel path, current HEAD and branch (`git rev-parse --show-toplevel`, `git rev-parse HEAD`, `git branch --show-current`). Inspect staged, unstaged and untracked changes (`git status --porcelain -uall`); if files the plan's tasks touch have uncommitted changes, stop and ask the user to commit or stash them first: the new worktree sees only HEAD. Exempt the run's plan document and its `.tasks.json` from this stop; preserve those using step 3 below. If HEAD is detached, establish the intended base branch with the user before proceeding.
2. **Create a fresh sibling worktree**, on a new branch from that HEAD, even when invoked inside a linked worktree or another tool's workspace: that workspace is someone's checkout.
   ```bash
   git -C "<TOPLEVEL>" worktree add "<TOPLEVEL>-<BRANCH>" -b "<BRANCH>" "<HEAD>"
   ```
   Pick a short kebab-case `<BRANCH>` from the plan or task name (prefix with the skill name if the repo has no convention); if the branch or directory already exists, choose another name. A sibling directory sits outside the repo, so no `.gitignore` change is needed. If the sandbox refuses the `worktree add`, tell the user and stop — do not fall back to working in their checkout. Shared checkouts have caused collisions with other sessions.
3. **Record** `WORKTREE` (absolute path), `BRANCH` (new branch), `BASE` (the starting HEAD commit) and the forked-from branch (`<base>` in `finish-branch.md`). Keep the commit and branch distinct; the finish procedure merges back into the recorded branch.
   **Plan inputs (when the run has a plan and `.tasks.json`).** Record their exact repo-relative paths. The run's authoritative plan document and `.tasks.json` live in `WORKTREE`. If either file is uncommitted (staged or unstaged) or untracked in the invoking checkout, copy both files' current on-disk contents into the new worktree at those same paths, creating parent directories as needed. Before the baseline or any task work, stage only those two paths, run the Commit guard below with exactly those two paths as its reference list, and commit them as the run's first commit. Already committed inputs are available from HEAD and need no copy or empty commit. Never modify, stage, or commit in the invoking checkout. All later plan reads, review amendments, and status syncs use the worktree copies, never the invoking paths. Commit any approved plan-review amendments to these two files with the same guard before building tasks.
4. **Baseline.** Establish the unique per-run scratch directory `RUN` outside the worktree before starting services; if the caller already established it, use that same directory. Later setup steps keep this `RUN`, not a second directory. Right after `RUN` is established, the orchestrator writes `<RUN>/run.json` once, outside the worktree: `{"skill": "<skill name>", "plan": "<plan path or empty>", "branch": "<BRANCH>", "base": "<BASE sha>", "started_utc": "<output of date -u +%Y-%m-%dT%H:%M:%SZ>"}`. `finish-branch.md` completes it. On any BLOCKED stop, at any stage, also run the Run record paragraph and the Run dashboard (optional) step in shared/finish-branch.md (outcome blocked). Install dependencies if the repo needs it (`package.json`, `Cargo.toml`, `pyproject.toml`, ...). Read AGENTS.md, README, package scripts and compose files for required services (Postgres etc.); start those before running the repo's test command in `WORKTREE`. Use run-specific service names, databases and free ports, avoiding ports held by the user's instance; never stop or reconfigure that instance. Keep service state outside `/private/tmp` (including `/tmp` on macOS), e.g. under `~/.cache/execute-skills/services/<run-id>`. Record ownership, state paths, ports and exact start/stop commands in `services.md` alongside that durable service state (e.g. `~/.cache/execute-skills/services/<run-id>/services.md`), and record its absolute path; do not keep the only copy under `RUN`, which may be swept; `finish-branch.md` stops only services this run started. A red baseline caused by a missing service means start it and rerun, not ask whether to proceed. If a baseline test failure is in unrelated files outside the plan's touched modules, record the exact failing test names in `<RUN>/baseline-verify.txt` as pre-existing baseline failures, state the assumption in one line, and proceed; only pause and ask whether to proceed when a baseline failure hits the files/modules this run's tasks modify and no task in the plan fixes it. Immediately after the baseline, record `git -C "<WORKTREE>" status --porcelain -uall` in `<RUN>/baseline-status.txt`, including an empty result for a clean tree; retain this snapshot for Sync with base. Builder briefs must say: service-dependent checks run outside the sandbox, by the orchestrator; builders report them as pending.

All later commands use the literal `WORKTREE` path (shell state does not persist between Bash calls).

## Commit guard

Before **every commit of plan inputs, task work, or fixes**, stage the intended files first with `git -C "<WORKTREE>" add -- <files>`, then run the following checks in **one Bash call**, immediately before the commit. Build the reference list from the task's declared **Files**, plus the worktree `.tasks.json` path for plan-task commits, or the files explicitly named in the fix brief for final/fix commits, plus that task's or fix's paths in `<RUN>/scope-added.md` — never from `git status`. Plan-input/amendment commits use only the two recorded plan paths. Before each successful task commit, sync that task's completed status into the worktree `.tasks.json`, then stage it together with the task's Files; only after the commit succeeds mark the native task completed. The orchestrator alone writes plan bookkeeping and serializes status updates, staging, guard checks, and commits, even during concurrent build waves. Do not perform another completion-status write after committing. Use exact repo-relative paths, expanding declared directories from the authorized scope, not from observed edits.

```bash
set -e
allowed=("<declared-file-1>" "<declared-file-2>")
abort() { echo "STOP: another session may be in the worktree; commit/push nothing: $*" >&2; exit 1; }
actual=$(git -C "<WORKTREE>" branch --show-current) || abort "cannot read branch"
[ "$actual" = "<BRANCH>" ] || abort "expected <BRANCH>, found $actual"
staged=$(mktemp) || abort "cannot create staged-path list"
trap 'rm -f "$staged"' EXIT
git -C "<WORKTREE>" diff --cached --name-only -z > "$staged" || abort "cannot read staged files"
while IFS= read -r -d '' staged_path; do
  found=no
  for permitted in "${allowed[@]}"; do
    if [ "$staged_path" = "$permitted" ]; then found=yes; break; fi
  done
  [ "$found" = yes ] || abort "out-of-scope staged path: $staged_path"
done < "$staged"
```

On a mismatch, stop, commit/push nothing, and tell the user another session may be in the worktree; do not unstage someone else's files or switch branches to bypass the guard. Also stop before committing or merging if an out-of-scope working-tree change appears mid-run, even if unstaged, unless **Undeclared files** below shows that this run wrote it. Here **out of scope** means outside the whole run's declared scope: the union of all tasks' Files, the plan document and `.tasks.json` when present, explicitly authorized fix files, and the paths in `<RUN>/scope-added.md`. Sibling tasks' in-flight unstaged edits within that union are expected; they must not enter this task's staged reference list or commit. Baseline-generated dirt is recorded separately and handled by Sync with base's dirty-tree recovery; it is not silently authorized for staging. For a base merge or push, there is no task Files list: do not stage anything. Run the branch check plus an empty-index check in one Bash call instead:

```bash
actual=$(git -C "<WORKTREE>" branch --show-current) || exit 1
[ "$actual" = "<BRANCH>" ] || { echo "STOP: another session may be in the worktree; merge/push nothing" >&2; exit 1; }
staged=$(git -C "<WORKTREE>" diff --cached --name-only) || exit 1
[ -z "$staged" ] || { echo "STOP: index is not empty; another session may be in the worktree; merge/push nothing" >&2; exit 1; }
```

## Undeclared files

A builder sometimes has to touch a file no task declared. That is not another session, so find out who wrote the path before stopping. Check after every build or fix dispatch returns, before writing its review diff, after every verification, harness or test run, and again at the Commit guard: compare `git -C "<WORKTREE>" status --porcelain -uall` with `<RUN>/baseline-status.txt` and the run's declared scope. Every builder prompt asks for each changed file in the final message. For each other changed path:

- **This run's builder wrote it.** Both must hold: the branch and HEAD are where the orchestrator left them, and the dispatch itself shows the write (a `file_change` entry for that path in `<out>/events.jsonl`, or the builder's report naming the path as changed). Append `task <N>: <path> (<evidence>)` to `<RUN>/scope-added.md` (`security:` for a security fix, `final-r<round>:` for a final fix). The path then counts as one of that task's or fix's Files everywhere: review diff, snapshots, staging, commit and sync. Name the addition in the review prompt; the reviewer judges whether it belongs, and an addition the task does not need is a spec finding for the normal fix round. If a later fix deletes a file that was new and never committed, remove its line. When two running tasks both wrote it, list it for both, and leave it out of the first commit so it goes in with the task that passes last.
- **Another builder is still running, and the first case does not settle the path.** Decide when it returns; until then neither commit the path nor stop for it.
- **A command this run started wrote it** (verification, install or build output such as coverage, caches, snapshots or generated files; the command's output or config names the path). Never restore or delete it here.
  - *Untracked:* leave it unstaged and append its exact repo-relative path to `<RUN>/generated.txt`, one path per line, never a directory or pattern.
  - *Tracked:* add it to `<RUN>/scope-added.md` like a builder's write. It must be in a review diff before it is committed: if the latest review did not have it, that review does not pass the task. Run the command first, then write the diff and re-review; this repeat does not count toward the review cap. Once the final whole-branch review has passed there is no later review to catch it: do not add, commit or merge the file. Stop before integrating, name the file and the command, and ask whether to include it (one more final-review round) or discard it.
- **Anything else, or any doubt.** Stop and report another possible session, as above.

## Decisions log

Use this log for `execute` runs with more than one task. Builders start fresh and record their assumptions only in their reports, so a later task could otherwise contradict an earlier one. This adds no dispatch and no gate.

- **Write (orchestrator only).** When the last task of a wave has passed and committed (a task run on its own, including every sequential task, is a wave of one), before the next wave or the whole-branch gate, read each of that wave's build reports and its fix, escalation and replacement reports, and append to `<RUN>/decisions.md` one line for each decision or discovered fact in the committed code that a later task could otherwise get wrong: `- task <N> reported: <what was decided or found> (<file or reason>)`. Do the same after each committed final fix. Add nothing when nothing qualifies, which is the usual case. Workers never write this file. A decision forced by a review finding may be logged; the finding's text may not.
- **Read (builders only).** When the file exists, every fresh builder dispatch (build, escalation, replacement, final fix) carries this line, with the literal run path, in what the builder actually receives, whether an inline prompt or a brief file: *"Builder only; reviewers ignore this line and do not open the file: before changing anything, read `<RUN>/decisions.md`, the one allowed read outside the worktree and the task's Files. It lists what earlier tasks reported, unverified. The plan, Approved rules, this task's findings and the current code all win over it; report any conflict, or a failed read, in your final message without quoting the log."* Resumed fix rounds do not repeat it. After a reported failed read, correct the path in the next dispatch.
- **Reviewers.** Plan-review and whole-branch briefs never name this file, and reviewers never open it, so they keep their own view.

## Plan from a description

When a plan executor is invoked with a task description and no plan path, it writes the plan itself; it does not ask the user for one and does not pick up an unrelated recent plan file.

1. **Look first.** Read the code the task touches. List open PRs and recently active unmerged branches, and cite `file:line` for any current behavior the plan relies on.
2. **Write the plan** in the invoking checkout at `docs/superpowers/plans/<YYYY-MM-DD>-<slug>.md`: the Goal in the user's words, Global Constraints (what must not change), and for each task a Goal, Files (exact paths; tasks that can build at the same time have disjoint Files), Acceptance Criteria, a `verifyCommand` that exits non-zero on failure, and the tasks it depends on. Size it to the work: one task is a valid plan.
3. **Write the co-located `.tasks.json`**: `{"planPath": "<plan path>", "plan": "<file name>", "tasks": [{"id": 1, "subject": "Task 1: <goal>", "status": "pending", "files": ["<path>"], "verifyCommand": "<command>", "blockedBy": []}]}`.
4. **Tell the user in one line** (task count, plan path) and continue without waiting. Ask a question only when the description leaves open a choice that changes what gets built; frame it in plain business terms.
5. **The plan review always runs** for a plan written this way: nobody else has read it.

The two files are untracked in the invoking checkout, so **Plan inputs** above copies them into the worktree and commits them as the run's first commit.
