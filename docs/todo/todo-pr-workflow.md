# TODO: PR workflow follow-ups from issue 312

Accepted skill gaps from [issue 312](https://github.com/easingthemes/dx-aem-flow/issues/312). Implementation plans: [docs/plans/2026-12-19-issue-312-overview.md](../plans/2026-12-19-issue-312-overview.md).

## dx-pr-answer writes a run result on every exit

**Added:** 2026-12-19
**Problem:** `/dx-pr-answer` documents `--start` only when a PR is selected in step 5, and the exit table omits early stops (`not yours`, nothing to answer). Runs that end before step 5 leave no `.ai/run-results/dx-pr-answer-<id>.json`, so a dashboard cannot tell how the run finished.
**Scope:** `plugins/dx-core/skills/dx-pr-answer/SKILL.md`, `plugins/dx-core/data/lib/tests/pr-review-exit-paths.test.sh`, `docs/reference/run-result.md`, optionally `docs/reference/skill-catalog.md`.
**Done-when:** `bash plugins/dx-core/data/lib/tests/pr-review-exit-paths.test.sh` is green, `grep -n 'Before you stop' plugins/dx-core/skills/dx-pr-answer/SKILL.md` finds the new section, and `grep -n 'when that PR is selected for processing (step 5)' plugins/dx-core/skills/dx-pr-answer/SKILL.md` finds nothing.
**Approach:** [docs/plans/2026-12-19-dx-pr-answer-run-result.md](../plans/2026-12-19-dx-pr-answer-run-result.md). Copy the dx-pr-review Before you stop contract. ADO stays on `mcp__ado__*`; no `az` fallback.

## dx-prep and dx-req research stay off live pages

**Added:** 2026-12-19
**Problem:** Prep and requirements research can fetch live QA/UAT/author/publish pages even though those skills are supposed to work from the ticket, spec files, and the local tree. A URL in the story is a locator, not a page to download.
**Scope:** `plugins/dx-core/skills/dx-prep/SKILL.md`, `plugins/dx-core/skills/dx-req/SKILL.md`, `plugins/dx-core/skills/dx-req/references/research-patterns.md`, new `plugins/dx-core/data/lib/tests/prep-req-network.test.sh`.
**Done-when:** `bash plugins/dx-core/data/lib/tests/prep-req-network.test.sh` is green and `grep -n 'No live page fetches'` finds the rule in all three skill/reference files.
**Approach:** [docs/plans/2026-12-19-prep-req-network-boundary.md](../plans/2026-12-19-prep-req-network-boundary.md). Keep tracker MCP and the documented AEM MCP discovery fallback. Do not add an `unknown_host` max-0 eval.

## Reviewer identical-read cap and named force-push refusal

**Added:** 2026-12-19
**Problem:** `dx-pr-reviewer` can repeat the same `git show` / `git diff` of one path. `/dx-pr` and `/dx-pr-commit` allow `--force-with-lease` after rebase but do not name bare `--force` and `-f` as forbidden.
**Scope:** `plugins/dx-core/agents/dx-pr-reviewer.md`, `plugins/dx-core/skills/dx-pr/SKILL.md`, `plugins/dx-core/skills/dx-pr-commit/SKILL.md`, new `plugins/dx-core/data/lib/tests/review-push-hardening.test.sh`.
**Done-when:** `bash plugins/dx-core/data/lib/tests/review-push-hardening.test.sh` is green, `grep -n 'Identical reads' plugins/dx-core/agents/dx-pr-reviewer.md` finds the cap, and `grep -n 'Never `git push --force`'` finds the refusal in both PR skills.
**Approach:** [docs/plans/2026-12-19-review-push-hardening.md](../plans/2026-12-19-review-push-hardening.md). Lease after rebase stays allowed. Do not change dashboard watcher rules.
