#!/usr/bin/env bash
# Hermetic tests for ensure-feature-branch.sh (data/lib and its shared/ copy).
# Throwaway repos with a bare local origin; no network, no global git config.
set -uo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
LIB_COPY="$HERE/../ensure-feature-branch.sh"
SHARED_COPY="$HERE/../../../shared/ensure-feature-branch.sh"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null

PASS=0 FAIL=0
check() { # name expected actual
  if [ "$2" = "$3" ]; then PASS=$((PASS + 1)); else FAIL=$((FAIL + 1)); printf 'FAIL %s\n  expected: %s\n  actual:   %s\n' "$1" "$2" "$3"; fi
}

check "copies are identical" same "$(cmp -s "$LIB_COPY" "$SHARED_COPY" && echo same || echo differ)"

N=0
# new_repo [base-branch] — origin (bare) with main + develop, a clone in $W, cwd = clone.
new_repo() {
  N=$((N + 1)); local d="$TMP/r$N"
  git init -q --bare "$d/origin.git"
  git init -q -b main "$d/seed"
  git -C "$d/seed" config user.email bot@example.com; git -C "$d/seed" config user.name bot
  git -C "$d/seed" commit -q --allow-empty -m base
  git -C "$d/seed" branch develop
  git -C "$d/seed" remote add origin "$d/origin.git"
  git -C "$d/seed" push -q origin main develop
  git clone -q "$d/origin.git" "$d/w" 2>/dev/null
  W="$d/w"; cd "$W" || exit 1
  git config user.email bot@example.com; git config user.name bot
  git checkout -q develop
  mkdir -p .ai
  if [ -n "${1:-}" ]; then printf 'scm:\n  base-branch: "%s"\n' "$1" > .ai/config.yaml; fi
}
spec() { mkdir -p ".ai/specs/$1"; echo ".ai/specs/$1"; }
val() { printf '%s\n' "$1" | sed -n "s/^$2=//p"; }
cur() { git branch --show-current; }
has_commit() { git log --format=%s "$1" 2>/dev/null | grep -qx "$2" && echo yes || echo no; }

for SCRIPT in "$LIB_COPY" "$SHARED_COPY"; do
  T="$(basename "$(dirname "$SCRIPT")")"

  # Own branch with slug is kept
  new_repo develop; git checkout -q -b feature/12345-foo
  S=$(spec 12345-foo); out=$(bash "$SCRIPT" "$S" 2>/dev/null)
  check "$T: feature/12345-foo kept: action" existing "$(val "$out" BRANCH_ACTION)"
  check "$T: feature/12345-foo kept: branch" feature/12345-foo "$(cur)"
  check "$T: feature/12345-foo kept: .branch" feature/12345-foo "$(cat "$S/.branch")"

  # Own bugfix branch without slug is kept
  new_repo develop; git checkout -q -b bugfix/12345
  S=$(spec 12345-foo); out=$(bash "$SCRIPT" "$S" bugfix 2>/dev/null)
  check "$T: bugfix/12345 kept: action" existing "$(val "$out" BRANCH_ACTION)"
  check "$T: bugfix/12345 kept: .branch" bugfix/12345 "$(cat "$S/.branch")"

  # Branches that only contain the ID are rejected; the new branch starts from origin/develop
  for other in feature/123456-bar feature/912345-x feature/99999-fix-12345-regression bugfix/12345x; do
    new_repo develop; git checkout -q -b "$other"; git commit -q --allow-empty -m other-ticket-work
    S=$(spec 12345-foo); out=$(bash "$SCRIPT" "$S" 2>"$TMP/err")
    check "$T: $other rejected: action" created "$(val "$out" BRANCH_ACTION)"
    check "$T: $other rejected: branch" feature/12345-foo "$(cur)"
    check "$T: $other rejected: .branch" feature/12345-foo "$(cat "$S/.branch")"
    check "$T: $other rejected: warns" yes "$(grep -q 'does not match ticket 12345' "$TMP/err" && echo yes || echo no)"
    check "$T: $other: new branch has none of its commits" no "$(has_commit feature/12345-foo other-ticket-work)"
    check "$T: $other: new branch starts at origin/develop" "$(git rev-parse origin/develop)" "$(git rev-parse HEAD)"
    check "$T: $other: no upstream on the base branch" none "$(git rev-parse --abbrev-ref '@{u}' 2>/dev/null || echo none)"
  done

  # Base branch moved on origin: the fetch picks it up
  new_repo develop
  git -C "$TMP/r$N/seed" checkout -q develop; git -C "$TMP/r$N/seed" commit -q --allow-empty -m newer-base
  git -C "$TMP/r$N/seed" push -q origin develop
  git checkout -q -b feature/99999-other; git commit -q --allow-empty -m other-ticket-work
  S=$(spec 12345-foo); bash "$SCRIPT" "$S" >/dev/null 2>&1
  check "$T: fetched base: has newer base commit" yes "$(has_commit HEAD newer-base)"
  check "$T: fetched base: no other-ticket commits" no "$(has_commit HEAD other-ticket-work)"

  # Origin unreachable: falls back to the local base branch
  new_repo develop; git commit -q --allow-empty -m local-develop-only
  git checkout -q -b feature/99999-other; git commit -q --allow-empty -m other-ticket-work
  git remote set-url origin "$TMP/does-not-exist.git"
  S=$(spec 12345-foo); out=$(bash "$SCRIPT" "$S" 2>"$TMP/err")
  check "$T: offline: action" created "$(val "$out" BRANCH_ACTION)"
  check "$T: offline: starts at local develop" "$(git rev-parse develop)" "$(git rev-parse HEAD)"
  check "$T: offline: warns" yes "$(grep -q 'could not fetch origin/develop' "$TMP/err" && echo yes || echo no)"

  # No base branch configured: old behaviour (from HEAD) with a WARN
  new_repo ""; git checkout -q -b feature/99999-other; git commit -q --allow-empty -m other-ticket-work
  S=$(spec 12345-foo); out=$(bash "$SCRIPT" "$S" 2>"$TMP/err")
  check "$T: no base: action" created "$(val "$out" BRANCH_ACTION)"
  check "$T: no base: created from HEAD" yes "$(has_commit HEAD other-ticket-work)"
  check "$T: no base: warns" yes "$(grep -q 'scm.base-branch is not configured' "$TMP/err" && echo yes || echo no)"

  # Protected branch: created from the current position
  new_repo develop; git commit -q --allow-empty -m local-develop-work
  S=$(spec 12345-foo); out=$(bash "$SCRIPT" "$S" 2>/dev/null)
  check "$T: from develop: action" created "$(val "$out" BRANCH_ACTION)"
  check "$T: from develop: keeps local work" yes "$(has_commit HEAD local-develop-work)"

  # Existing branch on origin is checked out as a tracking branch
  new_repo develop
  git -C "$TMP/r$N/seed" checkout -q -b feature/12345-foo; git -C "$TMP/r$N/seed" commit -q --allow-empty -m remote-work
  git -C "$TMP/r$N/seed" push -q origin feature/12345-foo; git fetch -q origin
  git checkout -q -b feature/99999-other
  S=$(spec 12345-foo); out=$(bash "$SCRIPT" "$S" 2>/dev/null)
  check "$T: remote branch: action" switched "$(val "$out" BRANCH_ACTION)"
  check "$T: remote branch: tracks origin" origin/feature/12345-foo "$(git rev-parse --abbrev-ref '@{u}' 2>/dev/null)"
  check "$T: remote branch: has remote work" yes "$(has_commit HEAD remote-work)"

  # Existing local branch: switched-from-mismatch
  new_repo develop; git branch feature/12345-foo; git checkout -q -b feature/123456-bar
  S=$(spec 12345-foo); out=$(bash "$SCRIPT" "$S" 2>/dev/null)
  check "$T: local branch: action" switched-from-mismatch "$(val "$out" BRANCH_ACTION)"
  check "$T: local branch: branch" feature/12345-foo "$(cur)"

  # Main checkout without an origin: creates, no-ops on the second run, switches for another ticket
  M="$TMP/$T-main"; git init -q -b main "$M"; cd "$M" || exit 1
  git config user.email bot@example.com; git config user.name bot
  git commit -q --allow-empty -m init
  S=$(spec 123-foo); out=$(bash "$SCRIPT" "$S" 2>/dev/null); rc=$?
  check "$T: main checkout: created" "0 created feature/123-foo" "$rc $(val "$out" BRANCH_ACTION) $(cur)"
  out=$(bash "$SCRIPT" "$S" 2>/dev/null)
  check "$T: main checkout: second run is a no-op" existing "$(val "$out" BRANCH_ACTION)"
  S=$(spec 456-bar); out=$(bash "$SCRIPT" "$S" 2>/dev/null); rc=$?
  check "$T: main checkout: other ticket switches" "0 feature/456-bar" "$rc $(cur)"
  git checkout -q main

  # Linked worktree on its own ticket's branch: no-op
  git worktree add -q -b feature/123-wt "$TMP/$T-wt" main; cd "$TMP/$T-wt" || exit 1
  S=$(spec 123-foo); out=$(bash "$SCRIPT" "$S" 2>/dev/null); rc=$?
  check "$T: worktree, own ticket: existing" "0 existing" "$rc $(val "$out" BRANCH_ACTION)"
  check "$T: worktree, own ticket: .branch saved" feature/123-wt "$(cat "$S/.branch")"

  # Linked worktree on another ticket's branch: exit 3, no checkout.
  # 12 and 23 are substrings of 123: the match is anchored here too.
  for other in 789-baz 12-baz 23-baz; do
    S=$(spec "$other"); out=$(bash "$SCRIPT" "$S" 2>"$TMP/err"); rc=$?
    check "$T: worktree, $other: exit 3" 3 "$rc"
    check "$T: worktree, $other: action" worktree-mismatch "$(val "$out" BRANCH_ACTION)"
    check "$T: worktree, $other: current branch" feature/123-wt "$(val "$out" BRANCH)"
    check "$T: worktree, $other: expected branch" "feature/$other" "$(val "$out" EXPECTED_BRANCH)"
    check "$T: worktree, $other: branch unchanged" feature/123-wt "$(cur)"
    check "$T: worktree, $other: no branch created" "" "$(git branch --list "feature/$other")"
    check "$T: worktree, $other: message names both" 1 "$(grep -c "'feature/123-wt', expected 'feature/$other'" "$TMP/err")"
    check "$T: worktree, $other: no .branch written" no "$([ -e "$S/.branch" ] && echo yes || echo no)"
  done

  # Linked worktree on a non-feature branch: exit 3 too
  git -C "$M" branch -q develop main
  git -C "$M" worktree add -q "$TMP/$T-wt-dev" develop; cd "$TMP/$T-wt-dev" || exit 1
  S=$(spec 123-foo); bash "$SCRIPT" "$S" >/dev/null 2>&1; rc=$?
  check "$T: worktree on develop: exit 3, unchanged" "3 develop" "$rc $(cur)"
done

echo "ensure-feature-branch: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
