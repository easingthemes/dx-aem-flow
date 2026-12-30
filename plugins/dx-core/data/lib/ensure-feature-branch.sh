#!/usr/bin/env bash
# ensure-feature-branch.sh — Ensure we are on the correct feature branch before code changes
#
# Usage: ensure-feature-branch.sh <spec-dir> [prefix]
#   e.g.: ensure-feature-branch.sh .ai/specs/2416553-enhance-starter-kid-component
#   e.g.: ensure-feature-branch.sh .ai/specs/2453532-preview-image-persists bugfix
#
# Behavior:
#   1. Protected branches (development, develop, main, master, release/*) → always create/switch
#   2. Already on a feature/bugfix branch for this ticket → no-op. "For this ticket" means the
#      name matches ^(feature|bugfix)/<id>(-|$): feature/12345-foo and bugfix/12345 match
#      ticket 12345; feature/123456-bar and feature/99999-fix-12345 do not.
#   3. Already on another ticket's feature/bugfix branch → warn and create/switch
#   4. Any other branch → create/switch
#   5. In a linked worktree (git-dir != git-common-dir) on a branch that does
#      NOT match the ticket → no checkout, exit 3. The worktree belongs to
#      another ticket (e.g. kai runs each ticket in its own worktree on
#      feature/<id>-<slug>); switching it would move that ticket's work.
#   - Saves branch name to <spec-dir>/.branch for downstream skills
#
# Where a NEW branch starts (target exists neither locally nor on origin):
#   - Leaving another ticket's feature/bugfix branch (case 3) → from the base branch
#     (scm.base-branch in .ai/config.yaml), so the new branch does not inherit the other
#     ticket's commits: origin/<base> after a fetch; if the fetch fails, the local <base>
#     (else the last fetched origin/<base>); the current HEAD, with a WARN on stderr, if no
#     base branch is configured or found.
#   - Every other case → from the current position (you are on the base branch already).
#
# Output: key=value pairs to stdout
#   BRANCH=feature/<id>-<slug>
#   BRANCH_ACTION=created|existing|switched|switched-from-mismatch|worktree-mismatch
#
# Exit codes: 0 on the right branch; 3 linked worktree on another branch
#   (stdout: BRANCH=<current>, EXPECTED_BRANCH=<expected>,
#   BRANCH_ACTION=worktree-mismatch; stderr: the reason). Never checks out on 3.

set -euo pipefail

SPEC_DIR="${1:?Usage: ensure-feature-branch.sh <spec-dir>}"
SPEC_DIR="${SPEC_DIR%/}"  # strip trailing slash

PREFIX="${2:-feature}"
DIR_NAME=$(basename "$SPEC_DIR")
BRANCH="${PREFIX}/${DIR_NAME}"

CURRENT=$(git branch --show-current 2>/dev/null || echo "detached")

# Extract ticket ID from spec dir name (leading digits)
TICKET_ID=$(echo "$DIR_NAME" | grep -oE '^[0-9]+' || echo "")

# --- Gate 0: linked worktree — never switch its branch ---
# A linked worktree has its own git-dir (<common>/worktrees/<name>); the main
# checkout's git-dir is the common dir. Compared as absolute physical paths.
abs_dir() { (cd "$1" 2>/dev/null && pwd -P); }
GIT_DIR_ABS=$(abs_dir "$(git rev-parse --git-dir 2>/dev/null)" || true)
GIT_COMMON_ABS=$(abs_dir "$(git rev-parse --git-common-dir 2>/dev/null)" || true)
if [[ -n "$GIT_DIR_ABS" ]] && [[ -n "$GIT_COMMON_ABS" ]] && [[ "$GIT_DIR_ABS" != "$GIT_COMMON_ABS" ]]; then
    if [[ -n "$TICKET_ID" ]] && [[ "$CURRENT" =~ ^(feature|bugfix)/${TICKET_ID}(-|$) ]]; then
        echo "$CURRENT" > "${SPEC_DIR}/.branch"
        echo "BRANCH=${CURRENT}"
        echo "BRANCH_ACTION=existing"
        exit 0
    fi
    echo "ERROR: linked worktree is on '${CURRENT}', expected '${BRANCH}' for ticket ${TICKET_ID:-?}. Not switching a worktree's branch — run this ticket in its own worktree." >&2
    echo "BRANCH=${CURRENT}"
    echo "EXPECTED_BRANCH=${BRANCH}"
    echo "BRANCH_ACTION=worktree-mismatch"
    exit 3
fi

# --- Gate 1: Never stay on protected branches ---
if [[ "$CURRENT" =~ ^(development|develop|main|master)$ ]] || [[ "$CURRENT" =~ ^release/ ]]; then
    # Must leave this branch — fall through to create/switch logic below
    :

# --- Gate 2: On a feature/bugfix branch — check if it belongs to the ticket ---
elif [[ "$CURRENT" =~ ^(feature|bugfix)/ ]]; then
    if [[ -n "$TICKET_ID" ]] && [[ "$CURRENT" =~ ^(feature|bugfix)/${TICKET_ID}(-|$) ]]; then
        # Branch is this ticket's — correct branch, stay here
        echo "$CURRENT" > "${SPEC_DIR}/.branch"
        echo "BRANCH=${CURRENT}"
        echo "BRANCH_ACTION=existing"
        exit 0
    fi

    # Another ticket's branch — wrong branch for this ticket
    echo "WARN: Current branch '${CURRENT}' does not match ticket ${TICKET_ID}. Switching to '${BRANCH}'." >&2
    # Fall through to create/switch logic below
fi

# --- Create or switch to the correct branch ---

# Check if the target branch already exists locally — switch to it
if git show-ref --verify --quiet "refs/heads/${BRANCH}" 2>/dev/null; then
    git checkout "${BRANCH}" --quiet 2>/dev/null
    echo "$BRANCH" > "${SPEC_DIR}/.branch"
    echo "BRANCH=${BRANCH}"
    if [[ "$CURRENT" =~ ^(feature|bugfix)/ ]]; then
        echo "BRANCH_ACTION=switched-from-mismatch"
    else
        echo "BRANCH_ACTION=switched"
    fi
    exit 0
fi

# Check if it exists on the remote — create local tracking branch
if git ls-remote --heads origin "${BRANCH}" 2>/dev/null | grep -q "${BRANCH}"; then
    git checkout -b "${BRANCH}" "origin/${BRANCH}" --quiet 2>/dev/null
    echo "$BRANCH" > "${SPEC_DIR}/.branch"
    echo "BRANCH=${BRANCH}"
    echo "BRANCH_ACTION=switched"
    exit 0
fi

# Read scm.base-branch through dx-common.sh: next to this script (.ai/lib), or the
# plugin's data/lib when run from shared/, or the project's .ai/lib.
base_branch() {
    local here top common cand
    here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
    top="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
    for cand in "$here/dx-common.sh" "$here/../data/lib/dx-common.sh" "$top/.ai/lib/dx-common.sh"; do
        [[ -f "$cand" ]] && { common="$cand"; break; }
    done
    [[ -n "${common:-}" ]] || return 0
    CONFIG_FILE="${CONFIG_FILE:-$top/.ai/config.yaml}" bash "$common" yaml-val scm.base-branch 2>/dev/null || true
}

# Pick the start point for a new branch (see header). Empty = current position.
START=""
if [[ "$CURRENT" =~ ^(feature|bugfix)/ ]]; then
    BASE=$(base_branch)
    if [[ -z "$BASE" ]]; then
        echo "WARN: scm.base-branch is not configured; creating '${BRANCH}' from '${CURRENT}', which carries its commits." >&2
    elif git fetch --quiet origin "$BASE" 2>/dev/null \
        && git show-ref --verify --quiet "refs/remotes/origin/${BASE}"; then
        START="origin/${BASE}"
    elif git show-ref --verify --quiet "refs/heads/${BASE}"; then
        echo "WARN: could not fetch origin/${BASE}; creating '${BRANCH}' from the local '${BASE}'." >&2
        START="$BASE"
    elif git show-ref --verify --quiet "refs/remotes/origin/${BASE}"; then
        echo "WARN: could not fetch origin/${BASE}; creating '${BRANCH}' from the last fetched origin/${BASE}." >&2
        START="origin/${BASE}"
    else
        echo "WARN: base branch '${BASE}' not found locally or on origin; creating '${BRANCH}' from '${CURRENT}', which carries its commits." >&2
    fi
fi

# Create the feature branch. --no-track: never make the base branch its upstream.
if [[ -n "$START" ]]; then
    git checkout -b "${BRANCH}" --no-track "$START" --quiet 2>/dev/null
else
    git checkout -b "${BRANCH}" --quiet 2>/dev/null
fi
echo "$BRANCH" > "${SPEC_DIR}/.branch"
echo "BRANCH=${BRANCH}"
echo "BRANCH_ACTION=created"
