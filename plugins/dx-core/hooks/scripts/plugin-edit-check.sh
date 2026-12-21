#!/usr/bin/env bash
# plugin-edit-check.sh — PostToolUse Edit on **/.claude-plugin/**: validate the
# edited manifest. Was inline in hooks.json; moved here unchanged.
f="$(sed -n 's/.*"file_path" *: *"\([^"]*\)".*/\1/p' | head -1)"; if [ -n "$f" ]; then bash "${CLAUDE_PLUGIN_ROOT}/data/lib/validate-plugin-edit.sh" "$f"; fi
