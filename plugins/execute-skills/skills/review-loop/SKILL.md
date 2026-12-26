---
name: review-loop
description: Run a bounded review loop on a diff with an independent Codex reviewer. Claude fixes Critical/High findings. Codex checks the diff in a fresh, read-only turn each round until PASS, with a 3-round cap. Invoke for "review this with Codex", "run review loops on this branch/commit", or after a build for independent sign-off. Review only. Codex reads, Claude owns fixes and git.
---

# review-loop

A review loop, not a build loop. Astra reviews a diff read-only; Claude fixes;
Astra re-verifies its own findings in a fresh single-turn dispatch. Bounded at 3 rounds.

**Announce at start:** "Using review-loop — Astra reviews read-only, I fix, it re-verifies in a fresh turn, max 3 rounds."

## Why the shape is fixed

- **Fresh turn for every review.** Each review uses a fresh single-turn Astra dispatch. A fresh turn costs one spec read; a replied-into review thread re-sends every prior round on every turn.
- **Severity threshold + concrete failure scenario per finding.** Without it the reviewer finds one more Medium every round; runs have lost whole rounds to this.
- **Re-verify is scoped to "your findings + what the fix broke."** Never "review it again" — that restarts from zero.
- **Cap at 3.** A third fix round on the same diff means the approach is wrong; Astra at `xhigh` will keep finding true things about a bad design. Stop and report.
- **Read-only, always.** Mixing build and review in one thread makes the reviewer grade its own work. Fixes are Claude's.

## Setup

1. From the repo root, run `pwd -P` and `mktemp -d`, and use the printed paths literally as `<REPO>` and `<RUN>` in every later step — shell variables do not survive between Bash calls. Record `git branch --show-current` as `<BRANCH>` at setup. The runner resolves the judge model.
2. Establish `BASE..HEAD` and the path filter. Confirm the working tree is committed — the reviewer reads git, not the editor.
3. Read `${CLAUDE_PLUGIN_ROOT}/GPT56-PROMPTING.md` if not already loaded this session (lean brief, destination over route, state each instruction once).

Keep the brief plus attached material under ~200K tokens because the 272K surcharge reprices the whole request; split a larger review into two dispatches by area.

**If a run reports "requires a newer version of Codex":** upgrade the Codex CLI with `npm install -g @openai/codex@<version>` (choose a supported version ≥ 0.156), then rerun the fresh round.

## Round 1 — opening review (fresh thread)

Save the prompt below as `<RUN>/round-1.md`, then launch this Bash call with `run_in_background: true`. The runner pins the judge model, effort, sandbox, and cwd. Record the findings from `<RUN>/round-1/last.md` when the task completes.

```bash
bash "${CLAUDE_PLUGIN_ROOT}/scripts/codex-run.sh" --role judge --effort xhigh --sandbox read-only \
  --cwd "<REPO>" --brief "<RUN>/round-1.md" --out "<RUN>/round-1"
```

```
This is a pre-merge review of our own repository; findings are for us to fix.
Depth code review. Report only; change nothing.

Scope: `git diff <BASE>..<HEAD> -- <paths>`. Read the full files the diff
touches, not just hunks.

What the change is for: <2–4 sentences: the system, the rule being
implemented, what the owner decided. Name anything regulatory, money, or
customer-facing that raises the stakes.>

Review for, in this order:
1. <The property that would be worst to get wrong — e.g. equivalence with
   the code it replaced, including NULL/empty/missing cases.>
2. <Completeness — trace every path that can reach <the effect>, and name
   any that still can.>
3. <Regressions — callers whose behaviour changes; tests that now pass for
   the wrong reason; brittle assumptions.>
4. Anything else Critical or High.

Severity threshold: only Critical and High are actionable. For each finding
give file:line, a concrete failure scenario (specific input/state -> specific
wrong outcome), and the minimal fix. List Medium/Low in one short section at
the end without scenarios. If nothing is above the threshold, say so plainly
— do not manufacture findings.

Verification you may run (read-only): <tsc / test commands>. The sandbox has
no network; skip anything that needs a socket and say so.

Lead with the verdict, then findings most severe first.
```

Fill the four numbered lenses from the actual change — they are the review. A generic "look for bugs" lens produces a generic review.

**Background completion:** a task ID is not a review result. Wait for the task notification and read `last.md`; do not re-dispatch.

## Between rounds — Claude fixes

- Verify each Critical/High against the code before fixing. The reviewer is usually right; confirm anyway, and say which you checked.
- A finding that is a **policy question** (which groups, which threshold, allowlist vs blacklist) goes to the user via `AskUserQuestion` before any code moves. Do not decide policy to make a reviewer happy.
- For every prior finding, record one status: **FIXED** with what changed, **DISPUTED** with the reason, or **DEFERRED** with the reason.
- Before each commit (including the decision table below), check `git -C "<REPO>" branch --show-current` still equals `<BRANCH>`; on mismatch stop, commit nothing, and tell the user another session may be in the worktree. Fix, run the tests the brief named plus the suites that cover the touched files, check the branch, then commit. Do not amend — the next review cites a sha.

## Round 2 / 3 — re-verify (fresh single-turn dispatch)

Save the prompt below as `<RUN>/round-2.md` or `<RUN>/round-3.md`, then launch a fresh Bash call with `run_in_background: true`, with `<R>` = 2 or 3. Do not resume the previous thread.

```bash
bash "${CLAUDE_PLUGIN_ROOT}/scripts/codex-run.sh" --role judge --effort xhigh --sandbox read-only \
  --cwd "<REPO>" --brief "<RUN>/round-<R>.md" --out "<RUN>/round-<R>"
```

```
This is a pre-merge review of our own repository; findings are for us to fix.
Depth code review. Report only; change nothing.

What the change is for, and the review lenses, verbatim from Round 1:
<paste Round 1's "What the change is for" and its numbered lenses>

Scope: `git diff <BASE>..<HEAD> -- <paths>`. Read the full files the diff
touches, not just hunks.

Previous round's findings and status:
1. <finding verbatim> — FIXED: <what changed and commit sha>
2. <finding verbatim> — DISPUTED: <reason>
3. <finding verbatim> — DEFERRED: <reason>

Re-verify every prior finding against the current code:

- For each: FIXED (say what you checked), STILL OPEN (same file:line +
  scenario), or PARTIALLY FIXED (what remains). For a finding we marked
  DISPUTED or DEFERRED: ACCEPTED (our reason holds) or STILL OPEN (say
  why the reason fails).
- Then review the fix commits for any NEW Critical/High finding — concrete
  scenario, same bar as Round 1.

Verdict first: PASS if every finding is FIXED or ACCEPTED and nothing new is
above the threshold; otherwise FAIL with the open list. Run <tests> read-only.
```

## Decision table

| Round | Outcome | Action |
|---|---|---|
| 1 | no findings above threshold | done — report the verdict verbatim |
| 1 | findings | fix, commit, fresh review (round 2) |
| 2 | PASS | done |
| 2 | FAIL | fix, commit, fresh review (round 3) |
| 3 | PASS | done |
| 3 | FAIL | **stop.** Report the open findings and say the design, not the diff, needs revisiting |

## Report to the user

Verdict first, in the reviewer's words. Then per finding: what it was, what changed, how it was verified. Then anything the reviewer confirmed as *not* a problem (equivalence, brittle-but-loud tests) — that is evidence too. Then the Medium/Low list, untouched, so the user can pick from it.

## Not for

- **Building.** Use `execute` / `execute-high-stakes`.
- **Breadth across unrelated concerns.** One thread, one diff, one brief. Unrelated concerns → parallel threads, each with its own loop and cap.
- **Design review of a plan doc.** This reviews a diff against git; give it code.

## Notes

- **Every dispatch carries the rules as text.** Every worker brief or prompt this skill sends (build, fix, final fix, replacement or restart, review and re-review, plan review, challenge, verdict, audit, lens and implementer, including child briefs) includes an "Approved rules" section with each applicable `~/.claude/LEARNINGS.md` rule's ID and wording and the repo's `AGENTS.md` rules, plus the plan's Global Constraints when a plan exists. A scoped re-review that has no `[GLOBAL_CONSTRAINTS]` slot gets both appended after the filled template. Only a resumed session that already received them may omit them; a Codex worker cannot resolve a bare rule ID.
- When the user names a model or effort for a run, pass it as `--model`/`--effort` on this run's dispatches only; never edit `resolve-model.sh`, skill text, or defaults unless the user asks to make it permanent (1.13.0 made a one-task request permanent; reverted in 1.13.1).
