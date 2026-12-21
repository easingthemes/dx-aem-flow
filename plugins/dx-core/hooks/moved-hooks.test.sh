#!/usr/bin/env bash
# moved-hooks.test.sh — The Stop, Figma, plugin-edit and subagent-log hooks
# (once inline in hooks.json, now hooks/scripts/*.sh) keep their behaviour:
# hooks.json points each at its script, each runs the project file it wraps
# with the hook's stdin, and the wrappers always exit 0.
# Hermetic: temp dirs only, no network, no git.

set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASSED=0; FAIL=0
check() { if [ "$2" = "$3" ]; then echo "PASS $1"; PASSED=$((PASSED + 1)); else echo "FAIL $1 (want $2, got $3)"; FAIL=$((FAIL + 1)); fi; }

# hooks.json → script for each event/matcher
cmd_for() { node -e '
  const d = JSON.parse(require("fs").readFileSync(process.argv[1], "utf8"));
  const e = (d.hooks[process.argv[2]] || []).find(x => (x.matcher ?? "") === process.argv[3]);
  process.stdout.write(e ? e.hooks[0].command : "");
' "$HERE/hooks.json" "$1" "$2"; }
S='bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/'
check "Stop → project-stop-guard.sh" "${S}project-stop-guard.sh\"" "$(cmd_for Stop '')"
check "figma get_screenshot → figma-screenshot.sh" "${S}figma-screenshot.sh\"" "$(cmd_for PostToolUse mcp__plugin_dx-core_figma__get_screenshot)"
check "figma get_design_context → figma-screenshot.sh" "${S}figma-screenshot.sh\"" "$(cmd_for PostToolUse mcp__plugin_dx-core_figma__get_design_context)"
check "Edit → plugin-edit-check.sh" "${S}plugin-edit-check.sh\"" "$(cmd_for PostToolUse Edit)"
check "Task → subagent-log.sh" "${S}subagent-log.sh\"" "$(cmd_for PostToolUse Task)"

run() { # run <script> <stdin> → "exit" ; env from caller
  printf '%s' "$2" | bash "$HERE/scripts/$1" >"$TMP/out" 2>&1; echo $?
}

# Stop: absent → 0; present → runs it with stdin, still 0 even when it fails
P="$TMP/proj"; mkdir -p "$P/.claude/hooks" "$P/.ai/lib"
export CLAUDE_PROJECT_DIR="$P"
check "stop: no project guard → exit 0" 0 "$(run project-stop-guard.sh '{}')"
printf '#!/bin/sh\ncat > "%s/stop-in"; echo ran; exit 2\n' "$TMP" > "$P/.claude/hooks/stop-guard.sh"
check "stop: project guard failing → still exit 0" 0 "$(run project-stop-guard.sh '{"x":1}')"
check "stop: project guard got stdin" '{"x":1}' "$(cat "$TMP/stop-in")"
check "stop: project guard output passed through" ran "$(cat "$TMP/out")"

# Figma: same pattern
check "figma: no project hook → exit 0" 0 "$(run figma-screenshot.sh '{}')"
printf '#!/bin/sh\ncat > "%s/figma-in"; exit 1\n' "$TMP" > "$P/.ai/lib/figma-screenshot-hook.sh"
check "figma: project hook failing → still exit 0" 0 "$(run figma-screenshot.sh '{"tool":"f"}')"
check "figma: project hook got stdin" '{"tool":"f"}' "$(cat "$TMP/figma-in")"

# Edit: passes file_path to data/lib/validate-plugin-edit.sh, skips when absent
R="$TMP/root"; mkdir -p "$R/data/lib"
printf '#!/bin/sh\necho "$1" > "%s/edit-arg"\n' "$TMP" > "$R/data/lib/validate-plugin-edit.sh"
export CLAUDE_PLUGIN_ROOT="$R"
check "edit: exit 0" 0 "$(run plugin-edit-check.sh '{"tool_input":{"file_path":"/a/.claude-plugin/plugin.json"}}')"
check "edit: validator got the path" /a/.claude-plugin/plugin.json "$(cat "$TMP/edit-arg")"
rm -f "$TMP/edit-arg"
check "edit: no file_path → validator not run" 0 "$(run plugin-edit-check.sh '{}'; [ -f "$TMP/edit-arg" ] && echo 1)"

# Task: appends a log line
check "task: exit 0" 0 "$(run subagent-log.sh '{}')"
check "task: logged" 1 "$(grep -c 'Subagent completed' "$P/.claude/subagent-log.txt")"

echo "=== $PASSED passed, $FAIL failed ==="
[ "$FAIL" -eq 0 ]
