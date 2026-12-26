#!/usr/bin/env bash
# This table is the single control point for Codex role models.
# It deliberately ignores ~/.codex/config.toml because that setting can drift and repoint every skill.
# Roles: judge, build, mech, light; unknown role → exit 2. judge → GPT-6.3 Astra (formerly GPT-6 Astra; plan/adversarial review, review-loop, Codex-family Astra reviews, and all default Codex work); build → 6.1 Terra, only when the owner names it as builder; mech → 6.1 Terra, no current dispatcher; light → GPT-6 Luna, no current dispatcher.
set -uo pipefail

case "${1:-judge}" in
  judge) printf '%s\n' 'gpt-6.3-astra' ;;
  build|mech) printf '%s\n' 'gpt-6.1-terra' ;;
  light) printf '%s\n' 'gpt-6-luna' ;;
  *) printf '%s\n' 'Usage: resolve-model.sh [judge|build|mech|light]' >&2; exit 2 ;;
esac
