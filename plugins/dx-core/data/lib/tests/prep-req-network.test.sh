#!/usr/bin/env bash
# Hermetic check that dx-prep and dx-req research forbid live page fetches.
# No network, no git.
set -uo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
CORE="$(cd "$HERE/../../.." && pwd)"
PREP="$CORE/skills/dx-prep/SKILL.md"
REQ="$CORE/skills/dx-req/SKILL.md"
PAT="$CORE/skills/dx-req/references/research-patterns.md"

PASSED=0 FAIL=0
check() {
  if [ "$2" = "$3" ]; then PASSED=$((PASSED + 1)); else FAIL=$((FAIL + 1)); printf 'FAIL %s\n  expected: %s\n  actual:   %s\n' "$1" "$2" "$3"; fi
}

has_rule() { grep -q 'No live page fetches' "$1" && echo yes || echo no; }

check "prep has rule" yes "$(has_rule "$PREP")"
check "req has rule" yes "$(has_rule "$REQ")"
check "research-patterns has rule" yes "$(has_rule "$PAT")"
check "rule names curl" yes "$(grep -q 'curl' "$PAT" && echo yes)"
check "rule keeps AEM MCP fallback" yes "$(grep -q 'AEM MCP discovery fallback' "$REQ" && echo yes)"
check "prep rule keeps wiki publish" yes "$(grep -q 'wiki/Confluence publish' "$PREP" && echo yes)"

printf '%d passed, %d failed\n' "$PASSED" "$FAIL"
[ "$FAIL" -eq 0 ]
