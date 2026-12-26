# Execute skills

This Claude Code plugin turns a task description into a plan, builds it one step at a time and asks another model to review the changes. You can also review an existing branch or check for newer models.

## What you need

Install Claude Code and python3. For the default builder, install Codex CLI 0.156 or later and sign in. You only need Google's `agy` for Gemini options. Gemini builds and the scheduled weekly model check require macOS.

The skills use your own Claude, Codex and Gemini accounts. They send code to the providers you use and spend your quota. Check that you can share your project's code with them before starting.

## Install and try it

In Claude Code, run these commands one at a time.

```
/plugin marketplace add Brandrup12/execute-skills
/plugin install execute-skills@execute-skills
```

Open a project in Claude Code and try `/execute-skills:execute Add a test for an empty search result`. Choose a builder and reviewer when prompted. The skill can edit files and run commands.

To update, run `/plugin marketplace update execute-skills`, then open `/plugin` and update execute-skills under Installed. See the [plugin guide](plugins/execute-skills/README.md) for the other skills, settings and limits.

## Make your own version

Click **Fork** on GitHub to create a copy under your account. To install your version, replace Brandrup12 in the marketplace command with your GitHub username, then run the same install command. Changes to forks and copies never change this repository.

## License

Provided as is under the [MIT License](LICENSE). The reviewer prompts come from superpowers-extended-cc 6.5.3-dev under its [MIT license](plugins/execute-skills/shared/prompts/LICENSE-superpowers).
