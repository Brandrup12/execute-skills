#!/usr/bin/env bash
set -uo pipefail
python3 - "$0" "$@" <<'PY'
import os, re, subprocess, sys, tempfile
from pathlib import Path

script = Path(sys.argv[1]).resolve()
root = script.parents[3]
args = sys.argv[2:]
email = re.compile(r"([\w.+%_-]+)@([\w-]+(?:\.[\w-]+)+)")
userinfo = re.compile(r"[a-zA-Z][\w+.-]*://[^/\s?#@]*@")
home = re.compile(r"(?<![\w.$}~>-])/(?:Users|home)/([\w.-]+)")
citation = re.compile(r"(?<!~/\.claude/)LEARNINGS\.md")
run = re.compile(r"~/\.cache/execute-skills/runs/(?!effort-test-\*(?![\w.-]))[\w.-]+")

def rules(path):
    try:
        lines = path.read_text().splitlines()
    except FileNotFoundError:
        if path.is_symlink() or os.getenv("EXECUTE_SKILLS_PRIVATE_TERMS"):
            sys.exit("FAIL private terms file not found")
        print("SKIP private terms file absent")
        return []
    patterns = []
    for n, line in enumerate(lines, 1):
        term = line.strip()
        if term and not term.startswith("#"):
            try:
                patterns.append(re.compile(term, re.I))
            except (re.error, OverflowError, RecursionError):
                sys.exit(f"FAIL private terms file:{n} invalid regex")
    return patterns

def hits(line, patterns):
    for local, domain in email.findall(userinfo.sub(" ", line.lower())):
        if domain.startswith("example.") or domain == "users.noreply.github.com":
            continue
        if (local, domain) != ("noreply", "anthropic.com"):
            yield "email"
            break
    if any(name not in ("username", "yourname", "your-user", "your-username", "USER", "NAME") for name in home.findall(line)):
        yield "home path"
    if citation.search(line):
        yield "citation"
    if run.search(line):
        yield "run folder"
    if any(pattern.search(line) for pattern in patterns):
        yield "private term"

def scan(path, patterns):
    with path.open(errors="replace") as f:
        for n, line in enumerate(f, 1):
            for reason in hits(line, patterns):
                yield f"FAIL {path}:{n} {reason}"

def self_test(folder):
    config = folder / "terms"
    config.write_text("# comment\n  \nplanted[0-9]\n")
    patterns = rules(config)
    sample = folder / "sample"
    runs = "~/.cache/execute-skills/runs/"
    clean = ("noreply@anthropic.com a@users.noreply.github.com t@example.com smoke@example.invalid "
             "https://x@host.invalid $T/home/person https://example.com/home/x /Users/<name> ~/.claude/LEARNINGS.md "
             f"{runs} {runs}<id> {runs}effort-test-* comment\n")
    sample.write_text(clean)
    if list(scan(sample, patterns)):
        sys.exit("FAIL self-test clean sample")
    for reason, value in [("email", "a@host.invalid"), ("home path", "/Users/person"),
                          ("home path", "file:///Users/person"), ("home path", "file:///home/person"),
                          ("home path", "//Users/person"), ("home path", "/home/person"), ("citation", "LEARNINGS.md"),
                          ("run folder", runs + "sample"), ("private term", "PLANTED7")]:
        sample.write_text(clean + value)
        if list(scan(sample, patterns)) != [f"FAIL {sample}:2 {reason}"]:
            sys.exit(f"FAIL self-test {reason}")
    os.environ["EXECUTE_SKILLS_PRIVATE_TERMS"] = "set"
    try:
        rules(folder / "missing")
    except SystemExit:
        return
    sys.exit("FAIL self-test missing private terms file")

def main():
    if args == ["--self-test"]:
        with tempfile.TemporaryDirectory() as folder:
            self_test(Path(folder))
        return 0
    config = os.getenv("EXECUTE_SKILLS_PRIVATE_TERMS") or "~/.config/execute-skills/private-terms.txt"
    patterns = rules(Path(config).expanduser())
    paths = [os.path.abspath(arg) for arg in args]
    os.chdir(root)
    files = subprocess.check_output(["git", "ls-files", "-zco", "--exclude-standard", "--", *paths])
    failed = False
    for name in filter(None, os.fsdecode(files).split("\0")):
        path = Path(name)
        if path.parts[0] == "docs" or path.absolute() == script or path.is_symlink() or not path.is_file():
            continue
        for failure in scan(path, patterns):
            print(failure)
            failed = True
    return int(failed)

try:
    sys.exit(main())
except (OSError, UnicodeError, subprocess.CalledProcessError) as error:
    sys.exit(f"FAIL public scan {type(error).__name__}")
PY
