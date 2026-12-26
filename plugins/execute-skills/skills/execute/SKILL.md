---
name: execute
description: The daily driver for implementing a plan. It accepts a plan path with its .tasks.json or writes a plan from a bare task description. It asks for Builder and Reviewer in one call, reviews the plan once, then builds each task with independent review and fixes (max 3 reviews per task). A whole-branch review gates completion (max 2 final rounds).
---

# execute

Use a fresh builder per task. Another model reviews the work at each phase. The owner picks the builder and reviewing family at setup.

**Keep the per-task loop lean** — build → one parallel review wave (one reviewer + verify) → fix as needed → commit. Leave extra reviewers, lenses, shadow dispatches, research agents and gates to `execute-high-stakes` unless measured run data shows they do not extend the critical path.

## Preconditions

- A plan document exists under `docs/superpowers/plans/` with a co-located `.tasks.json`. If invoked with a task description and no plan, write the plan yourself per **Plan from a description** in `${CLAUDE_PLUGIN_ROOT}/shared/worktree.md`; never ask the user to write one. With neither a plan path nor a description, ask the user for it or read the most recent one.
- With reviewer Codex, Codex CLI ≥ 0.156 on PATH (its reviews use `codex-run.sh`). With reviewer Gemini, `agy` on PATH. See **Availability** in `shared/reviewer.md` and the builder's **Preflight**.

## Setup (once per run)

1. **Isolated workspace.** Follow `${CLAUDE_PLUGIN_ROOT}/shared/worktree.md`; it records `WORKTREE`, `BRANCH`, `BASE`, and the forked-from branch. Use `"skill": "execute"` in `<RUN>/run.json`.
2. **Run inputs.** Reuse `RUN` established by `shared/worktree.md` before the baseline. Write each dispatch brief to a file there. Paths in commands (`<RUN>`, `<WORKTREE>`, `<N>`, `<k>`) and session ids are placeholders for literal values. Shell variables do not survive between Bash calls, and the runner rejects an empty path or id.
3. **Builder and Reviewer (one `AskUserQuestion` call, two questions).** Reuse the `builder:` line from `<RUN>/builder.txt` and the `review_family:` line from `<RUN>/reviewer.md` when present. Ask only what is missing.
   - First, header `Builder`. Read the Builder table in `${CLAUDE_PLUGIN_ROOT}/shared/lineup.md`. Take only rows reached by `question`, in table order, copying each label and description verbatim. The first is recommended.
   - A key or model name in the free-text answer or invocation selects the matching row, including rows reached `by name`. When the invocation names the builder, ask only Reviewer. A name under **Replaced builders** in that file selects its replacement; tell the owner in one line. For any other unknown name, ask again once. If the name matches two modes, ask for the key to distinguish them.
   - Second, ask the Reviewer question from `${CLAUDE_PLUGIN_ROOT}/shared/reviewer.md`, using its order for a known or unknown builder as applicable.
   - Record `builder: <key>` in `<RUN>/builder.txt`. If the run has no builder choice (question unavailable, errored or unattended), record `builder: astra` and `(default, unattended)` on its own line. Set `<BUILDER>` to the key and `<BUILDER_FAMILY>` to the row's Family. Apply the Reviewer question's rules after both answers, including to a reused answer, and record `<REVIEW_FAMILY>` in `<RUN>/reviewer.md`.

   - If a resumed run's `<RUN>/builder.txt` holds a replaced key, record the replacement key, tell the owner in one line, rerun the builder probe over its old file, and treat the old model's conversation ids as empty so fixes start fresh. Past `<RUN>/builders.md` lines stay as written.

   - Run `python3 "${CLAUDE_PLUGIN_ROOT}/scripts/model-check.py" show --brief`. If it prints a line, repeat it to the owner once with "say `model check` to act on it", then carry on with the recorded builder. It never blocks or changes a run; ignore a failure.

   Announce "I'm using execute to run this plan. `<BUILDER>` builds, the `<REVIEW_FAMILY>` family reviews the plan once, each task until it passes or blocks, and the whole branch before completion." For Claude builders mention tiering and escalation. For Gemini builders mention the independent security pass and fallback.
4. **Preflight.** Read the selected row's mechanics file under `${CLAUDE_PLUGIN_ROOT}` (`shared/builders/codex.md`, `shared/builders/claude.md` or `shared/builders/gemini.md`). Follow its **Preflight** and `shared/reviewer.md` **Availability**, including Gemini review probes before plan review. Reuse completed probes as directed.
5. **Plan review (once, before any build).** Follow **Plan review and final review** in `${CLAUDE_PLUGIN_ROOT}/shared/reviewer.md`. Run `${CLAUDE_PLUGIN_ROOT}/shared/adversarial-review.md` in plan mode with `<name>` = `plan-review`, single seat `<FINAL_REVIEWER>` resolved from the builder model or mode after preflight. Follow its plan review gate.
6. **Keep the machine awake.** On macOS, start `caffeinate -dimsu & echo $! > "<RUN>/caffeinate.pid"` in one Bash call, and kill that pid when the run ends (completion, BLOCKED or stop). A computer that sleeps mid-run can stall it for hours. `-s` only holds while on AC power; skip this step where `caffeinate` is missing.
7. **Load tasks (after the plan review, so an amended plan is what gets extracted).** Read the plan and its `.tasks.json`; create native tasks (TaskCreate) if not already present. Extract for each task: Goal, Files, Acceptance Criteria, verifyCommand, and scene-setting context. All plan reads, amendments, and `.tasks.json` status syncs use only the worktree copies established by `shared/worktree.md`; the orchestrator owns and serializes this bookkeeping. For Claude builders, immediately follow **Tiering and escalation** in the mechanics file.

**Throughout the run**, follow the selected mechanics file's **Effort** before every builder dispatch (including fixes, escalations, retries and replacements), **Failure and recovery** on every failed builder dispatch, and **Stop and BLOCKED closure** on every stop or BLOCKED exit, including setup and shared procedures. Apply reviewer recovery in `shared/reviewer.md`. Carry out each closure step once. At completion, BLOCKED or STOP, run **Trial log** in `shared/reviewer.md` with `skill=execute` if any Gemini review was spot-checked, and kill the `caffeinate` pid if started. On BLOCKED run the Run record (outcome `blocked`) and Run dashboard (optional) steps of `shared/finish-branch.md` only.

## Per-task loop

Follow **Concurrency** in the mechanics file. Process tasks in dependency order. For each task, keep a counter `reviews = 0`, with at most **3 reviews per task** across all builders and tiers. `<k>` is 0 for the build round and the new `reviews` value for each fix or escalation.

### 1. Build

**Decisions log pointer.** When `<RUN>/decisions.md` exists, every fresh builder dispatch in this run (build, escalation, replacement, final fix) carries the pointer line from **Decisions log** in `${CLAUDE_PLUGIN_ROOT}/shared/worktree.md`. For Gemini builders, paste the content into fresh builder briefs instead, keeping `brief.md` clean as **Build dispatch** directs.

Write the task's Goal, Files, Acceptance Criteria, verifyCommand and scene-setting context (where this task fits in the plan) to `<RUN>/task-<N>/brief.md` with the Approved rules (see Notes). Every builder prompt carries the absolute `<WORKTREE>` path and instructions to work only inside this directory, write files only and never commit, stage or run git writes. The orchestrator owns git. Tell the builder the dispatch is unattended, to decide ambiguities itself, record each assumption and every changed file in its final message and never end the turn with a question. Service-dependent checks run outside the sandbox, by the orchestrator. Builders skip and list them as pending.

Follow **Build dispatch** in the mechanics file. Record all models that build or fix work, including fallbacks, in `<RUN>/builders.md` per `shared/reviewer.md`.

### 2. Review

Follow **Per-task review dispatch** in `${CLAUDE_PLUGIN_ROOT}/shared/reviewer.md` with the mechanics file's **Review notes**. Resolve `<TASK_REVIEWER>` by the Reviewers table and collision rule from `<RUN>/builders.md`. Supply this task's number, Files and latest builder report. First apply **Undeclared files** in `${CLAUDE_PLUGIN_ROOT}/shared/worktree.md` to what the builder changed. Write `<RUN>/task-<N>/review-<k>.diff` (and after a fix the fix-only diff) and fill `task-reviewer-prompt.md` for the first review or the scoped `re-review-prompt.md` after a fix (both in `${CLAUDE_PLUGIN_ROOT}/shared/prompts/`), subject to **Review notes**. An empty `review-<k>.diff` is a failed build even on exit 0; an empty fix-only diff is not. Follow **Failure and recovery** and the empty-diff rule for this family. Neither an empty diff nor a replaced or re-dispatched review counts toward `reviews`.

Launch the reviewer and the orchestrator's `verifyCommand` in one message. Apply the read check, snapshots, fallbacks and, for Gemini reviews, the Gemini guard and effective verdicts.

1. **Spec compliance and code quality.** Check that the build matches the spec and acceptance criteria, with nothing missing or extra, and report every quality issue seen, including uncertain and Minor ones, each with severity and confidence — the orchestrator applies the PASS rule. Spec compliance still gates: if the spec verdict fails, hold the quality findings for the next round (don't act on them against a diff that's about to change) and send only the spec findings.
2. **Tests/verify.** Record the command's stdout/stderr and exit status in `<RUN>/task-<N>/verify-<k>.txt`. Missing or pending output is not green. A failing verify joins the findings for the same fix round. Before calling any failure pre-existing or flaky, confirm the same test passes on the base branch's latest CI run; a pass in this branch's earlier runs is not evidence — such a label can hide a branch test leak that then fails CI.

**PASS** is the PASS rule in `shared/reviewer.md`.

### 3. Decide

- **Pass** → the orchestrator first syncs this task's completed status into the worktree `.tasks.json` (when present), then stages the task's declared **Files plus that `.tasks.json` path** (and its `<RUN>/scope-added.md` paths, as **Undeclared files** directs) by explicit pathspec. Run the **Commit guard** in `${CLAUDE_PLUGIN_ROOT}/shared/worktree.md` with that same reference list, then commit in `WORKTREE` with a message from the task's Goal; builders never commit. Only after the commit succeeds, mark the native task completed (TaskUpdate) and move on; do not dirty `.tasks.json` with a post-commit completion update. Serialize this bookkeeping/commit sequence across concurrent tasks; never `git add -A` or stage a sibling's files. After the wave's last task commits, update the **Decisions log** (see Notes).
- **Fail** → increment `reviews`. For Claude builders consult **Tiering and escalation** on every failed review. Never reset the task's counter on escalation.
  - **Third failed review** (`reviews >= 3`) → mark the task **BLOCKED** (TaskUpdate + sync the worktree `.tasks.json`). As on any BLOCKED task, **STOP the whole loop** for every builder. No later task starts. Let builds already in flight finish and leave them uncommitted. Report the task name/number and outstanding review findings from the last round, including failing commands. Apply **Stop and BLOCKED closure**.
  - Otherwise write `<RUN>/task-<N>/fix-<k>.md` naming the exact allowed Files, the specific kept findings (spec gaps and quality issues as `shared/reviewer.md` defines them) and each failing verifyCommand, its stdout/stderr and exit status, even with no kept findings. Record findings below the threshold in `<RUN>/task-<N>/` and never send them to the builder — a fix brief that carries Minors makes the builder churn on them. Follow **Fix dispatch** in the mechanics file, then return to Review.

## Security pass

After the last task commits, for every run with `<BUILDER_FAMILY>` = `gemini`, including fallback builds, follow **Security pass** in `shared/builders/gemini.md` under every reviewer family. Apply **Stop and BLOCKED closure** on any stop.

## Completion

After all tasks pass and are committed and any security pass finishes, run the final whole-branch gate, max 2 rounds (`<round>` = 1 or 2).

1. Immediately before each round, run **Sync with base** in `${CLAUDE_PLUGIN_ROOT}/shared/finish-branch.md`; stop on its conflicts, migration findings, or failed verification. Do not launch reviewers until `final-r<round>/brief.md` names the synced `REVIEW_BASE` sha (skipping the sync can cost a round). Resolve `<FINAL_REVIEWER>` again from `<RUN>/builders.md`, then follow **Plan review and final review** in `${CLAUDE_PLUGIN_ROOT}/shared/reviewer.md`: `shared/adversarial-review.md` in diff mode, single seat `<FINAL_REVIEWER>`, with `<BASE>` = the synced `REVIEW_BASE` (not the fork-point `BASE`) and `<name>` = `final-r<round>`, reviewing the whole branch against the combined task Goals and Acceptance Criteria. That shared procedure runs every task's verifyCommand and writes the review evidence; do not write a separate `verify.txt` here. Each round is a fresh dispatch.
2. **Zero kept Critical/High and every verifyCommand green** → the gate passes. Mediums and below never trigger a fix or another round; list them in the PR body. (Optional Medium fixes make a run longer.) If round 2 ends with a kept Critical/High or red verification, **STOP and report BLOCKED** with the findings/failing commands; do not run finish-branch (run only its Run record and Run dashboard (optional) steps). Apply **Stop and BLOCKED closure** if blocked.
3. **Final fix.** If round 1 fails, write `<RUN>/final-r<round>/fix.md` with the kept Critical/High findings, each failing verifyCommand with stdout/stderr and exit status (even with no kept findings), relevant Goals/Acceptance Criteria, approved rules and the exact **Files** to change. Use the same sandbox and unattended constraints as task builds. Follow **Final fix** in the mechanics file. Confirm each claimed fix in the target lines/diff. The orchestrator reruns **every task's verifyCommand**. If any is red after the fixes, **STOP and report BLOCKED**, without finish-branch (run only its Run record and Run dashboard (optional) steps). Apply **Stop and BLOCKED closure**. When all are green, stage only the fix brief's named files and any `final-r<round>:` paths in `<RUN>/scope-added.md`, run the **Commit guard** in `${CLAUDE_PLUGIN_ROOT}/shared/worktree.md` against that list, and commit the fixes as a new commit. Then update the **Decisions log** and return to step 1 for round 2 with a fresh dispatch.

Report `tasks=<n> builds=<n> fix-rounds=<n> final-rounds=<n> blocked=<n> wall=<min> builder=<BUILDER> review_family=<REVIEW_FAMILY>` plus **Report extras** from the mechanics file. Count completed whole-branch review rounds, including a passing round. Include per-dispatch tokens and wall time in the report; when `events.jsonl` gives cumulative session totals, compute dispatch deltas rather than summing the running totals. Follow the **Completion handoff** in `${CLAUDE_PLUGIN_ROOT}/shared/finish-branch.md` only after a round with zero kept Critical/High and every verifyCommand green.

## Notes

- **Every dispatch carries the rules as text.** Every worker brief or prompt this skill sends (build, fix, final fix, replacement or restart, review and re-review, plan review, challenge, verdict, audit, lens and implementer, including child briefs) includes an "Approved rules" section with each applicable `~/.claude/LEARNINGS.md` rule's ID and wording (applicable = actor `all` or the worker's role: `builder` for build and fix dispatches, `reviewer` for reviews; `orchestrator` rules never go to workers) and the repo's `AGENTS.md` rules if present, plus the plan's Global Constraints when a plan exists. Skip `~/.claude/LEARNINGS.md` if absent. A scoped re-review that has no `[GLOBAL_CONSTRAINTS]` slot gets both appended after the filled template. Only a resumed session that already received them may omit them; a Codex worker cannot resolve a bare rule ID.
- **Decisions log.** The orchestrator keeps `<RUN>/decisions.md` between waves and after each committed final fix. Follow **Decisions log** in `${CLAUDE_PLUGIN_ROOT}/shared/worktree.md` and the builder-specific pointer rule above. Reviewers never open the log.
- When the user names a model or effort for a run, apply it to this run's dispatches only; never edit `resolve-model.sh`, skill text, or defaults unless the user asks to make it permanent (1.13.0 made a one-task request permanent; reverted in 1.13.1). Set Agent's `model` for Claude dispatches and `--model`/`--effort` for Codex dispatches where applicable. Record a named builder model in `<RUN>/builders.md`.
- **Orchestrator edits.** The orchestrator may make trivial edits itself instead of dispatching a fix: a few lines in tests, fixtures, registry/count pins, or merge-conflict resolution. Never product logic. Record each in `<RUN>/orchestrator-edits.md` (file, lines, why) and as a `<RUN>/builders.md` line per `shared/reviewer.md`, and list them in every final-gate brief so the reviewer sees them. Anything larger goes to the run's builder as a fix.
- **Use absolute paths in every git command** (`git -C "<WORKTREE>" ...`). The Bash cwd can silently reset to the main repo between calls — a common cause of `pathspec did not match` failures.
- See the chosen mechanics file's **Watch-items** for run evidence and measurements to record.
