#!/usr/bin/env bash
# figma-screenshot.sh — PostToolUse (Figma get_screenshot / get_design_context):
# run the project's .ai/lib/figma-screenshot-hook.sh if it exists.
# Was inline in hooks.json; same behaviour: always exits 0.
[ -f "$CLAUDE_PROJECT_DIR/.ai/lib/figma-screenshot-hook.sh" ] && bash "$CLAUDE_PROJECT_DIR/.ai/lib/figma-screenshot-hook.sh" || true
