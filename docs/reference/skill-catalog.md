# Skill Catalog

## Primary Skills — Start Here

These 7 skills cover 90% of use cases. Each is a coordinator that handles its phase end-to-end.

| Skill | Invocation | What It Does | When to Use |
|-------|-----------|-------------|-------------|
| dx-req | `/dx-req <id>` | Fetch ticket, validate readiness, distill requirements, research codebase | Starting any story or feature |
| dx-plan | `/dx-plan` | Generate implementation plan with step tracking | After requirements, before coding |
| dx-step-all | `/dx-step-all` | Execute all plan steps with auto-fix on failure | Hands-free implementation |
| dx-pr | `/dx-pr` | Commit, push, create PR linked to ticket | Code is done, ready to submit |
| dx-agent-all | `/dx-agent-all <id>` | Full pipeline: requirements through PR in one command | Simple stories, hands-free delivery |
| dx-figma-all | `/dx-figma-all [url]` | Extract design, generate prototype, verify visually | Figma design-to-code |
| dx-bug-all | `/dx-bug-all <id>` | Triage, fix, verify, PR — full bug lifecycle | Bug reports |

### Partial Flow — Jump In Anywhere

Each skill reads from local spec files (`.ai/specs/<id>-<slug>/`), not from the previous skill's session:

- **Already have requirements?** Skip to `/dx-plan`
- **Already have a plan?** Skip to `/dx-step-all`
- **Coded manually?** Run `/dx-step-verify` then `/dx-pr`
- **Just need a PR?** Run `/dx-pr` directly

---

## All Skills — Full Catalog

## dx-core plugin

### Estimation — 1 skill

| Skill | Invocation | Argument | Description | Output |
|-------|-----------|----------|-------------|--------|
| dx-estimate | `/dx-estimate` | `<work-item-id or URL>` | Analyze ADO/Jira User Story and produce structured estimation — hours/SP, implementation plan, AEM pages, open questions. Posts as ADO/Jira comment. One work item per run. | ADO/Jira comment |

### Requirements + DoR — 5 skills

| Skill | Invocation | Argument | Description | Output |
|-------|-----------|----------|-------------|--------|
| dx-dor | `/dx-dor` | `<work-item-id(s)>` | Validate Definition of Ready — fetch wiki checklist, evaluate story, post ADO comment. Batch mode: space-separated IDs for parallel validation. Supports `mandatory` tag for hard-gate checks. | `dor-report.md` + ADO comment |
| dx-req | `/dx-req` | `<work-item-id>` | Full requirements pipeline — fetch ticket, validate DoR (delegates to `/dx-dor`), distill requirements, research codebase, share summary (5 phases). Detects cross-repo scope when `repos:` exists in config and scopes research accordingly. Includes reference docs for each phase. Research stays on the local tree and configured MCP; no live page fetches. | All spec files + ADO comments |
| dx-req-tasks | `/dx-req-tasks` | `<work-item-id> [close]` | Create child Task work items with hour estimates. `close` arg: moves Remaining→Completed, zeros remaining, closes tasks | ADO/Jira tasks |
| dx-req-dod | `/dx-req-dod` | `<work-item-id>` | Check Definition of Done and auto-fix gaps — validates deliverables, auto-fixes what's possible, creates tasks for the rest | `dod.md` + fixes |
| dx-req-import | `/dx-req-import` | `<path-to-file>` | Validate external (non-ADO) requirements document | `explain.md` |

### Figma (`dx-figma-*`) — 4 skills

| Skill | Invocation | Argument | Description | Output |
|-------|-----------|----------|-------------|--------|
| dx-figma-all | `/dx-figma-all` | `[ADO ID] [Figma URL]` — both optional, any order | Run the full Figma workflow: extract → prototype → verify. Coordinator skill. | All outputs from the 3 skills below |
| dx-figma-extract | `/dx-figma-extract` | `[ADO ID] [Figma URL]` — both optional, any order | Extract design context, tokens, screenshots from Figma URL. Screenshot layer analysis (design quality), relevance check. | `figma-extract.md`, `prototype/figma-reference.png`, `prototype/.figma-asset-manifest.json` |
| dx-figma-prototype | `/dx-figma-prototype` | `<work-item-id>` (optional) | Research project conventions (2 parallel agents) + generate high-fidelity standalone HTML/CSS prototype | `figma-conventions.md`, `prototype/index.html`, `prototype/styles.css` |
| dx-figma-verify | `/dx-figma-verify` | `<work-item-id>` (optional) | Visually verify prototype against Figma reference screenshot. Compares, fixes gaps (max 2 rounds). | `figma-gaps.md`, `prototype/prototype-screenshot.png` |

### Planning (`dx-plan-*`, `dx-prep`) — 5 skills

| Skill | Invocation | Argument | Description | Output |
|-------|-----------|----------|-------------|--------|
| dx-plan | `/dx-plan` | `<work-item-id>` (optional) | Generate step-by-step implementation plan with status tracking. Tags steps with repo markers (e.g., `[repo: ui]`) when the plan spans multiple repos. Reads cross-ticket patterns from `.ai/graph/nodes/patterns/`. Optionally invokes `superpowers:brainstorming` for design exploration before planning. | `implement.md` |
| dx-plan-validate | `/dx-plan-validate` | `<work-item-id>` (optional) | Verify plan covers all requirements, no extras, dependencies correct | Warnings/OK |
| dx-plan-resolve | `/dx-plan-resolve` | `<work-item-id>` (optional) | Research and fix risks flagged by validation | Updated `implement.md` |
| dx-prep | `/dx-prep` | `<work-item-id>` `[autonomous]` `[--force]` | Architect prep / hand-off: runs dx-req + dx-plan (+ validate), writes `docs/plan-wiki.md` and publishes it as a child page (`dx-prep.wiki-page-title`, default **Development Plan**) under the story's existing doc page — found whatever its name format, also in earlier sprints — edits the `[DevPlan]` comment with wiki link + prepared phases + next command, commits and pushes the spec dir. `/dx-agent-all` later skips the prepared phases. Prep and research stay off live pages. | `docs/plan-wiki.md`, `.plan-wiki-url`, wiki page, `[DevPlan]` |
| dx-pattern-extract | `/dx-pattern-extract` | `[--dry-run]` (optional) | Scan completed specs for recurring decisions/approaches. Promotes patterns appearing in 3+ tickets to `.ai/graph/nodes/patterns/` for cross-ticket knowledge reuse. | Pattern YAML files |

### Execution (`dx-step-*`) — 5 skills

| Skill | Invocation | Argument | Description | Output |
|-------|-----------|----------|-------------|--------|
| dx-step-all | `/dx-step-all` | `<work-item-id>` (optional) | Execute all plan steps autonomously (step → fix loop). Loads fix memory, logs fix patterns, promotes proven fixes to `.claude/rules/`. | All steps done |
| dx-step | `/dx-step` | `<work-item-id>` (optional) | Execute next pending step — implement, test, review, and commit in one pass. Uses `model: sonnet` frontmatter. Optionally invokes `superpowers:test-driven-development` for TDD discipline. | Code changes + commit |
| dx-step-fix | `/dx-step-fix` | `<work-item-id>` (optional) | Diagnose and fix a blocked step — direct fix, corrective steps, or revert. Includes heal-loop for persistent failures. Uses `model: sonnet` frontmatter. Optionally invokes `superpowers:systematic-debugging` for structured diagnosis. | Fix applied |
| dx-step-build | `/dx-step-build` | none | Build and deploy using config build command, auto-fix errors iteratively | Build pass/fail |
| dx-step-verify | `/dx-step-verify` | `<work-item-id>` (optional) | 6-phase verification: compile, lint, test, secret scan, architecture, code review (max 3 fix cycles). Uses `model: opus` frontmatter. Optionally invokes `superpowers:verification-before-completion` for evidence-based verification. | Verdict |

### Pull Request (`dx-pr-*`) — 7 skills

| Skill | Invocation | Argument | Description | Output |
|-------|-----------|----------|-------------|--------|
| dx-pr | `/dx-pr` | `<work-item-id>` (optional) | Create pull request via ADO MCP, generate description from share-plan.md. Optionally invokes `superpowers:finishing-a-development-branch` for branch readiness. | PR URL |
| dx-pr-commit | `/dx-pr-commit` | `[pr]` | Commit changes with ADO work item linking; add `pr` to also create a PR | Git commit [+ PR] |
| dx-pr-review | `/dx-pr-review` | `<PR-id or URL>` | Review a single PR — analyze diff, post findings, propose fix patches + vote. Checks cross-repo field impact for dialog changes when `repos:` is in config. Includes reference doc for posting findings. Uses `model: opus` frontmatter. | Findings file + ADO comments |
| dx-pr-review-all | `/dx-pr-review-all` | none | Batch-review multiple open PRs assigned to you | Multiple reviews |
| dx-pr-answer | `/dx-pr-answer` | `<PR-id or URL>` (optional) | Answer open PR comments with codebase context, detect proposed patches, apply agree-will-fix code changes. Includes reference doc for applying fixes. Writes `.ai/run-results/dx-pr-answer-<id>.json`. | ADO replies + code fixes |
| dx-pr-review-report | `/dx-pr-review-report` | `<PR-id or URL>` | Generate categorized report from PR review — groups by category, tracks patch resolution, posts to wiki. Uses report template from `assets/report-template.md`. | Report + wiki page |
| dx-pr-reviews-report | `/dx-pr-reviews-report` | `[--any] [PR URL | Repo URL | count] [count]` | Batch-generate review reports. Default: PRs where you are reviewer (excl. own), parallel agents. `--any`: all PRs with threads, sequential with selection. Helper script: `scripts/check-existing-reports.sh`. | Multiple reports + wiki |

### Bug Fix (`dx-bug-*`) — 4 skills

| Skill | Invocation | Argument | Description | Output |
|-------|-----------|----------|-------------|--------|
| dx-bug-all | `/dx-bug-all` | `<bug-id> [autonomous]` | Full bug workflow: triage → verify → fix. `autonomous` runs it locally without stops. Logs bug patterns, detects component hotspots. | Bug fixed + `.ai/run-results/dx-bug-all-<id>.json` |
| dx-bug-triage | `/dx-bug-triage` | `<bug-id>` | Fetch bug from ADO/Jira, find affected component, save triage | `raw-bug.md`, `triage.md` |
| dx-bug-verify | `/dx-bug-verify` | `<bug-id> [before\|after\|qa]` | Reproduce bug via Playwright. `before`: confirm bug exists. `after`: verify fix locally. `qa`: verify fix on QA post-merge. | `verification.md` / `-local.md` / `-qa.md` |
| dx-bug-fix | `/dx-bug-fix` | `<bug-id>` (optional) | Generate fix plan from triage, execute, create PR | `implement.md` + PR |

### Agent Roles (`dx-agent-*`) — 1 skill

| Skill | Invocation | Argument | Description | Output |
|-------|-----------|----------|-------------|--------|
| dx-agent-all | `/dx-agent-all` | `<work-item-id>` | Full pipeline: requirements → plan → develop → review → PR with checkpoints. Optionally invokes `superpowers:executing-plans` for execution discipline. | End-to-end delivery |

### Documentation + Post-merge — 3 skills

| Skill | Invocation | Argument | Description | Output |
|-------|-----------|----------|-------------|--------|
| dx-post-merge | `/dx-post-merge` | `<work-item-id> [--skip demo\|docs\|handoff]` | After merge + QA deploy: runs `/aem-demo-page` (AEM projects) → `/dx-doc-gen` → `/dx-qa-handoff`. Stops if the change is not on QA yet. Coordinator skill. | `post-merge-progress.md` + outputs below |
| dx-doc-gen | `/dx-doc-gen` | `<work-item-id>` | Story wiki page as demo walkthrough: Summary, Design Reference, What Changed and Why, QA URLs, Authoring (fields + dialog screenshot), Frontend Preview, How to test, Demo script. Reads `demo/demo-page.md`; screenshots are work-item attachment URLs. Retro mode (no spec files): reads the story and its completed PRs. Reuses the story's existing wiki page and merges into hand-written content. | `docs/wiki-page.md`, `.wiki-url` |
| dx-qa-handoff | `/dx-qa-handoff` | `<work-item-id>` | Post the `[QAHandoff]` comment: PR, wiki link, QA pages, screenshot links, what changed. No AEM access; later runs post a short update. | `qa-handoff.md` |

### Decision Support — 1 skill

| Skill | Invocation | Argument | Description | Output |
|-------|-----------|----------|-------------|--------|
| dx-council | `/dx-council` | `<question or 'the plan' / 'the implementation'>` | Run a decision through an LLM Council — 3 advisors (Critic, Architect, Operator) analyze independently, peer-review anonymously, chairman synthesizes verdict. Context shortcuts: `council the plan`, `council the implementation`. Adapted from Karpathy's LLM Council. | `council-transcript.md` |

### Quality & Hardening — 5 skills

| Skill | Invocation | Argument | Description | Output |
|-------|-----------|----------|-------------|--------|
| dx-axe | `/dx-axe` | `<URL> [--fix] [--standard wcag2aa\|wcag21aa]` | Accessibility testing using axe MCP Server — analyze violations, get remediation guidance, apply fixes, verify. Requires Docker + Axe DevTools API key. | Violation report, fixes |
| dx-security | `/dx-security` | `[changes\|full]` | Security hardening audit — OWASP Top 10 prevention, secrets scan, dependency audit, input validation, auth review. Three-tier boundary system (Always/Ask/Never). Uses `model: opus`. | Security audit report |
| dx-simple | `/dx-simple` | `<work-item-id>` | Apply a small AEM change (a11y label, color token, spacing, copy, css-class, icon) by splitting work into authoring (AEM MCP JCR writes) and code (file edits → PR) paths. Story SHOULD include a `\`\`\`simple` fenced block — only `page-url` is required; `element`, `what`, `why` (plus optional `brand`/`platform`/`scope`/`activate`) are inferred from the story prose if omitted. Enforces 9 confidence gates and ≤5 files / ≤50 lines / ≤10 JCR writes. Reuses `aem-file-resolver`, `aem-inspector`, `aem-page-finder`, `dx-pr-reviewer` agents. Uses `model: sonnet`. Also runs autonomously as SimpleAgent (dx-automation), triggered by a `@kai-simple` comment via an Azure-native Service Hook — no Lambda. **Resumable recovery (TODO #141):** Phase 0 discovers the ticket's branch (anchored id match) and dispatches on committed `resume-state.json`; every phase/gate checkpoints state to the branch; blocked/crashed runs resume when a human replies `@kai-simple` (config token `dx-simple.recovery.*`). Requires `.ai/specs/` tracked in git. | `.ai/specs/<id>-simple/report.md` + ADO comment + PR (if code path) |
| dx-simplify | `/dx-simplify` | `[file path or directory]` | Code simplification — reduce complexity while maintaining behavioral equivalence. Chesterton's Fence (understand before changing), Rule of 500, dead code removal. Uses `model: opus`. | Simplification report |

### Sync — 1 skill

| Skill | Invocation | Argument | Description | Output |
|-------|-----------|----------|-------------|--------|
| dx-sync | `/dx-sync` | `[--dry-run] [--parallel] [repo1 repo2 ...]` | Sync plugin updates to consumer repos — runs sync-consumers.sh with selected repos and options | Sync report |

### Utility — 8 skills

| Skill | Invocation | Argument | Description | Output |
|-------|-----------|----------|-------------|--------|
| dx-init | `/dx-init` | none (interactive) | Configure project — detect environment, generate .ai/config.yaml, README, rule templates | `.ai/` directory |
| dx-adapt | `/dx-adapt` | `[aem-fullstack\|aem-frontend\|frontend]` | Auto-detect project type, structure, and build commands. Writes `project.type`, `project.role`, and `toolchain` section to `.ai/config.yaml` (derives role from type if not specified) and substitutes real values into `.claude/rules/`. Run after `dx-init` and `aem-init`. | `.ai/config.yaml` update |
| dx-scan | `/dx-scan` | `[phase1\|phase2\|phase3\|all]` | Deep project scan — discover FE conventions (CSS vars, breakpoints, component patterns), BE conventions (Sling Models, dialog structure, test framework), and generate seed data (architecture.md, features.md, file-patterns.yaml, content-paths.yaml). Interactive — presents discoveries for confirmation before writing. Run after `dx-init` + `dx-adapt` + `aem-init`. | Updated `.claude/rules/` + `.ai/project/` seed data |
| dx-doctor | `/dx-doctor` | `[dx\|aem\|seed-data\|auto\|all] [--json]` | Check health of all dx workflow files across installed plugins — config, rules, scripts, seed data, MCP, settings. Warns on stale `project.yaml` files (deprecated — fields now live in `config.yaml`). `--json` prints one object (checks, statuses, plugin and config versions) for tools. | Status report |
| dx-upgrade | `/dx-upgrade` | `[dx\|aem\|auto\|all]` | Fix all issues found by dx-doctor — updates stale files, installs missing files, reports manual actions. Migrates legacy `project.yaml` fields into `config.yaml` (Step 1b). | Upgrade report |
| dx-ticket-analyze | `/dx-ticket-analyze` | `<work-item-id or URL>` | Research ADO/Jira ticket, find all relevant source files | Research report |
| dx-eject | `/dx-eject` | `[dx\|aem\|auto\|all]` | Eject plugin assets into local repo — copies all skills, agents, rules, templates so project works without plugins | `.claude/skills/`, `.ai/ejected/` |
| dx-help | `/dx-help` | `<question>` | Answer architecture questions from local .ai/ docs | Answer |
| dx-runs | `/dx-runs` | `[--days N] [--skill <name>] [--json]` | Summarize past dx runs from `.ai/run-results/` (`history.jsonl` + running markers): per skill runs, done / blocked / failed, success rate, median time, most common stop, interrupted runs. `--json` for tools. Script: `data/lib/run-history.sh`. | Summary table |

---

## dx-hub plugin

Multi-repo orchestration plugin. Dispatches tickets to independent Claude Code sessions in VS Code terminals — one per repo. Each session has its own CWD, full plugin access, and MCP tools.

| Skill | Invocation | Argument | Description | Output |
|-------|-----------|----------|-------------|--------|
| dx-hub-dispatch | `/dx-hub-dispatch` | `<ticket-id> [repos...] [--skill] [autonomous] [--no-launch [--worktree-root <dir>]]` | Dispatch a ticket to repos — one Claude Code or Copilot CLI session each (`hub.engine`), started via vscode-automator, Terminal.app or printed commands (`hub.launcher`) | Sessions or launch scripts + status.json |
| dx-hub-init | `/dx-hub-init` | `[path]` | Initialize hub directory for multi-repo orchestration | Hub config |
| dx-hub-config | `/dx-hub-config` | `[show \| add-repo \| fill-defaults \| terminal-delay]` | View and edit hub configuration; `fill-defaults` adds keys an older hub lacks | Config update |
| dx-hub-status | `/dx-hub-status` | `[ticket-id] [--json] \| --clean` | Show status of hub dispatches across all repos; `--json` prints one JSON array for tools | Status report |
| dx-discover-repos | `/dx-discover-repos` | `<work-item-id>` | Resolve which repos a work item touches via a 3-tier cascade (explicit → simple-block → cross-repo table → LLM) | JSON array of repo entries (used by the KAI-HUB router) |

---

## Copilot Skill Discovery

Copilot CLI auto-discovers plugin skills directly — no copying to `.github/skills/` is needed. Both Claude Code and Copilot CLI users get the same `/dx-*` slash commands from the plugin system.

Coordinator skills are implemented as Copilot agents with `handoffs:` (see [agent-catalog.md](agent-catalog.md)): DxReqAll, DxStepAll, DxBugAll, DxAgentAll, DxFigma.

---

## Skill Dependencies

```
dx-req (5 phases: fetch → dor → explain → research → share)
       ↓ GATE: blocks if DoR has blocking questions
       ↻ BA checks items in ADO → re-run reads checkbox state → re-validates

dx-agent-all ─┬─ dx-req
              ├─ dx-plan (needs explain + research from dx-req)
              ├─ dx-plan-validate (needs dx-plan)
              ├─ dx-plan-resolve (needs dx-plan-validate)
              ├─ dx-step-all ─┬─ dx-step (includes test, review, commit)
              │               └─ dx-step-fix
              ├─ dx-step-build
              ├─ dx-step-verify
              ├─ aem-snapshot (optional, Phase 2.6, AEM projects)
              ├─ aem-demo-page --local (optional, Phase 5, AEM projects)
              ├─ aem-fe-verify (optional, Phase 5+, AEM projects)
              └─ dx-pr

dx-post-merge ─┬─ aem-demo-page (QA, AEM projects)
               ├─ dx-doc-gen (reads demo/demo-page.md)
               └─ dx-qa-handoff (reads demo-page.md + .wiki-url)

dx-bug-all ─┬─ dx-bug-triage
             ├─ dx-bug-verify (needs triage)
             └─ dx-bug-fix (needs triage + verify)

dx-req-dod ── (standalone, needs wiki-dod-url in config + linked PR in ADO, includes auto-fix)
```

## dx-aem plugin

### Verification (3)

| Skill | Invocation | Argument | Description | Output |
|-------|-----------|----------|-------------|--------|
| aem-snapshot | `/aem-snapshot` | `<component-name>` | Baseline component state before development — dialog fields, properties, pages | `aem-before.md` |
| aem-demo-page | `/aem-demo-page` | `[work-item-id] [component...] [--local]` | Find or create the demo page, configure the component, screenshot the dialog (if changed) and the author preview. QA by default with a deploy gate, component variants copied from the local demo page (read-only) and work-item upload; `--local` while developing, with a dialog diff against `aem-before.md` | `demo/demo-page.md`, `demo/<env>/*.png` |
| aem-fe-verify | `/aem-fe-verify` | `<component-name>` | Screenshot the component on the local demo page in wcmmode=disabled, compare against Figma/requirements, fix loop | `aem-fe-verify.md` |

### QA (1)

| Skill | Invocation | Argument | Description | Output |
|-------|-----------|----------|-------------|--------|
| aem-qa | `/aem-qa` | `<work-item-id>` (optional) | Full QA agent — navigate pages, check rendering/dialogs, screenshot, create Bug tickets | `qa.json` |

### Recon (5)

| Skill | Invocation | Argument | Description | Output |
|-------|-----------|----------|-------------|--------|
| aem-init | `/aem-init` | none (interactive) | Detect AEM structure, append `aem:` section to .ai/config.yaml, set up project seed data. Generates `component-discovery.md` via AEM MCP for field semantics and variant discovery. | Config update |
| aem-component | `/aem-component` | `<component-name>` | Find all source files, AEM pages, and dialog fields for a component (multi-platform, data-driven) | Component report |
| aem-page-search | `/aem-page-search` | `<component-name>` | Find all AEM pages using a specific component | Page list |
| aem-refresh | `/aem-refresh` | none | Update `.ai/project/` seed data from plugin, external docs repo, or manual sources | Seed data files |
| aem-doctor | `/aem-doctor` | `[components\|osgi\|dispatcher\|content\|code\|all]` | Check AEM project infrastructure health — includes code anti-pattern scan | Status report |

---

---

## dx-automation plugin

> Requires: `dx-core` plugin installed. Also requires AWS CLI and Azure CLI configured.
>
> Sets up eleven autonomous agents (DoR checker, PR reviewer, PR answerer, DoD checker, DoD fixer, BugFix agent, QA agent, DevAgent, DOCAgent, Estimation, SimpleAgent) running as ADO pipelines triggered by Azure-native Service Hooks (no AWS required); an AWS Lambda router is optional for central dedupe, rate limits and token-budget gating. All agents use Claude Code CLI (reuses dx skills directly in pipelines).
>
> **Multi-repo fan-out (KAI-HUB):** workers are dual-mode dynamic-checkout. Single-repo projects fire a worker directly via its webhook (operates on `checkout: self`). Multi-repo projects route `@kai-<agent>` comments through the central KAI-HUB router (`ado-cli-hub.yml`), which runs `/dx-discover-repos` and queues the agent's worker once per resolved repo (cloning each from the `repos.json` registry). No peer-to-peer `delegate.json` delegation. See `dx-hub/shared/registry-format.md`.
>
> **Plugin installation:** All CLI pipelines auto-install dx plugins from a local marketplace path (same repo) or Git URL (cross-repo) before running Claude.

### Setup Sequence (run once in order)

| Skill | Description |
|-------|-------------|
| `/auto-init` | Scaffold `.ai/automation/` — generates `infra.json`, `repos.json`, `.env.template`. Prereq check, config questions, data bundle copy. |
| `/auto-provision` | Create all AWS resources: DynamoDB tables, SQS DLQ, S3 bucket, SNS topic, IAM role, Lambda functions (placeholder), API Gateway. |
| `/auto-pipelines` | Import ADO pipeline YAMLs into Azure DevOps and set all pipeline variables (LLM credentials, wiki URL, identities). |
| `/auto-deploy` | Package and deploy Lambda code for DoR, DoD, PR Answer, BugFix, QA, DevAgent, and/or DOCAgent. Wraps `lambda/deploy.sh` with audit logging. |
| `/auto-lambda-env` | Set Lambda environment variables interactively (ADO PAT, webhook secrets, DynamoDB table names, etc.). |
| `/auto-webhooks` | Configure ADO service hooks and PR Review build validation policy. WI hooks (project-scoped, hub only) + PR Answer hook (per-repo, all profiles) + PR Review build policy (per-repo). Consumers run this too. |
| `/auto-alarms` | Create CloudWatch alarms (DLQ depth, Lambda errors, throttles) and subscribe email to SNS alerts topic. |

### Ongoing Operations

| Skill | Argument | Description |
|-------|----------|-------------|
| `/auto-deploy` | `[dor\|dod\|pr-answer\|bugfix\|qa\|devagent\|docagent\|all]` | Redeploy Lambda after code changes. Safe to re-run at any time. |
| `/auto-doctor` | — | Full health check: file integrity, ADO pipeline state, Lambda function state, env var coverage. |
| `/auto-status` | — | Operational dashboard: DLQ depth, monthly token budget utilization, daily rate limit usage. |
| `/auto-test` | `<agent> <id> [--dryRun]` | Local dry-run against real ADO data. Verifies end-to-end connectivity without posting results. |
