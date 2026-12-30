---
name: dx-doctor
description: "Check health of the dx workflow files — config, rules, scripts, seed data, MCP, settings — for each installed plugin. Use after upgrading plugins or when something seems broken."
argument-hint: "[dx|aem|auto|all] [--json]"
allowed-tools: ["read", "edit", "search", "write", "agent"]
---

You are a diagnostic tool for the dx workflow setup in a consumer project. You check all init-generated files across all installed plugins, then print a status report with actionable remediation.

**This skill is read-only. Never modify, fix, or create anything.**

## Tool Usage Rules

- **File existence:** Use `Glob` with exact path patterns — never `[ -f ]`, `test -f`, or `ls` in Bash
- **File content:** Use `Read` to read files — never `cat`, `head`, or `diff` in Bash
- **Content comparison:** Read both files with `Read`, compare in-context — never shell `diff`
- **Bash is ONLY for:** `git branch -a` (step 6a), `scripts/rules-freshness.sh` (step 2c), `scripts/repo-hooks-audit.sh` (step 6.5d, without `--fix`) and `scripts/playwright-owner-audit.sh` (step 6.6, without `--fix`), and the one value-free env check in step 4a, `[ -n "${QA_BASIC_AUTH_USER:-}${QA_BASIC_AUTH_PASS:-}" ] && echo set || true` — nothing else in this skill needs Bash
- **Parallel checks:** Call multiple `Glob`/`Read` tools in a single response for efficiency — do not serialize into one Bash command with `&&`/`||`

## 0. Read Configuration & Detect Plugins

Read `.ai/config.yaml`. If it does not exist:
```
✗ FATAL: .ai/config.yaml not found. Run /dx-init first.
```
STOP.

Detect which plugins are configured:
- **dx** — always (config.yaml exists)
- **aem** — `aem:` section present in config.yaml
- **seed-data** — `.ai/project/` directory exists with seed data files
- **auto** — `.ai/automation/infra.json` exists

Parse the argument:
- `dx` — check dx core only
- `aem` — check AEM plugin only
- `seed-data` or `data` — check seed data only
- `auto` — check automation plugin only
- `all` or no argument — check everything

If the user requests a specific plugin that is not configured, report: `⚠ <plugin> plugin not configured. Skipping.`

`--json` (alone or after a plugin argument) — same checks, machine-readable output for tools: see **10b. JSON Output**. In JSON mode print nothing but that object (no progress lines, no table).

## 1. dx Core Files

Check existence and validity of every file dx-init generates.

### 1a. Config Structure

Read `.ai/config.yaml` and verify these required keys exist and are non-empty:
- `project.name`
- `project.prefix`
- `scm.provider`
- `scm.org`
- `scm.base-branch`
- `build.command`

Report each: `✓ present` or `✗ MISSING`.

### 1a-ii. Config Version

Read `dx.version` from `.ai/config.yaml`:
- **Missing** → `⚠ dx.version not set — run /dx-upgrade to add version tracking`
- **Older than current plugin version** → `⚠ Config version <version> behind plugin <plugin-version> — run /dx-upgrade`
- **Current** → `✓ dx.version: <version>`

To determine the current plugin version, read `version` from the dx-core plugin.json.

### 1b. Stale project.yaml check

Check for the deprecated adapt-generated profile file `.ai/project.yaml` (NOT `.ai/project/project.yaml` — that's seed data and is checked in section 8):

- Exists → `⚠ DEPRECATED: .ai/project.yaml found. Run /dx-upgrade to migrate fields to config.yaml.`
- Missing → `✓ not present (expected — fields are in config.yaml)`

### 1c. Template-Generated Files

Check existence of:
- `.ai/README.md` → `✓ present` or `✗ MISSING`
- `agent.index.md` (project root) → `✓ present` or `✗ MISSING`
- `.ai/me.md` → `✓ present` or `⚠ missing (optional — created by /dx-init)`

### 1d. Utility Scripts

Find the dx plugin directory by searching for this skill's own location:
```
Glob: "**/skills/dx-doctor/SKILL.md"
```
Navigate up 3 levels from the skill directory to get the dx plugin root.

**Discovery (do NOT hardcode the file list — every new utility script in `<dx-plugin>/data/lib/` must be picked up automatically).** Glob `<dx-plugin>/data/lib/*.sh`, `<dx-plugin>/data/lib/*.js` and `<dx-plugin>/data/lib/*.cjs`. From the result set, exclude:
- Test files: `*.test.sh`, `*.test.js`, `*.test.cjs`
- Anything under `<dx-plugin>/data/lib/fixtures/`

The remaining files form the utility manifest — each is expected to live at `.ai/lib/<basename>`.

Plus one fixed entry from a different plugin directory:
- `.ai/lib/<basename>` ← `<dx-plugin>/data/lib/<basename>` (one row per discovered file)
- `.claude/hooks/stop-guard.sh` ← `<dx-plugin>/data/hooks/stop-guard.sh` (always check)

For each:
1. If installed file is missing → `✗ MISSING`
2. If installed file exists, Read both files and compare content:
   - Identical → `✓ up to date`
   - Different only in **comment lines** (lines starting with `#` for shell, `//` or `/* */` for JS) where the change is a genericized example name (e.g., plugin uses `myai-dedupe` but project uses `kai-dedupe`) → `✓ up to date (project-specific examples)`. Plugin templates use generic placeholder names in code comments; consumer projects replace these with real infrastructure names. This is NOT staleness.
   - Different in **functional code** (non-comment lines) → `⚠ STALE (plugin version updated — run /dx-upgrade)`

**Basic Auth init page:** the `playwright` MCP server loads it from the plugin (`${CLAUDE_PLUGIN_ROOT}/data/lib/playwright-basic-auth.cjs`), not from the project. A leftover `.ai/lib/playwright-basic-auth.cjs` (installed by an earlier version) is unused: report `ℹ unused (loaded from the plugin now — safe to delete)`.

### 1e. (Removed — .ai/docs/ no longer managed by plugins)

Plugin documentation is public at https://easingthemes.github.io/dx-aem-flow/

If `.ai/docs/` exists in the project, note: `ℹ .ai/docs/ found — these are no longer synced from plugins. Safe to remove if not project-specific.`

### 1f. Output Templates

Check `.ai/templates/` directory structure and staleness against `<dx-plugin>/data/templates/`:

For each subdirectory (`spec/`, `wiki/`, `ado-comments/`):
1. Check if `.ai/templates/<subdir>/` exists → if not, `✗ MISSING`
2. For each `*.template` file in the plugin source:
   - Check if `.ai/templates/<subdir>/<name>` exists
     - Missing → `✗ MISSING`
   - If exists, Read both and compare:
     - Identical → `✓ up to date`
     - Different → `⚠ stale (plugin template updated — run /dx-upgrade)`

Report count: `Output templates (<N> present, <M> stale, <K> missing out of <T> templates)`

## 2. dx Rule Files

Compare installed rules against plugin templates. The dx plugin templates live at `<dx-plugin>/templates/rules/`.

### 2a. Shared Rules (`.ai/rules/`)

| Installed | Template |
|-----------|----------|
| `.ai/rules/pr-review.md` | `pr-review.md.template` |
| `.ai/rules/pr-answer.md` | `pr-answer.md.template` |
| `.ai/rules/pragmatism.md` | `pragmatism.md.template` |
| `.ai/rules/plan-format.md` | `plan-format.md.template` |
| `.ai/rules/task-progress.md` | `task-progress.md.template` |

**Note:** If AEM plugin is configured, `pr-review.md` and `pr-answer.md` will have AEM sections appended — this is expected. When comparing, check whether the dx template portion (before the AEM section) matches the template. If only the AEM section differs, report as up to date for dx purposes.

### 2b. Universal Rules (`.claude/rules/`)

| Installed | Template |
|-----------|----------|
| `.claude/rules/reuse-first.md` | `universal-reuse-first.md.template` |
| `.claude/rules/basic-auth.md` | `universal-basic-auth.md.template` |

For each rule:
1. Missing → `✗ MISSING`
2. Read both files and compare:
   - Identical (or template portion matches) → `✓ up to date`
   - Different → `⚠ stale (plugin template updated — run /dx-upgrade)`

### 2c. Rules & Seed Data Freshness

2a/2b compare rules with the plugin templates. This checks something else: whether the project's own rules and seed data still match a codebase that kept moving. Committed AI rules help, but most are written once and never updated, and agents follow a stale rule with full confidence.

Read `doctor.rules-freshness.max-days` (default `90`) and `doctor.rules-freshness.max-commits` (default `200`) from `.ai/config.yaml`, then run:

```bash
bash ${CLAUDE_SKILL_DIR}/scripts/rules-freshness.sh --max-days <max-days> --max-commits <max-commits>
```

It prints one tab-separated line per file under `.ai/rules/` and `.ai/project/`: `status  file  last-change  age-days  code-commits-since`. A file is `stale` only when it is older than `max-days` **and** more than `max-commits` code commits (outside `.ai/` and `.claude/`) landed since its last change. Exit 2 means no git repo — report `— skipped (not a git repository)`.

Report per file:
- `fresh` → `✓ fresh (changed <last-change>)`
- `stale` → `⚠ stale (<age-days> days, <code-commits-since> code commits since)` with remediation `Review against current code, or run /dx-scan to regenerate`
- `untracked` → `⚠ not committed — agents in pipelines won't see it`

List only stale and untracked files individually; summarize fresh ones as one line (`✓ <N> files fresh`).

## 3. MCP Configuration

Read `scm.provider` from config.yaml.

**If `ado`:**
1. Check `.mcp.json` exists → `✓` or `✗ MISSING`
2. If exists, read it and check:
   - Has `mcpServers.ado` entry → `✓` or `✗ MISSING`
   - The `args` array contains the org from `scm.org` → `✓ matches` or `⚠ org mismatch (config: <config-org>, .mcp.json: <mcp-org>)`

**If not `ado`:** Report `— Not ADO, MCP check skipped`

**Security: Never print credentials, tokens, or full args arrays. Only report structure and org name.**

## 4. Settings

Check `.claude/settings.json`:
1. Exists → check for `attribution` key with `commit` and `pr` subkeys
   - Present → `✓ attribution configured`
   - Missing attribution → `⚠ attribution settings missing (run /dx-upgrade)`
2. File missing → `⚠ .claude/settings.json missing`

### 4a. Credential environment variables

Read `../../shared/env-vars.md` — the list of local variables and what needs each one. Check only the variables for features this project uses:
- `aem:` section in config → `AEM_INSTANCES` (Claude Code may supply it through the dx-aem `aem_instances` plugin option instead; an unset env var is then not an error for the MCP server, but skills that call `dx-common.sh aem-instance` still need the env var). A remote entry without `user:pass` is valid: it means SSO login, do not report it as missing credentials
- axe MCP server in `.mcp.json` → `AXE_API_KEY`

For each, test presence only (`[ -n "${VAR:-}" ]`), never print the value:
- Set → `✓ <VAR> set`
- Not set in the shell but present in `.claude/settings.local.json` `env` → `✓ <VAR> in settings.local.json (Claude Code only — Copilot CLI needs it exported in the shell)`
- Neither → `⚠ <VAR> not set — see shared/env-vars.md for format`

**Basic Auth leftovers (value-free).** `BASIC_AUTH_SITES` itself is not checked. The old `QA_BASIC_AUTH_*` variables are no longer read by anything; report leftovers without ever printing a value:
- `.claude/rules/qa-basic-auth.md` present → `⚠ STALE: replaced by basic-auth.md — run /dx-upgrade`
- `qa-basic-auth:` present in `.ai/config.yaml` — detect with `Grep` (`output_mode: files_with_matches` or `count`) on that key only; never Read, quote or echo the block → `✗ SECRET: no longer read; move to BASIC_AUTH_SITES, delete the block, rotate if pushed`
- Run the exact Bash check from "Bash is ONLY for"; it prints `set` when either variable is exported → `⚠ QA_BASIC_AUTH_* is no longer read — move to BASIC_AUTH_SITES (format in the basic-auth rule)`.
- `.ai/playwright/config.json` present — existence check only (`Glob`); never Read it, it was written by the removed `aem-playwright-auth.sh config` mode and may hold a plaintext password → `⚠ SECRET: .ai/playwright/config.json is a leftover of the old publisher Basic Auth config and is no longer read — delete it`
- `.claude/settings.local.json` — use `Grep -l 'QA_BASIC_AUTH_'` (`files_with_matches`); do not Read this file, it holds secret values. Match → `⚠ QA_BASIC_AUTH_* keys in settings.local.json are no longer read; delete them, move values to BASIC_AUTH_SITES`

Pipeline-only variables (`ANTHROPIC_API_KEY`, `ADO_PAT`, AWS keys) are not checked here — `/auto-doctor` covers them.

## 5. .gitignore Coverage

Read `.gitignore` (if it exists). Check for these entries (exact or parent-covering pattern):
- `.ai/specs/` must **not** be ignored as a whole → `✓ tracked` or `⚠ .ai/specs/ is gitignored — prepared specs cannot reach another dev or a pipeline, and SimpleAgent/BugFix recovery cannot work. Replace the line with .ai/specs/**/images/` (a bare `.ai/specs/` or `.ai/specs` line, or a parent `.ai/` line, counts as ignored)
- `.ai/specs/**/images/` → `✓` or `⚠ NOT in .gitignore` (ticket images are re-downloadable)
- `.ai/run-context/` → `✓` or `⚠ NOT in .gitignore`
- `.ai/run-results/` → `✓` or `⚠ NOT in .gitignore` (per-run result files of the coordinator skills — local only)
- `.ai/research/` → `✓` or `⚠ NOT in .gitignore`
- `.ai/playwright/` → `✓` or `⚠ NOT in .gitignore` (browser screenshots and session cookies from the `playwright` MCP server — must never be committed)

If `.gitignore` does not exist → `⚠ no .gitignore found`

## 6. References

Cross-check config values against the filesystem:

### 6a. Base Branch
Run:
```bash
git branch -a 2>/dev/null
```
Check if `scm.base-branch` value appears in the output:
- Found → `✓ branch exists`
- Not found → `⚠ branch '<name>' not found in local or remote branches`

### 6b. Build Tool
Check that the build tool referenced in `build.command` has its config file:
- Contains `mvn` → check `pom.xml` exists
- Contains `npm` or `npx` → check `package.json` exists
- Contains `gradle` → check `build.gradle` or `build.gradle.kts` exists
- Contains `cargo` → check `Cargo.toml` exists
- Contains `go ` → check `go.mod` exists
- Found → `✓ build config found`
- Not found → `⚠ build command uses <tool> but <config-file> not found`

## 6.5. Copilot Files (conditional)

Skip 6.5a–6.5c if `.github/agents/` doesn't exist — Copilot was never enabled. 6.5d has its own condition.

If it exists, check:

### 6.5a. Copilot Agents

Compare installed agents in `.github/agents/` against plugin templates in `<dx-plugin>/templates/agents/`:

For each `*.agent.md.template` in the plugin:
1. Check if `.github/agents/<name>.agent.md` exists
   - Missing → `✗ MISSING`
2. If exists, Read both files and compare content:
   - Identical → `✓ up to date`
   - Different → `⚠ stale (plugin template updated — run /dx-upgrade)`

   Ignore an `allowed-tools:` line in the installed file that the template lacks: `install-copilot-agents.sh` adds it to every agent, so it is never a difference. E.g. `diff <(grep -v '^allowed-tools:' "$installed") <(grep -v '^allowed-tools:' "$template")`.

Report count: `Copilot agents (<N> present, <M> stale, <K> missing out of <T> templates)`

### 6.5b. Stale Copilot CLI MCP workaround

Copilot CLI v1.0.12 (April 2026) closed [github/copilot-cli#2198](https://github.com/github/copilot-cli/issues/2198) — project `.mcp.json` is now auto-loaded. The previous `--additional-mcp-config` flag and global `~/.copilot/mcp-config.json` are no longer required.

Warn if the user still has either:

```bash
# Check 1: project-level Copilot MCP override file
[ -f .mcp-copilot.json ] && echo "FOUND .mcp-copilot.json"

# Check 2: --additional-mcp-config flag in shell aliases or rc files
grep -l "additional-mcp-config" ~/.zshrc ~/.bashrc ~/.bash_profile ~/.zprofile 2>/dev/null
```

Reporting:
- Neither present → `✓ Copilot CLI MCP config (using project .mcp.json — v1.0.12+ default)`
- `.mcp-copilot.json` exists → `⚠ stale workaround: .mcp-copilot.json present (no longer needed since Copilot CLI v1.0.12 — safe to delete or keep as personal override)`
- `--additional-mcp-config` in shell rc → `⚠ stale workaround: --additional-mcp-config alias in ~/.<shell>rc (Copilot CLI now reads project .mcp.json directly — alias is a no-op)`

These are **informational warnings**, not blockers. The workaround still functions; it's just unnecessary.

### 6.5c. Copilot CLI v1.0.40+ prompt-mode env vars

Skip if Copilot CLI is not installed (neither `command -v copilot` nor `gh copilot --version` succeeds).

Check for the required env vars in the user's shell profile files (`~/.zshrc`, `~/.bashrc`, `~/.bash_profile`, `~/.zprofile`):

```bash
REPOS_HOOKS=$(grep -rl "GITHUB_COPILOT_PROMPT_MODE_REPO_HOOKS" ~/.zshrc ~/.bashrc ~/.bash_profile ~/.zprofile 2>/dev/null | head -1)
WORKSPACE_MCP=$(grep -rl "GITHUB_COPILOT_PROMPT_MODE_WORKSPACE_MCP" ~/.zshrc ~/.bashrc ~/.bash_profile ~/.zprofile 2>/dev/null | head -1)
```

Also check if they are currently set in the environment:

```bash
[ "${GITHUB_COPILOT_PROMPT_MODE_REPO_HOOKS:-}" = true ] && HOOKS_ACTIVE=1 || HOOKS_ACTIVE=0
[ "${GITHUB_COPILOT_PROMPT_MODE_WORKSPACE_MCP:-}" = true ] && MCP_ACTIVE=1 || MCP_ACTIVE=0
WRONG_VALUE=$(grep -hE "^[[:space:]]*(export[[:space:]]+)?GITHUB_COPILOT_PROMPT_MODE_(REPO_HOOKS|WORKSPACE_MCP)=" ~/.zshrc ~/.bashrc ~/.bash_profile ~/.zprofile 2>/dev/null \
  | tr -d '\r' | sed -E 's/[[:space:]]+#.*$//; s/[[:space:]]*;[[:space:]]*$//; s/[[:space:]]+$//' \
  | grep -vE "=[\"']?true[\"']?$" | head -1)
```

Copilot CLI compares the value to the string `true` — `=1` (what older dx-init wrote) is the same as unset.

Reporting:
- `WRONG_VALUE` non-empty → `✗ WRONG VALUE: <line> — Copilot CLI only accepts =true; =1 is ignored. Run /dx-init to rewrite it.` Report only this row; skip the rows below.
- Both exported in current env → `✓ Copilot CLI v1.0.40+ prompt-mode env vars set (repo hooks + workspace MCP enabled)`
- Missing from current env but found in shell rc → `⚠ Copilot CLI prompt-mode env vars in shell rc but not active — restart shell or run: source ~/.zshrc`
- Missing entirely → `✗ MISSING: Copilot CLI v1.0.40+ requires GITHUB_COPILOT_PROMPT_MODE_REPO_HOOKS=true and GITHUB_COPILOT_PROMPT_MODE_WORKSPACE_MCP=true in your shell profile. Without them, `copilot -p` runs in an untrusted folder silently skip repo hooks and workspace MCP. Run /dx-init to add them.`

**`CLAUDE_PLUGIN_ROOT` for Copilot CLI** (same skip condition). Skills run `bash "${CLAUDE_PLUGIN_ROOT}/…"`; Copilot does not substitute or set it, so the shell must:

```bash
CP_DX=$(ls -d "${COPILOT_HOME:-$HOME/.copilot}"/installed-plugins/*/dx-core 2>/dev/null | head -1)
[ -n "$CP_DX" ] && [ -f "${CLAUDE_PLUGIN_ROOT:-/nonexistent}/shared/update-progress.sh" ] && ROOT_OK=1 || ROOT_OK=0
```
- `CP_DX` empty → skip (dx-core not installed in Copilot).
- `ROOT_OK=1` → `✓ CLAUDE_PLUGIN_ROOT points to the dx-core plugin`
- Also list every existing profile among `~/.zshrc`, `~/.bashrc`, `~/.bash_profile` that lacks the `CLAUDE_PLUGIN_ROOT=` line → `⚠ <file> has no CLAUDE_PLUGIN_ROOT — copilot started from a terminal using that shell won't run dx skill scripts. Run /dx-init.`
- otherwise → `✗ CLAUDE_PLUGIN_ROOT not set to the dx-core plugin — skill scripts (progress, preflight, resume) fail on Copilot CLI. Run /dx-init, or add: export CLAUDE_PLUGIN_ROOT="<CP_DX>"`

### 6.5d. Copilot repo hooks (`.github/hooks/`)

Runs whether or not `.github/agents/` exists — skip only if `.github/hooks/` does not exist. Older `/dx-init` installs wrote entries that fail on Copilot, and nothing else looks at this directory:

```bash
bash <dx-plugin>/skills/dx-doctor/scripts/repo-hooks-audit.sh .
```

Read-only (no `--fix`). One TSV row per finding: `severity  file  event  code  detail`. Exit 0 = clean, 3 = findings, 2 = a file is not valid JSON.

| code | Meaning |
|------|---------|
| `plugin-root` | Command uses `PLUGIN_ROOT` / `COPILOT_PLUGIN_ROOT` / `CLAUDE_PLUGIN_ROOT`. Copilot sets none of them for repo hooks (only `CLAUDE_PROJECT_DIR`), so it runs `bash /hooks/…` and exits 127 |
| `permission-matcher` | `matcher` holds permission-rule syntax like `Bash(git commit*)` — read as a regex against the tool name, it matches nothing |
| `exit-1` | Command writes to stderr and exits 1 — exit 1 does not block; 2 does |
| `stale-guard` | The dx branch guard differs from the current template (old matcher, `exit 1`, or no `git commit` filter on stdin — that last one blocks every shell call on main) |
| `missing-guard` / `missing-stop-guard` | `hooks.json` lacks the dx branch guard / agentStop guard |
| `duplicate` | A dx guard appears more than once |

Reporting:
- Exit 0 → `✓ .github/hooks (self-contained, current)`
- Each row whose detail starts with `dx:` → `✗` (error) or `⚠` (warn) with the detail, remediation `run /dx-upgrade` — these are entries dx-init wrote
- Any other row → same symbol, remediation `manual — not a dx entry, dx-upgrade will not change it`
- Exit 2 → `✗ <file> is not valid JSON` (manual)

## 6.6. Playwright tool names (server owner)

The `playwright` MCP server ships with **dx-core** (it used to ship with dx-aem), so its tools are `mcp__plugin_dx-core_playwright__*`. Permission allowlists and Copilot agents written before the move still name the dx-aem prefix and match nothing. Check:

```bash
bash <dx-plugin>/skills/dx-doctor/scripts/playwright-owner-audit.sh .
```

Read-only (no `--fix`). It looks in `.claude/settings.json`, `.claude/settings.local.json` and `.github/agents/*.agent.md`, and prints `file<TAB>count` per file that still has the old owner. Exit 0 = clean, 3 = old names found.

Reporting:
- Exit 0 → `✓ Playwright tool names use dx-core`
- Each row → `⚠ <file>: <count> Playwright tool name(s) still under dx-aem` — remediation `run /dx-upgrade`

The Chromium the server drives is a separate download this step does not check. If a browser skill failed with a missing-executable error, remind: `npx playwright install chromium` (one-time, idempotent).

## 7. AEM Plugin (conditional)

Skip if aem plugin not configured or not in scope.

Find the aem plugin directory:
```
Glob: "**/skills/aem-init/SKILL.md"
```
Navigate up 3 levels to get the aem plugin root.

### 7a. Config Keys

Check these keys exist in the `aem:` section:
- `aem.component-path` → `✓` or `✗ MISSING`
- `aem.author-url` → `✓` or `✗ MISSING`

### 7b. AEM Rule Files

Check existence and staleness of AEM rules in `.claude/rules/`. Compare each against `<aem-plugin>/templates/rules/*.template`:

| Installed | Template |
|-----------|----------|
| `.claude/rules/be-components.md` | `be-components.md.template` |
| `.claude/rules/be-sling-models.md` | `be-sling-models.md.template` |
| `.claude/rules/be-testing.md` | `be-testing.md.template` |
| `.claude/rules/fe-clientlibs.md` | `fe-clientlibs.md.template` |
| `.claude/rules/fe-javascript.md` | `fe-javascript.md.template` |
| `.claude/rules/fe-styles.md` | `fe-styles.md.template` |
| `.claude/rules/naming.md` | `naming.md.template` |
| `.claude/rules/accessibility.md` | `accessibility.md.template` |

For each: missing → `✗ MISSING`, content matches → `✓ up to date`, differs → `⚠ stale`.

**Note:** Some rules may have been intentionally deleted by dx-init step 8a (project type filtering). If `.ai/config.yaml` has `project.type: aem-frontend`, expect `be-*.md` files to be absent — report as `— filtered (aem-frontend)` not as missing.

### 7c. AEM Sections in Shared Rules

Read `.ai/rules/pr-review.md` and `.ai/rules/pr-answer.md`. Check each contains an AEM-related section (grep for `## AEM` or `## Sling`):
- Found → `✓ AEM sections present`
- Not found → `⚠ AEM sections missing from <file> (run /aem-init — its step 7 re-appends them; or restore a project-specific version from git history)`. Older `/dx-sync` runs overwrote these files with the plain dx template and dropped the sections.

### 7d. Delegation

Print: `→ For component, OSGi, dispatcher, and instance checks, run /aem-doctor`

### 7e. Config Migration Status

Check for legacy config patterns that need migration:

- `aem.repos` section exists in config → `⚠ MIGRATE: aem.repos should be merged into top-level repos:. Run /dx-upgrade or /dx-sync`
- `aem.current-repo` field exists → `⚠ MIGRATE: aem.current-repo is deprecated. Run /dx-upgrade or /dx-sync`
- Top-level `repos:` entries exist but any entry lacks a `path` field → `⚠ repos entries missing path field. Run /dx-upgrade`

## 8. Project Seed Data (conditional)

Skip if `.ai/project/` directory does not exist or not in scope.

### 8a. Seed Data Inventory

Check which seed data files exist in `.ai/project/` and report line counts:

| File | Purpose | Expected |
|------|---------|----------|
| `project.yaml` | Repos, brands, markets, platforms | yes |
| `file-patterns.yaml` | Source file path patterns | yes |
| `content-paths.yaml` | AEM content tree, language defaults | optional |
| `component-index-project.md` | Enriched component catalog | yes |
| `architecture.md` | Rendering pipelines, patterns | yes |
| `features.md` | Domain feature documentation | yes |
| `component-index.md` | Local repo component scan | generated by /aem-init |

For each: exists → `✓ present (<N> lines)`, missing (expected) → `✗ MISSING`, missing (optional) → `⚠ not present (optional)`

### 8b. YAML Validation

For each `.yaml` file in `.ai/project/`:
1. Read the file
2. Check for valid YAML syntax (balanced indentation, no duplicate keys visible, no bare tabs)
3. For `project.yaml`: verify `platforms[].id` values are referenced by at least one entry in `repos[]` or `brands[].markets[]`
4. Report: `✓ valid` or `⚠ syntax issues: <details>`

### 8c. AEM Rule Files (from aem plugin templates)

Check existence and staleness in `.claude/rules/`. Compare against `<aem-plugin>/templates/rules/`:

| Installed | Template |
|-----------|----------|
| `.claude/rules/audit.md` | `audit.md.template` |

## 9. Automation Plugin (conditional)

Skip if automation plugin not configured or not in scope.

### 9a. Infrastructure Config

- `.ai/automation/infra.json` exists → `✓` or `✗ MISSING`
- If exists, read it and check:
  - `automationProfile` value → report: `Profile: <value>`. If value is `consumer`, `pr-only`, or `pr-delegation` (legacy): `⚠ Legacy profile — re-run /auto-init to migrate to per-project model.` If field absent: `Profile: per-project (legacy — no profile field)`.
  - `{{` placeholder remnants — report all unresolved `{{...}}` placeholders as `⚠ unresolved`.

### 9b. Supporting Files

- `.ai/automation/repos.json` exists and is valid JSON → `✓` or `✗`
- `.ai/automation/policy/pipeline-policy.yaml` exists → `✓` or `✗`

### 9c. File Checks

Check files based on which agents are enabled (not `disabled: true`) in infra.json:
- If any Lambda-based agents enabled (DoD, QA, DevAgent, DOCAgent, Estimation, PR Answer): expect Lambda handlers in `.ai/automation/lambda/` → report missing as `✗`.
- Always expect pipeline YAMLs for all enabled agents → report missing as `✗`.
- Legacy consumer installs will be missing Lambda files → the profile warning in 9a alerts user to re-run `/auto-init`.

### 9d. Delegation

Print: `→ For pipeline, Lambda, and env var checks, run /auto-doctor`

## 10. Print Results

Use this exact format with status indicators:

- `✓` — check passed
- `⚠` — warning (works but attention needed)
- `✗` — error (broken or missing)
- `—` — skipped (not applicable)

```
=== dx Project Doctor ===

Plugins detected: dx, aem, seed-data

dx Core Files                                      Status
─────────────────────────────────────────────────────────
.ai/config.yaml                                    ✓ valid (6 required keys)
  project.name                                     ✓ present
  scm.provider                                     ✓ present
  ...
.ai/project.yaml (deprecated)                      ✓ not present
.ai/README.md                                      ✓ present
agent.index.md                                     ✓ present
.ai/me.md                                          ⚠ missing (optional)
.ai/lib/audit.sh                                   ✓ up to date
.ai/lib/dx-common.sh                               ✓ up to date
.ai/lib/pre-review-checks.sh                       ✓ up to date
.ai/lib/plan-metadata.sh                           ✓ up to date
.ai/lib/gather-context.sh                          ✓ up to date
.ai/lib/ensure-feature-branch.sh                   ✓ up to date
.ai/lib/queue-pipeline.sh                          ✓ up to date
.claude/hooks/stop-guard.sh                        ⚠ STALE
  Plugin version updated — run /dx-upgrade
Docs (8 templates)                                 ✓ 8 present, 0 stale
Output templates (11 templates)                    ✓ 11 present, 0 stale

dx Rule Files                                      Status
─────────────────────────────────────────────────────────
.ai/rules/pr-review.md                             ✓ up to date
.ai/rules/pr-answer.md                             ⚠ stale
  Template updated — run /dx-upgrade
.ai/rules/pragmatism.md                            ✓ up to date
.ai/rules/plan-format.md                           ✓ up to date
.ai/rules/task-progress.md                         ✓ up to date
.claude/rules/reuse-first.md                       ✓ up to date

Rules & Seed Data Freshness (90 days / 200 commits) Status
─────────────────────────────────────────────────────────
Fresh                                              ✓ 9 files fresh
.ai/project/architecture.md                        ⚠ stale (214 days, 512 code commits since)
  Review against current code, or run /dx-scan to regenerate

MCP Configuration                                  Status
─────────────────────────────────────────────────────────
.mcp.json                                          ✓ ADO MCP configured

Settings                                           Status
─────────────────────────────────────────────────────────
.claude/settings.json                              ✓ attribution configured

.gitignore Coverage                                Status
─────────────────────────────────────────────────────────
.ai/specs/                                         ✓ tracked
.ai/specs/**/images/                               ✓ in .gitignore
.ai/run-context/                                   ⚠ NOT in .gitignore
.ai/run-results/                                   ✓ in .gitignore
.ai/research/                                      ✓ in .gitignore
.ai/playwright/                                    ✓ in .gitignore

References                                         Status
─────────────────────────────────────────────────────────
Base branch (develop)                              ✓ exists
Build tool (mvn)                                   ✓ pom.xml found

Copilot Files                                      Status
─────────────────────────────────────────────────────────
Copilot agents (14 templates)                      ✓ 14 present, 0 stale
Copilot skills (31 templates)                      ✓ 31 present, 0 stale
Shared files (7 files)                             ✓ 7 present, 0 stale
.github/hooks                                      ✗ 3 dx entries broken on Copilot
  SessionStart session-start.sh: plugin root unset for repo hooks (exit 127) — run /dx-upgrade

Playwright tool names                              Status
─────────────────────────────────────────────────────────
.claude/settings.json                              ⚠ 2 tool name(s) still under dx-aem — run /dx-upgrade

AEM Plugin                                         Status
─────────────────────────────────────────────────────────
aem: config section                                ✓ valid
  aem.component-path                               ✓ present
  aem.author-url                                   ✓ present
AEM rules (8 files)                                ✓ all present
  be-components.md                                 ⚠ stale
AEM sections in shared rules                       ✓ present
→ For component/OSGi/dispatcher/instance checks, run /aem-doctor

Project Seed Data                                  Status
─────────────────────────────────────────────────────────
.ai/project/                                       ✓ 6 files present
  project.yaml                                     ✓ present (277 lines), valid
  file-patterns.yaml                               ✓ present (119 lines), valid
  content-paths.yaml                               ✓ present (58 lines), valid
  component-index-project.md                       ✓ present (478 lines)
  architecture.md                                  ✓ present (100 lines)
  features.md                                      ✓ present (112 lines)
AEM rules                                          ✓ all present

Automation Plugin                                  Status
─────────────────────────────────────────────────────────
.ai/automation/infra.json                          ✓ valid
  Profile                                          consumer
  Relevant placeholders                            ⚠ 3 unresolved
    {{PR_REVIEW_PIPELINE_ID}}
    {{PR_ANSWER_PIPELINE_ID}}
    {{EVAL_PIPELINE_ID}}
  Hub-only placeholders                            ℹ 8 ignored (hub-only)
.ai/automation/repos.json                          ✓ valid JSON
.ai/automation/policy/pipeline-policy.yaml          ✓ present
→ For pipeline/Lambda/env checks, run /auto-doctor

Summary: 25 passed, 4 warnings, 0 errors
→ Run /dx-upgrade to fix 4 stale/missing items
```

For each warning/error, include a one-line remediation below the status.

### 10b. JSON Output (`--json`)

Instead of the table, print exactly one JSON object and nothing else:

```json
{
  "schema": 1,
  "generated_at": "<UTC ISO 8601>",
  "dx_version": "<version from ${CLAUDE_PLUGIN_ROOT}/.claude-plugin/plugin.json, or null>",
  "config_version": "<dx.version from .ai/config.yaml, or null>",
  "plugins": ["dx", "aem", "seed-data", "auto"],
  "checks": [
    { "section": "dx Core Files", "item": ".ai/lib/dx-common.sh", "status": "ok", "detail": "up to date", "fix": null },
    { "section": "dx Rule Files", "item": ".ai/rules/pr-answer.md", "status": "warn", "detail": "stale", "fix": "/dx-upgrade" }
  ],
  "summary": { "passed": 25, "warnings": 4, "errors": 0, "skipped": 2 }
}
```

- One `checks` entry per row of the table in step 10, same `section` and `item` text; `status` maps `✓` → `ok`, `⚠` → `warn`, `✗` → `error`, `—` → `skip` (`ℹ` lines are `ok`).
- `detail` is the short status text from the row; `fix` is the remediation command or one line, `null` when none.
- `plugins` lists only the plugins detected and checked. Values are paths, versions and counts only — never file contents, secrets or env values (step 4a reports set / not set).
- A fatal stop (no `.ai/config.yaml`) prints `{"schema": 1, "fatal": ".ai/config.yaml not found", "fix": "/dx-init"}`.

## Examples

### Check everything
```
/dx-doctor
```
Detects installed plugins (dx, aem, seed-data, auto), runs all checks, prints status report with pass/warn/error counts.

### Check specific plugin
```
/dx-doctor aem
```
Only checks AEM plugin files — config keys, rule files, AEM sections in shared rules.

### After upgrade
```
/dx-doctor
```
Compares installed files against plugin templates. Reports stale files that need updating via `/dx-upgrade`.

## Troubleshooting

### "FATAL: .ai/config.yaml not found"
**Cause:** Project hasn't been initialized.
**Fix:** Run `/dx-init` to set up the project.

### Many "STALE" warnings after plugin upgrade
**Cause:** Plugin templates have been updated but consumer project files haven't been refreshed.
**Fix:** Run `/dx-upgrade` to update stale files automatically.

### Plugin directory not found
**Cause:** Plugin isn't installed or was installed to a different path.
**Fix:** Check that plugins are installed via `/plugin install`. The skill locates plugins by searching for their skill files.

## Error Handling

- If a plugin directory cannot be found (Glob returns nothing), skip file comparison for that plugin: `⚠ <plugin> plugin directory not found. Cannot compare file versions. Checking existence only.`
- Never fail silently — always report what was skipped and why
- If `.gitignore` doesn't exist, report it but don't treat it as fatal

## Rules

- **Read-only** — never modify, fix, or create anything
- **Config-driven** — read all paths from `.ai/config.yaml`, never hardcode
- **Graceful degradation** — skip checks when plugin is not configured or plugin dir not found
- **Actionable output** — every warning/error suggests a specific fix command
- **Efficient** — check file existence first, then content comparisons; no external service calls
- **Delegate deep checks** — do not duplicate aem-doctor or auto-doctor logic; point to them
- **Compare by content** — Read both files and compare; report "up to date" or "stale"
- **Never expose secrets** — never print credentials, tokens, or full MCP args
