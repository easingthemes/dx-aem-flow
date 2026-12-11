#!/usr/bin/env bash
# Hermetic tests for data/lib/ensure-feature-branch.sh: throwaway git repos,
# no global git config, no network (no origin remote).
set -uo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
SCRIPT="$HERE/../ensure-feature-branch.sh"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null

PASSED=0 FAIL=0
check() { # name expected actual
  if [ "$2" = "$3" ]; then PASSED=$((PASSED + 1)); else FAIL=$((FAIL + 1)); printf 'FAIL %s\n  expected: %s\n  actual:   %s\n' "$1" "$2" "$3"; fi
}
val() { printf '%s\n' "$1" | sed -n "s/^$2=//p"; }

MAIN="$TMP/main"
git init -q -b main "$MAIN"
git -C "$MAIN" config user.email t@example.com && git -C "$MAIN" config user.name t
git -C "$MAIN" commit -q --allow-empty -m init
mkdir -p "$MAIN/.ai/specs/123-foo" "$MAIN/.ai/specs/456-bar"

# Main checkout: unchanged behavior — creates and switches.
out="$(cd "$MAIN" && bash "$SCRIPT" .ai/specs/123-foo 2>/dev/null)"; rc=$?
check "main checkout: exit 0" 0 "$rc"
check "main checkout: created" created "$(val "$out" BRANCH_ACTION)"
check "main checkout: on the feature branch" feature/123-foo "$(git -C "$MAIN" branch --show-current)"
out="$(cd "$MAIN" && bash "$SCRIPT" .ai/specs/123-foo 2>/dev/null)"
check "main checkout: second run is a no-op" existing "$(val "$out" BRANCH_ACTION)"
out="$(cd "$MAIN" && bash "$SCRIPT" .ai/specs/456-bar 2>/dev/null)"; rc=$?
check "main checkout: other ticket switches" "0 feature/456-bar" "$rc $(git -C "$MAIN" branch --show-current)"
git -C "$MAIN" checkout -q main

# Linked worktree on its own ticket's branch: no-op.
WT="$TMP/wt-123"
git -C "$MAIN" worktree add -q -b feature/123-wt "$WT" main
mkdir -p "$WT/.ai/specs/123-foo" "$WT/.ai/specs/789-baz"
out="$(cd "$WT" && bash "$SCRIPT" .ai/specs/123-foo 2>/dev/null)"; rc=$?
check "worktree, own ticket: exit 0" 0 "$rc"
check "worktree, own ticket: existing" existing "$(val "$out" BRANCH_ACTION)"
check "worktree, own ticket: .branch saved" feature/123-wt "$(cat "$WT/.ai/specs/123-foo/.branch")"

# Linked worktree on another ticket's branch: exit 3, no checkout.
out="$(cd "$WT" && bash "$SCRIPT" .ai/specs/789-baz 2>"$TMP/err")"; rc=$?
check "worktree, other ticket: exit 3" 3 "$rc"
check "worktree, other ticket: action" worktree-mismatch "$(val "$out" BRANCH_ACTION)"
check "worktree, other ticket: current branch" feature/123-wt "$(val "$out" BRANCH)"
check "worktree, other ticket: expected branch" feature/789-baz "$(val "$out" EXPECTED_BRANCH)"
check "worktree, other ticket: branch unchanged" feature/123-wt "$(git -C "$WT" branch --show-current)"
check "worktree, other ticket: no branch created" "" "$(git -C "$MAIN" branch --list feature/789-baz)"
check "worktree, other ticket: message names both" 1 "$(grep -c "'feature/123-wt', expected 'feature/789-baz'" "$TMP/err")"
check "worktree, other ticket: no .branch written" no "$([ -e "$WT/.ai/specs/789-baz/.branch" ] && echo yes || echo no)"

# Linked worktree on a non-feature branch: exit 3 too.
WT2="$TMP/wt-dev"
git -C "$MAIN" branch -q develop main
git -C "$MAIN" worktree add -q "$WT2" develop
mkdir -p "$WT2/.ai/specs/123-foo"
out="$(cd "$WT2" && bash "$SCRIPT" .ai/specs/123-foo 2>/dev/null)"; rc=$?
check "worktree on develop: exit 3" 3 "$rc"
check "worktree on develop: branch unchanged" develop "$(git -C "$WT2" branch --show-current)"

echo "ensure-feature-branch: $PASSED passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
