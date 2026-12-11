#!/usr/bin/env bash
# commit-guard.sh — PreToolUse: block `git commit` on main/master/develop/development.
# Was inline in hooks.json; moved here unchanged. Reads the hook input on stdin.
# The branch comes from the folder the commit runs in: input cwd, `git -C <dir>`
# or a leading `cd <dir> &&` — so a linked worktree on feature/* is allowed
# while the main checkout sits on main. Exit 2 blocks the tool call.
# Covered by ../branch-guard-hook.test.sh.
J=$(cat); R="git( +-[cC] +[^ ;&|]+)* +commit"; [[ $J =~ $R ]] || exit 0; D=""; R="\"cwd\" *: *\"([^\"]*)\""; [[ $J =~ $R ]] && D=${BASH_REMATCH[1]}; C=""; R="\"command\" *: *\"(([^\"\\\\]|\\\\.)*)\""; [[ $J =~ $R ]] && C=${BASH_REMATCH[1]//\\\"/}; T=""; R="git +-C +([^ ;&|]+)"; if [[ $C =~ $R ]]; then T=${BASH_REMATCH[1]}; else R="^ *cd +([^ ;&|]+) *&&"; [[ $C =~ $R ]] && T=${BASH_REMATCH[1]}; fi; case "$T" in ""|/*) ;; *) T=${D:-.}/$T ;; esac; if [ -n "$T" ] && [ -d "$T" ]; then G=$T; elif [ -n "$D" ] && [ -d "$D" ]; then G=$D; else G=.; fi; BRANCH=$(git -C "$G" branch --show-current 2>/dev/null); if [ "$BRANCH" = "main" ] || [ "$BRANCH" = "master" ] || [ "$BRANCH" = "development" ] || [ "$BRANCH" = "develop" ]; then echo "BLOCKED: Do not commit on $BRANCH. Create a feature/* or bugfix/* branch first." >&2; exit 2; fi
