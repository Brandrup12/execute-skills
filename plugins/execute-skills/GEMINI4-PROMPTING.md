# Prompting Gemini 4 Neon, Gemini 4 Carbon and Gemini Helium (agy playbook for the Claude orchestrator)

Purpose: choose a Gemini model, set effort, and dispatch it through `agy` (via `scripts/carbon-run.sh`). The retired earlier Gemini model was removed in execute-skills 1.30.0. Sources read 2026-11-16, re-checked 2026-12-21. Google's general prompting page has no Gemini 4 section, but there is now a Carbon developer guide with prompting tips [D]; none was found for Neon or Helium. Items marked *inferred* are my reading or local evidence.

Source codes: **[M]** aistudio.google.com/docs/models/gemini-4-{carbon,neon}; **[N]** the Carbon and Hydrogen whats-new pages; **[P]** aistudio.google.com/docs/pricing; **[C]** aistudio.google.com/docs/changelog; **[V]** docs.cloud.google.com/gemini-enterprise-agent-platform/models/start/get-started-with-gemini-4; **[K]** deepmind.google/models/model-cards/gemini-4-carbon/; **[A]** antigravity.google/docs/cli/headless/ and /cli/reference; **[L]** local file or CLI output; **[D]** aistudio.google.com/learn/gemini-4-carbon-developer-guide; **[H]** the Gemini Helium whats-new and model pages; **[B]** blog.google/innovation-and-ai/models-and-research/gemini-models/introducing-gemini-4-neon/.

## When to use which

| Pick | When | Facts |
|---|---|---|
| **Helium** `gemini-helium` | Fast builder, parallel worker, everyday coding. Google: high-volume work, parallel subagents and coding; successor to Hydrogen, which the execute skills no longer use [H]. In `execute` by name | $1.50 in / $7.50 out per M, cached $0.075 [H]. Efforts minimal, low, medium, high (default), xhigh; `carbon-run.sh` offers low to xhigh. 1,048,576 tokens, 64K default output [H]. GA 2026-12-18 [C]. Free tier available [H]. Slug is `gemini-helium-<effort>`, without the `4` [L]. Local six-task build test: half Neon's build time and close to Astra's, with more Important findings than either |
| **Carbon** `gemini-4-carbon` | Frontier: hard multi-file engineering, planning, security reasoning, long-horizon agents. Google: "strongest reasoning model" [N] | $4/$20 per M, cached $0.20, since 2026-12-01 [P]. Efforts low, medium (default), high; no xhigh [N]. Knowledge cutoff March 2026 [K]. Not on the free tier [P]. GA 2026-11-10 [C]. Google's own table: leads Terminal-Bench 4.0 (65.2%), trails Astra on FrontierSWE 2 (61.2 vs 65.5) and Opus 5.5 on OSWorld-2.1 [K] |
| **Neon** `gemini-4-neon` | Featured Gemini builder in `execute` and the Gemini reviewer family's only reviewer (high per task, xhigh for the plan, the whole branch and the security pass): complex coding, multi-file debugging and refactors, long tool-heavy agent loops. Google: balances depth and efficiency between Carbon and Hydrogen, Helium's predecessor; suggested as an orchestrator of parallel subagents [B] | $3 in / $15 out per M, cached $0.15, no scheduled change [P]; cheaper than Carbon. Efforts low, medium, high (default), xhigh [B][M]. 1,048,576 tokens, 64K default output [M]. Released 2026-11-18 [B]. Not on the free tier [P]. Google's own claims: #1 Artificial Analysis Coding Agent Index, Terminal-Bench 4.1 65.2%, about 32% lower cost per task than Carbon at high, more secure code than Carbon on AutoBaxBench and CWE-bench v2 [B]. No SWE-bench, Astra or Opus comparison published |
| **3.8 Flash** `gemini-3.8-flash` | Cheap legacy tier; Google now recommends Helium as the upgrade [H] | $0.75/$3.75 now, $1.50/$7.50 from 2027-01-01 [P] |

Google's suggested split: Neon or Carbon plans and Helium does the execution turns [H]. In the execute skills, Carbon has no role, as too slow and not needed; it stays reachable by hand through `carbon-run.sh --family carbon`. In `execute`, pick Neon from the Builder options or request Helium by name. The owner picks the reviewing family at setup (`shared/reviewer.md`): the Gemini family is Neon only, at high for each task and xhigh for the plan and the whole branch, and it is not offered when Neon builds, since no model reviews its own work; Fable 5.2 takes any Gemini seat on Neon-built work, including the security pass. Opus checks every Gemini per-task review's findings and pass claims, clean reports included, as a trial for the first ten runs.

## Effort cheat sheet

Google: run evals at every level and pick the lowest that meets the quality bar [N][H]. The execute skills set builder effort by task (`shared/builders/gemini.md`), because `high` took longer and found no quality gain in the local six-task test.

| Level | Carbon | Helium (Neon has the same levels without `minimal`, default high [B]) |
|---|---|---|
| low | Fewest tokens; quality drops on hard tasks. Classification, extraction [V] | Cost- and latency-sensitive work that still benefits from light reasoning [H] |
| medium | Default. Most work including complex code and agentic use [N] | Interactive coding, latency-sensitive tool calls [H] |
| high | Hard reasoning, multi-file engineering, vulnerability discovery [N][V] | Default. Google's pick for most tasks, including complex coding and agentic execution [H] |
| xhigh | Not offered [N] | Hard multi-step problems where `high` falls short [H]. `carbon-run.sh` accepts it for Helium and Neon; the execute skills use it for Neon's plan, whole-branch and security reviews |

At high, reasoning tokens accumulate; do not set low context-compaction thresholds in coding harnesses [V].

## Dispatch through agy

- Use `scripts/carbon-run.sh --family carbon|helium|neon --effort low|medium|high|xhigh` (xhigh rejected for carbon); it builds the slug (`gemini-4-<family>-<effort>`, or `gemini-helium-<effort>`) and never falls back to another family. Fallback (Fable 5.2) is the orchestrator's decision in the calling skill [L].
- `agy models` lists carbon low/medium/high and helium and neon low/medium/high/xhigh [L]. An unknown model exits with `ERROR`, not a silent fallback [A].
- agy also has `--effort`; whether it overrides the slug suffix is undocumented, so pin effort by slug only (*inferred*).
- JSON envelope: `status`, `response`, `usage`, `conversation_id`; success is `status == "SUCCESS"` [A].
- A hard Carbon prompt can take several minutes [N]; keep timeouts of at least 15 minutes. `carbon-run.sh` adds a watchdog at `CARBON_TIMEOUT` + 120 s [L].
- In headless mode an ungranted approval is soft-denied and the run exits 0 with a stderr notice [A]: check that the work landed (the execute skills' snapshot and report check does this).
- Write mode runs under `sandbox-exec`; the probe reports `write=unavailable` when it is missing, and `execute` then replaces the Gemini builder with Fable 5.2 [L].

### API-only rules (code calling Gemini directly, not agy) [N][V]
- Remove `temperature`, `top_p` and `top_k`: in-range `temperature`/`top_p` are ignored, but out-of-range values, and any `top_k` on the Interactions API, return 400 [D][H]. Control depth with `thinking_level` and format with `response_schema`.
- `MINIMAL` returns 400 on Neon and Carbon (Helium accepts it); use `LOW`. `thinking_budget` returns 400 per [V], but only a warning per [D]; don't send it.
- No explicit caching; implicit caching applies at 4,096+ tokens, so put static content first. From 2027-01-12, cache writes on all Gemini 4 models cost 1.25x the input rate, with a 5-minute minimum lifetime; opt-out available [C].
- `max_output_tokens` covers thinking plus text (default 64K).
- Keep `thought_signature` on earlier turns (only on the first `functionCall` in a parallel turn) or it returns 400; use `prefix_mismatch_behavior="DROP"` if history is edited.
- No prefilled model turns. Thinking tokens are billed.

## Behavioral notes

1. **Treat any Gemini review as unverified.** Observed: reviews by the retired Gemini model cited file sizes, a price and function names not in the repo; the PASS verdicts were discarded. Neon's reviews find real problems, but have also raised a High that a live check had already ruled out. Spot-check stated facts against the repo.
2. **Say what to do when context is missing.** Flagging missing context instead of guessing is a trait Google emphasised for Hydrogen, Helium's predecessor [N].
3. **Declare tools natively.** Prompting for raw-text JSON tool calls without declared tools can return `MALFORMED_FUNCTION_CALL` [V].
4. **Length targets are not followed** [V]; control length with a schema.
5. **Test relying on thinking before adding step-by-step instructions** (general Gemini guidance, not 4-specific).
6. **Give the full plan and verification commands**, and split big work into explore, plan, execute [A]. The Carbon guide agrees: settle intent before a long run, and give the model a real check to iterate against, such as a test suite or a baseline script [D].
7. **Neon passed the live sandbox smoke** (`command=ran`, `resume=ok`, escapes blocked); its review quality has not been measured. **Helium passed it** with the same result; it has no review seat [L].
8. **Image reading is unproven** locally.

## Not found in my search

Helium knowledge cutoff (not on its model or whats-new page; its model card was not read); agy slug-versus-`--effort` precedence (still undocumented 2026-12-21); an official description of `gemini-pro-orchestrator`; billing for the Claude and `gpt-oss-120b` slugs that `agy models` also lists.

## Sources

- https://aistudio.google.com/learn/gemini-4-carbon-developer-guide
- https://aistudio.google.com/docs/whats-new-gemini-helium
- https://aistudio.google.com/docs/models/gemini-helium
- https://aistudio.google.com/docs/models/gemini-4-carbon
- https://aistudio.google.com/docs/models/gemini-4-neon
- https://blog.google/innovation-and-ai/models-and-research/gemini-models/introducing-gemini-4-neon/
- https://aistudio.google.com/docs/pricing
- https://aistudio.google.com/docs/changelog
- https://docs.cloud.google.com/gemini-enterprise-agent-platform/models/start/get-started-with-gemini-4
- https://deepmind.google/models/model-cards/gemini-4-carbon/
- https://antigravity.google/docs/cli/headless/
- https://antigravity.google/docs/cli/reference
