# Prompting Claude Sonnet 5.6 and Haiku 5.5 (subagent playbook for the Claude orchestrator)

Purpose: how the orchestrator (whichever model runs the session; Opus 5.6 recommended) should choose Sonnet 5.6 (`claude-sonnet-5-6`, released 2026-12-21) or Haiku 5.5 (`claude-haiku-5-5`) over other models, pick effort levels, and write prompts for their workers — as Agent-tool/Workflow subagents or API code. Sourced from Anthropic's Sonnet 5.6 prompting guide, what's-new page and migration guide, plus the effort, pricing and models pages, all read 2026-12-21. Haiku 5.5 is still the newest Haiku; its sections date from the 2026-10-08 read except where noted. Sections marked "from the 5.5 guide" are not restated for 5.6. The filename is kept for existing references. Companion to `OPUS5-PROMPTING.md`.

**Moving from Sonnet 5.5, the three that bite:** the default effort dropped from `high` to `medium`; `thinking: {type:"between_tools"}` now returns a 400; editing earlier turns returns a 400 by default. Anthropic's advice: "Run your existing prompts first. Then, add text from this guide only where you see the behavior it describes."

## When to use Sonnet 5.6 / Haiku 5.5 vs the other models

**Plugin default — override in your own CLAUDE.md: cost is NOT a factor — assume unlimited tokens. Opus 5.6 is the default worker model.** Sonnet 5.6 is chosen only when it wins on a *non-cost* axis. With cost removed, its remaining advantages are speed/latency and rate-limit headroom (Sonnet and Opus draw from separate rate-limit buckets). Sonnet 5.6 shares its rate limits with Sonnet 5.5.

| Pick | When (cost ignored) |
|---|---|
| **Opus 5.6** | **Default for everything substantive**: coding, agentic loops, research, review, analysis, writing. Use `low`/`medium` effort for quick work instead of downgrading the model; `medium` is its default |
| **Opus fast mode** | When Opus intelligence is needed but output speed matters. On the Claude API this is still Opus 5.5 with `speed:"fast"`; on Foundry, deploy `claude-opus-5-5-fast` and leave `speed` out; Opus 5.6 has it only on Claude Models on Google Cloud. $8/$40 per MTok (Google sets its own price on the Google-managed version) |
| **Sonnet 5.6** | Latency-sensitive interactive paths where even low-effort Opus feels slow; wide parallel fan-outs (many concurrent subagents) where per-agent intelligence isn't the constraint and Opus rate limits would throttle throughput; and the build workhorse in `execute` with Claude builders (Tiered standard tier and Opus-first simple tier). Anthropic: "the best combination of speed and intelligence for well-scoped coding, agent, and enterprise workloads" |
| **Haiku 5.5** | Small, bounded tasks that stay under 100K input tokens (price step above it, see below); the simple tier in the Tiered Claude mode of `execute`; high-volume classification, extraction, routing, lookups (Anthropic's positioning) |
| **Fable 5.2** (`claude-fable-5-2`, $8/$40, default `high`) | The single hardest reasoning / longest-horizon problems, when Opus 5.6 at higher effort falls short. It cannot read Opus 5.6 or Sonnet 5.6 thinking blocks, so an escalation from either starts without their reasoning; restate the findings. Fable 5.1 ($10/$50) is superseded |

Rule of thumb: before reaching for Sonnet, ask "would Opus 5.6 at `low` or `medium` effort solve the speed concern?" — usually yes. Sonnet's niche is throughput, not savings. Switching a conversation from Opus 5.6 down to Sonnet drops the prior reasoning; Sonnet 5.6 → Opus 5.6 keeps it, and Opus 5.6 is the only other model that reads Sonnet 5.6 blocks.

## Effort levels — the cheat sheet

Effort (`output_config: {effort: ...}`) controls total token spend — thinking, tool-call count, and preamble. It is a behavioral signal, not a hard budget. Levels on both models: `low`, `medium`, `high`, `xhigh`, `max`.

| Level | Sonnet 5.6 (default `medium`; 5.5's was `high`) | Haiku 5.5 (default `medium`) |
|---|---|---|
| `low` | Scoped/mechanical subagent work, chat, latency-sensitive work, and anything that ran with thinking off. Checks its work less; costs less than `medium` and, per Anthropic, often still beats Sonnet 5.5 | Cheapest: chat, short tool tasks, simple high-volume. In long agent prompts more likely to skip a search, stop early, or skip a check |
| `medium` | Start here | Start here for most work, including agentic coding |
| `high` | When `medium` isn't enough; also when an agent stops searching too early | Knowledge work, longer agent tasks, strict instruction following |
| `xhigh` / `max` | Try `xhigh` after `high`; `max` last, since it can use many more tokens for no gain and can leave an empty answer | Only where evals show a gain; Anthropic says also compare performance, cost and speed with Sonnet 5.6 |

**Cross-model comparison (what "effort" means per model):**
- Sonnet 5.6: default `medium`, so requests that never set effort drop a level on migration. Set `high` explicitly to stay there. Levels are recalibrated against 5.5: run a fresh sweep rather than copying settings. It works more thoroughly than 5.5 and cost about 10% more at default levels in Claude Code (Anthropic's test).
- Haiku 5.5: first Haiku with effort; default `medium`.
- Opus 5.6: default `medium`, recalibrated against 5.5; `xhigh`/`max` only with measured gains. Thinking can't be disabled.
- Fable 5.2: default `high` (API); most of the capability gain is already at `high`; `low` beats past models; `xhigh` only for measured gains on the hardest long-running work.
- When benchmarking across models, match by observed thinking length, not effort name.

**Effort rules that bite:**
- Thinking counts against `max_tokens`; tight budgets produce all-thinking + truncated answer (`stop_reason: "max_tokens"`, treat as failed). On Sonnet 5.6 raise the limit as far as 128,000 and stream; long coding tasks occasionally reach it at `high` and `xhigh`, and `max` can use it all. On Haiku 5.5 a small limit can stop after a thinking block with no text.
- **Hold effort constant within a conversation** — changing the top-level value between requests invalidates the prompt cache. Per-message effort (beta header `mid-conversation-output-config-2026-07-01`) keeps the cache, but returns 400 with Haiku 5.5 thinking disabled.
- To get less thinking, lower effort first. On Sonnet 5.6, `low` plus the minimal-thinking snippet below cut thinking tokens by more than half on chat and coding, at some cost in thoroughness. On Haiku 5.5, "answer directly" did not stop thinking.
- At `low`/`medium` on long agentic tasks both models may stop (Sonnet: from the 5.5 guide) and check in early. Raise effort, or add: *"Keep working until everything the user asked for is done, and only stop to ask when you can't go on without the user or before a risky step."*
- At `xhigh` on Haiku 5.5 in multi-turn chats it sometimes writes the whole answer in thinking and returns no visible text; check for empty replies.

## Dispatch parameters (API / config)

| Knob | Sonnet 5.6 | Haiku 5.5 |
|---|---|---|
| Model ID | `claude-sonnet-5-6` (Bedrock `global.anthropic.claude-sonnet-5-6`) | `claude-haiku-5-5` (fixed ID, no date suffix, no separate alias; Bedrock `anthropic.claude-haiku-5-5`) |
| Released / retirement | 2026-12-21 / not sooner than 2027-12-21 | 2026-10-07 / not sooner than 2027-10-07 |
| Thinking | Adaptive only, always on. `disabled` and `between_tools` → 400 at every effort level; `budget_tokens` is not accepted. Omit the field or send `{type:"adaptive"}`, and use `low` effort where thinking used to be off. A response can start with `thinking` blocks | Adaptive, on by default. `{type:"disabled"}` IS allowed, but only at low/medium/high (400 at xhigh/max). `budget_tokens` → 400 |
| Thinking display | Text between tool calls (more than a sentence or two) arrives as progress-update `thinking` blocks, empty at default `display:"omitted"`, so apps streaming it go quiet; use `display:"updates"` (beta `thinking-display-updates-2026-08-18`). `"summarized"` text arrives only after the reasoning ends | Thinking text omitted by default (empty field + signature); `display:"summarized"` shows it. Responses can begin with thinking blocks — select content by `type` |
| Sampling | Omit `temperature`/`top_p`/`top_k`; they return 400 | `temperature` must be `1`, `top_p` must be `0.99` (`1` also errors), any `top_k` → 400, both temperature and top_p → 400. Omit all three |
| Prefill | Last-assistant-turn prefill → 400; end `messages` with a user turn | Same, even with thinking off |
| `tool_choice` | `any` / `{type:"tool"}` → 400; only `auto`/`none`. Use `strict: true` tools or structured outputs | Forced `any` or a named tool is accepted, but the response starts with the tool call and has no `thinking` block. Prefer `auto` + prompt guidance when thinking should come first |
| Context / output | 1M window, 128K output, also on Batch (`output-300k-2026-03-24` has no effect) | 1M window (Haiku 4.5: 200K), 128K output (Haiku 4.5: 64K), 300K on Batch with the beta header |
| Tokenizer | Same as Sonnet 5's and 5.5's | Same newer tokenizer as Claude 4.7+: ~30% more tokens than Haiku 4.5 for the same text — re-baseline `max_tokens` and counts |
| Cache minimum | 512 tokens (Sonnet 5: 1,024) | not found in official docs read |
| Computer use | `computer_toolset_20260801` only; every earlier version → 400, Bedrock included | `computer_toolset_20260801` only on Claude API/Google Cloud; `computer_20250124` → 400 |
| Structured outputs and strict tools | Can end with `stop_reason:"schema_enforcement_failed"` (Bedrock: a 400); check before parsing, read JSON from the last `text` block, and allow about twice the expected output in `max_tokens`. Nonstandard keywords such as `nullable` → 400 | not checked |
| MCP and advisor | MCP connector names with a colon (`localhost:8080`) → 400. Sonnet 5.5 as advisor → 400; use Sonnet 5.6 or a listed Opus/Fable | not checked |
| Refusals | HTTP 200 with `stop_reason:"refusal"` (cyber, cryptanalysis, bio, frontier_llm, reasoning_extraction, general_harms). `cryptanalysis` is new and `bio` is broader than on 5.5. `fallbacks:"default"` sends both of those to Sonnet 5.5; `general_harms` and `reasoning_extraction` are never retried | Same mechanism; categories cyber, frontier_llm, bio, general_harms. No server-side fallback — handle client-side |
| Thinking blocks | Bound to model and account; editing the system prompt, tools or earlier turns → 400 by default. Keep conversations append-only and add instructions as a new message | Account-bound; invalidated if earlier turns change (400). Keep append-only |

**Pricing per MTok (pricing page; both models re-checked 2026-12-21, unchanged):**

| | Input | Output | 5m / 1h cache write | Cache read | Batch |
|---|---|---|---|---|---|
| Sonnet 5.6 (no long-context step; full 1M at standard price) | $2 | $10 | $2.50 / $4 | $0.10 | 50% off ($1 / $5) |
| Haiku 5.5, prompt ≤100K tokens | $0.10 | $0.50 | $0.125 / $0.20 | $0.01 | $0.05 / $0.25 |
| Haiku 5.5, prompt >100K tokens | $0.50 | $2.50 | $0.625 / $1 | $0.05 | $0.25 / $1.25 |

**Haiku's 100K step is per request, on the whole request:** "a request whose prompt is over 100,000 tokens pays higher prices", the prompt length counts all input tokens including cache reads and writes, and each request is priced on its own. So an agentic turn that re-sends a growing context crosses into the 5× price for its entire input and output. Haiku 4.5 was $1 / $5, for comparison. Priority Tier is not supported on Haiku 5.5 or Sonnet 5.6.

## Haiku 5.5 — when and how

- **Use for** small bounded tasks whose spec plus files fit comfortably under 100K input tokens (renames, boilerplate, config, docs, test scaffolding), and high-volume classification, extraction and routing. Anthropic also positions it for subagent tasks; in Claude Code use the lean `execute-skills-public:haiku-builder` agent, since a default subagent can start with a large context (tools, `CLAUDE.md`, skills). Keep it off long agentic loops: past 100K input the price steps 5× (inference: agentic turns re-send the whole context, so a long loop crosses it).
- **Effort:** keep the `medium` default for agentic work; `low` for pure classification/extraction; `high` when strict instruction following matters most. Raising `low`→`medium` roughly halved early stopping on long coding-agent prompts (and more than doubled output tokens per attempt), per Anthropic.
- **Search:** give today's date (`The current date is {{current_date}}.`). At low effort or with long system prompts add a nudge that training data ends well before today and to search. Anti-pattern: a blanket "search for any present-day factual question, regardless of how confident you are" made it search on half of prompts that needed none.
- **Thinking off + structured-output JSON** can make it skip a needed tool call. Use adaptive thinking, drop `output_config.format`, or force the call with `tool_choice`. If thinking must stay off: *"The JSON output format applies to your final answer only. When you need a tool, call it first..."*
- At `low`/`medium` it can report code changes done without a real check; Anthropic provides a verification paragraph on its Haiku 5.5 prompting page — paste from there rather than from memory.
- Reasoning-like text can leak into replies, more with thinking off or low effort; fix with adaptive thinking at `medium`.
- Existing Haiku 4.5 prompts "should perform well without changes". Haiku 5.5 benchmark figures: not found in official docs read.

## Behavioral notes (Sonnet 5.6)

1. **Asks more questions than you may want, and sometimes makes changes or sends messages nobody asked for.** Use the two paired snippets below.
2. **Follows formatting rules very closely.** With Anthropic's minimize-Markdown prompt it almost never used a list. Re-check formatting rules written for earlier models; a "no tags, footnotes or markup" rule can also suppress citations.
3. **Can leave important details out of its final report** (final-report snippet). For delegated work this matters: check the report against the diff.
4. **Can search too long** (mostly at `max`, until the context overflows) or stop too early when an answer is hard to find. Limit the first with the web-research snippet; raise effort for the second.
5. **Can make many tool calls before saying anything.** The plan-first snippet in `OPUS5-PROMPTING.md` is the same text Anthropic gives for Sonnet.
6. **May drop a format or persona rule when a user pushes.** Put such rules in the system prompt.
7. **Long agent runs:** use compaction rather than clearing old thinking and tool results, which can cost several times as much. It can lose file paths in summaries and repeat actions after an interruption; the guide has a snippet for each. Summaries can copy confidential system-prompt details, so never show them to end users. Context editing clears tool results without the warning 5.5 got.
8. **Speed:** even at `low` it can be slower than Sonnet 5.5 with thinking off. For live chat, test first; Sonnet 5.5 or Haiku 5.5 may fit better.
9. **Prompts that ask it to write out its reasoning** trigger `reasoning_extraction` refusals; remove them.
10. **Knows its own writing speed** (the API adds a note to the system prompt), so estimates assume the model does the work and plans may leave out rollout timelines. If people will do it, say so.

**From the 5.5 guide, not restated for 5.6 (re-check before relying on one):**
- Literal instruction following: it won't generalize beyond the stated scope, especially at low effort. Say "apply to every section, not just the first." Severity filters in review prompts are followed literally → recall drops.
- At `xhigh`/`max` it self-starts review rounds and reviewer subagents; a stop-and-report paragraph cut session cost about a third at `max`.
- Open-ended asks can trigger building a deck or report. Add "give them that and stop" language when you want ideas or a plan first.
- Never put user text inside a `tool_result`; deliver it as a user turn after the last `tool_result` (same rule on Haiku 5.5).
- Remove "minimize tool calls" language in chat and knowledge work; if a search tool exists, tell it to check specifics that may have changed since training.
- Structured JSON for reasoning tasks: end the system prompt with "Think the problem through before you answer", or use `xhigh`.
- Tolerate tool-name case or parameter-name slips (return `is_error: true` with the exact expected name).

## Snippets for Sonnet 5.6 (verbatim from the 5.6 guide; add only when you see the behavior)

Measured effects are Anthropic's own tests.

**Fewer questions** (end of the system prompt). It also guessed more when it should have asked, and used more output tokens:
> Finish the whole task before you reply. If a detail is unclear, choose the most sensible option, keep going, and say what you chose. Only stop to ask before a step that is risky or hard to undo and that the user hasn't approved.

**No unrequested changes** (directly after the text above; helped less on coding than on office tasks):
> Make the smallest change that fully does what the user asked. If they only ask a question, answer it without changing anything. If you think another change or a message to someone else would help, suggest it instead of doing it.

**Complete final report** (end of the system prompt; reports about 20–25% longer):
> When you report on your work, mention every change you made and anything important that failed, that you assumed, or that you didn't read or test. Only state as fact what your tool results show. Leave out routine steps.

**Limit web research** (as an addition to a long system prompt; web calls and input tokens down 30% or more):
> Search results are long and your context window is limited. Run only a few searches at a time, and write your answer once each part of the question has a good source, instead of re-checking facts you already have.

**Minimal thinking** (end of the system prompt, at `low` effort; accuracy can drop on long logic problems and strict formats):
> Use absolutely minimal thinking, however long or hard the request is. Go on instinct and reply immediately. Even one line of thinking is a noticeable delay. The one exception is arithmetic that takes several steps: always work that out in your thinking, using only numbers. Your reply should still be complete. If you're missing information, look it up before you reply.

The guide also has snippets for memory recall, computer-use pauses, webpage edits, saving progress to memory, compaction summaries, removed tools, persona rules and citations.

## Snippet library (verbatim from Anthropic, carried from the Sonnet 5 guide; not in the 5.6 guide, so check the result before relying)

**Conciseness:**
> Provide concise, focused responses. Skip non-essential context, and keep examples minimal.

**Warm tone (temperature is rejected; prompt for voice):**
> Use a warm, collaborative tone. Acknowledge the user's framing before answering.

**Code review (coverage-first):**
> Report every issue you find, including ones you are uncertain about or consider low-severity. Do not filter for importance or confidence at this stage - a separate verification step will do that. Your goal here is coverage: it is better to surface a finding that later gets filtered out than to silently drop a real bug. For each finding, include your confidence level and an estimated severity so a downstream filter can rank them.

Single-pass alternative — set a concrete bar, not "important": *"report any bugs that could cause incorrect behavior, a test failure, or a misleading result; only omit nits like pure style or naming preferences."*

**Design variety (the replacement for temperature-driven variety):**
> Before building, propose 4 distinct visual directions tailored to this brief (each as: bg hex / accent hex / typeface, plus a one-line rationale). Ask the user to pick one, then implement only that direction.

**Anti-AI-slop aesthetics:**
> `<frontend_aesthetics>` NEVER use generic AI-generated aesthetics like overused font families (Inter, Roboto, Arial, system fonts), cliched color schemes (particularly purple gradients on white or dark backgrounds), predictable layouts and component patterns, and cookie-cutter design that lacks context-specific character. Use unique fonts, cohesive colors and themes, and animations for effects and micro-interactions. `</frontend_aesthetics>`

## How the orchestrator should structure a Sonnet 5.6 / Haiku 5.5 dispatch

1. **Full spec in the first turn** — task, intent, constraints upfront (same rule as Opus 5.6).
2. **Pick effort per task type**, per the ladder above; state it explicitly in API code (don't rely on the default silently — Sonnet's changed between 5.5 and 5.6).
3. **Tool-dependent tasks**: keep thinking on; if a tool is under-used, describe in the prompt *why and how* it should be called.
4. **Review harnesses**: coverage-first prompt, filter downstream.
5. **Frontend briefs**: concrete visual spec or propose-then-pick — never rely on run-to-run variety.
6. **Haiku dispatches**: check the size gate first — spec plus files plus the baseline B must stay under ~80K, a routing gate that leaves headroom for context growth; the 5× billing applies only above 100K. A default Claude Code subagent can use most of that ~80K before it starts, so dispatch the plugin's `execute-skills-public:haiku-builder` (lean tools, `omitClaudeMd`) and measure B with its calibration preflight.

## Anti-patterns

| Old habit | Why it fails on Sonnet 5.6 / Haiku 5.5 |
|---|---|
| `thinking: {type:"disabled"}` or `{type:"between_tools"}` on Sonnet 5.6 | 400 at every effort level; omit the field and use `low` effort |
| `budget_tokens` | 400 on both |
| `temperature`/`top_p`/`top_k` for variety | 400 on Sonnet 5.6; Haiku 5.5 allows only the defaults — prompt for voice / propose-options instead |
| Forced `tool_choice` on Sonnet 5.6 | 400; Haiku 5.5 accepts it but then returns no thinking block |
| Prefill to force format | 400 on both; use structured outputs |
| Carrying Sonnet 5 or 5.5 effort settings over, or leaving effort unset | Levels are recalibrated and the default is now `medium`; set it and re-sweep |
| Streaming only `text` blocks | Sonnet moves longer between-tool text into thinking blocks; the UI goes quiet |
| "Only report high-severity issues" | Followed literally → recall drops |
| Changing top-level effort mid-conversation | Invalidates prompt cache; use per-message effort (400 with Haiku thinking disabled) |
| Prompting around shallow reasoning at `low` | Raise effort instead — it's the designed lever |
| Editing the system prompt or tools mid-conversation on Sonnet 5.6 | 400 by default; add a new message |
| Sending Haiku a long agentic loop | Each request over 100K input pays the 5× price on the whole request |

## Sources
- https://platform.claude.com/docs/en/build-with-claude/prompt-engineering/prompting-claude-sonnet-5-6
- https://platform.claude.com/docs/en/models/sonnet-5-6/whats-new-sonnet-5-6
- https://platform.claude.com/docs/en/models/sonnet-5-6/migration-guide
- https://platform.claude.com/docs/en/models/sonnet-5-6/overview
- https://platform.claude.com/docs/en/models/sonnet-5-5/overview
- https://platform.claude.com/docs/en/build-with-claude/prompt-engineering/prompting-claude-sonnet-5-5
- https://platform.claude.com/docs/en/models/sonnet-5-5/whats-new-sonnet-5-5
- https://platform.claude.com/docs/en/models/sonnet-5-5/migration-guide
- https://platform.claude.com/docs/en/models/haiku-5-5/overview
- https://platform.claude.com/docs/en/build-with-claude/prompt-engineering/prompting-claude-haiku-5-5
- https://platform.claude.com/docs/en/models/haiku-5-5/whats-new-haiku-5-5
- https://platform.claude.com/docs/en/models/haiku-5-5/migration-guide
- https://platform.claude.com/docs/en/about-claude/pricing (Sonnet 5.6 and Haiku 5.5 rates and the Haiku 100K step, read 2026-12-21)
- https://platform.claude.com/docs/en/build-with-claude/effort
- https://platform.claude.com/docs/en/models/overview
- https://platform.claude.com/docs/en/about-claude/models/fable-5-2/overview
- https://platform.claude.com/docs/en/build-with-claude/fast-mode
- https://platform.claude.com/docs/en/release-notes/overview
- https://platform.claude.com/docs/en/build-with-claude/prompt-engineering/prompting-claude-sonnet-5 (history: Sonnet 5 guide, snippet library origin)
