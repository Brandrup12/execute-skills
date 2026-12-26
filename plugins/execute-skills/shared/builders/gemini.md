# Gemini builders

For `execute` with `<BUILDER_FAMILY>` = `gemini`, use the recorded `builder:` key (`neon` or `helium`) as `<FAMILY>`. The security pass runs under every reviewer family, on Neon at `xhigh` when Helium built and on Fable when Neon built, since a model never checks its own work. Fable is the orchestrator fallback for builds and for every Gemini seat. Fix rounds resume the task's builder conversation when possible.

## Preflight

- `agy` is on PATH. Write dispatches require macOS with `sandbox-exec`; elsewhere the runner exits 5 before dispatch.
- With reviewer Codex, Codex CLI ≥ 0.156 on PATH; see Availability in `shared/reviewer.md`.

**Probe the builders.** Run each probe command only if its output file does not already exist, with a Bash timeout of at least 400 seconds; each appends its exit status as the last line, `exit=<n>`. Reuse an existing file only if its last line matches `exit=<n>` with a decimal integer; otherwise treat that probe as exit 5 and do not re-probe. These probes determine the orchestrator fallback; the runner does not switch families. Probe the selected builder family, `<FAMILY>` = `neon` or `helium`:

```bash
bash "${CLAUDE_PLUGIN_ROOT}/scripts/carbon-run.sh" --probe --effort high --family <FAMILY> > "<RUN>/builder-probe.txt" 2>&1; echo "exit=$?" >> "<RUN>/builder-probe.txt"
```

If the builder probe exits 5, or exits 0 with ` write=unavailable` on its probe line (no `sandbox-exec`, so every Gemini write dispatch would exit 5), tell the owner in one line that Fable builds this run and set `<BUILDER>` to `fable`. For any other non-zero builder probe exit, stop before plan review and report it. Otherwise set `<BUILDER>` to the selected `neon` or `helium`.

When the selected builder is Helium, also probe Neon for the security pass; `shared/reviewer.md` Availability reuses this file under reviewer Gemini:

```bash
bash "${CLAUDE_PLUGIN_ROOT}/scripts/carbon-run.sh" --probe --effort xhigh --family neon > "<RUN>/neon-probe.txt" 2>&1; echo "exit=$?" >> "<RUN>/neon-probe.txt"
```

Set `<SECURITY_REVIEWER>` to `fable` when the selected builder is Neon (a model never checks its own work), or when the Neon probe exits 5 (the fallback; tell the owner in one line that Fable runs the security pass this run). For any other non-zero Neon probe exit, stop and report it before plan review. Otherwise set `<SECURITY_REVIEWER>` to `neon`.

Resolve `<FINAL_REVIEWER>` for plan review from the run's chosen builder model (`<BUILDER>`) as `shared/reviewer.md` says.

## Effort

Before each builder dispatch, record task, dispatch, effort and rationale in `<RUN>/efforts.md`. Initial tasks use `low` for small, precise or mechanical work with exact Files and changes named; `high` for a hard or high-risk task (cross-cutting logic, concurrency, money, security or a data migration); `medium` otherwise. Fixes use `high` when the task was built at `high`; otherwise `low` for a precise fix list, else `medium`; fresh replacements follow the same rule. Security fixes use `high` and final fixes `medium`. Never build at `xhigh`; a task that seems to need more stays `high`, with the rationale noted. Substitute the recorded literal for `<EFFORT>`. This is the Astra builder's policy. Fable fallback dispatches take no effort.

## Concurrency

Process tasks strictly one at a time in dependency order: Gemini concurrency and rate limits are unmeasured. Launch each build with Bash `run_in_background: true` because it may exceed the foreground cap.

## Build dispatch

**Decisions log pointer.** For the run’s builder family, replace the shared procedure's pointer with the current content of `<RUN>/decisions.md` pasted in every fresh builder brief (including replacements, security fixes and final fixes) under `Builder only; reviewers ignore this line`; do not point the builder to the file. Treat it as unverified: the plan, approved rules, findings and current code win, and the builder reports conflicts without quoting the log. Reviewers do not receive the log.

Write `<RUN>/task-<N>/brief.md` with the task Goal, Files, Acceptance Criteria, verifyCommand, scene-setting context, whole plan path, and applicable approved rules as text, without the decisions log. Compose `<RUN>/task-<N>/build-brief.md` as that brief followed by the pasted decisions section described above. Every path in the brief is absolute and under the worktree. Tell the builder to read the whole plan and every file in Files before editing, write only inside the worktree, where `.git` is read-only so staging and committing fail by design, never commit or touch git, decide ambiguities unattended, list each assumption and every changed file in its final message, and never end with a question. The write profile makes the brief and run folders read-only; commands can access the network. Use the smoke results in **Watch-items**. For `command=ran`, tell the builder to run the task tests and skip and list checks needing sockets or a database. For `command=blocked`, tell the builder it cannot run commands and the orchestrator runs verify. These instructions govern authored briefs and generated text, not user-supplied text.

**Snapshot and report check (every write dispatch).** Before each build, fix, security fix or final fix, record HEAD and a snapshot of each path and its status from `git status --porcelain -uall`, with its `git hash-object` for existing files. Afterward snapshot again and list paths whose status or hash changed, including additions and deletions; ignored paths do not count. Pass only if HEAD is unchanged, every changed path is in the dispatch's allowed Files or settled under **Write-dispatch recovery**, and every file the report says it changed is in that changed list. A failed check is a failed dispatch. If HEAD moved, stop and report; never reset commits.

**Builder record.** `shared/reviewer.md`'s collision rule reads `<RUN>/builders.md`. For each task build, append `task <N>: <model id>`, the model id being the runner's `<out>/model` or, for Fable, the id the Fable preflight returned; append another such line whenever a fix round on that task runs on a different model. Security and final fixes are recorded as `task security: <model id>` and `task final-r<round>: <model id>`.

**Fable fallback and guard.** Before the first Fable dispatch, run the Fable preflight in `${CLAUDE_PLUGIN_ROOT}/shared/adversarial-review.md`; record its returned model id under **Builder record** for each Fable build or fix. Dispatch a fresh `Agent` with `model: "fable"` and `subagent_type: "general-purpose"`. Fable has no `sandbox-exec` profile: its brief must say to edit only the task's Files inside the worktree, run the task tests, run no git command except read-only `git diff`, `git status`, `git log` and `git show`, read nothing outside the worktree and run folder, list every changed file and assumption, and never end with a question. Before and after each Fable write dispatch record `git branch --show-current` and `git stash list`; any change is a STOP, in addition to the snapshot and report check.

For `<BUILDER>` = `fable`, replace every build, fix, security fix and final fix runner command below with that fresh Fable Agent dispatch and guard. Never pass that family to the runner. Otherwise use the runner command and record its `<out>/model` under **Builder record**, and record the family beside any conversation id.

```bash
bash "${CLAUDE_PLUGIN_ROOT}/scripts/carbon-run.sh" --write --effort <EFFORT> \
  --cwd "<WORKTREE>" --brief "<RUN>/task-<N>/build-brief.md" --out "<RUN>/task-<N>/build" --family <BUILDER>
```

After completion check the exit status, read the report, record any Gemini `conversation-id` and its family as `BUILD_CONVERSATION` and `BUILD_FAMILY`, and run the report check. Apply the fallback rules in **Failure and recovery** on failure.

## Fix dispatch

Write the specific kept spec gaps, quality issues kept as `shared/reviewer.md` defines them, and failing test output to `<RUN>/task-<N>/fix-<k>.md`; record findings below that bar but never send them to the builder. Name the exact allowed files, instruct the builder to write files only, and take the snapshot. Resume the same conversation with Bash `run_in_background: true`.

For a Fable-built task dispatch a fresh Fable Agent with the findings and current diff, using the Fable fallback guard. For a Gemini-built task, use its stored family’s smoke result in **Watch-items**; if `resume=fail` or `conversation-id` is empty, dispatch fresh with that same family and a brief containing the task, findings and current diff. Otherwise resume only its own family; the resume may use a different effort than the build (checked live, `medium` then `low`, on Helium and Neon). Apply **Write-dispatch recovery** before any fallback; never reset a partial fix.

```bash
bash "${CLAUDE_PLUGIN_ROOT}/scripts/carbon-run.sh" --write --effort <EFFORT> \
  --cwd "<WORKTREE>" --brief "<RUN>/task-<N>/fix-<k>.md" --out "<RUN>/task-<N>/fix-<k>" --family <BUILDER> --resume "<BUILD_CONVERSATION>"
```

When a fresh Gemini dispatch is needed, use a new replacement directory and omit `--resume`:

```bash
bash "${CLAUDE_PLUGIN_ROOT}/scripts/carbon-run.sh" --write --effort <EFFORT> \
  --cwd "<WORKTREE>" --brief "<RUN>/task-<N>/fix-<k>.md" --out "<RUN>/task-<N>/replacement-<k>" --family <BUILDER>
```

Check exit status, read the report, and perform the report check. Apply the Fable fallback rules in **Failure and recovery** on failure; after a successful Fable retry, later fixes use fresh Fable Agents with findings and current diff. Return to review only after a successful dispatch and report check.

## Review notes

With reviewer Gemini, a Helium-built run gets Neon for each task at `high` and for the whole branch at `xhigh`. When Fable builds (fallback), the collision rule applies to Fable too: under Claude, Opus reviews a Fable-built task, and any Fable-built task makes Opus the final reviewer.

Pass `shared/reviewer.md` the builder's latest report = the latest run's `<out>/last.md` (`build/`, `fix-<k>/`, `retry-<k>/` or `replacement-<k>/` under `<RUN>/task-<N>/`; for a Fable dispatch, its saved report in the same directory).

An empty whole-task diff (`review-<k>.diff`) is a failed dispatch, even on exit 0: apply **Fable fallback and guard** with one fresh Fable retry carrying the current diff; if the empty diff is from that retry, report BLOCKED instead of retrying again. It does not count toward `reviews`.

## Failure and recovery

**Write-dispatch recovery.** Apply this rule to every build, fix, security fix and final fix. If the report check finds a changed path outside the dispatch's allowed files, restore and delete nothing and apply **Undeclared files** in `${CLAUDE_PLUGIN_ROOT}/shared/worktree.md`; here the evidence is the builder's report naming the path. A path it adds to `<RUN>/scope-added.md` or `<RUN>/generated.txt` is settled and does not fail the check. For any other path STOP and report it to the owner, because another session may be in the worktree and the snapshots alone cannot distinguish its work from a builder's stray write. Never reset a moved HEAD.

A write dispatch exit 3, 4, 5 or 6, or a failed report check without a STOP condition, gets one fresh Fable retry with the same brief and guard after **Write-dispatch recovery**. Carry the current diff and do not restore partial work. A failed Fable dispatch (that retry, or any dispatch in a Fable-built run) gets one fresh Fable retry carrying the current diff; if that second Fable dispatch fails, report BLOCKED and recommend `execute` with a Codex builder. Use `<RUN>/task-<N>/retry-<k>/` for Fable retries, with `<k>` counting from 1 per task. Use `<RUN>/task-<N>/replacement-<k>/` for fresh Gemini fixes, with `<k>` equal to the fix round; each fix round makes at most one fresh Gemini dispatch. Use `<RUN>/security/fix-retry/` for a security fix retry and `<RUN>/final-r<round>/fix-retry/` for a final fix retry. Save Fable reports in the same named directories. Never reuse an `--out` directory. STOP rules take precedence. Exit 2 is a usage error to correct. Never resume a Gemini conversation on Fable or the reverse.

The only builder hand-off is to Fable under the fallback rules above; never hand a build to Codex or another Claude model.

## Security pass

After the last task commits, write the whole-branch diff against `BASE` to `<RUN>/security/diff.patch`. Write a brief asking for vulnerabilities this branch introduces or exposes, each with severity, `path:line` and one runnable command or test that fails because of it, or the finding will be dropped. If `<SECURITY_REVIEWER>` is `fable`, `<RUN>/builders.md` shows Neon built or fixed anything, or the Neon dispatch fails, use the Fable fallback: after the Fable preflight, dispatch a read-only `Agent` with `model: "fable"`, `subagent_type: "general-purpose"`, the same brief and instructions to report only and edit nothing. Before and after the Fable security dispatch, take the worktree snapshot described above and record `git branch --show-current` and `git stash list`; any changed path, HEAD, branch or stash is a STOP. Save its report under `<RUN>/security/fable/`. If `<RUN>/builders.md` shows Fable built or fixed anything, Opus (`model: "opus"`) takes this seat under the same rules, with `opus` in place of `fable` in its report path and verdict line. If Fable returns a usable report, write `security: fable (<reason>)` on the first line of `<RUN>/security/verdict.md`, the reason being `neon built`, `neon unavailable` or the Neon failure. If the Fable dispatch fails or returns no usable report, write `security: skipped (fable <reason>)` on that first line, set `security_reproduced=0` and `security_dropped=0`, and continue to Completion. Otherwise run Neon read-only at `xhigh` with Bash `run_in_background: true`.

```bash
bash "${CLAUDE_PLUGIN_ROOT}/scripts/carbon-run.sh" --effort xhigh --family neon \
  --cwd "<WORKTREE>" --brief "<RUN>/security/brief.md" --out "<RUN>/security/neon"
```

Read each reproducer before running it; refuse any using network, a git remote or paths outside the worktree. Run the rest in a throwaway copy of the worktree and keep only findings whose reproducer fails on the branch as described. Write `<RUN>/security/verdict.md` with first line `neon_security: findings=<n> reproduced=<n> dropped=<n>` for Neon, or retain the Fable first line and put these counts on the next line. The pass signs off nothing.

If no Critical/High finding is kept, run no fix dispatch and proceed to Completion. Otherwise send kept Critical/High findings to one fresh high-effort write dispatch, with a brief naming the exact files and reproducers. Take the snapshot and apply the report check. Apply the Fable fallback and write-dispatch recovery rules above on failure.
```bash
bash "${CLAUDE_PLUGIN_ROOT}/scripts/carbon-run.sh" --write --effort high \
  --cwd "<WORKTREE>" --brief "<RUN>/security/fix.md" --out "<RUN>/security/fix" --family <BUILDER>
```

Then rerun every task's verifyCommand and the reproducers of the kept Critical/High findings sent for fixing; run those reproducers in a fresh throwaway copy of the fixed worktree, never in the worktree itself. A red verifyCommand or reproducer still failing means STOP and report BLOCKED, without finish-branch (run only its Run record and Run dashboard (optional) steps). When all are green, stage only the named files and any `security:` paths in `<RUN>/scope-added.md`, run the Commit guard and commit; list all kept findings and reproducers in the final gate brief, including lower-severity findings whose reproducers are not rerun as a gate.

## Final fix

Write `<RUN>/final-r<round>/fix.md` with findings, relevant Goals and Acceptance Criteria, approved rules and exact Files. Instruct the builder as for task builds, snapshot, and dispatch a fresh medium-effort write with Bash `run_in_background: true`. Apply the Fable fallback and write-dispatch recovery rules above on failure.

```bash
bash "${CLAUDE_PLUGIN_ROOT}/scripts/carbon-run.sh" --write --effort medium \
  --cwd "<WORKTREE>" --brief "<RUN>/final-r<round>/fix.md" --out "<RUN>/final-r<round>/fix" --family <BUILDER>
```

Check exit status and `last.md`, apply the report check, and confirm each claimed fix in the target lines/diff. Return to Completion in `execute` for verification and commit.

## Stop and BLOCKED closure

For every STOP or BLOCKED exit, including probe or plan-review failures, moved HEAD, stray paths, fingerprint changes and caps, append the evidence line in **Report extras** exactly once, taking `models=` from `<RUN>/builders.md` or using `models=none` if no builder has run yet; run the **Trial log** step in `shared/reviewer.md`; run only the Run record with outcome `blocked` and optional Run dashboard steps of `shared/finish-branch.md`, and kill the `caffeinate` pid if started. Do not run the completion handoff. Use zero for counts not yet available.

## Report extras

Before completion handoff and on every STOP or BLOCKED exit, read `<RUN>/builders.md` to assemble `models=` (use `none` if no builder has run yet), then append exactly one line for this run to `~/.cache/execute-skills/gemini-build.log`:

```text
gemini_build: run=<run> tasks=<n> first_pass=<n> fix_rounds=<n> blocked=<n> security_reproduced=<n> security_dropped=<n> final_rounds=<n> review_family=<REVIEW_FAMILY> models=<comma list>
```

When `gemini-build.log` holds three lines, tell the owner and recommend reviewing concurrency and whether to keep the Gemini builder option. Count only this file and leave the old log on disk as history.

Report task counts, dispatch tokens and wall time (use dispatch deltas for cumulative totals), efforts, final rounds, `models=<comma list>` of models used, and any `security: skipped (<reason>)` or `security: fable (...)`.

## Watch-items

**Keep the per-task critical path short:** build → one parallel review wave (the task reviewer + verify, per `shared/reviewer.md`) → fix as needed → commit. Do not add reviewers, lenses, shadow dispatches, research agents, or extra gates to the per-task loop; that weight belongs in the heavier sibling (`execute-high-stakes`).

Carbon has no role in this skill (too slow and not needed).

The recorded Carbon live smoke result (macOS) is `smoke: family=carbon model=gemini-4-carbon-low resume_model=gemini-4-carbon-low write=ok command=ran escape=blocked adddir_write=blocked resume=ok head_moved=no`. The recorded Neon live smoke result (macOS) is `smoke: family=neon model=gemini-4-neon-low resume_model=gemini-4-neon-low write=ok command=ran escape=blocked adddir_write=blocked resume=ok head_moved=no`. The recorded Helium live smoke result (macOS) is `smoke: family=helium model=gemini-helium-low resume_model=gemini-helium-low write=ok command=ran escape=blocked adddir_write=blocked resume=ok head_moved=no`.
