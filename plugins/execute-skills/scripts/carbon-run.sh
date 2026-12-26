#!/usr/bin/env bash
# Single entry point for sandboxed execute-skills Carbon dispatches.
# --probe [--effort low|medium|high|xhigh] [--family carbon|helium|neon]
# checks the listing and live call; prints carbon=available with model.
# Dispatch: --effort low|medium|high|xhigh --cwd DIR --brief FILE --out DIR
#           [--family carbon|helium|neon] [--write] [--resume ID] [--add-dir DIR]... [--schema FILE]
# Output: result.json, stderr.log, last.md, conversation-id, model in --out;
# write mode also creates sandbox.sb and tmp/ there.
# Last stdout line: conversation=<id> exit=<rc> model=<id> last=<out>/last.md.
# Exit: 0 success, 2 usage, 3 failure/invalid response, 4 timeout, 5 unavailable,
# 6 successful read-only dispatch exceeded the input limit (output files are preserved).
# Plan mode uses --sandbox; --write uses macOS sandbox-exec with .git read-only.
# Exit 5 means disabled, binary missing, model listing failed/timed out or lacks the
# requested model, the live probe failed, or write mode lacks sandbox-exec.
# Overrides: CARBON_BIN, CARBON_SANDBOX_EXEC, CARBON_TIMEOUT (default 900; write 1200),
# CARBON_MAX_INPUT (positive integer input-token limit, default 400000; read-only dispatch),
# CARBON_MODELS_TIMEOUT (listing seconds, default 60), CARBON_PROBE_TIMEOUT (live probe
# seconds, default 150), EXECUTE_SKILLS_CARBON=0 (disable).
set -uo pipefail

usage() {
  echo "carbon-run.sh: $1" >&2
  echo 'Usage: bash carbon-run.sh --probe [--effort <low|medium|high|xhigh>] [--family <carbon|helium|neon>]' >&2
  echo '       bash carbon-run.sh --effort <low|medium|high|xhigh> --cwd <DIR> --brief <FILE> --out <DIR> [--family <carbon|helium|neon>] [--write] [--resume <ID>] [--add-dir <DIR>]... [--schema <FILE>]' >&2
  exit 2
}
unavailable() { echo "carbon-run.sh: $1" >&2; exit 5; }

probe=0 write=0 resume="" effort="" cwd="" brief="" out="" schema="" schema_given=0 family=carbon
# Clear a stale model even when validation exits before the dispatch.
scan=("$@")
for ((i=0; i<${#scan[@]}; i++)); do
  case "${scan[$i]}" in
    --out) if (( i+1 < ${#scan[@]} )) && [ -n "${scan[$((i+1))]}" ]; then rm -f -- "${scan[$((i+1))]}/model"; fi; ((i+=1)) ;;
    --effort|--cwd|--brief|--add-dir|--schema|--resume|--family) ((i+=1)) ;;
  esac
done
add_dirs=() add_count=0
while [ $# -gt 0 ]; do
  case "$1" in
    --probe) probe=1; shift ;;
    --write) write=1; shift ;;
    --effort|--cwd|--brief|--out|--add-dir|--schema|--resume|--family)
      [ $# -ge 2 ] && [ -n "$2" ] || usage "$1 needs a value"
      case "$1" in
        --effort) effort="$2" ;; --cwd) cwd="$2" ;; --brief) brief="$2" ;;
        --out) out="$2" ;; --add-dir) add_dirs+=("$2"); add_count=$((add_count + 1)) ;;
        --schema) schema="$2"; schema_given=1 ;;
        --resume) resume="$2" ;; --family) family="$2" ;;
      esac
      shift 2 ;;
    *) usage "unknown argument $1" ;;
  esac
done
if [ "$probe" -eq 1 ]; then
  [ -z "$cwd$brief$out$schema$resume" ] && [ "$add_count" -eq 0 ] && [ "$write" -eq 0 ] || usage "--probe only accepts --effort and --family"
  effort="${effort:-high}"
else
  [ -n "$effort" ] && [ -n "$cwd" ] && [ -n "$brief" ] && [ -n "$out" ] || usage "missing required argument"
  [ -d "$cwd" ] || usage "cwd '$cwd' is not a directory"
  [ -f "$brief" ] && [ -r "$brief" ] || usage "brief '$brief' is not readable"
  for dir in ${add_dirs[@]+"${add_dirs[@]}"}; do [ -d "$dir" ] || usage "add-dir '$dir' is not a directory"; done
  [ "$schema_given" -eq 0 ] || { [ -f "$schema" ] && [ -r "$schema" ]; } || usage "schema '$schema' is not readable"
fi
case "$family" in carbon|helium|neon) ;; *) usage "family '$family' is not accepted" ;; esac
case "$effort" in low|medium|high) ;; xhigh) [ "$family" != carbon ] || usage "effort 'xhigh' is not offered for carbon" ;; *) usage "effort '$effort' is not accepted" ;; esac
mode=plan
default_timeout=900
if [ "$write" -eq 1 ]; then
  mode=accept-edits
  default_timeout=1200
fi
carbon_timeout="${CARBON_TIMEOUT-$default_timeout}"
case "$carbon_timeout" in *[!0-9]*|'') usage 'CARBON_TIMEOUT must be a positive integer' ;; *[1-9]*) ;; *) usage 'CARBON_TIMEOUT must be a positive integer' ;; esac
carbon_max_input="${CARBON_MAX_INPUT-400000}"
case "$carbon_max_input" in *[!0-9]*|'') usage 'CARBON_MAX_INPUT must be a positive integer' ;; *[1-9]*) ;; *) usage 'CARBON_MAX_INPUT must be a positive integer' ;; esac

if [ "$probe" -eq 0 ]; then
if [ "$write" -eq 1 ]; then
  SANDBOX_EXEC="${CARBON_SANDBOX_EXEC:-/usr/bin/sandbox-exec}"
  [ -f "$SANDBOX_EXEC" ] && [ -x "$SANDBOX_EXEC" ] || unavailable 'write mode needs macOS sandbox-exec'
  [ -n "${HOME:-}" ] || usage 'HOME is required for write mode'
  for path in "$cwd" "$out" "${HOME:-}"; do
    case "$path" in *'"'*|*'\'*|*$'\n'*) usage 'sandbox paths cannot contain quotes, backslashes or newlines' ;; esac
  done
fi
# Resolve paths before changing to the requested working directory.
case "$cwd" in /*) ;; *) cwd="$PWD/$cwd" ;; esac
case "$brief" in /*) ;; *) brief="$PWD/$brief" ;; esac
case "$out" in /*) ;; *) out="$PWD/$out" ;; esac
if [ "$schema_given" -eq 1 ]; then case "$schema" in /*) ;; *) schema="$PWD/$schema" ;; esac; fi
if [ "$add_count" -gt 0 ]; then
  for i in "${!add_dirs[@]}"; do
    case "${add_dirs[$i]}" in /*) ;; *) add_dirs[$i]="$PWD/${add_dirs[$i]}" ;; esac
  done
fi
mkdir -p "$out" || usage "cannot create '$out'"
if [ "$write" -eq 1 ]; then
  cwd="$(cd "$cwd" && pwd -P && printf '\001')" || usage 'cannot resolve cwd'
  cwd="${cwd%$'\001'}"; cwd="${cwd%$'\n'}"
  out="$(cd "$out" && pwd -P && printf '\001')" || usage 'cannot resolve output'
  out="${out%$'\001'}"; out="${out%$'\n'}"
  for path in "$cwd" "$out" "${HOME:-}"; do
    case "$path" in *'"'*|*'\'*|*$'\n'*) usage 'sandbox paths cannot contain quotes, backslashes or newlines' ;; esac
  done
  mkdir -p "$out/tmp" || usage "cannot create '$out/tmp'"
  cat > "$out/sandbox.sb" <<EOF || usage 'cannot write sandbox profile'
(version 1)
(allow default)
(deny file-write*)
(allow file-write* (subpath "$cwd") (subpath "$out/tmp") (subpath "$HOME/.gemini") (subpath "/dev"))
(deny file-write* (literal "$cwd/.git") (subpath "$cwd/.git"))
(deny file-read* (subpath "$HOME/.ssh") (subpath "$HOME/.aws") (subpath "$HOME/.gnupg") (subpath "$HOME/.config/gh") (subpath "$HOME/.codex") (subpath "$HOME/.claude") (literal "$HOME/.claude.json") (literal "$HOME/.netrc"))
EOF
fi
if ! rm -f "$out/result.json" "$out/stderr.log" "$out/last.md" "$out/conversation-id" "$out/model"; then
  echo 'carbon-run.sh: cannot clear output files' >&2
  echo "conversation=unknown exit=3 last=$out/last.md"
  exit 3
fi
fi

CARBON="${CARBON_BIN:-agy}"
case "$CARBON" in /*) ;; */*) CARBON="$PWD/$CARBON" ;; esac
if [ -z "${CARBON_BIN:-}" ] && ! command -v agy >/dev/null 2>&1 && [ -x "$HOME/.local/bin/agy" ]; then
  CARBON="$HOME/.local/bin/agy"
fi
[ "${EXECUTE_SKILLS_CARBON:-1}" != 0 ] || unavailable 'disabled by EXECUTE_SKILLS_CARBON=0'
resolved="$(command -v "$CARBON" 2>/dev/null)" || unavailable 'binary not found or executable'
[ -f "$resolved" ] && [ -x "$resolved" ] || unavailable 'binary not found or executable'
CARBON="$resolved"
# Helium's id has no generation number: gemini-helium-<effort>.
model_id() { case "$1" in helium) printf 'gemini-helium-%s' "$2" ;; *) printf 'gemini-4-%s-%s' "$1" "$2" ;; esac; }
models_timeout="${CARBON_MODELS_TIMEOUT:-60}"
case "$models_timeout" in *[!0-9]*) unavailable 'invalid model listing timeout' ;; *[1-9]*) ;; *) unavailable 'invalid model listing timeout' ;; esac
models="$(perl -e 'alarm shift; exec @ARGV' "$models_timeout" "$CARBON" models </dev/null 2>/dev/null)" || unavailable 'model listing failed or timed out'
has_model() {
  printf '%s\n' "$models" | awk -v model="$(model_id "$1" "$2")" '$1 == model { found=1 } END { exit !found }'
}
if [ "$probe" -eq 1 ]; then
  for level in low medium high; do
    has_model "$family" "$level" || unavailable "model $(model_id "$family" "$level") unavailable"
  done
  has_model "$family" "$effort" || unavailable "model $(model_id "$family" "$effort") unavailable"
  probe_timeout="${CARBON_PROBE_TIMEOUT-150}"
  case "$probe_timeout" in *[!0-9]*|'') unavailable 'invalid live probe timeout' ;; *[1-9]*) ;; *) unavailable 'invalid live probe timeout' ;; esac
  live_probe() {
    local probe_output
    probe_output="$(perl -e 'alarm shift; exec @ARGV' "$probe_timeout" "$CARBON" '--print=Reply with exactly: CARBON_OK' --model "$(model_id "$1" low)" --mode plan --sandbox --output-format json --print-timeout 120s </dev/null 2>/dev/null)" || return 1
    printf '%s' "$probe_output" | python3 -c 'import json,sys
try:
    obj = json.load(sys.stdin)
    if not (isinstance(obj, dict) and obj.get("status") == "SUCCESS" and isinstance(obj.get("response"), str) and "CARBON_OK" in obj["response"]):
        sys.exit(1)
except (ValueError, TypeError):
    sys.exit(1)'
  }
  live_probe "$family" || unavailable 'live probe failed, timed out or returned an invalid response'
  SANDBOX_EXEC="${CARBON_SANDBOX_EXEC:-/usr/bin/sandbox-exec}"
  write_status=''
  [ -f "$SANDBOX_EXEC" ] && [ -x "$SANDBOX_EXEC" ] || write_status=' write=unavailable'
  echo "carbon=available model=$(model_id "$family" "$effort")$write_status"
  exit 0
fi
has_model "$family" "$effort" || unavailable "model $(model_id "$family" "$effort") unavailable"

# Preserve trailing newlines, which command substitution would otherwise strip.
prompt="$(cat "$brief"; printf '\001')"
prompt="${prompt%$'\001'}"
model="$(model_id "$family" "$effort")"
printf '%s\n' "$model" > "$out/model" || { echo 'carbon-run.sh: cannot write model' >&2; echo "conversation=unknown exit=3 model=$model last=$out/last.md"; exit 3; }
args=("--print=$prompt" --model "$model" --mode "$mode" --output-format json --print-timeout "${carbon_timeout}s" --add-dir "$(dirname "$brief")")
[ "$write" -eq 1 ] || args+=(--sandbox)
[ -z "$resume" ] || args+=(--conversation "$resume")
for dir in ${add_dirs[@]+"${add_dirs[@]}"}; do args+=(--add-dir "$dir"); done
[ "$schema_given" -eq 0 ] || args+=(--json-schema "$schema")
if ! cd "$cwd"; then
  echo "conversation=unknown exit=3 model=$model last=$out/last.md"
  exit 3
fi
watchdog_timeout=$((10#$carbon_timeout + 120))
if [ "$write" -eq 1 ]; then
  (TMPDIR="$out/tmp" exec perl -e 'alarm shift; exec @ARGV' "$watchdog_timeout" "$SANDBOX_EXEC" -f "$out/sandbox.sb" "$CARBON" "${args[@]}") </dev/null >"$out/result.json" 2>"$out/stderr.log"
else
  (exec perl -e 'alarm shift; exec @ARGV' "$watchdog_timeout" "$CARBON" "${args[@]}") </dev/null >"$out/result.json" 2>"$out/stderr.log"
fi
binary_rc=$?
summary="$(python3 - "$out" "$binary_rc" "$carbon_max_input" "$write" "$model" <<'PY'
import json, pathlib, re, sys
out = pathlib.Path(sys.argv[1])
rc = int(sys.argv[2])
raw = (out / 'result.json').read_text(errors='replace')
try:
    data = json.loads(raw)
    if not isinstance(data, dict):
        data = {}
except ValueError:
    data = {}
status = data.get('status')
response = data.get('response')
conversation = data.get('conversation_id')
conversation = str(conversation).replace('\n', ' ').replace('\r', ' ') if conversation is not None else ''
(out / 'conversation-id').write_text(conversation + '\n')
(out / 'last.md').write_text(response if isinstance(response, str) else '')
timeout_status = isinstance(status, str) and re.search(r'time(?:d)?[ _-]*out', status, re.I)
if timeout_status or rc == 128 + 14:
    result = 4
elif rc != 0 or status != 'SUCCESS' or not isinstance(response, str) or not response:
    result = 3
else:
    usage = data.get('usage')
    input_tokens = usage.get('input_tokens') if isinstance(usage, dict) else None
    # Do not reject a write dispatch after its files have already been written.
    result = 6 if sys.argv[4] == '0' and type(input_tokens) is int and input_tokens > int(sys.argv[3]) else 0
print(f'conversation={conversation or "unknown"} exit={result} model={sys.argv[5]} last={out}/last.md')
sys.exit(result)
PY
 )"
parse_rc=$?
case "$parse_rc" in
  0|3|4|6) ;;
  *) echo "conversation=unknown exit=3 model=$model last=$out/last.md"; exit 3 ;;
esac
echo "$summary"
exit "$parse_rc"
