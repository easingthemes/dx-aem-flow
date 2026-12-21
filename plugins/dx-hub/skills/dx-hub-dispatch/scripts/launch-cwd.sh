#!/usr/bin/env bash
# launch-cwd.sh — the directory one repo's session starts in, for /dx-hub-dispatch.
#
# Usage: launch-cwd.sh <repo-abs-path> <repo-name> <ticket-id> [<worktree-root>]
#
# With a worktree root (--worktree-root): <worktree-root>/<repo-name>.wt/<ticket-id>
# when that directory exists — a tool such as kai keeps one git worktree per
# ticket there, on feature/<id>-<slug>. Otherwise, and without a root: the repo
# path, as before.
#
# Stdout: the directory (absolute when the input was). Stderr: one line saying
# which was chosen when a root was given.
# Exit codes: 0 printed, 2 bad or missing argument.

set -uo pipefail

repo_path="${1:-}" repo="${2:-}" id="${3:-}" root="${4:-}"
[ -n "$repo_path" ] && [ -n "$repo" ] && [ -n "$id" ] \
  || { echo "usage: launch-cwd.sh <repo-abs-path> <repo-name> <ticket-id> [<worktree-root>]" >&2; exit 2; }
# Name and id become path parts: no separators, no dot-dot.
case "$repo" in */*|.|..|*[[:space:]]*) echo "error: bad repo name" >&2; exit 2 ;; esac
case "$id" in */*|.|..|*[[:space:]]*) echo "error: bad ticket id" >&2; exit 2 ;; esac

if [ -n "$root" ]; then
  wt="${root%/}/$repo.wt/$id"
  if [ -d "$wt" ]; then
    echo "launch-cwd: $repo → worktree $wt" >&2
    printf '%s\n' "$wt"
    exit 0
  fi
  echo "launch-cwd: $repo → no worktree at $wt, using the repo" >&2
fi
printf '%s\n' "$repo_path"
