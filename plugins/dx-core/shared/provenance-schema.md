# Provenance Schema for Spec Output Files

Every Markdown file written to `.ai/specs/<id>-<slug>/` (or `.ai/pr-reviews/`) MUST include a provenance frontmatter block as the very first content, before the `# Heading`.

## Schema

```yaml
---
provenance:
  agent: <skill-name>        # The skill that produced this file (e.g., dx-plan, dx-req, aem-snapshot)
  model: <model-tier>        # opus | sonnet | haiku — from the skill's own model configuration
  created: <ISO-8601>        # Timestamp when the file was written (e.g., 2026-04-05T14:30:00Z)
  confidence: <level>        # high | medium | low — see definitions below
  verified: false            # Set to true ONLY by dx-step-verify on PASS
---
```

## Field Rules

1. **agent** — Use the skill name exactly as it appears in the skill's frontmatter `name:` field. If a coordinator skill dispatched you (e.g., `dx-req` invokes `/dx-dor`), use the executing skill's name, not the coordinator's.
2. **model** — Use the model you are currently running as (check your own skill frontmatter `model:` field, or the agent's `model:` field if running as a subagent). If no model is specified, use `sonnet` (the default tier). **Do not hardcode** — always reflect the actual model executing the skill. Use `script` only when the file was produced entirely by a deterministic helper with no LLM in the loop (e.g. `.ai/lib/fetch-raw-story.js` writes `raw-story.md` directly from ADO MCP responses).
3. **created** — ISO-8601 timestamp with timezone. Use the current time when writing the file.
4. **confidence** — Self-assessed by the producing skill. See definitions below.
5. **verified** — Always `false` when first written. Only `dx-step-verify` sets this to `true` after all verification phases pass. If the file has no provenance block (pre-migration), skip the update.

## Confidence Levels

| Level | Meaning | Examples |
|-------|---------|---------|
| **high** | Based on verified sources — fetched data, actual codebase search results, passing tests | `raw-story.md` (ADO/Jira fetch), `research.md` (codebase search), `aem-before.md` (AEM query) |
| **medium** | Involves synthesis or interpretation of source material | `explain.md` (requirements distillation), `implement.md` (planning), `share-plan.md` (non-technical summary) |
| **low** | Speculative or based on incomplete data — degraded mode, missing prerequisites | Any output produced when prerequisite files are missing or agents failed partially |

**Downgrade rule:** If a skill operates in degraded mode (missing prerequisites, partial agent failures), downgrade confidence by one level from the default.

## Example

```yaml
---
provenance:
  agent: dx-plan
  model: opus
  created: 2026-04-05T14:30:00Z
  confidence: medium
  verified: false
---
# Implementation Plan: WORK-1234 — Add User Profile
...
```

## Consuming Provenance

### Writers (modify provenance)

- **dx-step-verify** — On PASS, set `verified: true` in `implement.md` with `data/lib/plan-state.sh <spec-dir> --mark-verified` (touches only the leading frontmatter).
- **dx-agent-all** — Backstop only: after a PASSED `/dx-step-verify` verdict, if `plan-state.sh` still reports `verified=false`, applies the same `--mark-verified`. Never on a failed or skipped review.
- **dx-step** — When updating step status in `implement.md`, preserve the provenance frontmatter block unchanged.

### Readers (act on provenance, do not modify)

- **dx-plan** — Reads `research.md` and `explain.md` provenance before generating a plan:
  - Warns on `confidence: low` (suggests re-running `/dx-req`)
  - Notes `model: haiku` research (may need higher-tier re-run for complex features)
  - **Confidence propagation:** Uses the lowest input confidence as the ceiling for `implement.md` provenance — a plan is only as reliable as its inputs.

- **dx-pr** — Reads `implement.md` provenance before creating a PR:
  - **Hard gate:** If `verified: false`, blocks PR creation (requires `/dx-step-verify` first)
  - **Soft warning:** If `confidence: low`, advises reviewers to scrutinize carefully
  - **PR enrichment:** Adds a Provenance section to the PR description (confidence, verification status, model tier)

- **dx-step-verify** — Reads `implement.md` and `research.md` provenance before review:
  - Flags low-confidence upstream inputs in the pre-review output
  - Passes upstream confidence to the code review subagent so it applies extra scrutiny to low-confidence plans

### Pre-migration files

Files without a `provenance:` frontmatter block (created before provenance was added) are treated as unknown confidence. Consumer skills skip provenance checks for these files — they never block on missing provenance.

## Non-Markdown Files

JSON output files (e.g., `qa.json`) do not use YAML frontmatter. If provenance is needed for JSON files in the future, add a top-level `"provenance": {}` key.
