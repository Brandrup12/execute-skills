# Codex builders for `execute`

## Preflight

Codex CLI ≥ 0.156 on PATH (`codex exec`). The runner resolves each role through `resolve-model.sh` and pins the model, effort, sandbox, and cwd on every dispatch; never call `codex exec` directly. `codex exec` is non-interactive, and the sandbox is the boundary. Never request effort `none`; use the role's supported effort instead.

Pass `<BUILDER_FAMILY>` = `codex` to `shared/reviewer.md`. With reviewer Gemini, `agy` on PATH; see Availability in `shared/reviewer.md`.

Use the flags for the recorded builder as `<BUILDER_FLAGS>` in every command:

- `astra` — GPT-6.3 Astra at low, medium or high effort per **Effort**, the `judge` role (`--role judge --effort <EFFORT>`); this skill is the sanctioned builder exception to that role's review use. This is the default builder.
- `terra` — 6.1 Terra at high effort, the `build` role (`--role build --effort high`). Use it only when the owner names it.
- `sol` — 6.1 Sol at high effort (`--role build --model gpt-6.1-sol --effort high`). Use it only when the owner names it.

`<BUILDER_MODEL>` is the output of `bash "${CLAUDE_PLUGIN_ROOT}/scripts/resolve-model.sh" build` for Terra or `bash "${CLAUDE_PLUGIN_ROOT}/scripts/resolve-model.sh" judge` for Astra, and `gpt-6.1-sol` for Sol. Before every task's build, fix, retry or replacement dispatch, append `task <N>: <BUILDER_MODEL>` to `<RUN>/builders.md` unless that line is already there; the collision rule reads it, so Astra never reviews Astra-built work under any family.

## Effort

**Effort policy (Astra builder only).** Before every builder dispatch (initial, fix, retry or replacement), the orchestrator records the task, dispatch, effort and rationale in `<RUN>/efforts.md`. Initial tasks use `low` for small, precise or mechanical work with exact Files and changes named; `high` for a hard or high-risk task (cross-cutting logic, concurrency, money, security or a data migration); `medium` otherwise. Fixes resume the build session at `high` when the task was built at `high`; otherwise at `low` for a precise fix list, else `medium`; task replacements use the same selection rule. Final-fix runs and their recovery use `medium`. Never use `xhigh` or above; a task that seems to need more stays `high`, with the rationale noted. (The earlier cap at `medium` was set for GPT-6 Astra; it was lifted for GPT-6.3 Astra.) Substitute the recorded literal `low`, `medium` or `high` for `<EFFORT>`. Terra and Sol always use `high`, recorded once in `<RUN>/efforts.md`.

For **Orchestrator edits** in `execute`’s Notes, anything larger goes to the builder as a fix (the run's chosen builder; an Astra builder uses `low`).

Terra and Sol pass high effort on both initial builds and fix rounds. `codex exec resume` accepts effort per turn (verified); flat high is this skill's policy choice for those builders, not a transport limit. Builds are not the bottleneck; per-task effort judgment was cut as complexity that bought nothing. Astra follows the effort policy instead. The old `codex-reply` inherited-effort behavior is historical.

## Concurrency

**Run independent tasks concurrently — this is the skill's largest measured speedup.** Before starting, group the plan's tasks by dependency: any set whose declared file lists don't overlap and which don't depend on each other's output can be **built in parallel Codex sessions dispatched as several Bash calls in one message**, then reviewed in a single combined wave. Launch every Codex run with Bash `run_in_background: true` because builds can exceed the 10-minute foreground Bash cap. After each completion notification, read that run's `<out>/last.md` and check its exit status. Building three tasks this way took well under half the time of building them one by one (measured on Sol/earlier builders). Keep one session and one review set per task (so fixes resume the right session); only the dispatching is batched. Tasks that share files or depend on a predecessor's output stay strictly sequential. A task's verify can fail on a sibling's in-flight edits in the shared worktree; check the failing files against the task's Files before routing a failure to its fix round.

## Build dispatch

**Fresh builder session per task** avoids cross-task context pollution; `--resume` within a task preserves what the builder built and the review feedback. Build and fix sessions resume on the chosen builder; the plan review stays a fresh single turn.

Instruct Codex to implement and run the task's tests/verify, and **to delegate exploration and independent parts to its own sub-agents** (same-model fan-out — known to work) — Codex runs solo unless told to, which silently degrades the build. Name the split when the task's Files list implies one.

Also state that **the `workspace-write` sandbox has no network** — socket- or service-dependent checks fail with `EPERM`/`ECONNREFUSED`, and Codex should skip and list them rather than diagnose them (the orchestrator runs those outside the sandbox). Without that line Codex re-diagnoses the same environment failures every round. Add: if a package-manager wrapper (`pnpm`, `npm exec`) hangs or fails in the sandbox, call the binary in `node_modules/.bin` directly; and test runners that need sockets or a database are the orchestrator's, so Codex skips them (otherwise the same failures recur in every build).

When siblings build concurrently, state: **other tasks are editing this worktree right now; changes outside your Files are expected — ignore them, don't stop.** (Builds handed an orchestrator-only rule have stopped on sibling edits.)

**Pins are computed, never typed:** any hash, digest, checksum or integrity value the change needs must be produced by a command (`shasum -a 256 <file>`, the repo's pin script) and copied from its output, never written from memory or transcribed. Hand-typed SHA-256 pins have come out the wrong length or sent the builder into a repetition loop.

**Do NOT ask Codex to commit** — Codex only writes files; the orchestrator (Claude) owns all git operations. Under `workspace-write` Codex is typically blocked from writing the git index anyway. Workers do not inherit Claude's context. Also state that **the dispatch is unattended**: decide ambiguities itself, record each assumption in its final message, and never end the turn with a question — Codex may pause to ask when input could change the result, and nobody answers an unattended dispatch, so an asked question is a wasted run.

Launch with Bash `run_in_background: true`:

```bash
bash "${CLAUDE_PLUGIN_ROOT}/scripts/codex-run.sh" <BUILDER_FLAGS> --sandbox workspace-write \
  --cwd "<WORKTREE>" --brief "<RUN>/task-<N>/brief.md" --out "<RUN>/task-<N>/build"
```

After the completion notification, check the Bash exit status and read `<RUN>/task-<N>/build/last.md`. Record the returned `session=` value (also in `<out>/session-id`) as this task's `BUILD_SESSION` — all tweaks for THIS task resume it. Write the literal id into every `--resume`; shell variables do not survive between Bash calls, and the runner rejects an empty id. Terra and Sol stay at high effort; Astra uses the effort recorded for this dispatch in `<RUN>/efforts.md`.

## Fix dispatch

Use the kept findings in `<RUN>/task-<N>/fix-<k>.md`, instruct Codex to fix (write files only, no commit), and resume the SAME build session with Bash `run_in_background: true`:

```bash
bash "${CLAUDE_PLUGIN_ROOT}/scripts/codex-run.sh" <BUILDER_FLAGS> --sandbox workspace-write \
  --cwd "<WORKTREE>" --brief "<RUN>/task-<N>/fix-<k>.md" --out "<RUN>/task-<N>/fix-<k>" --resume "<BUILD_SESSION>"
```

After the completion notification, check the exit status, read `<RUN>/task-<N>/fix-<k>/last.md`, and return to Review. The orchestrator commits only once the task finally passes. Resuming preserves full context; fix rounds can still cost more than the build (measured on Sol/earlier builders).

## Review notes

Give `shared/reviewer.md` the builder's latest report = the latest run's `<out>/last.md` (`build/`, `fix-<k>/` or `replacement/`).

## Failure and recovery

An empty whole-task diff (`review-<k>.diff`) means the build changed nothing: treat it as a failed build, re-dispatch once, then use this skill's normal failure path.

- **Runner exit 4 (idle twice)** — the runner kills an attempt silent for 15 minutes and retries it once by itself (otherwise an outage can hang a run until someone notices); exit 4 means the retry hung too. Handle it like exit 3.
- **Runner exit 3 (no final message) is a failed dispatch**, not success. Inspect what landed on disk, then re-dispatch once with a new output directory (fresh session for builds; `--resume` the recorded session for fixes, including final fixes). If that retry fails or no resumable session id was returned, follow the `--resume` failure recovery below with the applicable task/final fix brief and current diff; use the final-round directory for final-fix replacement artifacts.
- **If `--resume` fails** (non-zero exit with a session error in `<out>/stderr.log`), check what already landed on disk first: an aborted dispatch has usually written its work before the transport error surfaced. Put the task spec plus current diff in `<RUN>/task-<N>/replacement.md`, then start a fresh builder run with Bash `run_in_background: true`:

  ```bash
  bash "${CLAUDE_PLUGIN_ROOT}/scripts/codex-run.sh" <BUILDER_FLAGS> --sandbox workspace-write \
    --cwd "<WORKTREE>" --brief "<RUN>/task-<N>/replacement.md" --out "<RUN>/task-<N>/replacement"
  ```

  After the completion notification, check its exit status, read `<RUN>/task-<N>/replacement/last.md`, and re-record its `session=` value (also in `<RUN>/task-<N>/replacement/session-id`) as `BUILD_SESSION` for later fixes. Never hand the implementation to a Claude subagent, which voids this skill's build/review split.

## Final fix

Use the same sandbox and unattended constraints as task builds. Append `task final-r<round>: <BUILDER_MODEL>` to `<RUN>/builders.md` first. Dispatch a fresh builder run (the run's chosen builder; an Astra builder uses `medium` per the effort policy) with Bash `run_in_background: true`:

```bash
bash "${CLAUDE_PLUGIN_ROOT}/scripts/codex-run.sh" <BUILDER_FLAGS> --sandbox workspace-write \
  --cwd "<WORKTREE>" --brief "<RUN>/final-r<round>/fix.md" --out "<RUN>/final-r<round>/fix"
```

Check its exit status and `last.md`, record its session id for dispatch recovery, and confirm each claimed fix in the target lines/diff. Then return to Completion for verification and commit.

## Stop and BLOCKED closure

Let Codex builds already in flight finish and leave them uncommitted. Kill the `caffeinate` pid if started. On BLOCKED, run the Run record (outcome `blocked`) and Run dashboard (optional) steps in `shared/finish-branch.md`.

## Report extras

Add `efforts=<low n / medium n / high n>` when `<BUILDER>` is Astra. `efforts` counts this run's builder dispatches, including fixes and retries, excluding reviewers.

## Watch-items

A "free" parallel lens was cut because it slowed the run and its latency assumption was never measured. The end-of-run gate exists because Highs have surfaced after every task passed. A separate Astra review has been the only late check to find Highs after the Claude final reviewers passed.

- **Watch-item: 6.1 Terra is unmeasured here and is no longer a question option.** `build`/`mech` → `gpt-6.1-terra`. No execute-skill run on Terra has been measured yet, and OpenAI says 6.1 Sol / Astra remain better for the hardest coding; record fix-round counts and tokens on the first run.
- **Watch-item: GPT-6.3 Astra as the default builder.** The effort policy was tested: on six replayed tasks `low`/`medium` took about a third less time than `high`, with no kept Critical or Important finding that `high` avoided. Hard tasks and fix rounds are still unmeasured. Record fix-round counts, tokens and wall time on the next multi-task runs.
- **Speed/token watch-item (Astra builder, GPT-6 Astra history).** GPT-6 Astra used far more tokens than Sol, driven by input replay on long threads. That came mostly from `xhigh`/`ultra`/`max` sessions, so it is not a medium-build profile. A resumed session's total grows with each fix round, and most of its input is cached. These are historical observations, not a measured speedup.
