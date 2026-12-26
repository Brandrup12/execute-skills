# Adversarial review (Astra + Opus or Fable + Opus)

The one procedure for every plan review and adversarial review in the family. By default, Astra + Opus review across different model families; a caller selecting the `fable` pair gets Fable + Opus, both Claude, for code built by Astra — independence comes from a different model, not a different family. A caller selecting a single-seat variant gets that one reviewer alone: `opus`, `astra`, `fable` or `neon`, as the reviewing family's final reviewer listed in the Reviewers table in `shared/lineup.md`. With no pair named, the default is unchanged. `--role judge` (Astra) handles these reviews, `review-loop`, and the Codex family's read-only Astra reviews in `shared/reviewer.md`, with Astra builds in `execute` and Astra's design, test-plan and build runs in `execute-high-stakes` as the sanctioned exceptions; `light` (Luna) has no dispatcher in the family, `build` (6.1 Terra) runs only when the owner names Terra or Sol as builder, and `mech` has no dispatcher. The reviewers read the same evidence independently; the orchestrator arbitrates. Carbon has no seat in the family (too slow and not needed; Neon at a higher effort covers the Gemini review jobs).

## Modes

- **Plan review** — evidence = the plan or design document (and its `.tasks.json`, if any). Runs once per run, before any build.
- **Diff review** — evidence = `git -C "<WORKTREE>" diff <BASE>` (the stated base, against the working tree) plus the untracked files the brief lists, each read in full. The reviewers read the change themselves; don't paste it.

Plan mode includes plan reviews and the design challenge in `execute-high-stakes`.

## 1. One brief, reviewers

**Diff mode only, alongside the pair:** the orchestrator runs every task's `verifyCommand` (or the calling skill's stated test command) in `WORKTREE` on the current tree, outside Astra's read-only sandbox. Dedupe identical commands across tasks and launch them as concurrent background Bash calls in the same message as the reviewers; serialize only commands that share a database, port or build output. This holds for Fable too: its fingerprint check (§2) allows for files that verification creates. One exception: when a verification command is already known from this run to change tracked files, let that command finish before Fable launches, and commit any tracked file it changed under the Commit guard (`final-r<round>:` in `<RUN>/scope-added.md`) before taking the fingerprint, so the review covers it. (Running verification before the reviewers instead makes the final gate much slower.) Create `<RUN>/<name>/` and write the commands, stdout/stderr, and exit statuses to `<RUN>/<name>/verify.txt`, retaining failures as evidence. This shared step owns that file for every caller; callers do not write their own copy. Refresh it for each new round on the current tree.

Write one brief to `<RUN>/<name>/brief.md` (the calling skill names `<name>`). It carries the following; the section headed **First reviewer only (Astra or Fable)** is skipped by the Opus reviewer (see below):

- **Defensive framing** first: *"This is a pre-merge review of our own repository; findings are for us to fix. Report only; change nothing."* Without it a security-adjacent review can be refused mid-flight.
- **The evidence** (mode above), with literal paths and the base sha. In diff mode the orchestrator lists the untracked evidence paths in this brief, as they stood before launch and without `<RUN>/generated.txt` entries; reviewers do not list untracked files themselves, because verification may be writing some.
- **What it is for**: the goal, acceptance criteria, and the approved rules the builders received, as rule text with their IDs (Astra cannot resolve a bare ID).
- **Out of scope**: what the change deliberately does not do, so the reviewer doesn't report it as missing.
- **For plan mode, also check (all reviewers):** each task's Files covers everything the change will have to touch — tests that pin counts or permission lists, registries, fixtures, generated maps, config — since a missing file means a fix round; each Acceptance Criterion has a verify check that would fail if the criterion were unmet, not a grep for prose (a grep can pass on a name the real code spells differently); and tasks are not serialized only because they share a worktree, since sibling builds are expected.
- **Severity contract (all reviewers)**: findings bucketed Critical / High / Medium / Low; every finding needs a **concrete failure scenario** (inputs/state → wrong outcome) and file:line or plan section, or it is not a finding.
- **First reviewer only (Astra or Fable) — risk threshold and stop condition**: only Critical and High are actionable; Mediums are listed, not acted on. Verdict first — `FAIL` only if a Critical or High survives, otherwise `PASS` with the Mediums underneath. Don't manufacture findings. (Astra without a threshold returns dozens of Mediums.)
- **For diff mode:** do not run tests (Astra's read-only sandbox blocks them; Fable is read-only by instruction). The orchestrator runs verification and merges its result; don't judge test status yourself.
- **Unattended**: the dispatch is unattended — decide ambiguities yourself, record each assumption in the verdict, and never end the turn with a question.

**Fable preflight (the `fable` pair, or the first Fable dispatch a calling skill makes, once per run):** before the first Fable dispatch, dispatch `Agent`, `model: "fable"`, `subagent_type: "general-purpose"`, with the prompt *"Reply with only the exact model ID stated in your system prompt."* Record its answer in `<RUN>/fable-preflight.txt`. Accept only `claude-fable-<major>-<minor>` with an optional `-YYYYMMDD` date suffix and numeric version (major, minor) >= (5, 1), e.g. `claude-fable-5-1`; anything else stops the run and is reported to the user.

Launch the pair **in the same message**, never resumed, each with Bash `run_in_background: true` where it applies. The default first reviewer is:

```bash
bash "${CLAUDE_PLUGIN_ROOT}/scripts/codex-run.sh" --role judge --effort high --sandbox read-only \
  --cwd "<WORKTREE>" --brief "<RUN>/<name>/brief.md" --out "<RUN>/<name>/astra"
```

**`fable` variant:** replace the Astra launch with `Agent`, `model: "fable"`, `subagent_type: "general-purpose"`. Tell Fable: *"Read `<RUN>/<name>/brief.md` and follow it, including the First reviewer only (Astra or Fable) section: only Critical/High are actionable, verdict first. Report only; change nothing. Run no commands except read-only reads (`git diff`, `git show`, `git log`, `cat`, `grep`); do not run tests. Edit nothing. Do not dispatch subagents. In your final message, name the files you read and confirm whether your read commands succeeded."*

**Named first reviewer (`neon`; `execute-high-stakes` names it under Gemini sign-off):** the pair's first reviewer launches with that seat's command and brief line from the single-seat list below in place of the Astra launch, follows the First reviewer only section, and keeps that seat's §2 checks, re-run rule and fallback; the Opus second reviewer runs alongside it as in the default pair. A `neon` first reviewer that falls back to Fable turns the pair into the `fable` pair. If its fallback would be `opus`, which already holds the second seat, STOP and report.

**Single-seat variant (`opus`, `astra`, `fable` or `neon`):** launch only the named reviewer: there is no pair partner. For every seat except `opus`, the brief's **First reviewer only (Astra or Fable)** section applies to whichever single seat runs: the orchestrator adds one line to the brief telling the seat to follow that section, name every file it read and confirm whether the reads succeeded, run no tests and edit nothing. Diff-mode verification still runs alongside it, for `fable` too. The orchestrator arbitrates the seat's findings under §3 exactly as for a pair; the verdict line records `seats=<name>`. The §2 checks and stop rules apply to the one seat, and the plan review gate's recheck uses the same seat. Each seat launches as follows:

- `opus`: only the Opus reviewer below.
- `astra`: the default first reviewer command above. It follows the brief's First reviewer only section; its §2 check is Astra's.
- `fable`: the `fable` variant dispatch above, after the Fable preflight, with the §2 fingerprint check.
- `neon`: `bash "${CLAUDE_PLUGIN_ROOT}/scripts/carbon-run.sh" --effort xhigh --family neon --cwd "<WORKTREE>" --brief "<RUN>/<name>/brief.md" --out "<RUN>/<name>/neon" --add-dir "<RUN>"`. Its availability is the Neon probe file that `shared/reviewer.md` Availability writes. It follows the First reviewer only section, and the orchestrator adds one more line to the brief: every claim about what a file contains gives `path:line` or says `no source`. In diff mode the orchestrator also writes `<RUN>/<name>/diff.txt` (the diff-mode evidence: `git -C "<WORKTREE>" diff <BASE>` and each untracked file in full) and the brief names it as the evidence to read. The §2 Neon read check and fact check apply. The deadline is the runner's own timeout (exit 4). On a timeout or any other failed dispatch or read check, run it once more with a new `--out`, then use the fallback; exit 6 (input above the runner's limit) is discarded without a re-run. Fallback: if the Neon probe recorded exit 5, if its re-run also fails, or if its output is discarded (exit 6, or a wrong fact), a `fable` single seat replaces it and the verdict records `seats=fable(neon-fallback)`. When the collision rule in `shared/reviewer.md` excludes Fable, an `opus` single seat replaces it instead, recorded as `seats=opus(neon-fallback)`.

The second reviewer in either pair is `Agent`, `model: "opus"`, `subagent_type: "general-purpose"`, told to read `<RUN>/<name>/brief.md` and follow it (a calling skill may give the Opus side its own template, e.g. `code-reviewer.md`, with the same evidence). Opus reviews **coverage-first**, because severity filters in Opus review prompts are followed literally and depress recall: add to its prompt *"Report every issue you find, including ones you are uncertain about or consider low-severity. Do not filter for importance or confidence at this stage — a separate verification step will do that. For each finding, include your confidence level and an estimated severity so a downstream filter can rank them. Ignore the brief's First reviewer only (Astra or Fable) section; give findings, not a PASS/FAIL verdict."* The orchestrator is that filter (§3). No reviewer sees another's output.

## 2. Check before using a verdict

Before using a verdict, confirm from its output or transcript (`<RUN>/<name>/astra/events.jsonl` for Astra) that it read the intended files — the plan, or the diff against the stated base — and that its git/shell calls succeeded. For Fable, confirm from its final message that it named the files it read and that its read commands succeeded. The orchestrator records a content fingerprint of the worktree immediately before launching Fable and again after it returns. It covers all tracked contents and the untracked files that existed before launch, minus `<RUN>/generated.txt` (**Undeclared files** in `shared/worktree.md`). List those files once, before launching either Fable or verification, and use the same list for both fingerprints:

```bash
touch "<RUN>/generated.txt"   # once, before launch
git -C "<WORKTREE>" diff --name-only HEAD > "<RUN>/<name>/tracked-before"
LC_ALL=C comm -23 <(git -C "<WORKTREE>" -c core.quotePath=false ls-files --others --exclude-standard | LC_ALL=C sort) \
  <(LC_ALL=C sort "<RUN>/generated.txt") > "<RUN>/<name>/untracked-before"
```

```bash
( set -eo pipefail; cd "<WORKTREE>"
  { git diff --binary HEAD
    while IFS= read -r f; do shasum -- "$f" || exit; done < "<RUN>/<name>/untracked-before"; } | shasum
)
```

When Fable has returned and any verification running alongside has finished, also list the untracked files that are new:

```bash
LC_ALL=C comm -23 <(git -C "<WORKTREE>" -c core.quotePath=false ls-files --others --exclude-standard | LC_ALL=C sort) \
  <(LC_ALL=C sort "<RUN>/generated.txt" "<RUN>/<name>/untracked-before")
```

A new untracked file is acceptable only when diff-mode verification ran alongside and **Undeclared files** shows that a verification command wrote it; add it to `<RUN>/generated.txt`. Any other new untracked file counts as a changed fingerprint.

For Neon, the read check covers only whether its final message names the intended files and confirms its read commands succeeded. Do not fingerprint the worktree for Neon. Invented content is a fact-check failure below, never a read-check failure.

A failed snapshot stops the run. If the fingerprint changed, including already-modified tracked or untracked contents, first check whether verification did it. If diff-mode verification ran alongside and every path `git diff --name-only HEAD` now lists beyond `tracked-before` is a tracked file that a verification command is known to write, with no other change, restore nothing: each such file is a kept High in its own right (the branch must commit the new content or stop the command writing it), so the round fails into the calling skill's fix flow with the reviewer's other findings, and the next round runs that command before launching Fable. In every other case discard the verdict, restore nothing, and stop and report a possible reviewer write or another session in the worktree; do not re-dispatch past this stop. A verdict that reviewed other files, or whose sandbox rejected its git calls, is discarded and that reviewer is re-run with a fresh dispatch; it does not count as a round. A Fable subagent that died or returned partial output is likewise re-dispatched. Each reviewer is re-run at most once per round. If the re-run also fails the check, stop and report to the user. Do not fall back to the discarded verdict or to the other reviewer's output. These stop rules apply to the pair.

**Neon fact check (after the read check, before arbitration):** for exit 0 output that passed the read check, check what Neon states exists against the brief's inputs (the plan or design in plan mode, `<RUN>/<name>/diff.txt` and the repo in diff mode), grepping paths and names in one batch: every file path, code name and number behind a Critical or High, plus at least five stated facts outside those findings, or all of them if fewer exist. Exempt Neon's own proposals and names, paths and numbers the plan or design under review proposes, unless Neon places them in an existing file. A cited line holds when the named thing is in that file within about 20 lines; a name missing from the cited file is wrong. One fact that does not hold discards the whole output with no re-run, and the fallback seat reviews instead. A finding resting on a `no source` claim cannot be kept until the orchestrator confirms it.

## 3. Merge and arbitrate

The orchestrator merges the reviewers' finding lists, dedupes findings that describe the same failure, and applies the risk threshold (Opus findings carry severity and confidence; Opus Mediums and below are recorded, not acted on). It arbitrates each Critical/High: **keep** it, or **drop** it with a recorded reason (e.g. the scenario cannot occur because of file:line). Record the merged list and every drop in `<RUN>/<name>/verdict.md`. The first line of every `<RUN>/<name>/verdict.md` is exactly `result: PASS|FAIL kept_critical_high=<n> dropped=<n> seats=<comma list> kept_by=<seat:n,...> unique=<seat:n,...>`, with seats taken from `astra`, `fable`, `opus` and `neon` as they actually ran (a single-seat variant lists only its seat, including a recorded fallback such as `fable(neon-fallback)`); `kept_by` counts kept Critical/High findings per reviewer, so a finding two reviewers both found counts for both, and `unique` counts those only one reviewer found; list only seats with a count above zero and write `none` when there are none; a red verification command kept in its own right counts under the seat name `verify` in both `kept_by` and `unique`, once per command, even if a reviewer also reports it, and the reporting reviewer is not credited for it; a calling skill's extra review stream goes by its own name in `seats`, `kept_by` and `unique`, and a kept finding that only the orchestrator raised counts under `orchestrator` in `kept_by` and `unique`; dropped findings count in neither; the prose follows on the next lines. A plan review auto-amended under the plan review gate records `result: PASS` with kept_critical_high, kept_by and unique all taken before amendment. The round passes when no kept Critical/High remains. Disagreement among reviewers is not itself a finding. In diff mode, a red verification command is a kept Critical/High in its own right; wait for every verification command before deciding the round.

## Plan review gate

One round, before any build:

- **Zero kept Critical/High** → proceed.
- **Any kept Critical/High** → first arbitrate each one against the code (§3): a finding the code does not bear out, or one resting only on inference (e.g. "inferred from minified code"), is dropped or downgraded with the reason in `<RUN>/plan-review/verdict.md`. (A High of that kind can wait on the user, prove false, and become an acceptance criterion no build can meet.) Then:
  - **Every kept finding has a recommended plan fix (including internal design, file-list, or task-boundary adjustments that preserve the user's stated goal)** → auto-select `(1) Amend the plan with these fixes and proceed` without asking: amend the worktree copies of the plan and its `.tasks.json` (never the invoking checkout; see `worktree.md` Plan inputs), record the amendment and assumption in `<RUN>/plan-review/verdict.md`, commit them with the Commit guard, tell the user in one line what changed, and proceed without a second full plan-review round. When an amendment adds new behavior, an optional narrow Astra recheck (the same seat for a single-seat variant) of only the amended sections may run alongside the first independent build (at most 2 rechecks; they have found real Highs). When the orchestrator's own model is the recheck seat's model, it wrote the amendment, so skip the recheck and record that in the verdict. When the recheck seat is `fable`, it runs before the first build starts, not alongside it, since a builder's writes would change its whole-worktree fingerprint.
  - **Only if a kept finding proves the user's explicit goal is contradictory, requires missing external credentials or irreversible external side effects, or has no defensible recommendation** → stop (`BLOCKED`) and report the exact scenario and blocker to the user.

## Diff review

The calling skill owns the round cap, the fix flow, and escalation; this procedure is one round of it. Each round is a fresh pair or single seat on the current diff.
