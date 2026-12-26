#!/usr/bin/env bash
set -uo pipefail
SCRIPT="$(cd "$(dirname "$0")/.." && pwd)/scripts/codex-run.sh"
TMP="$(mktemp -d)" || exit 1
trap 'rm -rf "$TMP"' EXIT
fail=0
check() { # desc expected actual
  if [ "$2" = "$3" ]; then echo "PASS: $1"; else echo "FAIL: $1 (expected '$2' got '$3')"; fail=1; fi
}
has() { # desc needle file
  if grep -qxF -e "$2" "$3"; then echo "PASS: $1"; else echo "FAIL: $1 (no line '$2' in $3)"; fail=1; fi
}
hasnt() { # desc needle file
  if grep -qxF -e "$2" "$3"; then echo "FAIL: $1 (unexpected line '$2')"; fail=1; else echo "PASS: $1"; fi
}
browser_arg_position() { # exact argv element, argv file
  grep -nFx -e "$1" "$2" | head -1 | cut -d: -f1
}
preceding_arg() { # 1-based argv position, argv file
  if [ "$1" -gt 1 ]; then sed -n "$(($1 - 1))p" "$2"; else echo '<missing>'; fi
}
check_browser_argv() { # label absolute browser dir argv file
  local label="$1" dir="$2" file="$3" args approval args_at approval_at marker_at
  args="mcp_servers.chrome-devtools.args=[\"-y\",\"chrome-devtools-mcp@latest\",\"--isolated\",\"--headless\",\"--workspace=$dir\"]"
  approval='mcp_servers.chrome-devtools.default_tools_approval_mode="approve"'
  check "$label browser args exactly once" 1 "$(grep -cxF -e "$args" "$file" || true)"
  check "$label approval mode exactly once" 1 "$(grep -cxF -e "$approval" "$file" || true)"
  args_at="$(browser_arg_position "$args" "$file")"
  approval_at="$(browser_arg_position "$approval" "$file")"
  marker_at="$(browser_arg_position '-' "$file")"
  check "$label args preceded by -c" '-c' "$(preceding_arg "${args_at:-0}" "$file")"
  check "$label approval preceded by -c" '-c' "$(preceding_arg "${approval_at:-0}" "$file")"
  check "$label browser pins before stdin marker" yes "$([ "${args_at:-0}" -gt 0 ] && [ "${args_at:-0}" -lt "${approval_at:-0}" ] && [ "${approval_at:-0}" -lt "${marker_at:-0}" ] && echo yes || echo no)"
  check "$label passthrough follows stdin marker" '- -c tools.web_search=true' "$(tail -3 "$file" | tr '\n' ' ' | sed 's/ $//')"
}

# Stub codex: one argv element per line to $STUB_DIR/argv, stdin to $STUB_DIR/stdin, cwd to $STUB_DIR/cwd.
mkdir -p "$TMP/bin" "$TMP/work"
cat > "$TMP/bin/codex" <<'EOF'
#!/usr/bin/env bash
attempt=1
if [ -n "${STUB_COUNTER:-}" ]; then
  [ ! -f "$STUB_COUNTER" ] || attempt=$(( $(cat "$STUB_COUNTER") + 1 ))
  printf '%s\n' "$attempt" > "$STUB_COUNTER"
fi
: > "$STUB_DIR/argv"; for a in "$@"; do printf '%s\n' "$a" >> "$STUB_DIR/argv"; done
cat > "$STUB_DIR/stdin"; pwd -P > "$STUB_DIR/cwd"
cp "$STUB_DIR/argv" "$STUB_DIR/argv.$attempt"
cp "$STUB_DIR/stdin" "$STUB_DIR/stdin.$attempt"
prev=""; for a in "$@"; do
  if [ "$prev" = "-o" ] && [ "${STUB_NO_LAST:-0}" != 1 ] && { [ "${STUB_NO_LAST_RETRY:-0}" != 1 ] || [ "$attempt" = 1 ]; }; then
    if [ "${STUB_LAST_DIR:-0}" = 1 ]; then mkdir -p "$a"; elif [ "${STUB_EMPTY_LAST:-0}" = 1 ]; then : > "$a"; else printf 'LAST\n' > "$a"; fi
  fi
  prev="$a"
done
thread="${STUB_THREAD:-}"
[ "$attempt" = 1 ] || thread="${STUB_RETRY_THREAD:-$thread}"
[ -z "$thread" ] || printf '{"type":"thread.started","thread_id":"%s"}\n' "$thread"
events="${STUB_EVENTS:-}"
[ "$attempt" = 1 ] || events="${STUB_RETRY_EVENTS:-$events}"
[ -z "$events" ] || printf '%s\n' "$events"
[ -z "${STUB_STDERR:-}" ] || printf '%s\n' "$STUB_STDERR" >&2
if [ "${STUB_HANG:-}" = all ] || { [ "${STUB_HANG:-}" = once ] && [ "$attempt" = 1 ]; }; then exec sleep 30; fi
printf '{"type":"turn.completed"}\n'
if [ "${STUB_FAIL_ONCE:-0}" = 1 ] && [ "$attempt" = 1 ]; then exit 7; fi
exit "${STUB_RC:-0}"
EOF
chmod +x "$TMP/bin/codex"
printf 'the brief\n' > "$TMP/brief.md"
WORK="$(cd "$TMP/work" && pwd -P)"
run() { CODEX_RETRY_SLEEP=0 STUB_DIR="$TMP/s" CODEX_BIN="$TMP/bin/codex" bash "$SCRIPT" "$@"; }

# 1. Fresh build dispatch
mkdir -p "$TMP/s"
out="$(STUB_THREAD=t-123 run --role build --effort high --sandbox workspace-write --cwd "$WORK" --brief "$TMP/brief.md" --out "$TMP/o1")"; rc=$?
check "fresh exit code" 0 "$rc"
check "fresh summary line" "session=t-123 exit=0 last=$TMP/o1/last.md cmds=0 failed=0" "$(printf '%s\n' "$out" | tail -1)"
check "argv[0] is exec" exec "$(sed -n 1p "$TMP/s/argv")"
has "fresh --json" "--json" "$TMP/s/argv"
has "fresh model from resolver" "gpt-6.1-terra" "$TMP/s/argv"
has "fresh effort pinned" 'model_reasoning_effort="high"' "$TMP/s/argv"
has "fresh sandbox flag" "workspace-write" "$TMP/s/argv"
has "fresh -C flag" "-C" "$TMP/s/argv"
has "fresh cwd value" "$WORK" "$TMP/s/argv"
check "prompt read from stdin" "-" "$(tail -1 "$TMP/s/argv")" # no passthrough: marker is last
check "brief fed on stdin" "the brief" "$(cat "$TMP/s/stdin")"
check "session-id file" "t-123" "$(cat "$TMP/o1/session-id")"
check "last.md written" "LAST" "$(cat "$TMP/o1/last.md")"
check "events captured" 2 "$(wc -l < "$TMP/o1/events.jsonl" | tr -d ' ')"
check "fresh without browser has no chrome-devtools config" 0 "$(grep -cF 'mcp_servers.chrome-devtools.' "$TMP/s/argv" || true)"

# 2. Resume (fix round): no -s/-C, sandbox via -c, runs from cwd
out="$(run --role build --effort high --sandbox workspace-write --cwd "$WORK" --brief "$TMP/brief.md" --out "$TMP/o2" --resume sid-9)"; rc=$?
check "resume exit code" 0 "$rc"
check "resume argv[0..2]" "exec resume sid-9" "$(sed -n 1,3p "$TMP/s/argv" | tr '\n' ' ' | sed 's/ $//')"
has "resume sandbox via -c" 'sandbox_mode="workspace-write"' "$TMP/s/argv"
has "resume model pinned" "gpt-6.1-terra" "$TMP/s/argv"
has "resume effort pinned" 'model_reasoning_effort="high"' "$TMP/s/argv"
hasnt "resume has no -s" "-s" "$TMP/s/argv"
hasnt "resume has no -C" "-C" "$TMP/s/argv"
check "resume runs from cwd" "$WORK" "$(cat "$TMP/s/cwd")"
check "resume keeps resumed id" "sid-9" "$(cat "$TMP/o2/session-id")"
check "resume summary line" "session=sid-9 exit=0 last=$TMP/o2/last.md cmds=0 failed=0" "$(printf '%s\n' "$out" | tail -1)"
check "resume without browser has no chrome-devtools config" 0 "$(grep -cF 'mcp_servers.chrome-devtools.' "$TMP/s/argv" || true)"

# 3. Judge role, schema and passthrough args
printf '{}' > "$TMP/schema.json"
run --role judge --effort xhigh --sandbox read-only --cwd "$WORK" --brief "$TMP/brief.md" --out "$TMP/o3" --schema "$TMP/schema.json" -- -c 'tools.web_search=true' >/dev/null
has "judge model" "gpt-6.3-astra" "$TMP/s/argv"
has "schema flag" "--output-schema" "$TMP/s/argv"
has "passthrough arg" "tools.web_search=true" "$TMP/s/argv"
check "stdin marker precedes passthrough" "- -c tools.web_search=true" "$(tail -3 "$TMP/s/argv" | tr '\n' ' ' | sed 's/ $//')"

# 3a. Browser dispatch pins the MCP args and approval mode before stdin and passthrough.
browser_dir="$TMP/browser-evidence/shots"
run --role mech --effort medium --sandbox read-only --cwd "$WORK" --brief "$TMP/brief.md" --out "$TMP/browser-fresh" --browser "$browser_dir" -- -c tools.web_search=true >/dev/null; rc=$?
check "browser fresh exit code" 0 "$rc"
check "browser fresh directory created" yes "$([ -d "$browser_dir" ] && echo yes || echo no)"
check_browser_argv "fresh" "$browser_dir" "$TMP/s/argv"

run --role mech --effort medium --sandbox read-only --cwd "$WORK" --brief "$TMP/brief.md" --out "$TMP/browser-resume" --resume sid-browser --browser "$browser_dir" -- -c tools.web_search=true >/dev/null; rc=$?
check "browser resume exit code" 0 "$rc"
check "browser resume command" 'exec resume sid-browser' "$(sed -n 1,3p "$TMP/s/argv" | tr '\n' ' ' | sed 's/ $//')"
check_browser_argv "resume" "$browser_dir" "$TMP/s/argv"

# 3b. Light role resolves to Luna
run --role light --effort low --sandbox read-only --cwd "$WORK" --brief "$TMP/brief.md" --out "$TMP/o3b" >/dev/null
has "light model" "gpt-6-luna" "$TMP/s/argv"

# 4. Codex failure propagates
STUB_RC=7 run --role mech --effort medium --sandbox read-only --cwd "$WORK" --brief "$TMP/brief.md" --out "$TMP/o4" >/dev/null; rc=$?
check "codex exit code propagates" 7 "$rc"

# 5. Usage errors exit 2 and never call codex
reject() { # desc args...
  local desc="$1"; shift
  rm -f "$TMP/s/argv"
  run "$@" >/dev/null 2> "$TMP/reject-stderr"; local rc=$?
  check "$desc exits 2" 2 "$rc"
  check "$desc does not call codex" "no" "$([ -e "$TMP/s/argv" ] && echo yes || echo no)"
}
B=(--cwd "$WORK" --brief "$TMP/brief.md" --out "$TMP/o5")
reject "unknown role" --role bogus --effort high --sandbox read-only "${B[@]}"
reject "effort none" --role build --effort none --sandbox read-only "${B[@]}"
reject "danger sandbox" --role build --effort high --sandbox danger-full-access "${B[@]}"
reject "missing cwd dir" --role build --effort high --sandbox read-only --cwd "$TMP/nope" --brief "$TMP/brief.md" --out "$TMP/o5"
reject "missing brief" --role build --effort high --sandbox read-only --cwd "$WORK" --brief "$TMP/nope.md" --out "$TMP/o5"
: > "$TMP/empty.md"
reject "empty brief" --role build --effort high --sandbox read-only --cwd "$WORK" --brief "$TMP/empty.md" --out "$TMP/o5"
reject "unknown model" --role build --effort high --sandbox read-only "${B[@]}" --model bogus
reject "empty model" --role build --effort high --sandbox read-only "${B[@]}" --model ""
reject "dangling model" --role build --effort high --sandbox read-only "${B[@]}" --model
reject "missing schema" --role build --effort high --sandbox read-only "${B[@]}" --schema "$TMP/nope.json"
reject "dangling flag" --role build --effort
reject "empty resume id" --role build --effort high --sandbox read-only "${B[@]}" --resume ""
reject "model override" --role build --effort high --sandbox read-only "${B[@]}" -- -m gpt-6.3-astra
reject "long model override" --role build --effort high --sandbox read-only "${B[@]}" -- --model x
reject "cwd override" --role build --effort high --sandbox read-only "${B[@]}" -- -C /
reject "long cwd override" --role build --effort high --sandbox read-only "${B[@]}" -- --cd /
reject "config model override" --role build --effort high --sandbox read-only "${B[@]}" -- --config=model=x
reject "spaced model override" --role build --effort high --sandbox read-only "${B[@]}" -- -c 'model = "x"'
reject "effort override" --role build --effort high --sandbox read-only "${B[@]}" -- -c 'model_reasoning_effort="low"'
reject "sandbox override" --role build --effort high --sandbox read-only "${B[@]}" -- -s workspace-write
reject "sandbox config override" --role build --effort high --sandbox read-only "${B[@]}" -- -c 'sandbox_mode="workspace-write"'
reject "profile override" --role build --effort high --sandbox read-only "${B[@]}" -- -p prof
reject "config profile override" --role build --effort high --sandbox read-only "${B[@]}" -- -c 'profile="prof"'
reject "oss override" --role build --effort high --sandbox read-only "${B[@]}" -- --oss
reject "provider override" --role build --effort high --sandbox read-only "${B[@]}" -- -c 'model_provider="other"'
reject "last message override" --role build --effort high --sandbox read-only "${B[@]}" -- -o /x
reject "attached effort override" --role build --effort high --sandbox read-only "${B[@]}" -- '-cmodel_reasoning_effort="none"'
reject "attached sandbox override" --role build --effort high --sandbox read-only "${B[@]}" -- '-csandbox_mode="danger-full-access"'
reject "attached equals sandbox override" --role build --effort high --sandbox read-only "${B[@]}" -- '-c=sandbox_mode="danger-full-access"'
reject "dangerous bypass alias" --role build --effort high --sandbox read-only "${B[@]}" -- --dangerously-bypass-approvals-and-sandbox
reject "full-auto alias" --role build --effort high --sandbox read-only "${B[@]}" -- --full-auto
reject "worktree override" --role build --effort high --sandbox read-only "${B[@]}" -- --worktree
reject "add-dir widening" --role build --effort high --sandbox workspace-write "${B[@]}" -- --add-dir /
reject "approve-for-me" --role build --effort high --sandbox read-only "${B[@]}" -- --approve-for-me
reject "ignore user config" --role build --effort high --sandbox read-only "${B[@]}" -- --ignore-user-config
reject "ignore rules" --role build --effort high --sandbox read-only "${B[@]}" -- --ignore-rules
reject "hook trust bypass" --role build --effort high --sandbox read-only "${B[@]}" -- --dangerously-bypass-hook-trust
reject "sandbox permissions config" --role build --effort high --sandbox read-only "${B[@]}" -- -c 'sandbox_permissions=["disk-full-read-access"]'
reject "sandbox network config" --role build --effort high --sandbox workspace-write "${B[@]}" -- -c sandbox_workspace_write.network_access=true
reject "empty browser dir" --role build --effort high --sandbox read-only "${B[@]}" --browser ""
reject "duplicate browser dir" --role build --effort high --sandbox read-only "${B[@]}" --browser "$TMP/a" --browser "$TMP/b"
reject "browser dir with quote" --role build --effort high --sandbox read-only "${B[@]}" --browser "$TMP/bad\"path"
check "quote rejection prints usage" yes "$(grep -q '^Usage: ' "$TMP/reject-stderr" && echo yes || echo no)"
reject "browser dir with backslash" --role build --effort high --sandbox read-only "${B[@]}" --browser "$TMP/bad\\path"
reject "browser dir with tab" --role build --effort high --sandbox read-only "${B[@]}" --browser "$TMP/bad"$'\t'"path"
reject "browser dir with newline" --role build --effort high --sandbox read-only "${B[@]}" --browser "$TMP/bad"$'\n'"path"
mkdir -p "$TMP/caller\"quote"
rm -f "$TMP/s/argv"
(cd "$TMP/caller\"quote" && run --role build --effort high --sandbox read-only "${B[@]}" --browser shots) >/dev/null 2> "$TMP/reject-stderr"; rc=$?
check "relative browser under quoted caller exits 2" 2 "$rc"
check "relative browser under quoted caller does not call codex" no "$([ -e "$TMP/s/argv" ] && echo yes || echo no)"
reject "spaced browser args override" --role build --effort high --sandbox read-only "${B[@]}" -- -c 'mcp_servers.chrome-devtools.args=[]'
reject "spaced browser approval override" --role build --effort high --sandbox read-only "${B[@]}" -- --config 'mcp_servers.chrome-devtools.default_tools_approval_mode="never"'
reject "attached browser args override" --role build --effort high --sandbox read-only "${B[@]}" -- '-cmcp_servers.chrome-devtools.args=[]'
reject "attached equals browser args override" --role build --effort high --sandbox read-only "${B[@]}" -- '-c=mcp_servers.chrome-devtools.args=[]'
reject "equals browser approval override" --role build --effort high --sandbox read-only "${B[@]}" -- '--config=mcp_servers.chrome-devtools.default_tools_approval_mode="never"'
reject "spaced MCP table override" --role build --effort high --sandbox read-only "${B[@]}" -- -c 'mcp_servers={chrome-devtools={args=[]}}'
reject "attached chrome-devtools table override" --role build --effort high --sandbox read-only "${B[@]}" -- '-cmcp_servers.chrome-devtools={args=[]}'
rm -f "$TMP/s/argv"
run --role build --effort high --sandbox read-only "${B[@]}" --browser "" >/dev/null 2> "$TMP/browser-usage"; rc=$?
check "browser usage exits 2" 2 "$rc"
has "usage matches browser runner interface" 'Usage: bash "${CLAUDE_PLUGIN_ROOT}/scripts/codex-run.sh" --role <judge|build|mech|light> --effort <low|medium|high|xhigh|max|ultra> --sandbox <read-only|workspace-write> --cwd <DIR> --brief <FILE> --out <DIR> [--model <id>] [--resume <SESSION_ID>] [--schema <FILE>] [--browser <DIR>] [-- <extra codex args>]' "$TMP/browser-usage"

# Other Codex options still pass through.
run --role build --effort high --sandbox read-only "${B[@]}" -- -c 'agents.default_subagent_model="gpt-6.1-sol"' -i shot.png >/dev/null
has "subagent model passthrough" 'agents.default_subagent_model="gpt-6.1-sol"' "$TMP/s/argv"
has "image flag passthrough" "-i" "$TMP/s/argv"
has "image path passthrough" "shot.png" "$TMP/s/argv"
check "image flag after stdin marker" "- -c agents.default_subagent_model=\"gpt-6.1-sol\" -i shot.png" "$(tail -5 "$TMP/s/argv" | tr '\n' ' ' | sed 's/ $//')"

# 6. Relative paths are resolved before the runner changes to --cwd.
rm -f "$TMP/s/argv"
out="$(cd "$TMP" && STUB_THREAD=rel-1 run --role build --effort high --sandbox read-only --cwd work --brief brief.md --out relout --schema schema.json)"; rc=$?
check "relative paths exit code" 0 "$rc"
has "relative cwd argv" "$TMP/work" "$TMP/s/argv"
has "relative output argv" "$TMP/relout/last.md" "$TMP/s/argv"
has "relative schema argv" "$TMP/schema.json" "$TMP/s/argv"
check "relative run cwd" "$WORK" "$(cat "$TMP/s/cwd" 2>/dev/null)"
check "relative brief fed on stdin" "the brief" "$(cat "$TMP/s/stdin" 2>/dev/null)"
check "relative session-id file" "rel-1" "$(cat "$TMP/relout/session-id" 2>/dev/null)"
check "relative last.md file" "LAST" "$(cat "$TMP/relout/last.md" 2>/dev/null)"
check "relative events file" 2 "$(wc -l < "$TMP/relout/events.jsonl" 2>/dev/null | tr -d ' ')"

# 7. A relative browser dir is based on the caller, not --cwd.
rm -rf "$TMP/relative-browser"
out="$(cd "$TMP" && run --role judge --effort medium --sandbox read-only --cwd work --brief brief.md --out relative-browser-out --browser relative-browser/shots -- -c tools.web_search=true)"; rc=$?
check "relative browser exit code" 0 "$rc"
check "relative browser directory created under caller" yes "$([ -d "$TMP/relative-browser/shots" ] && echo yes || echo no)"
check "relative browser directory absent under cwd" no "$([ -e "$WORK/relative-browser/shots" ] && echo yes || echo no)"
check_browser_argv "relative" "$TMP/relative-browser/shots" "$TMP/s/argv"


# 8. Per-run model overrides are restricted to the resolver's role models.
for role in judge build mech light; do
  model="$(bash "$(dirname "$SCRIPT")/resolve-model.sh" "$role")"
  run --role build --effort high --sandbox read-only "${B[@]}" --model "$model" >/dev/null; rc=$?
  check "$role model override exit" 0 "$rc"
  check "$role model override pin" "$model" "$(sed -n '/^-m$/{n;p;}' "$TMP/s/argv")"
done
run --role build --effort high --sandbox read-only "${B[@]}" --model gpt-6.1-sol >/dev/null; rc=$?
check "sol model override exit" 0 "$rc"
check "sol model override pin" gpt-6.1-sol "$(sed -n '/^-m$/{n;p;}' "$TMP/s/argv")"

# 9. A successful exit requires a fresh nonempty last.md.
mkdir -p "$TMP/stale"
printf 'old report\n' > "$TMP/stale/last.md"
STUB_NO_LAST=1 run --role build --effort high --sandbox read-only --cwd "$WORK" --brief "$TMP/brief.md" --out "$TMP/stale" >/dev/null 2> "$TMP/empty-stderr"; rc=$?
check "stale report cannot mask missing report" 3 "$rc"
check "stale report removed" no "$([ -e "$TMP/stale/last.md" ] && echo yes || echo no)"
has "missing report diagnostic" 'codex-run.sh: empty last.md' "$TMP/empty-stderr"
STUB_EMPTY_LAST=1 run --role build --effort high --sandbox read-only "${B[@]}" >/dev/null 2> "$TMP/empty-stderr"; rc=$?
check "zero byte report rejected" 3 "$rc"
has "empty report diagnostic" 'codex-run.sh: empty last.md' "$TMP/empty-stderr"

# 10. Count completed commands only, including declined/failed with null exits.
long_command="$(printf '%0250d' 0)"
command_events="$(printf '%s\n' \
  '{"type":"item.started","item":{"type":"command_execution","command":"started only","exit_code":2}}' \
  '{"type":"item.completed","item":{"type":"command_execution","command":"ok","exit_code":0}}' \
  '{"type":"item.completed","item":{"type":"command_execution","command":"nonzero","exit_code":2}}' \
  '{"type":"item.completed","item":{"type":"command_execution","command":"declined","exit_code":null,"status":"declined"}}' \
  '{"type":"item.completed","item":{"type":"command_execution","command":"failed","exit_code":null,"status":"failed"}}' \
  '{"type":"item.completed","item":{"type":"command_execution","command":"unknown","exit_code":null,"status":"completed"}}' \
  "{\"type\":\"item.completed\",\"item\":{\"type\":\"command_execution\",\"command\":\"$long_command\",\"exit_code\":9}}" \
  '{"type":"item.completed","item":{"type":"agent_message","text":"hello","exit_code":1}}')"
out="$(STUB_EVENTS="$command_events" run --role build --effort high --sandbox read-only "${B[@]}")"
check "command summary" "session=unknown exit=0 last=$TMP/o5/last.md cmds=6 failed=4" "$(printf '%s\n' "$out" | tail -1)"
check "failed command lines" 4 "$(wc -l < "$TMP/o5/commands-failed.txt" | tr -d ' ')"
has "nonzero command recorded" nonzero "$TMP/o5/commands-failed.txt"
has "declined command recorded" declined "$TMP/o5/commands-failed.txt"
has "failed command recorded" failed "$TMP/o5/commands-failed.txt"
check "failed command truncation" 200 "$(tail -1 "$TMP/o5/commands-failed.txt" | tr -d '\n' | wc -c | tr -d ' ')"
run --role build --effort high --sandbox read-only "${B[@]}" >/dev/null
check "failed commands file reset on reused out" yes "$([ -f "$TMP/o5/commands-failed.txt" ] && [ ! -s "$TMP/o5/commands-failed.txt" ] && echo yes || echo no)"

# 11. Retry with a session preserves all pins and both attempts' evidence.
rm -f "$TMP/counter"
first_failure='{"type":"item.completed","item":{"type":"command_execution","command":"first failed command","exit_code":1}}'
out="$(STUB_COUNTER="$TMP/counter" STUB_FAIL_ONCE=1 STUB_THREAD=original STUB_RETRY_THREAD=later STUB_STDERR='Service OVERLOADED' STUB_EVENTS="$first_failure" STUB_RETRY_EVENTS='{"type":"turn.completed"}' run --role judge --effort xhigh --sandbox read-only --cwd "$WORK" --brief "$TMP/brief.md" --out "$TMP/retry" --model gpt-6-luna --schema "$TMP/schema.json" --browser "$browser_dir" -- -c tools.web_search=true)"; rc=$?
check "transient retry succeeds" 0 "$rc"
check "exactly two attempts" 2 "$(cat "$TMP/counter")"
check "retry resume command" 'exec resume original' "$(head -3 "$TMP/s/argv" | tr '\n' ' ' | sed 's/ $//')"
check "retry summary preserves first session and failed evidence" "session=original exit=0 last=$TMP/retry/last.md cmds=1 failed=1 retried=1" "$(printf '%s\n' "$out" | tail -1)"
check "retry session file" original "$(cat "$TMP/retry/session-id")"
has "retry retains command failure" 'first failed command' "$TMP/retry/commands-failed.txt"
check "retry appends stderr" 2 "$(grep -cF 'Service OVERLOADED' "$TMP/retry/stderr.log")"
check "retry appends thread events" 2 "$(grep -cF 'thread.started' "$TMP/retry/events.jsonl")"
has "retry override model" gpt-6-luna "$TMP/s/argv"
has "retry effort" 'model_reasoning_effort="xhigh"' "$TMP/s/argv"
has "retry sandbox" 'sandbox_mode="read-only"' "$TMP/s/argv"
has "retry schema flag" --output-schema "$TMP/s/argv"
has "retry schema value" "$TMP/schema.json" "$TMP/s/argv"
check_browser_argv retry "$browser_dir" "$TMP/s/argv"
check "retry continuation stdin" 'Your previous turn stopped on a transient service error. Continue the same task from where it stopped; the original instructions still apply.' "$(cat "$TMP/s/stdin")"

# 12. Only service error events trigger retries, never command or agent text.
for event in \
  '{"type":"error","message":"AT CAPACITY"}' \
  '{"type":"turn.failed","error":{"message":"503 Service Unavailable"}}' \
  '{"type":"item.completed","item":{"type":"error","message":"collab spawn failed"}}'; do
  rm -f "$TMP/counter"
  STUB_COUNTER="$TMP/counter" STUB_FAIL_ONCE=1 STUB_EVENTS="$event" run --role build --effort high --sandbox read-only "${B[@]}" >/dev/null; rc=$?
  check "structured transient retry succeeds: $event" 0 "$rc"
  check "structured transient retried once" 2 "$(cat "$TMP/counter")"
  check "no session retries identical argv" yes "$(cmp -s "$TMP/s/argv.1" "$TMP/s/argv.2" && echo yes || echo no)"
  check "no session retries original brief" 'the brief' "$(cat "$TMP/s/stdin")"
done
for event in \
  '{"type":"item.completed","item":{"type":"command_execution","command":"echo overloaded","aggregated_output":"overloaded","exit_code":0}}' \
  '{"type":"item.completed","item":{"type":"agent_message","text":"overloaded"}}'; do
  rm -f "$TMP/counter"
  STUB_COUNTER="$TMP/counter" STUB_RC=7 STUB_EVENTS="$event" run --role build --effort high --sandbox read-only "${B[@]}" >/dev/null; rc=$?
  check "non-error text preserves exit" 7 "$rc"
  check "non-error text does not retry" 1 "$(cat "$TMP/counter")"
done
rm -f "$TMP/counter"
STUB_COUNTER="$TMP/counter" STUB_STDERR=overloaded run --role build --effort high --sandbox read-only "${B[@]}" >/dev/null
check "successful invocation does not retry" 1 "$(cat "$TMP/counter")"
rm -f "$TMP/counter"
STUB_COUNTER="$TMP/counter" STUB_RC=9 STUB_STDERR=overloaded run --role build --effort high --sandbox read-only "${B[@]}" >/dev/null; rc=$?
check "retry exit code final" 9 "$rc"
check "retry capped at two attempts" 2 "$(cat "$TMP/counter")"
rm -f "$TMP/counter"
STUB_COUNTER="$TMP/counter" STUB_FAIL_ONCE=1 STUB_STDERR=overloaded STUB_NO_LAST_RETRY=1 run --role build --effort high --sandbox read-only "${B[@]}" >/dev/null 2> "$TMP/empty-stderr"; rc=$?
check "retry clears first report" 3 "$rc"
has "retry missing report diagnostic" 'codex-run.sh: empty last.md' "$TMP/empty-stderr"
rm -f "$TMP/counter"
out="$(STUB_COUNTER="$TMP/counter" STUB_FAIL_ONCE=1 STUB_STDERR=overloaded run --role build --effort high --sandbox read-only "${B[@]}" --resume prior-session)"
check "retry with prior session summary" "session=prior-session exit=0 last=$TMP/o5/last.md cmds=0 failed=0 retried=1" "$(printf '%s\n' "$out" | tail -1)"
check "retry falls back to supplied resume session" prior-session "$(cat "$TMP/o5/session-id")"
check "retry without recorded thread retains original resume argv" yes "$(cmp -s "$TMP/s/argv.1" "$TMP/s/argv.2" && echo yes || echo no)"
check "retry without recorded thread retains original brief" "the brief" "$(cat "$TMP/s/stdin")"
check "retry existing resume command" 'exec resume prior-session' "$(head -3 "$TMP/s/argv" | tr '\n' ' ' | sed 's/ $//')"


# 13. Numeric session ids cannot break parsing or leave a reused session-id stale.
printf 'old-session\n' > "$TMP/o5/session-id"
out="$(STUB_RC=1 STUB_EVENTS='{"type":"thread.started","thread_id":123}' run --role build --effort high --sandbox read-only "${B[@]}" 2> "$TMP/numeric-stderr")"; rc=$?
check "numeric session preserves codex exit" 1 "$rc"
check "numeric session summary" "session=123 exit=1 last=$TMP/o5/last.md cmds=0 failed=0" "$(printf '%s\n' "$out" | tail -1)"
check "numeric session replaces stale file" 123 "$(cat "$TMP/o5/session-id")"
check "numeric session has no parser errors" yes "$([ ! -s "$TMP/numeric-stderr" ] && echo yes || echo no)"

# 14. Parser failure is explicit and disables retries, even for matching stderr.
mkdir -p "$TMP/parser-bin"
printf '#!/usr/bin/env bash\nexit 11\n' > "$TMP/parser-bin/python3"
chmod +x "$TMP/parser-bin/python3"
printf 'old-session\n' > "$TMP/o5/session-id"
printf 'old failed command\n' > "$TMP/o5/commands-failed.txt"
rm -f "$TMP/counter"
out="$(PATH="$TMP/parser-bin:$PATH" STUB_COUNTER="$TMP/counter" STUB_RC=7 STUB_STDERR=overloaded run --role build --effort high --sandbox read-only "${B[@]}" 2> "$TMP/parser-stderr")"; rc=$?
check "parser failure preserves codex exit" 7 "$rc"
check "parser failure summary" "session=unknown exit=7 last=$TMP/o5/last.md cmds=0 failed=0" "$(printf '%s\n' "$out" | tail -1)"
has "parser failure diagnostic" 'codex-run.sh: cannot parse events; using zero command counts and disabling retry' "$TMP/parser-stderr"
check "parser failure disables retry" 1 "$(cat "$TMP/counter")"
check "parser failure does not retain stale session" no "$(grep -qxF old-session "$TMP/o5/session-id" 2>/dev/null && echo yes || echo no)"
check "parser failure clears failed command evidence" yes "$([ -f "$TMP/o5/commands-failed.txt" ] && [ ! -s "$TMP/o5/commands-failed.txt" ] && echo yes || echo no)"

# 15. A last.md directory cannot be cleared: fail explicitly before invoking Codex.
mkdir -p "$TMP/unclearable/last.md"
rm -f "$TMP/s/argv"
out="$(run --role build --effort high --sandbox read-only --cwd "$WORK" --brief "$TMP/brief.md" --out "$TMP/unclearable" 2> "$TMP/cleanup-stderr")"; rc=$?
check "initial report cleanup failure exits 3" 3 "$rc"
check "initial cleanup failure summary" "session=unknown exit=3 last=$TMP/unclearable/last.md cmds=0 failed=0" "$(printf '%s\n' "$out" | tail -1)"
has "initial cleanup failure has runner diagnostic" 'codex-run.sh: cannot clear output files' "$TMP/cleanup-stderr"
check "initial cleanup failure does not invoke codex" no "$([ -e "$TMP/s/argv" ] && echo yes || echo no)"


rm -f "$TMP/counter"
out="$(STUB_COUNTER="$TMP/counter" STUB_THREAD=cleanup-session STUB_FAIL_ONCE=1 STUB_STDERR=overloaded STUB_LAST_DIR=1 STUB_EVENTS="$first_failure" run --role build --effort high --sandbox read-only --cwd "$WORK" --brief "$TMP/brief.md" --out "$TMP/retry-unclearable" 2> "$TMP/retry-cleanup-stderr")"; rc=$?
check "retry cleanup failure exits 3" 3 "$rc"
check "retry cleanup failure summary retains evidence" "session=cleanup-session exit=3 last=$TMP/retry-unclearable/last.md cmds=1 failed=1 retried=1" "$(printf '%s\n' "$out" | tail -1)"
has "retry cleanup failure diagnostic" 'codex-run.sh: cannot clear output files' "$TMP/retry-cleanup-stderr"
check "retry cleanup failure avoids second invocation" 1 "$(cat "$TMP/counter")"

# 14. Idle watchdog: a silent attempt is killed and retried once by resuming; a second silent attempt exits 4.
rm -f "$TMP/counter"
out="$(CODEX_IDLE_TIMEOUT=2 STUB_COUNTER="$TMP/counter" STUB_HANG=once STUB_THREAD=hung run --role judge --effort medium --sandbox workspace-write --cwd "$WORK" --brief "$TMP/brief.md" --out "$TMP/idle1")"; rc=$?
check "idle once then retry succeeds" 0 "$rc"
check "idle retry resumes the hung session" 'exec resume hung' "$(head -3 "$TMP/s/argv" | tr '\n' ' ' | sed 's/ $//')"
check "idle once summary" "session=hung exit=0 last=$TMP/idle1/last.md cmds=0 failed=0 retried=1" "$(printf '%s\n' "$out" | tail -1)"
has "idle kill noted in stderr" 'codex-run.sh: no output for 2s; killed the attempt' "$TMP/idle1/stderr.log"
check "idle marker removed" no "$([ -e "$TMP/idle1/.idle-marker" ] && echo yes || echo no)"
rm -f "$TMP/counter"
out="$(CODEX_IDLE_TIMEOUT=2 STUB_COUNTER="$TMP/counter" STUB_HANG=all STUB_THREAD=hung run --role judge --effort medium --sandbox workspace-write --cwd "$WORK" --brief "$TMP/brief.md" --out "$TMP/idle2")"; rc=$?
check "idle twice exits 4" 4 "$rc"
check "idle twice made two attempts" 2 "$(cat "$TMP/counter")"
check "idle twice summary" "session=hung exit=4 last=$TMP/idle2/last.md cmds=0 failed=0 retried=1" "$(printf '%s\n' "$out" | tail -1)"
out="$(CODEX_IDLE_TIMEOUT=abc run --role judge --effort medium --sandbox workspace-write --cwd "$WORK" --brief "$TMP/brief.md" --out "$TMP/idle3" 2>/dev/null)"; rc=$?
check "non-numeric idle timeout rejected" 2 "$rc"

[ "$fail" -eq 0 ] && echo "ALL PASS" || { echo "SOME FAILED"; exit 1; }
