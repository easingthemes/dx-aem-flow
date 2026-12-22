# TODO — kai-factory (companion project that watches dx flows)

## What kai-factory is

**Added:** 2026-12-22

kai-factory (working name) is a separate project, in progress and not public yet. It tracks and improves dx flows, the way a "software factory" does (Warp Factories was the model). dx runs the flows. kai-factory watches them, scores them, and proposes changes to dx. It may later be split from a wider personal dashboard. Name and scope are not final.

**Boundary.**
- kai-factory only **reads** what dx leaves on disk and **proposes** changes.
- It never edits this repo, a consumer repo or a consumer's `.ai/config.yaml`.
- The one thing it sends here is an anonymized `[kai report]` issue or comment, on a human click per issue. For examples, see issues #289 and #312.

**What it reads (the contract dx must keep stable):**

| dx output | Used for |
|-----------|----------|
| `.ai/run-results/<skill>-<id>.json` + `.running.json` (`shared/run-result.md`, `docs/reference/run-result.md`) | outcome (done / blocked / failed / interrupted), `metrics`, `env` (dx version, engine, mode), `branch`, `cwd` |
| progress files in `.ai/specs/<id>-*/` (`shared/update-progress.sh`) | the step a run reached or stopped in |
| CLI session event logs (event types and tool names only, no text) | turns, tool-call patterns, loops, interventions |
| ADO data the developer already fetches | PR merged, autonomy, review thread status |

**Current focus: local, manual runs.** A developer starts dx flows on their own machine, and kai-factory watches them there. The remote paths (ADO pipelines, Lambda router) are deferred until the local flow is solid. That includes TODO-216 (webhook idempotency) and TODO-100 (OTel pilot). kai-factory takes the place of a generic tracing backend (OTel, LangSmith) for now.

**Rule for this repo:** a change to the run-result schema, progress-file format, skill or phase names is a breaking change for kai-factory. Note it in the commit body.

## Findings from kai reports → where they are tracked

| Finding (issue #312 and its updates) | Tracked in |
|--------------------------------------|------------|
| `dx-pr-answer` done in 0% of runs, phase unknown | TODO-293 |
| `dx-prep` unknown-host tool call in most runs | TODO-294 |
| `dx-pr-review` / `dx-agent-all` repeat the same call 3+ times; force-push | TODO-295 |
| `dx-prep` runs report no finished step | TODO-305 (below) |

## dx-prep runs report no finished step

**Added:** 2026-12-22
**Problem:** In kai reports, `dx-prep` runs end `done` but show "steps 0/N" and "last finished phase: unknown". Either the progress rows are not written while the run goes, or they are written under names or in a file kai-factory does not find. Without step rows, nobody can tell where a dx-prep run spent its time or where it stopped.
**Scope:** `plugins/dx-core/skills/dx-prep/SKILL.md` (start at `--progress-file req-progress.md`, about line 157), `plugins/dx-core/shared/update-progress.sh`, `plugins/dx-core/shared/run-result.md` § 2.
**Done-when:** A local `/dx-prep <id>` run on a test project leaves `.ai/specs/<id>-*/req-progress.md` with one row per step and every row ending `done` or `skipped`. Then the next kai report shows a known last phase for dx-prep, not `unknown`.
**Approach:** Run dx-prep once in a test project and look at the spec folder. Check that each step is marked `in_progress` before it starts, including the nested skills (`dx-req`, `dx-dor`, …: one row each in the caller's file). Check also that the file name matches the one passed to `--progress-file`.
