# TODO: Bugs & Fixes

## Plugin Install Marketplace Qualifier

**Added:** 2026-03-03
**Problem:** `/plugin install dx-aem@dx-aem-flow` resolves `dx-aem` from a *different* marketplace if cached. Claude Code extracts just the plugin name, searches for any `dx-aem@*` match, and returns the first hit — the `@marketplace` qualifier is effectively ignored.
**Scope:** Claude Code CLI internals — not fixable in this repo.
**Done-when:** [anthropics/claude-code#20593](https://github.com/anthropics/claude-code/issues/20593) is closed, AND `/plugin install dx-aem@dx-aem-flow` installs from the correct marketplace when multiple marketplaces exist.
**Approach:** Blocked on upstream fix. Workaround: ensure only one marketplace per plugin name, or delete stale cache (`rm -rf ~/.claude/plugins/cache/<wrong-marketplace>`). Cache location: `~/.claude/plugins/cache/<marketplace>/<plugin>/<version>/`.

## updatedMCPToolOutput Image Replacement

**Added:** 2026-03-03
**Problem:** The `PostToolUse` hook for `mcp__figma__get_screenshot` correctly returns `updatedMCPToolOutput` (a text string with the saved file path), but Claude Code still sends the original base64 image inline to the LLM. The `additionalContext` field works fine — only image replacement doesn't.
**Scope:** Hook definition in `plugins/dx-core/hooks/hooks.json` (PostToolUse matcher for figma screenshot). May be a Claude Code CLI bug.
**Done-when:** After a Figma screenshot call, the LLM context contains only the file path text (from `updatedMCPToolOutput`), NOT the base64 image. Verify by checking token count — screenshot calls should use ~1K tokens, not ~500K.
**Approach:** Possible causes:
- Claude Code sends MCP image content before processing hook output
- `updatedMCPToolOutput` may only work for text, not image content types
- Hook output format may need different structure for image replacement

**Impact:** Low — screenshot saves to disk, `additionalContext` tells the skill where the file is. Only downside is ~500K wasted tokens per screenshot.

**RESOLVED 2026-09-19 — fixed upstream, verified by live probe.** On Claude Code **v2.1.277** a `PostToolUse` hook returning `updatedMCPToolOutput` **does** replace an MCP **image content block**: a probe MCP server returned a 1x1 PNG plus a text marker, the hook returned a replacement string, and the headless run received *only* the replacement text — no image, and the original text block dropped too. `updatedMCPToolOutput` alone is enough (tested with and without `updatedToolOutput`). The ~500 K-token-per-screenshot waste is gone. Note the matcher this item was written against (`mcp__figma__get_screenshot`) no longer exists — screenshots moved to Playwright / chrome-devtools MCP in v3.0.0 — so any *new* screenshot hook can rely on replacement working. GH #16 closed. See [2026-09-19-upstream-dependency-check.md](../research/2026-09-19-upstream-dependency-check.md).

**Upstream check (2026-07-01):** PARTIAL — now actionable. Claude Code v2.1.121 (2026-04-28) generalized `PostToolUse.updatedToolOutput` from MCP-only to **all** tools, but the [hooks docs](https://code.claude.com/docs/en/hooks) do not confirm it replaces an **image content block** (base64) with text — so this specific waste is NOT confirmed fixed. Next step: live re-test against the **current** screenshot hook path (Figma MCP was replaced by Playwright/Chrome-DevTools MCP in the v3.0.0 migration — the old `mcp__figma__get_screenshot` matcher no longer applies). Tracked as GH #16. See [2026-07-01-upstream-dependency-check.md](../research/2026-07-01-upstream-dependency-check.md).

## DoR Comment Deduplication

**Added:** 2026-03-22
**Problem:** Two cross-platform issues cause duplicate DoR comments on ADO work items:
1. **Signature mismatch:** Claude Code posts DoR comments with `<!-- ai:role:dor-agent -->` HTML comment instead of the `[DoRAgent]` text signature specified in `dx-dor/references/comment-format.md`. Copilot CLI can't detect Claude's comment → posts a duplicate.
2. **Copilot CLI bypasses reference file logic:** Generated `dor-report.md` via Python script instead of following `dx-dor/references/comment-format.md`'s comment-checking flow. Never fetched existing comments to check for duplicates.
**Scope:**
- Reference file: `plugins/dx-core/skills/dx-dor/references/comment-format.md` (has correct `[DoRAgent]` signature)
- Skill: `plugins/dx-core/skills/dx-dor/SKILL.md` (standalone DoR check, also called by dx-req Phase 2)
**Done-when:** `grep -n "DoRAgent\|BEFORE posting\|fetch.*comment.*search" plugins/dx-core/skills/dx-dor/SKILL.md plugins/dx-core/skills/dx-dor/references/comment-format.md` shows explicit instructions to (a) use `[DoRAgent]` signature and (b) fetch existing comments before posting.
**Approach:** Standardize on `[DoRAgent]` signature in dx-dor skill and comment-format.md reference. The signature detection and comment-checking flow are now in the standalone `/dx-dor` skill.

## ADO MCP `wit_get_work_item_attachment` truncates large attachments

**Added:** 2026-05-04
**Problem:** `mcp__ado__wit_get_work_item_attachment` silently truncates the base64 payload for some attachments above ~75 KB. The returned bytes decode to a file whose IHDR/dimensions/MIME look correct (so `file --mime-type`, `file -b`, and `PIL.Image.open()` all pass) but whose IDAT stream is incomplete (no IEND chunk). When that file is loaded via the Read tool, Anthropic's vision API does a full decode and returns `API Error: 400 — Could not process image`, aborting the whole turn. Reproducible: WI 2490722 attachment `47ead4d5-723c-413c-8aa2-afe8414ecf1d` returns 74967 bytes; clean MCP fetch and agent-improvised decode produce the same SHA256, so truncation is upstream of any client code. Likely cause: a JSON-RPC message-size cap inside `@azure-devops/mcp` truncating Resource blobs before base64-encoding.
**Scope:** `@azure-devops/mcp` (microsoft/azure-devops-mcp). Local mitigation lives in `plugins/dx-core/data/lib/validate-image.sh` (PNG/JPEG/GIF/WebP structural decode that catches truncation before Read).
**Done-when:** A 100 KB+ ADO attachment fetched via `mcp__ado__wit_get_work_item_attachment` returns the full byte stream — `bash plugins/dx-core/data/lib/validate-image.sh <saved-file>` exits 0 with `ok:` rather than `skip: truncated: ...`. Until then, the validator quarantines truncated files into INDEX.md's `## Skipped` section so dx-req can complete.
**Approach:** File issue against `microsoft/azure-devops-mcp`. Until upstream fix lands, defense-in-depth in the validator is sufficient — affected attachments get skipped rather than 400-ing the turn. Optional follow-up: add a REST-API fallback in `fetch-raw-story.js` that re-fetches with curl + ADO PAT when MCP returns truncated bytes.

**Upstream check (2026-09-19) — UNBLOCKED, fix is ours to make.** Read the tool's source at `@azure-devops/mcp` **v2.10.0** (`src/tools/work-items.ts`, `wit_work_item_attachment`):
- **No size cap in the tool.** It concatenates the whole stream into a Buffer and base64-encodes it unconditionally. So the truncation is *not* in this tool's logic — it is the JSON-RPC/transport boundary, which matches the byte-identical-across-two-paths evidence. Filing upstream stays worthwhile but will not be a quick fix, and there is still no issue for it there.
- **The tool now accepts `savePath`.** When given a relative directory, it does `fs.writeFileSync(path.join(savePath, fileName), buffer)` and returns `Attachment saved to: <path>` — **no base64 crosses the wire at all**, so the truncation cannot occur. Constraints: `savePath` must be relative (absolute paths and `..` are rejected) and resolves against the MCP server's cwd; it throws if the target file already exists.
- **Our code does not use it yet:** `plugins/dx-core/data/lib/fetch-raw-story.js` calls `wit_work_item_attachment` with `{project, attachmentId, fileName}` only, taking the base64 resource path.

**Revised approach:** pass `savePath` (e.g. the spec dir's `images/`) in `fetch-raw-story.js`, drop the base64 decode for that path, keep `validate-image.sh` as the guard, and keep the REST+PAT fallback idea only for older MCP versions. See [2026-09-19-upstream-dependency-check.md](../research/2026-09-19-upstream-dependency-check.md).

**Upstream check (2026-07-01):** STILL UNTRACKED UPSTREAM — no issue exists in `microsoft/azure-devops-mcp` for this truncation bug (closest #392/#1213/#299 are unrelated & closed). Latest ADO MCP is `@azure-devops/mcp` v2.8.0 (2026-06-24). Local tracking issue [#179](https://github.com/easingthemes/dx-aem-flow/issues/179) opened with the ready-to-file report; **still needs submitting to `microsoft/azure-devops-mcp`**. Local `validate-image.sh` mitigation remains required. See [2026-07-01-upstream-dependency-check.md](../research/2026-07-01-upstream-dependency-check.md).

## Forked skills break standalone UX

**Added:** 2026-05-06
**Problem:** Tasks 3-8 of the orchestration-context-pollution rollout (PR #143) added `context: fork` to 6 skills (`dx-pr-commit`, `dx-plan-validate`, `dx-plan-resolve`, `dx-plan`, `dx-req`, `dx-step-all`) and suppressed their inline summary blocks (`## Present Summary`, `## 8.`, `## Execution Complete` → "Suppressed — emit ONLY the `## Return` block"). That's correct when the skill is called by `dx-agent-all`, but `context: fork` is static at skill-definition time — there's no caller-side toggle. So a user running `/dx-req 2435084` standalone now sees only the `## Return` block instead of the human-friendly summary they used to see. Five of the six forked skills (all except `dx-step-all`) are routinely run standalone.
**Scope:**
- `plugins/dx-core/skills/dx-pr-commit/SKILL.md`
- `plugins/dx-core/skills/dx-plan/SKILL.md` (the suppressed Section 8)
- `plugins/dx-core/skills/dx-plan-validate/SKILL.md`
- `plugins/dx-core/skills/dx-plan-resolve/SKILL.md`
- `plugins/dx-core/skills/dx-req/SKILL.md` (the suppressed `## Present Summary`)
- `plugins/dx-core/skills/dx-agent-all/SKILL.md` (each `Skill(...)` call site needs `DX_ORCHESTRATED=1` exported beforehand)
**Done-when:** `/dx-req 2435084` run by a user (no orchestrator) prints the full `## Requirements Pipeline Complete` summary block AND the `## Return` block. `/dx-agent-all <id>` run still emits ONLY the `## Return` block from each forked sub-skill into the orchestrator's tool-result. `grep "DX_ORCHESTRATED" plugins/dx-core/skills/dx-agent-all/SKILL.md` shows the env var being set before each forked-skill invocation. `grep -n "DX_ORCHESTRATED" plugins/dx-core/skills/{dx-req,dx-plan,dx-plan-validate,dx-plan-resolve,dx-pr-commit,dx-step-all}/SKILL.md` shows each skill body branching on it.
**Approach:** Conditional output via env var.
1. In `dx-agent-all`, wrap each forked-skill invocation with `export DX_ORCHESTRATED=1` (and `unset` after, or scope it to the Skill call).
2. In each forked skill body, restore the previously suppressed verbose summary block, but guard with: "When `DX_ORCHESTRATED=1` is set (orchestrator path), emit ONLY the `## Return` block at the end. When unset (standalone path), emit the canonical summary AND the `## Return` block at the end."
3. The `## Return` block stays mandatory as the LAST emitted block in both paths — that way the orchestrator's "read only the Return block" instruction still works (the verbose part is in its tool result but not echoed to the user's main context).
4. Verify both paths empirically: standalone gives full UX, orchestrator path keeps the lean tool-result.

## Subagent hooks

**Added:** 2026-03-03
**Resolved:** 2026-04-25
**Status:** Both Claude Code (`SubagentStart`/`SubagentStop` first-class events since v2.1.x) and Copilot CLI (`agentStop`/`subagentStop` shipped, [#1157](https://github.com/github/copilot-cli/issues/1157)/[#2253](https://github.com/github/copilot-cli/issues/2253) closed 2026-04-07) support these hooks natively. TaskCreate progress already covers most observability needs.
**Implementation guidance (if needed):** Add hooks to `.claude/settings.json` and `.github/hooks/hooks.json` that log agent name, start time, end time, and exit status to `.ai/logs/agents.log`. Useful for pipeline performance optimization in `dx-automation`.
**Evidence:** [2026-04-25-platform-state-update.md](../research/2026-04-25-platform-state-update.md#now-closed--actionable)

## Skill prose still names pre-v2.9.0 consolidated ADO MCP tools

**Status:** Done 2026-09-29 (see Update 2026-09-29 below).

**Added:** 2026-09-02
**Problem:** `@azure-devops/mcp` v2.9.0 consolidated several single-purpose tools into action-dispatched ones: `wit_get_work_item` + `wit_list_work_item_comments` → `wit_work_item` (with an `action` param: `get`/`list_comments`/etc.), `wit_get_work_item_attachment` → `wit_work_item_attachment` (rename only), `repo_get_pull_request_by_id` → `repo_pull_request` (`action: "get"`). This broke `plugins/dx-core/data/lib/fetch-raw-story.js`, which called the old names directly via JSON-RPC and got no match — flagged and fixed in a separate pass. The same old names are still referenced as literal MCP tool calls in ~20 `SKILL.md`/reference files, which risks the same "tool not found" failure wherever a skill or agent expects to call them by exact name rather than via natural-language tool resolution.
**Scope:** `plugins/dx-core/skills/{dx-req,dx-req-dod,dx-req-tasks,dx-dor,dx-bug-triage,dx-bug-all,dx-agent-re,dx-simple,dx-pr-answer,dx-pr-review,dx-pr-review-report,dx-pr-review-all,dx-pr-reviews-report,dx-ticket-analyze,dx-doc-retro,dx-estimate}/`, `plugins/dx-core/shared/git-rules.md`, `plugins/dx-hub/skills/{dx-hub-dispatch,dx-hub-init}/`, `plugins/dx-aem/skills/aem-qa-handoff/`.
**Done-when:** `grep -rln 'wit_get_work_item\b\|wit_list_work_item_comments\|wit_get_work_item_attachment\|repo_get_pull_request_by_id' plugins/` returns nothing (or only files where the reference is clearly historical/comparison prose, not an instruction to call the tool by that name).
**Update 2026-09-17 (partial progress):** `plugins/dx-core/skills/dx-req/SKILL.md` is **done** — all 8 references renamed (`wit_work_item` with `action:`, `wit_work_item_attachment`, `repo_pull_request` with `action:`) and `expand` recased. Review flagged that the half-updated state it was left in (old tool name + new enum casing) matched no real API, which is a fair reason not to leave a file half-swept. Accurate remaining scope: **36 files** under `plugins/` still match the old names — the earlier "~20" undercounted. The consolidation also changed the `expand` enum on `wit_work_item` — it is built from the `WorkItemExpand` TS enum *keys*, so the accepted values are capitalized (`None|Relations|Fields|Links|All`). Lowercase `"all"`, valid on the old `wit_get_work_item`, now fails zod validation before the handler runs. Fixed in `fetch-raw-story.js` and recased in the three `dx-req/SKILL.md` references; **any other prose this sweep touches must recase `expand` as well as rename the tool.** Separately, v2.10.0 wraps tool output in `<<nonce>> [UNTRUSTED …] <<nonce>>` sentinels, which broke `JSON.parse` in `fetch-raw-story.js` (silently — empty story, exit 0); handled there by `parseToolText`, but any other script parsing MCP text output needs the same treatment.
**Approach:** Sweep each file, replace the old tool name + implicit params with the new action-dispatched call (see `fetch-raw-story.js` diff in the same commit for the exact old→new mapping and param shapes). Low risk — these are prose instructions to the model, which may already fuzzy-resolve via `ToolSearch`, but exact names should be kept current to avoid relying on that fallback.
**Update 2026-09-29 (closed):** The consolidation was far wider than the four names above — ~25 old tools, including every `repo_*` PR/thread tool, `wit_add_work_item_comment`, `wit_create_work_item`, `wit_add_child_work_items`, `wit_update_work_items_batch`, `wit_link_work_item_to_pull_request`, and all `wiki_*` page tools. Schemas were dumped from the v2.10.0 npm package (`server.tool` registrations under `dist/tools/`) and written to [`docs/reference/ado-mcp-tools.md`](../reference/ado-mcp-tools.md); 48 files swept, including pipeline `ALLOWED_TOOLS` in `ado-cli-{bug-fix,hub,simple}.yml` — which had been listing tools that no longer exist. Behaviour changes found on the way:
- `repo_pull_request_thread_write` `reply` has **no `parentCommentId`** — it always posts at thread level. DxPRAnswer/DxPRFix lost per-comment replies; nothing to do unless upstream adds it back.
- `wit_work_item_write` `create` has **no parent param**; `aem-qa` now links the Bug with a second `wit_work_item_link_write` call. `add_child` items require `description`.
- `repo_pull_request` `get` returns the raw PR, so `mergeStatus` is the numeric REST enum (`2` = conflicts) — `shared/git-rules.md` updated.
- Comment `format` now defaults to `Markdown`; enums are case-sensitive (`Markdown`, `Relations`, `Active`).
- Allowing a `*_write` tool in `ALLOWED_TOOLS` now allows **every** action on it (e.g. `repo_pull_request_write` includes `vote` and `update`) — noted for #119.
- ~~Open, not fixed here: `aem-qa-handoff` still says ADO MCP cannot edit comments~~ — moot 2026-11-26: `aem-qa-handoff` was removed (TODO-286); `dx-qa-handoff` posts a short `[QAHandoff] Updated` comment instead of editing.
- Unverified live: none of the new call shapes were run against a real ADO org; confirmation needs a live run (the prose is checked against the package schema only).

## `allowed-tools` values may grant nothing on Claude Code

**Added:** 2026-09-19
**Problem:** 64 of 77 skills set `allowed-tools` to lowercase values — `["read", "edit",
"write", "search", "agent", "AEM/*", "playwright/*"]` — taken from the recommendation
table in `docs/reference/allowed-tools-compatibility.md`, which is shaped around Copilot
CLI's tool vocabulary. Claude Code's actual tool names are `Read`, `Edit`, `Write`,
`Bash`, `Grep`, `Glob`. Whether Claude Code matches `allowed-tools` entries
case-insensitively is **not documented anywhere and has never been tested here**. If it
does not, then 64 skills carry an allowlist that suppresses no permission prompt at all
on the platform we primarily target, and every structural check has been green over it
the whole time — the exact failure mode `CLAUDE.md` describes when it says a structural
check cannot tell you a script works. The field is also not free: `allowed-tools` is
what makes multi-step skills usable without a prompt per tool call, so a dead allowlist
is a real UX regression hiding behind a passing validator.
**Scope:** the 64 `plugins/*/skills/*/SKILL.md` files with an `allowed-tools` key; the
"Recommended Values by Skill Type" table in
`docs/reference/allowed-tools-compatibility.md`; the new mapping in
`docs/reference/skill-frontmatter-compatibility.md`, which currently records this as
explicitly unverified.
**Done-when:** a live probe is recorded in
`docs/reference/allowed-tools-compatibility.md` — two throwaway skills, one with
`allowed-tools: ["bash"]` and one with `allowed-tools: ["Bash"]`, each invoking a Bash
command, with the observed result (prompt suppressed or not) written down per variant
and the Claude Code version it was run on. A changelog entry or a docs sentence does not
close this; the probe does.
**Approach:** Same shape as the two probes in the [2026-09-19 upstream dependency
check](../research/2026-09-19-upstream-dependency-check.md) — throwaway plugin, headless
`claude -p` run. If lowercase does not match, the fix is a value sweep across 64 files
plus a corrected recommendation table, and the table must then say which vocabulary
belongs to which platform rather than offering one list for both. Found by the
[2026-09-19 platform state sweep](../research/2026-09-19-platform-state-sweep.md).

## dx-step-all ran one step per invocation

**Added:** 2026-09-24
**Problem:** `/dx-step-all` executed one step, printed that step's summary, and ended. It wrote no `runs.jsonl` record. `dx-step` had no `context: fork`, so `Skill(dx-step)` loaded dx-step's whole SKILL.md inline into the coordinator. The coordinator then followed dx-step's own ending: "execute exactly one step, then stop" and "Run `/dx-step-all` to continue". It never returned to its graph, so it reached neither exit and never logged. The earlier "partial" runs (6/7, 10/11) had the same failure. They were finished by the parent session sending "keep going", after which the coordinator implemented the remaining steps itself. A headless spike on CLI 2.1.281 reproduced it: an inline worker stopped a 3-iteration coordinator after one iteration in 1 of 2 runs, and a forked worker completed 3 of 3 runs. That rules out a regression. The skill text was byte-identical from v3.6.7 to v3.7.1.
**Scope:** `plugins/dx-core/skills/{dx-step,dx-step-fix,dx-step-all,dx-bug-fix,dx-agent-all}/SKILL.md`, `plugins/dx-core/shared/orchestration-check.md` (§ Step-loop marker), `website/src/pages/learn/_dx-workflow/script.js`.
**Done-when:** `grep -l '^context: fork' plugins/dx-core/skills/dx-step{,-fix}/SKILL.md` lists both, **and** one `/dx-step-all` run in a consumer project with ≥3 pending steps completes them all without a nudge. Its transcript must show a separate subagent per `dx-step` call, and a `"flow":"step-all"` line must land in `.ai/learning/raw/runs.jsonl`.
**Approach:** Worker skills are forked, end with `## Return`, and suppress their human-facing "run X next" hints while `.ai/run-context/step-loop.flag` exists. The coordinator gets a loop invariant (two exits only, a per-iteration `Loop: <P> pending` assertion, a no-progress cap) and branches on Return verdicts. A frontmatter Stop hook guard was considered and rejected. Skill-frontmatter hooks stay registered for the rest of the session. Stop→SubagentStop conversion is documented for agents only. Block decisions have been dropped in some configurations (anthropics/claude-code#86569, #20221). Related: #218 (`plan-metadata.sh` heading fragility; the 2026-09-16 run hit it).

## `fetch-raw-story.js` opens a browser login on every run

**Added:** 2026-10-15
**Problem:** `.ai/lib/fetch-raw-story.js` spawns a fresh `@azure-devops/mcp` per run. The server's default `interactive` auth keeps the MSAL token cache and account in memory only, so every run (and every parallel `/dx-estimate` subagent) opens a browser. The docs claim the token from Claude Code's MCP session is reused — it is not. Developers have no `az` CLI, so `azcli` mode is not an option.
**Scope:** `plugins/dx-core/data/lib/fetch-raw-story.js` (+ `fetch-raw-story.test.js`), `plugins/dx-core/skills/dx-req/SKILL.md` (Auth note, line ~122), optionally `plugins/dx-core/skills/dx-init/SKILL.md` and `cli/lib/scaffold.js` (`.mcp.json` ADO entry). Research: `docs/research/2026-10-15-ado-mcp-auth-reuse.md`.
**Done-when:** Running `node .ai/lib/fetch-raw-story.js <org> <project> <id>` twice in a row on a dev machine without `az` opens the browser at most once; `grep -n "reused — no second prompt" plugins/dx-core/skills/dx-req/SKILL.md` returns nothing; `node --test plugins/dx-core/data/lib/` passes.
**Approach:** Pick after a hands-on test: A) shared local ADO MCP daemon with idle timeout (recommended), B) own PKCE login + refresh-token cache with `--authentication envvar`, C) PAT opt-in. Details and trade-offs in the research doc.

## `dx-estimate` batch mode blocked by `disable-model-invocation`

**Added:** 2026-10-15
**Problem:** `plugins/dx-core/skills/dx-estimate/SKILL.md` sets `disable-model-invocation: true`, and its batch mode (several IDs) dispatches one subagent per ID with the prompt `Run /dx-estimate <id>`. Claude Code 2.1.301 refuses every Skill-tool call to a dmi skill from the model or a subagent: "cannot be used with Skill tool due to disable-model-invocation … Do not replicate this skill's workflow by other means". A subagent prompt that starts with `/dx-estimate` is not expanded either. Both cases were reproduced against a local stub model on 2026-10-15 (`docs/research/2026-10-15-skill-listing-budget.md` §3). So batch estimation cannot work. The single-ID path the Estimation pipeline uses (`-p "/dx-estimate <id>"`) does expand and works.
**Scope:** `plugins/dx-core/skills/dx-estimate/SKILL.md` (batch section, frontmatter).
**Done-when:** `grep -c "There is no batch mode" plugins/dx-core/skills/dx-estimate/SKILL.md` → 1, and `grep -ci batch docs/reference/skill-catalog.md | grep dx-estimate` finds nothing. (Rewritten 2026-10-17: the original check assumed batch would be repaired; it was removed instead.)
**Approach:** (a) drop `disable-model-invocation` and rely on the skill's own confirm-before-post step; or (b) move the per-ID procedure to `references/single.md` and have batch subagents `Read` it. (b) keeps the guard against unprompted estimation.

**Done 2026-10-16 — batch mode removed.** Neither (a) nor (b): batch estimation is not needed for now.
- `dx-estimate` takes one work item ID. If given several, it estimates the first and tells the user to run `/dx-estimate <id>` per remaining story.
- Removed: the "Single or batch?" and "Batch Mode" sections, the batch example, and the batch wording in `description`, `argument-hint` and `docs/reference/skill-catalog.md`.
- `disable-model-invocation` stays, so an estimate is posted only when a person types `/dx-estimate` or the Estimation pipeline runs `-p "/dx-estimate <id>"`. That path was verified to expand a dmi skill.
- If batch comes back, use approach (b) — subagents `Read` a references file — not a Skill call.

## `/auto-status` runs deleted eval scripts

**Added:** 2026-10-15
**Problem:** `plugins/dx-automation/skills/auto-status/SKILL.md` builds its dashboard from three scripts: `node eval/process-dlq.js` (DLQ depth and list), `node eval/cost-report.js` (token budget) and `node eval/rate-limit-report.js` (rate limits). All of `data/eval/` was deleted in `1800b25` (2026-03-22, "remove old custom agent approach"), and `auto-init` no longer copies it. So every `/auto-status` run fails at step 1. Same root cause as `/auto-eval` (#176), found while removing that.
**Scope:** `plugins/dx-automation/skills/auto-status/SKILL.md`; the DynamoDB tables and SQS DLQ named in `infra.template.json` (`storage.*`).
**Done-when:** `grep -n "node eval/" plugins/dx-automation/skills/auto-status/SKILL.md` returns nothing, AND a hub with AWS credentials gets the three dashboard numbers from `/auto-status`.
**Approach:** Replace the scripts with read-only AWS CLI calls built from `infra.json`: `aws sqs get-queue-attributes` on `storage.sqs.dlq.queueUrl` (DLQ depth), and `aws dynamodb get-item` / `query` on the budget and rate-limit tables the Lambda routers write. Check the key schema in `data/lambda/` (`rate-limiter.js`, `dedupe.js`). The second half of Done-when needs a live AWS account.


## Plugin agents set fields Claude Code ignores

**Added:** 2026-11-10
**Problem:** Claude Code drops `hooks`, `mcpServers` and `permissionMode` from agents shipped in a plugin ("for security reasons… not supported for plugin-shipped agents", [plugins reference](https://code.claude.com/docs/en/plugins-reference)). No warning — the agent loads and the field does nothing. We set `permissionMode: plan` on `dx-code-reviewer`, `dx-pr-reviewer` and `aem-fe-verifier`, and `mcpServers:` on five `aem-*` agents. `dx-code-reviewer` has no `tools:` list, so it ran with every tool, Write and Edit included, while the catalog called it read-only. `aem-fe-verifier` lists Write/Edit/createPage and fixes gaps, so real plan mode would have broken it. `scripts/validate-agents.sh` accepted `permissionMode:` in place of `tools:`, so CI passed the dead fields. Found from an external cross-harness capability snapshot (2026-09-29).
**Scope:** `plugins/*/agents/*.md`, `scripts/validate-agents.sh`, `scripts/validate-agents.test.sh`, `docs/reference/agent-catalog.md`, `CLAUDE.md` § Agent Structure, website authoring/technical-ref pages and tip #22.
**Done-when:** `grep -lE "^(hooks|mcpServers|permissionMode):" plugins/*/agents/*.md` returns nothing, AND `bash scripts/validate-agents.test.sh` passes (it includes cases that must fail on each field).
**Approach (done 2026-11-10):** removed the fields. `dx-code-reviewer` now has `disallowedTools: Write, Edit, NotebookEdit` — keeps Bash (git diff) and MCP; Bash can still write, `isolation: worktree` bounds that. `mcpServers:` was redundant: every `aem-*` agent already lists the full `mcp__plugin_dx-aem_*` names in `tools:`, and the plugin `.mcp.json` starts the servers. Validator check 4 rejects the three fields in frontmatter; `tools:` or `disallowedTools:` is now required. Note: the fields still work in a consumer's `.claude/agents/` — so `dx-eject` output could use them, but we keep one source.

## Hooks read `CLAUDE_TOOL_NAME`, which neither Claude Code nor Copilot sets

**Added:** 2026-11-10
**Problem:** **Claude Code does not set it either** (live probe on v2.1.322: PostToolUse env has no `CLAUDE_TOOL_NAME` or `CLAUDE_TOOL_ARG_*`; stdin has `tool_name` and `tool_input`), so every env guard below was dead on Claude Code too, not only on Copilot. In Copilot CLI v1.0.108 plugin `PostToolUse` stdin, the tool name is `tool_name` (file create/edit both arrived as `Edit`) and `CLAUDE_TOOL_NAME` is unset. A separate repo-level `preToolUse` capture used camel-case `toolName`/`toolArgs`. `compaction-reminder.sh` and `screenshot-log.sh` exited at their guard on plugin `PostToolUse` (fixed 2026-11-10 with a stdin fallback and `hook-tool-name.test.sh`). The inline commands in `plugins/dx-core/hooks/hooks.json` (`[ "${CLAUDE_TOOL_NAME:-}" = "..." ] && ...` for Figma screenshot/design-context, Task, validate-plugin-edit) use the same env-only pattern; their runtime behavior was not exercised in this batch.
**Scope:** `plugins/dx-core/hooks/hooks.json` PostToolUse entries; `plugins/dx-core/hooks/scripts/`.
**Done-when:** `bash plugins/dx-core/hooks/hook-tool-name.test.sh </dev/null` passes and `grep -c 'CLAUDE_TOOL_NAME' plugins/dx-core/hooks/hooks.json` is 0 (inline guards moved into scripts that read env or stdin), or the Copilot-side no-op is documented as accepted.
**Approach (done 2026-11-10):** scripts fall back to `tool_name` on stdin. In `hooks.json` the Figma and Task env guards were dropped — each hook has an exact `matcher`, honored on Claude Code and Copilot v1.0.63+. validate-plugin-edit now reads `file_path` from stdin (Claude Code key; on Copilot the edit input key was not captured, so it may stay a no-op there). Verified live on Claude Code v2.1.322 with `--plugin-dir plugins/dx-core`: an edit that broke `.claude-plugin/plugin.json` was blocked with the validator error, and a subagent run wrote `.claude/subagent-log.txt` (the `Task` matcher also matches the `Agent` tool). Side finding: the two Figma hooks call `.ai/lib/figma-screenshot-hook.sh`, which no plugin ships — they stay no-ops.

## Copilot warns on `.claude/agents` after `dx-eject` (ignored fields, unavailable model)

**Added:** 2026-11-10
**Problem:** Copilot CLI cross-reads `.claude/agents/` (v1.0.108 verified). An ejected `dx-code-reviewer` there loads on Copilot with `unknown fields ignored: effort, memory, maxTurns, disallowedTools, isolation` and falls back from `model: opus` to the picker model. `disallowedTools` is dropped, so the read-only guarantee from TODO-261 does not hold on Copilot for ejected agents.
**Scope:** `plugins/dx-core/skills/dx-eject/SKILL.md`, `plugins/*/agents/*.md`.
**Done-when:** `dx-eject` either does not write Claude-format agents where Copilot reads them, or its docs state the Copilot limitation (`grep -n "Copilot" plugins/dx-core/skills/dx-eject/SKILL.md` shows it).
**Approach:** document first; decide whether ejecting agents to `.claude/agents/` should warn on Copilot projects.
**Done 2026-11-10:** documented in `dx-eject` SKILL.md (Troubleshooting entry + "What Still Works" line). No code change: `.github/agents/` wins a name clash and `DxCodeReview` is the Copilot reviewer; a `tools:` allowlist on `dx-code-reviewer` would drop Bash/MCP on Claude Code for a Copilot-only gain.

## Concurrent progress writers lose a row on ubuntu-26.04

**Added:** 2026-11-10
**Problem:** `plugins/dx-core/skills/dx-simple/tests/run-tests.sh` "progress: 25 concurrent writers keep every row" failed on about half the `validate` runs on 2026-11-10, all on the `ubuntu-26.04` runner image (Rust coreutils by default). Never locally: 0/400 on Ubuntu 24.04 + GNU coreutils, also under CPU load. A failing run takes ~1.1s, so it is not the ~10s lock-wait timeout. uutils `mkdir` without `-p` is a single mkdir(2) call, so the mutex itself is not the cause. Suspect: the stale-lock reclaim `find "$LOCK" -maxdepth 0 -mmin +1` in `plugins/dx-core/shared/update-progress.sh` matching a fresh lock, which lets two writers into the critical section. If so, consumers on a uutils system can lose progress rows too.
**Scope:** `plugins/dx-core/shared/update-progress.sh`, `plugins/dx-core/skills/dx-simple/tests/run-tests.sh`, `.github/workflows/validate.yml` (`runs-on` pin).
**Done-when:** `grep -n "runs-on: ubuntu-latest" .github/workflows/validate.yml` matches again AND the test passes on 5 consecutive `validate` runs on ubuntu-26.04.
**Done 2026-11-10:** a failing CI run with the new diagnostics showed `mkdir (uutils coreutils) 0.10.0`, GNU `mv` and GNU `find`, no lock-wait timeout, and the row of one of the first writers missing. So `find` was not the cause: two writers both got exit 0 from `mkdir "$LOCK"` while the lock did not exist yet. Fix in both copies of `update-progress.sh` (`shared/`, `data/lib/`): the lock belongs to whoever creates `$LOCK/owner` with bash `set -C` (O_EXCL open by bash itself), whatever `mkdir` returns. New test "25 writers keep every row even if mkdir never fails" puts a `mkdir -p` wrapper on PATH: fails 3/3 on the old script, passes on the new one. `validate` is back on `ubuntu-latest`. Consumers on a uutils system (Ubuntu 26.04 dev machines, pipelines) had the same row loss.
**Approach:** the test now prints counts, file, writers' stderr and `mkdir`/`mv`/`find` versions on failure. Run it on 26.04 (temporary `runs-on: ubuntu-26.04` in a branch) until it fails, read the evidence, fix the reclaim check (e.g. age from `stat` + `date +%s`, or no `find`), then unpin.


## ensure-feature-branch matches ticket ID as a substring

**Added:** 2026-12-03
**Problem:** Two bugs in `ensure-feature-branch.sh` ([GH #297](https://github.com/easingthemes/dx-aem-flow/issues/297)). (1) Gate 2 accepted any `feature/*` or `bugfix/*` branch whose name *contained* the ticket ID (`[[ "$CURRENT" == *"$TICKET_ID"* ]]`), so for ticket `12345` it kept `feature/123456-bar`, `feature/912345-x` and `feature/99999-fix-12345-regression`, reported `BRANCH_ACTION=existing` and wrote the wrong branch to `.branch` — the new ticket's commits and PR silently landed on another ticket's branch. (2) When leaving another ticket's branch and the target branch existed neither locally nor on `origin`, the script created it from the current HEAD, so the new branch inherited the other ticket's commits.
**Scope:** `plugins/dx-core/data/lib/ensure-feature-branch.sh` and its identical copy `plugins/dx-core/shared/ensure-feature-branch.sh`; callers `dx-req`, `dx-agent-all` (Phase 2.5), `dx-step`, `dx-step-all`, `dx-bug-fix`, `dx-bug-triage`, `dx-simple` (`scripts/resume-check.sh`).
**Done-when:** `GIT_CONFIG_GLOBAL=/dev/null HOME=$(mktemp -d) bash plugins/dx-core/data/lib/tests/ensure-feature-branch.test.sh` passes (it runs against both copies and asserts they are identical; the old script fails 54 of its checks).
**Done 2026-12-03:** the current branch is kept only when it matches `^(feature|bugfix)/<id>(-|$)`. When leaving another ticket's branch, a new branch starts from `origin/<scm.base-branch>` after a fetch, falling back to the local base branch (then the last fetched `origin/<base>`) when the fetch fails, created with `--no-track`. With no `scm.base-branch` configured or found, it keeps the old behaviour (current HEAD) and warns on stderr. Protected branches (`develop`, `main`, `release/*`, …) still branch from the current position. `scm.base-branch` is read through `dx-common.sh yaml-val`. Output keys and values are unchanged. The linked-worktree gate added on `main` in the meantime used the same substring match; it is anchored the same way.
