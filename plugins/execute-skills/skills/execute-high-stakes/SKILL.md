---
name: execute-high-stakes
description: Use for a high-stakes task that needs a design-first workflow. Ask who signs off, challenge the design independently, build, review the diff, run the verification harness autonomously except for commands with real external side effects, and obtain two independent sign-offs on the evidence before merge.
---

# execute-high-stakes

Execute a single task through a design-first, dual-signoff loop: **Astra designs in one bounded turn and revises its design at `high`**, **the sign-off seat and Opus independently challenge the design**, **Astra (or the Codex builder the owner names) implements in an isolated worktree and fixes at `high`**, **an Opus reviewer reviews the diff**, **the orchestrator runs the harness** (autonomously, except side-effecting commands), then **the sign-off seat and an independent Opus verdict evaluate the evidence** before merge. Astra also augments the test plan at `medium`.

See `${CLAUDE_PLUGIN_ROOT}/shared/lineup.md` for today’s seats.

**Announce at start (after Setup step 2):** "I'm using execute-high-stakes — Astra designs once and revises at high, `<BUILDER>` builds and fixes at high, Astra augments the test plan at medium; the sign-off seat (Neon or Fable, as picked) and Opus challenge the design, Opus reviews the diff, I run the harness, then the sign-off seat and Opus independently sign off before merge."

## When to use vs execute

Use this instead of `execute` when the change is risky or high-stakes enough to warrant an explicit design + invariants + offline prediction before any code is written, and two independent verdicts on the harness evidence before merging. Don't run both skills on the same task.

## Preconditions

- Codex CLI ≥ 0.156 on PATH (`codex exec`).
- A task description exists — goal, scope, and how success will be verified. If invoked without one, ask the user.
- With sign-off Gemini, `agy` on PATH; see Availability in `shared/reviewer.md`.

## Setup (once per run)

1. **Isolated workspace.** Follow `${CLAUDE_PLUGIN_ROOT}/shared/worktree.md`; it records `WORKTREE`, `BRANCH`, `BASE`, and the forked-from branch.
2. **Sign-off question and builder.** Reuse a `builder:` line in `<RUN>/builder.txt` or a `signoff:` line in `<RUN>/signoff.txt`; an old `signoff: codex` becomes `gemini`, and tell the owner in one line. Otherwise ask one `AskUserQuestion` with header `Sign-off` and two options, naming who challenges the design and signs off the evidence beside Opus:
   - `Gemini (Recommended)`: Neon at xhigh takes both seats, a third vendor that neither designed nor built. Spends Gemini quota, and Fable steps in if Neon is unavailable.
   - `Claude`: Fable takes both seats. Pick it when Gemini quota is tight. Both sign-offs are then Claude models; spends Claude quota.

   No option carries a speed label. Record `signoff: gemini|claude` in `<RUN>/signoff.txt` (`<SIGNOFF>`). If the question is unavailable, errors, or the run is unattended, record `signoff: gemini` with `(default, unattended)` on its own line.

   The builder is not a question. A reused `builder:` line stands. Without one, record `builder: astra` in `<RUN>/builder.txt` (`<BUILDER>`), or `terra` or `sol` only when the owner names it; a named builder changes `<BUILDER_FLAGS>` only, never the design, revision or test-plan runs. `<BUILDER_FLAGS>` in the commands below is `--role judge --effort high` for Astra (never `xhigh` or above), `--role build --effort high` for 6.1 Terra, and `--role build --model gpt-6.1-sol --effort high` for 6.1 Sol. `<BUILDER_MODEL>` is its model id: the output of `bash "${CLAUDE_PLUGIN_ROOT}/scripts/resolve-model.sh" judge` for Astra or `bash "${CLAUDE_PLUGIN_ROOT}/scripts/resolve-model.sh" build` for Terra, and `gpt-6.1-sol` for Sol. Before every build or fix dispatch, append `task build: <BUILDER_MODEL>` to `<RUN>/builders.md` unless that line is already there.

   **Sign-off seat (no seat reviews text or code it wrote).** GPT-6.3 Astra writes the design and usually the code, so it never challenges or signs off. The Phase 2 challenge seat and the Phase 6 verdict seat are both `neon` under `gemini` and both `fable` under `claude`. Under `gemini`, run the Neon probe now, in Setup (on a resumed run too, when `<RUN>/neon-probe.txt` is missing), as described under **Availability** in `${CLAUDE_PLUGIN_ROOT}/shared/reviewer.md` as if `<REVIEW_FAMILY>` were `gemini`: exit 5 moves both seats to Fable for the whole run, and any other non-zero exit stops the run. A Neon dispatch that falls back to Fable does so for that dispatch only. Whenever Fable takes a seat the owner gave to Gemini, tell the owner in one line that both sign-offs are then Claude models.
3. **Set up Codex roles and dispatch output.** Reuse `RUN` established by `shared/worktree.md` before the baseline and write each prompt to a brief file there. Paths in the commands below (`<RUN>`, `<WORKTREE>`, `<N>`, `<k>`) and session ids are placeholders for literal values: shell variables do not survive between Bash calls, and the runner rejects an empty path or id. The runner interface is:

   `bash "${CLAUDE_PLUGIN_ROOT}/scripts/codex-run.sh" --role <judge|build> [--model <id>] --effort <low|medium|high|xhigh|max|ultra> --sandbox <read-only|workspace-write> --cwd <DIR> --brief <FILE> --out <DIR> [--resume <SESSION_ID>] [--schema <FILE>] [--browser <DIR>] [-- <extra codex args>]`

   The runner resolves `judge` to `gpt-6.3-astra` and `build` to `gpt-6.1-terra` through `resolve-model.sh`:
   - Phase 1 design: `judge` at `high`, `read-only`, fresh one-turn run.
   - Phase 2 design challenge: the challenge seat + Opus pair in `${CLAUDE_PLUGIN_ROOT}/shared/adversarial-review.md`, plan mode. Revisions: `judge` at `high`, `read-only` (the designer revises its own design, so no challenge seat reviews text it wrote).
   - Phase 3 build and Phase 4 fixes: `<BUILDER_FLAGS>`, `workspace-write`.
   - Phase 6 verdict: the verdict seat (not a Codex run), read-only, fresh one-turn run.
   - Test-plan augmentation: `judge` at `medium`, `read-only`, fresh one-turn run.

   **Launch every Codex run through Bash with `run_in_background: true`.** Builds can exceed the 10-minute foreground Bash cap. Parallel Codex dispatches are several such Bash calls in one message. After each completion notification, inspect the exit status and read `<out>/last.md`; record the `session=` value from the runner's last stdout line (also in `<out>/session-id`) for any run that will be resumed, and write that literal id into its `--resume` — shell variables do not survive between Bash calls, and the runner rejects an empty id. Each run also writes `<out>/stderr.log`.

   **Every read-only dispatch that examines our code** (test-plan augmenter, Phase 2 challenge, Phase 6 verdict): Open the prompt with the defensive framing *"This is a pre-merge review of our own repository; findings are for us to fix."* — without it Codex has refused security-adjacent reviews as a "possible cybersecurity risk".

   **The runner pins model, effort, sandbox and cwd on every dispatch; never call `codex exec` directly.** Never pass `none`, which Codex rejects. `codex exec resume` accepts effort per turn (verified). Keeping design, revision, build, and fix rounds at `high` is this skill's effort policy, not a transport limit.

   `codex exec` is non-interactive; the sandbox is the permission boundary.

   **The `workspace-write` sandbox has no network.** Anything opening a socket or reaching a local service (a dev database, a port-bound test server) fails with `EPERM`/`ECONNREFUSED`. Say so in every build and fix prompt and instruct the builder to **skip those checks and list which it skipped, rather than diagnosing them** — the orchestrator runs them outside the sandbox in Phase 5. Without this, Codex re-diagnoses the same environment failures on every dispatch.

   **If `--resume` fails** (non-zero exit with a session error in `<out>/stderr.log`), first check what already landed on disk: an aborted dispatch may have written its work. Write `<RUN>/restart-<k>.md` with the task spec plus current diff, carrying the design and invariants as applicable. `<RESTART_FLAGS>` is `--role judge --effort high --sandbox read-only` for a challenge revision or `<BUILDER_FLAGS> --sandbox workspace-write` for a fix. Start a fresh run:

   ```bash
   bash "${CLAUDE_PLUGIN_ROOT}/scripts/codex-run.sh" <RESTART_FLAGS> \
     --cwd "<WORKTREE>" --brief "<RUN>/restart-<k>.md" --out "<RUN>/restart-<k>"
   ```

   Read `<RUN>/restart-<k>/last.md` after completion and record its new `session=` value (also in that output's `session-id`) for the corresponding revision loop. Never hand implementation to a Claude subagent to keep moving; that voids the skill's premise that a Codex builder builds and others review.

**Every prompt sent to Codex — design and build alike — must explicitly instruct it to use subagentic execution**, e.g.: "Delegate exploration, drafting, and verification to sub-agents; do not do this all in a single inline pass." Codex does not spawn sub-agents unless told to — omitting this line silently degrades the run to solo execution.

## Phase 1 — Design (Astra, one turn)

Write the design brief to `<RUN>/design.md`, then make exactly one fresh runner dispatch:

```bash
bash "${CLAUDE_PLUGIN_ROOT}/scripts/codex-run.sh" --role judge --effort high --sandbox read-only \
  --cwd "<WORKTREE>" --brief "<RUN>/design.md" --out "<RUN>/design"
```

It is a bounded, one-turn design judgment; do not resume its session. Give it the task goal/scope and the subagentic-execution instruction. Because design is read-only, name the decomposition rather than leaving it generic: "Spawn one sub-agent per subsystem this change touches to map current behavior in parallel, and a separate sub-agent to draft the invariants and offline prediction; then reconcile their findings yourself."

Instruct Astra to produce exactly:

1. **Design** — the approach, in enough detail to implement from.
2. **Invariants** — properties that must hold before/during/after the change; what would falsify the design.
3. **Offline prediction** — what the verification harness should show if the design is correct (concrete: which checks pass, what values/behavior to expect) — written *before* any code exists, so it can later be compared against real evidence.
4. **Test plan** — what the Phase 5 harness run needs to cover to exercise the invariants and the prediction.

After completion, read `<RUN>/design/last.md` for Phase 2. Do not retain the Phase 1 design session for revisions.

## Phase 2 — Challenge (sign-off seat + Opus)

Run `${CLAUDE_PLUGIN_ROOT}/shared/adversarial-review.md` in plan mode with `<name>` = `challenge-r<k>` (`<k>` = the challenge round), the challenge seat as first reviewer (`neon`: the named first reviewer in that file; `fable`: its `fable` pair), evidence = the current design (Phase 1's `last.md`, later the latest revision). Use its steps 1–3 (pair, read check, arbitration), not its one-round plan review gate. Ask both reviewers to refute through three lenses: (a) missing invariants and untested edge cases, (b) a simpler alternative that meets the same goal, (c) an unfalsifiable prediction or a test plan disconnected from the invariants. Do not rubber-stamp.


- **No kept Critical/High** → accept the design and proceed to Phase 3.
- **Kept findings, first round** → write the complete design plus the kept findings to `<RUN>/challenge.md` and dispatch one fresh Astra run at `high` for the revision:

  ```bash
  bash "${CLAUDE_PLUGIN_ROOT}/scripts/codex-run.sh" --role judge --effort high --sandbox read-only \
    --cwd "<WORKTREE>" --brief "<RUN>/challenge.md" --out "<RUN>/challenge"
  ```

  Read `<RUN>/challenge/last.md` after completion and record the `session=` value (also in `<RUN>/challenge/session-id`) as `CHALLENGE_THREAD`; later revisions resume this revision session, never the Phase 1 design session. Then run the next challenge round on the revised design.
- **Kept findings, later rounds** → write them to `<RUN>/challenge-revision-<k>.md` and resume `CHALLENGE_THREAD`:

  ```bash
  bash "${CLAUDE_PLUGIN_ROOT}/scripts/codex-run.sh" --role judge --effort high --sandbox read-only \
    --cwd "<WORKTREE>" --brief "<RUN>/challenge-revision-<k>.md" --out "<RUN>/challenge-revision-<k>" \
    --resume "<CHALLENGE_THREAD>"
  ```

  After completion, read `<RUN>/challenge-revision-<k>/last.md`, record its `session=` value (also in that output's `session-id`) as `CHALLENGE_THREAD`, and challenge the revised design again.

## Phase 3 — Implement (the builder, high, worktree)

Write the accepted design + invariants + test plan and an explicit Files list to `<RUN>/build.md`, append the `<RUN>/builders.md` line (Setup step 2) and dispatch the builder:

```bash
bash "${CLAUDE_PLUGIN_ROOT}/scripts/codex-run.sh" <BUILDER_FLAGS> --sandbox workspace-write \
  --cwd "<WORKTREE>" --brief "<RUN>/build.md" --out "<RUN>/build"
```

Instruct the builder to implement to match and run any unit-level checks it can; service-dependent checks run outside the sandbox, by the orchestrator, so the builder skips and lists them, and names every changed file in its final message. **Pins are computed, never typed:** any hash, digest, checksum or integrity value the change needs must be produced by a command (`shasum -a 256 <file>`, the repo's pin script) and copied from its output, never written from memory or transcribed. Hand-typed SHA-256 pins have come out the wrong length or sent the builder into a repetition loop. **Name the decomposition from the accepted design** rather than leaving the sub-agent instruction generic — list the independent parts and instruct one sub-agent per part (e.g. "one sub-agent per subsystem: X, Y, Z; reconcile and integrate yourself") — a named split parallelizes; "use sub-agents" alone under-delivers. **Codex never commits** — the orchestrator owns all git operations, same as execute. **Approved rules travel with the brief:** include the applicable entries from `~/.claude/LEARNINGS.md` — skip them if that file doesn't exist — (and always the repo's `AGENTS.md`, if any) once, as an "Approved rules" section giving each rule's ID and its wording as text (a Codex worker cannot resolve a bare ID), in the task constraints; give reviewers and replacement sessions the same set. Workers do not inherit Claude's context.

After completion, read `<RUN>/build/last.md` and record the `session=` value (also in `<RUN>/build/session-id`) as `BUILD_THREAD`.

**While the builder builds**, two dispatches ride the build's shadow (same message as the build):

- The Phase 5 classification subagent in the background (`run_in_background: true`) — it only needs the Phase 1 test plan, not the diff, so its verdicts are ready by the time the build lands.
- A read-only Astra test-plan augmenter (`judge`, `medium`): write the accepted design + invariants + Phase 1 test plan to `<RUN>/augmenter.md`, asking "what edge cases would falsify the invariants that the test plan does not yet cover?" Make a fresh one-turn dispatch:

  ```bash
  bash "${CLAUDE_PLUGIN_ROOT}/scripts/codex-run.sh" --role judge --effort medium --sandbox read-only \
    --cwd "<WORKTREE>" --brief "<RUN>/augmenter.md" --out "<RUN>/augmenter"
  ```

  Read `<RUN>/augmenter/last.md` after completion. The orchestrator judges the proposals, merges the good ones into the test plan, and gives any new commands the same local-vs-side-effecting classification treatment in Phase 5.

## Phase 4 — Diff review (Opus, two lenses)

Before any harness run, one Opus reviewer subagent (`Agent`, `model: "opus"`) reviews the full worktree diff through two lenses — spec compliance and code quality — reading `${CLAUDE_PLUGIN_ROOT}/shared/prompts/task-reviewer-prompt.md`, which returns both verdicts from one read. First apply **Undeclared files** in `${CLAUDE_PLUGIN_ROOT}/shared/worktree.md`. The work is uncommitted, so then write the diff file in one Bash call (paths literal; `<Files>` is the build brief's declared Files, the fix brief's named files and any `<RUN>/scope-added.md` paths; untracked new files included):

```bash
W="<WORKTREE>"; P="<RUN>/review-<k>.diff"   # <k> = 0 for the build round
[ "$(git -C "$W" rev-parse --is-inside-work-tree 2>/dev/null)" = true ] || { echo "ABORT: $W is not a git work tree, refusing to write an empty diff" >&2; exit 1; }
{ git -C "$W" diff --stat HEAD -- <Files>; git -C "$W" diff HEAD -- <Files>
  git -C "$W" ls-files --others --exclude-standard -- <Files> | while read -r f; do git -C "$W" diff --no-index -- /dev/null "$f" || true; done; } > "$P"
[ -s "$P" ] || { echo "ABORT: empty diff for the task's Files" >&2; exit 1; }
```

An empty diff means the build changed nothing: treat it as a failed build, re-dispatch once, then use this skill's normal failure path.

After that non-empty build/fix check, stage the changed paths within the same `<Files>` that diff used, run the **Commit guard** in `${CLAUDE_PLUGIN_ROOT}/shared/worktree.md` with `<Files>` as its reference list, and commit the checkpoint. Immediately before the whole-branch review, run **Sync with base** in `${CLAUDE_PLUGIN_ROOT}/shared/finish-branch.md`; stop on its conflicts, migration findings, or failed verification. Regenerate the review diff against the synced `REVIEW_BASE` so the reviewer sees the whole synced branch, not an empty post-commit diff:

```bash
git -C "<WORKTREE>" diff --stat "<REVIEW_BASE>" HEAD > "<RUN>/review-<k>.diff"
git -C "<WORKTREE>" diff "<REVIEW_BASE>" HEAD >> "<RUN>/review-<k>.diff"
```

Fill the template: `[MODEL]` = `opus`; `[BRIEF_FILE]` = `<RUN>/build.md` (the accepted design + invariants + test plan — Phase 1/2 output, not a task from a plan); `[GLOBAL_CONSTRAINTS]` = the accepted design's invariants that bind the whole change, with the build brief's Approved rules section appended to the review prompt; `[REPORT_FILE]` = the latest `last.md` (`build/` or `fix-<k>/`); `[BASE_SHA]` = `REVIEW_BASE` recorded by Sync with base; `[HEAD_SHA]` = the current `HEAD`; `[DIFF_FILE]` = the file just written. The two lenses:

1. **Spec compliance** — does the diff implement the accepted design, nothing missing, nothing extra, invariants preserved in the code as written.
2. **Code quality** — report every issue you see, including uncertain and Minor ones, each with severity and confidence; the orchestrator applies the Critical/Important bar.

Spec compliance still gates: if it fails, hold the quality findings (don't act on them against a diff that's about to change) and include only the spec findings in the fix round.

- **Issues found** → write the specific findings the orchestrator keeps (Critical/Important; Minor are recorded, not sent) in one batch to `<RUN>/fix-<k>.md` and resume `BUILD_THREAD`:

  ```bash
  bash "${CLAUDE_PLUGIN_ROOT}/scripts/codex-run.sh" <BUILDER_FLAGS> --sandbox workspace-write \
    --cwd "<WORKTREE>" --brief "<RUN>/fix-<k>.md" --out "<RUN>/fix-<k>" \
    --resume "<BUILD_THREAD>"
  ```

  After completion, read `<RUN>/fix-<k>/last.md` and record its `session=` value (also in that output's `session-id`) as `BUILD_THREAD`. The builder fixes in the resumed build session, then a fresh Opus reviewer re-reviews (a fresh diff file covering both lenses, plus any held quality findings re-checked). No harness run while diff review is open.
- **Both lenses clean** → proceed to Phase 5.

## Phase 5 — Harness run (autonomous, with a side-effect guard)

The classification subagent was dispatched in the background during Phase 3 (an `Agent` subagent with **`model: "opus"`** and the Phase 1 test plan and `WORKTREE` — the strongest model because misclassifying a side-effecting command as safe is the one mistake in this skill that can't be undone by looping back). If it wasn't, dispatch it now.

The subagent **classifies only — it runs nothing** (the build may still be in flight when it works). For each command in the test plan:

- **Local/isolated** (unit tests, typecheck, lint, anything scoped to `WORKTREE` or a local/dev database) → mark runnable.
- **Real external side effects** (calls a live third-party API, spends money, mutates production data or infra, anything not reversible by re-running) → flag it, with the reason.

Then, with the diff review clean, the orchestrator runs every runnable command directly via Bash in `WORKTREE` and captures the full output. It relays the flagged list to the user along with the design's offline prediction for each, and waits for them to report back the actual output. Combine the captured output with any user-reported output into one evidence set before moving on. If every command was local/isolated, this phase completes with no user involvement.

## Phase 6 — Independent evidence evaluation (sign-off seat + Opus)

`<r>` = the Phase 6 round (1 on the first pass, +1 on every new Phase 6 evaluation, whether the loop went back to Phase 3 or Phase 1); outputs carry the suffix so a later round never overwrites earlier verdicts. Both evaluate the same combined evidence set *independently*, dispatched in the same message, neither seeing the other's output. Write the accepted design, invariants, offline prediction, current whole-branch diff (`git -C "<WORKTREE>" diff "<REVIEW_BASE>" HEAD`, covering task checkpoint commits relative to the synced base), and raw harness output to `<RUN>/verdict-r<r>.md`, asking for a one-turn PASS/FAIL verdict with reasoning:

1. **The verdict seat** (Setup step 2) — one fresh dispatch; do not resume it. For `fable`, after the Fable preflight in `${CLAUDE_PLUGIN_ROOT}/shared/adversarial-review.md` §1, dispatch `Agent`, `model: "fable"`, `subagent_type: "general-purpose"`, told to read `<RUN>/verdict-r<r>.md` (it replaces that file's `brief.md`), return PASS/FAIL with reasoning, run only read-only reads and no tests, edit nothing, dispatch no subagents, and name the files it read and whether the reads succeeded. Take that file's §2 fingerprint before and after, and save the verdict to `<RUN>/verdict-r<r>/fable.md`. For `neon`, add two lines to the brief (every claim about what a file contains gives `path:line` or says `no source`; end by naming every file read and confirming whether the reads succeeded), then dispatch:

   ```bash
   bash "${CLAUDE_PLUGIN_ROOT}/scripts/carbon-run.sh" --effort xhigh --family neon --cwd "<WORKTREE>" --brief "<RUN>/verdict-r<r>.md" --out "<RUN>/verdict-r<r>" --add-dir "<RUN>"
   ```

   The `neon` seat's rules in `${CLAUDE_PLUGIN_ROOT}/shared/adversarial-review.md` apply to this dispatch: its §2 read check and fact check (facts checked against `<RUN>/verdict-r<r>.md` and the repo), one re-run with `--out "<RUN>/verdict-r<r>-retry"`, then the `fable` dispatch above as the fallback.

2. **Opus** — `Agent`, `model: "opus"`, `subagent_type: "general-purpose"`, told to read `<RUN>/verdict-r<r>.md` and the files it names, run no tests, edit nothing, and return its own PASS/FAIL verdict with reasoning. (A write during Fable's fingerprint would stop the run.)

Before using either verdict, apply the read check in `${CLAUDE_PLUGIN_ROOT}/shared/adversarial-review.md` step 2. Then compare:

- **Both PASS** → the reviewed checkpoint is already committed (Codex never commits); follow `${CLAUDE_PLUGIN_ROOT}/shared/finish-branch.md`. If files changed after review (untracked output in `<RUN>/generated.txt` does not count), return to Phase 4 for its Commit guard, checkpoint, sync and review, then repeat Phases 5–6 before finishing.
- **Either FAILs, or the two verdicts disagree** → do not merge. Report both verdicts and the disagreement to the user; let them decide whether to loop back to Phase 3 (fix) or Phase 1 (redesign).

## Notes

- **No Carbon seat:** the optional third seat on the design challenge is removed as too slow and not needed; the sign-off seat and Opus challenge alone.
- **Every dispatch carries the rules as text.** Every worker brief or prompt this skill sends (build, fix, final fix, replacement or restart, review and re-review, plan review, challenge, verdict, audit, lens and implementer, including child briefs) includes an "Approved rules" section with each applicable `~/.claude/LEARNINGS.md` rule's ID and wording and the repo's `AGENTS.md` rules, plus the plan's Global Constraints when a plan exists. A scoped re-review that has no `[GLOBAL_CONSTRAINTS]` slot gets both appended after the filled template. Only a resumed session that already received them may omit them; a Codex worker cannot resolve a bare rule ID.
- When the user names a model or effort for a run, pass it as `--model`/`--effort` on this run's dispatches only; never edit `resolve-model.sh`, skill text, or defaults unless the user asks to make it permanent (1.13.0 made a one-task request permanent; reverted in 1.13.1). Record a named builder model in `<RUN>/builders.md`.
- Every Codex dispatch, design or build, must include the subagentic-execution instruction — this is the one thing Codex silently skips if not told.
- `CHALLENGE_THREAD` and `BUILD_THREAD` hold runner session IDs reused through `--resume` for the revision loops at `high` in Phases 2 (Astra) and 4 (the builder). Review, judgment, initial design, and browser dispatches stay fresh single turns; the Phase 1 design, Phase 2 challenge pairs, and Phase 6 verdict are never resumed.
- **Watch-item: this line-up is unmeasured here.** GPT-6.3 Astra designs, revises, builds and augments the test plan (Sol designed and Terra augmented before that). One model now writes both design and code, so the independent checks are the sign-off seat and Opus. Record challenge-round and fix-round counts on the first run.
- Phase 2 and Phase 4 are each capped at **3 rounds**. If a loop hasn't converged by then, stop and escalate to the user with the open findings and both sides' positions — the user decides whether to grant more rounds, accept as-is, or redesign. The cap removes worst-case runtime without lowering the bar: nothing merges past an unresolved finding, it just gets a human decision sooner.
