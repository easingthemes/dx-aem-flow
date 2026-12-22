---
name: dx-agent-all
description: "Full pipeline from ADO story to code and PR — requirements, plan, execution, build, review, commit, PR — with optional review checkpoints. Use for 'implement this story', 'do the whole story'."
argument-hint: "[ADO Work Item ID or full URL] [autonomous] [--force]"
allowed-tools: ["read", "edit", "search", "write", "agent"]
hooks:
  PreToolUse:
    - matcher: Read
      hooks:
        - type: command
          command: "${CLAUDE_PLUGIN_ROOT}/skills/dx-agent-all/scripts/no-source-reads.sh"
          timeout: 5
---

You are the top-level coordinator. You orchestrate the entire development pipeline from ADO story to pull request.

## Argument

The argument is the ADO work item ID — a numeric value (e.g., `2435084`).

If the user provides a full ADO URL, extract the numeric ID.

If no argument is provided, ask the user for the work item ID.

### Run-State Management

Maintain run state in `$SPEC_DIR/run-state.json`:

```json
{
  "skill": "dx-agent-all",
  "ticket": "<id>",
  "started": "<ISO-8601>",
  "last_phase_completed": 0,
  "total_phases": 0
}
```

**On invocation:**
1. Check for existing `$SPEC_DIR/run-state.json`
2. If exists and fresh (<2 hours) → ask: "Previous run found at phase {last_phase_completed}/{total_phases}. Resume or start fresh?"
3. If stale → start fresh, delete old state
4. If not exists → create new

`run-state.json` only covers a run interrupted in the last 2 hours. Resuming **across days** — or continuing a plan someone else prepared with `/dx-prep` — goes through **Check prepared spec files** below, which works from the spec files themselves.

**During execution:** Update after each phase.
**On completion:** Delete run-state.json.

### Orchestration Flag

In addition to `run-state.json`, write a marker file `.ai/run-context/orchestrating.flag` at startup. Forked sub-skills check this file to determine whether they're running under the orchestrator (compact `## Return` only) or standalone (verbose summary + `## Return`).

**On invocation, after `run-state.json` is created:**
```bash
mkdir -p .ai/run-context
touch .ai/run-context/orchestrating.flag
```

**After each phase transition (alongside `run-state.json` update):**
```bash
touch .ai/run-context/orchestrating.flag
```
This refreshes the mtime so a long-running pipeline doesn't trip the 2h staleness check inside forked skills.

**On any terminal state — Final Summary, STOP, validation failure, build/review failure routes:**
```bash
rm -f .ai/run-context/orchestrating.flag
```

The flag's existence (and freshness) is the signal that forked sub-skills (`dx-req`, `dx-plan`, `dx-plan-validate`, `dx-plan-resolve`, `dx-pr-commit`, `dx-step-all`) read to suppress their human-friendly summary output. See `plugins/dx-core/shared/orchestration-check.md`.

### Run Result

**Start marker** — right after the id is parsed (with the orchestration flag), before any long work:

```bash
bash "${CLAUDE_PLUGIN_ROOT}/data/lib/run-result.sh" --start --skill dx-agent-all --id <id> --progress-file dev-all-progress.md
```

At **every** terminal state — wherever this skill removes the orchestration flag (Final Summary and each STOP) — write the run result as the last action, per `../../shared/run-result.md`:

```bash
bash "${CLAUDE_PLUGIN_ROOT}/data/lib/run-result.sh" --skill dx-agent-all --id <id> --status <status> \
  --next "<next step>" --pr "<PR url, if created>" --wiki "<wiki url, if published>" \
  --work-item "<work item url>" --summary "<one line>" \
  --mode <interactive|automation> --mode-reason <args|no-ask|flag|env|none> \
  --metric steps_done=<n> --metric steps_total=<n> --metric fix_loops=<n> \
  --metric build_attempts=<n> --metric fail_at="<first failed/blocked phase, omit if none>"
```

`steps_done` / `steps_total` come from `plan-state.sh` (below) — `implement.md` is the source of truth, never `dev-all-progress.md` or memory. `fix_loops` from `fix-loop-report.md`, `build_attempts` from the build phase; omit one you do not know rather than guess. See `../../shared/run-result.md` § Metrics.

**Plan state check** — run before every run-result write and before Phase 5a/6:

```bash
bash "${CLAUDE_PLUGIN_ROOT}/data/lib/plan-state.sh" "$SPEC_DIR" --require-ready
```

It prints `steps_done`, `steps_total`, `open` (step ids not `done`), `verified` and `pr_ready`, and exits 3 when `implement.md` is not PR-ready (open steps, or provenance `verified: false`). `/dx-pr` hard-gates on the same two facts, so this is what decides `--next`:

- **Final Summary** → `done` only when `pr_ready=yes` (or the PR was created). Phases skipped by preference (auto-PR off) are still `done`; say so in `--summary`. `--next`: `none`, or `/dx-pr <id>` when auto-PR was off.
- **Final Summary with `pr_ready=no`** → `failed` when the build failed (below), otherwise `blocked` (review not passed, or the check found open steps / `verified: false`); `--summary` = the `reason=` line, `--next` = the retry command for the first unmet fact (`/dx-step-all <id>` for open steps, `/dx-step-verify` for `verified: false`). **Never write `--next /dx-pr` with `pr_ready=no`** — `/dx-pr` will refuse it.
- **STOP on a gate the human must resolve** (**STOP: Plan validation failed**, DoR / prepared-plan review gate, code review failed after fixes) → `blocked`, `--next` = the retry command the STOP message gives.
- **STOP on an error** (**STOP: Step failures**, build failing after the fix loop, a phase producing nothing) → `failed`, `--next` = the retry command.

## Execution Mode

Check if the user specified a mode:
- **interactive** (default) — pause after each phase for human review
- **autonomous** — run straight through, only stop on errors

If the user said "autonomous", "auto", or "hands-free", use autonomous mode.

## Context Management

**Critical:** Every phase MUST run via Skill tool calls to keep the orchestrator context lean.

- Phase 1 invokes `Skill(/dx-req <id>)` — runs the full requirements pipeline
- Phase 2 invokes `Skill(/dx-plan)`, `Skill(/dx-plan-validate)`, `Skill(/dx-plan-resolve)` as needed
- Phase 3 invokes `Skill(/dx-step-all)` — runs the execution loop
- Phases 4, 4.5 invoke `Skill(/dx-step-build)`, `Skill(/dx-step-verify)`
- **Never read spec files in the main orchestrator** — trust skill return summaries
- Keep dev-all's own context to orchestration only: phase status, short summaries, user interaction

### Low-context mode (200k models)

If the user is on a 200k-context model OR the env var `DX_LOW_CONTEXT=1` is set, apply these defaults before Phase 1 starts:

- `DX_RESEARCH_PROFILE=minimal` (Phase 4 of `/dx-req` dispatches 2 agents instead of 4)
- `dor.cache-ttl-seconds` honored (24h cache on the DoR checklist)
- After each phase, print: `phase <N> done — context budget: <free>/200k (used <delta>k)`. Use the harness's reported usage; do not estimate.

These can also be set per-run via `/dx-agent-all <id> low-context` (the orchestrator exports the env var before invoking sub-skills).

### Token instrumentation (optional)

When `DX_TOKEN_TRACE=1`, write per-phase token deltas to `$SPEC_DIR/dev-all-tokens.tsv`:

```
phase	tokens_in	tokens_out	cumulative
1-requirements	12000	48000	60000
2-planning	2000	14000	76000
...
```

This is the source of truth for diagnosing future context regressions — without it, "Phase X is too expensive" claims are unverifiable.

### Status-table-once

The Pipeline Phase Status table (the multi-row Status grid) is emitted EXACTLY ONCE — in the Final Summary at the end of the run. Per-phase progress goes to `dev-all-progress.md` (which the orchestrator updates after each phase) and is referenced, not quoted, in chat.

Mid-run, every phase emits ONE single `Print:` line with status (e.g. `Phase 4: Build — (5/8) passed.`). Brief informational summaries (e.g. the Phase 2 Graph Context bullets, or the Phase 1 interactive review checkpoint) are allowed because they are not the Phase Status table — they are per-phase content the user needs at that moment.

If the user asks for a recap mid-run, **read `dev-all-progress.md`** and print a one-line summary derived from the file. Do not quote a prior table emission. Re-emitting the table re-anchors the prior emission in main context, doubling the token cost of every recap.

Anti-patterns:
- Echoing the Final Summary template at intermediate phase boundaries to "show progress."
- Re-printing the full table on every user `recap` / `status` request.
- Duplicating `dev-all-progress.md` content in chat instead of referencing it.

These all defeat the fork-based context discipline that the rest of the pipeline relies on.

## Progress Logging

Before starting the pipeline, count the total phases that will run (including optional ones that apply). Assign each phase a sequential number. Every phase log message MUST include the progress counter in `(current/total)` format.

Example: `Phase 4: Build & Deploy — (6/8)` means 6th phase out of 8 total.

All phases in order (max 14):

| # | Phase | Condition |
|---|-------|-----------|
| 1 | Requirements | always |
| 1.5-enrich | Project Enrichment | only if project.yaml exists |
| 1.5 | Figma Design-to-Code | only if Figma URL in story |
| 2 | Planning | always |
| 3 | Feature Branch | always |
| 3+ | AEM Baseline | only if /aem-snapshot exists + an existing component is changed + not FE-only |
| 4 | Execution | always |
| 5 | Build | always |
| 6 | Full Code Review | skipped if build failed |
| 6+ | AEM Demo Page (local) | only if build passed + component found + local AEM reachable |
| 6++ | AEM FE Verification | only if build passed + AEM MCP on localhost + Playwright available |
| 7 | Commit | skipped if build/review failed |
| 8 | Pull Request | skipped if commit failed |

The demo page on QA, the wiki page and the QA handoff come **after the merge and the QA deploy** — `/dx-post-merge <id>`. This pipeline ends at the PR.

At the start, determine which optional phases will run and calculate the total. Update the total if a phase gets skipped mid-run (e.g., build failure skips review, commit, PR).

**Progress file:** `.ai/specs/<id>-<slug>/dev-all-progress.md`, written via `../../shared/update-progress.sh` (see Progress Tracking). The script creates it on the first call. Shape:

```markdown
# Pipeline Progress — #<id>

| Phase | Status | Note |
|---|---|---|
| Requirements | done | — |
| Project Enrichment | skipped | not an AEM repo |
| Planning | in_progress | — |
| Execution | pending | — |
```

Status values: `pending` · `in_progress` · `done` · `failed` · `skipped` · `blocked` — the same set every dx skill writes, so `dx-agent-all` and a nested `dx-step-all` produce one readable file.

### Execution Methodology

If `superpowers:executing-plans` is available, invoke it before starting Phase 1 to set execution discipline.

**Fallback (if superpowers not installed):** Follow these execution principles:
- Review plan critically before starting — flag concerns with user.
- Stop immediately when blocked (don't force through).
- Mark phases in_progress → completed for tracking.
- Never start on main/master without explicit user consent.

## Progress Tracking

Follow `.ai/rules/task-progress.md` (plugin default: `rules/task-progress.md`). `dev-all-progress.md` (created below) is the source of truth — write it at every phase transition:

```bash
DX_PROGRESS_FILE="dev-all-progress.md" DX_PROGRESS_TITLE="Pipeline Progress" \
  bash "${CLAUDE_PLUGIN_ROOT}/shared/update-progress.sh" "$SPEC_DIR" "Planning" "in_progress"
```

A phase skipped at runtime gets a `skipped` row, not a deleted one — the file is the run record.

As the outermost coordinator, you are the only skill that may mirror phases into task tools. If `TaskCreate` is in this session's tool list, mirror the same phases for a live checklist (`TaskList` first to cancel stale tasks from an interrupted run). If it is absent (the default on Opus 4.8 / Sonnet 5 / Fable 5 / Mythos 5 and newer), skip that silently. Never block a phase transition on a task tool being present.

Use the phase table above to determine which phases apply. Example tasks for a typical run:

1. Requirements (fetch, DoR, explain, research, share)
2. Planning (plan, validate, resolve)
3. Feature branch
4. Execution (dx-step-all)
5. Build
6. Code review
7. Commit
8. Pull request

Add conditional phases (Figma, AEM baseline, AEM demo page, AEM FE verify) only when their conditions are met. Delete them if conditions turn out false mid-run.

## Flow

```dot
digraph agent_all {
    "Parse argument + check run-state" [shape=box];
    "Check prepared spec files" [shape=box];
    "Determine execution mode (interactive/autonomous)" [shape=box];
    "Phase 1: Requirements (fetch - dor - explain - research - share)" [shape=box];
    "Interactive: user review checkpoint" [shape=diamond];
    "project.yaml exists?" [shape=diamond];
    "Phase 1.5-enrich: Project Enrichment" [shape=box];
    "Figma URL in story?" [shape=diamond];
    "Phase 1.5: Figma Design-to-Code" [shape=box];
    "Phase 1.5a: Cross-Repo Check (pipeline mode)" [shape=box];
    "Phase 1.5b: Hub Dispatch" [shape=box];
    "Hub dispatch complete — collect results" [shape=box];
    "Phase 2: Planning (plan - validate - resolve)" [shape=box];
    "Plan valid?" [shape=diamond];
    "STOP: Plan validation failed" [shape=doublecircle];
    "Phase 2.5: Create feature branch" [shape=box];
    "Phase 3: Execution (invoke dx-step-all)" [shape=box];
    "Execution complete?" [shape=diamond];
    "STOP: Step failures" [shape=doublecircle];
    "Phase 4: Build (invoke dx-step-build)" [shape=box];
    "Build passed?" [shape=diamond];
    "Phase 4.5: Code Review (invoke dx-step-verify)" [shape=box];
    "Review passed?" [shape=diamond];
    "Phase 4.5-heal: Self-healing review (max 2 cycles)" [shape=box];
    "Heal succeeded?" [shape=diamond];
    "Phase 2.6: AEM Baseline (conditional)" [shape=box];
    "Phase 5: AEM Demo Page (local, conditional)" [shape=box];
    "Phase 5+: AEM FE Verify (conditional)" [shape=box];
    "FE verify changed code?" [shape=diamond];
    "Phase 5++: Refresh demo page" [shape=box];
    "Phase 5a: Commit (if auto-commit)" [shape=box];
    "Phase 6: Pull Request (if auto-pr)" [shape=box];
    "Final Summary" [shape=doublecircle];

    "Parse argument + check run-state" -> "Check prepared spec files";
    "Check prepared spec files" -> "Determine execution mode (interactive/autonomous)";
    "Determine execution mode (interactive/autonomous)" -> "Phase 1: Requirements (fetch - dor - explain - research - share)";
    "Phase 1: Requirements (fetch - dor - explain - research - share)" -> "Interactive: user review checkpoint";
    "Interactive: user review checkpoint" -> "project.yaml exists?" [label="continue (or autonomous)"];
    "project.yaml exists?" -> "Phase 1.5-enrich: Project Enrichment" [label="yes"];
    "project.yaml exists?" -> "Phase 1.5a: Cross-Repo Check (pipeline mode)" [label="no"];
    "Phase 1.5-enrich: Project Enrichment" -> "Phase 1.5a: Cross-Repo Check (pipeline mode)";
    "Phase 1.5a: Cross-Repo Check (pipeline mode)" -> "Phase 1.5b: Hub Dispatch";
    "Phase 1.5b: Hub Dispatch" -> "Figma URL in story?" [label="not hub mode or single repo"];
    "Phase 1.5b: Hub Dispatch" -> "Hub dispatch complete — collect results" [label="hub dispatched"];
    "Hub dispatch complete — collect results" -> "Final Summary";
    "Figma URL in story?" -> "Phase 1.5: Figma Design-to-Code" [label="yes"];
    "Figma URL in story?" -> "Phase 2: Planning (plan - validate - resolve)" [label="no"];
    "Phase 1.5: Figma Design-to-Code" -> "Phase 2: Planning (plan - validate - resolve)";
    "Phase 2: Planning (plan - validate - resolve)" -> "Plan valid?";
    "Plan valid?" -> "STOP: Plan validation failed" [label="no"];
    "Plan valid?" -> "Phase 2.5: Create feature branch" [label="yes"];
    "Phase 2.5: Create feature branch" -> "Phase 2.6: AEM Baseline (conditional)";
    "Phase 2.6: AEM Baseline (conditional)" -> "Phase 3: Execution (invoke dx-step-all)";
    "Phase 3: Execution (invoke dx-step-all)" -> "Execution complete?";
    "Execution complete?" -> "STOP: Step failures" [label="no"];
    "Execution complete?" -> "Phase 4: Build (invoke dx-step-build)" [label="yes"];
    "Phase 4: Build (invoke dx-step-build)" -> "Build passed?";
    "Build passed?" -> "Phase 4.5: Code Review (invoke dx-step-verify)" [label="yes"];
    "Build passed?" -> "Final Summary" [label="no (skip review, commit, PR)"];
    "Phase 4.5: Code Review (invoke dx-step-verify)" -> "Review passed?";
    "Review passed?" -> "Phase 5: AEM Demo Page (local, conditional)" [label="yes"];
    "Review passed?" -> "Phase 4.5-heal: Self-healing review (max 2 cycles)" [label="no"];
    "Phase 4.5-heal: Self-healing review (max 2 cycles)" -> "Heal succeeded?";
    "Heal succeeded?" -> "Phase 5: AEM Demo Page (local, conditional)" [label="yes"];
    "Heal succeeded?" -> "Final Summary" [label="no (skip commit, PR)"];
    "Phase 5: AEM Demo Page (local, conditional)" -> "Phase 5+: AEM FE Verify (conditional)";
    "Phase 5+: AEM FE Verify (conditional)" -> "FE verify changed code?";
    "FE verify changed code?" -> "Phase 5++: Refresh demo page" [label="yes"];
    "FE verify changed code?" -> "Phase 5a: Commit (if auto-commit)" [label="no"];
    "Phase 5++: Refresh demo page" -> "Phase 5a: Commit (if auto-commit)";
    "Phase 5a: Commit (if auto-commit)" -> "Phase 6: Pull Request (if auto-pr)";
    "Phase 6: Pull Request (if auto-pr)" -> "Final Summary";
}
```

## Node Details

### Parse argument + check run-state

Extract the numeric ADO work item ID from the argument. If a full URL is provided, parse the ID. If no argument, ask the user. Then check for existing run-state per the Run-State Management rules above.

### Check prepared spec files

A ticket may already have spec files: prepared ahead of the sprint by an architect (`/dx-prep`), or left by an earlier run. They are the default — continue from them instead of regenerating.

1. **Find the spec dir.** `SPEC_DIR=$(bash .ai/lib/dx-common.sh find-spec-dir <id> 2>/dev/null || true)`.
   If none is found locally, look for a pushed branch for the ticket:
   ```bash
   git fetch origin --quiet 2>/dev/null || true
   git ls-remote --heads origin | sed -n 's#.*refs/heads/##p' | grep -E "^(feature|bugfix)/<id>-" | head -1
   ```
   If one exists, check it out (`git checkout -b <branch> origin/<branch>`, or `git checkout <branch>` if it exists locally) — in interactive mode ask first — then look for the spec dir again. A prepared plan lives on that branch.
   **Linked worktree** (`git rev-parse --git-dir` differs from `--git-common-dir` — a tool such as kai runs each ticket in its own worktree): never check out here. If the current branch is that pushed branch, carry on; otherwise STOP (run record `blocked`) with `Worktree is on <current branch>, prepared branch is <branch> — open this ticket in its own worktree.`
2. **Run the check:**
   ```bash
   REVIEW_TAG=$(bash .ai/lib/dx-common.sh yaml-val dx-prep.review-tag)
   bash "${CLAUDE_PLUGIN_ROOT}/skills/dx-agent-all/scripts/prepared-check.sh" "$SPEC_DIR" "$REVIEW_TAG"
   ```
   It prints `REQ`, `PLAN`, `PLAN_BY`, `PLAN_WIKI` and `REVIEW` (see the script header for the values).
3. **Print what will be skipped**, one line per phase, before anything runs:
   ```
   Prepared: requirements ✅ · plan ✅ (prepared by someone else, wiki page ✅) · review ✅
   Phase 1 Requirements — skip if the ticket is unchanged
   Phase 2 Planning — skip, keep implement.md (pass --force to regenerate)
   ```
   Print `No prepared spec files — full run.` when `REQ=none`.
4. **Review marker** (only when `dx-prep.review-tag` is set and `PLAN=prepared`): `REVIEW=no` → print `⚠ Plan not marked reviewed (tag <review-tag> missing on the work item)`. If `dx-prep.require-review: true`, STOP in autonomous mode with that message and ask in interactive mode whether to continue.

Remember `REQ` and `PLAN` — Phase 1 and Phase 2 use them. `--force` in the arguments disables both skips.

### Determine execution mode (interactive/autonomous)

Check if the user specified a mode. If "autonomous", "auto", or "hands-free" was used, set autonomous mode. Otherwise default to interactive.

### Phase 1: Requirements (fetch - dor - explain - research - share)

**Prepared requirements (`REQ=prepared`, no `--force`):** first check whether the ticket changed since the specs were written — run only the deterministic fetch (same flags as `/dx-req` Phase 1 step 2, with the existing spec dir as the last argument):
```bash
ORG=$(bash .ai/lib/dx-common.sh yaml-val scm.org)
PROJ=$(bash .ai/lib/dx-common.sh yaml-val scm.project)
REL_RE=$(bash .ai/lib/dx-common.sh yaml-val dx-req.release-tag-regex)
REL_N=$(bash .ai/lib/dx-common.sh yaml-val dx-req.related-comments)
node .ai/lib/fetch-raw-story.js ${REL_RE:+"--release-tag-regex=$REL_RE"} ${REL_N:+"--related-comments=$REL_N"} \
  "$ORG" "$PROJ" <id> "$SPEC_DIR" | grep -E '^(SKIPPED|PRESEEDED|fetch-raw-story: wrote)'
```
Jira (`tracker.provider: jira`) has no fetch script: compare the issue's `updated` timestamp with the `raw-story.md` provenance `created` date instead.
`SKIPPED` or `PRESEEDED` → print `Phase 1: Requirements — (<N>/<total>) skipped (prepared, ticket unchanged).` and go to the next node. `wrote` → the ticket changed: run `/dx-req` as below (its phases are idempotent and update only what the change affects).

Otherwise invoke `Skill(/dx-req <id>)` (context: fork) — this runs the full requirements pipeline (fetch, DoR, explain, research, share) in a forked subagent. Spec files land in `.ai/specs/<id>-<slug>/`. Do NOT echo file content to chat — the user reads them on demand.

Print: `Phase 1: Requirements — (<N>/<total>) complete.`

**Interactive mode:** Print:
```markdown
## Phase 1: Requirements — (<N>/<total>) Complete

Review the spec documents in `.ai/specs/<id>-<slug>/`:
1. `dor-report.md` — review DoR gaps + blocking questions, send to BA
2. `explain.md` — are the requirements accurate?

Type "continue" to proceed to planning, or adjust the specs first.
```

Wait for user confirmation before continuing.

**Autonomous mode:** Continue immediately.

### Interactive: user review checkpoint

In interactive mode, wait for user confirmation after Phase 1. In autonomous mode, pass through immediately.

### project.yaml exists?

Check if `.ai/project/project.yaml` exists. If yes, proceed to Project Enrichment. If no, skip to Cross-Repo Check.

### Phase 1.5-enrich: Project Enrichment

**Guard:** `.ai/project/project.yaml` exists.

Run enhanced `/dx-ticket-analyze` (which now includes AEM enrichment — market detection, file resolution, page finding).

Invoke `Skill(/dx-ticket-analyze <id>)`.

This is **non-fatal** — if enrichment times out or fails, continue with a warning. Project enrichment is additive context only, not a pipeline gate.

Print: `Phase 1.5-enrich: Project Enrichment — (<N>/<total>) <done|skipped|WARN: timed out>.`

**If `.ai/project/project.yaml` does not exist:** Skip silently. Print: `Phase 1.5-enrich: Project Enrichment — skipped (no project.yaml).`

### Phase 1.5a: Cross-Repo Scope (pipeline mode)

In pipeline mode there is **no peer-to-peer delegation** — the central KAI-HUB
router decides which repos a work item touches and queues this worker once per
repo (passing `targetRepo`). So this worker only ever implements the one repo it
was pointed at.

This phase's only job is to **document** cross-repo scope so the hub's
`dx-discover-repos` skill can read it. If `DX_PIPELINE_MODE` is set:

1. Find the spec directory: `.ai/specs/<id>-*/`
2. Ensure `research.md` carries a `## Cross-Repo Scope` section listing every
   repo the work touches (repo **aliases** in the first column). The discovery
   cascade (tier 2) consumes this table.

Do NOT write `delegate.json` or queue any pipeline — continue normally with the
local implementation. If `DX_PIPELINE_MODE` is not set: skip this phase.

Read `../../shared/repo-discovery.md` for the detection contract and the hub flow.

### Phase 1.5b: Hub Dispatch

Read `../../shared/hub-dispatch.md` for hub detection logic.

**Skip this phase if:**
- `DX_PIPELINE_MODE` is set (pipeline mode took precedence in Phase 1.5a)
- Hub mode is not active (no `hub.enabled: true` or cwd is not `.hub/`)

**If hub mode is active:**

Print: `Hub mode detected. Use /dx-hub-dispatch <ticket-id> to dispatch this ticket to repo terminals.` STOP.

Hub dispatch is handled by the dedicated `/dx-hub-dispatch` skill, which opens independent VS Code terminals for each repo. Individual skills no longer dispatch directly.

### Figma URL in story?

After Phase 1 completes, check the raw-story.md for Figma URLs matching `figma.com/design/`. If found, proceed to Figma Design-to-Code. If not, skip to Planning.

### Phase 1.5: Figma Design-to-Code

**Guard:** Figma URL found in raw-story.md matching `figma.com/design/`.

Runs the full Figma workflow (extract, prototype, verify).

Invoke `Skill(/dx-figma-all <id>)`.

**If no Figma URL found:** Skip silently. Print: `Phase 1.5: Figma Design-to-Code — (<N>/<total>) skipped (no Figma URL in story).`

**If succeeds:** Print: `Phase 1.5: Figma Design-to-Code — (<N>/<total>) extract + prototype + verify complete.`

**If Figma MCP fails:** Print warning but continue — Figma context is optional. Print: `Phase 1.5: Figma Design-to-Code — (<N>/<total>) WARN: Figma workflow failed (<reason>). Continuing without design reference.`

### Phase 2: Planning (plan - validate - resolve)

**Graph context (optional):** Before invoking the planner, check if decision lineage exists from previous tickets:

```bash
find .ai/graph/edges/ -name "*.yaml" -type f 2>/dev/null | head -20
```

If edge files exist, scan for `verified-by` edges — these indicate decisions that were confirmed by code review. Print a brief summary for the user:

```markdown
### Graph Context
- **Decision nodes:** <count> across <ticket-count> tickets
- **Verified decisions:** <count> (confirmed by code review)
- Patterns available: <count> in `.ai/graph/nodes/patterns/`
```

This is informational only — dx-plan itself reads patterns and decisions during planning. The summary helps the user understand how much cross-ticket knowledge is available.

If no edge files exist (new project or early tickets), skip silently.

**Prepared plan (`PLAN=prepared` or `in-progress`, no `--force`):** do NOT invoke `/dx-plan` — keep `implement.md` as prepared. Still invoke `/dx-plan-validate` below: if Phase 1 picked up a ticket change, validation shows where the plan no longer covers the requirements. On `fail`, do not regenerate the plan — STOP with `Prepared plan no longer matches the requirements. See validation-report.md, then re-run /dx-prep <id> or /dx-agent-all <id> --force.` Print `Phase 2: Planning — (<N>/<total>) prepared plan kept (validated).` `PLAN=done` → all steps are done; skip to Phase 4.

Otherwise invoke `Skill(/dx-plan <id>)` (context: fork). The plan is written to `$SPEC_DIR/implement.md`; the design-rationale summary is written to `$SPEC_DIR/plan-thinking.md`. Do NOT echo plan content to chat — reference the files instead.

Then invoke `Skill(/dx-plan-validate <id>)` (context: fork).

The skill writes its full report to `$SPEC_DIR/validation-report.md` and returns a `## Return` block with `verdict: pass | warn | fail`.

- On `verdict: pass` — continue to Phase 2.5.
- On `verdict: warn` — continue (warnings are non-blocking) OR invoke `Skill(/dx-plan-resolve <id>)` if the user is in interactive mode and chooses to resolve.
- On `verdict: fail` — invoke `Skill(/dx-plan-resolve <id>)` and re-validate. If still `fail` after resolve, STOP with: "Plan validation failed. See `$SPEC_DIR/validation-report.md`."

Do NOT echo `validation-report.md` to chat — the user reads it on demand.

Print: `Phase 2: Planning — (<N>/<total>) complete.`

**Interactive mode:** Print the plan summary. If validation passed (with or without resolved risks), **auto-continue** to Phase 3. Only pause on FAIL.

**Autonomous mode:** Continue if validation passed.

### Plan valid?

Check the plan-validate result. If FAIL, stop. If PASS (with or without warnings), continue to feature branch creation.

### STOP: Plan validation failed

```bash
rm -f .ai/run-context/orchestrating.flag
```

Terminal state. Print the validation report and instruct: "Plan validation failed. Fix implement.md and run `/dx-plan-validate` to retry."

### Phase 2.5: Create feature branch

Before any code changes, create and switch to a feature branch using the shared script:

```bash
bash .ai/lib/ensure-feature-branch.sh .ai/specs/<id>-<slug>
```

The script:
- No-ops if already on this ticket's branch (`feature/<id>-…`, `bugfix/<id>-…` or `bugfix/<id>`)
- Otherwise switches to or creates `feature/<id>-<slug>` — except in a linked worktree; when leaving another ticket's branch, a new branch starts from `origin/<scm.base-branch>`
- In a linked worktree (`git rev-parse --git-dir` ≠ `--git-common-dir`) on any branch that is not this ticket's: checks nothing out and exits **3**, printing the current and expected branch. STOP (run record `blocked`, `--next` the message's advice) — the worktree belongs to another ticket
- Saves the branch name to `.ai/specs/<id>-<slug>/.branch` for downstream skills

Print: `Phase 2.5: Feature Branch — (<N>/<total>) <BRANCH> (<BRANCH_ACTION>)`

**This is a hard gate** — do not proceed to Phase 3 until confirmed on a feature branch.

### Phase 2.6: AEM Baseline (conditional)

Runs **before** execution, so the snapshot is the state before this story's code reaches local AEM (Phase 4 deploys it).

**Guard:** ALL of:
1. `/aem-snapshot` skill exists
2. `research.md` / `implement.md` name a component that already exists (a new component has nothing to snapshot)
3. Changes are NOT FE-only (FE-only changes don't touch the dialog or content)

Invoke `/aem-snapshot <component>` (context: fork). It writes `aem-before.md`; `/aem-demo-page --local` diffs the dialog against it in Phase 5. If it reports the component is not on AEM, record `skipped` and continue — Phase 5 does not depend on it.

Print: `Phase 2.6: AEM Baseline — (<N>/<total>) <captured|skipped>.`

### Phase 3: Execution (invoke dx-step-all)

Invoke `Skill(/dx-step-all <id>)` (context: fork). The skill writes per-step status to `$SPEC_DIR/dev-all-progress.md` and returns a `## Return` block when complete.

Skill invocations are blocking — the orchestrator does NOT poll mid-execution. After the skill returns, **read `$SPEC_DIR/dev-all-progress.md`** for heal cycles, and take step counts from `implement.md` via `plan-state.sh` — the progress file can say `done` for a step `implement.md` still has `pending`, and `/dx-pr` reads `implement.md`:

```bash
# Phase rows and step rows share this file, so anchor on the "<n>: <title>"
# step-row shape — a bare "| done " also matches completed phase rows.
# `grep -c` already prints 0 when nothing matches, but exits 1 doing it — so
# `|| true` keeps the count a single line ( `|| echo 0` appends a second "0" ).
PLAN_STATE=$(bash "${CLAUDE_PLUGIN_ROOT}/data/lib/plan-state.sh" "$SPEC_DIR")
DONE=$(printf '%s\n' "$PLAN_STATE" | sed -n 's/^steps_done=//p')
TOTAL=$(printf '%s\n' "$PLAN_STATE" | sed -n 's/^steps_total=//p')
OPEN=$(printf '%s\n' "$PLAN_STATE" | sed -n 's/^open=//p')
P_DONE=$(grep -cE "^\| [0-9]+:.*\| done \|" "$SPEC_DIR/dev-all-progress.md" || true)
# Heal cycles live in the note column — anchor there so a step whose *title*
# says "healing" is not counted.
HEAL=$(grep -cE "^\|[^|]*\|[^|]*\|[^|]*healing" "$SPEC_DIR/dev-all-progress.md" || true)
echo "Phase 3: Execution — $DONE/$TOTAL steps done in implement.md; $HEAL heal cycles"
[ -n "$OPEN" ] && echo "  open in implement.md: Step $OPEN (dev-all-progress.md says $P_DONE done)"
```

If the Return verdict is `fail`, STOP and report. If `pass`, continue to Phase 4.

Do NOT echo the table from `dev-all-progress.md` to chat — reference the file in your one-liner.

Print: `Phase 3: Execution — (<N>/<total>) all steps executed.`

### Execution complete?

"yes" only when `plan-state.sh` reports `steps_open=0` (and `steps_total` ≥ 1). The `## Return` verdict and `dev-all-progress.md` do not count — if they say done while `implement.md` has open steps, the answer is "no".

On a mismatch where the work for a step is committed but its `**Status:**` was not updated, do not hand-edit the statuses to `done`: re-invoke `Skill(/dx-step-all <id>)` once — dx-step resumes an `in-progress` / `pending` step, sees the change in place, and marks it. If steps are still open after that, take "no".

### STOP: Step failures

```bash
rm -f .ai/run-context/orchestrating.flag
```

Terminal state. Report the open step ids from `plan-state.sh` and suggest: "Run `/dx-step-all` to retry execution." Run result: `failed`, `--metric fail_at="Execution"`. Do not commit or push.

### Phase 4: Build (invoke dx-step-build)

Invoke the `/dx-step-build` skill. It has `context: fork` — build commands, error diagnosis, and fix loops all run in an isolated context (max 6 fix attempts). Only the final pass/fail result returns here.

**If build succeeds:**
- Print: `Phase 4: Build — (<N>/<total>) passed.`
- Continue to Phase 4.5.

**If build fails after 6 fix attempts:**
- Print: `Phase 4: Build — (<N>/<total>) FAILED after 6 attempts.`
- **Do NOT stop** — skip Phase 4.5 (no review of broken code) and skip Phase 5a (no commit). Continue to Final Summary with the failure recorded.

### Build passed?

If build passed, continue to code review. If build failed, skip review/commit/PR and go to Final Summary.

### Phase 4.5: Code Review (invoke dx-step-verify)

**Guard:** Phase 4 (build) passed — code review on broken code is not useful.

Invoke the `/dx-step-verify` skill. It has `context: fork` — the full review-fix loop (git diffs, file reads, code-reviewer subagent, rebuilds) all runs in an isolated context. Only the final verdict and summary returns here.

**This phase is always autonomous** — no interactive pause regardless of mode. Print the review summary from the skill's return, then:

**If PASSED** — confirm dx-step-verify recorded it: run `plan-state.sh "$SPEC_DIR"`. If it prints `verified=false`, the verify fork passed but did not flip the provenance — apply it now, since the verdict is in hand:

```bash
bash "${CLAUDE_PLUGIN_ROOT}/data/lib/plan-state.sh" "$SPEC_DIR" --mark-verified
```

Only on a PASSED verdict — never to get past a failed or skipped review. Then print: `Phase 4.5: Code Review — (<N>/<total>) passed in <C> cycles.` Continue to Phase 5 (AEM Demo Page).
**If FAILED** (issues remain after 3 cycles) — go to Phase 4.5-heal (self-healing).

### Review passed?

If review passed, continue to the AEM Demo Page. If failed, go to self-healing.

### Phase 4.5-heal: Self-healing review (max 2 cycles)

Track healing cycles. Max 2 healing cycles at this level.

**Step 1:** Invoke step-fix in heal mode with the review failure context.

Invoke `Skill(/dx-step-fix)` with healing context:
```
/dx-step-fix .ai/specs/<id>-<slug> --heal --failure-type review-failed
```

dx-step-fix runs forked. Its `## Return` block is a checkpoint — read the `verdict` and carry on with this phase:
- **`unrecoverable`** (`verdict: fail`) → print: `Phase 4.5-heal: Unrecoverable after healing. Human intervention needed.` Skip Phase 5a. Continue to Final Summary.
- **`healed`** (`verdict: warn`) → continue to Step 2.

**Step 2:** Execute the new corrective steps.

Invoke `/dx-step-all <id>` via Skill tool — skip commits, only run pending steps (the newly created R* steps).

**Step 3:** Rebuild.

Invoke the `/dx-step-build` skill (context: fork).

If build fails → print: `Phase 4.5-heal: Build failed after healing. Human intervention needed.` Skip Phase 5a. Continue to Final Summary.

**Step 4:** Re-review.

Invoke the `/dx-step-verify` skill (context: fork).

If PASSED → apply the same `verified` confirmation as a first-pass PASS (above), then print: `Phase 4.5: Code Review — (<N>/<total>) passed after healing cycle <H>.` Continue to Phase 5 (AEM Demo Page).
If FAILED and healing cycle < 2 → repeat Phase 4.5-heal from Step 1.
If FAILED and healing cycle = 2 → print: `Phase 4.5: Code Review — (<N>/<total>) FAILED after 2 healing cycles.` Skip Phase 5a. Continue to Final Summary.

### Heal succeeded?

If healing produced a passing review, continue to the AEM Demo Page. If healing failed or was unrecoverable, skip commit/PR and go to Final Summary.

### Phase 5: AEM Demo Page (local, conditional)

**Guard:** ALL of:
1. Phase 4 (Build) passed — the change is deployed to local AEM
2. `/aem-demo-page` skill exists (dx-aem installed)
3. A component was identified in `research.md` or `implement.md`
4. Local AEM author is reachable (`aem.author-url`, default localhost)

Invoke `Skill(/aem-demo-page <id> --local)` (context: fork). It reuses the best page with the component (creates one only for a new component), configures it, diffs the dialog against `aem-before.md` when Phase 2.6 ran, and saves the dialog (if changed) and preview screenshots to `demo/local/`. Its page path is reused on QA after the merge.

**If it reports a dialog regression** (a field removed that the plan does not remove): pause in interactive mode and report; in autonomous mode record it as a warning and continue.

Print: `Phase 5: AEM Demo Page — (<N>/<total>) <page path> (<created|reused>) | skipped | failed: <reason>.`

### Phase 5+: AEM FE Verify (conditional)

**Guard:** ALL of:
1. Phase 4 (Build) passed
2. AEM MCP is connected to localhost (`aem.author-url` contains `localhost`)
3. Playwright MCP is available
4. A component was identified in research.md or implement.md

Invoke `/aem-fe-verify` skill (context: fork). It reads the page from `demo/demo-page.md` (it reports BLOCKED when Phase 5 set up no page — record `skipped`), screenshots the component in `wcmmode=disabled`, compares against Figma reference (if available) or requirements, and fixes gaps in a loop.

**Decision tree:**
- **PASS** → continue
- **PASS WITH MINOR GAPS** → warn but continue (minor gaps are acceptable)
- **NEEDS ATTENTION** → warn but continue (not a hard gate — fix loop already attempted 3 iterations)
- **BLOCKED** → warn and continue (AEM not on localhost, MCP unavailable)

Print: `Phase 5+: AEM FE Verification — (<N>/<total>) <PASS|PASS WITH MINOR GAPS|NEEDS ATTENTION|BLOCKED|skipped>.`

### FE verify changed code?

"yes" when `/aem-fe-verify` reports `Code changed: yes` (a fix iteration ran and redeployed). Then the Phase 5 screenshots show the old rendering.

### Phase 5++: Refresh demo page

Invoke `Skill(/aem-demo-page <id> --local)` again — the page is reused and only the screenshots are re-captured.

Print: `Phase 5++: Demo page refreshed — (<N>/<total>).`

### Phase 5a: Commit (if auto-commit)

**Guard:** Phase 4 (build) AND Phase 4.5 (code review) both passed, AND `plan-state.sh "$SPEC_DIR" --require-ready` exits 0. If any fails, skip entirely — do not commit broken, unreviewed or half-recorded work. The commit must carry `implement.md` with every step `done` and `verified: true`, or the pushed branch tells the next reader (and `/dx-pr`) that the work is not finished.

Read `.ai/config.yaml` and check the **preferences** section for `auto-commit` (fallback: legacy `auto_commit`):
- **If `true`:** Invoke `Skill(/dx-pr-commit)` (context: fork).
  Print: `Phase 5a: Commit — (<N>/<total>) committed.`
- **If `false` or not found:** Print: `Phase 5a: Commit — (<N>/<total>) skipped (auto-commit disabled).`

### Phase 6: Pull Request (if auto-pr)

**Guard:** Phase 5a (commit) completed successfully and `plan-state.sh` still reports `pr_ready=yes`. If commit was skipped or any prior phase failed, skip entirely.

Read `.ai/config.yaml` and check the **preferences** section for `auto-pr` (fallback: legacy `auto_pr`):
- **If `true`:** Invoke the `/dx-pr` skill to create the pull request automatically.
  Print: `Phase 6: Pull Request — (<N>/<total>) PR created.`
- **If `false` or not found:** Print: `Phase 6: Pull Request — (<N>/<total>) skipped (auto-PR disabled).`

### Final Summary

```bash
rm -f .ai/run-context/orchestrating.flag
```

```markdown
## Pipeline Complete: #<id>

**<Title>**
**Branch:** `feature/<id>-<slug>`

| Phase | Status | Details |
|-------|--------|---------|
| Requirements | Done | <N> docs generated |
| Project Enrichment | Done/Skip | <N> files, <P> pages / skipped (no project.yaml) |
| Figma Design-to-Code | Done/Skip | Extract + prototype + verify / skipped (no URL) |
| Planning | Done | <N> steps planned |
| Execution | Done | <N> steps completed |
| AEM Baseline | Done/Skip | snapshot captured / skipped (new component or FE-only) |
| Build | Pass/Fail | passed / failed after 6 attempts |
| Full Code Review | Pass/Skip | PASSED in <N> cycles (+ <H> healing) / skipped (build failed) |
| AEM Demo Page | Done/Skip | <local page path>, <N> screenshots / skipped |
| AEM FE Verification | Done/Skip | PASS / PASS WITH MINOR GAPS / NEEDS ATTENTION / skipped |
| Commit | Done/Skip | committed / skipped (build/review failed or auto-commit off) |
| Pull Request | Done/Skip | PR created / skipped (auto-PR off or prior failure) |

Review the results above.
If build failed, fix the issues and run `/dx-step-build` to retry.
If review failed after fixing, run `/dx-step-fix` manually to diagnose, then `/dx-step-verify`.
If auto-PR was off, create PR manually with `/dx-pr`.
After the PR is merged and deployed to QA: `/dx-post-merge <id>` — QA demo page, wiki page, QA handoff.
```

## Validation Gates

| After Phase | Gate | Fail Action |
|------------|------|-------------|
| Phase 1 (Requirements) | `explain.md` and `research.md` exist in spec directory | STOP — "Requirements phase incomplete." |
| Phase 2 (Planning) | `implement.md` exists with ≥1 step | STOP — "Planning failed." |
| Phase 3 (Execution) | `plan-state.sh` reports `steps_open=0` (`implement.md`, not `dev-all-progress.md`) | STOP — "Execution incomplete: N steps remain." |
| Phase 4.5 (Review) PASS | `plan-state.sh` reports `verified=true` (or `none`) | Apply `--mark-verified` (PASS only) |
| Before commit / run result `done` | `plan-state.sh --require-ready` exits 0 | Skip commit/PR; run result `blocked` with the `reason=` line |
| Phase 4 (Build) | Build command exits 0 | Enter fix loop (max 6 attempts), then STOP if still failing |
| Phase 4.5 (Review) | Review verdict is not CHANGES REQUESTED (after fix cycle) | STOP — "Code review failed after fix attempts." |
| Phase 5a (Commit) | Git commit created, branch pushed | WARN — PR creation skipped but work is committed |

## Examples

1. `/dx-agent-all 2416553` — Runs the full pipeline in interactive mode: Requirements (fetch, DoR check, explain, research, share) with a review checkpoint, Planning (plan + validate + resolve), Feature Branch creation, Execution (all plan steps), Build verification, Code Review with auto-fix, Commit, and PR creation. Pauses after requirements for human review.

2. `/dx-agent-all 2416553 autonomous` — Runs the entire pipeline without pausing for review. Only stops on errors (build failure, plan validation failure). Produces a final summary table showing all phase statuses.

3. `/dx-agent-all 2435084` (AEM project with Figma) — Detects a Figma URL in the story, runs `/dx-figma-all` (extract + prototype + verify), takes the AEM Baseline snapshot before execution, sets up the local demo page with dialog and preview screenshots after the build, verifies the rendering against Figma, and ends at the PR (docs and QA handoff come later with `/dx-post-merge`).

## Troubleshooting

- **Pipeline stops at "Plan validation failed"**
  **Cause:** The generated plan doesn't cover all requirements, has dependency order issues, or has scope creep.
  **Fix:** Review the validation report, fix `implement.md` in the spec directory, and run `/dx-plan-validate` to retry. Then resume with `/dx-step-all`.

- **Build fails after 6 fix attempts**
  **Cause:** The implementation has a fundamental issue that auto-fix can't resolve (missing dependency, architectural mismatch).
  **Fix:** The pipeline skips commit and review but continues to the final summary. Fix the build issue manually, then run `/dx-step-build` to retry.

- **Code review fails after healing cycles**
  **Cause:** Critical issues remain that require architectural changes beyond what the auto-healer can address.
  **Fix:** Review the "Remaining Issues" in the output, fix manually, then run `/dx-step-verify` to re-validate.

## Error Handling

If any phase fails:
1. Print which phase failed and the error
2. Print which phases succeeded
3. Suggest the specific skill to re-run: "Run `/dx-step-all` to retry execution"
4. STOP — don't continue past a failed phase (exception: Phase 4 build failure skips commit and review but continues to Final Summary)

## Rules

- **Coordinator only** — never implement anything yourself
- **Phase dependencies are strict** — can't plan without requirements, can't execute without a plan
- **Interactive by default** — always pause for review unless explicitly told otherwise
- **Clean error reporting** — if something fails, clearly state what and suggest the fix
- **Don't retry failed phases** — report and let the user decide
- **Ignore skill "Next steps"** — skills print "Next steps" for standalone usage; as orchestrator, always continue to the next pipeline step regardless

## Platform Compatibility

This skill uses `Skill()` tool calls which work on both Claude Code and Copilot CLI.

**Copilot CLI / VS Code Chat fallback:** If subagent skill invocation fails, run the skills manually in sequence:
1. `/dx-req <id>` — requirements (fetch, DoR, explain, research, share)
2. `/dx-plan <id>` — generate implementation plan
3. `/dx-plan-validate <id>` — validate plan
4. `/dx-step-all <id>` — execute all steps (or run `/dx-step` per step)
5. `/dx-step-build` — build and verify
6. `/dx-step-verify` — full code review
7. `/dx-pr-commit` — commit changes
8. `/dx-pr` — create pull request
