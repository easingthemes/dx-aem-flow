# dx-core — Development Workflow Plugin for Claude Code

A comprehensive development workflow plugin for Azure DevOps and Jira projects. Covers the entire lifecycle: requirements gathering, implementation planning, step-by-step execution with testing and review, code review, bug fixes, and PR management. Works with any tech stack — pair with the [aem](https://github.com/yourorg/claude-aem) plugin for AEM projects.

## Installation

```bash
/plugin marketplace add easingthemes/dx-aem-flow
/plugin install dx-core@dx-aem-flow
```

## Quick Start

```bash
/dx-init                    # One-time project setup — generates .ai/config.yaml
/dx-req 2416553             # Fetch work item (ADO/Jira), distill requirements, research codebase
/dx-plan                    # Generate step-by-step implementation plan
/dx-step-all                # Execute all steps autonomously (test + review + commit loop)
/dx-step-build                   # Build & deploy, auto-fix errors
/dx-step-verify             # 6-phase verification before shipping
/dx-pr                      # Create pull request
```

## Skills

### Estimation

| Skill | Description |
|-------|-------------|
| `/dx-estimate` | Analyze work item (ADO/Jira) and produce structured estimation — hours/SP, implementation plan, open questions |

### Requirements

| Skill | Description |
|-------|-------------|
| `/dx-req` | Full requirements pipeline — fetch, validate DoR, distill, research, share (5 phases) |
| `/dx-req-tasks` | Create child Task work items with hour estimates |
| `/dx-req-dod` | Check Definition of Done compliance and auto-fix gaps — reviews PR, tasks, docs |
| `/dx-req-import` | Validate external (non-ADO) requirements document |

### Planning

| Skill | Description |
|-------|-------------|
| `/dx-plan` | Generate implementation plan with status-tracked steps |
| `/dx-plan-validate` | Verify plan covers all requirements, no extras |
| `/dx-plan-resolve` | Fix risks flagged by validation |

### Execution

| Skill | Description |
|-------|-------------|
| `/dx-step-all` | Execute all plan steps (step → test → review → commit loop) |
| `/dx-step` | Execute next pending step — implement, test, review, and commit |
| `/dx-step-fix` | Diagnose and fix a blocked step — direct fix or corrective steps |
| `/dx-step-build` | Build & deploy to local environment, auto-fix errors |

### Build & Ship

| Skill | Description |
|-------|-------------|
| `/dx-step-verify` | 6-phase verification with auto-fix (compile, lint, test, secrets, architecture, review) |
| `/dx-pr` | Create pull request via ADO MCP |

### PR Review

| Skill | Description |
|-------|-------------|
| `/dx-pr-review` | Review a single PR — analyze code, post comments, propose fixes |
| `/dx-pr-review-all` | Batch-review multiple open PRs |
| `/dx-pr-answer` | Answer open PR comments with codebase context, apply agree-will-fix changes |

### Bug Fix

| Skill | Description |
|-------|-------------|
| `/dx-bug-all` | Full bug workflow: triage → verify → fix |
| `/dx-bug-triage` | Fetch bug, find affected component, save triage |
| `/dx-bug-verify` | Reproduce bug via Playwright |
| `/dx-bug-fix` | Generate and execute fix plan |

### Recon

| Skill | Description |
|-------|-------------|
| `/dx-init` | Configure project — generates .ai/config.yaml, README, rule templates |
| `/dx-ticket-analyze` | Research ADO ticket, find all relevant source files |
| `/dx-help` | Answer architecture questions from local docs |
| `/dx-pr-commit` | Commit with ADO work item linking, optional PR creation |

### Agent Roles

| Skill | Description |
|-------|-------------|
| `/dx-agent-all` | Full pipeline: requirements → development with checkpoints |

### Documentation

| Skill | Description |
|-------|-------------|
| `/dx-post-merge` | After merge + QA deploy: AEM demo page (dx-aem) → wiki page → QA handoff comment |
| `/dx-doc-gen` | Story wiki page — what changed, screenshots, QA URLs, how to test, demo script; retro mode for stories done without dx |
| `/dx-qa-handoff` | `[QAHandoff]` comment linking PR, wiki, QA pages and screenshots |

### Utility

| Skill | Description |
|-------|-------------|
| `/dx-adapt` | Adapt project config after plugin updates — regenerate templates, filter rules |
| `/dx-doctor` | Check health of all dx workflow files — config, rules, scripts, seed data, MCP, settings |
| `/dx-upgrade` | Fix all issues found by dx-doctor — updates stale files, installs missing files |
| `/dx-eject` | Eject all plugin assets into local repo — skills, agents, rules, templates. Works without plugins after. |

## Agents

| Agent | Model | Purpose |
|-------|-------|---------|
| `dx-code-reviewer` | Opus | Deep code review with confidence-based filtering (≥80) |
| `dx-pr-reviewer` | Sonnet | PR diff analysis, structured findings with severity |
| `dx-file-resolver` | Haiku | Source file lookup across repos via ADO MCP |
| `dx-doc-searcher` | Haiku | Local documentation index search |
| `dx-figma-styles` | Haiku | CSS/SCSS convention discovery for prototype generation |
| `dx-figma-markup` | Haiku | HTML/accessibility convention discovery for prototype generation |

Model tiering is also applied at the skill level via `model:` frontmatter (e.g., Opus for dx-plan, dx-step-verify, dx-pr-review; Haiku for dx-ticket-analyze, dx-help).

## MCP Servers

Bundled in the plugin's `.mcp.json`, available without project config:

- **Playwright MCP** (`@playwright/mcp`) — headless browser for bug reproduction, prototype and visual verification, SimpleAgent before/after screenshots. Tools: `mcp__plugin_dx-core_playwright__*`. Needs Chromium once — `/dx-init` installs it (see [Playwright's browser install](https://playwright.dev/docs/browsers#install-browsers)).
  Loads `data/lib/playwright-basic-auth.cjs` from this plugin (`--init-page ${CLAUDE_PLUGIN_ROOT}/…`), which applies `BASIC_AUTH_SITES`. Claude Code fills in `CLAUDE_PLUGIN_ROOT` itself; Copilot CLI needs it exported in the shell (`/dx-init` sets it up).
  **Known cost:** the server starts with every dx-core session, browser work or not — `npx @playwright/mcp` adds startup time, and the first run fetches the package from npm. To skip it in a project that never uses a browser, disable the server in `/mcp`.
- **axe MCP** — accessibility testing (`/dx-axe`).
- **Figma MCP** — design extraction (local Figma desktop server).

ADO and Atlassian MCP are configured per project by `/dx-init`.

## Configuration

`/dx-init` generates `.ai/config.yaml` in your project root:

```yaml
project:
  name: "My Project"
  prefix: "myproject"

scm:
  provider: ado
  org: https://myorg.visualstudio.com/
  project: "My Project"
  repo-id: "uuid"
  base-branch: develop

build:
  command: "mvn clean install -PautoInstallPackage"
  test: "mvn test"
  lint-js: "npm run lint:js"
  lint-css: "npm run lint:css"
```

## Customization

### Config overrides

Add an `overrides:` section to `.ai/config.yaml` for simple tweaks:

```yaml
overrides:
  pr-review:
    tone: "direct, no praise"
    severity-threshold: 80
  pr-answer:
    persona: "senior developer, brief responses"
```

### Shared rules

`/dx-init` installs shared rules to `.ai/rules/`. Edit these to customize behavior for both local dx skills and automation agents:

| File | What it controls |
|------|-----------------|
| `.ai/rules/pr-review.md` | PR review criteria and comment format |
| `.ai/rules/pr-answer.md` | PR answer tone and response categories |
| `.ai/rules/pragmatism.md` | Pragmatism filter for plans and questions |
| `.ai/rules/plan-format.md` | Implementation plan template |

Precedence: `.ai/rules/<topic>.md` > `config.yaml overrides` > plugin defaults.

### Skill shadowing

Create a skill with the same name in your project's `.claude/skills/` to override any plugin skill entirely.

## AEM Projects

Pair with the [aem](https://github.com/yourorg/claude-aem) plugin for AEM-specific tools (component verification, dialog inspection, QA automation).

## License

MIT
