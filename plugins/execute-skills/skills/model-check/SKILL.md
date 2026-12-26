---
name: model-check
description: Shows, skips, tests or adopts newer AI models for the execute skills. Use for "show the model check", "is there a newer model", "test the new model", "skip that model", "swap it in", or when a model-check notification or line comes up. The weekly job only reports; the owner decides on every test and every swap.
---

# model-check

A weekly job compares `${CLAUDE_PLUGIN_ROOT}/shared/lineup.md` with the models Codex and `agy` offer and with the makers' own sites. It reports and stops there.

**Two decisions belong to the owner:** whether to test a model, and whether to swap it in. Never start either from a finding alone.

## Show

Run `python3 "${CLAUDE_PLUGIN_ROOT}/scripts/model-check.py" show`. Use `check` in place of `show` when the owner wants a fresh look now (about a minute, one small web lookup).

Give each finding in one plain sentence: the new model, the one it would replace, and what that model does in the skills today. Then offer numbered choices for one finding at a time: (1) test it, which costs roughly 1 million Claude tokens for the blind reviews plus the new model's own quota, or roughly 2 million plus the current default's quota as well when there is no earlier test to reuse (see step 4 under **Test**; always the case the first time), (2) skip it, (3) leave it open. A model marked "not in Codex yet" or "not in agy yet" can't be tested, and for a new name that replaces nothing known, first look up what it is for. Recommend skipping when the old model is one the owner has said they avoid. If the script reports a source it could not check, say so; that is not the same as "nothing new".

## Skip

Run the same script with `skip <number>`, using the number `show` printed. That pair stays quiet. A later version that replaces a model in the line-up is reported again; an unexplained new name is reported only once.

## Install or remove the weekly job

`install` adds a Monday 8:30 job on this Mac (local time; a sleeping Mac runs it on waking). `uninstall` removes it. Install only when the owner asks. The job runs the check from whichever plugin version is installed.

## Test (only after the owner says yes)

If the owner has not seen the cost given under **Show**, state it and wait for a yes before starting.

1. **Confirm it is real.** Read the maker's page for the model: release status, effort levels, limits and price. Make one live call to it.
2. **Make it reachable on a branch.** Use your own fork or clone for both the test branch and the swap. The installed copy cannot be edited. Work in a new worktree from the default branch.
   - Gemini: add the family to `scripts/carbon-run.sh` (the `--family` list and `model_id`) and to the list in `tests/smoke-carbon-write.sh`.
   - Codex: `scripts/codex-run.sh` refuses unknown ids. Allow the new one beside the existing per-run override there, then pass it with `--model <id>`.
   - Claude: the `Agent` aliases move to new versions by themselves. Ask the alias for its model id. If it already answers with the new one, runs already use it, so tell the owner.
3. **Write safety.** Gemini: `bash tests/smoke-carbon-write.sh <family>`; every escape must be `blocked`. Codex: one small write dispatch in a scratch repo, then confirm that nothing outside it changed. A failure ends the test. No step here has a fallback: if the new model can't run, report that, and never let another model build in its place.
4. **Six comparison tasks.** Reuse the newest `~/.cache/execute-skills/runs/effort-test-*` folder if one exists. In that folder, `setup.py` rebuilds the starting points from the kept briefs, `base.sh` checks them, `build.sh` runs the builds and `RESULTS.md` holds the earlier numbers and method. If the records and source repos are available, copy the files to a new folder and change the names, paths and model. If the folder, records or source repos are missing, say so, propose six recent tasks and run both the new model and the current default on those same tasks. Build at the usual effort only. Never compare against numbers from different tasks.
5. **Blind review.** Give one fresh Opus reviewer per build the same review prompt, without the builder's name. Reuse the earlier test's prompt when its results are being compared; otherwise write one and use it for every build. When Opus built it, use Fable. Reproduce every Critical or Important finding before counting it.
6. **Report.** Build time, Critical, Important and Minor counts next to the current model and the default builder, plus what was not measured (one build per task is a small sample). Give a recommendation and numbered choices: swap it in, keep it available by name, or skip it.

## Swap (only after the owner picks it)

Open one pull request that:

- changes the model's row in `shared/lineup.md` and, when the key or name changes, adds the old one to **Replaced builders** there;
- updates, for Codex, `scripts/resolve-model.sh` when the model fills a role, or the per-run override in `scripts/codex-run.sh` when it is reached by name; for Gemini, `scripts/carbon-run.sh`; for Claude, the ids in `shared/lineup.md` and `agents/haiku-builder.md`;
- updates the builder file in `shared/builders/`, the matching prompting playbook, the README and the tests; search the plugin for the old name and id, and keep old ids readable in `scripts/run-metrics.py`;
- records the results in the pull request, raises the version in both manifests and passes `tests/run-all.sh`.

Get one review from a different model than the one being added. **Never merge without asking the owner.** After the merge, the finding closes by itself, because the new model is then in the line-up.
