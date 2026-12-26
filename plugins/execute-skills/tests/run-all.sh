#!/usr/bin/env bash
# Runs every execute-skills test and lint; exits non-zero if any fails.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
rc=0
run_test() {
  local t="$1" out
  if out="$(bash "$@" 2>&1)"; then
    echo "ok   ${t#"$ROOT"/}${2:+ $2}"
  else
    echo "FAIL ${t#"$ROOT"/}${2:+ $2}"; printf '%s\n' "$out" | grep '^FAIL'; rc=1
  fi
}
for t in "$ROOT"/tests/test-*.sh "$ROOT"/tests/lint-family.sh "$ROOT"/skills/*/tests/lint-skill.sh; do
  run_test "$t"
done
run_test "$ROOT/tests/lint-public.sh" --self-test
run_test "$ROOT/tests/lint-public.sh"
exit "$rc"
