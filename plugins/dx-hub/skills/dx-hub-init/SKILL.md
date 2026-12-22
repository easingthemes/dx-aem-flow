---
name: dx-hub-init
description: Initialize a hub directory for multi-repo orchestration. Discovers sibling repos, merges configs, validates CLI compatibility. Use when setting up hub mode for the first time. Trigger on "init hub", "set up hub", "multi-repo setup".
when_to_use: "Use when setting up a hub directory for multi-repo orchestration for the first time. Trigger on 'init hub', 'set up hub', 'multi-repo setup', 'initialize hub', or 'configure multi-repo orchestration'."
argument-hint: "[path to hub directory (default: ../.hub)]"
disable-model-invocation: true
allowed-tools: ["Read", "Edit", "Glob", "Grep", "Write", "Bash"]
---

You set up a `.hub/` directory that orchestrates work across multiple repos via dx-core hub mode.

## Flow

```dot
digraph hub_init {
    "Determine hub path" [shape=box];
    "Validate CLI" [shape=box];
    "CLI compatible?" [shape=diamond];
    "STOP: CLI incompatible" [shape=doublecircle];
    "Hub already exists?" [shape=diamond];
    "Confirm reinit" [shape=diamond];
    "STOP: User cancelled" [shape=doublecircle];
    "Discover repos" [shape=box];
    "Present repos" [shape=box];
    "User selects repos" [shape=diamond];
    "Build config" [shape=box];
    "Create hub structure" [shape=box];
    "Configure Claude Code settings" [shape=box];
    "Generate CLAUDE.md" [shape=box];
    "Offer workspace file" [shape=diamond];
    "Create .code-workspace" [shape=box];
    "Summary" [shape=doublecircle];

    "Determine hub path" -> "Validate CLI";
    "Validate CLI" -> "CLI compatible?";
    "CLI compatible?" -> "Hub already exists?" [label="yes"];
    "CLI compatible?" -> "STOP: CLI incompatible" [label="no"];
    "Hub already exists?" -> "Confirm reinit" [label="yes"];
    "Hub already exists?" -> "Discover repos" [label="no"];
    "Confirm reinit" -> "Discover repos" [label="yes, reinit"];
    "Confirm reinit" -> "STOP: User cancelled" [label="no"];
    "Discover repos" -> "Present repos";
    "Present repos" -> "User selects repos";
    "User selects repos" -> "Build config" [label="confirmed"];
    "User selects repos" -> "STOP: User cancelled" [label="none selected"];
    "Build config" -> "Create hub structure";
    "Create hub structure" -> "Configure Claude Code settings";
    "Configure Claude Code settings" -> "Generate CLAUDE.md";
    "Generate CLAUDE.md" -> "Offer workspace file";
    "Offer workspace file" -> "Create .code-workspace" [label="yes"];
    "Offer workspace file" -> "Summary" [label="no"];
    "Create .code-workspace" -> "Summary";
}
```

## Node Details

### Determine hub path

If the user provided an argument, use it as the hub path. Otherwise default to `../.hub` relative to the current working directory.

The directory name must end in `.hub`: dx skills detect hub mode by that suffix. If the given path does not, say so and ask for one that does.

Resolve to an absolute path for all subsequent operations:
```bash
HUB_PATH=$(realpath "<the argument, or ../.hub when none was given>")
```

Print: `Hub path: $HUB_PATH`

### Validate CLI

Dispatch starts one interactive CLI session per repo, `claude` or `copilot` per `hub.engine`. Check which are installed with `claude --version` and `copilot --version`.

Pick the engine: `hub.engine` from `$HUB_PATH/.ai/config.yaml` when that file exists (a reinit); else `claude` when it is installed, else `copilot`. Keep it for **Build config**. The check passes when the CLI of that engine runs.

Fail with clear message:
```
ERROR: Hub mode needs the CLI named in hub.engine (<engine>), and it is not installed.
  - Claude Code: https://docs.anthropic.com/en/docs/claude-code
  - Or set hub.engine to the CLI you use (claude | copilot)
```

### CLI compatible?

- **yes** — the engine's CLI runs → proceed to "Hub already exists?"
- **no** — neither CLI is installed, or the existing `hub.engine` names one that is not → go to "STOP: CLI incompatible"

### STOP: CLI incompatible

Print the error message from "Validate CLI". STOP.

### Hub already exists?

Check if `$HUB_PATH/.ai/config.yaml` exists.

- **yes** — a hub config already exists → go to "Confirm reinit"
- **no** → proceed to "Discover repos"

### Confirm reinit

Print:
```
Hub already exists at $HUB_PATH
Reinitializing overwrites CLAUDE.md and rebuilds config.yaml: repos you do not select again are dropped,
values already set for the hub and for the repos you keep stay. state/ and existing specs are preserved.
Continue? [y/N]
```

Wait for user input.

- **yes, reinit** → proceed to "Discover repos"
- **no** → go to "STOP: User cancelled"

### STOP: User cancelled

Print: `Hub init cancelled. Existing hub at $HUB_PATH is unchanged.` STOP.

### Discover repos

Scan sibling directories (parent of `$HUB_PATH`) for repos that contain `.ai/config.yaml` with a `scm:` key.

**Strategy 1 — filesystem scan:**
```bash
PARENT=$(dirname "$HUB_PATH")
for dir in "$PARENT"/*/; do
  cfg="$dir/.ai/config.yaml"
  if [ -f "$cfg" ] && grep -q '^scm:' "$cfg"; then
    echo "$dir"
  fi
done
```

For each candidate, read `.ai/config.yaml` and extract:
- `name` — the directory name (basename)
- `scm.project` — ADO project name (may be absent)
- `scm.base-branch` — default branch (may be absent, fallback `main`)

**Strategy 2 — fallback (no siblings found):**
If no siblings are discovered, ask the user:
```
No repos with dx config found in <parent>.
Enter repo paths manually (absolute or relative to hub, comma-separated), or press Enter to abort:
```
Parse the paths and load their configs the same way.

Exclude the hub directory itself from the list.

### Present repos

Display discovered repos as a numbered checklist:
```
Discovered repos with dx config:

  [1] repo-alpha        (branch: develop, project: MyProject)
  [2] repo-beta         (branch: main, project: MyProject)
  [3] repo-gamma        (branch: main, project: OtherProject)

Select repos to include in hub (e.g. 1,2 or all):
```

### User selects repos

Wait for user input.

- **confirmed** — user entered at least one selection → resolve the list and proceed to "Build config"
- **none selected** — user entered nothing, pressed Enter, or typed `0` → go to "STOP: User cancelled"

Accept `all` to include every discovered repo.

### Build config

Merge selected repos into a hub `config.yaml`. Write **every** key below, defaults included — `/dx-hub-dispatch` reads all of them and prints a `default:` notice for each one it has to fill in:

```yaml
hub:
  enabled: true
  engine: <from Validate CLI>  # claude | copilot — CLI /dx-hub-dispatch starts per repo
  # model:                # optional — passed as --model to that CLI
  terminal-delay: 5       # seconds for Claude to start in a vscode-automator terminal
  launcher: auto          # auto | vscode-automator | terminal | none — see below
  state-ttl: 7d

tracker:
  provider: <tracker.provider from the first selected repo, else scm.provider, else ado>

scm:
  provider: ado
  org: <scm.org from the first selected repo — omit if absent>
  # project: omitted on purpose — a hub spans projects; each repo carries its own ado-project

repos:
  - name: <dir-name>
    path: ../<dir-name>
    base-branch: <scm.base-branch from repo config, default: main>
    ado-project: <scm.project from repo config — ask if absent>
    capabilities: [<fe|be — infer from repo name or ask user; [] if neither>]
    keywords: [<product / brand words that identify this repo in ticket titles — optional>]
```

When the first selected repo uses `tracker.provider: jira`, copy its `jira:` block (`url`, `project-key`) as well.

**`launcher`:** `auto` opens VS Code terminals through vscode-automator when its tools are in the session and otherwise prints one `bash '<script>'` line per repo; `terminal` opens macOS Terminal.app windows (works from Copilot CLI, which has no vscode-automator); `none` always prints. Ask the user only if they said they run the hub from Copilot CLI — then suggest `terminal`.

**`capabilities`** drive the FE/BE guess in `/dx-hub-dispatch` (`fe`, `be`; a repo can have both). **`keywords`** win over that guess: a ticket whose title, area path or tags contain one dispatches to that repo. Dispatch also matches distinctive words of the repo name on its own (a brand in `site-brand-a-global`), so keywords are for words the name does not contain. If a repo fits neither `fe` nor `be` (a per-brand site, a content repo), write `capabilities: []` and ask the user for keywords. Never leave the key out — an absent key reads as "not set up yet".

**`ado-project`** is required for ADO: the repos of one hub often sit in different ADO projects, and the ticket is fetched with these as candidates. If a repo's config has no `scm.project`, ask.

**Reinit keeps what the user set:** when "Confirm reinit" ran, read the existing `.ai/config.yaml` first. For a repo that stays selected, keep its existing `capabilities`, `keywords`, `ado-project` and `base-branch`; keep existing `hub.*`, `tracker` and `scm` values; add only what is missing.

One entry per selected repo. Paths are relative to the hub directory. No hardcoded org URLs, project names, or credentials.

### Create hub structure

Create the hub directory layout:
```bash
mkdir -p "$HUB_PATH/.ai/specs"
mkdir -p "$HUB_PATH/.ai/rules"
mkdir -p "$HUB_PATH/.claude/rules"
mkdir -p "$HUB_PATH/state"
```

Write `$HUB_PATH/.ai/config.yaml` with the content built in "Build config".

Write `$HUB_PATH/.gitignore`:
```
state/
.ai/specs/
```

**Install hub rules:**

Copy rule templates from the dx-hub plugin's `templates/rules/` directory to `$HUB_PATH/.claude/rules/`:

```bash
for tpl in "${CLAUDE_SKILL_DIR}"/../../templates/rules/*.md.template; do
  dest="$HUB_PATH/.claude/rules/$(basename "$tpl" .template)"
  if [ ! -f "$dest" ]; then
    cp "$tpl" "$dest"
  fi
done
```

`${CLAUDE_SKILL_DIR}` is this skill's directory; on a host that does not substitute it (Copilot CLI), use the absolute path of this skill's folder. Strip the `.template` suffix. Do not overwrite existing files (user may have customized them).

Report: "Installed hub rules: <list of rule filenames>"

### Configure Claude Code settings

The hub directory needs Claude Code settings so that plugins and MCP servers are available when the user opens the hub in Claude Code. Read these from the first selected sibling repo — its `.claude/settings.json` was created by `/dx-init`.

**Step 1 — Read sibling settings:**

Pick the first selected repo. Read `<repo-path>/.claude/settings.json`. Extract:
- `extraKnownMarketplaces` — the marketplace source(s)
- `enabledPlugins` — which plugins are enabled
- `enabledMcpjsonServers` — which MCP servers are enabled (if present)

If the first repo has no `.claude/settings.json`, try the next selected repo. If none have it, warn:
```
WARNING: No sibling repo has .claude/settings.json — plugins won't be available in the hub.
Run /dx-init in at least one repo first, then re-run /dx-hub-init.
```
Skip this step (do not create settings files) and continue to "Generate CLAUDE.md".

**Step 2 — Write `.claude/settings.json`:**

Check if `$HUB_PATH/.claude/settings.json` already exists.
- **If it exists on reinit:** Read it and merge — add missing keys but do not overwrite existing values (user may have customized permissions, env, etc.).
- **If it does not exist:** Create it.

Write/merge the following structure:

```json
{
  "plansDirectory": ".ai/specs",
  "attribution": {
    "commit": "",
    "pr": ""
  },
  "enabledMcpjsonServers": <copied from sibling, or ["ado"] as minimum>,
  "enabledPlugins": <copied from sibling>,
  "extraKnownMarketplaces": <copied from sibling>
}
```

Do NOT copy `permissions` from the sibling — the hub is an orchestrator directory, not a code repo. Let the user build up permissions naturally through Claude Code prompts.

**Step 3 — Write `.claude/settings.local.json`:**

Check if `$HUB_PATH/.claude/settings.local.json` already exists.
- **If it exists:** Do not overwrite. Report "Local secrets file validated".
- **If it does not exist:** Check if the sibling repo has `.claude/settings.local.json`. If yes, copy its `env` block (secrets like `AEM_INSTANCES`, API keys). If no, create a minimal placeholder:

```json
{
  "env": {}
}
```

Report: "Created `.claude/settings.local.json` — add credentials if needed for hub dispatch."

**Step 4 — Create `.mcp.json`:**

The hub needs project-level MCP servers so the user can read tickets, check PRs, and query docs directly from the hub directory. Read the sibling repo's `.mcp.json` and copy relevant servers.

1. Pick the first selected repo. Read `<repo-path>/.mcp.json`.
2. **If it exists:** Copy the full `mcpServers` object. The hub is an orchestration directory — it benefits from having all the same MCP servers (ADO for tickets/PRs, context7 for docs, Atlassian if configured).
3. **If no sibling has `.mcp.json`:** Warn and skip:
   ```
   WARNING: No sibling repo has .mcp.json — MCP tools (ADO, etc.) won't be available in the hub.
   Run /dx-init in at least one repo first, then re-run /dx-hub-init.
   ```

**If `$HUB_PATH/.mcp.json` already exists on reinit:** Read it and merge — add missing server entries but do not overwrite existing ones (user may have customized args, added servers).

**Step 5 — Add vscode-automator MCP server:**

With `hub.launcher: auto` (or `vscode-automator`), `/dx-hub-dispatch` opens VS Code terminals through the `vscode-automator` MCP server when its tools are present. When the server is not running in a session (not registered, a path that did not resolve, a Copilot CLI session without it), dispatch prints one command per repo instead — or opens Terminal.app windows with `hub.launcher: terminal`. Add it to the merged MCP config:

```json
{
  "vscode-automator": {
    "command": "node",
    "args": ["<path-to-dx-aem-flow>/tools/vscode-automator/server.mjs"],
    "type": "stdio"
  }
}
```

Resolve `<path-to-dx-aem-flow>` from the plugin's installed location. If the plugin is installed via marketplace, the path is relative to the marketplace cache. If you cannot resolve the absolute path, use a relative path from the hub directory to the `tools/vscode-automator/server.mjs` file.

Write `$HUB_PATH/.mcp.json`:
```json
{
  "mcpServers": <merged mcpServers from sibling + vscode-automator>
}
```

Then add `vscode-automator` to `enabledMcpjsonServers` in `$HUB_PATH/.claude/settings.json` (Step 2), when that file exists and the list lacks it — a server that is not listed waits for approval and is not started (checked with `claude mcp list` on Claude Code 2.1.354), and dispatch falls back to printing commands.

Report: "Created `.mcp.json` — MCP servers: <list of server names> + vscode-automator"

### Generate CLAUDE.md

Write `$HUB_PATH/CLAUDE.md`:

```markdown
# Hub — Multi-Repo Orchestrator

This is a hub directory — it contains no code. It orchestrates work
across multiple repos via dx-core hub mode.

## Repos

<!-- populated by dx-hub-init, do not edit manually -->
<list of repo names and paths from config>

## Commands

No build commands. This directory dispatches to repos.

## MCP Servers

ADO MCP is configured — use `mcp__ado__wit_work_item` (`action: "get"`, or
`action: "get_batch"` for several IDs) to read tickets directly. Always pass
`project`: repos here sit in different ADO projects (`repos[].ado-project` in
`.ai/config.yaml`), and an ADO call without one fails in an agent session.
On Copilot CLI the same tool is `ado-wit_work_item` (`<server>-<tool>`).

## Specs & Progress

Check sibling repos for dx workflow output:
- Specs live in `<repo-path>/.ai/specs/<ticket-id>-<slug>/`
- See `.claude/rules/hub-orchestration.md` for the full spec directory convention

## Rules

- Never edit code files from this directory
- Use /dx-hub-status to check in-flight work
- Dispatch tickets with /dx-hub-dispatch — dx-core skills such as /dx-req stop in this directory
- Config lives in `.ai/config.yaml` — edit it to add/remove repos
- See `.claude/rules/` for detailed hub behavior rules
```

Replace the `<list of repo names and paths from config>` placeholder with the actual repo list formatted as:
```
- **repo-alpha** → `../repo-alpha` (branch: develop)
- **repo-beta** → `../repo-beta` (branch: main)
```

### Offer workspace file

Ask:
```
Create a VS Code workspace file at $HUB_PATH/hub.code-workspace?
This lets you open all repos side-by-side in VS Code. [y/N]
```

- **yes** → proceed to "Create .code-workspace"
- **no** → proceed to "Summary"

### Create .code-workspace

Write `$HUB_PATH/hub.code-workspace`:

```json
{
  "folders": [
    { "name": "hub", "path": "." },
    { "name": "<repo-name>", "path": "../<repo-name>" }
  ],
  "settings": {}
}
```

One folder entry per selected repo, plus the hub itself as the first entry. Use the repo directory name as the `name` field.

### Summary

Print:

```markdown
## Hub Initialized

**Location:** $HUB_PATH
**Repos:** <N> repos configured
**Engine / launcher:** <hub.engine> / <hub.launcher>
**Terminal delay:** <hub.terminal-delay>s
**Repos without capabilities or keywords:** <list, or "none"> — dispatch can only reach these by name
**Workspace file:** <created at hub.code-workspace | not created>

### Files created:
- `.ai/config.yaml` — hub config with repo registry
- `.claude/settings.json` — marketplace, plugins, MCP servers (from sibling repo)
- `.claude/settings.local.json` — local env vars / secrets placeholder
- `.claude/rules/` — hub convention rules
- `.mcp.json` — MCP servers (ADO, context7, etc. from sibling repo)
- `CLAUDE.md` — hub instructions for Claude
- `state/` — runtime dispatch state (gitignored)
- `.gitignore` — ignores state and specs

### Plugins:
- **Marketplace:** <marketplace name from sibling>
- **Enabled:** <list of enabled plugins>
- **MCP servers:** <list of enabled MCP servers>

### Next steps:
- Open $HUB_PATH in Claude Code to use hub mode
- Run `/dx-hub-config show` to check the settings and repo list
- Run `/dx-hub-dispatch` with a ticket ID to start coordinated work
```

## Examples

### Initialize hub with default path
```
/dx-hub-init
```
Scans `..` for sibling repos with dx config, prompts for selection, creates `../.hub/` with merged config, CLAUDE.md, and state directory.

### Initialize hub at a custom path
```
/dx-hub-init /workspace/my-project.hub
```
Same as above but creates the hub at the specified absolute path.

### Reinitialize an existing hub
```
/dx-hub-init
```
If `../.hub/.ai/config.yaml` already exists, prompts for confirmation, then overwrites CLAUDE.md and rebuilds the config, keeping the values already set for the hub and the repos you keep. State and existing specs are preserved.

## Troubleshooting

### "CLI incompatible" error
**Cause:** the CLI named in `hub.engine` (or, on a first init, neither `claude` nor `copilot`) is not installed.
**Fix:** Install that CLI, or set `hub.engine` to the one you use. Dispatch starts it interactively, one session per repo.

### No repos discovered
**Cause:** Sibling directories either have no `.ai/config.yaml`, or their config does not contain a `scm:` key.
**Fix:** Run `/dx-init` in each repo first to generate the config. Then re-run `/dx-hub-init`. Alternatively, enter paths manually when prompted.

### Hub already exists — want to add a repo
**Cause:** Re-running init overwrites the full repo list.
**Fix:** Run `/dx-hub-config add-repo <path>`, or edit `.ai/config.yaml` directly to append a new entry under `repos:` (name, path, base-branch, ado-project, capabilities, keywords).

### Hub created by an older version
**Cause:** the hub's `.ai/config.yaml` predates `hub.engine`, `hub.launcher`, `tracker` or per-repo `capabilities`, so `/dx-hub-dispatch` prints `default:` / `warn:` lines.
**Fix:** `/dx-hub-config fill-defaults` adds the missing keys without touching existing ones.

### No plugins available in hub
**Cause:** No sibling repo had `.claude/settings.json` when hub-init ran, so marketplace and plugin settings were not copied.
**Fix:** Run `/dx-init` in at least one sibling repo first, then re-run `/dx-hub-init`. The init reads `extraKnownMarketplaces` and `enabledPlugins` from the first sibling's `.claude/settings.json`.

### Workspace file not opening all repos
**Cause:** Relative paths in `hub.code-workspace` are resolved from the hub directory. If repos moved, paths break.
**Fix:** Edit `hub.code-workspace` to update the `path` values, or re-run `/dx-hub-init` to regenerate it.

## Rules

- **No hardcoded values** — all org names, project names, branch names, and URLs come from `.ai/config.yaml` in each repo
- **Relative paths in config** — init writes repo paths in `.ai/config.yaml` relative to the hub directory (e.g., `../repo-name`); absolute paths, as `/dx-hub-config add-repo` writes them, are valid too
- **Preserve state on reinit** — `state/` and `.ai/specs/` are never deleted during reinit
- **CLI check is mandatory** — never skip the CLI compatibility check; hub dispatch will silently fail without it
