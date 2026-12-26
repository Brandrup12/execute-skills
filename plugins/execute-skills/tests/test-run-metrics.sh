#!/usr/bin/env bash
set -uo pipefail
export TZ=UTC
SCRIPT="$(cd "$(dirname "$0")/.." && pwd)/scripts/run-metrics.py"
TMP="$(mktemp -d)" || exit 1
TMP="$(cd "$TMP" && pwd -P)" || exit 1
trap 'rm -rf "$TMP"' EXIT
fail=0
check() {
  if [ "$2" = "$3" ]; then echo "PASS: $1"; else echo "FAIL: $1 (expected '$2' got '$3')"; fail=1; fi
}
R="$TMP/runs"; O="$TMP/out"
mkdir -p "$R"
turn() { printf '{"type":"turn.completed","usage":{"input_tokens":%s,"cached_input_tokens":%s,"output_tokens":%s,"reasoning_output_tokens":9}}\n' "$1" "$2" "$3"; }
codex() { # dir
  mkdir -p "$1"; { printf '{"type":"thread.started"}\n'; turn 100 40 10; turn 200 60 20; } > "$1/events.jsonl"; echo done > "$1/last.md"
}

# full run
F="$R/full"; mkdir -p "$F"
codex "$F/task-1/build"; codex "$F/task-1/fix-1"
mkdir -p "$F/task-2/build"
echo '{"status":"SUCCESS"}' > "$F/task-2/build/result.json"
echo gemini-helium-low > "$F/task-2/build/model"
mkdir -p "$F/final-r1/carbon"
echo '{"status":"SUCCESS","duration_seconds":59.6,"usage":{"input_tokens":7,"cache_read_tokens":3,"output_tokens":5}}' > "$F/final-r1/carbon/result.json"
echo gemini-4-carbon-high > "$F/final-r1/carbon/model"
mkdir -p "$F/final-r2/carbon/carbon-failed"
echo '{"status":"SUCCESS"}' > "$F/final-r2/carbon/result.json"
echo gemini-4-hydrogen-high > "$F/final-r2/carbon/model"
echo '{"status":"ERROR"}' > "$F/final-r2/carbon/carbon-failed/result.json"
echo 'result: PASS kept_critical_high=0 dropped=2 seats=astra,opus' > "$F/final-r1/verdict.md"
echo '{"skill":"execute","branch":"b/x","started_utc":"2026-01-01T00:00:00Z","ended_utc":"2026-01-01T00:30:00Z","outcome":"merged","pr_url":"https://x/1"}' > "$F/run.json"
# old-style run with prose verdict
Old="$R/old"; mkdir -p "$Old/plan-review"; codex "$Old/task-1/review-1"
echo 'Verdict: PASS (no findings)' > "$Old/plan-review/verdict.md"
# new-format verdicts: counts, none, carbon-small
mkdir -p "$F/final-r2" "$F/final-r3"
echo 'result: FAIL kept_critical_high=2 dropped=1 seats=astra,carbon-small,opus kept_by=astra:2,opus:1 unique=astra:1' > "$F/final-r2/verdict.md"
echo 'result: PASS kept_critical_high=0 dropped=0 seats=astra,opus kept_by=none unique=none' > "$F/final-r3/verdict.md"
# broken run
B="$R/broken"; mkdir -p "$B/task-1/build" "$B/final-r1"
printf 'not json\n' > "$B/task-1/build/events.jsonl"; : > "$B/task-1/build/last.md"
# phase-only Codex folders
for d in plan-review/seat challenge/c1 capture/cap task-1/replacement misc/thing final-r1/fix final-fix-1/build; do codex "$Old/$d"; done
# session run: resumed fix with cumulative usage, non-monotonic events, depth gate, huge duration
S="$R/sess"; mkdir -p "$S/task-1/build" "$S/task-1/fix-1" "$S/task-2/build" "$S/depth-r1/neon"
{ turn 1000 400 100; } > "$S/task-1/build/events.jsonl"; echo done > "$S/task-1/build/last.md"; echo sid-1 > "$S/task-1/build/session-id"
{ turn 1500 600 150; } > "$S/task-1/fix-1/events.jsonl"; echo done > "$S/task-1/fix-1/last.md"; echo sid-1 > "$S/task-1/fix-1/session-id"
{ turn 300 30 30; turn 50 20 10; } > "$S/task-2/build/events.jsonl"; echo done > "$S/task-2/build/last.md"
# per-counter delta: fix-1 lacks cached_input_tokens, so fix-2's cached delta is over build, the last dispatch that reported it
mkdir -p "$S/task-3/build" "$S/task-3/fix-1" "$S/task-3/fix-2"
turn 1000 400 100 > "$S/task-3/build/events.jsonl"
echo '{"type":"turn.completed","usage":{"input_tokens":1500,"output_tokens":150}}' > "$S/task-3/fix-1/events.jsonl"
turn 1600 700 160 > "$S/task-3/fix-2/events.jsonl"
for d in build fix-1 fix-2; do echo done > "$S/task-3/$d/last.md"; echo sid-3 > "$S/task-3/$d/session-id"; done
printf '\xff\xfe\n' > "$S/task-2/build/session-id"  # undecodable session id must not drop the run
echo '{"status":"SUCCESS","duration_seconds":1e20,"usage":{"input_tokens":1}}' > "$S/depth-r1/neon/result.json"
echo gemini-4-neon-high > "$S/depth-r1/neon/model"
mkdir -p "$S/missing" "$S/invalid"
echo '{"status":"SUCCESS"}' > "$S/missing/result.json"
echo '{"status":"SUCCESS"}' > "$S/invalid/result.json"
echo invalid > "$S/invalid/model"
echo 'result: FAIL kept_critical_high=1 dropped=0 seats=astra,opus' > "$S/depth-r1/verdict.md"
# loose file and bin
echo x > "$R/approved-rules.md"; mkdir -p "$R/bin"; codex "$R/bin/task-1/build"
touch -t 202601010000 "$F/task-1/build/events.jsonl"
find "$Old" -name last.md -exec touch -t 202601010000 {} +
touch -t 202601020000 "$Old/task-1/review-1/last.md"
touch -t 202601010010 "$F/task-1/build/last.md" "$F/task-1/fix-1/last.md" "$F/final-r1/carbon/result.json"

# chronology fixtures: touch -t on events.jsonl sets the start time (on macOS a past mtime lowers the birth time, on Linux mtime is the start)
O2="$R/order"
sess() { # dir sid start(touch -t) in cached out
  mkdir -p "$1"; turn "$4" "$5" "$6" > "$1/events.jsonl"; echo done > "$1/last.md"; echo "$2" > "$1/session-id"; touch -t "$3" "$1/events.jsonl"
}
# lexically-later path is chronologically earlier
sess "$O2/task-1/zz-first" sid-a 202602010000 1000 400 100
sess "$O2/task-1/aa-second" sid-a 202602010001 1500 600 150
# equal -> 0, drop -> raw, then delta against the dropped value
sess "$O2/task-2/d1" sid-b 202602010000 1000 100 10
sess "$O2/task-2/d2" sid-b 202602010001 1000 150 10
sess "$O2/task-2/d3" sid-b 202602010002 400 120 5
sess "$O2/task-2/d4" sid-b 202602010003 700 200 5
# identical start time: rel path breaks the tie (bb is created first, aa sorts first)
sess "$O2/task-3/bb" sid-c 202602010000 500 200 50
sess "$O2/task-3/aa" sid-c 202602010000 300 100 20

before="$(cd "$TMP" && find . | sort)"
out="$(python3 "$SCRIPT" --runs "$R" --out "$O")"; rc=$?
check "exit 0" 0 "$rc"
check "summary line" "runs=5 dispatches=31 gates=7 out=$O" "$out"
after="$(cd "$TMP" && find . | sort | grep -v '^./out')"
before="$(printf '%s\n' "$before" | grep -v '^./out')"
check "nothing written outside --out" "$before" "$after"

check "runs header" "run,skill,branch,pr_url,started_utc,ended_utc,wall_min,tasks,builds,fix_rounds,gates,gates_passed,outcome" "$(head -1 "$O/runs.csv")"
check "dispatches header" "run,path,kind,phase,started_utc,ended_utc,duration_s,input_tokens,cached_input_tokens,output_tokens,status" "$(head -1 "$O/dispatches.csv")"
check "gates header" "run,gate,result,kept_critical_high,dropped,seats,kept_by,unique_kept" "$(head -1 "$O/gates.csv")"

q() { python3 - "$O" "$1" <<'PY'
import csv, sys
rows = list(csv.DictReader(open(sys.argv[1] + "/" + sys.argv[2].split(":")[0] + ".csv")))
print(eval(sys.argv[2].split(":", 1)[1], {"rows": rows}))
PY
}
check "dispatch row count" 31 "$(q 'dispatches:len(rows)')"
check "model identifies hydrogen in carbon folder" hydrogen "$(q 'dispatches:[r["kind"] for r in rows if r["run"]=="full" and r["path"]=="final-r2/carbon"][0]')"
check "model identifies helium" helium "$(q 'dispatches:[r["kind"] for r in rows if r["run"]=="full" and r["path"]=="task-2/build"][0]')"
check "carbon model identified" carbon "$(q 'dispatches:[r["kind"] for r in rows if r["run"]=="full" and r["path"]=="final-r1/carbon"][0]')"
check "missing model defaults to carbon" carbon "$(q 'dispatches:[r["kind"] for r in rows if r["run"]=="sess" and r["path"]=="missing"][0]')"
check "invalid model defaults to carbon" carbon "$(q 'dispatches:[r["kind"] for r in rows if r["run"]=="sess" and r["path"]=="invalid"][0]')"
check "failed carbon attempt is excluded" 0 "$(q 'dispatches:len([r for r in rows if "carbon-failed" in r["path"]])')"
ph() { q "dispatches:[r[\"phase\"] for r in rows if r[\"run\"]==\"$1\" and r[\"path\"]==\"$2\"][0]"; }
check "phase build" build "$(ph full task-1/build)"
check "phase fix" fix "$(ph full task-1/fix-1)"
check "phase final" final "$(ph full final-r1/carbon)"
check "phase review" review "$(ph old task-1/review-1)"
check "phase plan-review" plan-review "$(ph old plan-review/seat)"
check "phase challenge" challenge "$(ph old challenge/c1)"
check "phase capture" capture "$(ph old capture/cap)"
check "phase replacement is fix" fix "$(ph old task-1/replacement)"
check "phase other" other "$(ph old misc/thing)"
check "phase final-r fix is fix" fix "$(ph old final-r1/fix)"
check "phase final-fix build is fix" fix "$(ph old final-fix-1/build)"
check "codex ended_utc is last.md mtime" 2026-01-01T00:10:00Z "$(q 'dispatches:[r["ended_utc"] for r in rows if r["path"]=="task-1/build" and r["run"]=="full"][0]')"
check "carbon ended_utc is result.json mtime" 2026-01-01T00:10:00Z "$(q 'dispatches:[r["ended_utc"] for r in rows if r["kind"]=="carbon"][0]')"
check "carbon started_utc is end minus duration" 2026-01-01T00:09:00Z "$(q 'dispatches:[r["started_utc"] for r in rows if r["kind"]=="carbon"][0]')"
check "monotonic events take last, not sum" "200,60,20" "$(q 'dispatches:[",".join([r["input_tokens"],r["cached_input_tokens"],r["output_tokens"]]) for r in rows if r["path"]=="task-1/build" and r["run"]=="full"][0]')"
# birth time cannot be set, so only the negative case (end before start) is deterministic
check "negative codex duration is empty" "" "$(q 'dispatches:[r["duration_s"] for r in rows if r["path"]=="task-1/fix-1" and r["run"]=="full"][0]')"
check "historical model keeps its family kind" neon "$(q 'dispatches:[r["kind"] for r in rows if r["path"]=="depth-r1/neon"][0]')"
check "carbon duration" 60 "$(q 'dispatches:[r["duration_s"] for r in rows if r["kind"]=="carbon"][0]')"
check "carbon status" success "$(q 'dispatches:[r["status"] for r in rows if r["kind"]=="carbon"][0]')"
check "carbon tokens" "7,3,5" "$(q 'dispatches:[",".join([r["input_tokens"],r["cached_input_tokens"],r["output_tokens"]]) for r in rows if r["kind"]=="carbon"][0]')"
check "broken run empty cells" "empty||" "$(q 'dispatches:[r["status"]+"|"+r["input_tokens"]+"|"+r["output_tokens"] for r in rows if r["run"]=="broken"][0]')"
dt() { q "dispatches:[\",\".join([r[\"input_tokens\"],r[\"cached_input_tokens\"],r[\"output_tokens\"]]) for r in rows if r[\"run\"]==\"sess\" and r[\"path\"]==\"$1\"][0]"; }
check "resumed fix reports session delta" "500,200,50" "$(dt task-1/fix-1)"
check "first dispatch of a session keeps its own usage" "1000,400,100" "$(dt task-1/build)"
check "non-monotonic events are summed" "350,50,40" "$(dt task-2/build)"
check "missing counter stays empty, others delta" "500,,50" "$(dt task-3/fix-1)"
check "delta over last dispatch reporting each counter" "100,300,10" "$(dt task-3/fix-2)"
od() { q "dispatches:[\",\".join([r[\"input_tokens\"],r[\"cached_input_tokens\"],r[\"output_tokens\"]]) for r in rows if r[\"run\"]==\"order\" and r[\"path\"]==\"$1\"][0]"; }
check "chronologically first keeps raw usage despite later path" "1000,400,100" "$(od task-1/zz-first)"
check "delta is against the chronologically earlier dispatch" "500,200,50" "$(od task-1/aa-second)"
check "equal cumulative value gives first dispatch raw" "1000,100,10" "$(od task-2/d1)"
check "equal cumulative value gives delta 0" "0,50,0" "$(od task-2/d2)"
check "drop keeps raw value" "400,120,5" "$(od task-2/d3)"
check "delta after a drop is against the dropped value" "300,80,0" "$(od task-2/d4)"
check "start-time tie: lexically first keeps raw" "300,100,20" "$(od task-3/aa)"
check "start-time tie: broken by rel path, later path is delta" "200,100,30" "$(od task-3/bb)"
check "phase depth-r is review" review "$(ph sess depth-r1/neon)"
check "huge duration blanks times, keeps run" "|1" "$(q 'dispatches:[r["started_utc"]+"|"+r["input_tokens"] for r in rows if r["run"]=="sess" and r["kind"]=="neon"][0]')"
check "run with huge duration kept" 1 "$(q 'runs:len([r for r in rows if r["run"]=="sess"])')"
check "depth-r1 gate row" "FAIL,1" "$(q 'gates:[r["result"]+","+r["kept_critical_high"] for r in rows if r["run"]=="sess" and r["gate"]=="depth-r1"][0]')"
check "gate rows" 7 "$(q 'gates:len(rows)')"
check "structured gate" "PASS,0,2,astra,opus" "$(q 'gates:[r["result"]+","+r["kept_critical_high"]+","+r["dropped"]+","+r["seats"] for r in rows if r["run"]=="full"][0]')"
check "new-format kept_by and unique_kept" "astra:2,opus:1|astra:1" "$(q 'gates:[r["kept_by"]+"|"+r["unique_kept"] for r in rows if r["run"]=="full" and r["gate"]=="final-r2"][0]')"
check "seats keeps carbon-small" "astra,carbon-small,opus" "$(q 'gates:[r["seats"] for r in rows if r["run"]=="full" and r["gate"]=="final-r2"][0]')"
check "none passes through" "none|none" "$(q 'gates:[r["kept_by"]+"|"+r["unique_kept"] for r in rows if r["run"]=="full" and r["gate"]=="final-r3"][0]')"
check "older structured line has empty new cells" "|" "$(q 'gates:[r["kept_by"]+"|"+r["unique_kept"] for r in rows if r["run"]=="full" and r["gate"]=="final-r1"][0]')"
check "prose verdict has empty new cells" "|" "$(q 'gates:[r["kept_by"]+"|"+r["unique_kept"] for r in rows if r["run"]=="old"][0]')"
check "every gate row has header width" 8 "$(q 'gates:max(len(r) for r in rows) if all(None not in r.values() for r in rows) else 0')"
check "prose gate" "PASS||" "$(q 'gates:[r["result"]+"|"+r["kept_critical_high"]+"|"+r["seats"] for r in rows if r["run"]=="old"][0]')"
check "missing verdict unknown" unknown "$(q 'gates:[r["result"] for r in rows if r["run"]=="broken"][0]')"
check "run.json override" "execute,b/x,https://x/1,merged,2026-01-01T00:00:00Z,30.0" "$(q 'runs:[",".join([r["skill"],r["branch"],r["pr_url"],r["outcome"],r["started_utc"],r["wall_min"]]) for r in rows if r["run"]=="full"][0]')"
check "run counts" "2,2,1,3,2" "$(q 'runs:[",".join([r["tasks"],r["builds"],r["fix_rounds"],r["gates"],r["gates_passed"]]) for r in rows if r["run"]=="full"][0]')"
check "old run has no run.json fields" "|" "$(q 'runs:[r["skill"]+"|"+r["outcome"] for r in rows if r["run"]=="old"][0]')"
check "old run gates passed" "2,1" "$(q 'runs:[r["gates"]+","+r["gates_passed"] for r in rows if r["run"]=="old"][0]')"
check "runs sorted by start, run.json run first" full "$(q 'runs:rows[0]["run"]')"
check "old fallback ended_utc is latest dispatch end" 2026-01-02T00:00:00Z "$(q 'runs:[r["ended_utc"] for r in rows if r["run"]=="old"][0]')"
check "old fallback started_utc present" yes "$(q 'runs:"yes" if [r["started_utc"] for r in rows if r["run"]=="old"][0].endswith("Z") else "no"')"
check "bin excluded" 0 "$(q 'runs:len([r for r in rows if r["run"]=="bin"])')"

python3 "$SCRIPT" --runs "$R" 2>/dev/null; check "missing --out exits 2" 2 "$?"
python3 "$SCRIPT" --runs "$TMP/nope" --out "$TMP/o2" 2>/dev/null; check "bad --runs exits 2" 2 "$?"

[ "$fail" = 0 ] && echo "ALL PASS"
exit "$fail"
