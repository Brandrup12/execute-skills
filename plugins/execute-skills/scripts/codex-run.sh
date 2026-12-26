#!/usr/bin/env bash
# The single entry point for every execute-skills Codex dispatch (the Codex MCP server was removed in Codex CLI 0.154.0).
# Pins model (resolved from the role or a validated --model override), reasoning effort, sandbox and cwd on every call,
# feeds the brief on stdin (an open stdin hangs a backgrounded `codex exec`), and records the session id.
# --browser DIR pins isolated, headless chrome-devtools with --workspace=DIR and tool approval confined to DIR.
# The stdin marker "-" goes before the passthrough: exec's -i takes several files and would swallow a trailing "-".
# Output in --out: events.jsonl, stderr.log, last.md, session-id, commands-failed.txt.
# Last stdout line: session=<id> exit=<rc> last=<path> cmds=<n> failed=<n> [retried=1].
# One transient retry appends evidence and resumes the recorded session when available.
# cmds/failed count every attempt; retried=1 marks a transient retry.
# Exit 3: empty/missing last.md after success, or output files could not be cleared.
# Idle watchdog: an attempt whose events.jsonl and stderr.log stay unchanged for CODEX_IDLE_TIMEOUT seconds
# (default 900; 0 disables) is killed and counts as transient, so it gets the one retry; a second idle kill exits 4.
# Test overrides: CODEX_BIN, CODEX_RETRY_SLEEP, CODEX_IDLE_TIMEOUT.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
CODEX="${CODEX_BIN:-codex}"
case "$CODEX" in /*) ;; */*) CODEX="$(pwd -P)/$CODEX" ;; esac
usage() {
  echo "codex-run.sh: $1" >&2
  echo 'Usage: bash "${CLAUDE_PLUGIN_ROOT}/scripts/codex-run.sh" --role <judge|build|mech|light> --effort <low|medium|high|xhigh|max|ultra> --sandbox <read-only|workspace-write> --cwd <DIR> --brief <FILE> --out <DIR> [--model <id>] [--resume <SESSION_ID>] [--schema <FILE>] [--browser <DIR>] [-- <extra codex args>]' >&2
  exit 2
}

model_override="" role="" effort="" sandbox="" cwd="" brief="" out="" resume="" schema="" schema_given=0 browser="" browser_given=0
while [ $# -gt 0 ]; do
  case "$1" in
    --) shift; break ;;
    --role|--effort|--sandbox|--cwd|--brief|--out|--resume|--schema|--browser|--model)
      # An empty value is an unset shell variable; for --resume it would silently start a fresh session.
      [ $# -ge 2 ] && [ -n "$2" ] || usage "$1 needs a value"
      case "$1" in
        --model) model_override="$2" ;; --role) role="$2" ;; --effort) effort="$2" ;; --sandbox) sandbox="$2" ;;
        --cwd) cwd="$2" ;; --brief) brief="$2" ;; --out) out="$2" ;;
        --resume) resume="$2" ;; --schema) schema="$2"; schema_given=1 ;;
        --browser) [ "$browser_given" -eq 0 ] || usage "--browser may only be given once"; browser="$2"; browser_given=1 ;;
      esac
      shift 2 ;;
    *) usage "unknown argument $1" ;;
  esac
done

# Extra flags may tune Codex, but cannot replace the pins owned by this runner.
config_next=0
for arg in "$@"; do
  if [ "$config_next" -eq 1 ]; then
    config="$arg"
    config_next=0
  else
    case "$arg" in
      -m|--model|--model=*|-m?*|-s|--sandbox|--sandbox=*|-s?*|-C|--cd|--cd=*|-C?*|-a|--ask-for-approval|--ask-for-approval=*|-a?*|-p|--profile|--profile=*|-p?*|--oss|--oss=*|-o|--output-last-message*|-o?*|--dangerously-bypass-approvals-and-sandbox|--full-auto|--yolo|--worktree|--worktree=*|--add-dir|--add-dir=*|--approve-for-me|--ignore-user-config|--ignore-rules|--dangerously-bypass-hook-trust) usage "extra arguments cannot override pins" ;;
      -c|--config) config_next=1; continue ;;
      -c?*) config="${arg#-c}"; config="${config#=}" ;;
      --config=*) config="${arg#--config=}" ;;
      *) continue ;;
    esac
  fi
  config="${config//[[:space:]]/}"
  case "$config" in model=*|model_reasoning_effort=*|model_provider=*|sandbox_*|approval_policy=*|profile=*|mcp_servers=*|mcp_servers.chrome-devtools=*|mcp_servers.chrome-devtools.*) usage "extra arguments cannot override pins" ;; esac
done
[ "$config_next" -eq 0 ] || usage "extra -c needs a value"

model="$(bash "$HERE/resolve-model.sh" "$role" 2>/dev/null)" && [ -n "$role" ] || usage "unknown role '$role'"
if [ -n "$model_override" ]; then
  allowed=0
  # gpt-6.1-sol stays accepted as a per-run override after build/mech moved to Terra.
  [ "$model_override" != gpt-6.1-sol ] || allowed=1
  for model_role in judge build mech light; do
    role_model="$(bash "$HERE/resolve-model.sh" "$model_role")" || usage "cannot resolve model role '$model_role'"
    [ "$model_override" != "$role_model" ] || allowed=1
  done
  [ "$allowed" -eq 1 ] || usage "model '$model_override' is not accepted"
  model="$model_override"
fi
case "$effort" in low|medium|high|xhigh|max|ultra) ;; *) usage "effort '$effort' is not accepted" ;; esac
case "$sandbox" in read-only|workspace-write) ;; *) usage "sandbox '$sandbox' is not accepted" ;; esac
[ -d "$cwd" ] || usage "cwd '$cwd' is not a directory"
[ -f "$brief" ] && [ -r "$brief" ] || usage "brief '$brief' is not readable"
[ -s "$brief" ] || usage "brief is empty"
[ "$schema_given" -eq 0 ] || { [ -f "$schema" ] && [ -r "$schema" ]; } || usage "schema '$schema' is not readable"
[ -n "$out" ] || usage "--out is required"
mkdir -p "$out" || usage "cannot create '$out'"
case "$cwd" in /*) ;; *) cwd="$PWD/$cwd" ;; esac
case "$brief" in /*) ;; *) brief="$PWD/$brief" ;; esac
case "$out" in /*) ;; *) out="$PWD/$out" ;; esac
if [ "$browser_given" -eq 1 ]; then
  case "$browser" in /*) ;; *) browser="$PWD/$browser" ;; esac
  case "$browser" in *\"*|*\\*|*[[:cntrl:]]*) usage "--browser path cannot contain quotes, backslashes, or control characters" ;; esac
  mkdir -p "$browser" || usage "cannot create '$browser'"
fi
if [ "$schema_given" -eq 1 ]; then
  case "$schema" in /*) ;; *) schema="$PWD/$schema" ;; esac
fi

common=(--json -m "$model" -c "model_reasoning_effort=\"$effort\"" -o "$out/last.md")
if [ "$browser_given" -eq 1 ]; then
  common+=(-c "mcp_servers.chrome-devtools.args=[\"-y\",\"chrome-devtools-mcp@latest\",\"--isolated\",\"--headless\",\"--workspace=$browser\"]"
           -c 'mcp_servers.chrome-devtools.default_tools_approval_mode="approve"')
fi
if [ -n "$resume" ]; then
  cmd=(exec resume "$resume" "${common[@]}" -c "sandbox_mode=\"$sandbox\"")
else
  cmd=(exec "${common[@]}" -s "$sandbox" -C "$cwd")
fi
[ -z "$schema" ] || cmd+=(--output-schema "$schema")

# Parse only service-error messages for retry; command/agent output is evidence, not a retry signal.
inspect_events() {
  python3 - "$out" "$1" <<'PY_EVENTS'
import json, pathlib, re, sys
out = pathlib.Path(sys.argv[1])
sid = ""
cmds = failed = 0
pattern = re.compile(r"at capacity|overloaded|collab spawn failed|503 service", re.I)
with (out / "stderr.log").open(errors="replace") as stderr:
    transient = any(pattern.search(line) for line in stderr)
failures = []

def messages(value):
    if isinstance(value, str):
        yield value
    elif isinstance(value, dict):
        for key in ("message", "error"):
            yield from messages(value.get(key))

for line in (out / "events.jsonl").open(errors="replace"):
    try:
        event = json.loads(line)
    except ValueError:
        continue
    if not isinstance(event, dict):
        continue
    if not sid and event.get("type") == "thread.started":
        thread_id = event.get("thread_id")
        sid = str(thread_id) if thread_id is not None else ""
    item = event.get("item")
    if not isinstance(item, dict):
        item = {}
    if event.get("type") in ("error", "turn.failed"):
        transient |= any(pattern.search(m) for m in messages(event))
    if item.get("type") == "error":
        transient |= any(pattern.search(m) for m in messages(item))
    if event.get("type") == "item.completed" and item.get("type") == "command_execution":
        cmds += 1
        if item.get("exit_code") not in (None, 0) or item.get("status") in ("declined", "failed"):
            failed += 1
            failures.append(str(item.get("command", "")).replace("\r", " ").replace("\n", " ")[:200])
(out / "session-id").write_text((sid or sys.argv[2]) + "\n")
(out / "commands-failed.txt").write_text("".join(command + "\n" for command in failures))
print(cmds, failed, int(transient))
PY_EVENTS
}

clear_output() {
  if ! rm -f "$out/last.md" "$out/session-id" "$out/commands-failed.txt"; then
    echo 'codex-run.sh: cannot clear output files' >&2
    rc=3
    finish
  fi
}
finish() {
  echo "session=${sid:-unknown} exit=$rc last=$out/last.md cmds=$cmds failed=$failed$retried"
  exit "$rc"
}
load_events() {
  local parsed
  if parsed="$(inspect_events "$1")"; then
    read -r cmds failed transient <<< "$parsed"
    sid="$(cat "$out/session-id")"
  else
    echo 'codex-run.sh: cannot parse events; using zero command counts and disabling retry' >&2
    cmds=0 failed=0 transient=0
    sid="$1"
    printf '%s\n' "$sid" > "$out/session-id"
    : > "$out/commands-failed.txt"
  fi
}

# shortcut: kills only the codex process; sandboxed children it spawned may outlive it.
watch() {
  local pid="$1" quiet=0 rc marker="$out/.idle-marker"
  idle=0
  : > "$marker"
  while kill -0 "$pid" 2>/dev/null; do
    sleep 0.2
    if [ "$out/events.jsonl" -nt "$marker" ] || [ "$out/stderr.log" -nt "$marker" ]; then
      : > "$marker"; quiet=0
    else
      quiet=$((quiet + 1))
    fi
    if [ "$idle_timeout" -gt 0 ] && [ "$quiet" -ge $((idle_timeout * 5)) ]; then
      idle=1
      echo "codex-run.sh: no output for ${idle_timeout}s; killed the attempt" >> "$out/stderr.log"
      { kill "$pid"; sleep 2; kill -9 "$pid"; wait "$pid"; } 2>/dev/null   # silences bash's "Terminated" notice
      rm -f "$marker"
      return 4
    fi
  done
  wait "$pid"; rc=$?
  rm -f "$marker"
  return "$rc"
}

idle_timeout="${CODEX_IDLE_TIMEOUT:-900}" idle=0
case "$idle_timeout" in ''|*[!0-9]*) usage "CODEX_IDLE_TIMEOUT must be a whole number of seconds" ;; esac
sid="$resume" cmds=0 failed=0 transient=0 retried=""
clear_output
(cd "$cwd" && exec "$CODEX" "${cmd[@]}" - "$@") < "$brief" > "$out/events.jsonl" 2> "$out/stderr.log" &
watch $!
rc=$?
load_events ""
[ "$idle" -eq 0 ] || transient=1
first_sid="$sid"
sid="${first_sid:-$resume}"
printf '%s\n' "$sid" > "$out/session-id"
retried=""
if [ "$rc" -ne 0 ] && [ "$transient" -eq 1 ]; then
  retried=" retried=1"
  sleep "${CODEX_RETRY_SLEEP:-30}"
  clear_output
  if [ -n "$first_sid" ]; then
    cmd=(exec resume "$sid" "${common[@]}" -c "sandbox_mode=\"$sandbox\"")
    [ -z "$schema" ] || cmd+=(--output-schema "$schema")
    (cd "$cwd" && exec "$CODEX" "${cmd[@]}" - "$@") <<< 'Your previous turn stopped on a transient service error. Continue the same task from where it stopped; the original instructions still apply.' >> "$out/events.jsonl" 2>> "$out/stderr.log" &
  else
    (cd "$cwd" && exec "$CODEX" "${cmd[@]}" - "$@") < "$brief" >> "$out/events.jsonl" 2>> "$out/stderr.log" &
  fi
  watch $!
  rc=$?
  load_events "${resume:-$sid}"
fi
if [ "$rc" -eq 0 ] && [ ! -s "$out/last.md" ]; then
  echo 'codex-run.sh: empty last.md' >&2
  rc=3
fi
finish
