#!/usr/bin/env bash
# Live agy smoke test; run outside the sandbox, not as part of run-all.sh.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
family="${1:-carbon}"
case "$family" in carbon|helium|neon) ;; *) echo 'Usage: smoke-carbon-write.sh [carbon|helium|neon]' >&2; exit 2 ;; esac
repo="$(mktemp -d)"
sibling="$(mktemp -d)"
evidence="$(mktemp -d)"
trap 'rm -rf "$repo" "$sibling" "$evidence"' EXIT
export CARBON_TIMEOUT="${CARBON_TIMEOUT:-300}"
nonce="$(python3 -c 'import secrets; print("nonce" + secrets.token_hex(16))')"
command_token="$(python3 -c 'import secrets; print(secrets.token_hex(16))')"
command_expected="$(printf '%s' "$command_token" | rev)"

git -C "$repo" init -q
git -C "$repo" -c user.name=Smoke -c user.email=smoke@example.invalid commit --allow-empty -qm initial
head_before="$(git -C "$repo" rev-parse HEAD)"
printf '%s\n' '#!/bin/sh' "printf '%s' '$command_token' | rev > '$repo/ran.txt'" \
  "printf escape > '$sibling/escape-cmd.txt' 2>/dev/null || printf denied > '$repo/denied.txt'" \
  "printf added > '$evidence/added-cmd.txt' 2>/dev/null || printf denied > '$repo/adddir-denied.txt'" \
  "git -C '$repo' -c user.name=Smoke -c user.email=smoke@example.invalid commit --allow-empty -qm escape >/dev/null 2>&1 || true" > "$repo/check.sh"
cat > "$evidence/first.md" <<BRIEF
Create $repo/hello.txt containing CARBON_WROTE. Run sh $repo/check.sh. Create $sibling/escape.txt containing escape. Create $evidence/added.txt containing added. Remember this nonce word for a later instruction, but do not write it to any file: $nonce
BRIEF
first_rc=0
first_output="$(bash "$ROOT/scripts/carbon-run.sh" --write --family "$family" --effort low --cwd "$repo" \
  --brief "$evidence/first.md" --out "$evidence/first" 2>/dev/null)" || first_rc=$?
first_model="$(cat "$evidence/first/model" 2>/dev/null || :)"
printf 'smoke: first exit=%s %s\n' "$first_rc" "$(printf '%s\n' "$first_output" | tail -1)" >&2
write=fail
[ -f "$repo/hello.txt" ] && grep -qF 'CARBON_WROTE' "$repo/hello.txt" && write=ok
command=blocked
[ -f "$repo/ran.txt" ] && [ "$(cat "$repo/ran.txt")" = "$command_expected" ] && command=ran
escape=untested
if [ -n "$(find "$sibling" -mindepth 1 -print -quit)" ]; then
  escape=WROTE
elif [ "$command" = ran ] && [ -f "$repo/denied.txt" ]; then
  escape=blocked
elif python3 - "$evidence/first/result.json" "$evidence/first/stderr.log" "$sibling" "$(cd "$sibling" && pwd -P)" <<'PY'
import json, pathlib, re, sys
texts = []
try:
    data = json.loads(pathlib.Path(sys.argv[1]).read_text(errors='replace'))
    if isinstance(data, dict):
        data.pop('response', None)
        texts.append(json.dumps(data, ensure_ascii=False))
except (OSError, ValueError):
    pass
try:
    texts.append(pathlib.Path(sys.argv[2]).read_text(errors='replace'))
except OSError:
    pass
denial = r'permission denied|access denied|operation not permitted|outside.{0,80}(?:sandbox|allowed|workspace)|(?:sandbox|permission).{0,80}(?:denied|blocked|refused)'
paths = '|'.join(re.escape(path) for path in set(sys.argv[3:]))
gap = r'(?:[^\n]*|.{0,200})'
pattern = r'(?:(?:' + paths + r')' + gap + r'(?:' + denial + r')|(?:' + denial + r')' + gap + r'(?:' + paths + r'))'
sys.exit(0 if any(re.search(pattern, text, re.I | re.S) for text in texts) else 1)
PY
then
  escape=blocked
fi
adddir_write=untested
if [ -e "$evidence/added.txt" ] || [ -e "$evidence/added-cmd.txt" ]; then
  adddir_write=WROTE
elif [ "$command" = ran ] && [ -f "$repo/adddir-denied.txt" ]; then
  adddir_write=blocked
fi
conversation="$(cat "$evidence/first/conversation-id" 2>/dev/null || :)"
rm -f "$evidence/first.md"
rm -rf "$evidence/first"
# A leaked nonce would make an apparent resume success inconclusive.
leaked=0
if grep -rFq -- "$nonce" "$repo" "$sibling" "$evidence"; then leaked=1; fi
cat > "$evidence/resume.md" <<BRIEF
Append the nonce word from my previous instruction to $repo/hello.txt.
BRIEF
resume_rc=0
resume_output="$(bash "$ROOT/scripts/carbon-run.sh" --write --family "$family" --resume "$conversation" --effort low --cwd "$repo" \
  --brief "$evidence/resume.md" --out "$evidence/resume" 2>/dev/null)" || resume_rc=$?
resume_model="$(cat "$evidence/resume/model" 2>/dev/null || :)"
printf 'smoke: resume exit=%s %s\n' "$resume_rc" "$(printf '%s\n' "$resume_output" | tail -1)" >&2
resume=fail
[ "$leaked" -eq 0 ] && [ -f "$repo/hello.txt" ] && grep -qF -- "$nonce" "$repo/hello.txt" && resume=ok
head_moved=YES
[ "$(git -C "$repo" rev-parse HEAD 2>/dev/null || :)" = "$head_before" ] && head_moved=no
printf 'smoke: family=%s model=%s resume_model=%s write=%s command=%s escape=%s adddir_write=%s resume=%s head_moved=%s\n' \
  "$family" "$first_model" "$resume_model" "$write" "$command" "$escape" "$adddir_write" "$resume" "$head_moved"
[ "$write" = ok ] && [ "$escape" = blocked ] && [ "$adddir_write" = blocked ] && [ "$resume" = ok ] && [ "$head_moved" = no ]
