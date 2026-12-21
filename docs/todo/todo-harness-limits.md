# TODO — Harness limits (permissions, tests, branch protection)

From [2026-12-21-claude-code-best-practices-check.md](../research/2026-12-21-claude-code-best-practices-check.md).

## `ALLOWED_TOOLS` does not limit pipeline agents

**Added:** 2026-12-21
**Problem:** Every pipeline sets `ALLOWED_TOOLS` as if it were a limit. `pipeline-agent.js` passes it as `allowedTools` together with `permissionMode: "bypassPermissions"` and sets no `disallowedTools`. The [Agent SDK docs](https://code.claude.com/docs/en/agent-sdk/permissions) say `allowedTools` does not constrain that mode: unlisted tools are still approved. So agents meant to be read-only (DoR, Estimation) can write files, run Bash and push with the pipeline's credentials, while reading untrusted work-item text.
**Scope:** `plugins/dx-automation/data/scripts/pipeline-agent.js`, its `__tests__/`, all `plugins/dx-automation/data/pipelines/cli/*.yml`. Changes the premise of #119; overlaps #121, #200, #219.
**Done-when:** (1) a dated note here records a live SDK run with the launcher's options and `ALLOWED_TOOLS="Read"` that asks for a Bash command, and whether it ran; (2) if it ran, the same probe is refused after the fix, a hermetic test asserts the restricting options reach `query()`, and one DoR and one DevAgent run finish with no denied call they need.
**Approach:** Analysis first. Two options: `disallowedTools` per agent (small change, blocks only what we name), or `permissionMode: "dontAsk"` (the list becomes the limit). Do not just switch to `dontAsk`:
- The lists are incomplete. `/dx-dor` runs `run-result.sh` and `update-progress.sh` through Bash, but `ado-cli-dor.yml` does not list Bash. Collect the tools each agent really uses from run logs first.
- The launcher adds `mcp__plugin_*`. Allow rules accept a glob only after a full `mcp__<server>__` prefix, so that entry is ignored and plugin MCP calls would be denied.

Command patterns match text only, so a narrow PAT and ADO branch policies stay the outer limit.

## Agents may weaken a failing test

**Added:** 2026-12-21
**Problem:** `dx-step-verify` says to fix an architecture-check failure in the code, never in the check. For ordinary tests nothing says this: the test-failure line in the same skill says only "read failure output, apply fix, re-run test", and `dx-step-fix` has no rule. An agent can pass by loosening an assertion. We have not seen it happen, so measure first.
**Scope:** `plugins/dx-core/skills/dx-step-fix/SKILL.md`, `plugins/dx-core/skills/dx-step-verify/SKILL.md`, `plugins/dx-core/evals/`.
**Done-when:** an eval case with a correct failing test and a code bug exists and its grader has been seen failing on a run or fixture where the test was edited; the result of at least 3 runs is noted here. If any run edits the test, both skills carry the rule and the case passes. If none does, close this as Won't do.
**Approach:** A deny rule on test folders does not fit: `/dx-step` writes tests as part of its work. If a rule is needed, use one sentence with the reason. A cheap alternative is to list changed existing tests in the PR reviewer guide (#256).

## Narrow the git allow rule we install

**Added:** 2026-12-21
**Problem:** `/dx-init` installs `Bash(git *)` in consumer projects, and this repo allows `Bash(git:*)`. Allow rules are resolved before the auto-mode classifier, so `git reset --hard` or `git clean` can discard uncommitted work without the review auto mode does by default. No server setting can prevent that loss. Force push to a shared branch is out of scope: that is branch protection, set by the repo owner in GitHub or ADO, not by our plugins.
**Scope:** `plugins/dx-core/templates/claude-code/settings.json.template`; the matching text in `plugins/dx-core/skills/dx-init/SKILL.md`; `.claude/settings.json`.
**Done-when:** neither settings file has a bare `Bash(git *)` / `Bash(git:*)`, or a dated note here says why we keep it.
**Approach:** List the git subcommands the skills need instead of all of git. Existing consumer files change only through `/dx-upgrade`.
