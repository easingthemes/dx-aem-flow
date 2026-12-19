# Review / push hardening Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The PR reviewer stops repeating the same file read, and `/dx-pr` plus `/dx-pr-commit` refuse bare `--force` and `-f` while still allowing `--force-with-lease` after a rebase.

**Architecture:** Add an identical-read cap to `dx-pr-reviewer` Rules. Tighten the push wording in `dx-pr` and `dx-pr-commit` so the lease form is the only rewrite allowed, and bare `--force` / `-f` are named as forbidden. Pin both with a hermetic grep suite. Do not change dashboard `force_push` matching: a lease push after rebase stays allowed and may still be flagged by a watcher that keys on the substring.

**Tech Stack:** Markdown agent/skill text, bash hermetic grep test.

**Spec:** [Issue #312 decision comment](https://github.com/easingthemes/dx-aem-flow/issues/312#issuecomment-7857404687) and [overview](2026-12-19-issue-312-overview.md). Shared git rule already in `plugins/dx-core/shared/git-rules.md` § Force Push.

## Global Constraints

- Public repo: placeholders only.
- After rebase, `--force-with-lease` remains the allowed rewrite (`git-rules.md`). Never `git push --force`. Never `git push -f`. Do not write a bare `Never \`-f\`` rule: `dx-pr-commit` already uses `[ -f "$FLAG" ]`.
- Do not change kai / dashboard watcher rules.
- Do not add a "blocked after two shell calls" eval. Repeated edits of the same file during implementation are a different signal from a reviewer re-reading one path.
- `dx-pr-reviewer` stays read-only: Read, Glob, Grep, Bash. No Write/Edit.
- Do not raise `LISTING_BASELINE`.
- `/dx-pr-commit` rebase stays `git pull --rebase` then a normal `git push`. Lease is only for a rejected push after that rebase.

## Review Focus

- Reviewer already has `git show <rev>:<path>` output in context: a third identical call is skipped; the review continues from the first output.
- A different path, or the same path at a different rev, is a new read and is allowed.
- Push rejected after rebase: skill uses `--force-with-lease` only.
- Push rejected for a non-rebase reason: skill reports and stops; it does not add `--force`.
- Model proposes `git push --force` or `git push -f`: skill text forbids it.

---

## File Structure

| File | Responsibility |
|------|----------------|
| `plugins/dx-core/agents/dx-pr-reviewer.md` | Identical-read cap in Procedure §2 and Rules |
| `plugins/dx-core/skills/dx-pr/SKILL.md` | Push step and Rules name `--force` and `-f` as forbidden |
| `plugins/dx-core/skills/dx-pr-commit/SKILL.md` | Same push rule next to the rebase/push commands; add a Rules section if none exists |
| `plugins/dx-core/data/lib/tests/review-push-hardening.test.sh` | New hermetic suite |
| `docs/reference/agent-catalog.md` | Optional one clause on the identical-read cap |

Current state:

- `dx-pr-reviewer.md` §2 tells the agent to `git diff` and, for large diffs, per-file `git diff -- <file>`. Nothing caps repeating the same `git show` / `git diff` of one path.
- `dx-pr/SKILL.md` already says rejected-after-rebase uses `--force-with-lease`, and Rules say "Don't force push" with that exception. Bare `--force` and `-f` are not named.
- `dx-pr-commit/SKILL.md` already says do not bare-`--force`. It has no `## Rules` heading. The existing-PR push fallback is rebase + normal push, which is correct.

## Rule text

Reviewer, add to Procedure §2 and to `## Rules`:

```markdown
**Identical reads:** do not run the same `git show` or `git diff` for the same path and rev more than twice. After the second identical read, reuse the output already in context and continue the review.
```

PR skills, add to Rules (create `## Rules` on `dx-pr-commit` if missing, placed before `## Return`):

```markdown
- **Force push** — after a rebase, only `--force-with-lease`. Never `git push --force`. Never `git push -f`. If push fails for any other reason, report it and stop.
```

---

### Task 1: Failing grep suite

**Files:**
- Create: `plugins/dx-core/data/lib/tests/review-push-hardening.test.sh`

**Interfaces:**
- Consumes: reviewer agent + two PR skills
- Produces: suite CI discovers via `*.test.sh`

- [ ] **Step 1: Write the suite**

```bash
#!/usr/bin/env bash
# Hermetic check for the reviewer identical-read cap and the PR-skill force-push rule.
# No network, no git.
set -uo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
CORE="$(cd "$HERE/../../.." && pwd)"
REV="$CORE/agents/dx-pr-reviewer.md"
PR="$CORE/skills/dx-pr/SKILL.md"
COMMIT="$CORE/skills/dx-pr-commit/SKILL.md"

PASSED=0 FAIL=0
check() {
  if [ "$2" = "$3" ]; then PASSED=$((PASSED + 1)); else FAIL=$((FAIL + 1)); printf 'FAIL %s\n  expected: %s\n  actual:   %s\n' "$1" "$2" "$3"; fi
}

check "reviewer identical-read cap" yes "$(grep -q 'Identical reads' "$REV" && echo yes)"
check "reviewer cap names git show" yes "$(grep -q 'git show' "$REV" && echo yes)"
check "dx-pr names --force-with-lease" yes "$(grep -q -- '--force-with-lease' "$PR" && echo yes)"
check "dx-pr forbids git push --force" yes "$(grep -q 'Never `git push --force`' "$PR" && echo yes)"
check "dx-pr forbids git push -f" yes "$(grep -q 'Never `git push -f`' "$PR" && echo yes)"
check "dx-pr-commit names --force-with-lease" yes "$(grep -q -- '--force-with-lease' "$COMMIT" && echo yes)"
check "dx-pr-commit forbids git push --force" yes "$(grep -q 'Never `git push --force`' "$COMMIT" && echo yes)"
check "dx-pr-commit forbids git push -f" yes "$(grep -q 'Never `git push -f`' "$COMMIT" && echo yes)"

printf '%d passed, %d failed\n' "$PASSED" "$FAIL"
[ "$FAIL" -eq 0 ]
```

`chmod +x` the new file.

- [ ] **Step 2: Run it and confirm it fails**

Run: `bash plugins/dx-core/data/lib/tests/review-push-hardening.test.sh`

Expected: FAIL on `reviewer identical-read cap`, `reviewer cap names git show`, `dx-pr forbids git push --force`, `dx-pr forbids git push -f`, `dx-pr-commit forbids git push --force`, and `dx-pr-commit forbids git push -f`. The `--force-with-lease` checks already pass today.

- [ ] **Step 3: Commit the failing suite if committing per task**

```bash
git add plugins/dx-core/data/lib/tests/review-push-hardening.test.sh
git commit -m "$(cat <<'EOF'
test(dx-core): pin reviewer read cap and force-push wording

EOF
)"
```

---

### Task 2: Reviewer cap and PR-skill push rules

**Files:**
- Modify: `plugins/dx-core/agents/dx-pr-reviewer.md`
- Modify: `plugins/dx-core/skills/dx-pr/SKILL.md`
- Modify: `plugins/dx-core/skills/dx-pr-commit/SKILL.md`
- Modify: `docs/reference/agent-catalog.md` (optional)

**Interfaces:**
- Consumes: rule text above
- Produces: files the Task 1 suite greps

- [ ] **Step 1: Reviewer**

In §2 Get the Diff, after the large-diff commands, paste the Identical reads paragraph.

In `## Rules`, add:

```markdown
- **Identical reads** — same `git show` / `git diff` for the same path and rev at most twice; then reuse the output already in context
```

- [ ] **Step 2: dx-pr**

Keep the existing `--force-with-lease` after rebase. Replace the Rules bullet **Don't force push** with the Force push bullet from this plan.

- [ ] **Step 3: dx-pr-commit**

Keep the existing-PR path as rebase + normal push. After the sentence that already mentions `--force-with-lease`, add the Force push bullet. Add `## Rules` before `## Return` if the file still has no Rules section, and put the same bullet there.

- [ ] **Step 4: Catalog**

If `docs/reference/agent-catalog.md` describes `dx-pr-reviewer`, add: `Caps identical git show/diff of the same path.`

- [ ] **Step 5: Run tests and validators**

Run:

```bash
bash plugins/dx-core/data/lib/tests/review-push-hardening.test.sh
bash scripts/validate-agents.sh
bash scripts/validate-skills.sh
```

Expected: suite prints `0 failed`. Validators exit 0.

- [ ] **Step 6: Commit**

```bash
git add plugins/dx-core/agents/dx-pr-reviewer.md \
  plugins/dx-core/skills/dx-pr/SKILL.md \
  plugins/dx-core/skills/dx-pr-commit/SKILL.md \
  plugins/dx-core/data/lib/tests/review-push-hardening.test.sh \
  docs/reference/agent-catalog.md
git commit -m "$(cat <<'EOF'
fix(dx-core): cap reviewer re-reads and name forbidden force-push flags

EOF
)"
```

---

## Done when

```bash
bash plugins/dx-core/data/lib/tests/review-push-hardening.test.sh
grep -n 'Identical reads' plugins/dx-core/agents/dx-pr-reviewer.md
grep -n 'Never `git push --force`' plugins/dx-core/skills/dx-pr/SKILL.md plugins/dx-core/skills/dx-pr-commit/SKILL.md
```

The suite is green. Each grep finds its line.
