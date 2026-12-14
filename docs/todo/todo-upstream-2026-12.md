# TODO — Upstream Changes (December 2026 intake)

From [2026-12-14-copilot-cli-v1.0.107-v1.0.125.md](../research/2026-12-14-copilot-cli-v1.0.107-v1.0.125.md):
Copilot CLI v1.0.107–v1.0.125 and VS Code 1.150.

## Stop writing `.vscode/mcp.json`

**Added:** 2026-12-14
**Problem:** VS Code's Copilot harness reads root `.mcp.json`; `.vscode/mcp.json` is the deprecated Local harness format and VS Code now offers to migrate it. `/dx-init` 5g-ter and `/dx-sync` step 8b still mirrored ADO/Atlassian into `.vscode/mcp.json`, so a migrated repo got the file back and every server twice.
**Scope:** `plugins/dx-core/skills/dx-init/SKILL.md` (5g-ter), `plugins/dx-core/skills/dx-sync/SKILL.md`, `plugins/dx-core/skills/dx-sync/scripts/sync-consumers.sh` (`step_8b_vscode_mcp`), website MCP tables.
**Done-when:** `bash plugins/dx-core/skills/dx-sync/scripts/vscode-mcp.test.sh` passes, and `grep -n 'servers"/' plugins/dx-core/skills/dx-sync/scripts/sync-consumers.sh` finds nothing.
**Done 2026-12-14:** step 8b only warns when `.vscode/mcp.json` repeats a root server name, never writes it; dx-init does the same.

## Plugin MCP servers lose stored secrets (Copilot v1.0.125)

**Added:** 2026-12-14
**Problem:** Copilot CLI v1.0.125 stops MCP servers from repository plugins and project agents reading stored MCP secrets; only user-configured servers keep access. Our plugin servers (dx-aem `AEM`, dx-core `figma`, `axe-mcp-server`, `playwright`) may depend on a stored secret or OAuth token on Copilot. Unknown which, if any, break.
**Scope:** `plugins/dx-core/.mcp.json`, `plugins/dx-aem/.mcp.json`, Copilot setup docs (`website/src/pages/setup/copilot-cli.mdx`).
**Done-when:** a dated note here lists, per plugin MCP server, whether `/mcp` on Copilot ≥ v1.0.125 shows it connected and a tool call works; any server that fails has a documented workaround in the Copilot setup page.

## Custom agents: explicit tool exposure (Copilot v1.0.117)

**Added:** 2026-12-14
**Problem:** v1.0.117 adds "explicit tool exposure so custom agents can opt in to tools". The changelog line does not say whether tools not listed in an agent's `tools:` are now hidden, or what the opt-in key is. Our `.github/agents/*.agent.md` templates list tools with dual names (Claude prefix + Copilot names); if the rule changed, agents may silently lose MCP tools.
**Scope:** `plugins/*/templates/agents/*.agent.md.template`, `todo-copilot-cli.md`.
**Done-when:** a dated note here records, from the Copilot docs and one live run of an MCP-using agent (e.g. `DxPrReview`) on Copilot ≥ v1.0.117, whether its MCP tools are offered; any needed template change is made or tracked.

## Skill listing budget warning (Copilot v1.0.123)

**Added:** 2026-12-14
**Problem:** Copilot CLI v1.0.123 warns when skill info is shortened or dropped because it exceeds the prompt budget (`SKILL_CHAR_BUDGET`). With all four plugins installed our listing may hit it, so some skills become invisible to the model on Copilot. `validate-skills.sh` check 11 (`LISTING_BASELINE`) only measures the Claude Code listing.
**Scope:** `scripts/validate-skills.sh` (check 11), all `plugins/*/skills/*/SKILL.md` descriptions.
**Done-when:** a dated note here records whether Copilot ≥ v1.0.123 prints the budget warning in a project with all four plugins installed; if it does, the descriptions are trimmed or the needed `SKILL_CHAR_BUDGET` value is documented in the Copilot setup page.
