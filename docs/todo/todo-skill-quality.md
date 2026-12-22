# Periodic skill quality run

`scripts/skill-quality.sh` checks the plugin prompts every few months, or after a big change (new model generation, large refactor). It runs locally on purpose: every run uses Claude, so it stays out of CI.

| Layer | What it finds | Cost | How |
|---|---|---|---|
| Validators and suites | broken structure and scripts | free | `bash scripts/test.sh --all` |
| Prompt audit | stale facts, conflicts, dated prompting | ~$3 per group, 12 groups | `scripts/skill-quality.sh --all` |
| Evals | wrong skill behaviour | ~$0.15 per case run | `--evals` or `--evals-only`, off by default |

Costs are list prices reported by Claude Code (measured 2026-12-22: `hub` audit $2.83, 200 s; two eval cases $0.18 and $0.13). On a subscription they count against plan limits.

## Procedure

1. `bash scripts/test.sh --all`, then `scripts/skill-quality.sh --all` (later runs: `--since <last audited release tag>`). If a usage limit stops it, repeat with `--resume <dir>`.
2. Read `<group>/report.md`. Apply what you accept with `git apply <group>/proposed.patch`, one PR per plugin.
3. If a patch touches a skill that has an eval, run `--evals-only --eval-runs 3` before and after it.
4. Record a declined finding under "Declined findings" in `docs/reference/skill-audit-prompt.md`, so the next run skips it. Turn accepted `flag` items into TODO rows.

## First full audit run

**Added:** 2026-12-22
**Problem:** Only `dx-hub` has been audited (the trial run). The other 11 groups may hold the same kind of stale facts.
**Scope:** all groups listed by `scripts/skill-quality.sh`.
**Done-when:** every group has a `report.md` from one run, its accepted edits are merged, and declined findings are listed in `docs/reference/skill-audit-prompt.md`.
**Approach:** `hub` first, then `automation`, `aem`, then the `core-*` groups. Roughly $35 list price in total, so split it over several plan windows with `--group` or `--resume`.

## One eval per plugin

**Added:** 2026-12-22
**Problem:** Evals exist only for dx-core (3 suites), so an audit patch in dx-hub, dx-aem or dx-automation cannot be checked for a behaviour change.
**Scope:** new cases under `plugins/dx-hub/evals/`, `plugins/dx-aem/evals/`, `plugins/dx-automation/evals/`; more in `plugins/dx-core/evals/`.
**Done-when:** `scripts/skill-quality.sh --all --list` shows at least one suite for each of the four plugins, and each suite's README records one run where a known-bad input failed.
**Approach:** Fixtures with a known answer and regex or `file_exists` graders, in this order:

1. `dx-pr-review`: a diff with one planted bug and correct distractors. Highest use, and recall is easy to measure.
2. `dx-step`: a one-step plan. The step is done, and nothing outside it changed.
3. `dx-discover-repos`: tier-3 routing, plus a story that matches no repo (TODO-252).
4. `aem-component`: a component lookup in a fixture repo, no live AEM.
5. `auto-doctor`: a config with one planted fault.

## Compare runs over time

**Added:** 2026-12-22
**Problem:** Each run stands alone. Nothing shows whether an eval score moved since the last run, or which commit was audited last.
**Scope:** `scripts/skill-quality.sh`, a committed history file.
**Done-when:** `scripts/skill-quality.sh --compare <old-dir> <new-dir>` prints score changes per case, and a committed file records date, commit, model and scores of each full run.
**Approach:** Wait for two real runs first, so the format follows what was needed. Then consider a cross-group pass for conflicts between plugins, which the per-group audit can miss.

## dx-pr still dispatches by itself in hub mode

**Added:** 2026-12-22
**Problem:** Found by the trial audit. In a hub directory `dx-pr` runs `claude -p` in each repo with `bypassPermissions` and reads `state/<id>/results/`. `plugins/dx-core/shared/hub-dispatch.md` says skills no longer dispatch that way, and nothing writes that results folder.
**Scope:** `plugins/dx-core/skills/dx-pr/SKILL.md`, hub section.
**Done-when:** `grep -n 'bypassPermissions\|/results/' plugins/dx-core/skills/dx-pr/SKILL.md` prints nothing, and the hub section prints the `/dx-hub-dispatch` message and stops, like `dx-req`.
