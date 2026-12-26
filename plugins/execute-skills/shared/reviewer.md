# Reviewer (per-task, plan and final reviews for the plan executors)

The one procedure for who reviews an executor's work and how. Another model reviews the executor's work at each phase, and the owner picks the reviewing family at setup. The calling skill owns the build, the fix flow, the review cap and git; this file owns the reviewer choice, the per-task review dispatch and its checks, and points plan and final reviews at `shared/adversarial-review.md`. Paths and IDs in commands are literal placeholders; shell variables do not survive between Bash calls.

The calling skill passes `<BUILDER_FAMILY>` (`codex`, `claude` or `gemini`, the family of the run's builder), records every model that builds or fixes a task (fallbacks included) in `<RUN>/builders.md`, one line per build, `task <N>: <model id>`, with a further `task <N>: <model id>` line appended whenever a fix round runs on a different builder model, and names `<RUN>`, `<WORKTREE>`, the task number `<N>`, the task's Files and the builder's latest report.

## Reviewer question

If `<RUN>/reviewer.md` exists, reuse its `review_family:` line. Otherwise ask with header `Reviewer`. When `execute` asks before the builder is known, ask second in the same `AskUserQuestion` call as Builder, listing `Claude (Recommended)`, `Gemini`, `Codex` in that order.

When the builder is already known, ask only the missing question. Offer all three options, except that `Gemini` is left out when the run's chosen builder is Neon (a different model always reviews), and `Codex` is left out when it is Astra (Astra holds every Codex review seat). List the recommended option first, marked `(Recommended)`: `Claude` when `<BUILDER_FAMILY>` is `codex` or `gemini`, `Codex` when it is `claude`. The other two follow in the order Gemini, Codex, Claude.

- `Gemini`: Pick this for a third vendor's view when you can spare Claude quota for a second check. Neon reviews each task at high effort and the whole branch at xhigh. If Neon builds the run, Claude reviews instead. Spends Gemini quota; Opus double-checks each Gemini review, adding a few minutes per task, until the owner removes that trial guard (recommended once the last ten logged runs are clean).
- `Codex`: Astra reviews each task at medium effort and the whole branch at high. Worth it on hard or high-risk plans that Gemini or Claude builds. If Astra builds the run, Claude reviews instead. Each review takes several minutes.
- `Claude`: Enough for most plans. If Claude also builds, `Codex` is the more independent check. Opus reviews each task, Fable reviews the whole branch. Spends Claude quota.

Every Builder and Reviewer option description says when the lighter choice is enough and carries no speed label (earlier speed ranks were unmeasured and told the owner nothing). Descriptions argue quality and Gemini or Claude subscription quota, never API price or Codex quota.

After both answers, Gemini review is open to every builder except Neon, and Codex review to every builder except Astra. With Neon, change a `Gemini` answer or an existing `review_family: gemini` to `review_family: claude`; with Astra, do the same for `Codex` and `review_family: codex`. Tell the owner in one line. Every other explicit answer stands. Record `review_family: gemini|codex|claude` in `<RUN>/reviewer.md`; this is `<REVIEW_FAMILY>`. If the question is unavailable, errors, or the run is unattended, record the family recommended for the recorded builder family (`codex` for a Claude builder, otherwise `claude`) as the bare `review_family:` value and `(default, unattended)` on its own line.

## Matrix and collision rule

Use the **Reviewers** table in `${CLAUDE_PLUGIN_ROOT}/shared/lineup.md` for the per-task and final seats.

A model never reviews its own work. `<TASK_REVIEWER>` for task `<N>` is the family's per-task model, unless that model built or fixed the task (per `<RUN>/builders.md`), in which case it is the family's final-review model. `<FINAL_REVIEWER>` for the run is the family's final-review model, unless that model built or fixed any task in the run, in which case it is the family's per-task model. So an Opus-built task under `claude` is reviewed by Fable. The `gemini` and `codex` families have one model each, and a different effort is not a different reviewer: when Neon built or fixed the work under review, Fable takes that seat (the Fable reviewer below, or the `fable` single seat), or Opus when Fable also has a line for it. The same holds under `codex` when Astra built or fixed the work under review; tell the owner in one line. The rule applies to the model that actually reviews, after the availability fallback below: when Fable replaces a Gemini or Codex seat and Fable built the work, Opus reviews it instead. For the plan review, before any task is built, resolve `<FINAL_REVIEWER>` from the run's chosen builder model; resolve it again from `<RUN>/builders.md` before the final review.

Every line in `<RUN>/builders.md` counts for `<FINAL_REVIEWER>`, including non-task lines such as `task security:`, `task final:` and `task final-r<round>:`; a `task <N>:` line also counts for that task's `<TASK_REVIEWER>`. When the orchestrator edits a reviewed file itself, it appends a line in the same form naming its own model id (`task <N>:` for a task's Files, `task final:` or `task final-r<round>:` during the final gate). This holds for every review seat in a run, including the Fable fallback seat, the Gemini guard's spot-check and a calling skill's security pass: none goes to a model with a line for the work under review. When both Fable and Opus are excluded for a `claude` seat or for a seat Fable takes under `gemini` or `codex`, STOP before that review and report to the owner which models authored what, from `<RUN>/builders.md`; never fall back to another family silently.

## Availability

- **Gemini.** Only when `<REVIEW_FAMILY>` is `gemini`: before plan review, probe Neon at the final review's effort, with a Bash timeout of at least 400 seconds, writing `<RUN>/neon-probe.txt`. If the file already exists, reuse it only if its last line matches `exit=<n>` with a decimal integer; otherwise treat it as exit 5 and do not re-probe.

  ```bash
  bash "${CLAUDE_PLUGIN_ROOT}/scripts/carbon-run.sh" --probe --effort xhigh --family neon > "<RUN>/neon-probe.txt" 2>&1; echo "exit=$?" >> "<RUN>/neon-probe.txt"
  ```

  Exit 5 (unavailable): every Gemini seat falls back to Fable for the whole run; tell the owner in one line. Any other non-zero exit stops the run before plan review; report it.
- **Codex.** A failed dispatch (non-zero exit, or a failed verdict check below) is retried once with a fresh `--out`; if the retry also fails, STOP and report. Never switch the run to another family silently.
- **Claude.** If an Opus or Fable reviewer dies or returns partial output (API error, early termination), re-dispatch it immediately — don't investigate the corpse or read the diff yourself first. Diagnosing first takes far longer than just redoing it. If the re-dispatch also fails its read check, STOP and report BLOCKED.

## Per-task review dispatch

All per-task reviewers are read-only and receive the same composed prompt. `<k>` is 0 for the build round and the fix round number after that.

**Compose the prompt.** The review is of uncommitted work, so the template's `BASE..HEAD` range is empty; hand the reviewer a diff file instead. First write it in one Bash call (paths literal; `<Files>` is the task's declared list plus its paths in `<RUN>/scope-added.md`; untracked new files are included, sibling tasks' edits are not):

```bash
W="<WORKTREE>"; P="<RUN>/task-<N>/review-<k>.diff"   # <k> = 0 for the build round
[ "$(git -C "$W" rev-parse --is-inside-work-tree 2>/dev/null)" = true ] || { echo "ABORT: $W is not a git work tree, refusing to write an empty diff" >&2; exit 1; }
{ git -C "$W" diff --stat HEAD -- <Files>; git -C "$W" diff HEAD -- <Files>
  git -C "$W" ls-files --others --exclude-standard -- <Files> | while read -r f; do git -C "$W" diff --no-index -- /dev/null "$f" || true; done; } > "$P"
[ -s "$P" ] || { echo "ABORT: empty diff for the task's Files" >&2; exit 1; }
```

In the same step record what this review saw, so the next one can show only the fix. A temporary index turns the task's Files into a git tree and leaves the real index alone. On a fix round it also writes the fix-only diff:

```bash
W="<WORKTREE>"; D="<RUN>/task-<N>"; k=<k>
tree=$( set -o pipefail; export GIT_INDEX_FILE="$D/index-$k"; rm -f "$GIT_INDEX_FILE"
  git -C "$W" read-tree HEAD &&
  { git -C "$W" diff -z --name-only HEAD -- <Files> && git -C "$W" ls-files -z --others --exclude-standard -- <Files>; } |
    git -C "$W" update-index -z --add --remove --stdin && git -C "$W" write-tree )
[ -n "$tree" ] || { echo "ABORT: could not record the reviewed state" >&2; exit 1; }
rm -f "$D/index-$k"; echo "$tree" > "$D/tree-$k"
if [ "$k" -gt 0 ]; then
  prev=$(cat "$D/tree-$((k-1))") || exit 1
  git -C "$W" diff --stat -p "$prev" "$tree" -- <Files> > "$D/review-$k-fix.diff" || exit 1
  [ -s "$D/review-$k-fix.diff" ] || echo "This fix round changed no file." > "$D/review-$k-fix.diff"
fi
```

An empty whole-task diff (`review-<k>.diff`) is a failed build dispatch, handled by the calling skill's build fallback; it does not count as a review. An empty fix-only diff is not a failure: the re-review still runs, on the builder's report and the current code.

For the first review use `${CLAUDE_PLUGIN_ROOT}/shared/prompts/task-reviewer-prompt.md`, filling every placeholder: `[MODEL]` = `<TASK_REVIEWER>`; `[BRIEF_FILE]` = `<RUN>/task-<N>/brief.md`; `[GLOBAL_CONSTRAINTS]` = the plan's Global Constraints (none if the plan has none); `[REPORT_FILE]` = the builder's latest report, as the calling skill names it; `[BASE_SHA]` = `HEAD`; `[HEAD_SHA]` = `working tree (uncommitted)`; `[DIFF_FILE]` = `<RUN>/task-<N>/review-<k>.diff`, the whole-task diff, whenever this full template is used, including after an escalation. From the second review on (after a fix round), use the scoped `${CLAUDE_PLUGIN_ROOT}/shared/prompts/re-review-prompt.md` instead: `[FINDINGS]` = the previous round's kept findings (spec gaps and Critical/Important quality findings, Critical/High for a Codex reviewer; the rest are recorded, not sent), including any quality findings held back by a failed spec verdict; `[FIX_BASE_SHA]` = the id in `<RUN>/task-<N>/tree-<k-1>`; `[HEAD_SHA]` = the id in `tree-<k>`; `[DIFF_FILE]` = `<RUN>/task-<N>/review-<k>-fix.diff`; the other placeholders as above. It verifies the prior findings and the fix rather than re-reviewing from zero, so it gets the fix-only diff, not the whole task's; it opens the current files in the worktree for a finding the fix did not touch.

Write the filled prompt, the brief's Approved rules (rule text with IDs), the plan's Global Constraints, and the full content of `[DIFF_FILE]` to `<RUN>/task-<N>/review-<k>.md`, with the instruction to report only and edit nothing, and to end with a `Reads:` section that lists every file it read and then states exactly `all reads succeeded` or names each read that failed or was denied (the read contract). Inline the diff and brief; do not point the reviewer at files in the run folder. Tell the reviewer: treat client-supplied values that downstream flows display or act on as untrusted — check that the server re-verifies anything an approval or money path relies on. For any permission, trust or data-integrity finding, list **every** write path to the same field or table (create, update, relink, upload, bulk) in this round, not just the one the diff touched; otherwise each fix round finds only one more entry point.

Launch the reviewer and the orchestrator's `verifyCommand` **in one message**, both with Bash `run_in_background: true` where it applies. Do not run verify first "to see if it's worth reviewing" — that costs time. A failing verify joins the findings for the same fix round. A replaced or re-dispatched review does not count toward the calling skill's review cap.

**Read check (every family).** Use a report only if it names the files it read (every file in the diff it was given, plus any file a finding cites), ends with the read contract's `Reads:` section stating `all reads succeeded`, and gives its verdicts (both verdicts on a full review; the per-finding and fix verdicts on a scoped re-review). Naming diff files without confirming the reads is not enough, and a PASS report is held to the same check.

### Claude (Opus, or Fable under the collision rule)

Dispatch a read-only `Agent` with `model: "opus"` (or `model: "fable"` when `<TASK_REVIEWER>` is Fable, after the Fable preflight in `shared/adversarial-review.md`), `subagent_type: "general-purpose"`, given `<RUN>/task-<N>/review-<k>.md`. Tell it to report only, edit nothing, and run no commands except read-only `git diff`, `git show`, `git log`, `cat` and `grep`. Before and after, take the scoped snapshot below and record `git branch --show-current` and `git stash list`; a changed branch or stash list is a STOP. Save its report under `<RUN>/task-<N>/<opus|fable>-review-<k>/`.

**Scoped snapshot (every Claude per-task reviewer, including a Fable reviewer taking a Gemini or Codex seat).** The orchestrator records a content fingerprint immediately before launching the reviewer and again after it returns. Protect (a) every path in the reviewed task's Files, tracked or untracked, and (b) tracked paths outside every task's declared Files; exclude entries confined to other tasks' declared Files. Derive both from the plan and `<RUN>/scope-added.md`, expanding declared directories; for renames, check both source and destination paths. For (a), run this block before and after with the same explicit list as `<PROTECTED_PATHS>`:

```bash
( set -eo pipefail; cd "<WORKTREE>"
  { git diff --binary HEAD -- <PROTECTED_PATHS>
    git ls-files --others --exclude-standard -z -- <PROTECTED_PATHS> |
      while IFS= read -r -d '' f; do shasum -- "$f" || exit; done; } | shasum
)
```

For (b), save a patch before and after and compare the two files; the patch headers name any changed path:

```bash
git -C "<WORKTREE>" diff --binary HEAD -- . ':(exclude,top)<declared path 1>' ':(exclude,top)<declared path 2>' > "<RUN>/task-<N>/review-<k>-outside-<before|after>.patch"
```

When the task's verifyCommand is known to write a tracked file, run it before writing the review diff instead of alongside the reviewer. A failed snapshot stops the run; compare only successful fingerprints, which include already-modified tracked and untracked contents. New untracked paths outside every task's Files (including verification-generated coverage, caches or build output) are not a stop: list them in `<RUN>/task-<N>/review-<k>-untracked.txt`, continue, and settle them under **Undeclared files** in `shared/worktree.md` before the task's commit. A change in (b) alone keeps the verdict when **Undeclared files** shows that a sibling's builder wrote each changed path; if a sibling is still running, hold the verdict until it returns. When the task's own verifyCommand wrote a changed tracked path in (a) or (b), that is not a stop either: discard the verdict and follow the *Tracked* rule there. Any other changed fingerprint in (a) or (b) discards the verdict: restore nothing, and stop and report a possible reviewer write or another session in the worktree; do not re-dispatch past this stop. On a failed read check, re-dispatch it once; if that also fails, STOP and report BLOCKED.

### Codex (Astra)

When Astra built or fixed the task, do not dispatch Astra: use the **Fable reviewer** under Gemini below, with the unmodified template (Critical/Important/Minor buckets, no Codex threshold or bucketing line).

For a Codex reviewer, `review-<k>.md` carries the filled template plus the Critical/High threshold, concrete-failure-scenario requirement and unattended line, telling the reviewer to bucket findings Critical/High/Medium/Low in place of the template's Critical/Important/Minor.

A fresh read-only dispatch per review, never resumed:

```bash
bash "${CLAUDE_PLUGIN_ROOT}/scripts/codex-run.sh" --role judge --effort medium --sandbox read-only \
  --cwd "<WORKTREE>" --brief "<RUN>/task-<N>/review-<k>.md" --out "<RUN>/task-<N>/review-<k>-astra"
```

Keep this at `medium`; reviewing one diff does not decompose, and higher effort makes a single-task review very slow, with long silent stretches.

Apply the verdict check from `shared/adversarial-review.md` §2 as well as the read check: confirm from `<out>/events.jsonl` that it read the intended files, and from the runner's last stdout line (`failed=<n>`) and `<out>/commands-failed.txt` that its git/shell calls succeeded. A failure is a failed dispatch under Availability: one fresh retry (`--out` with `-retry` appended), then STOP and report.

### Gemini (Neon)

A fresh read-only dispatch per review, never resumed (fallback: the Fable reviewer below):

```bash
bash "${CLAUDE_PLUGIN_ROOT}/scripts/carbon-run.sh" --effort high --family neon \
  --cwd "<WORKTREE>" --brief "<RUN>/task-<N>/review-<k>.md" --out "<RUN>/task-<N>/review-<k>-neon"
```

**Gemini read check.** Use the Gemini reviewer's `last.md` only if the dispatch exited 0 and it passes the read check above. Otherwise, or on exit 3, 4, 5 or 6, re-run once with a fresh `--out` (`review-<k>-neon-retry`); if that also fails, use the Fable reviewer for this round. A replaced review does not count toward the calling skill's review cap.

**Fable reviewer (when the Neon probe exited 5, when Neon built or fixed the task, when Astra did under `codex`, or as the per-round fallback).** After the Fable preflight, dispatch a read-only `Agent` with `model: "fable"` and `subagent_type: "general-purpose"` and the same prompt file, which carries the read contract; tell it to report only, edit nothing, and run no commands except read-only `git diff`, `git show`, `git log`, `cat` and `grep`. Before and after, take the scoped snapshot above and record `git branch --show-current` and `git stash list`; a changed branch or stash list is a STOP. Save its report under `<RUN>/task-<N>/fable-review-<k>/`. Apply the same read check to its report; on failure re-dispatch it once, and if that also fails, STOP and report BLOCKED. If Fable built or fixed the task, Opus takes this seat under the same rules. Findings from the Claude reviewer in that seat (Fable, or Opus when Fable built the task) skip the Gemini guard.

**Effective verdicts.** After the Gemini guard, recompute the verdicts from kept findings only: the spec verdict fails only if at least one spec gap is kept (confirmed, or reported by the Claude reviewer in the Fable seat: Fable, or Opus when Fable built the task); otherwise treat it as spec compliant even if the Gemini reviewer said it failed. Use these effective verdicts for holding quality findings, the PASS rule and fix routing. When the effective spec verdict passes but the Gemini reviewer held back its quality review, run at most one fresh Gemini full review on the same diff in the same round (not counted toward the review cap), with `--out "<RUN>/task-<N>/review-<k>-neon-quality"` and the same prompt plus the line `The spec gaps you raised were checked and rejected; give the quality verdict now.` If that review again withholds quality, fails the read check, or fails to dispatch, use the Fable reviewer for this round. For Claude and Codex reviewers, the effective verdicts are the reported verdicts.

## Gemini guard (trial)

**Opus spot-check (every Gemini per-task review, clean ones included).** After every Gemini report that passes the read check (including a `-quality` completion review), dispatch one fresh `Agent` with `model: "opus"` and `subagent_type: "general-purpose"` given the Gemini reviewer's report, the diff file it reviewed, the worktree path and the brief. If Opus built or fixed the task, use `model: "fable"` for the spot-check instead. It reports only and edits nothing, and does two things:
- **Findings.** For each spec gap and Critical/Important quality finding, it opens the cited code and returns `CONFIRMED` (with the `path:line` that shows the failure) or `REJECTED` (with the reason, e.g. the cited code does not exist or the scenario cannot occur because of `path:line`). Only confirmed findings are kept; record each rejection in `<RUN>/task-<N>/verdict.md`. Opus does not add new findings.
- **Pass claims.** It checks what each passing verdict rests on: on a full review, that the diff meets every acceptance criterion the Gemini reviewer did not flag (`path:line` for each); on a scoped re-review, that every prior finding the Gemini reviewer calls fixed is fixed in the current code (the diff it reviewed holds only the latest fix); and that any file, function or behaviour the Gemini reviewer cites as evidence exists. It ends with exactly one line, `PASS CLAIMS: CORROBORATED` or `PASS CLAIMS: NOT CORROBORATED` followed by each claim that failed. This catches a fabricated clean report, which the read check alone cannot. The retired Gemini model fabricated PASSes.

The spot-check is complete only when every submitted finding has exactly one `CONFIRMED` or `REJECTED` result and the `PASS CLAIMS` line is present; a missing result is never treated as rejected or corroborated. If the agent dies, returns partial output, or leaves anything without a result, re-dispatch it once for what is unresolved; if anything is still unresolved, or the line says `NOT CORROBORATED`, discard the Gemini review for this round and use the Fable reviewer instead.

**Trial log.** At the end of every run that spot-checked at least one Gemini review (completion, BLOCKED or STOP), append one line to `~/.cache/execute-skills/gemini-review-trial.log`, creating the file and its directory if missing:

```text
<YYYY-MM-DD> skill=execute reviewer=<model ids from each <out>/model, comma-separated> reviews=<n> rejected_findings=<n> not_corroborated=<n>
```

`reviews` counts spot-checked Gemini reviews, `rejected_findings` the findings returned `REJECTED`, `not_corroborated` the `PASS CLAIMS: NOT CORROBORATED` lines. Then read the log. When it holds at least ten run lines and the last ten all have `rejected_findings=0` and `not_corroborated=0`, tell the owner at run end that the trial recommends removing the guard; never remove it automatically. A line with any non-zero count restarts nothing; the recommendation needs the last ten lines clean. Failure to write or read the log never stops a run; report it at run end.

## PASS rule

**PASS** = effective spec verdict compliant AND no kept Critical/Important quality finding (Codex reviewers: Critical/High) AND the task's verify green. Under the Gemini guard, kept means confirmed by the spot-check or reported by the Claude reviewer in the Fable seat (Fable, or Opus when Fable built the task).

## Plan review and final review

Both run `${CLAUDE_PLUGIN_ROOT}/shared/adversarial-review.md` with its single-seat variant for `<FINAL_REVIEWER>`: Neon → `neon` (at `xhigh`), Astra → `astra`, Fable → `fable`, and under the collision rule Opus → `opus`. Under `gemini`, a Neon probe that exited 5, or any Neon-built or Neon-fixed work in the run, makes the seat `fable` (or `opus` when the collision rule excludes Fable). Under `codex`, any Astra-built or Astra-fixed work does the same. The plan review runs in plan mode before any build, with `<name>` = `plan-review`, following its plan review gate. The final review runs in diff mode on the whole branch against `<BASE>`; the calling skill names `<name>` and owns its round cap and fix flow.
