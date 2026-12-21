# dx-pr-answer run-result contract Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Every `/dx-pr-answer` run that can name a PR writes `.ai/run-results/dx-pr-answer-<id>.json`, including early exits that today stop before step 5.

**Architecture:** Copy the `dx-pr-review` "Before you stop" contract into `dx-pr-answer`. Move `--start` off step 5: single-PR mode starts as soon as the id is parsed; list mode starts each listed PR as soon as the ADO list returns ids. Expand the exit table so not-yours, nothing-to-answer, declined, cannot-ask, MCP-fatal, and dry-run each have a status. Keep ADO access on `mcp__ado__*` only. Pin the new text with the existing hermetic skill-text suite.

**Tech Stack:** Markdown skill text, bash hermetic tests (`pr-review-exit-paths.test.sh`, `run-result-skills.test.sh`).

**Spec:** [Issue #312 decision comment](https://github.com/easingthemes/dx-aem-flow/issues/312#issuecomment-7857404687) and [overview](2026-12-19-issue-312-overview.md). Model contract: `plugins/dx-core/skills/dx-pr-review/SKILL.md` § Before you stop. Procedure: `plugins/dx-core/shared/run-result.md`.

## Global Constraints

- Public repo: placeholders only (`my-org`, `12345`, `bot@example.com`). No consumer hosts, ticket ids, or people.
- `scm.provider` stays `ado`. Skills call `mcp__ado__*` directly.
- Do not bump version files. `fix:` on the PR title is enough.
- Do not raise `LISTING_BASELINE`. This change does not edit the skill `description`.
- `dx-pr-answer` writes no progress file. Leave `--progress-file` out.
- `--id` must match `^[A-Za-z0-9][A-Za-z0-9_-]*$` (`run-result.sh`). A PR number is valid. Do not invent a sentinel id for a run that never parsed a PR.
- Never fail the skill because the result write failed (`shared/run-result.md`).
- One result per PR in multiple-PR mode.
- Do not add an `az repos` / `az devops` fallback. MCP failure is a `failed` exit.
- `dx-pr-answer` metrics today omit `fail_at`. MCP-load failure still writes `--metric fail_at="Load MCP Tools"`; add `fail_at` to the `dx-pr-answer` row in `docs/reference/run-result.md`.

## Review Focus

- Single-PR run that stops at "not yours" before step 5 still writes `--status done --verdict pass`.
- List-mode run that finds no open threads writes one `done` result per listed PR, including PRs skipped for 0 threads. No file when the list never returned an id.
- MCP tool load failure after at least one PR id is known writes `--status failed --metric fail_at="Load MCP Tools"`. Before any id is known, write no result file. The skill text does not tell the model to call `az`.
- Interactive decline or cannot-ask writes `--status blocked --next "/dx-pr-answer <id>"`.
- Dry run (`DX_DRY_RUN=true`) writes `--status done` with a summary that nothing was posted.

---

## File Structure

| File | Responsibility |
|------|----------------|
| `plugins/dx-core/skills/dx-pr-answer/SKILL.md` | Start point, Before you stop, exit table, early-exit pointers, MCP-only failure rule |
| `plugins/dx-core/data/lib/tests/pr-review-exit-paths.test.sh` | Hermetic checks that the new contract is in the skill text |
| `docs/reference/run-result.md` | Add `fail_at` to the `dx-pr-answer` metrics row |
| `docs/reference/skill-catalog.md` | One clause that the skill records a run result (only if the current row is silent) |

`run-result-skills.test.sh` already requires `--start` and a final `--status` write for `dx-pr-answer`. Do not change that suite unless a new assertion is needed.

Current holes in `dx-pr-answer/SKILL.md` (read the file; line numbers drift):

- `--start` is documented under `## Run Result` as "once per PR, when that PR is selected for processing (step 5)".
- Exit table covers only posted / needs-human-or-declined / ADO fatal.
- Step 3 "not yours" and "Nothing to answer" print a message and stop, with no result write.
- Provider check can stop before any PR id exists.
- No `## Before you stop` section. Early steps do not point at one.

## Exit table (implement exactly)

Start rule:

- **Single PR** (URL or id > 50): `--start` as soon as the id is parsed, before ToolSearch / ADO.
- **List mode** (empty input or a count ≤ 50): repo resolve and `action: "list"` must run first. As soon as the list returns ids, `--start` each listed PR, including PRs later skipped for 0 threads. Do not wait until the user selects a PR, and do not `--start` before the list fetch.
- Unselected PRs after the user picks a subset: write `--status done` with summary `not selected` for each started-but-unselected PR.

| Exit path | `--status` | `--verdict` | `--next` |
|-----------|------------|-------------|----------|
| Replies posted (and fixes applied, if any) | `done` | `pass` or `warn` per the Automation Return mapping | `none` |
| Dry run | `done` | `pass` | `none` |
| No open threads / nothing to answer, PR id known | `done` | `pass` | `none` |
| PR is not yours | `done` | `pass` | `none` |
| Listed PR not selected by the user | `done` | `pass` | `none` |
| Needs-human-input replies posted, or user declined posting, or cannot ask | `blocked` | `warn` | `/dx-pr-answer <id>` |
| MCP tools cannot be loaded, after a PR id is known | `failed` | `fail` | `/dx-pr-answer <id>` |
| ADO MCP unreachable or fatal error after the id is known | `failed` | `fail` | `/dx-pr-answer <id>` |
| Provider is not `ado`, no PR id could be parsed, or MCP/list failed before any id was known | no result file | — | — |

MCP-load failure also passes `--metric fail_at="Load MCP Tools"`.

A run that reached a PR id and stops without the result write is a bug in the run, not a valid ending.

---

### Task 1: Failing skill-text tests

**Files:**
- Modify: `plugins/dx-core/data/lib/tests/pr-review-exit-paths.test.sh`
- Test: same file (the suite is the test)

**Interfaces:**
- Consumes: current `dx-pr-answer/SKILL.md` and the existing `extract` / `check` helpers
- Produces: assertions Task 2 must satisfy

- [ ] **Step 1: Add dx-pr-answer contract checks at the end of the suite, before the summary `printf`**

Keep the existing Automation Mode sibling-block checks. Append:

```bash
answer_section() { awk '/^## Before you stop/{s=1; next} s && /^## /{exit} s' "$ANSWER"; }
ASEC="$(answer_section)"
check "pr-answer Before you stop section" yes "$([ -n "$ASEC" ] && echo yes)"
check "pr-answer start command present" yes "$(printf '%s' "$ASEC" | grep -q -- '--start --skill dx-pr-answer' && echo yes)"
check "pr-answer names run-result.md" yes "$(printf '%s' "$ASEC" | grep -q 'shared/run-result.md' && echo yes)"
check "pr-answer start is not delayed to step 5" yes "$(grep -q 'when that PR is selected for processing (step 5)' "$ANSWER" && echo no || echo yes)"
check "pr-answer single-PR start is at parse" yes "$(printf '%s' "$ASEC" | grep -qi 'as soon as the id is parsed' && echo yes)"
check "pr-answer list-mode start is after list" yes "$(printf '%s' "$ASEC" | grep -qi 'as soon as the list returns ids' && echo yes)"
for row in 'not yours' 'Nothing to answer' 'cannot ask' 'Dry run' 'Load MCP Tools'; do
  check "pr-answer exit table row: $row" yes "$(printf '%s' "$ASEC" | grep -qi "$row" && echo yes)"
done
check "pr-answer not-yours is done" yes "$(printf '%s' "$ASEC" | grep -i 'not yours' | grep -q 'done' && echo yes)"
check "pr-answer nothing-to-answer is done" yes "$(printf '%s' "$ASEC" | grep -i 'Nothing to answer' | grep -q 'done' && echo yes)"
check "pr-answer cannot-ask is blocked" yes "$(printf '%s' "$ASEC" | grep -i 'cannot ask' | grep -q 'blocked' && echo yes)"
check "pr-answer MCP load is failed" yes "$(printf '%s' "$ASEC" | grep 'Load MCP Tools' | grep -q 'failed' && echo yes)"
check "pr-answer refuses az fallback" yes "$(grep -qi 'do not fall back to .az' "$ANSWER" && echo yes)"
check "pr-answer step 3 points at Before you stop" yes "$(awk '/^## 3\. Fetch My PRs/{s=1;next} s&&/^## /{exit} s' "$ANSWER" | grep -q 'Before you stop' && echo yes)"
```

- [ ] **Step 2: Run the suite and confirm the new checks fail**

Run: `bash plugins/dx-core/data/lib/tests/pr-review-exit-paths.test.sh`

Expected: FAIL on the new `pr-answer …` checks. Existing dx-pr-review checks still pass.

- [ ] **Step 3: Commit the failing tests only if you are committing per task**

```bash
git add plugins/dx-core/data/lib/tests/pr-review-exit-paths.test.sh
git commit -m "$(cat <<'EOF'
test(dx-core): pin dx-pr-answer run-result exits

EOF
)"
```

---

### Task 2: Skill contract

**Files:**
- Modify: `plugins/dx-core/skills/dx-pr-answer/SKILL.md`
- Modify: `docs/reference/run-result.md` (`dx-pr-answer` metrics row)
- Modify: `docs/reference/skill-catalog.md` (dx-pr-answer row, only if it does not already mention a run result)

**Interfaces:**
- Consumes: exit table above; `shared/run-result.md` start/end commands; dx-pr-review § Before you stop as the prose model
- Produces: skill text the Task 1 checks grep for

- [ ] **Step 1: Add `## Before you stop` immediately after `## 1. Parse Input` (before Automation Mode)**

The section must include all of the following, in this order:

1. Start marker; no progress file. Use the start rule from this plan, including both of these phrases: `as soon as the id is parsed` (single PR) and `as soon as the list returns ids` (list mode).

```bash
bash "${CLAUDE_PLUGIN_ROOT}/data/lib/run-result.sh" --start --skill dx-pr-answer --id <PR id>
```

2. Sentence: every exit that reached a PR id ends with the run-result write in `../../shared/run-result.md`.
3. The exit table from this plan, with the same status / verdict / next values.
4. Sentence: a run that stops without that write is a bug in the run, not a valid ending.
5. Sentence: if `mcp__ado__*` is missing or a required ADO call fails, retry `ToolSearch` once, then take the fatal-error row. MCP-load failure after a known id writes `--status failed --metric fail_at="Load MCP Tools"`. Do not fall back to `az repos` or `az devops`.

- [ ] **Step 2: Point early exits at that section**

In `## Provider check`, keep the current stop text. Add: no PR id yet, so write no result file.

In `## 3. Fetch My PRs`, after the list returns ids, add: `--start` each listed PR, see Before you stop. After the "not yours" message and after "Nothing to answer", add: write the run result, see [Before you stop](#before-you-stop).

In `## 2. Load MCP Tools & Resolve Repo`, add: on MCP failure after a PR id is known, write `--status failed --metric fail_at="Load MCP Tools"` per Before you stop. If no id is known yet, write no result file. Do not fall back to `az`.

- [ ] **Step 3: Replace the old `## Run Result` start sentence**

Change **Start** from "when that PR is selected for processing (step 5)" to the start rule in Before you stop: single PR as soon as the id is parsed; list mode as soon as the list returns ids. Keep the end command and metrics. Replace the three-row exit table with a pointer to Before you stop. Keep "Multiple-PR mode: one result per PR" and the dry-run sentence.

- [ ] **Step 4: Catalog and metrics**

If the `dx-pr-answer` row in `docs/reference/skill-catalog.md` does not mention a run result, append: `Writes \`.ai/run-results/dx-pr-answer-<id>.json\`.`

In `docs/reference/run-result.md` § Metrics, change the `dx-pr-answer` keys to: `replied`, `will_fix`, `disagree`, `needs_human`, `patches_applied`, `skipped`, `fail_at`.

- [ ] **Step 5: Run the suites**

Run:

```bash
bash plugins/dx-core/data/lib/tests/pr-review-exit-paths.test.sh
RUN_RESULT_SKILLS_ONLY="dx-pr-answer" bash plugins/dx-core/data/lib/tests/run-result-skills.test.sh
bash scripts/validate-skills.sh
```

Expected: both test suites print `0 failed` (or equivalent all-pass). `validate-skills.sh` exits 0 and does not ask to raise `LISTING_BASELINE`.

- [ ] **Step 6: Commit**

```bash
git add plugins/dx-core/skills/dx-pr-answer/SKILL.md \
  plugins/dx-core/data/lib/tests/pr-review-exit-paths.test.sh \
  docs/reference/skill-catalog.md \
  docs/reference/run-result.md
git commit -m "$(cat <<'EOF'
fix(dx-core): write a dx-pr-answer run result on every exit

EOF
)"
```

---

## Done when

```bash
bash plugins/dx-core/data/lib/tests/pr-review-exit-paths.test.sh
grep -n 'Before you stop' plugins/dx-core/skills/dx-pr-answer/SKILL.md
grep -n 'when that PR is selected for processing (step 5)' plugins/dx-core/skills/dx-pr-answer/SKILL.md
```

The suite is green. The first grep finds the new section. The second grep finds nothing.
