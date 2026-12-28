# Execute skills

**One AI model writes the code. A different one checks it.**

A model that reviews its own work tends to miss its own mistakes. This Claude Code plugin gives the building and the reviewing to different models, such as OpenAI's GPT, Google's Gemini and Anthropic's Claude. You describe what you want, and it plans, builds, tests, reviews and fixes the work before handing it back.

## How it works

```mermaid
flowchart LR
    A["You describe<br/>a task"] --> B["Claude writes<br/>a plan"]
    B --> C["Builder does<br/>one step"]
    C --> D["Different model<br/>reviews it"]
    D -->|"fix, or next step"| C
    D -->|"all steps pass"| E["Final review of<br/>everything"]
    E --> F["Finished work,<br/>ready for you"]
```

This is the `execute` skill, the one to start with:

1. **Plan.** Claude writes a plan, you pick who builds and who reviews, and a reviewer checks the plan.
2. **Build and review.** Each step is built, tested and reviewed. Problems go back to the builder.
3. **Final review.** Everything is checked together, with one more round of fixes if needed.

Apart from the plan files, it works in a separate copy of your project, and nothing is merged or published unless you ask. If a step still fails after 3 reviews, or the final check fails twice, it stops and tells you why.

## The four skills

| Skill | What it does | Use it when |
|---|---|---|
| `execute` | Plans, builds and reviews a task from start to finish | You want something built. Start here. |
| `execute-high-stakes` | Has the design challenged before any code is written, then needs two different AI models to approve the result | A mistake would be expensive, such as in payments, security or customer data |
| `review-loop` | Reviews committed work on your current branch and commits fixes for serious problems, for up to 3 rounds | The code is already written and you want a second opinion |
| `model-check` | Looks for newer AI models and helps you test them before switching | You wonder if a better model is out |

## What you'll be asked

`execute` asks two questions, then works mostly on its own.

**Who builds?**

| Choice | Good for | Uses |
|---|---|---|
| Workhorse (recommended) | Most work | Codex |
| Best all-round | A balanced build with an extra security check | Gemini and Claude |
| Spare Claude budget | Building with Claude, with the model matched to each step | Claude |
| Easy plan | Simple work, with an extra security check | Gemini |

**Who reviews?** Claude is enough for most work. Gemini adds another company's view when Codex or Claude builds, and Claude double-checks its reviews. Codex is worth it for hard or risky work that Gemini or Claude built. The model that built a step never reviews it.

The [line-up](plugins/execute-skills/shared/lineup.md) lists the exact models behind each choice.

## When not to use it

This is slower than asking Claude directly, and it uses more of your AI quota. For a typo, a small tweak or a quick experiment, skip it. Reviews catch many mistakes but not all of them, so look over the result yourself before you rely on it.

## What you need

- **Always:** Claude Code, python3 and a project that uses Git, on macOS or Linux.
- **For the recommended builder, the Codex reviewer, `execute-high-stakes` and `review-loop`:** OpenAI's Codex CLI, version 0.156 or later, signed in.
- **For the Gemini choices:** Google's Antigravity CLI (`agy`), signed in. Building with Gemini requires macOS.
- **For the scheduled weekly model check:** macOS.

**Only have Claude?** Use `execute` with Spare Claude budget as the builder and Claude as the reviewer. Different Claude models do the building and the reviewing.

The skills use your own accounts. They send your code to the providers you choose and spend your quota, so check that you're allowed to share your project's code with them first.

## Install and try it

In Claude Code, run these commands one at a time.

```
/plugin marketplace add Brandrup12/execute-skills-public
/plugin install execute-skills-public@execute-skills-public
```

Open a project in Claude Code and try a small task, such as `/execute-skills-public:execute Add a test for an empty search result`. Choose a builder and reviewer when prompted. The skill can edit files and run commands.

To update, run `/plugin marketplace update execute-skills-public`, then open `/plugin` and update execute-skills-public under Installed. See the [plugin guide](plugins/execute-skills/README.md) for the other skills, settings and limits.

## Make your own version

Click **Fork** on GitHub to create a copy under your account. To install your version, replace Brandrup12 in the marketplace command with your GitHub username, then run the same install command. If you already installed the original, remove it first with `/plugin marketplace remove execute-skills-public`. Changes to forks and copies never change this repository.

## License

Provided as is under the [MIT License](LICENSE). The reviewer prompts and parts of the branch procedures come from superpowers-extended-cc 6.5.3-dev under its [MIT license](plugins/execute-skills/shared/prompts/LICENSE-superpowers).
