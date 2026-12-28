#!/usr/bin/env bash
# Invariants that span the skills, alongside their per-skill lints.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
python3 - "$ROOT" <<'PY'
from pathlib import Path
import json, os, re, subprocess, sys
root = sys.argv[1]
fail = 0
def check(ok, desc):
    global fail
    print(("PASS: " if ok else "FAIL: ") + desc)
    if not ok: fail = 1

skills = sorted(d for d in os.listdir(f"{root}/skills") if os.path.isfile(f"{root}/skills/{d}/SKILL.md"))
check(skills == ["execute", "execute-high-stakes", "model-check", "review-loop"], f"four expected skills found ({', '.join(skills)})")
repo = Path(root).parents[1]
retired = [family + "-execute" for family in ("codex", "claude", "gemini")]
retired += ["sol-" + "ultra", "astra-" + "review-loop", "design-" + "loop"]
stale = []
# Tracked files only, so a local scratch folder cannot fail the lint.
tracked = subprocess.check_output(["git", "-C", str(repo), "ls-files", "-z"]).decode().split("\0")
check(len(tracked) > 1, "retired-name scan found tracked files")
for name in filter(None, tracked):
    path = repo / name
    if name.startswith("docs/") or path.is_symlink() or not path.is_file():
        continue
    data = path.read_bytes().lower()
    if any(old.encode() in data for old in retired):
        stale.append(name)
check(not stale, f"no retired skill names outside docs {stale or ''}".rstrip())

model = re.compile(r"\b(?:astra|terra|sol|luna|haiku|sonnet|opus|fable|mythos|neon|helium|hydrogen|carbon|(?:gpt|gemini|claude)[- ]?\d[\d.]*)\b", re.I)

reuse_refs = []
for area in ("shared", "skills"):
    for directory, _, files in os.walk(f"{root}/{area}"):
        for filename in files:
            path = os.path.join(directory, filename)
            if b"REUSED" in open(path, "rb").read():
                reuse_refs.append(os.path.relpath(path, root))
check(not reuse_refs, f"shared/ and skills/: no REUSED bookkeeping {reuse_refs or ''}".rstrip())

missing_fallback = []
for area in ("shared", "skills"):
    for directory, _, files in os.walk(f"{root}/{area}"):
        for filename in files:
            path = os.path.join(directory, filename)
            lines = open(path, "rb").read().splitlines()
            for i, line in enumerate(lines):
                if b"carbon-run.sh" in line and not any(
                    re.search(rb"fallback", nearby, re.I) for nearby in lines[max(0, i-12):i+13]
                ):
                    missing_fallback.append(f"{os.path.relpath(path, root)}:{i+1}")
check(not missing_fallback, f"Carbon references have a nearby fallback {missing_fallback or ''}".rstrip())

runner = f"{root}/scripts/carbon-run.sh"
check(os.path.isfile(runner), "Carbon runner exists")
if os.path.isfile(runner):
    runner_text = open(runner).read()
    check('--no-fallback' not in runner_text, "Carbon runner has no fallback flag")
    check(re.search(r'case "\$family" in carbon\|helium\|neon\)', runner_text) is not None,
          "Carbon runner accepts Helium and Neon")
    dispatch = next((line for line in runner_text.splitlines() if '"--print=$prompt"' in line), '')
    probe = next((line for line in runner_text.splitlines() if '--print=Reply with exactly' in line), '')
    check('--sandbox' not in dispatch and '--mode "$mode"' in dispatch,
          "Carbon dispatch uses the selected mode")
    sandbox_args = [line for line in runner_text.splitlines() if 'args+=(--sandbox)' in line]
    check(len(sandbox_args) == 1 and sandbox_args[0].startswith('[ "$write" -eq 1 ] ||'),
          "Carbon adds agy sandbox only for read-only dispatches")
    check(sum('"$SANDBOX_EXEC" -f' in line for line in runner_text.splitlines()) == 1,
          "Carbon write dispatch uses sandbox-exec once")
    check('--sandbox' in probe and '--mode plan' in probe,
          "Carbon probe uses plan mode and sandbox")
    check('--dangerously-skip-permissions' not in runner_text, "Carbon runner never bypasses permissions")
    accept_lines = [line.strip() for line in runner_text.splitlines()
                    if 'accept-edits' in line and not line.lstrip().startswith('#')]
    check(accept_lines == ['mode=accept-edits'], "Carbon accept-edits appears only in the mode assignment")
    for flag in ("--", "--unknown-flag"):
        result = subprocess.run(["bash", runner, "--probe", flag], capture_output=True,
                                env={**os.environ, "EXECUTE_SKILLS_CARBON": "0"})
        check(result.returncode == 2 and b"Usage:" in result.stderr,
              f"Carbon runner rejects {flag} with usage exit 2")

# Codex workers cannot resolve approved-rule IDs; rules travel as text.
by_id = []
for area in ("shared", "skills"):
    for directory, _, files in os.walk(f"{root}/{area}"):
        for filename in files:
            path = os.path.join(directory, filename)
            if re.search(rb"\bby ID\b", open(path, "rb").read(), re.I):
                by_id.append(os.path.relpath(path, root))
check(not by_id, f"shared/ and skills/: approved rules passed as text, not by ID {by_id or ''}".rstrip())

# The runner's own usage line is the source of truth for accepted values.
usage = open(f"{root}/scripts/codex-run.sh").read()
allowed = {k: set(re.search(rf"--{k} <([a-z|-]+)>", usage).group(1).split("|")) for k in ("role", "effort", "sandbox")}

prompts = f"{root}/shared/prompts"
readme = open(f"{root}/README.md").read()
judge_allowlist = {"review-loop", "execute", "model-check"}
model_check = Path(root, "skills/model-check/SKILL.md").read_text()
for phrase in ("Never start either from a finding alone", "only after the owner says yes", "only after the owner picks it", "Never merge without asking the owner"):
    check(phrase in model_check, f"model-check: keeps the owner decision: {phrase}")
check("model-check.py\" show --brief" in Path(root, "skills/execute/SKILL.md").read_text(), "execute: shows an open model-check finding")
builders = {p.name: p.read_text() for p in sorted(Path(root, "shared/builders").glob("*.md"))}
for name, body in builders.items():
    check(name == "codex.md" or "--role judge" not in body, f"{name}: judge restricted to Codex mechanics")

for s in skills:
    path = Path(root, "skills", s, "SKILL.md")
    text = path.read_text()
    words = int(subprocess.check_output(["wc", "-w"], input=text.encode()))
    check(words <= 4000, f"{s}: {words} words (max 4000)")
    front = re.split(r"^---$", text, maxsplit=2, flags=re.M)[1]
    fields = re.findall(r"^(?:name|description):.*(?:\n[ \t].*)*", front, re.M)
    check(len(fields) == 2 and not model.search("\n".join(fields)), f"{s}: model-free name and description")
    check(re.search(rf"^name: {re.escape(s)}$", front, re.M) is not None, f"{s}: frontmatter name matches directory")
    if s == "execute":
        text += "\n" + "\n".join(builders.values())
    check("shared/worktree.md" not in text or "commit guard" in text.lower(),
          f"{s}: worktree users include commit guard")
    check(s == "model-check" or "codex-run.sh" not in text or "this run's dispatches only" in text,
          f"{s}: runner overrides stay on this run's dispatches only")
    check(f"`{s}`" in readme, f"{s}: listed in README")
    # model-check reports and tests models; it sends no build or review briefs of its own.
    check(s == "model-check" or "Every dispatch carries the rules as text." in text, f"{s}: every dispatch carries approved rules as text")
    live = [l for l in text.splitlines() if "mcp__codex__" in l and "history" not in l.lower()]
    check(not live, f"{s}: no live Codex MCP tool reference")
    for dead in ("spec-reviewer-prompt.md", "code-quality-reviewer-prompt.md"):
        check(dead not in text, f"{s}: no removed superpowers prompt {dead}")
    # Shell state does not persist between Bash calls: commands must use literal placeholders.
    check(re.search(r'--resume[ =]["\x27]?\$', text) is None, f"{s}: --resume takes a literal id, not a shell variable")
    check(re.search(r"\$\{?(RUN|WORKTREE|REPO)\b", text) is None, f"{s}: no $RUN/$WORKTREE/$REPO shell variables")
    # Every concrete runner flag value must be one the runner accepts.
    bad = []
    for k in allowed:
        for v in re.findall(rf"--{k}[ =]([\w-]+)", text):
            if v and v not in allowed[k]: bad.append(f"--{k} {v}")
    check(not bad, f"{s}: runner flag values accepted by codex-run.sh {bad or ''}".rstrip())
    # Referenced reviewer templates must ship in shared/prompts/; superpowers is not a dependency.
    for ref in sorted(set(re.findall(r"[a-z-]+-prompt\.md|code-reviewer\.md", text))):
        check(os.path.isfile(f"{prompts}/{ref}"), f"{s}: template shared/prompts/{ref} exists")
    # Every ${CLAUDE_PLUGIN_ROOT}/<path> must resolve (full path, not basename).
    for ref in sorted(set(re.findall(r"\$\{CLAUDE_PLUGIN_ROOT\}/([\w./-]*[\w/])", text))):
        check(os.path.exists(f"{root}/{ref}"), f"{s}: {ref} exists")
    check("superpowers-extended-cc" not in text, f"{s}: no superpowers-extended-cc reference")
    # Outside the explicit exceptions, every literal judge command is read-only and at most high effort.
    # execute-high-stakes builds through <BUILDER_FLAGS>, which its own lint checks.
    judge_commands = [block for block in re.findall(r"```(?:bash|sh)\n(.*?)```", text, re.S) if "--role judge" in block]
    check(s in judge_allowlist or (
              bool(judge_commands)
              and all("--sandbox read-only" in command and "--sandbox workspace-write" not in command
                      and re.search(r"--effort (low|medium|high)\b", command) for command in judge_commands)),
          f"{s}: literal --role judge commands are read-only at high or below, or allowlisted")

hb = open(f"{root}/agents/haiku-builder.md").read() if os.path.isfile(f"{root}/agents/haiku-builder.md") else ""
haiku_id = re.search(r"^\| Haiku id \| `(.+)` \|$", Path(root, "shared/lineup.md").read_text(), re.M)
check(haiku_id is not None and re.search(rf"^model: {re.escape(haiku_id[1])}$", hb, re.M) is not None, "haiku-builder: pinned model matches the line-up")
check(re.search(r"^omitClaudeMd: true$", hb, re.M) is not None, "haiku-builder: omitClaudeMd true")
tl = re.search(r"^tools: (.*)$", hb, re.M)
check(tl is not None and "mcp__" not in tl.group(1), "haiku-builder: tools line has no MCP tools")

market = json.load(open(repo / ".claude-plugin/marketplace.json"))
name = "execute-skills-public"
plugin = json.load(open(repo / "plugins/execute-skills" / ".claude-plugin/plugin.json"))
entry = next(p for p in market["plugins"] if p["name"] == name)
check(plugin["name"] == name, f"{name}: plugin and marketplace names match")
check(plugin["version"] == entry["version"], f"{name}: plugin and marketplace versions match")
for source, manifest in (("plugin", plugin), ("marketplace", entry)):
    check(not model.search(manifest["description"]), f"{source}: model-free execute-skills description")

finish = open(f"{root}/shared/finish-branch.md").read()
check("auto-select `(3) Keep the branch and worktree as they are`" in finish,
      "shared/finish-branch.md: defaults to (3) Keep the branch and worktree as they are")
adv = open(f"{root}/shared/adversarial-review.md").read()
check("auto-select `(1) Amend the plan with these fixes and proceed`" in adv,
      "shared/adversarial-review.md: auto-selects (1) Amend the plan when a recommended fix exists")


worktree = open(f"{root}/shared/worktree.md").read()
for phrase in ("## Decisions log", "<RUN>/decisions.md", "Builder only; reviewers ignore this line", "wave of one"):
    check(phrase in worktree, f"shared/worktree.md: decisions log contains {phrase}")
decisions_skills = {"execute"}
carrying = set()
for s in skills:
    text = open(f"{root}/skills/{s}/SKILL.md").read()
    if any(line.startswith("- **Decisions log.**") for line in text.splitlines()):
        carrying.add(s)
    if s in decisions_skills:
        check("update the **Decisions log**" in text, f"{s}: updates the decisions log")
        check(0 <= text.find("**Decisions log pointer.**") < text.find("update the **Decisions log**"),
              f"{s}: Decisions log pointer precedes the first log update")
check(carrying == decisions_skills, f"decisions log bullet belongs to execute alone: {sorted(carrying)}")
check("except a decisions log" in hb, "haiku-builder: permits reading the decisions log")
check("Multi-task runs keep `decisions.md` in the run folder: the orchestrator's log of what earlier tasks reported, for later builders. Reviewers never open it." in readme,
      "README.md: contains the decisions log sentence")

for phrase in ("Run dashboard (optional)", "dashboard: skipped (", "run-metrics.py"):
    check(phrase in finish, f"shared/finish-branch.md: contains {phrase}")
check("result: PASS|FAIL kept_critical_high=" in adv, "shared/adversarial-review.md: verdict first line format")
for phrase in ("no source", "kept_by=", "`orchestrator`", "Neon fact check", "fable(neon-fallback)"):
    check(phrase in adv, f"shared/adversarial-review.md: contains {phrase}")
# Carbon has no seat in any skill; the runner keeps the family for use by hand.
carbon_live = []
for area in ("shared", "skills"):
    for directory, _, files in os.walk(f"{root}/{area}"):
        for filename in files:
            path = os.path.join(directory, filename)
            if not filename.endswith(".md"):
                continue
            body = open(path).read()
            if re.search(r"--family[ =]<?[a-z|]*carbon|carbon-trial\.log|carbon_check:|carbon-skipped|carbon-discarded|carbon-probe\.txt", body):
                carbon_live.append(os.path.relpath(path, root))
check(not carbon_live, f"shared/ and skills/: no Carbon dispatch, probe or trial record {carbon_live or ''}".rstrip())
for removed in ("scripts/branch-size.sh", "tests/test-branch-size.sh"):
    check(not os.path.exists(f"{root}/{removed}"), f"{removed} removed")
for name, text in (("shared/adversarial-review.md", adv), ("README.md", readme)):
    for phrase in ("branch-size", "carbon-small", "size gate", "large branch", "Carbon on the current diff"):
        check(phrase.lower() not in text.lower(), f"{name}: no obsolete {phrase}")
check("CARBON_MAX_INPUT" in open(runner).read(), "Carbon runner contains CARBON_MAX_INPUT")
check("run.json" in open(f"{root}/shared/worktree.md").read(), "shared/worktree.md: records run.json")
minimum = {"skills/execute/SKILL.md": 2, "shared/builders/gemini.md": 1}
for area in ("skills", "shared/builders"):
    for path in Path(root, area).rglob("*.md"):
        name = str(path.relative_to(root))
        t = path.read_text()
        stops = list(re.finditer(r"(?:do not run|without) `?(?:shared/)?finish-branch(?:\.md)?`?", t))
        for m in stops:
            check(t[m.end():].startswith(" (run only its Run record and Run dashboard (optional) steps)"), f"{name}: BLOCKED stop at offset {m.start()} keeps Run record and Run dashboard")
        if name in minimum:
            check(len(stops) >= minimum.pop(name), f"{name}: found {len(stops)} BLOCKED finish-branch stops")
check(not minimum, f"all required stop files scanned {list(minimum) or ''}".rstrip())

reviewer_path = f"{root}/shared/reviewer.md"
check(os.path.isfile(reviewer_path), "shared/reviewer.md exists")
check("## Plan from a description" in open(f"{root}/shared/worktree.md").read(), "shared/worktree.md: has Plan from a description")
check("**Plan from a description**" in Path(root, "skills/execute/SKILL.md").read_text(), "execute: writes its own plan from a description")
reviewer = open(reviewer_path).read() if os.path.isfile(reviewer_path) else ""
check("Speed: " not in reviewer, "shared/reviewer.md: no speed label on Reviewer options")
lineup = Path(root, "shared/lineup.md").read_text()
check("Speed: " not in lineup, "shared/lineup.md: no speed label")
sections = dict(re.findall(r"^## (.+)\n([\s\S]*?)(?=^## |\Z)", lineup, re.M))
labels = [line.split("|")[1].strip() for line in sections["`execute` Builder"].splitlines() if line.endswith("| question |")]
check(labels == ["Workhorse (Recommended)", "Best all-round", "Spare Claude budget", "Easy plan"], "execute: four Builder question labels")
# Seats by name, versions free, so a point release edits only the line-up.
for row in (r"`gemini` \| Neon \(high effort\) \| Neon \(xhigh effort\)", r"`codex` \| GPT-[\d.]+ Astra \(medium effort\) \| GPT-[\d.]+ Astra \(high effort\)", r"`claude` \| Opus [\d.]+ \| Fable [\d.]+"):
    check(re.search(rf"^\| {row} \|$", sections["Reviewers"], re.M) is not None, f"shared/lineup.md: reviewer row {row}")
ids = dict(re.findall(r"^\| (Haiku|Sonnet|Opus) id \| `(claude-[a-z]+-[\d-]+)` \|$", sections["Claude model ids"], re.M))
for name in ("Haiku", "Sonnet", "Opus"):
    check(ids.get(name, "").startswith(f"claude-{name.lower()}-"), f"shared/lineup.md: {name} id listed")
    check(f"| {name} id |" in builders["claude.md"], f"claude.md: routing uses the {name} id")
high = Path(root, "skills/execute-high-stakes/SKILL.md").read_text()
check(all("--family neon" in l for l in high.splitlines() if "carbon-run.sh" in l), "execute-high-stakes: every Gemini runner dispatch names --family neon")
cells = re.findall(r"^\| [^|]+ \| (.+) \|$", sections["`execute-high-stakes`"], re.M)[1:]
check(bool(cells), "execute-high-stakes: lineup has seat rows")
# Read names from the model column so a new seat cannot silently escape the check.
names = set(re.findall(r"\b(?:(?:GPT-)?\d+\.\d+ )?[A-Z][\w-]*(?: \d+\.\d+)?\b", "\n".join(cells)))
for seat in sorted(names - {"Codex", "Gemini", "Claude", "Orchestrator"}):
    check(re.search(rf"\b{re.escape(seat)}\b", high, re.I), f"execute-high-stakes: names {seat} from lineup")
check("**Named first reviewer (`neon`" in open(f"{root}/shared/adversarial-review.md").read(), "shared/adversarial-review.md: a pair can name neon as first reviewer")
check("`Gemini` is left out when the run's chosen builder is Neon" in reviewer, "shared/reviewer.md: Gemini review hidden for Neon builds")
check("when Neon built or fixed the work under review, Fable takes that seat" in reviewer, "shared/reviewer.md: Fable reviews Neon-built work")
for phrase in ("header `Reviewer`", "Neon", "Fable",
               "gemini-review-trial.log", "PASS CLAIMS: CORROBORATED"):
    check(phrase in reviewer, f"shared/reviewer.md: contains {phrase}")
single_start = adv.find("**Single-seat variant")
single_para = adv[single_start:adv.find("\n\nThe second reviewer in either pair", single_start)] if single_start >= 0 else ""
for seat in ("opus", "astra", "fable", "neon"):
    check(f"`{seat}`" in single_para, f"shared/adversarial-review.md: single-seat variant names `{seat}`")
check("`carbon`" not in single_para and "--effort xhigh --family neon" in single_para, "shared/adversarial-review.md: Neon single seat runs at xhigh, no carbon seat")

# 3.2.0: no serial wait before Fable, no false session alarm, no needless re-review, fix-only re-reviews.
for phrase in ("needs verification finished before Fable launches", "it finishes before Fable launches", "verification finishes before the pair launches"):
    check(phrase not in adv, f"shared/adversarial-review.md: no {phrase!r}")
for area in ("shared", "skills"):
    for path in Path(root, area).rglob("*.md"):
        check(not re.search(r"git [^`\n]*\b(restore|checkout) --", path.read_text()), f"{path.relative_to(root)}: never reverts working-tree changes")
check("## Undeclared files" in worktree, "shared/worktree.md: has Undeclared files")
for name in ("shared/finish-branch.md", "shared/reviewer.md", "shared/builders/gemini.md", "skills/execute/SKILL.md", "skills/execute-high-stakes/SKILL.md"):
    check("**Undeclared files**" in Path(root, name).read_text(), f"{name}: applies Undeclared files")
check("## Base moved after the final review" in finish and finish.count("follow **Base moved after the final review** above") == 2,
      "shared/finish-branch.md: both freshness checks use the moved-base rule")
check("For `execute-high-stakes`, every incoming commit is related" in finish, "shared/finish-branch.md: high-stakes keeps the strict rule")
check("whenever this full template is used, including after an escalation" in reviewer, "shared/reviewer.md: a full review gets the whole-task diff")
check("plus that task's or fix's paths in `<RUN>/scope-added.md`" in worktree, "shared/worktree.md: Commit guard accepts added scope")
check("`[DIFF_FILE]` = `<RUN>/task-<N>/review-<k>-fix.diff`" in reviewer, "shared/reviewer.md: re-reviews get the fix-only diff")

print("ALL PASS" if not fail else "SOME FAILED")
sys.exit(fail)
PY
