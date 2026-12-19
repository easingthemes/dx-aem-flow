#!/usr/bin/env bash
# Hermetic check for the reviewer identical-read cap and the PR-skill force-push rule.
# No network, no git.
set -uo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
CORE="$(cd "$HERE/../../.." && pwd)"
REV="$CORE/agents/dx-pr-reviewer.md"
PR="$CORE/skills/dx-pr/SKILL.md"
COMMIT="$CORE/skills/dx-pr-commit/SKILL.md"

PASSED=0 FAIL=0
check() {
  if [ "$2" = "$3" ]; then PASSED=$((PASSED + 1)); else FAIL=$((FAIL + 1)); printf 'FAIL %s\n  expected: %s\n  actual:   %s\n' "$1" "$2" "$3"; fi
}

check "reviewer identical-read cap" yes "$(grep -q 'Identical reads' "$REV" && echo yes)"
check "reviewer cap names git show" yes "$(grep -q 'git show' "$REV" && echo yes)"
check "dx-pr names --force-with-lease" yes "$(grep -q -- '--force-with-lease' "$PR" && echo yes)"
check "dx-pr forbids git push --force" yes "$(grep -q 'Never `git push --force`' "$PR" && echo yes)"
check "dx-pr forbids git push -f" yes "$(grep -q 'Never `git push -f`' "$PR" && echo yes)"
check "dx-pr-commit names --force-with-lease" yes "$(grep -q -- '--force-with-lease' "$COMMIT" && echo yes)"
check "dx-pr-commit forbids git push --force" yes "$(grep -q 'Never `git push --force`' "$COMMIT" && echo yes)"
check "dx-pr-commit forbids git push -f" yes "$(grep -q 'Never `git push -f`' "$COMMIT" && echo yes)"

printf '%d passed, %d failed\n' "$PASSED" "$FAIL"
[ "$FAIL" -eq 0 ]
