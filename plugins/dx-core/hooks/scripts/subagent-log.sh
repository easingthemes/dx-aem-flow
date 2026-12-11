#!/usr/bin/env bash
# subagent-log.sh — PostToolUse Task (async): append a line to .claude/subagent-log.txt.
# Was inline in hooks.json; same behaviour: always exits 0.
mkdir -p "$CLAUDE_PROJECT_DIR/.claude" && echo "[$(date '+%H:%M:%S')] Subagent completed" >> "$CLAUDE_PROJECT_DIR/.claude/subagent-log.txt" || true
