---
name: dx-step-verify
description: "6-phase pre-PR verification with auto-fix — compile, lint, test, secrets, architecture, code review (max 3 cycles). Use after /dx-step-build. Not for checks on a running AEM (aem-demo-page, aem-fe-verify, aem-qa) or existing PRs (dx-pr-review)."
argument-hint: "[Work Item ID or slug (optional — uses most recent if omitted)]"
model: opus
effort: high
context: fork
allowed-tools: ["read", "edit", "search", "write", "agent"]
---

**Isolation check.** This skill is meant to run in its own context (`context: fork`). If you can see the user's messages from before this skill was invoked, you are running inline (Copilot CLI ignores `context: fork`): do not run the steps below yourself. Start one subagent with your task/subagent tool, give it only this instruction — "Invoke the dx-core:dx-step-verify skill with these arguments: <the arguments you were given, or none>. Run it fully and reply with its final report only." — then show the user that report and stop. If you cannot see earlier user messages, or your only earlier message is that instruction to invoke dx-core:dx-step-verify (you are a fork or that subagent), continue below.

You perform a 6-phase verification of ALL changes: compile, lint, test, secret scan, architecture check, then code review with auto-fix. You only pass when all phases are clean.

Use ultrathink for this skill — code review benefits from deep reasoning about correctness.

## Flow

```dot
digraph step_verify {
    "Locate spec directory" [shape=box];
    "Run pre-review checks (compile/lint/test/secret/arch)" [shape=box];
    "Secrets found?" [shape=diamond];
    "STOP: Remove credentials" [shape=doublecircle];
    "Other phases failed?" [shape=diamond];
    "Fix pre-review issues (max 2 attempts)" [shape=box];
    "Blocking architecture check still failing?" [shape=diamond];
    "Report FAIL (blocking architecture check)" [shape=doublecircle];
    "Load code-reviewer agent + project conventions" [shape=box];
    "Get full diff (base..HEAD)" [shape=box];
    "Dispatch code review subagent" [shape=box];
    "Critical/Important issues found?" [shape=diamond];
    "Review cycle < 3?" [shape=diamond];
    "Fix issues + rebuild" [shape=box];
    "Re-diff (update HEAD)" [shape=box];
    "Report PASS" [shape=doublecircle];
    "Report FAIL (issues after 3 cycles)" [shape=doublecircle];

    "Locate spec directory" -> "Run pre-review checks (compile/lint/test/secret/arch)";
    "Run pre-review checks (compile/lint/test/secret/arch)" -> "Secrets found?";
    "Secrets found?" -> "STOP: Remove credentials" [label="yes"];
    "Secrets found?" -> "Other phases failed?" [label="no"];
    "Other phases failed?" -> "Fix pre-review issues (max 2 attempts)" [label="yes"];
    "Other phases failed?" -> "Load code-reviewer agent + project conventions" [label="no"];
    "Fix pre-review issues (max 2 attempts)" -> "Blocking architecture check still failing?";
    "Blocking architecture check still failing?" -> "Report FAIL (blocking architecture check)" [label="yes"];
    "Blocking architecture check still failing?" -> "Load code-reviewer agent + project conventions" [label="no"];
    "Load code-reviewer agent + project conventions" -> "Get full diff (base..HEAD)";
    "Get full diff (base..HEAD)" -> "Dispatch code review subagent";
    "Dispatch code review subagent" -> "Critical/Important issues found?";
    "Critical/Important issues found?" -> "Report PASS" [label="none"];
    "Critical/Important issues found?" -> "Review cycle < 3?" [label="yes"];
    "Review cycle < 3?" -> "Fix issues + rebuild" [label="yes"];
    "Review cycle < 3?" -> "Report FAIL (issues after 3 cycles)" [label="no"];
    "Fix issues + rebuild" -> "Re-diff (update HEAD)";
    "Re-diff (update HEAD)" -> "Dispatch code review subagent";
}
```

## Node Details

### Locate spec directory

```bash
SPEC_DIR=$(bash .ai/lib/dx-common.sh find-spec-dir $ARGUMENTS)
```

Read from `$SPEC_DIR`:
- `implement.md` — the full plan with all steps
- `explain.md` — original requirements

**Provenance awareness:** Parse the `provenance:` frontmatter from `implement.md` and `research.md` (if it exists). Report upstream confidence in the pre-review output:

- If `implement.md` has `confidence: low` → print: "⚠ Plan was generated with low confidence — applying extra scrutiny to code review."
- If `research.md` exists and has `confidence: low` → print: "⚠ Research had low confidence — verify file paths and patterns are correct."
- Pass upstream confidence info to the code review subagent (in the Review Context section) so the reviewer knows to apply extra scrutiny to low-confidence plans.

### Run pre-review checks (compile/lint/test/secret/arch)

Run the 5-phase pre-review gate before the expensive code review:

```bash
bash .ai/lib/pre-review-checks.sh --fix --out .ai/run-results/dx-step-verify-<id>.checks.json 2>&1
```

This runs:
1. **Compile** — project compilation (skipped if no compilable source changes)
2. **Lint** — lint with auto-fix (skipped if no lintable file changes)
3. **Test** — run tests (skipped if no source changes or compilation failed)
4. **Secret Scan** — grep for credential patterns in changed files
5. **Architecture** — the project's own check from `build.arch-command` (ArchUnit, dependency-cruiser, eslint boundaries, …) if configured, plus built-in convention checks. A failing `build.arch-command` is marked `"blocking": true` in the phase JSON

Parse the JSON output (stdout). `--out` also leaves a summary for tools — phase statuses and the paths of files with secret patterns, never the matched text or tool output. An older `.ai/lib/pre-review-checks.sh` without `--out` ignores the flag. Print the phase results table:

```markdown
### Pre-Review Verification (Phases 1-5)

| Phase | Check | Status |
|-------|-------|--------|
| 1 | Compile | ✅/❌/⏭️ |
| 2 | Lint | ✅/❌/⏭️ |
| 3 | Test | ✅/❌/⏭️ |
| 4 | Secret Scan | ✅/❌ |
| 5 | Architecture | ✅/❌ |
```

### Secrets found?

Check whether Phase 4 (secret scan) reported any findings. If yes, route to **STOP: Remove credentials**. If no, route to **Other phases failed?**.

### STOP: Remove credentials

Print: `Secret patterns detected. Remove credentials before proceeding.`

Do NOT continue to code review. The skill ends here — the user must remove the credentials and re-run `/dx-step-verify`.

### Other phases failed?

Check whether any of Phases 1-3 or Phase 5 reported failures. If all passed, route to **Load code-reviewer agent + project conventions**. If any failed, route to **Fix pre-review issues (max 2 attempts)**.

### Fix pre-review issues (max 2 attempts)

Fix the failing phases yourself:
- Compilation errors → read error output, apply fix, re-run compile
- Lint issues → the `--fix` flag auto-fixes most; fix any remaining manually
- Test failures → read failure output, apply fix, re-run test
- Architecture issues → fix naming/structure violations

After fixing, re-run the pre-review checks to confirm. Max 2 fix attempts for pre-review phases. If still failing after 2 attempts, report which phases failed and continue to **Blocking architecture check still failing?**.

Fix a `build.arch-command` failure in the code, never in the check: do not edit, skip or weaken the architecture test or its config to make it pass.

### Blocking architecture check still failing?

Read phase 5 from the last pre-review JSON. If it has `"status": "failed"` and `"blocking": true`, route to **Report FAIL (blocking architecture check)** — the project's deterministic rule decides, and no code review can override it. Otherwise route to **Load code-reviewer agent + project conventions** (code review may catch the root cause of other failures).

### Report FAIL (blocking architecture check)

Skip the code review — it would spend a review cycle on code the project's own check already rejected.

**Output:**

```markdown
## Full Code Review: #<id>

**Verdict:** ❌ FAILED (architecture check `build.arch-command` still fails after 2 fix attempts)

### Pre-Review Verification (Phases 1-5)
<phase table as above>

### Architecture Check Output
<issues from phase 5, as reported by the gate>
```

Return verdict so the pipeline STOPS, same as **Report FAIL (issues after 3 cycles)**.

### Load code-reviewer agent + project conventions

Read `agents/dx-code-reviewer.md` — this contains:
- Review methodology (plan alignment, code quality, architecture, testing, production readiness)
- Severity definitions (Critical, Important, Minor)
- Output format specification
- DO/DON'T rules

This agent definition is the **single source of truth** for review standards. Pass its full content to the reviewer subagent.

**Also load project conventions** to pass alongside the agent definition:

1. Read `.claude/rules/*.md` — all rule files matching the changed file types
2. If `.github/instructions/` exists, read instruction files relevant to the changed file types (e.g., `fe.javascript.instructions.md` for JS, `fe.css-styles.md` for SCSS)

Include these conventions in the reviewer subagent prompt (in **Dispatch code review subagent**) under a `## Project Conventions` section so the reviewer can check code against them.

### Get full diff (base..HEAD)

Determine the base branch from `.ai/config.yaml` `scm.base-branch`, or auto-discover per `../../shared/git-rules.md`.

Determine the git range — all changes since branching from the base:

```bash
BASE_SHA=$(git merge-base $BASE_BRANCH HEAD)
HEAD_SHA=$(git rev-parse HEAD)
git diff --stat $BASE_SHA..$HEAD_SHA
git diff $BASE_SHA..$HEAD_SHA
```

Also read all modified files in full for broader context.

### Dispatch code review subagent

Use the Task tool with `dx-code-reviewer` subagent type (if available), otherwise `general-purpose`. The project's agent definition (`agents/dx-code-reviewer.md`) provides all the review intelligence.

**Prompt** — with the `dx-code-reviewer` type the agent file is already its system prompt, so send only the context below. With the `general-purpose` fallback, put the full content of `agents/dx-code-reviewer.md` first, then `---`, then the context.

```
## Review Context

### Upstream Provenance
Plan confidence: <confidence from implement.md provenance, or "unknown" if no provenance>
Research confidence: <confidence from research.md provenance, or "not available">
<If any confidence is "low":>
NOTE: Low-confidence upstream inputs — apply extra scrutiny to file paths, API usage, and pattern references that may be based on incomplete research.

### What Was Implemented
<Summary from implement.md — list all completed steps>

### Requirements
<Content from explain.md>

### Git Range
Base: <BASE_SHA>
Head: <HEAD_SHA>

Run these to see the changes:
git diff --stat <BASE_SHA>..<HEAD_SHA>
git diff <BASE_SHA>..<HEAD_SHA>

Also read each modified file in full for context beyond the diff.

<If this is cycle 2+:>
### Previous Review
This is review cycle <N>. Previous issues that were fixed:
<list of issues from prior cycle and what was changed>

Focus on verifying the fixes are correct AND check for any new issues introduced by the fixes.
```

### Critical/Important issues found?

Parse the subagent's response. Extract:
- Count of Critical, Important, Minor issues
- Specific file:line references for each Critical/Important issue
- The verdict (Yes/No/With fixes)

If **no Critical and no Important issues** → route to **Report PASS**.

If **Critical or Important issues found** → route to **Review cycle < 3?**.

### Review cycle < 3?

Track iteration count starting at 1. Increment after each fix-and-review cycle. Maximum 3 cycles total. If under 3, route to **Fix issues + rebuild**. If 3 reached, route to **Report FAIL (issues after 3 cycles)**.

### Fix issues + rebuild

For each Critical issue, then each Important issue:

1. **Read the file** at the referenced line
2. **Understand the issue** — what's wrong and why
3. **Apply the minimal fix** using the Edit tool
4. **Don't refactor** — fix the specific issue only

Rules for fixing:
- Fix Critical issues first, then Important
- One fix at a time — don't batch unrelated changes
- Preserve the feature's intent — fix bugs, don't redesign
- If a fix is unclear or risky, skip it and note it in the output

**Rebuild after fixes:**

Read the build command from `.ai/config.yaml` `build.command` and run it:

```bash
<build.command> 2>&1
```

If the build fails:
- Read the error, apply a minimal fix, rebuild once more
- If it still fails, STOP the loop and report

### Re-diff (update HEAD)

```bash
HEAD_SHA=$(git rev-parse HEAD)  # may change if fixes were committed
git diff --stat $BASE_SHA..$HEAD_SHA
```

Loop back to **Dispatch code review subagent** with the updated diff.

### Report PASS

**Provenance update:** set `verified: true` with the helper — not by hand, and not skipped: `/dx-pr` hard-gates on it, and an orchestrator that commits right after this skill pushes whatever the flag says.

```bash
bash "${CLAUDE_PLUGIN_ROOT}/data/lib/plan-state.sh" "$SPEC_DIR" --mark-verified
```

It edits only the leading provenance frontmatter and is a no-op on a pre-migration file (prints `verified=none`). Check the printed `verified=true` before reporting PASS.

**Edge update:** If `.ai/graph/edges/<ticket>.yaml` exists (written by dx-plan), append `verified-by` edges. Read `../../shared/edge-schema.md` for the schema.

1. Read the existing edge file
2. Find all active decision nodes for this ticket: `find .ai/graph/nodes/decisions/<ticket>-*.yaml`
3. For each decision node with `status: active`, append an edge:
   ```yaml
   - from: attestation-<ticket>-verify
     to: <decision-id>
     type: verified-by
     created: <ISO-8601>
     agent: dx-step-verify
   ```
4. Deduplicate: skip if a `verified-by` edge already exists for that decision
5. Update the `updated` timestamp on the edge file

If no edge file exists (pre-Phase 5 ticket or no decisions were made), skip this step silently.

Before claiming all phases passed, invoke `superpowers:verification-before-completion` if available.

**Fallback (if superpowers not installed):** For every success claim:
1. Identify the command that proves it.
2. Run the FULL command fresh (not cached).
3. Read full output and exit code.
4. Verify output actually confirms the claim.
5. THEN state the claim WITH the evidence.

Never use "should pass", "probably clean", or "seems fine." Show actual output.

**Output:**

```markdown
## Full Code Review: #<id>

**Verdict:** ✅ PASSED
**Review cycles:** <N> of 3

### Pre-Review Verification (Phases 1-5)

| Phase | Check | Status |
|-------|-------|--------|
| 1 | Compile | ✅/❌/⏭️ |
| 2 | Lint | ✅/❌/⏭️ |
| 3 | Test | ✅/❌/⏭️ |
| 4 | Secret Scan | ✅/❌ |
| 5 | Architecture | ✅/❌ |

### Code Review History (Phase 6)

| Cycle | Critical | Important | Minor | Action |
|-------|----------|-----------|-------|--------|
| 1 | <N> | <N> | <N> | <Fixed N issues / Clean> |
| 2 | <N> | <N> | <N> | <Fixed N issues / Clean> |

### Strengths
<From the final review — specific file:line references>

### Minor Issues (noted, not blocking)
<From all reviews — deduplicated>

### Plan Compliance
- All requirements from explain.md covered? ✅/❌
- Any unrequested features (scope creep)? ✅/❌
- All steps from implement.md reflected in code? ✅/❌

### Production Readiness
- Backward compatible? ✅/❌
- Tests passing? ✅/❌
- No hardcoded values? ✅/❌
- Config/template ↔ Model property names match? ✅/❌

### Files Modified During Fix Cycles
<List of files changed by the reviewer, not the original implementation>
```

Return verdict so the pipeline continues. The calling skill (dev-all) should continue to the next phase.

### Report FAIL (issues after 3 cycles)

**Output:**

```markdown
## Full Code Review: #<id>

**Verdict:** ❌ FAILED (issues remain after 3 fix cycles)
**Review cycles:** 3 of 3

### Pre-Review Verification (Phases 1-5)

| Phase | Check | Status |
|-------|-------|--------|
| 1 | Compile | ✅/❌/⏭️ |
| 2 | Lint | ✅/❌/⏭️ |
| 3 | Test | ✅/❌/⏭️ |
| 4 | Secret Scan | ✅/❌ |
| 5 | Architecture | ✅/❌ |

### Code Review History (Phase 6)

| Cycle | Critical | Important | Minor | Action |
|-------|----------|-----------|-------|--------|
| 1 | <N> | <N> | <N> | <Fixed N issues / Clean> |
| 2 | <N> | <N> | <N> | <Fixed N issues / Clean> |
| 3 | <N> | <N> | <N> | <Remaining issues listed below> |

### Strengths
<From the final review — specific file:line references>

### Remaining Issues
<List what couldn't be auto-fixed>

#### Critical
<file:line — what's wrong — why fix attempt failed>

#### Important
<file:line — what's wrong — why fix attempt failed>

### Minor Issues (noted, not blocking)
<From all reviews — deduplicated>

### Plan Compliance
- All requirements from explain.md covered? ✅/❌
- Any unrequested features (scope creep)? ✅/❌
- All steps from implement.md reflected in code? ✅/❌

### Production Readiness
- Backward compatible? ✅/❌
- Tests passing? ✅/❌
- No hardcoded values? ✅/❌
- Config/template ↔ Model property names match? ✅/❌

### Files Modified During Fix Cycles
<List of files changed by the reviewer, not the original implementation>
```

Return verdict so the pipeline STOPS. List remaining issues clearly. The calling skill (dev-all) should STOP the pipeline — user must fix manually and re-run `/dx-step-verify`.

## Run Result

Per `../../shared/run-result.md` (never fail the run because of it): `run-result.sh --start --skill dx-step-verify --id <id> --progress-file step-verify-progress.md` after **Locate spec directory**.

Progress (`DX_PROGRESS_FILE="step-verify-progress.md" DX_PROGRESS_TITLE="/dx-step-verify Progress" DX_PROGRESS_LABEL="Step" bash "${CLAUDE_PLUGIN_ROOT}/shared/update-progress.sh" "$SPEC_DIR" "<step>" "<status>" "<note>"`), each row `in_progress` before it starts: `Pre-review checks` → `Fix pre-review issues` (`skipped` when nothing failed; note `attempt <n>`) → `Code review` (note `cycle <n>`) → `Fix review issues` (`skipped` when the review is clean). A stop leaves its row `blocked` / `failed`.

At every exit (`Report PASS`, `Report FAIL (blocking architecture check)`, `Report FAIL (issues after 3 cycles)`, `STOP: Remove credentials`):

```bash
bash "${CLAUDE_PLUGIN_ROOT}/data/lib/run-result.sh" --skill dx-step-verify --id <id> --status <done|blocked|failed> \
  --verdict "<pass|fail>" --next "<next step>" --summary "<one line>" \
  --metric compile=<passed|failed|skipped> --metric lint=<…> --metric test=<…> --metric secrets=<passed|failed> \
  --metric arch=<passed|failed> --metric review_cycles=<n> --metric critical=<n> --metric important=<n>
```

`Report PASS` → `done`; `STOP: Remove credentials` → `blocked` (`--next` remove the credentials, re-run `/dx-step-verify <id>`); `Report FAIL` → `failed`. Phase values come from the last pre-review run; issue counts from the last review cycle.

## Examples

1. `/dx-step-verify 2416553` — Runs all 6 phases: compile passes, lint auto-fixes 2 issues, tests pass, no secrets found, architecture check passes, then dispatches a code review subagent. Review finds 1 Important issue (missing null check), auto-fixes it, rebuilds, re-reviews clean. Verdict: PASSED in 2 cycles.

2. `/dx-step-verify` (no argument) — Uses the most recent spec directory. Pre-review phases all pass. Code review finds 2 Critical issues after 3 fix cycles that couldn't be resolved. Verdict: FAILED with remaining issues listed for manual intervention.

3. `/dx-step-verify 2416553` (secrets detected) — Phase 4 (secret scan) detects a hardcoded API key pattern in a changed file. Stops immediately without proceeding to code review. Prints: "Secret patterns detected. Remove credentials before proceeding."

## Troubleshooting

- **Pre-review phases fail repeatedly**
  **Cause:** Compilation or test errors that the auto-fix can't resolve (e.g., missing dependency, broken import).
  **Fix:** Fix the build/test issue manually, then re-run `/dx-step-verify`. The skill continues to Phase 6 after 2 failed fix attempts.

- **Code review cycles exhaust without passing**
  **Cause:** The reviewer keeps finding new issues introduced by prior fixes, or the issues require architectural changes.
  **Fix:** Review the "Remaining Issues" section in the output. Fix them manually and re-run `/dx-step-verify`.

- **"Secret patterns detected" false positive**
  **Cause:** A test fixture or config file contains a string matching the secret pattern regex (e.g., `password=test123`).
  **Fix:** Verify the flagged content is not a real secret. If it's a false positive, the skill stops at Phase 4 — you'll need to proceed manually or adjust the secret scan patterns.

## Anti-Rationalization

Common excuses for skipping or weakening verification — and why they're wrong:

| False Logic | Reality Check |
|---|---|
| "Tests pass, that's enough" | Tests are necessary but not sufficient. They prove what you tested, not what you didn't. |
| "AI-generated code is fine — it compiled" | AI-generated code has higher false-confidence risk. Review it MORE carefully, not less. |
| "I wrote it, so I know it's correct" | Author blindness is real. The reviewer catches what the author's mental model skips. |
| "We'll clean it up later" | Deferred cleanup rarely happens. Technical debt compounds like interest. |
| "It's a small change, no review needed" | Small changes cause big outages. The 2-line off-by-one is the classic production incident. |
| "The review is slowing us down" | Shipping a bug to production is slower. Reviews are the fastest way to catch issues. |
| "This is just a config change" | Config changes can break entire environments. They deserve the same scrutiny as code. |

## Rules

- **Never switch branches or stash** — all git operations stay on the current branch. Use `git diff` and `git merge-base` only. Never `git stash`, `git checkout`, or `git switch`.
- **Full diff only** — review ALL changes from base branch to HEAD, not just the last commit
- **Agent-driven review** — always load the code-reviewer agent definition, never hardcode conventions
- **Self-healing** — fix issues yourself, don't punt to the user until you've tried 3 times
- **Rebuild after every fix** — never skip the build verification
- **Evidence-based** — every issue needs file:line reference
- **Severity matters** — don't mark nitpicks as Critical, don't downplay real bugs
- **No style nitpicking** — only flag real issues on code that was actually changed
- **Acknowledge strengths** — good code deserves recognition
- **Minimal fixes** — fix the bug, don't refactor the neighborhood
- **3 cycles max** — if it's not clean after 3 rounds, it needs human attention
