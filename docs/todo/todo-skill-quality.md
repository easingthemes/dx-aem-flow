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
**Status:** In progress, 2026-12-22 — only `hub` is audited and merged. The other 11 groups have not been started.
- `bash scripts/test.sh --all` on 6.12.11: 59 passed, 0 failed.
- Cost estimate for the 11 groups: $33 (flat $3 each) to $57 (scaled by lines from the `hub` run), so $35 may be too low.
- Next: `scripts/skill-quality.sh --group automation,aem,aem-templates`, about $9–13. Proposed, not yet approved: ask before each run, it uses plan limits.
- After each group: read `report.md`, propose what to accept and decline, one PR per plugin, declined findings to `docs/reference/skill-audit-prompt.md`.
- In a cloud session `.ai/logs/` is lost with the container, so process each report in the session that made it; `--resume` does not work across sessions.
- Evals exist only for dx-core. The cloud container had no `bwrap`, so check that the eval sandbox works there before the `core-*` groups.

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
**Status:** Done 2026-12-22 — the hub section now prints the message and stops. The old text also read `repos[].no-pr`, a field no config defines; it went with it. PR review found the same `claude -p` dispatch in `dx-step`, `dx-plan` and `dx-pr-review`; they now print and stop too.

## Decisions from the dx-hub audit

**Added:** 2026-12-22
**Problem:** The `dx-hub` audit left seven points that change behaviour, so they were not edited. They come from the audit report and were not all re-checked:

1. `dx-hub-init` blocks when `claude -p --output-format` is missing, but dispatch starts interactive sessions and never uses that flag. The check also blocks a hub that uses only Copilot CLI. Suggested: check for the CLI named in `hub.engine`.
2. `dx-hub-status --clean` also deletes old `pending` and `blocked` dispatches, while `shared/hub-dispatch.md` and `config-reference.md` describe the TTL for finished ones.
3. `dx-hub-dispatch` writes `status.json` after launch, so a session that ends early can find no file or have its update overwritten. Suggested: write `pending` entries first.
4. `dx-hub-dispatch` says each session has its own `DX_RUN_ID`, but `claude` under vscode-automator starts without one.
5. The `dx-discover-repos` graph has no edge from tier 3 to "Emit structured error", although tier 3 can return `no-match`.
6. `dx-hub-init` copies `enabledMcpjsonServers` before it adds `vscode-automator` to `.mcp.json`, so that server may not be enabled. Check on a fresh hub.
7. `plugins/dx-core/shared/hub-dispatch.md` still says "delegate via ADO pipeline" and has a "Key change" history note. The dx-hub copy is already corrected.

**Scope:** `plugins/dx-hub/skills/{dx-hub-init,dx-hub-status,dx-hub-dispatch,dx-discover-repos}/`, `plugins/dx-core/shared/hub-dispatch.md`.
**Done-when:** each of the seven points above is marked fixed, or declined in `docs/reference/skill-audit-prompt.md`.
**Status:** Done 2026-12-22 — all seven fixed:
1. `dx-hub-init` checks the CLI of `hub.engine` (on a first init: `claude` if installed, else `copilot`).
2. `--clean` removes a dispatch only when every repo is `done` or `failed`; the docs say so.
3. `dx-hub-dispatch` writes `status.json` with every repo `pending` before launch, then updates it without overwriting what a session wrote.
4. The claude engine under vscode-automator starts with `DX_RUN_ID` and `--session-id`; `sessions` is written for every launcher.
5. `dx-discover-repos` graph has the tier 3 `no-match` edge.
6. `dx-hub-init` adds `vscode-automator` to `enabledMcpjsonServers`. Checked with `claude mcp list` (2.1.354) in a trusted folder: unlisted it stays "Pending approval", listed it starts.
7. `dx-core/shared/hub-dispatch.md` follows the dx-hub copy; the history note is gone.

## Decisions from the contributor config audit

**Added:** 2026-12-22
**Problem:** The audit of this repo's own `.claude/` files left three points for a person:

1. `.claude/skills/demo-vscode/SKILL.md` uses `mcp__playwright__*`, which `CLAUDE.md` lists as the wrong shorthand. Check where that server is registered.
2. `demo-vscode` and `demo-planner` set `model: opus` without `effort:`, so they run at the model default. `validate-skills.sh` covers only `plugins/`.
3. `test-parent` and `test-child` load their descriptions in every session, and nothing else in the repo uses them.

**Scope:** `.claude/skills/`, `.claude/agents/demo-planner.md`.
**Done-when:** the tool prefix matches the registered server, both opus files set `effort:`, and the two test skills are removed or their purpose is written in their description.
