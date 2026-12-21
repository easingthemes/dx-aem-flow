# Copilot CLI v1.0.107 → v1.0.125 + VS Code MCP migration, 2026-12-14

Delta to [2026-11-06-claude-code-vs-copilot-cli.md](2026-11-06-claude-code-vs-copilot-cli.md) (Copilot side only).

## Versions

| Tool | Last intaken | Now | Source |
|---|---|---|---|
| Copilot CLI | v1.0.106 | **v1.0.125** (2026-12-11); pre-release 1.0.126-4 (2026-12-13) | `github/copilot-cli` changelog.md (official, grepped for our surfaces, not read line by line) |
| VS Code | — | **1.150** (2026-12-09) | code.visualstudio.com/updates (official) |

## VS Code: `.vscode/mcp.json` → `.mcp.json`

VS Code now shows a "Migrate N MCP servers to .mcp.json?" dialog. Official docs
([MCP configuration reference](https://code.visualstudio.com/docs/agents/reference/mcp-configuration),
[Migrate customizations](https://code.visualstudio.com/docs/agent-customization/migrate-customizations)):

- The **Copilot harness** reads root `.mcp.json` (`mcpServers`). `.vscode/mcp.json` (`servers`) is the
  editor-managed format of the **Local harness**, deprecated and removed February 2027.
- Migration (Chat: Open Customizations → Migrations, experimental) writes and verifies each entry,
  then removes it from the source. Not migrated: password/command inputs, `${input:...}` in those
  cases, `${command:...}`, `envFile`, `cwd`, SSE, nested `oauth`, name conflicts. `${env:X}` → `${X}`.
- Copilot CLI dropped `.vscode/mcp.json` back in v1.0.22 (only `.mcp.json`); v1.0.107 refined its migration notice.

**Impact on us:** `/dx-init` 5g-ter and `/dx-sync` step 8b mirrored ADO/Atlassian into `.vscode/mcp.json`,
which after a migration duplicates root servers. Fixed: both now only warn on duplicates (TODO-289).

## Copilot CLI items that touch our surfaces

| Ver | Change | Our item |
|---|---|---|
| 1.0.125 | MCP servers from repository plugins and project agents can no longer read stored MCP secrets; user-configured servers keep access | TODO-290 |
| 1.0.125 | Warning when a plugin's MCP config is skipped as invalid | covered by #290 check |
| 1.0.123 | Warning when skill info is cut by the prompt budget; `SKILL_CHAR_BUDGET` | TODO-292 |
| 1.0.119 | Hooks from installed / `--plugin-dir` plugins run again in untrusted folders; folder trust still gates repository hooks | none — CLAUDE.md hook table still right (repo hooks gated) |
| 1.0.117 | Explicit tool exposure: custom agents can opt in to tools | TODO-291 |
| 1.0.116 | Warning when a plugin and a standalone MCP server use the same endpoint; `.mcp.json` / `.github/mcp.json` may have comments and trailing commas | relates to TODO-289 |
| 1.0.116 | `env` setting sets vars for every child process (shell, MCP, hooks) | none — could replace shell exports, not adopted |
| 1.0.115 | Reads project instructions from `.claude/CLAUDE.md` | none |
| 1.0.110 | `${COPILOT_PLUGIN_ROOT}` expanded in plugin hook cwd and env | none — we use `${CLAUDE_PLUGIN_ROOT}` (TODO-86) |
| 1.0.107 | `COPILOT_HOOK_DEPTH` for hooks, to stop recursive `agentStop` chains from hook-launched sessions | none — our hooks start no sessions; stop-guard uses `stop_hook_active` (TODO-262) |
| 1.0.107 | `/add-dir` loads `.agents/skills`, `.claude/skills`, `.claude/agents` | none |
| 1.0.107 | `@`-imports in AGENTS.md / CLAUDE.md honour code fences | none |

## GitHub issues

Issues 19 (`handoffs:`) and 22 (skill `agent:`) worked in the v1.0.108 re-test (TODO-182, probes H19/H22) — closed.
Issue 21 (`context: fork`) is still unverified and stays open.
