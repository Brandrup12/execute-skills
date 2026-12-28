#!/usr/bin/env python3
"""Weekly model check: is any model in shared/lineup.md replaced by a newer one?

check                 compare the line-up with Codex, agy and the makers' sites; notify on news
show [--brief]        print what is open (--brief: one line, or nothing)
skip <number|all>     stop reporting a finding (numbers as printed by show)
install | uninstall   add or remove the Monday 8:30 job on this Mac

It only reports. It never edits the line-up, starts a test or spends more than one web lookup.
State: ~/.cache/execute-skills/model-check/ (MODEL_CHECK_DIR overrides it).
Exit: 0 done, 1 a source could not be checked, 2 usage.
"""
import contextlib, datetime, fcntl, json, os, plistlib, re, subprocess, sys, time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
LINEUP = Path(os.environ.get("MODEL_CHECK_LINEUP", ROOT / "shared/lineup.md"))
DIR = Path(os.environ.get("MODEL_CHECK_DIR", Path.home() / ".cache/execute-skills/model-check"))
STATE = DIR / "state.json"
LABEL = "com.execute-skills.model-check"
PLIST = Path.home() / "Library/LaunchAgents" / f"{LABEL}.plist"
# Pages the maker itself writes. Hosts where anyone can publish (forums, sites.google.com) stay out.
SITES = {"codex": {"openai.com", "www.openai.com", "platform.openai.com", "developers.openai.com", "help.openai.com", "learn.chatgpt.com"},
         "gemini": {"ai.google.dev", "aistudio.google.com", "blog.google", "deepmind.google", "cloud.google.com", "docs.cloud.google.com", "antigravity.google"},
         "claude": {"anthropic.com", "www.anthropic.com", "docs.anthropic.com", "platform.claude.com", "claude.com", "www.claude.com", "support.claude.com", "code.claude.com"}}
TOOL = {"codex": "Codex", "gemini": "agy"}
VER = r"\d+(?:\.\d+)*"
SCHEMA = {"type": "object", "additionalProperties": False, "required": ["models"], "properties": {"models": {
    "type": "array", "items": {"type": "object", "additionalProperties": False,
        "required": ["current", "newer", "relation", "source"], "properties": {
            "current": {"type": "string"}, "newer": {"type": ["string", "null"]},
            "relation": {"enum": ["none", "newer_version", "named_successor"]},
            "source": {"type": ["string", "null"]}}}}}}
PROMPT = """Today is {today}. For each AI model listed below, find out whether its maker has already released a newer model that takes its place: either a higher version with the same name (relation newer_version) or a differently named model that the maker itself calls its successor or replacement (relation named_successor). Otherwise relation is none, and newer and source are null.

Search each maker's "latest models" page first, not only the names below, and check for point releases. Count only generally available releases stated on the maker's own site (openai.com, ai.google.dev, aistudio.google.com, blog.google, deepmind.google, anthropic.com, claude.com). Rumors, previews and third-party posts do not count. A sibling in a different size or price class is not a successor. Give the newest qualifying model only, written in the same style as the list. source is the page's full URL. Return one entry per listed model, with current copied exactly.

Models: {models}"""


def version(text):
    """'5.6.0' -> (5, 6); no version -> ()."""
    parts = [int(p) for p in re.split(r"[.-]", text)] if text else []
    while len(parts) > 1 and parts[-1] == 0:
        parts.pop()
    return tuple(parts)


def newer(a, b):
    """Is version a newer than b? A maker that drops the number (Gemini 4 X -> Gemini X) has moved on."""
    return a > b if a and b else a != b and not a


def parse(text):
    """'GPT-6.1 Sol' -> (vendor, name, version tuple); None when it is not a model name."""
    for vendor, pattern in (("codex", rf"GPT-({VER})[ -]([A-Za-z]+)"),
                            ("gemini", rf"Gemini (?:({VER}) )?([A-Z][a-z]+)"),
                            ("claude", rf"(?:Claude )?()([A-Z][a-z]+) ({VER})")):
        m = re.fullmatch(pattern, text.strip())
        if m:
            return vendor, m[2].lower(), version(m[3] if vendor == "claude" else m[1])
    return None


def label(vendor, name, number):
    v = ".".join(map(str, number))
    if vendor == "codex":
        return f"GPT-{v} {name.capitalize()}"
    return f"Gemini {v + ' ' if v else ''}{name.capitalize()}" if vendor == "gemini" else f"{name.capitalize()} {v}"


def lineup():
    """Models named in the line-up, without the Replaced builders table."""
    text = re.sub(r"(?ms)^### Replaced builders$.*?(?=^#|\Z)", "", LINEUP.read_text())
    found = re.findall(rf"GPT-{VER} [A-Z][a-z]+|Gemini (?:{VER} )?[A-Z][a-z]+|(?:Haiku|Sonnet|Opus|Fable|Mythos) {VER}", text)
    return {label(*parse(f)): parse(f) for f in found}


def run(cmd, timeout):
    p = subprocess.run(cmd, stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=timeout, cwd="/")
    if p.returncode:
        raise RuntimeError(f"{cmd[0]} exited {p.returncode}: {(p.stderr or p.stdout).strip()[:200]}")
    return p.stdout


def from_codex():
    models, upgrades = [], []
    for m in json.loads(run(["codex", "debug", "models"], 60))["models"]:
        got = re.fullmatch(rf"gpt-({VER})-([a-z]+)", m["slug"])
        if not got:
            continue
        this = ("codex", got[2], version(got[1]))
        if m.get("visibility") == "list":
            models.append(this)
        up = m.get("upgrade") or {}
        to = re.fullmatch(rf"gpt-({VER})-([a-z]+)", up.get("model") or "")
        if to:
            upgrades.append((label(*this), ("codex", to[2], version(to[1])), str(up.get("retirement_at") or "")[:10]))
    if not models:
        raise RuntimeError("codex listed no known model")
    return models, upgrades


def from_agy():
    got = re.findall(r"(?m)^gemini-(?:(\d+(?:[.-]\d+)*)-)?([a-z]+)-(?:low|medium|high|xhigh)\b", run(["agy", "models"], 60))
    if not got:
        raise RuntimeError("agy listed no known model")
    return sorted({("gemini", name, version(v)) for v, name in got}), []


def from_web(used):
    out = json.loads(run(["claude", "-p", PROMPT.format(today=datetime.date.today(), models="; ".join(used)),
        "--model", "sonnet", "--safe-mode", "--strict-mcp-config", "--tools", "WebSearch", "--allowedTools", "WebSearch",
        "--no-session-persistence", "--output-format", "json", "--json-schema", json.dumps(SCHEMA)], 400))
    rows = (out.get("structured_output") or {}).get("models")
    if out.get("is_error") or rows is None:
        raise RuntimeError("web lookup returned no result")
    missing = set(used) - {r["current"] for r in rows}
    if missing:
        raise RuntimeError("web lookup skipped " + ", ".join(sorted(missing)))
    good, unclear = [], []
    for r in rows:
        old, new = used.get(r["current"]), parse(r["newer"] or "")
        # Only a plain https address on the maker's own site is kept; it is printed later, so no other text gets through.
        url = re.fullmatch(r"(https://([a-z0-9.-]+)(?:/[\w./%~+-]*)?)(?:[?#][^\s]*)?", r["source"] or "", re.A)
        if r["relation"] == "none" or not old:
            continue
        if new and new[:2] == old[:2] and not newer(new[2], old[2]):
            continue
        if url and url[2] in SITES[old[0]] and new and new[0] == old[0]:
            good.append((r["current"], new, url[1]))
        else:
            unclear.append(r["current"])
            print(f"unclear web result: {r!r}", file=sys.stderr)
    return good, unclear


def load():
    """Saved notes; {} before the first run. Unreadable notes are set aside, not fatal."""
    try:
        state = json.loads(STATE.read_text())
        datetime.date.fromisoformat(state["last_run"])
        state["findings"] = {k: f for k, f in state["findings"].items()
                             if parse(f["newer"]) and f["vendor"] in SITES and (f["current"] is None or parse(f["current"]))}
        return state
    except FileNotFoundError:
        return {}
    except (ValueError, KeyError, TypeError, AttributeError):
        STATE.replace(STATE.with_suffix(".unreadable.json"))
        print("model-check: earlier notes were unreadable and were set aside", file=sys.stderr)
        return {}


@contextlib.contextmanager
def locked():
    """One writer at a time, so a skip made during a check is not lost."""
    DIR.mkdir(parents=True, exist_ok=True)
    with (DIR / "lock").open("w") as f:
        fcntl.flock(f, fcntl.LOCK_EX)
        yield


def save(state):
    tmp = STATE.with_suffix(".tmp")
    tmp.write_text(json.dumps(state, indent=1))
    tmp.replace(STATE)


def opened(state, used):
    """Findings still worth showing: old model still used, new one not, not skipped or overtaken."""
    every = state.get("findings", {})
    in_use = {m[:2] for m in used.values()}
    explained = {parse(f["newer"])[:2] for f in every.values() if f["current"]}

    def overtaken(f):
        # Only a release the tool really lists can hide a lower one; a web claim, right or wrong, cannot.
        mine = parse(f["newer"])
        return any(g["current"] == f["current"] and g.get("listed") and parse(g["newer"])[:2] == mine[:2]
                   and newer(parse(g["newer"])[2], mine[2]) for g in every.values())

    return [(k, f) for k, f in sorted(every.items())
            if not f.get("skipped") and f["newer"] not in used and not overtaken(f)
            and (f["current"] in used if f["current"] else parse(f["newer"])[:2] not in explained | in_use)]


def line(f):
    if f["current"] is None:
        return f"{f['newer']} is new in {TOOL[f['vendor']]}. Nothing says yet which model it replaces."
    text = f"{f['newer']} can replace {f['current']}"
    if f.get("retires"):
        text += f", which retires {f['retires']}"
    if f["vendor"] in TOOL and not f.get("listed"):
        text += f" (not in {TOOL[f['vendor']]} yet)"
    return text + "."


def notify(text):
    script = 'on run argv\ndisplay notification (item 1 of argv) with title "Execute skills: model check"\nend run'
    try:
        subprocess.run(["osascript", "-e", script, text], capture_output=True, timeout=20)
    except (OSError, subprocess.TimeoutExpired):
        pass


def gather(used):
    """Ask every source; one retry after a pause, because a Mac that just woke may have no network yet."""
    sources = {"Codex": from_codex, "agy": from_agy, "the web": lambda: from_web(used)}
    got, errors = {}, {}
    for attempt in range(2):
        for name in [n for n in sources if n not in got]:
            try:
                got[name] = sources[name]()
                errors.pop(name, None)
            except Exception as e:
                errors[name] = f"{type(e).__name__}: {e}"
        if not errors or attempt:
            break
        time.sleep(float(os.environ.get("MODEL_CHECK_RETRY_WAIT", 60)))
    return got, errors


def check():
    print(datetime.datetime.now().strftime("Checked %Y-%m-%d %H:%M"))
    used = lineup()
    if not used:
        raise RuntimeError(f"no model names found in {LINEUP}")
    got, errors = gather(used)  # slow, so it runs before the notes are locked and read
    with locked():
        state = load()
        findings, today = state.setdefault("findings", {}), str(datetime.date.today())
        before = {(k, bool(f.get("listed"))) for k, f in opened(state, used)}

        def add(current, new, **extra):
            name = label(*new)
            if name != current and name not in used:
                f = findings.setdefault(f"{current or 'new'} -> {name}".lower(),
                                        {"current": current, "newer": name, "vendor": new[0], "found": today})
                f.update(extra)

        for vendor, tool in TOOL.items():
            if tool not in got:
                continue
            models, upgrades = got[tool]
            for current, old in used.items():
                for m in models:
                    if m[:2] == old[:2] and newer(m[2], old[2]):
                        add(current, m)
            for current, new, _ in upgrades:
                if current in used:
                    add(current, new)
            names, seen = {m[1] for m in models}, state.setdefault("seen", {})
            if vendor in seen:  # the first run only records what already exists
                for m in models:
                    if m[1] not in seen[vendor]:
                        add(None, m)
            seen[vendor] = sorted(names | set(seen.get(vendor, [])))
        web, unclear = got.get("the web", ([], []))
        for current, new, url in web:
            add(current, new, source=url)
        if unclear:
            errors["the web"] = "unclear answer about " + ", ".join(unclear)
        for f in findings.values():
            tool = TOOL.get(f["vendor"])
            if tool in got:
                models, upgrades = got[tool]
                f["listed"] = f["newer"] in {label(*m) for m in models}
                f["retires"] = next((d for c, _, d in upgrades if c == f["current"] and d), None)
        state.update(last_run=today, errors=errors)
        save(state)
    news = [line(f) for k, f in opened(state, used)
            if (k, bool(f.get("listed"))) not in before and (f.get("listed") or (k, True) not in before)]
    if errors:
        news.append("Could not fully check " + " or ".join(errors) + ".")
    if news:
        notify(" ".join(news) + " Ask Claude to show the model check.")
    show(False)
    for name, why in errors.items():
        print(f"{name}: {why}", file=sys.stderr)
    return 1 if errors else 0


def show(brief):
    launch = DIR / "launch.py"
    if launch.is_file() and launch.read_text() != LAUNCHER:
        launch.write_text(LAUNCHER)  # a job installed before a plugin rename looks up the old name
    state = load()
    if not state:
        if not brief:
            print("The model check has not run on this Mac yet.")
        return 0
    rows = [line(f) + ("" if brief or not f.get("source") else f" Source: {f['source']}") for _, f in opened(state, lineup())]
    age = (datetime.date.today() - datetime.date.fromisoformat(state["last_run"])).days
    problems = []
    if state.get("errors"):
        problems.append(f"The last check ({state['last_run']}) could not fully check {' or '.join(state['errors'])}.")
    if age > 15:
        problems.append(f"The weekly check last ran {age} days ago.")
    if brief:
        if rows or problems:
            print("Model check: " + " ".join(rows + problems))
        return 0
    print(f"Last check: {state['last_run']}")
    for i, row in enumerate(rows, 1):
        print(f"({i}) {row}")
    print("\n".join(problems) or ("" if rows else "No newer model found for the line-up."))
    return 0


def skip(which):
    with locked():
        state = load()
        keys = [k for k, _ in opened(state, lineup())]
        if which != "all":
            if not which.isdigit() or not 1 <= int(which) <= len(keys):
                print(f"model-check: no open finding {which}", file=sys.stderr)
                return 2
            keys = [keys[int(which) - 1]]
        for k in keys:
            state["findings"][k]["skipped"] = str(datetime.date.today())
            print("Skipped: " + line(state["findings"][k]))
        if keys:
            save(state)
    return 0


LAUNCHER = '''# Written by model-check.py install. Runs the check from the plugin version installed now.
import json, os, subprocess, sys
from pathlib import Path
data = json.loads((Path.home() / ".claude/plugins/installed_plugins.json").read_text())["plugins"]
found = sorted((e for k, v in data.items() if k.startswith("execute-skills-public@") for e in v), key=lambda x: x.get("scope") != "user")
scripts = [s for s in (Path(x["installPath"]) / "scripts/model-check.py" for x in found) if s.is_file()]
if not scripts:
    text = "The weekly model check did not run: the installed execute-skills-public has no model check."
    subprocess.run(["osascript", "-e", f'display notification "{text}" with title "Execute skills: model check"'])
    sys.exit(text)
os.execv(sys.executable, [sys.executable, str(scripts[0]), "check"])
'''


def launchctl(*args):
    return subprocess.run(["launchctl", *args], capture_output=True, text=True)


def install():
    DIR.mkdir(parents=True, exist_ok=True)
    (DIR / "launch.py").write_text(LAUNCHER)
    PLIST.parent.mkdir(parents=True, exist_ok=True)
    with PLIST.open("wb") as f:
        # A login shell for the owner's PATH, plus the usual install folders in case only ~/.zshrc adds them.
        path = 'PATH="$PATH:$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin" exec python3 "$0"'
        plistlib.dump({"Label": LABEL, "ProgramArguments": ["/bin/zsh", "-lc", path, str(DIR / "launch.py")],
                       "StartCalendarInterval": {"Weekday": 1, "Hour": 8, "Minute": 30},
                       "StandardOutPath": str(DIR / "log"), "StandardErrorPath": str(DIR / "log")}, f)
    domain = f"gui/{os.getuid()}"
    launchctl("bootout", f"{domain}/{LABEL}")
    p = launchctl("bootstrap", domain, str(PLIST))
    if p.returncode:
        sys.exit(f"model-check: launchctl failed: {p.stderr.strip()}")
    print(f"Installed. Runs Mondays at 8:30, local time. Job file: {PLIST}")
    return 0


def uninstall():
    launchctl("bootout", f"gui/{os.getuid()}/{LABEL}")
    PLIST.unlink(missing_ok=True)
    print("Removed the Monday job. Its notes stay in " + str(DIR))
    return 0


def main(a):
    if a == ["check"]:
        try:
            return check()
        except Exception as e:
            notify(f"The check failed: {e}")
            raise
    if a in (["show"], ["show", "--brief"]): return show(len(a) == 2)
    if len(a) == 2 and a[0] == "skip": return skip(a[1])
    if a == ["install"]: return install()
    if a == ["uninstall"]: return uninstall()
    print(__doc__, file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
