# Prompting GPT-6.3 Astra, GPT-6.1 Sol / Terra, GPT-6 Luna and earlier GPT-6 / GPT-5.6 models (Codex delegation playbook for the Claude orchestrator)

Purpose: how the orchestrator (whichever model runs the session; Opus 5.6 recommended) should choose between and prompt the GPT-6 family (6.3 Astra, 6.1 Sol, 6.1 Terra, Luna) when delegating via Codex or writing OpenAI API code. GPT-5.6 guidance remains here as measured history. Sourced from OpenAI's official model guidance and Codex-focused guides (July–December 2026; line-up re-checked 2026-12-21, see the landscape check below). Companion to `OPUS5-PROMPTING.md` (Opus 5.6) / `SONNET5-PROMPTING.md` (Sonnet 5.6 and Haiku 5.5).

**Plugin default — override in your own CLAUDE.md: Treat Astra quota as unlimited.** Never pick a weaker model, a lower effort or fewer parallel tasks to save Codex tokens. Time is the limit instead: when an earlier "unlimited" rule put `ultra` everywhere, with best-of-N and depth reviews by default, most of the run time went to Sol at `ultra`, and quota can still run out. If a dispatch fails on a Codex usage limit, stop and tell the owner. **GPT-6.3 Astra (`judge`) does all default Codex work, with effort lowered for easy work instead of a switch to a weaker model: builds and fixes at low, medium or high by task, design, test-plan augmentation, and every Codex review seat. GPT-6.1 Terra and Sol run only when the owner names them. Astra never reviews work it built; Claude or Gemini does (`shared/reviewer.md`). The Astra + Opus pair stays the default in `shared/adversarial-review.md`. `execute` also offers Claude builders (Haiku, Sonnet, Opus); `light` (Luna) has no current dispatcher. Reviews, judgment, initial design, and browser dispatches stay fresh single turns; design revisions resume. Effort is the latency dial, so match it to task shape rather than reaching for the ceiling.** GPT-6 Astra used far more tokens than Sol (input replay on long, many-turn threads is the inferred cause).

## Landscape check 2026-12-21

- **In the role table:** 6.3 Astra (`judge`), 6.1 Terra (`build`, only by name; `mech`, no dispatcher), Luna (`light`, no dispatcher), and 6.1 Sol by `--model`, only by name. OpenAI's deprecations page listed no GPT-6 model.
- **Newer than the plugin’s Sol version: GPT-6.2 Sol** (`gpt-6.2-sol`, 2026-11-17). OpenAI now recommends it, not 6.1 Sol, "for everyday coding, writing, and work across several sources", at the same price ($2 / $0.10 cached / $10 per M). Knowledge cutoff 2026-06-01, `none` rejected, 500K default context in Codex. The plugin defaults to Astra at lower effort instead of any Sol. 6.2 Sol has not been run here.
- **GPT-6.2 Astra** (2026-11-17) was superseded by 6.3 Astra on 2026-12-11 at the same price. No 6.2 or 6.3 Terra or Luna found in the models, pricing or changelog pages.
- **GPT-5.6 Sol and Terra** left the Codex picker on 2026-12-02; from 2026-12-23 Codex switches affected threads to 6.2 Sol and 6.1 Terra. Everything about 5.6 below is history.
- Luna: the Codex models page still says start with High; the `light` role pins `medium`.

## GPT-6.3 Astra (added 2026-12-21; `judge`, and the default builder)

Released 2026-12-11, slug `gpt-6.3-astra`. Context 1,050,000, max input 922,000, max output 128,000, knowledge cutoff 2026-05-18. Default context in Codex is 272,000 tokens; `model_context_window` raises it to at most 872,000.

- **Price per M:** $8 in / $0.40 cached / $40 out (GPT-6 Astra: $10 / $1.00 / $50). Over 272K input the whole request pays $16 / $0.80 / $60. Fast is 2x. That is 4x GPT-6.1 Sol's price per token, down from 5x.
- **Efforts:** `low`, `medium` (default), `high`, `xhigh`, `max`. OpenAI suggests `low` for a quick first pass. Ultra stays a Codex-side parallel mode.
- **Gone:** API Pro mode (`reasoning.mode: "pro"`) and Ultrafast. No Flex processing on 6.3 Astra, 6.2 Astra or 6.2 Sol; use Batch, or background completion windows (2 hours 30% off, 8 hours 40% off).
- **API code:** since GPT-6.2 the Responses API handles edited conversation prefixes and the top-level `instructions` field differently. Read OpenAI's 6.2 migration guide before porting.
- **New:** native audio input, video through the `video_read` tool, and persistent reasoning (up to 24 hours on one task; the API takes no effort setting with it). In Codex it is `/persistent`. Whether it applies to `codex exec` is not stated, and the execute skills do not use it.

**Prompting it.** OpenAI's 6.3 guide says to start with the existing prompt, then remove broad instructions about formatting, coding style and frontend design one at a time, comparing on the same tasks. The rest of its advice, plus OpenAI's posts on GPT-6 and 6.2 (*inferred* to carry over to 6.3):
1. **Say what finished means, up front.** GPT-6 Astra could stop at a first implementation and come back for review. If the job includes running it, inspecting the result and fixing what fails, put that in the brief. Don't add a stop-for-review step you don't need.
2. **Don't tell it to run tests in general.** It already does; the same instruction leads to unnecessary testing. Name the exact verify command instead.
3. **Soften ask-first rules for safe work.** Strong boundary wording written for older models can make it stop where you would want it to continue.
4. **Point to docs by situation**, not "read all of these before every edit".
5. **Fan-out:** "use subagents as needed" gives permission without forcing a split (6.2 guide).
6. **State what the reviewer will check** (6.2 guide).

Snippets, verbatim from OpenAI. The first two come from the Codex system prompt, so Codex may already have them; they matter most in API code.

**Task completion (unattended work):**
> If your chosen approach creates an obstacle causing you to stop or pause work, change your approach within the task scope and continue unless the user's instructions, an applicable policy, or a genuine technical dependency independently requires that condition.

**Independent judgment (reviews, disputed findings):**
> When the user challenges your work, evaluate the feedback on its merits. If your reasoning still holds, defend it. If you’re unsure, investigate further. If you were wrong, acknowledge the specific mistake and correct it.

**Safe local tests (AGENTS.md; only where it is true of the repo):**
> The local tests use disposable fixtures and have no production access. Run them, fix failures caused by the requested change, and rerun affected tests without asking for approval at each step.

## GPT-6.1 Sol (added 2026-10-07)

Shipped 2026-09-29 (API changelog: "for complex coding and professional work at a lower cost than GPT-6 Astra"); slug `gpt-6.1-sol`. Codex changelog 2026-09-29: "near-Astra performance for complex work at a lower cost than Astra". Context 1,050,000, max input 922,000, max output 128,000 (model page, read 2026-10-08). Knowledge cutoff 2026-04-30; in Codex and ChatGPT Work the default context window is 500K and subscription usage has no long-context surcharge (model page, read 2026-11-16).

**Pricing per M (OpenAI pricing page, read 2026-10-08):**

| Tier | In / cached in / out | Over 272K input |
|---|---|---|
| Standard | $2.00 / $0.10 / $10.00 | $4.00 / $0.20 / $15.00 |
| Batch | $1 / $0.05 / $5 | $2 / $0.10 / $7.50 |
| Fast | $4 / $0.20 / $20 | $8 / $0.40 / $30 |
| Ultrafast | $12 / $0.60 / $60 | $24 / $1.20 / $90 |

Cached input is 5% of input (the 95% discount); the model page states prompts over 272K input tokens pay 2x input and cache rates and 1.5x output "for the full request". Pricing page, read 2026-11-16: 30-minute cache writes $2.50 and 12-hour writes $5.00 per M (12-hour prompt caching added 2026-10-20, writes 2.5x input). Codex-specific cached-input discount: not found in official docs.

**Efforts, per OpenAI** (latest-model guide and model page): `low`, `medium` (default), `high`, `xhigh`, `max`; `none` and `minimal` are not supported (start from `low` if a request used `minimal`); on `gpt-6-luna` (read 2026-10-08, codex-cli 0.160.0) `none` is accepted but `minimal` is rejected with a 400. `ultra`: not on the API model page; the Codex models page (2026-11-16) lists Ultra as a Codex effort (subagent split) and says Luna supports up to Max but not Ultra. Change effort mid-conversation with `configuration_update` items; keep `reasoning.effort` unchanged across requests to preserve the cache prefix. The probes below agree for `low`–`xhigh`.

**Ultrafast:** official as of 2026-10-08 — the Codex changelog says it "speeds up token generation with GPT-6.1 Sol in Codex and ChatGPT Work" (Pro $500 and eligible Enterprise/Edu plans), and the API changelog added it to the Responses API. The execute skills do not use it. Pricing page 2026-11-16: Ultrafast is listed only for gpt-6-astra ($60/$6/$300 per M; over 272K $120/$12/$450, US residency only) and gpt-6.1-sol ($12/$0.60/$60; over 272K $24/$1.20/$90), 6x Standard; none for Terra or Luna. Fast is 2x Standard on all four (Astra $20/$100, Sol $4/$20, Terra $2/$10, Luna $0.20/$1.00).

**Codex default (2026-10 read; the page now recommends GPT-6.2 Sol):** the Codex models page said to use GPT-6.1 Sol "when available to your account and client", and that with no model specified the app/CLI/IDE uses a recommended model. A claim that Sol became the Codex CLI default (0.161.0) is not confirmed in official text; the runner pins the model regardless.

**Prompting:** no official GPT-6.1 Sol-specific prompting guide found (OpenAI's latest-model guide is written mostly about Astra and says to evaluate prompts on your chosen model), so use the lean/outcome-first rules below. From that guide: ask for "clear, concise paragraphs" (the model leans toward detailed, formatted output); don't write tests for reversible, low-impact changes that mirror the implementation; for sustained work, say to complete all necessary work until the intended outcome is fulfilled; it is trained to split work across subagents, so prompt on when; user instructions take precedence over a skill's guidelines; use the Responses API for tool calling.

Verified with codex-cli 0.160.0:
- `codex exec -m gpt-6.1-sol` accepts `model_reasoning_effort` = `low`, `medium`, `high`, `xhigh` (each returned OK). `max`, `ultra`, and `none` were not probed.
- `spawn_agent` with model `gpt-6.1-sol`: the child rollout recorded `"model":"gpt-6.1-sol"` with `parent_thread_id` set to the parent session.

GPT-6.3 Astra (`gpt-6.3-astra`) is the Codex CLI default in codex-cli 0.177.4. Prompt 6.1 Sol with the lean/outcome-first rules below and pin effort explicitly.

## GPT-6.1 Terra (added 2026-10-27)

Announced 2026-10-26; slug `gpt-6.1-terra`. OpenAI: "rolling out now … to all Plus, Pro, Enterprise, and Edu users in ChatGPT Work and Codex. Developers can also access it through the OpenAI API as gpt-6.1-terra." Mid-tier model aimed at computer use and everyday work, between Luna and 6.1 Sol; replaces GPT-5.6 Terra.

- **Model page (read 2026-10-27):** "A fast, efficient model for visual reasoning, precise computer use, and clear, natural writing." Context 1,050,000, max input 922,000, max output 128,000, knowledge cutoff 2026-06-01. Efforts `none`, `low`, `medium` (default), `high`, `xhigh`, `max`.
- **Pricing per M (model page, read 2026-10-27):** $1 in / $0.05 cached / $5 out, half of 6.1 Sol; over 272K input, the whole request pays $2 / $0.10 / $7.50.
- **OpenAI's claims (own evals, not independently verified):** over 3x faster on tasks than Astra and 6.1 Sol; low-effort error rate on an internal test 16.7% vs 53.6% for GPT-5.6 Terra. OpenAI: "For the most complex coding tasks, GPT-6.1 Sol and GPT-6 Astra remain the better choice."
- **Verified (codex-cli 0.165.0):** `codex exec -s read-only -m gpt-6.1-terra` returned OK; the rollout recorded `"model":"gpt-6.1-terra"`, ~16K tokens for a one-line dispatch. Per-effort acceptance for `none`, `low` and `max` not probed.
- **Role-table status:** `build` serves Terra only when the owner names it, and `mech` has no dispatcher. `codex exec` accepted Terra at `medium`, `high` and `xhigh` (codex-cli 0.165.0; rollouts recorded the model and effort). `spawn_agent` with Terra is unprobed. Watch-item: no measured execute-skill run on Terra yet, and OpenAI says 6.1 Sol / Astra remain better for the hardest coding. GPT-5.6 Terra rubber-stamped as a breadth reviewer; that was a different model, so re-check rather than assume it carries over.
- **Prompting:** no Terra-specific guide found; use the lean/outcome-first rules below and pin effort explicitly. Re-checked 2026-11-16, still none. Codex models page: Terra needs Codex CLI 0.159.0 or later and is not listed for the IDE extension. Latest-model guide: Terra supports `none` (Astra and 6.1 Sol do not).

## Model landscape check 2026-11-16 (history; superseded by the 2026-12-21 check above)

- Roster unchanged: Astra, 6.1 Sol, 6.1 Terra, Luna (Astra is "Recommended default" in the API catalog). `gpt-6-cyber` and `gpt-6-rosalind` are restricted, not general coding models.
- Codex CLI 0.169.0; Terra was added to the model catalogs in 0.165.0/0.166.0.
- Luna: the Codex models page says "start with High"; the `light` role pins `medium`. Re-sweep before changing it.

## GPT-6 Sol and GPT-6 Luna (added 2026-09-23; historical — Sol superseded by GPT-6.1 Sol, do not dispatch `gpt-6-sol`; Luna has the `light` role but no current dispatcher, see the model table below)

Released 2026-09-22; listed in the Codex model cache (codex-cli 0.156.0) as `gpt-6-sol` and `gpt-6-luna`. Both: 1.05M context (922K max input), 128K output, same >272K-input surcharge as Astra (2× input / 1.5× output on the whole request).

| | `gpt-6-sol` | `gpt-6-luna` | for reference |
|---|---|---|---|
| Price in / cached / out per M | $2 / $0.20 / $10 | $0.10 / $0.01 / $0.50 | 5.6 Sol $4/$20; Astra $10/$50 |
| Knowledge cutoff | 2026-04-20 | 2026-05-18 | Astra 2026-04-30 |
| Efforts | `none`–`max`, default `medium` | `none`–`max`, default `medium` | Astra rejects `none` |
| Positioning | Balanced interactive + agentic coding; OpenAI claims ~half the mistakes of 5.6 Sol ("Astra-level reliability") | High-volume focused work: extraction, summarization, lookups | — |

No measured GPT-6 Sol run was recorded. Browser QA runs on Astra in fresh read-only dispatches. GPT-5.6 Sol and Terra pins are superseded; the measured GPT-5.6 results below remain historical evidence to re-check on a real GPT-6 run.

**Prompting:** OpenAI publishes no Sol/Luna-specific behavior deltas; its latest-model guidance is Astra-specific. Historical note for GPT-6 Sol; if the owner names Sol, prompt GPT-6.1 Sol (section above) with the GPT-5.6 lean/outcome-first rules below, and pin effort explicitly — its default is `medium`, not `high`. API: with Chat Completions, function calling works only at `reasoning_effort: "none"`; tool use with reasoning needs the Responses API.

## GPT-6 Astra (added 2026-09-04; superseded by GPT-6.3 Astra, history except where noted)

Released 2026-09-03. Slug `gpt-6-astra`, one snapshot. 1.05M context (922K max input), 128K output, knowledge cutoff 2026-04-30. The execute skills no longer read `~/.codex/config.toml`; they resolve hand-pinned `judge`, `build`, `mech`, and `light` roles from `resolve-model.sh`.

**Where it beat GPT-5.6 Sol in the earlier comparison:** Terminal-Bench 4.0 57.7% vs 37.3%; ~70% fewer output tokens for the same work; hallucination rate roughly halved. The expectation that this would make Astra cheaper per build by reducing fix rounds was not borne out. Re-check the comparison against GPT-6.1 Sol.

**Where Sol still wins:** price per token. GPT-6.3 Astra is $8/$40 per M in/out vs GPT-6.1 Sol's $2/$10 (read 2026-12-21; GPT-6 Astra was $10/$50), and requests over 272K input tokens pay 2× input / 1.5× output on the *whole* request. `execute`'s Astra builder, the default, builds through `judge` at low, medium or high. Price and quota do not decide the Codex model.

**Recommended split (current):**

| Role | Model | Effort |
|---|---|---|
| Build + fix rounds (Terra, only when the owner names it) | `build` = `gpt-6.1-terra` | `high`, never `ultra`; resume the build session for fixes |
| Build + fix rounds (Sol, only when the owner names it) | `build` with `--model gpt-6.1-sol` | `high`; resume the build session for fixes |
| Build + fix rounds (`execute` Astra builder, the default) | `judge` = `gpt-6.3-astra` | `low` for precise/mechanical tasks, `high` for hard or high-risk tasks, `medium` otherwise; record in `efforts.md`; resume for fixes, never `xhigh` or above |
| Per-task review (Codex reviewer family; not on Astra-built work) | `judge` = `gpt-6.3-astra` | `medium`, fresh thread, one turn, read-only (`shared/reviewer.md`) |
| Final whole-branch review (Codex reviewer family; not on Astra-built work) | `judge` = `gpt-6.3-astra` single seat | `high`, fresh thread, one turn, read-only (`shared/adversarial-review.md`) |
| Plan review and adversarial diff review by the default pair | `judge` = `gpt-6.3-astra` + Opus 5.6 in parallel | `high`, fresh thread, one turn, read-only (`shared/adversarial-review.md`) |
| Design and build (`execute-high-stakes`) | `judge` = `gpt-6.3-astra` | `high`; design is one read-only turn, revisions and fixes resume their own session. Neon or Fable, with Opus, challenges and signs off |
| `review-loop` | `judge` = `gpt-6.3-astra` | `xhigh`, input capped ~200K |
| Test-plan augmenter (`execute-high-stakes`) | `judge` = `gpt-6.3-astra` | `medium` |

`execute` runs plan and final reviews with one reviewer from the family the owner picks, subject to the collision rule in `shared/reviewer.md` (task / plan and final seats in `shared/lineup.md` — Gemini: Neon at high / Neon at xhigh; Codex: Astra at medium / Astra at high; Claude: Opus / Fable), not the Astra + Opus pair; the pair stays the default for other shared adversarial reviews, and `execute-high-stakes` pairs Opus with the sign-off seat its owner picks (Gemini Neon or Claude Fable). Fable is the Claude family's final reviewer and the fallback for Gemini builds and review seats.

In `execute-high-stakes`, Astra designs, and builds unless the owner names Terra or Sol.

Depth/breadth decorrelation (historical): the retired two-seat Codex per-task review paired depth on 6.1 Sol at `high` with breadth on 6.1 Terra at `medium`. A comparison tested effort-only decorrelation with GPT-5.6 Sol `xhigh` depth and GPT-5.6 Sol `medium` breadth, where breadth caught defects that depth missed. No current skill runs a breadth reviewer.

**Behavior deltas that change the brief (from OpenAI's GPT-6 Astra guidance; the 6.3 guide neither repeats nor withdraws them):**
1. **Asks more questions.** Astra pauses to ask when input "could materially change the result". In an unattended runner dispatch there is nobody to answer — include the autonomy block from the snippet library and state the decisions it may make itself.
2. **Delegates less.** Astra spawns subagents less often than Sol. If you want fan-out inside the dispatch, say so explicitly; Ultra-style behavior is no longer implicit.
3. **Tests thoroughly by default, including browser testing.** Good for builds, wasteful for one-line fixes — scope verification in the done-when ("run the affected test file only").
4. **Prefers code execution over `apply_patch`** at higher effort. Expect scripts, not just diffs; sandbox settings matter more.
5. **Verbose, heavily formatted output** (lists, tables, Markdown; OpenAI says 6.2 Astra gets to the point sooner, so test 6.3 without this). Pair every dispatch with the concise-output snippet or reviewer output balloons.
6. **More sensitive to instructions in skills/AGENTS.md.** Stronger general instruction following, but it will also honor stale or contradictory lines in loaded skill files that Sol ignored — audit them before blaming the model.

**Hard breaks:** `reasoning_effort = "none"` is rejected (start at `low`); `temperature` / `top_p` / `logprobs` rejected or ignored; tool calling needs the Responses API; `prompt_cache_retention` → `prompt_cache_options.ttl: "30m"`; no Realtime/Assistants/fine-tuning/embeddings; text-only output. The 0.153.x in-session picker did not show Astra; the runner now pins it by role.

**New API-side capabilities:** async tool calls (`async: true` on a function; model keeps reasoning while the tool runs), mid-turn steering over WebSocket, and changing reasoning effort mid-conversation while keeping the cache. The old `codex-reply` effort limit was a removed-MCP artifact; `codex exec resume` accepts effort per turn.

**Context:** Astra introduces retrieval over earlier turns — prior content is indexed and surfaced verbatim rather than lossily summarized at compaction. Combined with the 272K surcharge, set `model_auto_compact_token_limit` around 200K (codex-cli 0.156 ignores the bare `auto_compact_token_limit` key with an "unrecognized configuration setting" warning) rather than letting sessions drift past the threshold.

**Effort ladder on Astra, verified with codex-cli 0.153.4:** `low`/`medium`/`high`/`xhigh`/`max` are the API-supported values; `ultra` is also accepted through Codex (the CLI records and sends it, the run completes) — it is Codex's client-side parallelism mode layered on `max`, so "Max is depth, Ultra is parallelism" still holds. `none` returns HTTP 400 (`Unsupported value: 'none' is not supported with the 'gpt-6-astra' model`). Pro mode remains Responses-API-only. The removed MCP did not expose it.

**Gating:** "Critical" cyber-capability threshold. Enterprise orgs have it off by default (admin enables in the console); restricted variants decline offensive-security tasks; elevated access is via the Daybreak / Trusted Access programme. Irrelevant to normal build work, relevant if a security-review dispatch suddenly refuses.

## Model selection (current role table)

| Pick | When | Notes |
|---|---|---|
| **6.1 Sol** (`gpt-6.1-sol`) | Only when the owner names it as builder. The plugin prefers Astra at lower effort | Dispatched with `--model gpt-6.1-sol` on `build` |
| **Astra** (GPT-6.3, `gpt-6.3-astra`) | All default Codex work: plan/adversarial review paired with Opus 5.6; `review-loop`; both Codex reviewer seats; design and test-plan augmentation in `execute-high-stakes`; builds/fixes in `execute` as the default builder and in `execute-high-stakes` at `high` | `judge` = `gpt-6.3-astra`; builds/fixes use low/medium/high and resume; reviews stay fresh single turns; 4× Sol's per-token price (pricing read 2026-12-21) |
| **6.1 Terra** (`gpt-6.1-terra`) | Only when the owner names it as builder. Its case is speed, and that case is shrinking. Announced 2026-10-26; OpenAI keeps 6.1 Sol / Astra for the hardest coding | `build`/`mech` = `gpt-6.1-terra`: builds/fixes in `execute` and `execute-high-stakes` when named; build/fix sessions resume. $1 / $0.05 cached / $5 out per M (model page 2026-10-27); efforts `none`–`max`, default `medium` |
| **Luna** (`gpt-6-luna`) | `light` role, no current dispatcher | $0.10 in / $0.01 cached / $0.50 out per M; >272K input reprices 2x/1.5x. Dated reads 2026-10-08, codex-cli 0.160.0: efforts `none`-`max` accepted, `minimal` rejected (400); one-line dispatch ~11.9K tokens at every effort |
| **Sol** (`gpt-6-sol`) | Superseded by 6.1 Sol | Historical |
| **GPT-5.6 Sol** (`gpt-5.6-sol`) | Superseded by GPT-6 Sol | Earlier measurements below remain historical |
| **GPT-5.6 Terra** (`gpt-5.6-terra`) | Superseded by GPT-6 Sol | Earlier latency comparisons remain historical |
| **GPT-5.6 Luna** (`gpt-5.6-luna`) | Superseded; already effectively retired | Historical only |

All: 1.05M context, 128K max output.

**Per-task settings:**

| Task | Setting |
|---|---|
| Build / resumed fixes (`execute-high-stakes`) | Astra `high`; Terra or Sol, when named in either skill, also `high` |
| Build / resumed fixes (`execute` Astra builder, the default) | Astra `low` for precise/mechanical work, `high` for hard or high-risk tasks, `medium` otherwise |
| Per-task review (Codex reviewer family) | Astra `medium`, fresh read-only thread, one turn; never on Astra-built work |
| Build / fixes (`execute` with a Claude builder) | Tiered: Haiku 5.5 simple, Sonnet 5.6 standard, Opus 5.6 hard, escalating one tier on failed review up to Opus; Opus-first: Opus by default, Sonnet for simple tasks; dispatched without an effort setting |
| Plan review, adversarial review, final gate | Default Astra `high` + Opus 5.6, fresh read-only, one turn each, never on Astra's own work; `execute-high-stakes` challenges and signs off with Neon or Fable + Opus; `execute` uses one seat from the chosen reviewer family (Codex family: Astra `high`); `review-loop` uses Astra `xhigh` for each review round |
| Hard architecture and design | Astra `high` in one read-only turn (`execute-high-stakes` Phase 1) |
| Test-plan augmenter (`execute-high-stakes`) | Astra `medium` |
| Quick mechanical checks | Astra `low` |
| Browser work | Astra `low`/`medium`, fresh read-only dispatch |

**Redundancy patterns — gated by time and need, not automatic:**
- **Best-of-N:** for genuinely hard problems, 2–3 independent attempts judged/merged. Reserve it for design and architecture decisions, where one better choice pays for the extra attempts. Not for routine builds.
- **Ultra only when the task truly decomposes** (Max = depth, Ultra = parallelism). MCP-era history, superseded: `codex-reply` could not override effort, so an `ultra` build thread made every subsequent fix round `ultra` too, and fix rounds cost more than the builds they were fixing. `codex exec resume` now accepts effort per turn. The removed MCP's ~1800s no-progress abort also wasted time on long silent Ultra dispatches.
- **One second-stage review, thresholded.** A depth review after each build is right; an *unbounded* one is not. Give every Codex (Astra) reviewer a severity threshold (only Critical/High actionable); Opus reviewers instead report coverage-first and the orchestrator applies the threshold. Require a concrete failure scenario per finding — without it, reviewers always find one more Medium and each extra round costs a full review plus a full fix.

**What unlimited tokens do NOT change:** lean prompting (verbose scaffolding degrades quality independent of cost), no blanket `max` (overthinks routine work and wastes wall-clock — compare against `xhigh`), and Ultra/task-shape matching.

**Skill implication:** the execute skills' round caps exist for good reasons — don't strip them to spend more. In GPT-5.6-era runs, builds were a small part of Codex time while fix rounds and depth reviews dominated. Those fix rounds inherited build effort through the removed MCP; `codex exec resume` now accepts effort per turn. The reviewer's severity threshold still sets round count. A breadth reviewer that returns PASS while the depth reviewer drives every failure is not free even when its tokens are — it still gates the round. Re-check this measured cost shape on a GPT-6 run through the runner.

**Fast mode is `service_tier` in `~/.codex/config.toml`, and Codex upgrades reset it.** An upgrade can silently reset `service_tier` and `model_reasoning_effort` to their defaults. Re-check both after any `codex update`.

## The effort dial — six levels + two modes

Effort levels (generic ladder; GPT-6.1 Sol does not support `none` or `minimal`, and Astra rejects `none`): `none` / `low` / `medium` / `high` / `xhigh` / `max`. Two separate dials: which model, and how hard it thinks. On top of effort sit two modes:

- **Pro mode** (`reasoning.mode: "pro"`; not on GPT-6.3 Astra): extra model work before a single final answer. Stacks on any effort level; keep the same model slug — there is no separate "Pro model". Use when quality matters more than latency: high-value code review, complex optimization, deep analysis with clear criteria.
- **Ultra**: multi-agent parallelism — decomposes the task and spawns coordinating subagents (4 by default), each with its own reasoning/output stream. **"Max is depth, Ultra is parallelism."** Ultra on a sequential task creates idle workers and wasted streams.

**Decision hierarchy (stop at first match):**
1. Work splits into independent parts → **Ultra** (unprobed on 6.1 Terra and 6.1 Sol: only low–xhigh verified on Sol and `medium`/`high`/`xhigh` on Terra, so never send `ultra` to either until probed)
2. One deep problem that must stay whole → **Max** (or `xhigh` + Pro, not on GPT-6.3 Astra)
3. Multiple steps, sources, or tradeoffs → **`high` / `xhigh`**
4. Otherwise → **`medium`**

The working defaults are GPT-6.3 Astra at `low`/`medium`/`high` by task for `execute` Astra builds and resumed fixes, GPT-6.3 Astra at `high` for `execute-high-stakes` builds and fixes, and Astra at `medium` for test-plan augmentation and Codex-family per-task reviews. Terra and Sol, when named, build at `high`. Astra plan/adversarial reviews use `high`; `execute`'s Astra builds/fixes never use `xhigh` or above. With a Claude builder, `execute` uses Haiku, Sonnet or Opus through Claude Agent, without an effort setting. Still don't blanket-max everything: higher effort is not better on easy tasks, and Ultra mismatched to sequential work is slower, not smarter.

## Lean / outcome-first prompting — the big GPT-5.6 shift

GPT-5.6 does more with less instruction. Prompts tuned for GPT-5.5 **actively hurt** results. OpenAI's internal testing: leaner system prompts improved eval scores ~10–15% while cutting tokens 41–66%. The rules:

1. **State each instruction exactly once.** Repetition and ALL-CAPS emphasis are noise, not reinforcement.
2. **Destination over route.** Specify the end state, not the steps: *"Fix the pagination bug in src/api/users.rs. Done when: existing tests pass and a new regression test covers the edge case."*
3. **Explicit stopping conditions.** "All tests pass with no new warnings" beats procedural checklists.
4. **Delete non-behavioral content**: process narration, style rules a linter already enforces, encouragement padding, examples that merely restate rules.
5. **Expose only the tools relevant to the task.** Keep examples/style guidance only when they encode a real product requirement.
6. **Don't re-add GPT-5.5-era continuation nudges.** Codex autonomously resumes after tool failures, chains multi-file edits, and spawns subagents when beneficial — "keep going until done" instructions are now noise. Exception: Astra can stop early, so define what done means (6.3 section).

Migration method for old prompts/AGENTS.md: baseline evals → remove instruction groups one at a time → re-eval → add back only what regresses.

**AGENTS.md audit — keep:** architectural constraints not inferable from code, non-obvious conventions ("we use `anyhow` not `thiserror`"), security boundaries, domain terminology. **Remove:** step-by-step workflows, linter-enforced style, process narration, restatement examples.

## Snippet library (verbatim from OpenAI)

**Autonomy / approval boundary (the one block most Codex dispatches need):**
> For requests to answer, explain, review, diagnose, or plan, inspect the relevant materials and report the result. Do not implement changes unless the request also asks for them. For requests to change, build, or fix, make the requested in-scope local changes and run relevant non-destructive validation without asking first. Require confirmation for external writes, destructive actions, purchases, or a material expansion of scope.

**Concise output (pair with `text.verbosity: low|medium|high` in API code):**
> Lead with the conclusion. Include the evidence needed to support it, any material caveat, and the next action. Omit secondary detail and repetition.

Alternative: *"Keep all required facts, decisions, caveats, and next steps. Trim introductions, repetition, generic reassurance, and optional background first."*

**Tone:**
> State the answer directly. If the user reports a problem, acknowledge the specific issue before giving the next step. Use reassurance only when it is relevant. Omit generic praise and unnecessary sign-offs.

**Programmatic tool calling (PTC) routing template** (for bounded filter/aggregate/validate stages):
> Use Programmatic Tool Calling for [bounded stage] using only [eligible tools]. Run independent calls concurrently when safe. Use only documented tool input and output fields. Process and reduce the intermediate results, then emit exactly [output schema], including the evidence needed for the final answer. Stop when [condition] is met. Retry transient failures at most [R] times. Do not repeat completed calls or perform side-effecting actions. If a required result is still missing, return a clear structured failure. Use direct tool calls for [semantic judgment, approval, or final validation].

Avoid PTC when: one call suffices, intermediate outputs are small, results may change the model's next decision, actions need approval, or citations must survive to the final output.

## Codex dispatch through the runner

- `codex-run.sh` resolves the role through `resolve-model.sh` and pins model, effort, sandbox, and cwd for every dispatch. Never pass `none` to Astra; it is rejected.
- For browser work, `codex-run.sh --browser <DIR>` passes `-c` overrides that set `mcp_servers.chrome-devtools.default_tools_approval_mode="approve"` and the server's `--workspace=<DIR>`; MCP runs outside Codex's read-only sandbox, while screenshots can be saved only within that workspace root. The server also uses `--isolated` for a fresh Chrome profile and `--headless` to avoid opening windows.
- Continue an existing thread with `codex exec resume` via `codex-run.sh --resume` (keeps context). Resume accepts `model_reasoning_effort` per turn. The old `codex-reply` limit was an artifact of the removed MCP's `threadId` + `prompt` schema.
- `codex exec` is non-interactive; the sandbox passed to `codex-run.sh` is the permission boundary.
- A Codex dispatch is one complete outcome-first brief: goal, hard constraints/boundaries, done-when criteria, and what NOT to touch. Codex is persistent — under-specified boundaries mean it can keep going in a direction you didn't want. Scope boundaries in the brief matter more than process instructions.
- Fast mode is still the global `service_tier` in `~/.codex/config.toml`, not a per-dispatch parameter — **do not try to set it per dispatch.** Tested on 0.146.0: passing `-c 'service_tier="fast"'` succeeds, but so does `-c 'service_tier="bogus_tier"'`, which means the per-dispatch value is ignored. There is no way to spend the fast tier selectively.
- API-only features (Responses API): `reasoning.mode: "pro"` (not supported on GPT-6.3 Astra; remove it), `reasoning.context` (persisted reasoning across turns, default `all_turns`), explicit prompt caching (mark stable prefixes; 30-minute writes 1.25x input, 12-hour writes 2.5x input; cached reads are 5% of input on 6.3 Astra, 6.1 Sol and Terra, 10% on GPT-6 Astra and Luna (pricing page, 2026-12-21) — place stable instructions before per-request data).
- **Aborted work is usually already on disk.** In observed aborts, Codex's edits had landed before the transport error. Verify the working tree before re-running anything; treating an abort as "nothing happened" duplicates work.
- **Threads expire.** `Session not found for thread_id` after a long gap (e.g. overnight) can require a fresh thread carrying the spec and current diff. Never move implementation to a Claude subagent, which silently changes which model wrote the code.

**Removed MCP history (superseded):** Unpinned calls used the MCP server's `~/.codex/config.toml` defaults; that line could drift between models. The removed `codex-reply` schema could not change effort on a resumed thread. The following termination behavior was seen with the MCP server:

- **120s foreground cap.** A dispatch that runs longer returns a tool_result saying "still running after 120s… moved to the background as task `<id>`". That result is **not** completion — real completion arrives later as a task notification referencing that id. Measuring tool_use→tool_result instead of the notification understates Codex time on affected calls. (Not universal: some runs block in the foreground instead.)
- **~1800s no-progress abort.** A dispatch silent for ~30 minutes is killed by the MCP layer. It still consumes its full wall time before erroring. Long silent `ultra` reasoning is the main way to trip it.

## Anti-patterns

| Old habit | Why it fails on GPT-5.6 |
|---|---|
| GPT-5.5-style "continue until done / don't stop" nudges | Codex is autonomous by default — this is noise that degrades output. For Astra, define what finished means instead |
| Repeating an instruction for emphasis | Lean-prompt rule: state once; repetition hurt eval scores |
| Prescribing step-by-step process | Outcome-first: give destination + done-when; Codex plans the route |
| Ultra on sequential work | Idle subagents, multiplied token streams, no speedup — use Max |
| Blanket `max` effort everywhere | Diminishing returns; compare against `xhigh`; effort is a per-task dial |
| Switching to a "Pro model" slug | Pro is `reasoning.mode`, same model slug; GPT-6.3 Astra has no Pro mode |
| Verbose AGENTS.md with workflow narration | Audit down to constraints, conventions, security boundaries |
| Prose-level permission requests | Set the sandbox on `codex-run.sh`; `codex exec` is non-interactive |
| Dispatching Astra without an autonomy block | Astra stops to ask questions nobody in an unattended runner dispatch can answer |
| Assuming Astra will fan out on its own | It delegates less than Sol — request subagents explicitly |
| Letting an Astra session drift past 272K input | Whole request repriced at 2× input / 1.5× output |
| Dispatching outside `codex-run.sh` | The runner pins the role's model, effort, sandbox, and cwd |

## Sources
- https://developers.openai.com/api/docs/guides/latest-model/gpt-6.3-astra (6.3 migration and prompting, read 2026-12-21)
- https://developers.openai.com/api/docs/models/gpt-6.3-astra and https://developers.openai.com/api/docs/models/gpt-6.2-sol (read 2026-12-21)
- https://developers.openai.com/api/docs/guides/persistent-reasoning and https://developers.openai.com/api/docs/deprecations (read 2026-12-21)
- https://developers.openai.com/blog/rethinking-skills-and-prompts-for-gpt-6-astra (GPT-6 Astra; undated)
- https://learn.chatgpt.com/guides/prompting-gpt-6-2-astra.md (6.2 family; no 6.3 version found 2026-12-21)
- https://developers.openai.com/api/docs/models/gpt-6-sol and https://developers.openai.com/api/docs/models/gpt-6-luna (limits, pricing, efforts)
- https://techcrunch.com/2026/09/22/openai-launches-gpt-6-sol-and-luna/ (launch, 2026-09-22)
- https://developers.openai.com/api/docs/models/gpt-6-astra (Astra model page: limits, pricing, efforts)
- https://openai.com/index/gpt-6-astra/ (launch post, 2026-09-03)
- https://codex.danielvaughan.com/2026/09/04/gpt-6-astra-codex-cli-integration-guide-critical-cyber-threshold/ (Codex CLI integration, 272K surcharge, gating)
- https://developers.openai.com/api/docs/guides/latest-model (official model guidance)
- https://codex.danielvaughan.com/2026/07/26/gpt56-outcome-first-prompting-lean-system-prompts-codex-cli-agents-md-strategy/
- https://www.developersdigest.tech/blog/gpt-5-6-sol-terra-luna-developer-guide
- https://www.u7buy.com/blog/gpt-5-6-reasoning-modes-explained/
- https://developers.openai.com/api/docs/models/gpt-6.1-sol (6.1 Sol limits, efforts, long-context rule, read 2026-10-08)
- https://developers.openai.com/api/docs/pricing (6.1 Sol Standard/Batch/Fast/Ultrafast rates, read 2026-10-08)
- https://developers.openai.com/api/docs/changelog (6.1 Sol release 2026-09-29; Ultrafast in the Responses API)
- https://learn.chatgpt.com/docs/changelog (Codex: 6.1 Sol 2026-09-29, Ultrafast 2026-10-08)
- https://learn.chatgpt.com/docs/models (Codex model guidance)
- https://openai.com/index/introducing-gpt-6-1-terra/ (6.1 Terra launch post, 2026-10-26)
- https://developers.openai.com/api/docs/models/gpt-6.1-terra (6.1 Terra limits, efforts, pricing, read 2026-10-27)
- https://x.com/OpenAI/status/2114780720170164735 (6.1 Terra availability and API slug, 2026-10-26)
- https://www.bleepingcomputer.com/news/artificial-intelligence/openai-launches-gpt-61-terra-with-3x-faster-ai-agents-50-percent-lower-pricing/ (6.1 Terra pricing and speed claims)
- https://9to5mac.com/2026/10/26/openai-upgrades-chatgpt-and-codex-with-new-gpt-6-1-terra-model/ (6.1 Terra in Codex)
- https://developers.openai.com/api/docs/models
- https://developers.openai.com/api/docs/models/gpt-6.1-terra
- https://developers.openai.com/api/docs/models/gpt-6-luna
- https://learn.chatgpt.com/docs/models
- https://learn.chatgpt.com/docs/changelog
