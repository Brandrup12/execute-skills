#!/usr/bin/env bash
set -uo pipefail
SKILL="$(cd "$(dirname "$0")/.." && pwd)/SKILL.md"
fail=0
need() { if grep -qiF -e "$2" "$SKILL"; then echo "PASS: $1"; else echo "FAIL: $1 (missing '$2')"; fail=1; fi; }
forbid() { if grep -qiF -e "$2" "$SKILL"; then echo "FAIL: $1 (found '$2')"; fail=1; else echo "PASS: $1"; fi; }

[ -f "$SKILL" ] || { echo "FAIL: SKILL.md missing"; exit 1; }
head -1 "$SKILL" | grep -q '^---$' && echo "PASS: frontmatter opens" || { echo "FAIL: frontmatter opens"; fail=1; }
need "name field" "name: execute-high-stakes"
need "description field" "description:"
need "judge role dispatched" "--role judge"
need "build role for a named builder" "--role build"
n=$(grep -cF -e '--role judge --effort high --sandbox read-only' "$SKILL")
if [ "$n" -eq 4 ]; then echo "PASS: Astra designs, revises twice and restarts at high"; else echo "FAIL: Astra designs, revises twice and restarts at high (found $n of 4)"; fail=1; fi
if grep -qE -e '--role judge --effort (xhigh|max|ultra)' "$SKILL"; then echo "FAIL: Astra above high"; fail=1; else echo "PASS: Astra never above high"; fi
forbid "no ultra effort" '"ultra"'
forbid "no ultra effort flag" "--effort ultra"
need "subagentic instruction" "subagentic execution"
need "design phase" "Offline prediction"
need "invariants" "Invariants"
need "test plan" "Test plan"
need "challenge phase" "Challenge (sign-off seat + Opus)"
need "adversarial review procedure" "shared/adversarial-review.md"
need "worktree setup" "shared/worktree.md"
need "diff review" "Diff review (Opus, two lenses)"
need "task reviewer prompt" "task-reviewer-prompt.md"
forbid "no removed spec reviewer prompt" "spec-reviewer-prompt.md"
forbid "no removed quality reviewer prompt" "code-quality-reviewer-prompt.md"
need "autonomous harness" "Harness run (autonomous, with a side-effect guard)"
need "side-effect guard" "Real external side effects"
need "harness classification model" 'model: "opus"'
need "independent evaluation" "Independent evidence evaluation"
need "codex never commits" "Codex never commits"
need "codex runner" "codex-run.sh"
need "resume dispatch" "--resume"
forbid "no Codex MCP tool references" "mcp__codex__"
forbid "no builder question" 'header `Builder`'
need "Astra is the default builder" 'Record `builder: astra`'
need "Terra and Sol only by name" '`terra` or `sol` only when the owner names it'
forbid "no Codex sign-off option" '`Codex (Recommended)`:'
need "sign-off question" 'header `Sign-off`'
need "Gemini sign-off option" '`Gemini (Recommended)`: Neon at xhigh'
need "Claude sign-off option" '`Claude`: Fable takes both seats'
need "unattended default" 'record `signoff: gemini`'
need "builder flags on build and fix" '<BUILDER_FLAGS> --sandbox workspace-write'
forbid "no fixed Terra build dispatch" '--role build --effort high --sandbox workspace-write'
if grep -qE -e 'gpt-6\.1-sol.*--sandbox|--sandbox.*gpt-6\.1-sol' "$SKILL"; then echo "FAIL: fixed Sol dispatch"; fail=1; else echo "PASS: no fixed Sol dispatch"; fi
need "a reused builder stands" 'A reused `builder:` line stands'
need "the probe also runs on resume" 'on a resumed run too'
need "Opus verdict writes nothing" 'run no tests, edit nothing, and return its own PASS/FAIL'
need "Astra never challenges or signs off" 'so it never challenges or signs off'
need "Neon verdict dispatch" '--effort xhigh --family neon'
forbid "no Terra design revision" '--role build --effort high --sandbox read-only'
need "seats by sign-off" 'both `neon` under `gemini` and both `fable` under `claude`'
forbid "no mech dispatch" '--role mech'
need "Fable verdict dispatch" 'save the verdict to `<RUN>/verdict-r<r>/fable.md`'
need "unavailable Neon moves both seats" 'exit 5 moves both seats to Fable'
need "Neon verdict read contract" 'end by naming every file read'
need "Fable in a sign-off seat is announced" 'both sign-offs are then Claude models'
if grep -qF -e "Speed: " "$SKILL"; then echo "FAIL: speed label on a question option"; fail=1; else echo "PASS: no speed label on question options"; fi
need "completion handoff" "shared/finish-branch.md"

[ "$fail" -eq 0 ] && echo "ALL PASS" || { echo "SOME FAILED"; exit 1; }
