# TODO: Clean Up Old Automation

## Clean Up Old Automation in Plugin — DONE

**Added:** 2026-03-22
**Completed:** 2026-03-22 — commit `1800b25`
**Problem:** `plugins/dx-automation/data/` contained ~40 files of obsolete custom JS agents, old pipelines, old eval framework, old runner scripts. Only CLI approach (`pipelines/cli/` + `pipeline-agent.js`) was current. Dead code caused confusion.
**Scope:** `plugins/dx-automation/data/agents/` (22 files), `data/eval/` (9 files), `data/docs/` (5 files), `data/pipelines/eval/` (1 file), `data/run.sh`, `data/setup-cli.sh`, `data/repos.template.json`.
**Done-when:** `ls plugins/dx-automation/data/agents/ 2>&1` returns "No such file or directory" AND `grep -r "agents/lib" plugins/dx-automation/skills/auto-init/SKILL.md` returns no matches.
**Resolution:** Deleted 40 files (-6,370 lines). Updated `auto-init` to stop scaffolding deleted files. Updated `auto-test` to use `pipeline-agent.js`.

**Note:** Existing consumer repos may still have old files in `.ai/automation/agents/`, `.ai/automation/eval/`, etc. That's a per-repo cleanup task, not a plugin issue.

## Budget Tracking

**Added:** 2026-03-28
**Problem:** Automation agents (DoR checker, PR reviewer, DevAgent, etc.) run 24/7 on ADO pipelines with no visibility into token consumption per agent. Cost overruns are invisible until the monthly bill arrives. Paperclip (companies.sh) solves this with per-agent monthly token budgets that halt agents when exhausted.
**Scope:** `plugins/dx-automation/` — all `auto-*` skills, `pipeline-agent.js`, `.ai/config.yaml` schema, `.ai/automation/prompts/`.
**Done-when:** `grep -r "budget" plugins/dx-automation/skills/auto-init/SKILL.md` returns a match AND `.ai/config.yaml` template contains an `automation.budget:` section AND `pipeline-agent.js` tracks and enforces token limits per agent run.
**Approach:** (1) Add `automation.agents.<name>.budget:` section to config.yaml schema with monthly token cap per agent. (2) Instrument `pipeline-agent.js` to log token usage per run to a DynamoDB table or CloudWatch metric. (3) Add a pre-run budget check that skips execution if monthly cap is reached. (4) Add `/auto-budget` skill to report usage across agents. Defer until local flow is solid — this is a post-stabilization improvement.

## CI/CD pipeline portability (non-ADO)

**Added:** 2026-04-25
**Problem:** dx-automation pipelines target Azure DevOps exclusively — pipeline YAMLs in `plugins/dx-automation/data/pipelines/cli/` are ADO-specific (`azure-pipelines` schema, ADO service-hook triggers, ADO task-group references). Projects on GitHub Actions, GitLab CI, Jenkins, or CircleCI cannot install dx-automation. dx-core and dx-aem are CI-agnostic — only dx-automation is locked to ADO.
**Scope:** `plugins/dx-automation/data/pipelines/cli/`, `plugins/dx-automation/skills/auto-pipelines/`, `plugins/dx-automation/skills/auto-webhooks/` (service hook → API Gateway plumbing), `plugins/dx-automation/skills/auto-init/SKILL.md` (Platform Compatibility section already documents the constraint).
**Done-when:** `ls plugins/dx-automation/data/pipelines/` shows at least one non-`cli/` subdirectory (e.g., `github-actions/`) AND `auto-init` Phase 2 picks the right pipeline template based on `scm.provider` from `.ai/config.yaml` AND a non-ADO project can run `/auto-init` end-to-end without producing ADO-flavored YAMLs.
**Approach:** GitHub Actions is the highest-value second target (dx-init already has provider-aware work tracked in `todo-provider-support.md`). Lambda agent runtime stays the same — only the pipeline YAML and webhook plumbing differ. Service hook → API Gateway becomes `repository_dispatch` → API Gateway, or alternatively a workflow-side direct invoke. Defer until at least one consumer asks; current installs are ADO-only.

## `build.compile` deploys to localhost in pipelines

**Added:** 2026-05-28
**Problem:** `build.command` in `.ai/config.yaml` is typically `mvn clean install -PautoInstallPackage` which DEPLOYS to localhost AEM. Pipelines that invoke `/dx-step-build` use this command and fail because localhost AEM isn't reachable from the pipeline VM. Skills should honor `DX_PIPELINE_MODE=true` and prefer `build.compile` (e.g., `mvn compile`) — no deploy.
**Scope:** `plugins/dx-core/skills/dx-step-build/SKILL.md`, `plugins/dx-core/skills/dx-agent-all/SKILL.md`.
**Done-when:** `grep -n 'build.compile' plugins/dx-core/skills/dx-step-build/SKILL.md` finds an explicit branch on `DX_PIPELINE_MODE` that prefers compile over `build.command`. `grep -n 'autoInstallPackage' plugins/dx-automation/data/pipelines/` finds no matches in active pipeline YAMLs.
**Approach:** Add `is_pipeline_mode` check at the top of dx-step-build. Read `build.compile-fast` → `build.compile` → fallback. Never `build.command` in pipeline mode.

## AEM MCP localhost dependency in pipelines

**Added:** 2026-05-28
**Problem:** Phases 5, 5+, 5++ of `/dx-agent-all` and `/aem-demo-page --local` assume AEM is at `localhost:4502` (from `aem.author-url`). In pipeline mode, AEM is not available locally. Currently these phases either time out or "succeed" silently with empty results.
**Scope:** `plugins/dx-aem/skills/aem-snapshot/`, `aem-demo-page/` (`--local` only — QA is its default), `aem-fe-verify/`. Use the existing `aem.author-url-qa` config key (set by `aem-init`).
**Done-when:** Run any of these skills with `DX_PIPELINE_MODE=true` and an unreachable `aem.author-url` — skill exits non-zero with clear message instead of silently producing empty output.
**Approach:** Each AEM skill should detect pipeline mode and either use `aem.author-url-qa` or skip with a comment.

**Decision 2026-10-15 — Adobe's hosted AEM MCP (`https://mcp.adobeaemcloud.com/adobe/mcp/aem`) does not solve this.** Per its Experience League page (updated 2026-10-14):
- it is AEM as a Cloud Service only;
- it authenticates with OAuth on the user's Adobe ID and runs as that signed-in user;
- the page documents no service or technical-account path.

A pipeline has nobody to sign in, and consumers on local SDK / AEM 6.5 cannot reach it at all. It also exposes Adobe's own tools, not the `mcp__plugin_dx-aem_AEM__*` names our skills call. So #127 stays as scoped (`aem.author-url-qa` or fail fast). The Adobe server is documented as an optional add-on for interactive AEMaaCS users (`aem-init` step 11a, `website/src/pages/learn/mcps.mdx`). Revisit if Adobe ships a non-interactive credential for it.

## Pipeline `ALLOWED_TOOLS` missing MCP tools

**Added:** 2026-05-28
**Problem:** `plugins/dx-automation/data/pipelines/cli/ado-cli-dev-agent.yml` sets `ALLOWED_TOOLS: "Skill,Read,Write,Edit,Glob,Grep,Bash(git *),Agent"` — no MCP tools at all. Skills that call AEM MCP / Chrome MCP / ADO MCP would silently fail. The new `ado-cli-simple.yml` has the right whitelist; other pipelines should match.
**Scope:** All YAMLs in `plugins/dx-automation/data/pipelines/cli/`.
**Done-when:** `grep 'ALLOWED_TOOLS' plugins/dx-automation/data/pipelines/cli/*.yml` shows explicit MCP tool prefixes in every pipeline that uses MCP.
**Approach:** Per pipeline, enumerate the MCP tools the underlying skill calls and append to `ALLOWED_TOOLS`. Wildcards are fine for `mcp__ado__*` if the skill needs many ADO operations.

## Interactive prompts in autonomous pipeline mode

**Added:** 2026-05-28
**Problem:** Several skills (editorial-guide, FE-only confirmation in dx-agent-all) ask "y/n" prompts that block forever in pipeline mode. The pipeline times out and the run hangs.
**Scope:** Audit all skills under `plugins/dx-core/skills/` and `plugins/dx-aem/skills/` for `(y/n)` patterns. Each should detect `DX_PIPELINE_MODE=true` and auto-default (typically "no" / skip).
**Done-when:** `grep -rn '(y/n)\|(yes/no)' plugins/dx-core/skills plugins/dx-aem/skills` finds no patterns without a paired `DX_PIPELINE_MODE` branch.
**Approach:** Sweep each match, add a `DX_PIPELINE_MODE` branch that picks the safe default and continues.

## MCP health check before agent run

**Added:** 2026-05-28
**Problem:** When AEM MCP or Chrome MCP fails to start in a pipeline, the agent doesn't notice — it tries to call tools, gets errors, retries, and burns turns. The first step after MCP startup should be a deterministic health check (e.g., `fetchSites` for AEM, `list_pages` for Chrome) that exits the run if MCP isn't healthy.
**Scope:** `plugins/dx-core/data/lib/mcp-health-check.sh` (extend), pipeline YAMLs (add step before agent invocation).
**Done-when:** Every pipeline YAML has a `health check` step that fails fast if MCP startup didn't succeed.
**Approach:** Run `mcp-health-check.sh aem chrome` as a pre-agent bash step in each pipeline.

## QA AEM network reachability

**Added:** 2026-05-28
**Problem:** Microsoft-hosted ADO agents (`ubuntu-latest`) have egress to the public internet. If your QA AEM is on a private network (VPN-only, IP-allowlisted), pipelines will fail to reach it. Solution: self-hosted agent pool with network access, OR public-but-authed QA AEM, OR IP-allowlist Microsoft-hosted ranges.
**Scope:** Infra documentation (`plugins/dx-automation/README.md`); possibly add a `/auto-doctor` check that hits `aem.author-url-qa` from the pipeline VM and reports reachability.
**Done-when:** README has a "Network requirements" section that explains the three options. `/auto-doctor` (or a new dry-run mode) confirms reachability before /dx-simple is enabled.
**Approach:** Document. Optionally extend `/auto-doctor` to spawn a one-shot pipeline that curls `$AEM_QA_URL/libs/granite/core/content/login.html` and reports 200.

## `/dx-simple` multi-repo trigger routing (fe / be / both)

**Added:** 2026-05-30
**Status:** Implemented 2026-05-30 — see plan `docs/superpowers/plans/2026-05-30-dx-simple-multi-repo-routing.md`.
**Problem:** The SimpleAgent trigger is per-repo. A `@kai-simple` comment fires an ADO Service Hook → Incoming WebHook service connection → the `resources.webhooks` listener in `ado-cli-simple.yml`, which only runs in **the one repo where that pipeline is defined**. Projects that split frontend and backend into **separate repos** (e.g. a React/SPA FE repo + a Maven/AEM BE repo) have no way to route a single ticket's `@kai-simple` request to the *correct* repo's dx-simple pipeline. A backend-only change must run the BE pipeline; a frontend-only change must run the FE pipeline; a change touching both must run both. Today the human would have to know which repo's pipeline to trigger, and there's no path for a both-repos change.

There are **two layers** to this: (1) a **router** that dispatches the right repo(s) — the original ask; and (2) a **skill-side self-guard** so each child `/dx-simple` run independently knows whether it's running in the *right* repo. The guard matters even when the router is correct (a human can trigger a child pipeline directly, or the router can misroute), and it owns the case the router can't: when scope is `both` and the skill is in the FE repo, the skill must **not** treat the missing BE work as "out of scope → abort" — it must *know* the BE half is being handled in another repo and confidently apply only its FE slice. Without this awareness a conservative skill bails on legitimate work. Three cases: **wrong repo** (e.g. BE-only change, FE-only repo) → fail-fast + post a comment explaining *why* it stopped; **partial match** (`both`, this is one half) → do this repo's slice, aware the other half runs elsewhere; **fullstack repo** (`role: fullstack`) → do everything, no change from today.
**Scope:**
  - **Skill self-guard:** `plugins/dx-core/skills/dx-simple/SKILL.md` (a new Phase 0.5 identity guard between resume-check and analysis; the ABORT path must post a *why-stopped* comment), `plugins/dx-core/skills/dx-simple/scripts/parse-simple-block.sh` (add a **`platform`** field — `brand` is already parsed; add conditional-required validation for both), `plugins/dx-core/skills/dx-simple/templates/simple-block.md.tmpl` (surface `platform`/`brand`/`scope` in the DoR block), `plugins/dx-automation/data/pipelines/cli/ado-cli-simple.yml` (set `SOURCE_REPO_NAME=$(Build.Repository.Name)` in `env:` so the skill can self-locate — the var is already documented in `config-reference.md` but not wired into this pipeline).
  - **Config schema:** add a top-level **`project.platform`** (self-platform; today only `aem.platform` exists) and **`repos[].brand`** (sibling brand identity) — documented in `docs/reference/config-reference.md`. Reconcile `role` vs `capabilities` via `hub-dispatch.md:107`.
  - **Router:** a new thin router pipeline YAML (e.g. `ado-cli-simple-router.yml`) in `plugins/dx-automation/data/pipelines/cli/`, **declaring `CROSS_REPO_PIPELINE_MAP`** (today only BugFix/DevAgent/DoD-Fix declare it — `infra.template.json:49,55,67`); `plugins/dx-automation/skills/auto-webhooks/` (point the Service Hook at the router); `plugins/dx-automation/skills/auto-pipelines/` + `infra.template.json` (set the map for the dx-simple/router pipeline). Resolution is a two-step lookup: config `(platform,brand,scope)→repo name`, then `CROSS_REPO_PIPELINE_MAP` `repo name→pipeline-id`.
  - **Schema reconciliation:** `docs/reference/config-reference.md` + `plugins/dx-core/shared/hub-dispatch.md` — non-hub config uses `repos[].role: frontend|backend|fullstack`, hub config uses `repos[].capabilities: [fe,be]`. The guard derives role from `repos[]` (decision A, below), so both shapes must map to the same fe/be/both notion; reuse the existing role→capabilities table in `hub-dispatch.md:107`.
**Done-when:** A multi-platform project can post a single `@kai-simple` comment and have **only** the declared repo(s)' dx-simple pipeline run; a single-repo project is unaffected (no new required fields). Verify:
  1. `grep -n 'platform\|brand\|scope' plugins/dx-core/skills/dx-simple/scripts/parse-simple-block.sh` shows the block parses `platform` + `brand` (+ `scope`), with **conditional** required-validation (a single-platform/single-repo fixture passes with only `page-url`; a >1-platform fixture fails with a "add `platform:`" message).
  2. A router exists (new `ado-cli-simple-router.yml` **or** a documented router-repo pipeline) that does the two-step lookup (config `(platform,brand,scope)→repo`, then `CROSS_REPO_PIPELINE_MAP`→pipeline-id) and queues child runs via the ADO REST API passing `workItemId`; a dry-run with `platform: <P>, scope: be` queues only `<P>`'s BE pipeline.
  3. `grep -n 'SOURCE_REPO_NAME' plugins/dx-automation/data/pipelines/cli/ado-cli-simple.yml` shows the child pipeline exports its own repo name; `grep -n 'CROSS_REPO_PIPELINE_MAP' <router yaml>` shows the router declares the map.
  4. The skill self-guard exists and branches — `grep -n 'SOURCE_REPO_NAME\|platform\|wrong' plugins/dx-core/skills/dx-simple/SKILL.md` shows a Phase 0.5 identity guard, and the behavioral fixture (`plugins/dx-core/skills/dx-simple/scripts/__tests__/`) covers: wrong-platform → ABORT + comment; wrong-brand → ABORT; `both` in one half → proceed; single-fullstack-repo → proceed.
**Approach:** Keep the router **thin and stateless** — this is the legitimate "one logical project, two repos" case, **not** a revival of the dead central-hub model (cross-ref #133: don't build a stateful cross-project brain). Concretely:
  - The `@kai-simple` Service Hook fires a small **router pipeline** (in a dedicated router/hub repo *or* a new pipeline in the primary/BE repo — packaging choice, not architecture).
  - Router classifies **platform first, then scope (+ brand for split platforms)**: prefer explicit `platform` / `scope: fe|be|both` / `brand` fields in the `simple` DoR block (deterministic, cheapest); fall back to a lightweight classifier that maps the component path / market / file list to platform + `repos[].role` + brand. See the **Platform-first routing model** subsection below — this is the structure real consumers actually have (one platform = single fullstack repo; another = BE repo + per-brand FE repos), and tickets never mix platforms.
  - Router resolves targets via a **two-step lookup**: config `(platform, brand, scope) → repo name(s)`, then `CROSS_REPO_PIPELINE_MAP` `repo name → pipeline-id` (reuse the existing env var, unchanged shape). It then **queues the child pipeline run(s) via the ADO REST API** (`Runs - Run Pipeline`, passing `workItemId`) and **exits** — no waiting, no aggregation.
  - Each child repo's existing `ado-cli-simple.yml` runs unchanged. dx-simple's whole resumable recovery model (#141) works **per repo** as-is — the per-ticket branch lives in each child repo independently.
  - **Recovery interaction:** a `@kai-simple <answer>` recovery comment hits the router again; classification is stable (story + simple block don't change), so it re-queues the same repo(s). Each child's Phase 0 `resume-check.sh` decides fresh / resume-blocked / `done` idempotently — a finished child no-ops, a blocked child resumes. So the router needs no memory of prior dispatches.
  - **Distinct from the `dx-hub` plugin**, which orchestrates multiple repos over local VS Code terminals (macOS, interactive). This is the pipeline/automation-layer equivalent for the unattended `@kai-simple` path only.
  - Out of scope for now (per request): the other auto-* agents and any Lambda involvement — there is no Lambda in the dx-simple path.

**Platform-first routing model (the real-world shape that drives the design):**
  - Routing is **platform-primary**, not flat fe/be. A ticket belongs to **exactly one platform** (an opaque, consumer-defined identifier — surfaced today as `repos[].platform` and `aem.platform`); **platforms are never mixed in one ticket.** This invariant keeps the router simple: classify the platform, pick that platform's repo set, ignore the rest.
  - A platform has one of two shapes:
    - **single-repo fullstack** — one repo holds both FE and BE → route there; it does everything (FE + BE + authoring). No split, no dedup; the guard only fires on a wrong-platform misroute.
    - **split** — a BE repo + one-or-more **per-brand FE repos**. The FE repo is chosen by the ticket's **brand** (from `aem.brands` / `active-markets` or ticket content). Within the platform, `scope: fe|be|both` decides which of {BE repo, the brand's FE repo} run.
  - **Out of scope:** backend-**config** repos (`role: config`) are never dx-simple targets — skip them in routing and the candidate set. (Per request, backend config is not in play for now.)

**Skill self-guard (defense-in-depth — runs in every child, independent of the router):**
  - A new **Phase 0.5 identity guard** runs after `resume-check.sh` (Phase 0) and before analysis. It compares the **ticket target** — `platform`, `scope: fe|be|both`, and (split platforms) `brand` — against **this repo's identity** (`platform` + `role` + `brand`, from config), and branches:
    - **wrong platform** (ticket targets platform A, this repo is platform B) → **ABORT** + why-stopped comment. Strongest guard — since tickets never span platforms, a platform mismatch is always a misroute.
    - **wrong brand** (split-platform FE: ticket is brand X, this is brand Y's FE repo) → **ABORT** + comment.
    - **wrong role** (ticket is be-only, this is the FE repo of the right platform/brand, or vice-versa) → **ABORT** + comment.
    - **partial match** (scope `both`, this repo is one half of a split platform) → **proceed** with this repo's slice only; record in `resume-state.json` that the sibling half runs elsewhere so the run doesn't flag missing cross-repo work as incomplete.
    - **single-repo platform / exact match** (platform is one fullstack repo, or scope == this repo's role) → **proceed** unchanged — today's behavior.
  - Every ABORT reuses #141's blocker-report mechanism (classified-fail comment, no code/JCR writes).
  - **Decision A — self-identity derivation (CHOSEN: from config).** Self comes from config: **`project.role`** (present in real consumers) + a **platform** value (today `aem.platform`; likely promote to a top-level `project.platform` for clarity) + **brand** (`aem.brands`). `SOURCE_REPO_NAME` (set by the child pipeline) looks up *sibling* identity in `repos[]` — used to name the correct target in abort comments. Schema work — **two distinct `brand` notions, don't conflate:** (i) the **ticket's target brand** = the `brand` field in the `simple` block, *already parsed today*; (ii) a **repo's brand identity** = a new **`repos[].brand`** field so a split-platform ticket can map to the correct brand FE repo (today brand is only implied by an FE repo's own `aem.brands`). The guard matches (i) against (ii). Normalize `role: frontend|backend|fullstack` (non-hub) vs `capabilities: [fe,be]` (hub) via the `hub-dispatch.md:107` table. If platform/role can't be resolved (single repo, nothing configured) → **proceed** (today's behavior, never block).
  - **Decision B — authoring owner (RESOLVED, generalized).** Authoring is **one logical unit assigned to the repo that has AEM author access for that platform** — the repo whose config carries `aem.author-url` — **not** "the BE repo." In a single-repo fullstack platform that's the one repo; in a split platform the AEM-author-capable repo is often the **brand FE repo** (the AEM frontend lives there), so authoring can legitimately belong to the FE side. The owner runs **authoring + its code**; every other repo runs **code-only** (toggled via an `authoring: true|false` template param). Code always splits per repo. Conflict only arises in a **split platform with `scope: both`**. See **Authoring de-duplication** below.
  - **Decision C — routing input (RESOLVED: explicit, conditionally-required fields; deterministic config lookup, not an LLM classifier).** Routing is driven by **explicit `platform` / `brand` / `scope` fields in the `simple` block**, not by classifying prose. `brand` is **already parsed today** (`parse-simple-block.sh` field list + duplicate-check); add **`platform`** the same way (one line in each), and surface both in `simple-block.md.tmpl`. With these declared, routing is a deterministic two-step lookup (no model call, no misroute):
    1. `(platform, brand, scope)` → target **repo name(s)** via config (`repos[].platform`, `repos[].role`, `repos[].brand`).
    2. repo name → **pipeline-id** via `CROSS_REPO_PIPELINE_MAP` (existing var, unchanged shape).
    - **Conditional requirement (CHOSEN — never burden single-repo projects):** `platform` and `brand` are **required only when they're ambiguous**, and **never required for a single-repo / single-platform project** (today's `page-url`-only flow is untouched). Tiered:
      - **`platform`** required only if the project has **>1 reachable platform** (>1 distinct `platform` among `CROSS_REPO_PIPELINE_MAP`-enabled repos).
      - **`brand`** required only if the resolved platform is **split with >1 brand FE repo**.
      - Otherwise neither is required — the single candidate is unambiguous, so the parser must **not** hard-fail on their absence.
    - When required-but-missing, `parse-simple-block.sh` fails like a missing `page-url` (exit 3) with a clear *"add `platform:` / `brand:` — this project has N platforms/brands"* message, surfaced via the #141 blocker comment.
    - **Optional backstop only:** a lightweight prose classifier (reuse `dx-hub-dispatch`'s keyword logic) may *suggest* platform/brand when fields are absent in a multi-platform project, but it never silently routes — it proposes and asks, or fails to the comment above. Explicit fields are the contract.
  - **Reachability rule.** Candidate repos = **`CROSS_REPO_PIPELINE_MAP` keys** (repos that actually have a dx-simple pipeline), filtered by **platform → role → brand**. `scope: be` is never "the backend repo" generically — a project can have multiple backend/config repos across platforms; only the matching platform's pipeline-enabled BE repo is reachable. The router uses each `repos[].ado-project` for the cross-project REST `runs` POST (siblings can live in different ADO projects). **`CROSS_REPO_PIPELINE_MAP` is currently declared only on the BugFix/DevAgent/DoD-Fix pipelines (`infra.template.json:49,55,67`) — not `ado-cli-simple.yml`; the router pipeline must declare it** (and `auto-pipelines` must set it for dx-simple). A project with one repo never sets it → single-repo flow, no routing.

**Authoring de-duplication (only when a *split* platform routes `scope: both` → two pipelines on one AEM instance):**
  - **Primary — declared owner (Decision B):** authoring goes to the one AEM-author-capable repo; the other runs code-only. Eliminates doubled activation, doubled ticket comments, and additive-op corruption. Near-zero new logic (dx-simple already splits authoring/code).
  - **Safety net — read-before-write idempotency (always):** each authoring write does `getNodeContent` first and **skips** if the target value already matches. Cheap (extra MCP reads only) and also makes **recovery re-runs (#141) idempotent**. Defense-in-depth, not the primary mechanism.
  - **Rejected — distributed lock / claim node:** prevents all duplication but adds a cross-repo coordination point, contradicting the stateless-children principle (cross-ref #133). The conflict window is narrow (split platform + `scope: both`) and owner-routing already closes it.
  - **Why safe for the common case:** typical writes (aria-label, color, copy, spacing) are **idempotent property sets** — parallel duplicates converge to the same state. The owner model exists for the *non*-idempotent edges (additive `css-class`/`icon`/multifield) and cosmetic noise (double comments/activation).

**Worked example (anonymized):** Two platforms. **Platform A** = a single fullstack AEM repo (FE + BE together) → any platform-A ticket routes to that one repo, which does FE + BE + authoring; no split, no dedup. **Platform B** = a BE repo + per-brand FE repos (brand X, brand Y), where the **FE/brand repos carry AEM author access**. A platform-B ticket: router classifies platform = B, brand = X, scope; `scope: both` → queues the BE repo (code-only) **and** brand X's FE repo (authoring owner + its code) via REST `runs` POSTs into their respective ADO projects; `scope: fe` → only brand X's FE repo; `scope: be` → only the BE repo. A brand-Y ticket never touches brand X's repo (guard aborts on misroute). Backend-config repos are skipped entirely.

**Known follow-ups (from final code review, 2026-05-30 — non-blocking):**
  - **Zero-authoring silent success.** The child guard derives authoring ownership solely from `aem.author-url` presence (no role check). If a platform is dispatched where *no* targeted child has `aem.author-url`, every child reports `authoring-owner=false`, skips authoring, and reports **success (no-op)** — an authoring change is silently dropped with a green result. Harden: the router (which sees all targets) should assert ≥1 dispatched target is authoring-capable when the change implies authoring, or Phase 5 should fail-loud if `authoring[]` was non-empty yet zero writes occurred while `authoring-owner=false`.
  - **No `simple` entry in `infra.template.json`.** Only the new `simple-router` is registered; the base child `simple` pipeline (`ado-cli-simple.yml`) was never in the template's `pipelines` block (pre-existing — absent on `main` too). Does **not** block the router at runtime (children are queued by id from `CROSS_REPO_PIPELINE_MAP`, set via `auto-pipelines`), but the base `simple` pipeline can't be auto-imported from the template. Add a `simple` entry for consistency.
  - **`route-targets.sh` `authoring` field is advisory metadata** — nothing consumes it downstream (the child re-derives ownership). Either wire it into the child dispatch (`templateParameters`) so the router's decision is authoritative, or drop the field to avoid implying it's used.

## Pipelines clone `--branch main`, no release pinning

**Added:** 2026-05-28
**Problem:** All 11 ADO CLI pipeline YAMLs (`plugins/dx-automation/data/pipelines/cli/ado-cli-*.yml`) clone the dx-aem-flow plugins repo with `git clone --depth 1 --branch main`. Any push to `main` — including routine `chore:` commits or accidental breakage — affects every consumer's running agents the next time a webhook fires. There is no documented rollback procedure when `main` breaks. Surfaced by PR #147 review.
**Scope:** All 11 pipeline YAMLs in `plugins/dx-automation/data/pipelines/cli/`.
**Done-when:** `grep -n '\\-\\-branch main' plugins/dx-automation/data/pipelines/cli/*.yml` shows no matches (replaced with a release tag or pinned SHA), OR a section in `plugins/dx-automation/README.md` documents the rollback procedure when `main` breaks.
**Approach:** Two viable options: (1) Pin to a release tag (`--branch v2.106.7`) — semantic-release already bumps version files on every merge, so the pipeline can read the tag from a pipeline variable updated as part of release cuts. (2) Document a manual rollback (`git revert` on `main`, delete affected pipeline runs). Option 1 is safer but requires release-cut tooling; option 2 is cheaper. Decide at the project level — not changing in PR #147 because all 11 pipelines share this pattern; fixing only `ado-cli-simple.yml` would diverge from the established convention.

## PR-Review autonomous reviewer-queue mode (review PRs where I'm an assigned reviewer)

**Added:** 2026-05-31
**Status:** **Implemented** (2026-06-01, branch `feat/pr-review-autonomous-queue`). Shipped:
  - `plugins/dx-core/skills/dx-pr-review/SKILL.md` — `## Automation Mode` block sets `AUTOMATION=1` from `DX_PIPELINE_MODE=true` or a fresh `orchestrating.flag`; first-review automation path (analyze → save → patches → post via `post-findings.md` → auto-vote → `## Return` verdict), no `AskUserQuestion`; steps 4f/4g/5/9 + follow-up 5-F guarded; `DX_REVIEW_OWN_PRS` override on the own-PR skip; dry-run via `DX_DRY_RUN`; `## Automation Return contract` section + pipeline example + rules.
  - `plugins/dx-core/skills/dx-pr-review/references/post-findings.md` — step 6 auto-vote now keys off the canonical `AUTOMATION` flag, not prompt keywords.
  - `plugins/dx-core/skills/dx-pr-review/scripts/discover-review-queue.sh` (new) — REST/jq queue discovery: Active PRs where a `REVIEWER_IDENTITIES` identity is an assigned reviewer with `vote == 0`, own-PR exclusion (unless `DX_REVIEW_OWN_PRS=true`), emits PR URLs.
  - `plugins/dx-automation/data/pipelines/cli/ado-cli-pr-review.yml` — `Write,Edit` + `DX_PIPELINE_MODE`/`DX_REVIEW_OWN_PRS`/`DX_DRY_RUN` env; `schedules:` cron sweep + preserved single-PR build-validation path; simplified `/dx-pr-review <url>` prompt; `reviewOwnPrs` param (default true).
  - **Consumer copy** under `.ai/automation/pipelines/cli/` lags the template — reaches consumers via marketplace plugin update + the pipeline's `git clone --branch main` of the plugins on each run (the YAML itself is the consumer copy and must be re-imported/updated by `/auto-pipelines`). Verify: `bash plugins/dx-core/skills/dx-pr-review/scripts/discover-review-queue.sh` (jq filter unit-tested); `grep -n 'Write' …/ado-cli-pr-review.yml`; `grep -n 'DX_PIPELINE_MODE' …/dx-pr-review/SKILL.md`.

**Refined (2026-06-01, real-world review):**
  - **Vote clamped at both ends (revised 2026-06-01)** — automation never hard-blocks **and never casts a positive vote on a PR with a MUST-FIX**. `changes-requested`/`rejected` → **`NoVote` (0)**, not `ApprovedWithSuggestions`. The earlier "clamp to `ApprovedWithSuggestions` ceiling" was wrong: `ApprovedWithSuggestions` (+5) is a *positive approval* that feeds branch-policy minimum-approvals + auto-complete, so the bot was approving (and helping merge) PRs it had flagged MUST-FIX (observed in a real consumer review — MUST-FIX posted, voted +5, attributed to the author + a required reviewer group). `NoVote` leaves both the approving and blocking decisions to a human; the summary states the bot is **not approving** and flags the MUST-FIX. Also: the `dx-pr-reviewer` agent now derives verdict mechanically (any MUST-FIX ⇒ "Changes requested"), and the pipeline template warns to run the bot under a dedicated service-account PAT. See `post-findings.md` step 6 table (Automation column).
  - **Idempotent posting** — `post-findings.md` step 4 now lists existing threads first and skips findings already anchored to a `(filePath, startLine)` (and the `[AI Review]` summary). Fixes duplicate-thread spam on re-run and the crash-before-vote gap (threads posted, vote not cast → next `vote==0` sweep re-selects the PR → previously re-posted everything).

**Goal (fully autonomous):** Review every Active PR where a configured identity is an **assigned reviewer** and hasn't voted yet — no human in the loop. Discover the queue, review each PR, post comments + fix patches, and **cast the vote automatically** from the verdict.

**Problem:** Three gaps, all confirmed by reading the skills + pipeline. The local interactive flow works; the autonomous path does not exist.
  1. **No reviewer filter anywhere.** `REVIEWER_IDENTITIES` is a declared pr-review pipeline variable (`infra.template.json:30`, set by `auto-pipelines`) but **no skill or pipeline consumes it**. So "review PRs assigned to me" is unimplemented. (`dx-pr-review-all` exists but is **local-only multi-PR review — out of scope for this plan**; the pipeline must not depend on it.)
  2. **`dx-pr-review` is fully interactive.** It uses `AskUserQuestion` for the post-action choice and the vote, and "Wait for explicit choice." `AskUserQuestion` isn't in the pipeline `ALLOWED_TOOLS` and there's no human → stalls.
  3. **PR-review pipeline can't even post a single PR.** (a) `ALLOWED_TOOLS` is `Skill,Read,Glob,Grep,Bash(git …),Agent` — no `Write`, so `dx-pr-review` step 4d (findings file) and 4e (`pr-<id>.patch`, `GENERATE_PATCHES=true`) save nothing. (b) The non-dry-run prompt `"… (analyze only, save results). Then post the review comments to ADO."` trips skill step 4f (stop on *"analyze only"/"save results"*) without matching step 4g's exact triggers (*"post findings"/"post review"/"post comments"*) → analyzes, saves, stops, never posts/votes.
  4. **Trigger model mismatch.** Current trigger is Build Validation (one PR per run on a target branch — reviews *all* PRs to that branch, not "assigned to me"). A reviewer-queue needs either a **scheduled pipeline** (cron poll) or a **service hook on PR-created / reviewer-added** that checks membership in `REVIEWER_IDENTITIES`.

**Scope:** `plugins/dx-core/skills/dx-pr-review/SKILL.md` (steps 4f/4g, vote, automation branch); `plugins/dx-core/skills/dx-pr-review/references/post-findings.md` (automation auto-vote); `plugins/dx-automation/data/pipelines/cli/ado-cli-pr-review.yml` (`Write` in `ALLOWED_TOOLS`, `DX_PIPELINE_MODE: "true"`, queue-discovery step, schedule or service-hook trigger). **`dx-pr-review-all` is explicitly out of scope** (local tool). Consumer copies under `.ai/automation/pipelines/cli/` lag the template → `/dx-sync` after.
**Done-when:** A scheduled (or hook-fired) run with no human (a) discovers only Active PRs where a `REVIEWER_IDENTITIES` identity is an assigned reviewer with no existing vote (own PRs excluded), (b) for each: saves findings, posts threads + inline fix patches, and (c) casts a vote derived from the verdict — with **zero `AskUserQuestion` calls** in the transcript. Checks: a consumer of `REVIEWER_IDENTITIES` exists (pipeline step or `dx-pr-review` discovery mode); `grep -n 'Write' …/ado-cli-pr-review.yml` shows `Write`; the pipeline has a `schedules:` block or a reviewer-membership service-hook filter.
**Approach:** (1) Add a `DX_PIPELINE_MODE=true` automation branch to `dx-pr-review` + `post-findings.md`: no `AskUserQuestion`, analyze → save → post → auto-vote-from-verdict in one pass; add `Write`/`Edit` to the template `ALLOWED_TOOLS`; simplify the per-PR prompt to `/dx-pr-review <url>`. (2) Queue discovery — **do NOT reuse `dx-pr-review-all`** (local-only, interactive, `disable-model-invocation: true`). Implement it pipeline-side as a thin REST/`az` loop (the established pattern — cf. `ado-cli-simple-router.yml`): query Active PRs, keep those whose `reviewers[]` contains a `REVIEWER_IDENTITIES` identity with `vote == 0`, drop own PRs, and invoke `pipeline-agent.js "/dx-pr-review <url>"` per PR. (Alternatively, a self-contained `/dx-pr-review` discovery mode when called with no PR arg + `REVIEWER_IDENTITIES` set — keeps logic in the skill; pick one.) (3) Trigger: prefer a daily/hourly `schedules:` cron on the pipeline (simplest, covers the whole queue); a PR-created/reviewer-added service hook is the lower-latency alternative. Reuse dx-simple's preflights (ADO reachable) + verdict/exit contract. Cross-ref #128 (ALLOWED_TOOLS), #129 (interactive prompts), #132 (pin clone ref).

## PR-Answer fully autonomous mode (answer + push fixes on my own PRs)

**Added:** 2026-05-31
**Status:** **Implemented** (2026-06-01, branch `feat/pr-review-autonomous-queue` — shipped alongside #148). Shipped:
  - `plugins/dx-core/skills/dx-pr-answer/SKILL.md` — `## Automation Mode` block (`AUTOMATION=1` from `DX_PIPELINE_MODE`/`orchestrating.flag`; resolves `DISAGREE_MIN` from `DX_DISAGREE_CONFIDENCE` → config → 80); CI ownership check via `MY_IDENTITIES` (step 3); **100% coverage** — every answerable thread gets a posted reply (incl. a brief one-line ack for `skip` praise/FYI threads); disagree gate (auto-send at `≥ DISAGREE_MIN` + cited evidence; **otherwise a `needs-human-input` reply that @-mentions the PR author** via `createdBy.id` — never fabricated, never silent); steps 6/6a/7a/9 + approval gates guarded; dry-run via `DX_DRY_RUN`; `## Automation Return contract` + example + reconciled Rules.
  - `plugins/dx-core/skills/dx-pr-answer/references/apply-fixes.md` — automation branch (no prompts), branch fetch+checkout, **lint + compile gate** (`build.compile-fast`/`build.compile`, never deploy `build.command`); gate fail → revert + defer + `warn`; `orchestrating.flag` before `/dx-pr-commit`.
  - `plugins/dx-core/skills/dx-pr-commit/SKILL.md` — new **6b. Orchestrated PR update (headless)**: when `$ORCHESTRATED==1` and an Active PR exists for the branch, push to update it (no new PR, no prompt, no bare `--force`).
  - `plugins/dx-automation/data/pipelines/cli/ado-cli-pr-answer.yml` — `DX_PIPELINE_MODE`/`DX_DRY_RUN`/`MY_IDENTITIES`/`SOURCE_REPO_NAME` env; `Bash(mvn *)`,`Bash(npm *)` for the gate; `MAX_TURNS` 30→80, `timeoutInMinutes` 15→45; simplified `/dx-pr-answer <url>` prompt. `persistCredentials: true` already present.
  - **Decisions:** disagree bar default 80 (env/config override); a fix that fails the lint/compile gate is deferred (reply + leave open) and the run exits `warn`, not `fail`. Consumer pipeline copy lags → reaches consumers via marketplace update + the pipeline's `git clone --branch main` on each run. Verify: `grep -n 'DX_PIPELINE_MODE' …/dx-pr-answer/SKILL.md`; `grep -n 'build.compile' …/apply-fixes.md`.

**Refined (2026-06-01, real-world review):** added a budget on top of the confidence bar to bound bot↔human arguing — the convergence fix for "human dismisses AI feedback":
  - **Disagree = one rebuttal, then escalate.** The numeric confidence bar is **retained** (`DISAGREE_MIN` from `DX_DISAGREE_CONFIDENCE` → config → 80) — an explicit, auditable floor for whether a pushback is worth sending. New: a per-thread budget `DX_MAX_DISAGREE_REPLIES` (default 1). The bot posts a substantive pushback only when **confidence ≥ bar AND evidence is cited AND `posted_pushbacks` < budget**, decided from the **live thread comments** (not the session file — CI checks out fresh each run). Once the budget is spent — the bot already rebutted and the human replied again ("already covered", a dismissal, a counter-argument) — or below the bar / no evidence, it posts a `needs-human-input` @-mention instead of arguing the same point twice. The bar decides IF to push back; the budget stops REPEAT arguing. Verify: `grep -n 'DX_MAX_DISAGREE_REPLIES' …/dx-pr-answer/SKILL.md`; `grep -n 'DISAGREE_MIN' …/dx-pr-answer/SKILL.md`.

**Goal (fully autonomous — per explicit request):** On the author's own PRs, fully resolve every open reviewer thread headless: post replies for **all** categories **including `disagree`** (auto-send evidence-backed pushback — do **not** skip), and when the right move is a code change (`agree-will-fix` or a reviewer-proposed patch), **apply it, commit, push, update the PR, and reply** — do not defer to a human.

**Problem:** `dx-pr-answer` is built entirely around human approval — `AskUserQuestion` in 4 places (post-approval, per-`disagree` confirmation, patch-apply, apply-fixes) plus "Wait for explicit approval before posting" and "Confirm disagreements … Never auto-send pushback." There is no `DX_PIPELINE_MODE`/CI branch (grep: the only "pipeline" hits are bot-detection keywords). Headless, `AskUserQuestion` isn't available → the skill drafts and then stalls to the 15-min step timeout, posting nothing. The Lambda trigger (`pr-router.mjs`, filters PR author ∈ `MY_IDENTITIES`) already exists and is fine.
**Scope:** `plugins/dx-core/skills/dx-pr-answer/SKILL.md` (steps 6 / 6a / 7 / 7a / 9 and every AskUserQuestion gate); `plugins/dx-core/skills/dx-pr-commit/SKILL.md` (confirm headless commit+push under `orchestrating.flag`/CI — already proven by dx-simple Phase 6); `plugins/dx-automation/data/pipelines/cli/ado-cli-pr-answer.yml` (add `DX_PIPELINE_MODE: "true"`, ensure `persistCredentials: true` + push perms, allow `mvn`/`npm` for the build gate). Consumer copy lags → `/dx-sync` after.
**Done-when:** A pipeline run on the author's PR with open threads: posts replies to **every** answerable thread (agree-will-fix, question, **and disagree**); for agree-will-fix + accepted reviewer patches it applies the change, runs lint + compile, commits with the `#<id>` message, pushes the source branch, and the PR shows the new commit; replies "Fixed."/"Applied." on those threads — all with **zero `AskUserQuestion` calls**. Check: `grep -n 'DX_PIPELINE_MODE' plugins/dx-core/skills/dx-pr-answer/SKILL.md` shows an automation branch that does **not** skip disagree or patch-apply.
**Approach:** Add a `DX_PIPELINE_MODE=true` automation path to `dx-pr-answer` that removes the human gates while keeping machine guardrails (autonomy, not recklessness):
  - **Replies:** 100% coverage — every answerable thread gets a posted reply. For `disagree`, require a **confidence threshold** (default 80) and an evidence reference (file/line/convention) before auto-sending pushback; below threshold (or any low-confidence answer), post a **`needs-human-input` reply that @-mentions the PR author** rather than asserting or staying silent. No `AskUserQuestion`.
  - **Patches / fixes:** dry-run `git apply --check` (then `--3way`) for reviewer patches; for `agree-will-fix`, generate the minimal fix via subagent. Then **lint + compile** (`build.compile`/`build.lint` from config, the dx-simple `block-mvn-deploy` rule) as a hard gate — only commit + push if it passes; on failure, reply that the fix needs manual attention and leave the thread open (don't push broken code). Delegate commit/push to `/dx-pr-commit` headless (set `orchestrating.flag` first, as dx-simple does). Reply per resolved thread; update the session file.
  - Keep session persistence + bot-greeting. Reuse dx-simple's verdict/exit contract so a failed run goes red.
  **Risks (accepted, documented):** auto-pushback can be wrong (mitigated by the confidence gate); auto-commit modifies a human's PR branch (mitigated by the lint+compile gate, minimal-diff constraint, and never force-pushing). Cross-ref #129 (interactive prompts), #143 (PR-feedback learning loop reuses the answerer), #141 (dx-simple commit/push-headless precedent).

## Sync-clobber gap: dx-upgrade + auto-init silently overwrite locally-customized automation files

**Added:** 2026-06-05
**Status:** Implemented 2026-06-05
**Problem:** `.ai/automation/**` (pipeline YAMLs, lambda handlers, scripts) is plugin-owned, but the main test-bed consumer also prototypes improvements there *first* — e.g. the PR-answer no-AI cron gate, a `refName: refs/heads/<base>` branch-pin in the WI-Router queue payload, a local connection-name convention, extra pipeline steps. The sync tools treated all such files as freely overwritable: `/dx-upgrade` auto-fixed plugin-owned files without asking (only *comment-only* project-specific diffs were protected — SKILL.md line 111), and `/auto-init` re-run updated the data bundle **"silently."** Either would erase the consumer's local functional work. Surfaced live when a consumer session reverted a blind plugin→consumer file copy, and again when auto-init left the bundle stale rather than reconciling it.
**Scope:** `plugins/dx-core/skills/dx-upgrade/SKILL.md` (classification table + auto-fix section); `plugins/dx-automation/skills/auto-init/SKILL.md` (re-run behavior table, Data bundle row).
**Done-when:**
- `grep -n 'Functional local divergence' plugins/dx-core/skills/dx-upgrade/SKILL.md` → present.
- `grep -n 'functional local divergence' plugins/dx-automation/skills/auto-init/SKILL.md` → present.
**Approach (implemented):** dx-upgrade now reclassifies any stale `.ai/automation/**` file whose diff vs the plugin is **functional** (not comment/name-only) from *Auto-fix* to *Needs confirmation* — show the diff and ask, default keep. auto-init's Data-bundle row updates silently only for comment/name-only diffs; functional divergence triggers a diff + ASK. Cross-ref #132 (pipelines clone `--branch main`), #150.

## Upstream PR-Answer no-AI gate

**Added:** 2026-06-05
**Status:** Implemented 2026-06-05
**Problem:** The autonomous PR-Answer pipeline (#149) booted the LLM agent on every scheduled tick just to discover "nothing changed," burning tokens on idle PRs. The main consumer solved this locally with a plain curl+jq pre-flight gate but it never made it back into the plugin, so other consumers don't benefit and the consumer copy is "ahead" of the plugin (a sync hazard — see #151).
**Scope:** `plugins/dx-automation/data/scripts/pr-answer-gate.sh` (new); `plugins/dx-automation/data/pipelines/cli/ado-cli-pr-answer.yml` (cron sweep + gate step + `gate.hasWork` conditions).
**Done-when:**
- `test -x plugins/dx-automation/data/scripts/pr-answer-gate.sh` → executable.
- `grep -n 'pr-answer-gate.sh' plugins/dx-automation/data/pipelines/cli/ado-cli-pr-answer.yml` → referenced in the gate step.
- `bash scripts/validate-structure.sh` → PASS.
**Approach (implemented):** Gate reads the watermark from the prev *succeeded scheduled* run's `startTime` (ADO Builds API — stateless), lists Active PRs authored by `MY_IDENTITIES`, and trips only on a reviewer comment newer than the watermark authored by someone outside {bot PAT identity ∪ MY_IDENTITIES} (self-trigger guard). Emits `NEW=1`/`NEW=0`; the pipeline gates clone/install/agent on `gate.hasWork`. A manual `prUrl` run bypasses the gate. Genericized (one customer-name comment removed). **Follow-up:** the Lambda PR-Router pr-answer route + `webhooks.pr-answer` are now redundant for cron-sweep consumers — retire in a later pass. Cross-ref #149.

## Lambda shared libs regression

**Added:** 2026-06-05
**Status:** Implemented 2026-06-05
**Problem:** Commit `1800b25` ("refactor: remove old custom agent approach", TODO #7) deleted the entire `plugins/dx-automation/data/agents/` tree (22 files of old custom-JS-agent code). Five of those files were NOT old-agent code — they are live Lambda infrastructure still `import`ed by `wi-router.mjs` / `pr-router.mjs` and listed in `infra.json` `lambdas.*.sharedLibs`: `dedupe.js`, `dlq.js`, `rate-limiter.js`, `aws-sig.js`, `retry.js`. `deploy.sh` also still copied them from `../agents/lib/`. Result: `/auto-deploy` fails at the `cp` step, and **no one has been able to redeploy the WI-Router / PR-Router Lambdas from source since the deletion** — the running functions predate it. Surfaced when a consumer ran `/auto-deploy` to push a wi-router change.
**Scope:** `plugins/dx-automation/data/lambda/lib/*.js` (restored); `plugins/dx-automation/data/lambda/deploy.sh` (copy path). Follow-up: `plugins/dx-automation/skills/auto-doctor/SKILL.md` full-hub shared-lib check (still references the deleted `agents/lib/{adoClient,config}.js`).
**Done-when:**
- `ls plugins/dx-automation/data/lambda/lib/` → dedupe.js, dlq.js, rate-limiter.js, aws-sig.js, retry.js.
- `grep -n 'SCRIPT_DIR/lib/' plugins/dx-automation/data/lambda/deploy.sh` → copy source is `lib/` (not `../agents/lib/`).
- `node --check` passes for every lib + handler; importing `wi-router.mjs` and `pr-router.mjs` resolves (handler is a function) both from the repo tree and from an extracted deploy zip. Superseded the flat-zip layout — see #211.
**Approach (implemented):** Recovered the 5 libs from `1800b25^` via `git show`. Confirmed the dependency closure is self-contained (`dedupe`/`dlq`/`rate-limiter` → `aws-sig` → `retry` → Node `crypto`; no dependency on any other deleted file), so none of the old-agent code comes back. Placed them in `data/lambda/lib/` (with the Lambda code) rather than resurrecting `data/agents/lib/`, and pointed `deploy.sh` at `lib/`. The handlers' `./dedupe.js` imports were left unchanged at the time, with `deploy.sh` flattening the libs next to the handlers in the zip — which meant the handlers could not be imported from the repo tree at all. #211 changed both sides to `lib/`. Cross-ref #7 (the cleanup), #150, #211.

## Azure-native trigger parity for the remaining agents

**Added:** 2026-09-19
**Problem:** Azure-native Service Hooks are the default and recommended trigger path (no AWS at all), but only four pipelines ship a `resources.webhooks` listener: `ado-cli-simple.yml`, `ado-cli-bug-fix.yml`, `ado-cli-dor.yml`, `ado-cli-hub.yml`. The six tag-routed work-item agents (DoD, DoD fixer, QA, DevAgent, DOCAgent, Estimation) can only be fired Azure-natively *through* the hub router or by a manual run — a single-repo project cannot point a Service Hook straight at them. PR Answerer is worse: it is genuinely Lambda-only, because the identity / self-comment / bot-loop gates live in `pr-router.mjs` and have no pipeline equivalent. So "Lambda is optional" is true at the project level but not yet per agent.
**Scope:** `plugins/dx-automation/data/pipelines/cli/ado-cli-{dod,dod-fix,qa,dev-agent,doc-agent,estimation}.yml` (add a listener each, mirroring `ado-cli-dor.yml`: `resources.webhooks` + webhook-id fallback for `workItemId` + revision-based dedup); `ado-cli-pr-answer.yml` (port the PR-Router gates, or lean on the existing `pr-answer-gate.sh` cron sweep and retire the Lambda route); `plugins/dx-automation/skills/auto-webhooks/SKILL.md` (per-agent hook + service-connection setup); `plugins/dx-automation/data/infra.template.json` (`webhooks` entries).
**Done-when:**
- `grep -l 'webhooks:' plugins/dx-automation/data/pipelines/cli/ado-cli-*.yml` lists every comment-triggerable agent, not just simple / bug-fix / dor / hub.
- The per-pipeline trigger table in `plugins/dx-automation/README.md` has no ❌ rows left, or the remaining ones state a reason that is a design decision rather than unfinished work.
- `bash scripts/validate-structure.sh` → PASS.
**Approach:** `ado-cli-dor.yml` is the closest template — stateless, work-item-comment, no recovery state. Each agent needs its own Service Hook + Incoming WebHook service connection, so document the per-agent cost honestly against the hub router's one-hook-for-all alternative. PR Answerer should be decided first: porting the gates into the pipeline may be more work than retiring the Lambda route in favour of the cron sweep that already exists.


---

## Idempotency guard on the direct webhook listeners

**Added:** 2026-09-19
**Problem:** The Azure-native path is the *default* trigger path, but it carries none of
the reliability layer the Lambda path has (`plugins/dx-automation/data/lambda/lib/`:
`dedupe.js`, `rate-limiter.js`, `dlq.js`, `retry.js`). `ado-cli-simple.yml` declares a
`commentId` parameter with the comment *"for dedup/tracing"* (line 45) and then **never
reads it** — `grep -n 'commentId\|COMMENT_ID' ado-cli-simple.yml` returns only the
declaration and a doc line. `grep -c 'rev\|revision'` over the three direct listeners
(`ado-cli-simple.yml`, `ado-cli-bug-fix.yml`, `ado-cli-dor.yml`) returns **0, 0, 0**;
only `ado-cli-hub.yml` has revision handling. So a duplicated ADO Service Hook delivery,
a retried delivery, or a human pasting the trigger token twice starts two concurrent runs
against the same work item — both writing the same `bugfix/<id>-*` branch, the same
`resume-state.json`, and (for SimpleAgent) the same JCR nodes. Under a human this is
noise; unattended it is the primary correctness failure.
**Scope:** `plugins/dx-automation/data/pipelines/cli/ado-cli-{simple,bug-fix,dor}.yml`
(consume `commentId` / webhook `resource.revision`, add a pipeline-level
`lockBehavior: sequential` or an equivalent run-key guard);
`plugins/dx-automation/skills/auto-webhooks/SKILL.md` (document the guard as part of hook
setup). Note #211 lists "revision-based dedup" in the scope for the *six new* listeners —
this item covers the *four that already ship*, which #211 does not touch.
**Done-when:** Firing the same work-item comment event twice within one minute produces
exactly one run that does work; the second exits early with a logged reason. Verify with
a replayed webhook payload (same `resource.id` + `resource.revision`) against a test
project, and with `grep -n 'commentId' ado-cli-simple.yml` showing a read, not only a
declaration.
**Approach:** Cheapest first: `lockBehavior: sequential` on a `workItemId`-keyed pipeline
lock kills the concurrency half with one YAML key. The duplicate-delivery half needs a
marker — a bot comment `[<agent>] run started for comment <id>` checked before Phase 0 is
consistent with how `dx-simple` already posts ADO comments and needs no external store.

---

## Resumable recovery as a shared primitive

**Added:** 2026-09-19
**Problem:** `resume-state.json` + `save-state.sh` + `resume-check.sh` exist under
`plugins/dx-core/skills/dx-simple/scripts/` and `plugins/dx-core/skills/dx-bug-all/scripts/`
— two near-identical copies, two `__tests__` directories (#141, #150). The other writing
agents (DoD fixer, QA, DevAgent, DOCAgent, Estimation, PR Answerer) have no resumability
at all: a crash or a blocked gate loses the whole run, and the only recovery is a full
re-run, which A) repeats the ADO comments and B) collides with the missing idempotency
guard above. For a platform whose thesis is unattended orchestration, resume is a contract
every agent inherits, not a feature two skills happen to have.
**Scope:** Promote the state helpers to `plugins/dx-core/data/lib/` (alongside
`dx-common.sh`, `gather-context.sh`); leave thin per-skill wrappers in
`skills/dx-simple/scripts/` and `skills/dx-bug-all/scripts/` so their existing tests keep
passing; adopt in `ado-cli-{dod-fix,qa,dev-agent,doc-agent}.yml` and the matching skills.
Read-only agents (DoR, Estimation, PR Review) stay stateless by design — say so
explicitly rather than leaving it implied.
**Done-when:** `ls plugins/dx-core/data/lib/ | grep -c 'save-state\|resume-check'` → 2,
the two skills' `__tests__` suites still pass, and each writing agent's pipeline either
calls the shared Phase 0 resume check or carries a one-line comment stating why it is
stateless.
**Approach:** The branch-as-durable-state design from #141 already generalizes — the only
per-agent parts are the branch naming convention and the phase list. Make both arguments
to `resume-check.sh` instead of constants.

---

## Confidence gates and blast-radius caps for every writing agent

**Added:** 2026-09-19
**Problem:** `grep -rl 'confidence.json' plugins/` returns **one** skill (`dx-simple`), and
so does a grep for the `G1`–`G9` gate labels. SimpleAgent is the only agent with declared
hard caps (≤5 files / ≤50 lines / ≤10 JCR writes) and the only one that writes a
per-run score. DevAgent, BugFix and the DoD fixer write code and ADO content with no
declared ceiling and no machine-readable verdict. Two consequences: (1) blast radius is
undefined for the agents with the *largest* blast radius, and (2) **#144
(agentic-metrics roll-up) cannot work** — its stated input is
`.ai/specs/*/confidence.json`, which only one agent ever produces, so any roll-up built
today describes SimpleAgent and nothing else.
**Scope:** New shared rule `plugins/dx-core/rules/confidence-gates.md` (parameterized
caps + the gate taxonomy), referenced from `.ai/rules/` via the existing three-layer
override; `dx-simple/SKILL.md` re-pointed at it rather than carrying its own copy;
per-agent caps declared in `.ai/config.yaml` (`<agent>.caps.*`); `confidence.json` emitted
by `dx-bug-all`, `dx-agent-all` and the DoD fixer.
**Done-when:** `grep -rl 'confidence.json' plugins/ | wc -l` ≥ 4, every writing agent has
a caps block in the config reference (`docs/reference/config-reference.md`), and a run of
any writing agent leaves a `confidence.json` in its spec dir. Then #144's parser has more
than one producer to read.
**Approach:** Lift, don't rewrite — `dx-simple`'s G1–G9 taxonomy is already the design.
The work is extracting it to a rule file, making the numeric caps config lookups, and
having three more skills write the same JSON shape.

## Comment text breaks pipeline scripts (unquoted webhook payload)

**Status:** Done 2026-09-29. All `Hook.resource` expressions in the four listeners now go through `HOOK_*` env vars; comment echo in bug-fix prefixes each line so `##vso[` cannot start one. Test: `plugins/dx-automation/data/pipelines/cli/__tests__/webhook-payload.test.sh` (fails 8/12 against the pre-fix YAML). `todo-universal-trigger.md` snippet fixed the same way. Still to watch in that proposal: it passes comment text on as `$(PROMPT)`, and a `$(var)` macro is also pasted into the next script's text — use `$PROMPT` (env) there when it is built.

**Added:** 2026-09-29
**Decision (2026-09-29):** every ADO user is trusted and anyone may trigger an agent by comment — this is **not** a security item. It is a robustness bug.
**Problem:** ADO expands `${{ }}` into the script text **before** bash runs. `ado-cli-bug-fix.yml:135` does `echo "${{ parameters.bugfixHook.resource.fields['System.History'] }}"` and `ado-cli-hub.yml:83` does `COMMENT='${{ ...System.History... }}'`. So ordinary comment text becomes shell code: an apostrophe ("doesn't work") ends the quote in hub mode, backticks or `$(...)` from a pasted snippet run as commands, and a line starting `##vso[` is read as a logging command. Result: step fails or does something odd on a normal bug comment, and the agent never starts.
Source: Microsoft Learn, [Securely use variables and parameters](https://learn.microsoft.com/en-us/azure/devops/pipelines/security/inputs) (updated 2026-08-17).
**Scope:** `plugins/dx-automation/data/pipelines/cli/*.yml` (webhook listeners: simple, bug-fix, dor, hub), `docs/todo/todo-universal-trigger.md` (proposes the same pattern).
**Done-when:** `grep -rnE '\$\{\{[^}]*Hook\.resource' plugins/dx-automation/data/pipelines | grep -v 'contains('` finds nothing inside `script:` bodies (only `env:` mappings), AND a hermetic `*.test.sh` runs the step logic with a comment containing `doesn't`, `` `npm run build` `` and a `##vso[` line and asserts the token is still parsed and nothing is executed.
**Approach:** Map payload fields to `env:` and read `"$COMMENT"` quoted; don't echo the raw body (or prefix each line). Small, mechanical.

## External-content rule in the comment-triggered writing coordinators

**Added:** 2026-09-29
**Decision (2026-09-29):** no commenter allowlist and no `System.ChangedBy` check — anyone with ADO access may start a pipeline by comment; they already have more power than the pipeline (it only commits to a branch / opens a PR). Static `ADO_PAT` stays.
**Problem:** Only residual gap: the three writing coordinators `dx-simple`, `dx-bug-all`, `dx-agent-all` don't reference `plugins/dx-core/shared/external-content-safety.md`, though six other skills do. The point is not distrust of ADO users but text that **did not come from them**: customer text pasted into bugs, email imports, AEM page content and web pages read via Playwright, Figma text.
**Scope:** `plugins/dx-core/skills/{dx-simple,dx-bug-all,dx-agent-all}/SKILL.md`.
**Done-when:** `grep -l external-content-safety plugins/dx-core/skills/{dx-simple,dx-bug-all,dx-agent-all}/SKILL.md` returns all three.
**Approach:** One line each, same wording as the other six skills.

## Pin and scope the ADO MCP server in pipelines

**Added:** 2026-09-29
**Problem:** `pipeline-agent.js:62` runs `npx -y @azure-devops/mcp` with no version and no `-d` domain filter, so every run loads all tool domains (bigger tool list, more write surface) and takes whatever `latest` is. `ado-cli-dor.yml:124` does unpinned `npm install`; `dx-init/SKILL.md:322` also omits `-d`. The [ADO MCP README](https://github.com/microsoft/azure-devops-mcp) (v2.10.0, 2026-09-09) documents `-d` domains. Upcoming nightly adds a repo file create/update tool (#1620) — a new write capability that an unscoped server would pick up automatically.
**Scope:** `plugins/dx-automation/data/scripts/pipeline-agent.js`, `plugins/dx-automation/data/pipelines/cli/*.yml`, `plugins/dx-core/skills/dx-init/SKILL.md`.
**Done-when:** `grep -rn "@azure-devops/mcp" plugins/dx-automation` shows every use as `@azure-devops/mcp@<x.y.z>` with a `-d` list.
**Approach:** Per-agent domain list (e.g. DoR needs `work-items` only). Keep dx-init interactive default broad but document `-d`.

**Update 2026-10-15 (from #226/#247):** Pipelines also `npm install --no-save @anthropic-ai/claude-agent-sdk` unpinned in every `ado-cli-*.yml`. That is why they already have the v2.1.296 `allowed-tools` fix; pin a floor (not an exact version) when this item lands.

**Done 2026-10-15 (conservative scope).** `pipeline-agent.js` now passes `-d core work work-items search repositories wiki` by default, overridable with `ADO_MCP_DOMAINS` (`all` restores everything). Every ADO tool our plugins name maps to `work-items`, `repositories`, `wiki` or `search` in 2.10.0's `dist/tools/*.js`; nothing names a `pipelines`, `test-plans` or `advanced-security` tool, so those three are dropped — `pipelines` was the real write surface (run/queue builds). `core` stays per the README; `work` stays as cheap insurance.

**Trap found while verifying:** 2.10.0 declares `domains` as a yargs `array` option, so `-d "a,b,c"` arrives as one name, is logged as invalid, and the server falls back to **all** domains with no visible error. The domains are therefore separate argv entries, and `-d` is last (an array option swallows following positionals). Verified by running the real `pipeline-agent.js` with a stub SDK and feeding its args to 2.10.0's own yargs + `DomainsManager`; locked in by `plugins/dx-automation/data/scripts/__tests__/pipeline-agent-ado-args.test.js`, which fails on the comma form.

**Not done:** per-agent domain lists (e.g. DoR = `core work-items search`). Skills name tools in prose and the model can reach for one that is not listed; a missing domain makes that tool vanish mid-run. Do it only with a live pipeline run per agent.

## Bump Playwright MCP and disable WebMCP

**Added:** 2026-09-29
**Problem:** `plugins/dx-aem/.mcp.json` pins `@playwright/mcp@0.0.75` (2026-05-07). Later releases fix path traversal (0.0.76), secret redaction (0.0.77) and symlink traversal (0.0.81). But 0.0.82 exposes tools a visited page registers (WebMCP) as MCP tools by default — a prompt-injection path for the QA/verify agents browsing AEM pages. Source: [playwright-mcp releases](https://github.com/microsoft/playwright-mcp/releases) (to v0.0.83, 2026-09-28).
**Scope:** `plugins/dx-aem/.mcp.json`, `plugins/dx-aem/.cursor-plugin` MCP config if separate, any pipeline MCP config spawning Playwright.
**Done-when:** `grep -rn "@playwright/mcp@" plugins` shows ≥0.0.83 and `grep -rn "no-webmcp" plugins/dx-aem` hits the same args list.
**Approach:** Verify the exact opt-out flag name in the v0.0.82 release notes before bumping.

## DoR invents open questions

**Added:** 2026-12-14
**Problem:** The DoR check (`/dx-dor`, also run by the DoR agent pipeline) fills "Open Questions" with things the story never asked for. Three patterns: (1) invented scope — a story asks for an error text below a sign-up field and DoR asks whether the text should link to the sign-in page; (2) proposals — "A, B or C?" option menus and recommendations, including in "Assumptions"; (3) facts asked instead of looked up — "is this a new component or an enhancement?". Causes: a "Target 2-5 questions" line in the skill, `wiki-parsing.md` and `dx-req` that reads as a quota; no rule against invented scope or proposals; and no research step — "self-discover" read only the story and `research.md`, which does not exist yet when DoR runs (`/dx-req` writes it in Phase 4, the pipeline never does).
**Scope:** `plugins/dx-core/skills/dx-dor/SKILL.md`, `plugins/dx-core/skills/dx-dor/references/wiki-parsing.md`, `plugins/dx-core/rules/pragmatism.md` + `templates/rules/pragmatism.md.template`, `plugins/dx-core/data/templates/ado-comments/dor-check.md.template`, `plugins/dx-core/skills/dx-req/SKILL.md` (troubleshooting), eval `plugins/dx-core/evals/dor-no-invented-questions/`.
**Done-when:** `grep -rn "2-5" plugins/dx-core/skills/dx-dor plugins/dx-core/skills/dx-req/SKILL.md` finds no question target; and `TMPDIR=/tmp claude plugin eval plugins/dx-core --case dor-no-invented-questions --runs 3 --ablation none --scaffold --no-publish --allow-tools Write Bash` passes all six graders on at least 2 of 3 runs.
**Approach:** Pragmatism filters 11-14 (no invented scope, no proposals, research facts, every question anchored to story text). New flow nodes in `dx-dor`: draft candidates → research fact candidates (read-only, ~5 lookups, one `dx-file-resolver` subagent) → filter. Researched facts become Assumptions with a source and can pass the Change Type criterion as "inferred". Zero questions is the default. Consumers with an older `.ai/rules/pragmatism.md` keep the old filters until `/dx-upgrade` (`/dx-doctor` reports the file as stale); the skill-side rules reach them without it.
