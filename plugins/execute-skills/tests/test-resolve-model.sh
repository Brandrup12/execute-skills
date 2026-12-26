#!/usr/bin/env bash
set -uo pipefail
SCRIPT="$(cd "$(dirname "$0")/.." && pwd)/scripts/resolve-model.sh"
TMP="$(mktemp -d)" || exit 1
trap 'rm -rf "$TMP"' EXIT
fail=0
check() { # desc expected actual
  if [ "$2" = "$3" ]; then echo "PASS: $1"; else echo "FAIL: $1 (expected '$2' got '$3')"; fail=1; fi
}

check "judge role" "gpt-6.3-astra" "$(bash "$SCRIPT" judge)"
check "build role" "gpt-6.1-terra" "$(bash "$SCRIPT" build)"
check "mech role" "gpt-6.1-terra" "$(bash "$SCRIPT" mech)"
check "no argument defaults to judge" "gpt-6.3-astra" "$(bash "$SCRIPT")"

printf 'model = "wrong-model"\n' > "$TMP/config.toml"
check "ignores CODEX_CONFIG" "gpt-6.1-terra" "$(CODEX_CONFIG="$TMP/config.toml" bash "$SCRIPT" build)"

check "light role" "gpt-6-luna" "$(bash "$SCRIPT" light)"
bash "$SCRIPT" bogus > "$TMP/stdout" 2> "$TMP/stderr"
check "unknown role exit status" "2" "$?"
check "unknown role stdout" "" "$(< "$TMP/stdout")"
check "unknown role stderr" "Usage: resolve-model.sh [judge|build|mech|light]" "$(< "$TMP/stderr")"

[ "$fail" -eq 0 ] && echo "ALL PASS" || { echo "SOME FAILED"; exit 1; }
