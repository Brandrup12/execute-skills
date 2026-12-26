#!/usr/bin/env python3
"""Turn an execute-skills runs root into runs.csv, dispatches.csv and gates.csv.

Usage: run-metrics.py [--runs DIR] --out DIR
Read-only over --runs; writes only under --out. Odd or old folders give empty cells.
"""
import csv, json, os, re, sys
from datetime import datetime, timezone

DISPATCH_COLS = "run,path,kind,phase,started_utc,ended_utc,duration_s,input_tokens,cached_input_tokens,output_tokens,status".split(",")
TOK_KEYS = ("input_tokens", "cached_input_tokens", "output_tokens")
GATE_COLS = "run,gate,result,kept_critical_high,dropped,seats,kept_by,unique_kept".split(",")
RUN_COLS = "run,skill,branch,pr_url,started_utc,ended_utc,wall_min,tasks,builds,fix_rounds,gates,gates_passed,outcome".split(",")
GATE_RE = re.compile(r"result:\s*(PASS|FAIL)\s+kept_critical_high=(\d+)\s+dropped=(\d+)\s+seats=(\S*)(?:\s+kept_by=(\S*))?(?:\s+unique=(\S*))?")


def usage():
    print("usage: run-metrics.py [--runs DIR] --out DIR", file=sys.stderr)
    sys.exit(2)


def iso(t):
    try:
        return "" if t is None else datetime.fromtimestamp(t, timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    except Exception:
        return ""  # overflow or NaN: blank the cell, keep the run


def num(v):
    try:
        return None if v is None else int(v)
    except Exception:
        return None


def parse_iso(s):
    try:
        d = datetime.fromisoformat(str(s).replace("Z", "+00:00"))
        return (d if d.tzinfo else d.replace(tzinfo=timezone.utc)).timestamp()
    except Exception:
        return None


def birth(p):
    try:
        st = os.stat(p)
        return getattr(st, "st_birthtime", st.st_mtime)
    except OSError:
        return None


def mtime(p):
    try:
        return os.stat(p).st_mtime
    except OSError:
        return None


def phase_of(rel):
    p = "/" + rel
    if "plan-review" in p: return "plan-review"
    if re.search(r"/(final-)?fix|/replacement", p): return "fix"  # before final: final-r1/fix and final-fix-1/build are fixes
    if re.search(r"/final-r\d+", p): return "final"
    if re.search(r"/depth-r\d+", p): return "review"
    if "challenge" in p: return "challenge"
    if "capture" in p: return "capture"
    if "/build" in p: return "build"
    if "/review" in p: return "review"
    return "other"


def codex_row(d):
    ev, last = os.path.join(d, "events.jsonl"), os.path.join(d, "last.md")
    start, end = birth(ev), mtime(last)
    keys = ("input_tokens", "cached_input_tokens", "output_tokens")
    evs = []
    try:
        with open(ev, errors="replace") as f:
            for line in f:
                try:
                    o = json.loads(line)
                    if o.get("type") != "turn.completed":
                        continue
                    u = o.get("usage") or {}
                    evs.append({k: num(u.get(k)) for k in keys})  # a missing counter stays empty
                except Exception:
                    continue
    except OSError:
        pass
    # usage per folder: cumulative within a session, so monotonic events (a resumed retry appended to the same events.jsonl) take the last one, otherwise sum
    mono = all(all(b[k] is None or a[k] is None or b[k] >= a[k] for k in keys) for a, b in zip(evs, evs[1:]))
    tok = {}
    for k in keys:
        vals = [e[k] for e in evs if e[k] is not None]
        if vals:
            tok[k] = (evs[-1][k] if evs[-1][k] is not None else vals[-1]) if mono else sum(vals)
    try:
        ok = os.path.getsize(last) > 0
    except OSError:
        ok = False
    dur = None if start is None or end is None or end < start else round(end - start)
    return start, end, dur, tok, "ok" if ok else "empty"


def carbon_row(d):
    rj = os.path.join(d, "result.json")
    try:
        with open(rj) as f:
            r = json.load(f)
        if not isinstance(r, dict) or "status" not in r:
            return None
    except Exception:
        return None
    u = r.get("usage") if isinstance(r.get("usage"), dict) else {}
    end = mtime(rj)
    try:
        dur = round(float(r.get("duration_seconds")))
    except Exception:
        dur = None
    start = end - dur if end is not None and dur is not None else None
    tok = {"input_tokens": u.get("input_tokens"), "cached_input_tokens": u.get("cache_read_tokens"), "output_tokens": u.get("output_tokens")}
    return start, end, dur, tok, "" if r.get("status") is None else str(r["status"]).lower()


def gate_row(run, rd, name):
    first = ""
    try:
        with open(os.path.join(rd, name, "verdict.md"), errors="replace") as f:
            first = f.readline()
    except OSError:
        pass
    m = GATE_RE.match(first)
    if m:
        return [run, name, *m.group(1, 2, 3, 4), m.group(5) or "", m.group(6) or ""]
    res = "FAIL" if "FAIL" in first else "PASS" if "PASS" in first else "unknown"
    return [run, name, res, "", "", "", "", ""]


def scan_run(runs, run):
    rd = os.path.join(runs, run)
    disp = []
    for root, dirs, files in os.walk(rd):
        dirs[:] = [d for d in dirs if d != "carbon-failed"]
        dirs.sort()
        rel = os.path.relpath(root, rd)
        if rel == ".":
            continue
        try:
            if "events.jsonl" in files and "last.md" in files:
                kind, (s, e, dur, tok, st) = "codex", codex_row(root)
            else:
                a = carbon_row(root) if "result.json" in files else None
                if not a:
                    continue
                try:
                    with open(os.path.join(root, "model"), errors="replace") as f:
                        match = re.match(r"^gemini-(?:4-)?([a-z]+)-", f.read())
                except OSError:
                    match = None
                kind, (s, e, dur, tok, st) = match.group(1) if match else "carbon", a
        except Exception:
            continue
        ph = phase_of(rel)
        si, ei = iso(s), iso(e)
        if not si: s = None  # unrepresentable time: blank it and keep it out of run bounds
        if not ei: e = None
        sid = ""
        if kind == "codex":
            try:
                with open(os.path.join(root, "session-id"), errors="replace") as f:
                    sid = f.read().strip()
            except OSError:
                pass
        disp.append(dict(phase=ph, s=s, e=e, sid=sid, rel=rel, tok=tok, row=[
            run, rel, kind, ph, si, ei, "" if dur is None else dur,
            *[("" if tok.get(k) is None else tok[k]) for k in TOK_KEYS], st]))
    # a resumed Codex session reports cumulative usage: each counter becomes the delta over the last earlier
    # dispatch that reported it; a drop (not cumulative after all) keeps the raw value
    groups = {}
    for d in disp:
        if d["sid"]:
            groups.setdefault(d["sid"], []).append(d)
    for g in groups.values():
        g.sort(key=lambda d: (d["s"] is None, d["s"] or 0, d["rel"]))
        for i, k in enumerate(TOK_KEYS):
            last = None
            for cur in g:
                c = cur["tok"].get(k)
                if c is None:
                    continue
                if last is not None and c >= last:
                    cur["row"][7 + i] = c - last
                last = c
    try:
        subs = sorted(x for x in os.listdir(rd) if os.path.isdir(os.path.join(rd, x)))
    except OSError:
        subs = []
    gate_names = [x for x in subs if x == "plan-review"]
    for pre in ("challenge-r", "depth-r", "final-r"):
        gate_names += sorted((x for x in subs if re.fullmatch(re.escape(pre) + r"\d+", x)), key=lambda x: int(x[len(pre):]))
    gates = [gate_row(run, rd, g) for g in gate_names]
    tasks = sum(1 for x in subs if re.fullmatch(r"task-\d+", x))
    starts = [d["s"] for d in disp if d["s"] is not None]
    ends = [d["e"] for d in disp if d["e"] is not None]
    meta = {}
    try:
        with open(os.path.join(rd, "run.json")) as f:
            j = json.load(f)
        if isinstance(j, dict):
            meta = j
    except Exception:
        pass
    start = parse_iso(meta["started_utc"]) if meta.get("started_utc") else None
    end = parse_iso(meta["ended_utc"]) if meta.get("ended_utc") else None
    if start is None: start = min(starts) if starts else birth(rd)
    if end is None: end = max(ends) if ends else None
    wall = "" if start is None or end is None or end < start else "%.1f" % ((end - start) / 60)
    g = lambda k: "" if meta.get(k) is None else str(meta[k])
    row = [run, g("skill"), g("branch"), g("pr_url"), iso(start), iso(end), wall, tasks,
           sum(d["phase"] == "build" for d in disp), sum(d["phase"] == "fix" for d in disp),
           len(gates), sum(x[2] == "PASS" for x in gates), g("outcome")]
    return start, row, [d["row"] for d in disp], gates


def write(path, cols, rows):
    with open(path, "w", newline="") as f:
        w = csv.writer(f, lineterminator="\n")
        w.writerow(cols)
        w.writerows(rows)


def main(argv):
    runs, out, i = os.path.expanduser("~/.cache/execute-skills/runs"), None, 0
    while i < len(argv):
        if argv[i] in ("--runs", "--out") and i + 1 < len(argv):
            if argv[i] == "--runs": runs = argv[i + 1]
            else: out = argv[i + 1]
            i += 2
        else:
            usage()
    if not out or not os.path.isdir(runs):
        usage()
    results = []
    for run in sorted(os.listdir(runs)):
        if run != "bin" and os.path.isdir(os.path.join(runs, run)):
            try:
                results.append(scan_run(runs, run))
            except Exception:
                continue  # shortcut: skip a run that cannot be read at all
    results.sort(key=lambda r: (r[0] is None, r[0] or 0, r[1][0]))
    os.makedirs(out, exist_ok=True)
    drows = [d for r in results for d in r[2]]
    grows = [g for r in results for g in r[3]]
    write(os.path.join(out, "runs.csv"), RUN_COLS, [r[1] for r in results])
    write(os.path.join(out, "dispatches.csv"), DISPATCH_COLS, drows)
    write(os.path.join(out, "gates.csv"), GATE_COLS, grows)
    print("runs=%d dispatches=%d gates=%d out=%s" % (len(results), len(drows), len(grows), out))


if __name__ == "__main__":
    main(sys.argv[1:])
