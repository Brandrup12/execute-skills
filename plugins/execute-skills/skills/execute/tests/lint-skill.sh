#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
python3 - "$ROOT" <<'PY'
import re
import sys
from pathlib import Path

root = Path(sys.argv[1])
skill = 'skills/execute/SKILL.md'
codex, claude, gemini = mechanics = [f'shared/builders/{family}.md' for family in ('codex', 'claude', 'gemini')]
lineup = 'shared/lineup.md'
reviewer = 'shared/reviewer.md'
docs = {path: (root / path).read_text() for path in [skill, *mechanics, lineup, reviewer]}

def check(ok, message):
    if not ok:
        sys.exit('FAIL: ' + message)

def need(path, *phrases):
    for phrase in phrases:
        check(phrase in docs[path], f'{path} missing {phrase!r}')

def reject(path, *phrases):
    for phrase in phrases:
        check(phrase.lower() not in docs[path].lower(), f'{path} contains {phrase!r}')

body = docs[skill]
check(body.startswith('---\nname: execute\ndescription: '), 'execute frontmatter')
need(skill, 'daily driver', 'plan path', 'bare task description', 'Builder and Reviewer in one call',
     'max 3 reviews per task', 'max 2 final rounds', 'reviews >= 3', 'Third failed review', 'STOP the whole loop',
     'No later task starts', 'leave them uncommitted', 'BLOCKED', 'max 2 rounds',
     'header `Builder`', 'builder: <key>', '<RUN>/builder.txt', 'record `builder: astra`',
     '(default, unattended)', '`by name`', lineup, *mechanics, reviewer, 'builders.md',
     'task-reviewer-prompt.md', 'shared/worktree.md', 'shared/finish-branch.md',
     'shared/adversarial-review.md', 'Sync with base', 'final-r', '<FINAL_REVIEWER>',
     'Mediums and below never trigger a fix', "confirm the same test passes on the base branch's latest CI run", 'orchestrator-edits.md', 'caffeinate',
     '<RUN>/decisions.md', 'Every dispatch carries the rules as text.', '**Plan from a description**',
     "this run's dispatches only", 'Commit guard')
check(re.search(r'^- \*\*Decisions log\.\*\*', body, re.M), 'missing Decisions log bullet')
check(0 <= body.find('**Decisions log pointer.**') < body.find('update the **Decisions log**'),
      'Decisions log pointer must precede first update')

labels = ('Workhorse (Recommended)', 'Best all-round', 'Spare Claude budget', 'Easy plan')
reject(skill, *labels)
reject(lineup, 'Fastest', 'Hardest coding')
need(lineup, *labels, '| `gemini` | Neon (high effort) | Neon (xhigh effort) |',
     '## Reviewers', '## Claude model ids')
need(reviewer, "`Gemini` is left out when the run's chosen builder is Neon",
     '`Codex` is left out when it is Astra', 'When Astra built or fixed the task, do not dispatch Astra',
     'The same holds under `codex` when Astra built or fixed the work under review',
     'when Neon built or fixed the work under review, Fable takes that seat',
     'header `Reviewer`', 'Neon', 'Fable', 'gemini-review-trial.log', 'PASS CLAIMS: CORROBORATED', lineup)
reject(reviewer, 'gpt-6.1-', '--role mech', '--role build')
reject(reviewer, '| `gemini` | Neon (high effort)')

for path in mechanics:
    need(path, '## Preflight', '## Effort', '## Concurrency', '## Build dispatch', '## Fix dispatch',
         '## Review notes', '## Failure and recovery', '## Final fix', '## Stop and BLOCKED closure',
         '## Report extras', '## Watch-items', reviewer, 'builders.md')
need(codex, '`<BUILDER_FAMILY>` = `codex`', '--role judge --effort <EFFORT>',
     '--role build --model gpt-6.1-sol --effort high', 'codex-run.sh', '--resume', 'run_in_background',
     'workspace-write', 'efforts.md', 'exit 4', 'exit 3')
need(claude, 'haiku-builder', 'Opus-first', '## Tiering and escalation', 'third failed review', 'SendMessage')
need(gemini, '`<BUILDER_FAMILY>` = `gemini`', 'carbon-run.sh', '--write', '--resume', '--probe',
     'model: "fable"', 'Fable preflight', 'git stash list', 'task <N>: <model id>', 'retry-<k>',
     'replacement-<k>', 'models=', 'run_in_background', 'efforts.md', 'shared/adversarial-review.md',
     '## Security pass', 'neon_security:', 'fallback', 'gemini_build:', 'gemini-build.log',
     'builders.md` shows Neon built or fixed anything, or the Neon dispatch fails',
     'Set `<SECURITY_REVIEWER>` to `fable` when the selected builder is Neon')

need(lineup, '| Easy plan | `helium` | Gemini Helium |', '| `hydrogen` | Gemini 4 Hydrogen | `helium` |')
need(skill, '**Replaced builders**', "a replaced key")
need(gemini, '`neon` or `helium`', 'Initial tasks use `low`', '`medium` otherwise', 'Never build at `xhigh`', 'family=helium')
reject(gemini, 'ydrogen')

for path in docs:
    reject(path, 'Speed: ', 'sol-' + 'ultra', 'astra-' + 'review-loop', 'design-' + 'loop')
    for old in ('codex', 'claude', 'gemini', 'astra', 'sol', 'trio', 'luna', 'haiku', 'opus', 'carbon'):
        reject(path, old + '-execute')
for path in (skill, codex):
    reject(path, 'model: "opus"')
    check(not re.search(r'--role judge --effort[= ](xhigh|max|ultra)\b', docs[path]),
          f'{path} Astra effort above high')
for path in (skill, claude):
    reject(path, 'gpt-6-luna', '--role light')
for path in (skill, codex, gemini):
    reject(path, 'mcp__codex__')
for path in (skill, gemini):
    reject(path, 'ar' + 'gon', '--no-' + 'fallback', 'carbon=' + 'fallback',
           '--family ' + 'fable', '--family ' + 'carbon', '--dangerously-skip-permissions')
reject(gemini, 'codex-run.sh')

for path, minimum in ((skill, 2), (gemini, 1)):
    stops = list(re.finditer(r'(?:do not run|without) `?(?:shared/)?finish-branch(?:\.md)?`?', docs[path]))
    check(len(stops) >= minimum, f'{path} needs at least {minimum} finish-branch stops')
    for stop in stops:
        check(docs[path][stop.end():].startswith(' (run only its Run record and Run dashboard (optional) steps)'),
              f'{path} missing Run record/dashboard after stop at {stop.start()}')

for path in [*mechanics, lineup]:
    text = docs[path]
    check('RE' + 'USED' not in text and not re.search(r'\bby ' + r'ID\b', text, re.I),
          f'{path} obsolete bookkeeping or rules without text')
    check(not re.search(r'--family[ =]<?[a-z|]*carbon|carbon-trial\.log|carbon_check:|carbon-skipped|carbon-discarded|carbon-probe\.txt', text),
          f'{path} Carbon dispatch, probe or trial record')
    lines = text.splitlines()
    for i, line in enumerate(lines):
        if 'carbon-run.sh' in line:
            check(any('fallback' in s.lower() for s in lines[max(0, i-12):i+13]),
                  f'{path}:{i+1} missing nearby fallback')

text = docs[gemini]
blocks = re.findall(r"(?ms)^\s*```[^\n]*\n(.*?)^\s*```\s*$", text)
lines = [line for block in blocks for line in re.sub(r"\\\n\s*", " ", block).splitlines()]
commands = [line for line in lines if "carbon-run.sh" in line]
security = [c for c in commands if "security/brief.md" in c]
writes = [c for c in commands if re.search(r"(?<![\w-])--write(?![\w-])", c)]
if not commands or any(not re.search(r"(?<![\w-])--family(?:\s|=)", c) for c in commands):
    sys.exit('FAIL: every runner command must specify a family')
if not writes or any(not re.search(r'--family\s+<BUILDER>', c) for c in writes):
    sys.exit('FAIL: every build/fix runner command must use the builder family')
efforts = {"build-brief.md": "<EFFORT>", "fix-<k>.md": "<EFFORT>", "security/fix.md": "high", "final-r<round>/fix.md": "medium"}
for brief, effort in efforts.items():
    matching = [c for c in writes if brief in c]
    if not matching or any(f"--effort {effort} " not in c for c in matching):
        sys.exit(f'FAIL: {brief} must be dispatched at effort {effort}')
if len(security) != 1 or not re.search(r'--family\s+neon\b', security[0]) or not re.search(r'--effort\s+xhigh\b', security[0]):
    sys.exit('FAIL: security runner command must use Neon at xhigh')
if re.search(r'(?<![\w-])--write(?![\w-])', security[0]):
    sys.exit('FAIL: security runner command must be read-only')
print("ALL PASS")
PY
