# execute-skills-public

Choose a Claude Code skill by job. See [shared/lineup.md](shared/lineup.md) for today's builders and reviewers. Each skill has its own `SKILL.md`.

| Skill | Job | When to pick it | Caps |
|---|---|---|---|
| `execute` | Review the plan, build and verify each task with a different model reviewing it, then review the synced branch. | Daily implementation from a plan or task description. | 1 plan review, up to 3 reviews per task and 2 whole-branch rounds. A blocked task stops the run. |
| `execute-high-stakes` | Design first, challenge the design, build, review the diff and run a guarded test harness. Two independent verdicts must pass. | A costly failure justifies challenging assumptions before coding and checking the evidence twice. | 3 design challenge rounds and 3 diff review rounds before escalation. |
| `review-loop` | Codex reviews a committed diff read-only in a fresh turn each round. Claude fixes Critical/High findings. | You already have a branch or commit range and want independent sign-off. | Up to 3 rounds. |
| `model-check` | Show, skip, test or adopt a newer model for the line-up. | The weekly check found something, or you wonder whether a model is outdated. | Every test and every swap waits for the owner. |

## Choosing builders and reviewers

Given a description alone, `execute` writes the plan and its `.tasks.json` using **Plan from a description** in `shared/worktree.md`. Every plan gets one review before building.

`execute` asks both questions in one `AskUserQuestion` call, skipping choices already supplied.

1. **Builder.** Choose Workhorse (Recommended), Best all-round, Spare Claude budget or Easy plan. You can also type a key or model name from the line-up in the invocation or answer, including `terra`, `sol` or `claude-opus-first`. Unattended runs default to Workhorse. See `shared/builders/` for each family's instructions. Codex can build independent tasks concurrently, Claude escalates failed reviews through task tiers, and Gemini builds serially with a separate security pass.
2. **Reviewer.** Choose Claude (Recommended), Gemini or Codex. With a known builder or an unattended run, the recommendation is Codex for Claude builders and Claude otherwise. Gemini review is available to every builder except Neon. Codex review is available to every builder except Astra. If the builder is already selected, the reviewer that would be the same model is omitted. If both answers arrive together and conflict, the skill records Claude review and tells the owner.

`shared/reviewer.md` owns reviewer choice and per-task review. Plan and final reviews use `shared/adversarial-review.md` with a single reviewer.

The final reviewer makes the last pass over everything the run wrote. A model never reviews its own work: if the family's per-task reviewer built or fixed a task, the family's final-review model reviews that task, and if the final reviewer built any task in the run, the per-task model does the final review. The Gemini and Codex families are one model each at two efforts, so when Neon (or Astra under Codex review) built or fixed the work, Fable steps in, or Opus if Fable also worked on it. Gemini per-task reviews get a spot-check of their findings and pass claims by Opus, or by Fable when Opus built or fixed the task, as a trial logged in `~/.cache/execute-skills/gemini-review-trial.log`; when the last ten logged runs are all clean, the skill recommends dropping it, and it is never removed automatically.

`execute-high-stakes` asks only for **Sign-off**: Gemini (recommended) or Claude. Astra designs and builds; name Terra or Sol to have it build instead. The sign-off reviewer and Opus challenge the design and independently evaluate the harness evidence.

## Gemini runner (`scripts/carbon-run.sh`)

Every Gemini dispatch goes through `scripts/carbon-run.sh`; the name is historical. Carbon (Gemini 4 Carbon) has no seat in any skill (too slow and not needed): its optional third opinion on plan reviews and the `execute-high-stakes` design challenge is removed, and Neon at a higher effort took its Gemini review and security jobs. Only `execute` with a Gemini builder uses the same runner with `--write` to build: the runner uses a macOS `sandbox-exec` profile written to `<out>/sandbox.sb` instead of `agy --sandbox`, allowing builder worktree writes only inside `--cwd` (with runtime writes also allowed to `<out>/tmp`, `~/.gemini`, and `/dev`); the profile also makes `<cwd>/.git` read-only. It confines the dispatch's ordinary tool use, but is not a boundary against a builder deliberately asking another process to act for it (for example via `open`, `launchctl` or Apple Events); code the builder writes runs unsandboxed when the orchestrator runs verify, as in every execute skill. Commands retain network access and the Keychain remains readable for `agy` sign-in. Write mode is macOS-only and exits 5 if `sandbox-exec` is unavailable; `CARBON_SANDBOX_EXEC` overrides its path, including for stub tests. Read-only dispatches and the probe continue to use `--mode plan --sandbox`.

By hand, Carbon is still reachable for a second opinion on an approach: `bash scripts/carbon-run.sh --effort high --family carbon --cwd <repo> --brief <file> --out <dir>`. Do not rely on it for outside facts.

For read-only dispatches the runner exits 6, and the shared procedure discards otherwise successful output above 400,000 `usage.input_tokens`; `--write` dispatches never exit 6; `CARBON_MAX_INPUT` overrides this positive-integer limit. The number excludes `cache_read_tokens` and adds up across internal calls in a dispatch; it is not peak window use or a share of the context window. This is an observed-input limit. For a Neon plan or final review, the shared procedure fact-checks every path, code name and number behind Critical/High findings and at least five other stated facts (all if fewer), exempting proposals unless claimed to exist in a file. One wrong fact discards the whole output without retry.

Neon (`gemini-4-neon-<effort>`) is the Best all-round builder in `execute` (live smoke passed) and the Gemini family's reviewer (high per task, xhigh for the plan and the whole branch); Helium (`gemini-helium-<effort>`) is the Easy plan builder (live smoke passed). `carbon-run.sh` accepts `--family carbon|helium|neon` and efforts low, medium, high, plus `xhigh` for Helium and Neon only.

Availability is checked with `scripts/carbon-run.sh --probe`; set `EXECUTE_SKILLS_CARBON=0` to opt out. The probe requires the chosen family's low, medium and high models, and the requested effort's model, in the listing and reports `write=unavailable` when `sandbox-exec` is missing. Select `--family carbon|helium|neon` (default Carbon, so every skill command names its family); accepted efforts are `low|medium|high`, plus `xhigh` for Helium and Neon. The runner makes one dispatch and never falls back, retries or switches family, including on `--resume`. For Gemini builds in `execute`, their security pass and every Gemini review seat, the orchestrator uses Fable as the fallback.

Each dispatch records its model in `<out>/model` and in the last stdout line; an exit before a model is selected leaves no model file. Write dispatches default to a 20-minute timeout and read-only dispatches to 15 minutes; `CARBON_TIMEOUT` overrides these defaults. A dispatch watchdog runs for the timeout plus 120 seconds. Timeout classification uses only structured status or the watchdog, not error text.

## Weekly model check (`scripts/model-check.py`)

`check` reads the model names in `shared/lineup.md` and looks for newer ones in three places: `codex debug models`, `agy models`, and the makers' own sites through one `claude -p` web search (about 35 seconds; it sends only public model names). The web search covers what the tools don't say: given a line-up with Hydrogen, it reported Helium as the replacement, which `agy` does not mention. A web result counts only with a source on a site the maker writes itself; anything else is reported as unclear.

News appears as a Mac notification and as one line when `execute` starts. `show` lists open findings, `skip <number>` silences one, and `install` or `uninstall` manages the Monday 8:30 job. The check changes no skill file. A source that fails twice, a minute apart, is reported, never treated as "nothing new". Notes are kept in `~/.cache/execute-skills/model-check/`.

## Run dashboard (optional)

`python3 scripts/run-metrics.py --out <dir>` reads `~/.cache/execute-skills/runs/` (read-only) and writes `runs.csv`, `dispatches.csv` and `gates.csv`: run and folder names, timestamps, counts, token totals and verdict tokens, never brief or response text. `gates.csv` records who found each kept finding (`kept_by`, and `unique_kept` for findings only one reviewer found). Codex `input_tokens` includes the cached part (`cached_input_tokens`) and `output_tokens` includes reasoning (inferred from real runs); a resumed session's dispatches report per-dispatch deltas.

When `~/.cache/execute-skills/dashboard.md` has a `url:` line, the completion procedure (`shared/finish-branch.md`) refreshes the owner's claude.ai Dashboard artifact with those CSVs after the report. It is best-effort, attended-only and never changes the run's outcome; otherwise it writes `dashboard: skipped (<reason>)` to `<RUN>/dashboard.txt`. The run folders stay the source of truth; the dashboard is a view of them.

## Decisions log

Multi-task runs keep `decisions.md` in the run folder: the orchestrator's log of what earlier tasks reported, for later builders. Reviewers never open it.

## Install

Run these commands in Claude Code.

```
/plugin marketplace add Brandrup12/execute-skills-public
/plugin install execute-skills-public@execute-skills-public
```

Repos that declare the marketplace and plugin in `.claude/settings.json` (`extraKnownMarketplaces` + `enabledPlugins`) prompt for the install automatically. Update with `/plugin marketplace update execute-skills-public`.

## Prerequisites

- **Codex CLI ≥ 0.156 on PATH** for Codex dispatches through `scripts/codex-run.sh`.
- **`agy` on PATH** for Gemini builds and reviews.
- **`shared/`** ships with the plugin: the worktree setup, branch-finish, and adversarial-review procedures the skills follow, and the reviewer prompt templates (copied from superpowers-extended-cc 6.5.3-dev under MIT; license in `shared/prompts/LICENSE-superpowers`). The superpowers plugin is not required.
- **python3** — `codex-run.sh` uses it to read the session id from the JSON event stream.
- **Codex `chrome-devtools` MCP** — required for browser work; confirm it appears in `codex mcp list`.
- The model resolver (`scripts/resolve-model.sh <judge|build|mech|light>`) maps roles to pinned models. `judge` uses `gpt-6.3-astra` for all default Codex work, `build` uses `gpt-6.1-terra` when the owner names Terra, `mech` (`gpt-6.1-terra`) has no current dispatcher, and `light` (`gpt-6-luna`) has no current dispatcher. The runner validates effort and sandbox, pins cwd, and feeds the brief on stdin.

Runner usage:

`bash "${CLAUDE_PLUGIN_ROOT}/scripts/codex-run.sh" --role <judge|build|mech|light> --effort <low|medium|high|xhigh|max|ultra> --sandbox <read-only|workspace-write> --cwd <DIR> --brief <FILE> --out <DIR> [--model <id>] [--resume <SESSION_ID>] [--schema <FILE>] [--browser <DIR>] [-- <extra codex args>]`

The optional `--model` overrides the role model for this run only and must match a model returned by `resolve-model.sh` or be `gpt-6.1-sol` (kept as a per-run option after build/mech moved to Terra). The runner clears stale output before each attempt; exit code **3** means a successful Codex exit produced an empty/missing `last.md`, or output cleanup failed. A failed dispatch with a transient capacity/overload/collab-spawn/503 service error gets one retry after 30 seconds, matching only stderr or Codex error events. The retry appends to `events.jsonl` and preserves session evidence. The summary includes `cmds=<n> failed=<n>` across attempts and `retried=1` when retried; `commands-failed.txt` lists failed commands.

## The playbook

`GPT56-PROMPTING.md` is the Codex delegation playbook the skills' model/effort choices are built on (role pins, the effort ladder, ultra-as-parallelism, lean outcome-first prompting). Read it before editing any skill's dispatch config, and optionally symlink `~/.claude/GPT56-PROMPTING.md` to it so your own CLAUDE.md can reference it. `OPUS5-PROMPTING.md` and `SONNET5-PROMPTING.md` ship with the plugin alongside it; all three describe plugin defaults you can change in your own CLAUDE.md.

## Conventions the skills assume

- By default, the skills don't pick a weaker model or a lower effort to save Codex quota; override this in your own `CLAUDE.md`. Effort is still the latency dial, and long replied-into threads are slow.
- Codex build sessions resume for fix rounds in `execute` (Terra or Sol at `high`, Astra at `high` when the task was built at `high`, else low or medium). Claude builders continue via `SendMessage` in `execute` and escalate to a fresh agent on a tier change. Gemini builders resume their conversation where the family's smoke result allows. Review, judgment, initial design, and browser dispatches stay fresh single turns. In `execute-high-stakes`, design revisions resume their own Astra session, and the build session resumes for fixes on the chosen builder. Fix-round cost and latency are the main watch-item.
- The orchestrator (Claude) owns all git operations — Codex never commits.
- Ultra effort = Codex's parallelism mode; sub-agent fan-out requires an explicit instruction in every prompt (Codex runs solo otherwise).
