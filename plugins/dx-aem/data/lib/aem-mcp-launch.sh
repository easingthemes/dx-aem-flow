#!/usr/bin/env bash
# Starts the AEM MCP server. Instances come from, in order:
#   1. AEM_INSTANCES in the shell environment (Claude Code, Copilot CLI, ...)
#   2. the plugin's `aem_instances` userConfig option (Claude Code only; it
#      reaches this process as DX_USERCFG_AEM_INSTANCES via the .mcp.json env)
# Format: name:host:user:pass, comma-separated. Never logged.
inst="${AEM_INSTANCES:-}"
# A host that doesn't expand ${user_config.*} (Copilot CLI) passes the text through: treat as unset.
case "$inst" in '$('*|'${'*) inst="" ;; esac
if [ -z "$inst" ]; then
  inst="${DX_USERCFG_AEM_INSTANCES:-}"
  case "$inst" in '${'*) inst="" ;; esac
fi
if [ -z "$inst" ]; then
  echo "AEM MCP: no instances configured. Set AEM_INSTANCES or the plugin's aem_instances option." >&2
  exit 1
fi
exec npx -y aem-mcp-server@1.7.3 -t stdio -I "$inst"
