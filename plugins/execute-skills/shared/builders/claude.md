# Claude builders for `execute`

Use `<BUILDER_FAMILY>` = `claude`. The key in `<RUN>/builder.txt` selects Tiered (`claude-tiered`) or Opus-first (`claude-opus-first`). The orchestrator tags each task. The tier picks the builder. No Codex or Gemini model builds in either mode.

## Preflight

**Calibration preflight (Tiered only).** Dispatch `Agent` with `subagent_type: "execute-skills-public:haiku-builder"` once, prompt "Reply with only the exact model ID stated in your system prompt." Use Haiku only if it answers `claude-haiku-5-5` or newer, and record its reported `subagent_tokens` as the run's baseline B (one turn, so it equals the request size). A missing agent type (plugin not reloaded), an older, empty, failed or unrecognized answer, or a correct answer with no usable `subagent_tokens` figure means the simple tier follows the standard row for the whole run (Sonnet builds, escalates to Opus after one failed review) and the user is told to reload the plugin or restart Claude Code on a current version. Never build on an outdated Haiku.

**Reviewer preflights.** When `<REVIEW_FAMILY>` is `claude`, run the Fable preflight in `${CLAUDE_PLUGIN_ROOT}/shared/adversarial-review.md` §1 once, before any build, including its model-version gate, `<RUN>/fable-preflight.txt` record and stop rule; Fable reviews every Opus-built task and the whole branch, so this fails fast before any build. When it is `gemini`, run the Gemini probe in `shared/reviewer.md` (Availability) before any plan review or build.

Resolve `<FINAL_REVIEWER>` for plan review from the chosen builder mode.

## Effort

Agent has no effort parameter; scope and length in the prompt are the lever for Claude builders and reviewers.

## Concurrency

Independent tasks (disjoint Files, no output dependency) build in parallel as several `Agent` calls in one message and are reviewed in one wave; the rest run sequentially. A task's verify can fail on a sibling's in-flight edits; check failing files against the task's Files before routing a failure to its fix round.

## Tiering and escalation

**Tier every task** and write `<RUN>/tiers.md` (one line each: tag, reason) before building, using the tags of the chosen builder mode.

Tiered:
- `simple` — small and self-contained: few Files, named exactly; no repo exploration beyond them; B + spec + files stays under ~80K tokens, the ~20K below Haiku's 100K price step is headroom for context growth across turns (tool outputs, verify output), and the rules text passed to the builder counts as part of the spec (its per-token price rises fivefold for the whole request once a prompt exceeds 100K tokens, verified against Anthropic's pricing page (https://platform.claude.com/docs/en/about-claude/pricing) on 2026-10-08, and agentic turns re-send the whole context). Mechanical work: renames, boilerplate, config, docs, test scaffolding. State the size reason in `tiers.md`. Anything that fails this gate is `standard`, including mechanical tasks too large for Haiku.
- `standard` — the default.
- `hard` — multistep, cross-cutting, concurrency, security, data migration.

Opus-first:
- `simple` — very simple, mechanical and self-contained: few Files, named exactly; no exploration required. Examples: renames, boilerplate, config, docs, test scaffolding. Anything that fails this gate is `standard`.
- `standard` — everything else; Opus is the default.

### Routing

Every builder is an `Agent` with a pinned `model` (or the pinned `haiku-builder` agent). The per-task reviewer is `<TASK_REVIEWER>` from `shared/reviewer.md`: with reviewer Codex, Astra reviews every task at medium effort and the whole branch at high; with reviewer Gemini, Neon reviews every task at high effort and the whole branch at xhigh; with reviewer Claude, Opus reviews Haiku- and Sonnet-built tasks and the collision rule gives Fable for every Opus-built task, including escalated ones.

In both modes, count failed reviews per task across all tiers. The third failed review marks the task **BLOCKED** whatever the tier and stops the whole loop. On each earlier failure, escalate one tier to a fresh builder or continue the current Opus builder.

Tiered:

| Tier | Builder | `builders.md` id | Escalation |
|---|---|---|---|
| simple | `subagent_type: "execute-skills-public:haiku-builder"` | Haiku id | Sonnet after ONE failed review |
| standard | `subagent_type: "general-purpose"`, `model: "sonnet"` | Sonnet id | Opus after ONE failed review |
| hard | `subagent_type: "general-purpose"`, `model: "opus"` | Opus id | Continue Opus |

Opus-first:

| Tier | Builder | `builders.md` id | Escalation |
|---|---|---|---|
| simple | `subagent_type: "general-purpose"`, `model: "sonnet"` | Sonnet id | Opus after ONE failed review |
| standard | `subagent_type: "general-purpose"`, `model: "opus"` | Opus id | Continue Opus |

The ids are listed under **Claude model ids** in `${CLAUDE_PLUGIN_ROOT}/shared/lineup.md`. Append `task <N>: <builders.md id>` to `<RUN>/builders.md` at every build and escalation, as `shared/reviewer.md` requires; the collision rule reads it, so a task escalated to Opus switches to its Opus-collision reviewer from the next review on.

## Build dispatch

One `Agent` per task, with the builder from Routing. Give it the full spec from `<RUN>/task-<N>/brief.md` in one turn. Every builder prompt (build, fix, escalation, final-fix) also carries the absolute `<WORKTREE>` path with "work only inside this directory" and "do not commit"; service-dependent checks run outside the sandbox, by the orchestrator, so builders skip and list them. Per builder:

- **Haiku:** `subagent_type: "execute-skills-public:haiku-builder"`. The agent drops CLAUDE.md, so write the applicable approved rules and the repo's `AGENTS.md` rules into the prompt as text, not IDs. Only the task spec, the exact files to open, and the decisions-log line when it applies.
- **Sonnet:** `Agent`, `model: "sonnet"`; runs at Claude Code's default effort; the prompt (scope, length) is the only lever, since the Agent tool has no effort parameter.
- **Opus:** `Agent`, `model: "opus"`. Add the subagent-damping line from `${CLAUDE_PLUGIN_ROOT}/OPUS5-PROMPTING.md` ("Delegate to a subagent only for large tasks that are genuinely independent and parallelizable… keep spawn counts low"); no verify/double-check lines.

Record the builder's agent id and save its final message to `<RUN>/task-<N>/report-<k>.md`; that file is the builder's latest report for `shared/reviewer.md`. `<k>` counts the task's reviews from 0 and keeps counting across escalations, so an escalation build never reuses an earlier round's files.

## Fix dispatch

**Escalation** starts a fresh `Agent` at the next tier with spec + current diff + kept findings + each failing verifyCommand, its stdout/stderr and exit status (even with no kept findings). Include the spec gaps and kept findings verbatim. Apply the same prompt rules as for a build.

**Fix rounds** at Opus continue that builder with `SendMessage`, carrying the kept findings and spec gaps verbatim plus each failing verifyCommand and its stdout/stderr and exit status (even with no kept findings). Save each report as in **Build dispatch**.

## Review notes

One override: the first review after an escalation uses the **full task-reviewer-prompt.md**, with a "Prior kept findings (context)" section appended after the filled template containing the prior kept findings: the fresh build needs a full review. It gets the whole-task `review-<k>.diff`, not the fix-only diff. Use `re-review-prompt.md` only for fix rounds of the same builder.

The kept findings and spec gaps go into the same-builder re-review `[FINDINGS]`, or become context for the full review after escalation.

An Opus or Fable per-task reviewer gets this coverage-first line appended to its `Agent` prompt only, not to the composed `review-<k>.md` file and not to the Gemini guard's spot-check: it reviews **coverage-first** — "Report every issue you find, including ones you are uncertain about or consider low-severity. Do not filter for importance or confidence at this stage — a separate verification step will do that. For each finding, include your confidence level and an estimated severity so a downstream filter can rank them." The orchestrator applies the threshold.

## Failure and recovery

**One retry per failed dispatch.** A builder `Agent` that dies, errors or returns only a partial message is a failed dispatch, and so is one that leaves an empty whole-task diff (`review-<k>.diff`) when the review step writes it (the build changed nothing; a fix round that changes nothing goes to re-review). This covers builds, escalations and fixes. Check what already landed on disk, then re-dispatch once as a fresh `Agent` with the same model, the failed dispatch's full brief (including any kept findings and each failing verifyCommand with its stdout/stderr and exit status) and the current diff. Record the new agent id and save its report as in **Build dispatch**; later fixes continue the new agent. If the retry fails in any of these ways, report the task **BLOCKED**; do not retry again or escalate. A failed dispatch does not count toward `reviews`.

For a final fix, retry the same way with the final-fix builder and `<RUN>/final-r<round>/fix.md`; a second failure blocks the run.

## Final fix

Fixes go to one builder for every file (cross-task fixes included): Sonnet under Tiered, Opus under Opus-first, with the same prompt rules; every final-fix prompt includes kept findings plus each failing verifyCommand, its stdout/stderr and exit status, even with no kept findings. Append `task final: <builders.md id>` to `<RUN>/builders.md` for that builder. Continue that builder with `SendMessage` for subsequent fixes. The final reviewer makes the last pass over everything the run wrote.

## Stop and BLOCKED closure

Follow the common `execute` closure, including the Trial log when any Gemini review was spot-checked.

## Report extras

Add `escalations=<n>` plus the builder mode, the review family and the tier mix (from the initial tiers).

## Watch-items

- No measured Haiku 5.5 coding run exists. On first runs record wall time, builder mode, review family, escalations per tier, fix rounds, and Haiku request size per task.
