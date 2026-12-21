#!/usr/bin/env bash
# project-stop-guard.sh — Stop: run the project's own stop guard if it has one.
# Was inline in hooks.json; same behaviour: always exits 0.
[ -f "$CLAUDE_PROJECT_DIR/.claude/hooks/stop-guard.sh" ] && bash "$CLAUDE_PROJECT_DIR/.claude/hooks/stop-guard.sh" || true
