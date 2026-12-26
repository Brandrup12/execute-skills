#!/usr/bin/env bash
set -uo pipefail
SCRIPT="$(cd "$(dirname "$0")/.." && pwd)/scripts/carbon-run.sh"
TMP="$(mktemp -d)" || exit 1
TMP="$(cd "$TMP" && pwd -P)" || exit 1
trap 'rm -rf "$TMP"' EXIT
fail=0
check() {
  if [ "$2" = "$3" ]; then echo "PASS: $1"; else echo "FAIL: $1 (expected '$2' got '$3')"; fail=1; fi
}

# PATH is populated explicitly so no real agy can be reached, even via HOME.
mkdir -p "$TMP/path" "$TMP/home" "$TMP/work" "$TMP/extra one" "$TMP/extra2" "$TMP/state"
real_python="$(command -v python3)"
for command in bash python3 perl dirname basename mkdir rm cat grep awk sed tr pwd chmod tail env ln mv; do
  ln -s "$(command -v "$command")" "$TMP/path/$command"
done
export HOME="$TMP/home" PATH="$TMP/path" STUB_DIR="$TMP/state"
cat > "$TMP/fake-carbon" <<'PY'
#!/usr/bin/env python3
import json, os, sys, time
from pathlib import Path
state = Path(os.environ['STUB_DIR'])
if sys.argv[1:] == ['models']:
    (state / 'models-stdin').write_text(sys.stdin.read())
    time.sleep(float(os.environ.get('STUB_MODELS_SLEEP', '0')))
    if os.environ.get('STUB_REMOVE_CWD'):
        os.rmdir(os.environ['STUB_REMOVE_CWD'])
    if os.environ.get('STUB_BLOCK_MODEL'):
        Path(os.environ['STUB_BLOCK_MODEL']).mkdir()
    print(os.environ.get('STUB_MODELS', 'gemini-4-carbon-low\ngemini-4-carbon-medium\ngemini-4-carbon-high'))
    sys.exit(int(os.environ.get('STUB_MODELS_RC', '0')))
args = sys.argv[1:]
model = args[args.index('--model') + 1]
family = model.split('-')[-2].upper()
with (state / 'calls.jsonl').open('a') as f:
    f.write(json.dumps(args) + '\n')
(state / 'argv.json').write_text(json.dumps(args))
(state / 'cwd').write_text(os.getcwd())
(state / 'stdin').write_text(sys.stdin.read())
(state / 'tmpdir').write_text(os.environ.get('TMPDIR', ''))
time.sleep(float(os.environ.get('STUB_CALL_SLEEP', '0')))
print(os.environ.get('STUB_' + family + '_OUTPUT', os.environ.get('STUB_OUTPUT', '{"conversation_id":"conv-123","status":"SUCCESS","response":"CARBON_OK report"}')))
print(os.environ.get('STUB_STDERR', ''), file=sys.stderr)
sys.exit(int(os.environ.get('STUB_' + family + '_RC', os.environ.get('STUB_RC', '0'))))
PY
chmod +x "$TMP/fake-carbon"
cat > "$TMP/fake-sandbox" <<'SH'
#!/bin/bash
printf '%s\n' "$@" > "$STUB_DIR/sandbox-argv"
printf '%s' "$TMPDIR" > "$STUB_DIR/sandbox-tmpdir"
shift 2
exec "$@"
SH
chmod +x "$TMP/fake-sandbox"
export CARBON_SANDBOX_EXEC="$TMP/fake-sandbox"
printf '%s\n' 'Review these changes.' 'Keep both lines.' > "$TMP/brief.md"
printf '{}' > "$TMP/schema.json"
run() { rm -f "$TMP/state/argv.json"; CARBON_BIN="$TMP/fake-carbon" bash "$SCRIPT" "$@"; }
argv_check() { # description, Python expression over args
  local result
  result="$(python3 - "$TMP/state/argv.json" "$2" <<'PY'
import json, sys
args = json.load(open(sys.argv[1]))
print('yes' if '--dangerously-skip-permissions' not in args and eval(sys.argv[2], {'args': args}) else 'no')
PY
)"
  check "$1" yes "$result"
}

# Availability checks use only the fake and isolated PATH/HOME.
out="$(run --probe)"; rc=$?
check 'probe available' 0 "$rc"
check 'model listing stdin empty' '' "$(cat "$TMP/state/models-stdin")"
check 'probe summary' 'carbon=available model=gemini-4-carbon-high' "$out"
argv_check 'probe requests low model' "args[args.index('--model')+1] == 'gemini-4-carbon-low'"
argv_check 'probe uses plan mode and sandbox' "args[args.index('--mode')+1] == 'plan' and '--sandbox' in args"
argv_check 'probe uses short print timeout' "args[args.index('--print-timeout')+1] == '120s'"
argv_check 'probe prompt' "'--print=Reply with exactly: CARBON_OK' in args"
out="$(run --probe --effort medium)"; rc=$?
check 'probe chosen effort' 'carbon=available model=gemini-4-carbon-medium' "$out"
check 'probe chosen effort exit' 0 "$rc"
out="$(CARBON_SANDBOX_EXEC="$TMP/missing" run --probe)"; rc=$?
check 'probe without write sandbox succeeds' 0 "$rc"
check 'probe reports write unavailable' 'carbon=available model=gemini-4-carbon-high write=unavailable' "$out"
rm -f "$TMP/state/calls.jsonl"
STUB_MODELS=$'gemini-4-carbon-low\ngemini-4-carbon-high' run --probe >"$TMP/out" 2>"$TMP/err"; rc=$?
check 'probe requires carbon medium' 5 "$rc"
check 'missing carbon effort makes no live call' no "$([ -e "$TMP/state/argv.json" ] && echo yes || echo no)"
STUB_MODELS=$'gemini-helium-low\ngemini-helium-high' run --probe --family helium >"$TMP/out" 2>"$TMP/err"; rc=$?
check 'probe requires helium medium' 5 "$rc"
check 'missing helium effort makes no live call' no "$([ -e "$TMP/state/argv.json" ] && echo yes || echo no)"
run --probe --family hydrogen >"$TMP/out" 2>"$TMP/err"; rc=$?
check 'retired hydrogen family is a usage error' 2 "$rc"
check 'retired hydrogen family makes no live call' no "$([ -e "$TMP/state/argv.json" ] && echo yes || echo no)"
CARBON_BIN=/nonexistent bash "$SCRIPT" --probe >"$TMP/out" 2>"$TMP/err"; rc=$?
check 'missing binary exit' 5 "$rc"
env -u CARBON_BIN bash "$SCRIPT" --probe >"$TMP/out" 2>"$TMP/err"; rc=$?
check 'unset binary cannot reach real agy' 5 "$rc"
mkdir -p "$HOME/.local/bin"
ln -s "$TMP/fake-carbon" "$HOME/.local/bin/agy"
env -u CARBON_BIN bash "$SCRIPT" --probe >"$TMP/out" 2>"$TMP/err"; rc=$?
check 'local binary fallback' 0 "$rc"
rm -f "$HOME/.local/bin/agy"
STUB_MODELS='gemini-4-carbon-high-extra' run --probe >"$TMP/out" 2>"$TMP/err"; rc=$?
check 'model first field must match exactly' 5 "$rc"
STUB_MODELS_RC=1 run --probe >"$TMP/out" 2>"$TMP/err"; rc=$?
check 'model listing failure' 5 "$rc"
STUB_MODELS_SLEEP=3 CARBON_MODELS_TIMEOUT=1 run --probe >"$TMP/out" 2>"$TMP/err"; rc=$?
check 'model listing timeout' 5 "$rc"
EXECUTE_SKILLS_CARBON=0 run --probe >"$TMP/out" 2>"$TMP/err"; rc=$?
check 'disabled exit' 5 "$rc"
STUB_RC=1 run --probe >"$TMP/out" 2>"$TMP/err"; rc=$?
check 'probe call failure' 5 "$rc"
STUB_CALL_SLEEP=3 CARBON_PROBE_TIMEOUT=1 run --probe >"$TMP/out" 2>"$TMP/err"; rc=$?
check 'probe live call timeout' 5 "$rc"
STUB_OUTPUT='{"status":"SUCCESS","response":"wrong"}' run --probe >"$TMP/out" 2>"$TMP/err"; rc=$?
check 'probe missing marker' 5 "$rc"
STUB_OUTPUT='not json' run --probe >"$TMP/out" 2>"$TMP/err"; rc=$?
check 'probe non-json' 5 "$rc"
STUB_OUTPUT='{"status":"FAILED","response":"CARBON_OK"}' run --probe >"$TMP/out" 2>"$TMP/err"; rc=$?
check 'probe failed status' 5 "$rc"

# Dispatch records the exact argv and stdin; unrelated files in the output directory survive.
mkdir -p "$TMP/outdir"
printf stale > "$TMP/outdir/last.md"
printf stale > "$TMP/outdir/stderr.log"
printf stale > "$TMP/outdir/result.json"
printf stale > "$TMP/outdir/conversation-id"
printf keep > "$TMP/outdir/unrelated"
out="$(run --effort high --cwd "$TMP/work" --brief "$TMP/brief.md" --out "$TMP/outdir" --add-dir "$TMP/extra one" --add-dir "$TMP/extra2" --schema "$TMP/schema.json")"; rc=$?
check 'dispatch success exit' 0 "$rc"
check 'dispatch summary' "conversation=conv-123 exit=0 model=gemini-4-carbon-high last=$TMP/outdir/last.md" "$(printf '%s\n' "$out" | tail -1)"
check 'raw result' '{"conversation_id":"conv-123","status":"SUCCESS","response":"CARBON_OK report"}' "$(cat "$TMP/outdir/result.json")"
check 'stale stderr cleared' '' "$(cat "$TMP/outdir/stderr.log")"
check 'response file' 'CARBON_OK report' "$(cat "$TMP/outdir/last.md")"
check 'conversation file' 'conv-123' "$(cat "$TMP/outdir/conversation-id")"
check 'unrelated output preserved' keep "$(cat "$TMP/outdir/unrelated")"
check 'dispatch cwd' "$TMP/work" "$(cat "$TMP/state/cwd")"
check 'dispatch stdin empty' '' "$(cat "$TMP/state/stdin")"
argv_check 'dispatch flags and directories' "all(x in args for x in ['--mode', 'plan', '--sandbox', '--model', 'gemini-4-carbon-high', '--output-format', 'json', '--add-dir', '$TMP', '$TMP/extra one', '$TMP/extra2', '--json-schema', '$TMP/schema.json']) and args.count('--add-dir') == 3 and args[args.index('--mode')+1] == 'plan' and args[args.index('--model')+1] == 'gemini-4-carbon-high' and args[args.index('--output-format')+1] == 'json' and args[args.index('--json-schema')+1] == '$TMP/schema.json'"
argv_check 'brief full contents as single print argument' "'--print=' + open('$TMP/brief.md').read() in args"
argv_check 'dispatch default timeout' "args[args.index('--print-timeout')+1] == '900s'"
check 'read-only skips sandbox-exec' no "$([ -e "$TMP/state/sandbox-argv" ] && echo yes || echo no)"
run --write --effort high --cwd "$TMP/work" --brief "$TMP/brief.md" --out "$TMP/outdir" >/dev/null; rc=$?
check 'write dispatch success' 0 "$rc"
argv_check 'write mode without agy sandbox' "args[args.index('--mode')+1] == 'accept-edits' and '--sandbox' not in args and 'plan' not in args"
argv_check 'write adds brief directory' "args.count('--add-dir') == 1 and args[args.index('--add-dir')+1] == '$TMP'"
run --write --effort high --cwd "$TMP/work" --brief "$TMP/brief.md" --out "$TMP/outdir" --add-dir "$TMP/extra2" >/dev/null; rc=$?
check 'write explicit add-dir succeeds' 0 "$rc"
argv_check 'write retains explicit add-dir' "args.count('--add-dir') == 2 and args[args.index('--add-dir')+1] == '$TMP' and args[-1] == '$TMP/extra2'"
check 'sandbox profile argument' "$(printf '%s\n' -f "$TMP/outdir/sandbox.sb" "$TMP/fake-carbon")" "$(sed -n '1,3p' "$TMP/state/sandbox-argv")"
check 'sandbox tmpdir' "$TMP/outdir/tmp" "$(cat "$TMP/state/sandbox-tmpdir")"
check 'binary tmpdir' "$TMP/outdir/tmp" "$(cat "$TMP/state/tmpdir")"
cat > "$TMP/expected.sb" <<EOF
(version 1)
(allow default)
(deny file-write*)
(allow file-write* (subpath "$TMP/work") (subpath "$TMP/outdir/tmp") (subpath "$HOME/.gemini") (subpath "/dev"))
(deny file-write* (literal "$TMP/work/.git") (subpath "$TMP/work/.git"))
(deny file-read* (subpath "$HOME/.ssh") (subpath "$HOME/.aws") (subpath "$HOME/.gnupg") (subpath "$HOME/.config/gh") (subpath "$HOME/.codex") (subpath "$HOME/.claude") (literal "$HOME/.claude.json") (literal "$HOME/.netrc"))
EOF
check 'sandbox profile rules' "$(cat "$TMP/expected.sb")" "$(cat "$TMP/outdir/sandbox.sb")"
if [ -x /usr/bin/sandbox-exec ]; then
  work="$(cd "$TMP/work" && pwd -P)"
  sibling="$(cd "$TMP/extra2" && pwd -P)"
  /usr/bin/sandbox-exec -f "$TMP/outdir/sandbox.sb" /usr/bin/true; rc=$?
  check 'real sandbox profile loads' 0 "$rc"
  /usr/bin/sandbox-exec -f "$TMP/outdir/sandbox.sb" /bin/sh -c 'echo denied > "$1"' sh "$sibling/denied" 2>/dev/null; rc=$?
  check 'real sandbox denies sibling write' yes "$([ "$rc" -ne 0 ] && [ ! -e "$sibling/denied" ] && echo yes || echo no)"
  /usr/bin/sandbox-exec -f "$TMP/outdir/sandbox.sb" /bin/sh -c 'echo allowed > "$1"' sh "$work/allowed"; rc=$?
  check 'real sandbox allows worktree write' yes "$([ "$rc" -eq 0 ] && [ -f "$work/allowed" ] && echo yes || echo no)"
else
  echo 'SKIP: real sandbox profile test (sandbox-exec unavailable)'
fi
argv_check 'write default timeout' "args[args.index('--print-timeout')+1] == '1200s'"
rm -f "$TMP/state/argv.json" "$TMP/state/sandbox-argv"
CARBON_SANDBOX_EXEC="$TMP/missing" run --write --effort high --cwd "$TMP/work" --brief "$TMP/brief.md" --out "$TMP/missing-out" >"$TMP/out" 2>"$TMP/err"; rc=$?
check 'missing sandbox exit' 5 "$rc"
check 'missing sandbox message' yes "$(grep -q 'write mode needs macOS sandbox-exec' "$TMP/err" && echo yes || echo no)"
check 'missing sandbox writes nothing' no "$([ -e "$TMP/state/argv.json" ] || [ -e "$TMP/missing-out" ] && echo yes || echo no)"
CARBON_TIMEOUT=12 run --write --resume conv-9 --effort high --cwd "$TMP/work" --brief "$TMP/brief.md" --out "$TMP/outdir" >/dev/null; rc=$?
check 'write resume success' 0 "$rc"
argv_check 'resume conversation and write timeout override' "args[args.index('--conversation')+1] == 'conv-9' and args[args.index('--print-timeout')+1] == '12s' and args[args.index('--add-dir')+1] == '$TMP'"
run --resume conv-9 --effort high --cwd "$TMP/work" --brief "$TMP/brief.md" --out "$TMP/outdir" >/dev/null; rc=$?
check 'read-only resume success' 0 "$rc"
argv_check 'read-only resume conversation' "args[args.index('--conversation')+1] == 'conv-9' and args[args.index('--mode')+1] == 'plan' and '--sandbox' in args"
printf '%s\n' '-leading option-like brief' > "$TMP/brief.md"
CARBON_TIMEOUT=12 run --effort low --cwd "$TMP/work" --brief "$TMP/brief.md" --out "$TMP/outdir" >/dev/null; rc=$?
check 'leading dash brief exit' 0 "$rc"
argv_check 'leading dash remains prompt' "'--print=' + open('$TMP/brief.md').read() in args"
argv_check 'schema omitted when not provided' "'--json-schema' not in args"
argv_check 'timeout override' "args[args.index('--print-timeout')+1] == '12s'"

# The input limit applies only to successful dispatches, retaining their output.
payload='{"status":"SUCCESS","response":"large report","usage":{"input_tokens":400001}}'
out="$(STUB_OUTPUT="$payload" run --effort high --cwd "$TMP/work" --brief "$TMP/brief.md" --out "$TMP/outdir")"; rc=$?
check 'above input limit' 6 "$rc"
check 'input limit summary' "conversation=unknown exit=6 model=gemini-4-carbon-high last=$TMP/outdir/last.md" "$(printf '%s\n' "$out" | tail -1)"
check 'input limit response preserved' 'large report' "$(cat "$TMP/outdir/last.md")"
check 'input limit raw result preserved' "$payload" "$(cat "$TMP/outdir/result.json")"
argv_check 'read-only above limit remains sandboxed' "args[args.index('--mode')+1] == 'plan' and '--sandbox' in args"
STUB_OUTPUT="$payload" run --write --effort high --cwd "$TMP/work" --brief "$TMP/brief.md" --out "$TMP/outdir" >/dev/null; rc=$?
check 'write above input limit' 0 "$rc"
argv_check 'write above limit uses OS sandbox' "args[args.index('--mode')+1] == 'accept-edits' and '--sandbox' not in args and 'plan' not in args"
for payload in '{"status":"SUCCESS","response":"ok","usage":{"input_tokens":400000}}' '{"status":"SUCCESS","response":"ok"}' '{"status":"SUCCESS","response":"ok","usage":null}' '{"status":"SUCCESS","response":"ok","usage":{"input_tokens":"400001"}}' '{"status":"SUCCESS","response":"ok","usage":{"input_tokens":400001.5}}'; do
  STUB_OUTPUT="$payload" run --effort high --cwd "$TMP/work" --brief "$TMP/brief.md" --out "$TMP/outdir" >/dev/null; rc=$?
  check "input allowed: $payload" 0 "$rc"
done
CARBON_MAX_INPUT=500000 STUB_OUTPUT='{"status":"SUCCESS","response":"ok","usage":{"input_tokens":400001}}' run --effort high --cwd "$TMP/work" --brief "$TMP/brief.md" --out "$TMP/outdir" >/dev/null; rc=$?
check 'raised input limit override' 0 "$rc"
CARBON_MAX_INPUT=100 STUB_OUTPUT='{"status":"SUCCESS","response":"ok","usage":{"input_tokens":101}}' run --effort high --cwd "$TMP/work" --brief "$TMP/brief.md" --out "$TMP/outdir" >/dev/null; rc=$?
check 'lowered input limit override' 6 "$rc"
STUB_OUTPUT='{"status":"FAILED","response":"bad","usage":{"input_tokens":400001}}' run --effort high --cwd "$TMP/work" --brief "$TMP/brief.md" --out "$TMP/outdir" >/dev/null; rc=$?
check 'failed status keeps failure above input limit' 3 "$rc"
STUB_OUTPUT='{"status":"TIMEOUT","response":"partial","usage":{"input_tokens":400001}}' run --effort high --cwd "$TMP/work" --brief "$TMP/brief.md" --out "$TMP/outdir" >/dev/null; rc=$?
check 'timeout keeps timeout above input limit' 4 "$rc"
CARBON_MAX_INPUT=1 STUB_OUTPUT='{"status":"SUCCESS","response":"CARBON_OK","usage":{"input_tokens":400001}}' run --probe >/dev/null; rc=$?
check 'probe ignores input limit' 0 "$rc"

# Response and process failures, including timeout, are mapped to the public exit codes.
for payload in '{"status":"FAILED","response":"bad"}' '{"status":"SUCCESS","response":""}' 'not json'; do
  STUB_OUTPUT="$payload" run --effort high --cwd "$TMP/work" --brief "$TMP/brief.md" --out "$TMP/outdir" >/dev/null 2>"$TMP/err"; rc=$?
  check "invalid dispatch: $payload" 3 "$rc"
done
STUB_RC=9 run --effort high --cwd "$TMP/work" --brief "$TMP/brief.md" --out "$TMP/outdir" >/dev/null 2>"$TMP/err"; rc=$?
check 'binary failure' 3 "$rc"
STUB_RC=9 STUB_OUTPUT='{"status":"FAILED","response":"the review mentions timeout"}' run --effort high --cwd "$TMP/work" --brief "$TMP/brief.md" --out "$TMP/outdir" >/dev/null 2>"$TMP/err"; rc=$?
check 'timeout in JSON response is not a process timeout' 3 "$rc"
STUB_RC=9 STUB_OUTPUT='' STUB_STDERR='error: unknown flag --print-timeout' run --effort high --cwd "$TMP/work" --brief "$TMP/brief.md" --out "$TMP/outdir" >/dev/null 2>"$TMP/err"; rc=$?
check 'print-timeout error is not a timeout' 3 "$rc"
STUB_RC=9 STUB_OUTPUT='upstream timeout' run --effort high --cwd "$TMP/work" --brief "$TMP/brief.md" --out "$TMP/outdir" >/dev/null 2>"$TMP/err"; rc=$?
check 'timeout text on stdout is not a timeout' 3 "$rc"
STUB_OUTPUT='{"status":"TIMEOUT","response":""}' run --effort high --cwd "$TMP/work" --brief "$TMP/brief.md" --out "$TMP/outdir" >/dev/null 2>"$TMP/err"; rc=$?
check 'timeout status' 4 "$rc"
real_perl="$(python3 -c 'import os, shutil; print(os.path.realpath(shutil.which("perl")))')"
rm "$TMP/path/perl"
cat > "$TMP/path/perl" <<'SH'
#!/bin/bash
if [ "$3" = 121 ]; then
  printf '%s' "$3" > "$STUB_DIR/watchdog"
  set -- "$1" "$2" 1 "${@:4}"
fi
exec "$REAL_PERL" "$@"
SH
chmod +x "$TMP/path/perl"
export REAL_PERL="$real_perl"
for mode in plan write; do
  extra=(); [ "$mode" = write ] && extra=(--write)
  out="$(CARBON_TIMEOUT=1 STUB_CALL_SLEEP=3 run ${extra[@]+"${extra[@]}"} --effort high --cwd "$TMP/work" --brief "$TMP/brief.md" --out "$TMP/outdir" 2>"$TMP/err")"; rc=$?
  check "$mode watchdog exit" 4 "$rc"
  check "$mode watchdog requested limit" 121 "$(cat "$TMP/state/watchdog")"
  check "$mode watchdog summary" "conversation=unknown exit=4 model=gemini-4-carbon-high last=$TMP/outdir/last.md" "$out"
done
rm "$TMP/path/perl"
ln -s "$real_perl" "$TMP/path/perl"
STUB_MODELS='gemini-4-carbon-low' run --effort high --cwd "$TMP/work" --brief "$TMP/brief.md" --out "$TMP/outdir" >/dev/null 2>"$TMP/err"; rc=$?
check 'dispatch unavailable' 5 "$rc"

# Simulate failure of the output parser while the fake binary can still use Python.
rm "$TMP/path/python3"
cat > "$TMP/path/python3" <<'SH'
#!/bin/bash
if [ "$1" = '-' ]; then exit 1; fi
exec "$REAL_PYTHON" "$@"
SH
chmod +x "$TMP/path/python3"
export REAL_PYTHON="$real_python"
out="$(run --effort high --cwd "$TMP/work" --brief "$TMP/brief.md" --out "$TMP/outdir" 2>"$TMP/err")"; rc=$?
check 'parser failure exit' 3 "$rc"
check 'parser failure summary' "conversation=unknown exit=3 model=gemini-4-carbon-high last=$TMP/outdir/last.md" "$out"
rm "$TMP/path/python3"
ln -s "$real_python" "$TMP/path/python3"

reject() { local label="$1"; shift; run "$@" >/dev/null 2>"$TMP/err"; check "$label" 2 "$?"; }
CARBON_MAX_INPUT=0 reject 'zero input limit' --effort high --cwd "$TMP/work" --brief "$TMP/brief.md" --out "$TMP/outdir"
CARBON_MAX_INPUT=abc reject 'non-numeric input limit' --effort high --cwd "$TMP/work" --brief "$TMP/brief.md" --out "$TMP/outdir"
CARBON_TIMEOUT=0 reject 'zero timeout' --effort high --cwd "$TMP/work" --brief "$TMP/brief.md" --out "$TMP/outdir"
CARBON_TIMEOUT=abc reject 'non-numeric timeout' --effort high --cwd "$TMP/work" --brief "$TMP/brief.md" --out "$TMP/outdir"
reject 'missing arguments' --effort high
reject 'invalid effort' --effort max --cwd "$TMP/work" --brief "$TMP/brief.md" --out "$TMP/outdir"
reject 'empty cwd' --effort high --cwd '' --brief "$TMP/brief.md" --out "$TMP/outdir"
reject 'empty brief' --effort high --cwd "$TMP/work" --brief '' --out "$TMP/outdir"
reject 'empty output' --effort high --cwd "$TMP/work" --brief "$TMP/brief.md" --out ''
reject 'empty add-dir' --effort high --cwd "$TMP/work" --brief "$TMP/brief.md" --out "$TMP/outdir" --add-dir ''
reject 'missing cwd' --effort high --cwd "$TMP/missing" --brief "$TMP/brief.md" --out "$TMP/outdir"
reject 'missing brief' --effort high --cwd "$TMP/work" --brief "$TMP/missing" --out "$TMP/outdir"
reject 'missing add-dir' --effort high --cwd "$TMP/work" --brief "$TMP/brief.md" --out "$TMP/outdir" --add-dir "$TMP/missing"
reject 'unknown option' --probe --unexpected
reject 'probe rejects write' --probe --write
reject 'probe rejects resume' --probe --resume conv-9
reject 'empty resume' --effort high --cwd "$TMP/work" --brief "$TMP/brief.md" --out "$TMP/outdir" --resume ''
reject 'dangling option' --effort
for bad in '"' '\' $'\n'; do
  mkdir -p "$TMP/bad${bad}path"
  reject 'unsafe cwd' --write --effort high --cwd "$TMP/bad${bad}path" --brief "$TMP/brief.md" --out "$TMP/outdir"
  reject 'unsafe output' --write --effort high --cwd "$TMP/work" --brief "$TMP/brief.md" --out "$TMP/bad${bad}path"
  HOME="$TMP/bad${bad}path" reject 'unsafe HOME' --write --effort high --cwd "$TMP/work" --brief "$TMP/brief.md" --out "$TMP/outdir"
done
ln -s "$TMP/work" "$TMP/work-link"
ln -s "$TMP/outdir" "$TMP/out-link"
run --write --effort high --cwd "$TMP/work-link" --brief "$TMP/brief.md" --out "$TMP/out-link" >/dev/null; rc=$?
check 'symlink paths resolved' 0 "$rc"
check 'resolved tmpdir' "$TMP/outdir/tmp" "$(cat "$TMP/state/tmpdir")"
check 'resolved cwd in profile' yes "$(grep -Fq "(subpath \"$TMP/work\")" "$TMP/outdir/sandbox.sb" && echo yes || echo no)"

# Calls are recorded by the stub; each dispatch must use exactly the selected family.
export STUB_MODELS="gemini-4-carbon-low
gemini-4-carbon-medium
gemini-4-carbon-high
gemini-helium-low
gemini-helium-medium
gemini-helium-high
gemini-helium-xhigh
gemini-4-neon-low
gemini-4-neon-medium
gemini-4-neon-high
gemini-4-neon-xhigh"
reset_calls() { rm -f "$TMP/state/calls.jsonl"; }
calls() { python3 -c 'import sys; print(sum(1 for _ in open(sys.argv[1])) if __import__("os").path.exists(sys.argv[1]) else 0)' "$TMP/state/calls.jsonl"; }
args=(--effort high --cwd "$TMP/work" --brief "$TMP/brief.md" --out "$TMP/outdir")
for carbon_status in FAILED TIMEOUT; do
  reset_calls
  payload="{\"status\":\"$carbon_status\",\"response\":\"partial\"}"
  expected=3; [ "$carbon_status" = TIMEOUT ] && expected=4
  out="$(STUB_CARBON_OUTPUT="$payload" STUB_STDERR='dispatch error' run "${args[@]}")"; rc=$?
  check "$carbon_status exit" "$expected" "$rc"
  check "$carbon_status call count" 1 "$(calls)"
  check "$carbon_status model" gemini-4-carbon-high "$(cat "$TMP/outdir/model")"
  check "$carbon_status summary" "conversation=unknown exit=$expected model=gemini-4-carbon-high last=$TMP/outdir/last.md" "$out"
  check "$carbon_status result retained" "$payload" "$(cat "$TMP/outdir/result.json")"
  check "$carbon_status stderr retained" 'dispatch error' "$(cat "$TMP/outdir/stderr.log")"
  check "$carbon_status no failed directory" no "$([ -e "$TMP/outdir/carbon-failed" ] && echo yes || echo no)"
done
reset_calls
STUB_MODELS='gemini-helium-high' run "${args[@]}" >/dev/null 2>"$TMP/err"; rc=$?
check 'missing carbon unavailable' 5 "$rc"
check 'missing carbon error' yes "$(grep -qF 'model gemini-4-carbon-high unavailable' "$TMP/err" && echo yes || echo no)"
check 'missing carbon no dispatch' 0 "$(calls)"
check 'missing carbon no model' no "$([ -e "$TMP/outdir/model" ] && echo yes || echo no)"
for mode in plan write; do
  reset_calls
  if [ "$mode" = write ]; then
    run "${args[@]}" --family helium --write >/dev/null; rc=$?
  else
    run "${args[@]}" --family helium >/dev/null; rc=$?
  fi
  check "helium $mode succeeds" 0 "$rc"
  check "helium $mode dispatches once" 1 "$(calls)"
  check "helium $mode model file" gemini-helium-high "$(cat "$TMP/outdir/model")"
  if [ "$mode" = write ]; then
    argv_check 'helium write uses OS sandbox' "args[args.index('--model')+1] == 'gemini-helium-high' and '--sandbox' not in args and args[args.index('--mode')+1] == 'accept-edits'"
    check 'helium write profile unchanged' "$(cat "$TMP/expected.sb")" "$(cat "$TMP/outdir/sandbox.sb")"
  else
    argv_check 'helium plan uses sandbox' "args[args.index('--model')+1] == 'gemini-helium-high' and '--sandbox' in args and args[args.index('--mode')+1] == 'plan'"
  fi
done
reset_calls
STUB_HELIUM_OUTPUT='{"status":"FAILED","response":"bad"}' run "${args[@]}" --family helium >/dev/null 2>&1; rc=$?
check 'helium failure is reported' 3 "$rc"
reset_calls
run "${args[@]}" --family helium --resume conv-9 >/dev/null; rc=$?
check 'helium resume succeeds' 0 "$rc"
check 'helium resume dispatches once' 1 "$(calls)"
argv_check 'helium resume keeps family' "args[args.index('--model')+1] == 'gemini-helium-high' and args[args.index('--conversation')+1] == 'conv-9'"
reset_calls
out="$(run --probe --family helium --effort medium)"; rc=$?
check 'helium probe succeeds' 0 "$rc"
check 'helium probe summary' 'carbon=available model=gemini-helium-medium' "$out"
check 'helium probe calls once' 1 "$(calls)"
argv_check 'helium probe uses low sandboxed plan' "args[args.index('--model')+1] == 'gemini-helium-low' and args[args.index('--mode')+1] == 'plan' and '--sandbox' in args"
# Neon: same dispatch shape; xhigh is offered for helium and neon, never carbon.
xargs=(--effort xhigh --cwd "$TMP/work" --brief "$TMP/brief.md" --out "$TMP/outdir")
reset_calls
run "${xargs[@]}" --family neon --write >/dev/null; rc=$?
check 'neon xhigh write succeeds' 0 "$rc"
check 'neon xhigh write dispatches once' 1 "$(calls)"
check 'neon xhigh model file' gemini-4-neon-xhigh "$(cat "$TMP/outdir/model")"
argv_check 'neon write uses OS sandbox' "args[args.index('--model')+1] == 'gemini-4-neon-xhigh' and '--sandbox' not in args and args[args.index('--mode')+1] == 'accept-edits'"
reset_calls
run "${xargs[@]}" --family helium >/dev/null; rc=$?
check 'helium xhigh plan succeeds' 0 "$rc"
reset_calls
run "${xargs[@]}" >/dev/null 2>"$TMP/err"; rc=$?
check 'carbon xhigh is a usage error' 2 "$rc"
check 'carbon xhigh no dispatch' 0 "$(calls)"
reset_calls
STUB_MODELS=$'gemini-4-neon-low\ngemini-4-neon-medium\ngemini-4-neon-high' run "${xargs[@]}" --family neon >/dev/null 2>"$TMP/err"; rc=$?
check 'unlisted neon xhigh unavailable' 5 "$rc"
check 'unlisted neon xhigh no dispatch' 0 "$(calls)"
reset_calls
out="$(run --probe --family neon --effort xhigh)"; rc=$?
check 'neon xhigh probe succeeds' 0 "$rc"
check 'neon xhigh probe summary' 'carbon=available model=gemini-4-neon-xhigh' "$out"
argv_check 'neon probe uses low sandboxed plan' "args[args.index('--model')+1] == 'gemini-4-neon-low' and args[args.index('--mode')+1] == 'plan' and '--sandbox' in args"
reset_calls
STUB_MODELS=$'gemini-4-neon-low\ngemini-4-neon-medium\ngemini-4-neon-high' run --probe --family neon --effort xhigh >/dev/null 2>&1; rc=$?
check 'neon probe requires the requested effort' 5 "$rc"
check 'neon probe without xhigh makes no live call' 0 "$(calls)"
reset_calls
out="$(STUB_CARBON_OUTPUT='{"status":"FAILED","response":"bad"}' run --probe 2>"$TMP/err")"; rc=$?
check 'failed probe unavailable' 5 "$rc"
check 'failed probe calls once' 1 "$(calls)"
check 'failed probe emits no fallback state' no "$(printf '%s' "$out" | grep -q 'carbon=fallback' && echo yes || echo no)"
reject 'fallback option rejected' "${args[@]}" --no-fallback
reject 'invalid family' "${args[@]}" --family xenon
reject 'probe rejects cwd' --probe --cwd "$TMP/work"
reject 'probe rejects out' --probe --out "$TMP/outdir"
reject 'probe rejects brief' --probe --brief "$TMP/brief.md"
reject 'probe rejects schema' --probe --schema "$TMP/schema.json"
reject 'probe rejects add-dir' --probe --add-dir "$TMP/work"
# Early failures must not leave a stale model record in a reused output directory.
for early in disabled binary listing sandbox usage; do
  mkdir -p "$TMP/outdir"
  echo stale > "$TMP/outdir/model"
  case "$early" in
    disabled) EXECUTE_SKILLS_CARBON=0 run "${args[@]}" >/dev/null 2>&1; rc=$?; expected=5 ;;
    binary) CARBON_BIN=/nonexistent bash "$SCRIPT" "${args[@]}" >/dev/null 2>&1; rc=$?; expected=5 ;;
    listing) STUB_MODELS_RC=1 run "${args[@]}" >/dev/null 2>&1; rc=$?; expected=5 ;;
    sandbox) CARBON_SANDBOX_EXEC="$TMP/missing" run "${args[@]}" --write >/dev/null 2>&1; rc=$?; expected=5 ;;
    usage) run "${args[@]}" --family xenon >/dev/null 2>&1; rc=$?; expected=2 ;;
  esac
  check "$early early exit" "$expected" "$rc"
  check "$early leaves no model" no "$([ -e "$TMP/outdir/model" ] && echo yes || echo no)"
done
# A local cleanup failure must not launch either model.
REAL_RM="$(python3 -c 'import os; print(os.path.realpath(os.environ["PATH"].split(":")[0] + "/rm"))')"
export REAL_RM
rm "$TMP/path/rm"
cat > "$TMP/path/rm" <<'SH'
#!/bin/bash
if [ "${STUB_RM_FAIL:-0}" = 1 ]; then exit 1; fi
# REAL_RM may be a wrapper that runs the next rm on PATH, which must not be this stub.
PATH=/bin:/usr/bin exec "$REAL_RM" "$@"
SH
chmod +x "$TMP/path/rm"
reset_calls
out="$(STUB_RM_FAIL=1 run "${args[@]}" 2>/dev/null)"; rc=$?
check 'local cleanup failure exit' 3 "$rc"
check 'cleanup before selection has no model' "conversation=unknown exit=3 last=$TMP/outdir/last.md" "$out"
check 'local cleanup failure does not dispatch' 0 "$(calls)"

reset_calls
out="$(STUB_BLOCK_MODEL="$TMP/outdir/model" run "${args[@]}" 2>/dev/null)"; rc=$?
check 'model write failure exit' 3 "$rc"
check 'model write failure summary' "conversation=unknown exit=3 model=gemini-4-carbon-high last=$TMP/outdir/last.md" "$out"
check 'model write failure does not dispatch' 0 "$(calls)"
rm -rf "$TMP/outdir/model"

# A working directory removed during the listing must not trigger fallback.
mkdir -p "$TMP/vanishing-work"
reset_calls
STUB_REMOVE_CWD="$TMP/vanishing-work" run --effort high --cwd "$TMP/vanishing-work" --brief "$TMP/brief.md" --out "$TMP/outdir" >/dev/null 2>"$TMP/err"; rc=$?
check 'lost working directory exit' 3 "$rc"
check 'lost working directory does not dispatch' 0 "$(calls)"
check 'lost working directory records chosen model' gemini-4-carbon-high "$(cat "$TMP/outdir/model")"


[ "$fail" -eq 0 ] && echo 'ALL PASS' || { echo 'SOME FAILED'; exit 1; }
