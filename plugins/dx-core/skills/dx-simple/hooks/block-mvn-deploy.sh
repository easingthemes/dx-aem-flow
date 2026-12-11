#!/usr/bin/env bash
# PreToolUse hook on Bash. Blocks mvn invocations that would deploy to AEM
# (autoInstallPackage / clean install with PautoInstallPackage profile) when
# DX_PIPELINE_MODE=true. Allows mvn compile, mvn test, mvn package.
#
# Receives the tool input JSON on stdin; exit 0 = allow, exit 2 = block.

set -uo pipefail

# Hooks receive a JSON object; Claude Code puts the Bash command in
# .tool_input.command. .input.command is the older shape this hook was
# written for and is still accepted.
INPUT=$(cat)
CMD=$(echo "$INPUT" | jq -r '.tool_input.command // .input.command // ""' 2>/dev/null || echo "")

# If we can't parse, allow (don't block on plumbing failures).
[[ -z "$CMD" ]] && exit 0

# Only restrict in pipeline mode
[[ "${DX_PIPELINE_MODE:-}" != "true" ]] && exit 0

# Look for the dangerous (deploy-to-AEM) patterns only.
# Allows `mvn clean install -DskipTests`, `mvn clean install -pl core -am`,
# and other compile-only / install-to-local-repo invocations that don't push
# a package to a running AEM instance.
if echo "$CMD" | grep -qE 'mvn[^|;&]*(-PautoInstallPackage|autoInstallPackage|sling:install|content-package:install)' ; then
  echo "BLOCKED: dx-simple does not allow mvn deploy in pipeline mode." >&2
  echo "Detected: $CMD" >&2
  echo "Use build.compile or build.compile-fast (e.g., 'mvn compile -pl ui.frontend,core -am')." >&2
  exit 2
fi

exit 0
