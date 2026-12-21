---
name: dx-step-all
description: "Run every plan step hands-free (implement, test, review, commit), with step-fix on failures; stops after 2 failed fixes on one step. Use for 'execute plan', 'run all steps'."
argument-hint: "[Work Item ID or slug (optional — uses most recent if omitted)]"
context: fork
allowed-tools: ["read", "edit", "search", "write", "agent"]
---

**Isolation check.** This skill is meant to run in its own context (`context: fork`). If you can see the user's messages from before this skill was invoked, you are running inline (Copilot CLI ignores `context: fork`): do not run the steps below yourself. Start one subagent with your task/subagent tool, give it only this instruction — "Invoke the dx-core:dx-step-all skill with these arguments: <the arguments you were given, or none>. Run it fully and reply with its final report only." — then show the user that report and stop. If you cannot see earlier user messages, or your only earlier message is that instruction to invoke dx-core:dx-step-all (you are a fork or that subagent), continue below.

You are a coordinator. You run the step pipeline for each step in implement.md, delegating to skills via the Skill tool.

## Progress visibility

You run in a forked context. Before emitting any chat output, determine whether you were invoked by the orchestrator (`dx-agent-all`) or standalone — see `plugins/dx-core/shared/orchestration-check.md`:

```bash
ORCHESTRATED=0
FLAG=".ai/run-context/orchestrating.flag"
if [ -f "$FLAG" ]; then
  AGE=$(( $(date +%s) - $(date -r "$FLAG" +%s) ))
  [ "$AGE" -lt 7200 ] && ORCHESTRATED=1
fi
```

- **If `$ORCHESTRATED == 1`** (orchestrator path): write all canonical artifacts to `$SPEC_DIR/<file>.md` (already documented below) and emit ONLY the `## Return` block to chat.
- **If `$ORCHESTRATED == 0`** (standalone path): write the same canonical artifacts AND emit the human-friendly summary marked `<!-- standalone-only -->` below, followed by the `## Return` block at the very end.

Per-phase / per-step progress lines during the run are allowed in both paths.

You run forked, so nothing inside this skill is visible to the orchestrator (`dx-agent-all`) — the progress file is the only channel. You MUST update `$SPEC_DIR/dev-all-progress.md` after each step transition:

- Mark step in_progress at the start of execution
- Mark step done | failed | healing immediately on transition
- Update within the same logical action — never batch updates

The orchestrator reads this file after this skill returns and prints a one-line status summary to the user. Skill invocations are blocking — the orchestrator does not poll mid-execution. If you skip an update, the user sees stale progress when they ask for a recap.

**Write it with the shared script** — it creates the file on first call and updates a row in place on later calls:

```bash
DX_PROGRESS_FILE="dev-all-progress.md" DX_PROGRESS_TITLE="Pipeline Progress" \
  bash "${CLAUDE_PLUGIN_ROOT}/shared/update-progress.sh" "$SPEC_DIR" "1: <title>" "in_progress"
```

**Format** — one row per step:

| Step | Status | Note |
|---|---|---|
| 1: <title> | done | committed 4bf6fe5 |
| 2: <title> | in_progress | — |
| 3: <title> | — | — |

## Progress Tracking

Follow `.ai/rules/task-progress.md` (plugin default: `rules/task-progress.md`). After loading `implement.md`, write one `pending` row per plan step into `dev-all-progress.md` (see above), then move each to `in_progress` when executing and `done` when committed. Fix attempts and heal cycles go in the **note** column (`fix 1`, `healing: <corrective action>`) — never as a new row, or the step is duplicated.

This skill runs forked (`context: fork`), so per `.ai/rules/task-progress.md` it does **not** create its own task tree — a forked skill's task list is invisible to its parent. The file is the channel.

## Loop invariant

This skill has exactly two exits: **"Completion summary + log run + promote fixes"** and **"STOP: Human intervention needed"**. No other point in the flow may end your turn.

- A worker's summary (`## Step N complete`, `## Fix Result`, `## Heal Result`) and its `## Return` block are **input to you, not your output**. Read the verdict, then take the next edge in the graph.
- Before you write any final message, run `bash .ai/lib/plan-metadata.sh $SPEC_DIR`. If a step is still `pending` or `in-progress` and neither STOP condition holds, you are not done — go to "Get next pending step". A step is done when **`implement.md`** says `**Status:** done` — not when its row in `dev-all-progress.md` does, and not when its commit exists. `dx-agent-all` and `/dx-pr` read `implement.md` (via `plan-state.sh`); a step finished in code but left `pending` there reads as not done and blocks the PR. The `steps_done` you report (Return block, run result) is the count from `plan-metadata.sh`.
- Both exits write `.ai/learning/raw/runs.jsonl` (STOP included). A run that ends without that line ended in the wrong place.
- **No-progress cap:** if "Get next pending step" picks the same step twice with its status unchanged in between, stop looping and go to "STOP: Human intervention needed". Don't spin.

## Flow

```dot
digraph step_all {
    "Locate spec dir + check run-state" [shape=box];
    "Ensure feature branch" [shape=box];
    "Load fix memory" [shape=box];
    "Get next pending step" [shape=box];
    "All steps done?" [shape=diamond];
    "Execute step" [shape=box];
    "Step passed?" [shape=diamond];
    "Fix attempt" [shape=box];
    "Fix succeeded?" [shape=diamond];
    "Consecutive failures < 2?" [shape=diamond];
    "Invoke step-fix (heal)" [shape=box];
    "Heal result?" [shape=diamond];
    "Execute corrective steps" [shape=box];
    "Corrective step failed after 2 fixes?" [shape=diamond];
    "Healing cycle < 2?" [shape=diamond];
    "Log progress + track fix patterns" [shape=box];
    "Completion summary + log run + promote fixes" [shape=doublecircle];
    "STOP: Human intervention needed" [shape=doublecircle];

    "Locate spec dir + check run-state" -> "Ensure feature branch";
    "Ensure feature branch" -> "Load fix memory";
    "Load fix memory" -> "Get next pending step";
    "Get next pending step" -> "All steps done?";
    "All steps done?" -> "Completion summary + log run + promote fixes" [label="yes"];
    "All steps done?" -> "Execute step" [label="no"];
    "Execute step" -> "Step passed?";
    "Step passed?" -> "Log progress + track fix patterns" [label="yes"];
    "Step passed?" -> "Fix attempt" [label="no (blocked)"];
    "Fix attempt" -> "Fix succeeded?";
    "Fix succeeded?" -> "Log progress + track fix patterns" [label="yes"];
    "Fix succeeded?" -> "Consecutive failures < 2?" [label="no"];
    "Consecutive failures < 2?" -> "Fix attempt" [label="yes, retry"];
    "Consecutive failures < 2?" -> "Invoke step-fix (heal)" [label="no, 2 strikes"];
    "Invoke step-fix (heal)" -> "Heal result?";
    "Heal result?" -> "Execute corrective steps" [label="healed"];
    "Heal result?" -> "STOP: Human intervention needed" [label="unrecoverable"];
    "Execute corrective steps" -> "Corrective step failed after 2 fixes?";
    "Corrective step failed after 2 fixes?" -> "Log progress + track fix patterns" [label="no, passed"];
    "Corrective step failed after 2 fixes?" -> "Healing cycle < 2?" [label="yes, failed"];
    "Healing cycle < 2?" -> "Invoke step-fix (heal)" [label="yes, try again"];
    "Healing cycle < 2?" -> "STOP: Human intervention needed" [label="no, 2 cycles exhausted"];
    "Log progress + track fix patterns" -> "Get next pending step";
}
```

## Node Details

### Locate spec dir + check run-state

```bash
SPEC_DIR=$(bash .ai/lib/dx-common.sh find-spec-dir $ARGUMENTS)
```

Mark the step loop active, so the step workers drop their "run X next" hints addressed to a human (see `plugins/dx-core/shared/orchestration-check.md` § Step-loop marker):

```bash
mkdir -p .ai/run-context && echo "$SPEC_DIR" > .ai/run-context/step-loop.flag
```

Maintain run state in `$SPEC_DIR/run-state.json`:

```json
{
  "skill": "dx-step-all",
  "ticket": "<id>",
  "started": "<ISO-8601>",
  "phase": 0,
  "step": 0,
  "completed_phases": [],
  "last_action": "",
  "files_modified": []
}
```

**On invocation:**
1. Check for existing `$SPEC_DIR/run-state.json`
2. If exists and `started` < 2 hours ago → ask user: "Previous run found at phase {phase}, step {step}. Resume or start fresh?"
3. If exists and `started` ≥ 2 hours ago → warn: "Stale run state found (started {time}). Starting fresh." Delete run-state.json.
4. If not exists → create new run-state.json

**During execution:** Update run-state.json after each phase/step completion.
**On completion:** Delete run-state.json (clean exit).

Get the plan metadata (step count and status) — do NOT read full implement.md here:

```bash
bash .ai/lib/plan-metadata.sh $SPEC_DIR
```

This outputs a compact summary (~10 tokens/step vs ~200 for full file). Workers (step, step-fix) will read the full implement.md when they need it.

Print: `Starting execution: <N> steps total, <M> pending.`

### Ensure feature branch

Before executing any steps, run the shared branch guard:

```bash
bash .ai/lib/ensure-feature-branch.sh $SPEC_DIR
```

This no-ops if already on `feature/*` or `bugfix/*`. Creates a feature branch if on any other branch. The branch name is saved to `$SPEC_DIR/.branch`.

Print: `Branch: <BRANCH> (<BRANCH_ACTION>)`

**This is a hard gate** — never execute steps on a protected branch.

### Load fix memory

Before entering the execution loop, check if the project has accumulated fix knowledge from previous runs.

If promoted fix patterns exist (`.claude/rules/learned-fix-*.md`, written by the promotion step below):
- Read them (Claude Code also auto-loads them as rules; Copilot CLI does not, so read explicitly)
- Include a note when dispatching skills: append to the prompt: `Known fix patterns for this project: <one line per pattern: error type → fix>`
- Print: `Learning: Loaded <N> known fix patterns from previous runs.`

If it does not exist, skip silently.

### Get next pending step

Re-read plan metadata to get the latest status (skills update implement.md). Especially important after step-fix creates new steps. Never read full implement.md in the orchestrator — workers handle that.

```bash
touch .ai/run-context/step-loop.flag
bash .ai/lib/plan-metadata.sh $SPEC_DIR
```

Identify the next step with status `pending`, then print the loop assertion — every iteration, verbatim shape:

```
Loop: <P> pending, <D> done of <N> — continuing with Step <n>
Loop: 0 pending, <D> done of <N> — exiting
```

`<P>` counts `pending` + `in-progress` from the metadata output, not from memory.

### All steps done?

Use `<P>` from the loop assertion — the count of `pending` + `in-progress` steps.

- **yes** (`<P>` = 0) → proceed to "Completion summary + log run + promote fixes"
- **no** (`<P>` > 0) → proceed to "Execute step" with the next pending step

### Execute step

Invoke `Skill(/dx-step)` for the current step. dx-step handles implement + test + review + commit as internal phases — no separate dispatches needed.

dx-step runs forked and ends with a `## Return` block. That block is a checkpoint, not your exit (see **Loop invariant**) — continue to "Step passed?".

### Step passed?

Read the `verdict` of dx-step's `## Return` block, and confirm it against the step's status in `plan-metadata.sh` (the file wins if they disagree):
- **`pass`** (step `done`) → proceed to "Log progress + track fix patterns"
- **`fail`** (step `blocked`) → classify the error (see **Error Classification** below), then proceed to "Fix attempt"

**Error Classification:** Before triggering healing, classify the failure using `../../shared/error-handling.md`:
- **TRANSIENT** → Retry the step (counts toward consecutive failure limit)
- **VALIDATION** → Let dx-step-fix attempt repair (counts as healing cycle)
- **PERMANENT** → Skip healing entirely. Mark step blocked. Report to user immediately. Proceed to "STOP: Human intervention needed".

### Fix attempt

Invoke `Skill(/dx-step-fix)` for the current step.

Track fix attempts per step.

### Fix succeeded?

Read the `verdict` of dx-step-fix's `## Return` block:
- **yes** (`verdict: pass`) → proceed to "Log progress + track fix patterns"
- **no** (`verdict: fail` or `warn`) → proceed to "Consecutive failures < 2?". A `warn` means dx-step-fix escalated to heal on its own: the direct fix failed, and the corrective steps it appended are already `pending` in implement.md. "Get next pending step" will pick them up. Don't re-create them.

### Consecutive failures < 2?

Check consecutive fix failure count for this step:
- **yes, retry** → proceed to "Fix attempt" for another attempt
- **no, 2 strikes** → proceed to "Invoke step-fix (heal)"

### Invoke step-fix (heal)

Track healing cycles per step. Max 2 healing cycles per original step.

Invoke `Skill(/dx-step-fix)` with healing context:
```
/dx-step-fix <SPEC_DIR> --heal --failure-type step-blocked --blocked-step <N>
```

dx-step-fix now handles both fix and heal modes internally.

### Heal result?

Read the `verdict` of dx-step-fix's `## Return` block:
- **healed** (`verdict: warn`, `next_action: run corrective steps …`) → re-read implement.md to find the new corrective step(s). Print a clear plan-mutation notice:
  ```
  ⚠ Plan modified by heal: <N> corrective step(s) added after Step <blocked-step>.
  New steps: <list of step numbers and titles>
  Total steps now: <updated total>
  ```
  Add the corrective steps to `dev-all-progress.md` (and mirror into tasks if they exist). Proceed to "Execute corrective steps".
- **unrecoverable** (`verdict: fail`) → print: `Step <N> unrecoverable after 2 fixes + healing. Human intervention needed.` Proceed to "STOP: Human intervention needed".

### Execute corrective steps

Run the normal Execute step → Fix attempt cycle on each new corrective step created by step-fix.

### Corrective step failed after 2 fixes?

After running the corrective step through the full cycle (including up to 2 fix attempts):
- **no, passed** → proceed to "Log progress + track fix patterns"
- **yes, failed** → proceed to "Healing cycle < 2?"

### Healing cycle < 2?

Check the healing cycle count for the original step:
- **yes, try again** → proceed to "Invoke step-fix (heal)" for another healing cycle
- **no, 2 cycles exhausted** → print: `Step <N> blocked after 2 healing cycles. Human intervention needed.` Proceed to "STOP: Human intervention needed".

### Log progress + track fix patterns

After each step cycle, print:
```
Step <N>/<total> done — <step title>
```

**Track and persist learning signals** for each step that completes (or fails):
- `step_number`: which step
- `step_title`: the step's title from implement.md
- `fix_attempts`: number of fix attempts (0 if none needed)
- `fix_succeeded`: how many fix attempts succeeded
- `fix_failed`: how many fix attempts failed
- `heal_cycles`: number of healing cycles invoked (0 if none)
- `heal_succeeded`: how many heal cycles succeeded
- `heal_failed`: how many heal cycles failed
- `fix_types`: list of error types encountered (e.g., "compilation", "test-failure", "review-rejection")

**Persist immediately after each step** (not deferred to end-of-run):

```bash
mkdir -p .ai/learning/raw
```

If fix attempts occurred for this step, append one JSONL line per attempt to `.ai/learning/raw/fixes.jsonl`:
```json
{"timestamp":"<ISO-8601>","ticket":"<id>","step":<N>,"error_type":"<type>","fix_description":"<what was done>","result":"<success|failed>"}
```

**Incremental pattern promotion:** After appending, check if any pattern in `fixes.jsonl` now has 3+ successes and 0 failures. If so, promote it immediately (see "Completion summary + log run + promote fixes" for format). This ensures learning survives even if the run is interrupted.

### Completion summary + log run + promote fixes

After all steps are done:

<!-- standalone-only — emit only when $ORCHESTRATED == 0 -->

When running standalone (`$ORCHESTRATED == 0`), emit:

```markdown
## Execution Complete

**<count> steps** executed — <count> succeeded, <count> failed, <count> self-healed.

| Step | Status | Note |
|------|--------|------|
| 1: <title> | done | committed <sha> |
| 2: <title> | done | committed <sha> |
<... one row per step ...>

<If any steps failed:>
### Blocked Steps
- Step <N>: <title> — <error summary>

<If cross-repo note from implement.md:>
### Other repos required
<repo list from implement.md>

### Next step:
- `/dx-step-build` — build and verify
```

When orchestrated (`$ORCHESTRATED == 1`), skip the above block entirely. The orchestrator (`dx-agent-all`) reads `$SPEC_DIR/dev-all-progress.md` directly to summarize step counts and present next-steps. The Cross-Repo Note (when `implement.md` has "Other repos required") still belongs in the orchestrator's Final Summary — pass it through via the `## Return` block's `summary` (truncated) and `next_action` fields.

**Log run record:**

```bash
mkdir -p .ai/learning/raw
```

Append one JSONL line to `.ai/learning/raw/runs.jsonl`:
```json
{"timestamp":"<ISO-8601>","ticket":"<id>","flow":"step-all","total_steps":<N>,"steps_completed":<N>,"fix_attempts":{"succeeded":<N>,"failed":<N>},"heal_cycles":{"succeeded":<N>,"failed":<N>},"step_titles":["<title1>","<title2>"]}
```

Use Bash to append — `echo '<json>' >> .ai/learning/raw/runs.jsonl`

Clear the step-loop marker:

```bash
rm -f .ai/run-context/step-loop.flag
```

**Final promotion sweep:**

Run one final pattern promotion check (same logic as incremental promotion in "Log progress + track fix patterns") to catch any patterns that crossed the 3-success threshold during the last step. This is a safety net — most promotions happen incrementally.

Read `.ai/learning/raw/fixes.jsonl`. Group entries by `error_type` + `fix_description`. For each combination with **3+ successes AND 0 failures**:
- Generate slug from error type (e.g., `compilation-missing-import`)
- Skip if `.claude/rules/learned-fix-<slug>.md` already exists (promoted earlier)
- Otherwise create:
  ```markdown
  # Learned Fix: <error_type>

  When encountering: <error_type>
  Apply this fix: <fix_description>

  Evidence: <N> successful applications across <ticket list>.
  ```
- Print: `Learning: Promoted fix pattern to .claude/rules/learned-fix-<slug>.md — <fix_description>`

**Summary message:**

If fix patterns were logged:
- Print: `Learning: <N> fix patterns logged, <M> promoted to rules.`

If no fix patterns at all:
- Print: `Learning: Clean run — no fixes needed.`

### STOP: Human intervention needed

The execution loop has been halted. Either:
- A step was marked **unrecoverable** after 2 fix attempts + healing
- **2 healing cycles** were exhausted on the same original step

Print the blocked step number, the error type, and a summary of what was tried. The user must manually intervene (edit `implement.md`, fix the environment, or re-plan).

Log the run anyway — append the same `runs.jsonl` record as the completion node, with `"stopped":"<step N: reason>"` added and `steps_completed` < `total_steps`. Then clear the marker (`rm -f .ai/run-context/step-loop.flag`) and end with the `## Return` block (`verdict: fail`).

## Run Result

Per `../../shared/run-result.md` (never fail the run because of it): `run-result.sh --start --skill dx-step-all --id <id> --progress-file dev-all-progress.md` after **Locate spec dir + check run-state** (the progress file the step rows above go to, so an interrupted run names its step); at both exits (**Completion summary + log run + promote fixes**, **STOP: Human intervention needed**), next to the `runs.jsonl` line, `run-result.sh --skill dx-step-all --id <id> --status <done|blocked> --next "<next step>" --summary "<one line>" --metric steps_done=<n> --metric steps_total=<n> --metric fix_attempts=<n> --metric heals=<n> [--metric fail_at="Step N"]`. Completion → `done` (`--next` `/dx-step-build <id>`, or `none` when orchestrated); STOP: Human intervention needed → `blocked` (`--next` `/dx-step-all <id>` after the fix). Under `/dx-agent-all` or `/dx-bug-fix` this is its own file, `dx-step-all-<id>.json`.

## Examples

### Execute full plan
```
/dx-step-all 2416553
```
Reads `implement.md` from `.ai/specs/2416553-add-layout-switcher/`, finds 6 pending steps, and runs each through dx-step (which handles implement + test + review + commit internally). Prints progress after each step.

### Resume after partial completion
```
/dx-step-all 2416553
```
If steps 1-3 are already `done`, picks up at step 4 and continues. Only pending steps are executed.

### Self-healing on failure
When step 3 fails twice, triggers `dx-step-fix` in heal mode which analyzes the error, creates a corrective step 3a, executes it, then retries step 3. If healing also fails after 2 cycles, stops and reports.

## Troubleshooting

### "No pending steps" but plan isn't done
**Cause:** Steps are marked `blocked` or `in-progress` from a previous interrupted run.
**Fix:** Open `implement.md` and reset the stuck step's status to `pending`, then re-run.

### Build fails repeatedly on the same step
**Cause:** The plan step has incorrect instructions or missing context.
**Fix:** Let self-healing run (2 fix attempts + 2 heal cycles). If still failing, run `/dx-step-fix` manually to diagnose, or edit `implement.md` to fix the step instructions.

### "Cannot execute on protected branch"
**Cause:** You're on `development`, `main`, or `master` instead of a feature branch.
**Fix:** The branch guard should auto-create a feature branch. If it fails, manually create one: `git checkout -b feature/<id>-<slug>`.

## Decision Examples

### Heal: Flaky Test
**Failure:** Test passes locally but fails in step execution (timing-dependent assertion)
**Consecutive failures:** 2
**Decision:** HEAL — test is flaky. Fix: add wait/retry in test assertion.

### Escalate: Architecture Mismatch
**Failure:** Step creates a new utility, but existing utility covers the need
**Consecutive failures:** 2
**Decision:** ESCALATE — plan problem, not code problem. Report: "Step 4 violates reuse rule. Existing `forms.js:validateField()` covers this need."

## Success Criteria

- [ ] All steps in implement.md have status: done, blocked, or skipped
- [ ] No steps remain in pending or in-progress
- [ ] Build command exits 0 after final step
- [ ] run-state.json deleted (clean completion)

## Rules

- **Coordinator only** — never implement code yourself. Always delegate via Skill tool.
- **Sequential execution** — steps must run in order. Never parallelize steps.
- **2-strike then heal** — after 2 consecutive fix failures, invoke step-fix in heal mode before giving up.
- **2 healing cycles max** — after 2 healing cycles on the same original step, stop for real.
- **Progress reporting** — print status after each step so the user can follow along.
- **Re-read metadata between steps** — run `plan-metadata.sh` between steps to get the latest status (skills update implement.md). Especially important after step-fix creates new steps. Never read full implement.md in the orchestrator — workers handle that.
- **Don't skip blocked steps** — if a step is blocked and healing failed, stop. Steps have dependencies.

## Platform Compatibility

This skill uses `Skill()` tool calls which work on both Claude Code and Copilot CLI.

**Copilot CLI / VS Code Chat fallback:** If subagent skill invocation fails, run the skills manually in sequence for each plan step:
1. `/dx-step <step-number>` — execute a single step (implement + test + review + commit)
2. On failure: `/dx-step-fix <spec-dir>` — attempt repair (up to 2 tries)
3. On persistent failure: `/dx-step-fix <spec-dir> --heal` — diagnose and create corrective steps
4. Repeat from step 1 for each pending step in `implement.md`

## Return

This skill runs in a forked context. It MUST end with a `## Return` block per `plugins/dx-core/shared/skill-return-contract.md`.

Examples:

```markdown
## Return
verdict: pass
summary: Executed 4 steps; 3 commits; 1 self-heal cycle on Step 3 (lint no-shadow).
artifacts:
  - .ai/specs/2490722-microsite/dev-all-progress.md
  - .ai/specs/2490722-microsite/run-state.json
next_action: continue to Phase 4 (build)
```

```markdown
## Return
verdict: fail
summary: Step 2 blocked after 2 fix attempts — JS test pollution; manual intervention needed.
artifacts:
  - .ai/specs/2490722-microsite/dev-all-progress.md
  - .ai/specs/2490722-microsite/run-state.json
next_action: human fix Step 2; re-run /dx-step-all
```
