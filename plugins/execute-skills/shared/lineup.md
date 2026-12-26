# Line-up

## `execute` Builder

Record `builder: <key>` in `<RUN>/builder.txt`. Only rows reached by `question` appear as options.

| Option label | Key | Today's model | Owner-facing description | Family | Mechanics file | Reached by |
|---|---|---|---|---|---|---|
| Workhorse (Recommended) | `astra` | GPT-6.3 Astra | Pick GPT-6.3 Astra for most plans. It works at low effort on small tasks and high on hard ones. | `codex` | `shared/builders/codex.md` | question |
| Best all-round | `neon` | Gemini 4 Neon | Pick Gemini 4 Neon for a balanced build with a separate security pass, or when you want a second vendor on the code. Builds spend Gemini quota and the security pass spends Claude quota. | `gemini` | `shared/builders/gemini.md` | question |
| Spare Claude budget | `claude-tiered` | Haiku 5.5, Sonnet 5.6 or Opus 5.6 by task tier | Pick this when you have Claude quota to spare. Haiku handles small tasks, Sonnet standard ones and Opus hard ones. This spends the least Claude quota of the two Claude modes. | `claude` | `shared/builders/claude.md` | question |
| Easy plan | `helium` | Gemini Helium | Pick Gemini Helium for an easy plan. It spends the least Gemini quota on builds. | `gemini` | `shared/builders/gemini.md` | question |
| — | `terra` | GPT-6.1 Terra | Pick GPT-6.1 Terra only when you want it specifically, for easy or mechanical changes. | `codex` | `shared/builders/codex.md` | by name |
| — | `sol` | GPT-6.1 Sol | Pick GPT-6.1 Sol only when you want it specifically. | `codex` | `shared/builders/codex.md` | by name |
| — | `claude-opus-first` | Sonnet 5.6 for simple tasks, Opus 5.6 otherwise | Pick this for plans that are hard throughout. It spends more Claude quota to use Opus for every substantive task and Sonnet for simple work. | `claude` | `shared/builders/claude.md` | by name |

### Replaced builders

An old key or model name selects its replacement; `execute` says how to handle a run that recorded one.

| Old key | Old model | Use | Since |
|---|---|---|---|
| `hydrogen` | Gemini 4 Hydrogen | `helium` | 2026-12-21 |

## Reviewers

| `<REVIEW_FAMILY>` | Per-task reviewer | Final reviewer |
|---|---|---|
| `gemini` | Neon (high effort) | Neon (xhigh effort) |
| `codex` | GPT-6.3 Astra (medium effort) | GPT-6.3 Astra (high effort) |
| `claude` | Opus 5.6 | Fable 5.2 |

See `shared/reviewer.md` for the question, collision rule and fallbacks.

## Claude model ids

What `<RUN>/builders.md` records for a Claude builder. The `sonnet` and `opus` aliases answered with these ids when last checked; Haiku is pinned in `agents/haiku-builder.md`.

| Name | Id |
|---|---|
| Haiku id | `claude-haiku-5-5` |
| Sonnet id | `claude-sonnet-5-6` |
| Opus id | `claude-opus-5-6` |

## `execute-high-stakes`

The skill's `SKILL.md` owns its question text.

| Seat | Today's model |
|---|---|
| Design and revisions | GPT-6.3 Astra |
| Design challenge, first reviewer | Neon (Gemini, Fable fallback) or Fable (Claude) |
| Design challenge, second reviewer | Opus |
| Build and fixes | GPT-6.3 Astra; 6.1 Terra or 6.1 Sol by name |
| Test-plan augmentation | GPT-6.3 Astra |
| Harness command classification | Opus |
| Diff review | Opus |
| Harness execution | Orchestrator |
| Evidence sign-off | Neon (Gemini, Fable fallback) or Fable (Claude) |
| Independent evidence verdict | Opus |

## `review-loop`

| Seat | Today's model |
|---|---|
| Diff review and re-verification | GPT-6.3 Astra |
| Fixes | Claude orchestrator |
