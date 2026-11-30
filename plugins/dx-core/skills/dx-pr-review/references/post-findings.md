# Post Findings — Standalone Procedure

This reference describes the standalone posting procedure for PR review findings saved to disk by `/dx-pr-review`. Used by automation pipelines and when posting is deferred from the review step.

## 1. Load Findings File

```bash
cat .ai/pr-reviews/pr-<id>-findings.md
```

If not found, stop with: `No findings file for PR #<id>. Run /dx-pr-review first.`

Parse the metadata section — extract: PR ID, title, repo name, repo ID, project, author, source branch, target branch, review commit, verdict, patch file reference.

Parse the issues section — extract each issue: severity, file, start line, end line, fixable flag, comment text.

Parse the summary section — extract the summary text.

## 2. Load Patches (optional)

Check if a patch file exists:

```bash
cat .ai/pr-reviews/pr-<id>.patch 2>/dev/null
```

If found, read and split by `diff --git` markers into per-file patches. Map each file patch to its corresponding issue by matching the file path.

## 3. Load MCP Tools

```
ToolSearch("+ado pull request thread")
ToolSearch("+ado repo")
```

Resolve the repo ID if not in findings metadata:

```
mcp__ado__repo_repository
  action: "get"
  project: "<project>"
  repositoryNameOrId: "<repo name>"
```

## 4. Post Issue Threads

### Idempotency — skip threads you already posted

**Before posting anything**, fetch the PR's existing threads so a re-run never double-posts. A re-run happens on a manual or build-validation run of a PR already reviewed, or when the queue re-selects a PR that has had a new push since the last `[AI Review]` summary, or a reply on one of the bot's threads newer than the `Threads read:` stamp of the bot's newest `[AI Review] Follow-up` note (else its newest comment) — that run is a follow-up, see `SKILL.md` 4-F and 5-F step 6. (The queue skips a PR with no push since that summary and no such reply, so a run that crashed before voting, or a `NoVote` verdict, is not retried on the same commit: re-run it with an explicit `prUrl`.)

```
mcp__ado__repo_pull_request_thread
  action: "list"
  repositoryId: "<repo ID>"
  pullRequestId: <PR ID>
```

Build a set of `(filePath, startLine)` from existing threads anchored to a file (`threadContext.filePath` + `threadContext.rightFileStart.line`). Also note whether any existing thread's first comment already contains the `**[AI Review]` marker (the summary thread).

- **Skip** any finding whose `(filePath, startLine)` already has a thread — it was posted on a prior run. Log `already posted: <file> L<line>` and continue.
- **Skip** the summary thread (step 5) if an `**[AI Review]` summary already exists.
- If **every** finding and the summary are already posted, post nothing and go straight to the vote (step 6). This is the crash-before-vote recovery path — it makes the whole procedure safe to re-run.

For each issue in the findings (that survived the idempotency skip above):

### Without patch (no patch file, or issue not fixable)

```
mcp__ado__repo_pull_request_thread_write
  action: "create"
  repositoryId: "<repo ID>"
  pullRequestId: <PR ID>
  content: "<comment text>"
  filePath: "<file path>"
  rightFileStartLine: <start line>
  rightFileEndLine: <end line>
  rightFileStartOffset: 1
  rightFileEndOffset: 1
  status: "Active"
```

**Inline positioning rules:**
- `filePath` must start with `/` and be relative to repo root (e.g., `/ui.frontend/src/brand/components/hero/brand-hero.js`)
- Parse line numbers from the findings table `Line(s)` column: `L42-L45` -> `rightFileStartLine: 42`, `rightFileEndLine: 45`
- Single-line findings (e.g., `L42`): set both start and end to the same line
- If line numbers are missing or the issue is file-level, omit `filePath` and all `rightFile*` params — this creates a PR-level comment instead of an inline one
- Always set `rightFileStartOffset: 1` and `rightFileEndOffset: 1` (column precision not available)
- Right-side line numbers refer to the NEW version of the file (post-change)

### With patch (patch file exists and issue is fixable)

Format the comment with an embedded patch:

```markdown
<issue comment text>

<details>
<summary>Proposed fix (click to expand)</summary>

\`\`\`diff
<per-file unified diff for this issue's file>
\`\`\`

To apply: `git apply` the patch from the summary comment, or copy this diff.
</details>
```

> **CRITICAL — diff rendering in `<details>` blocks:**
> 1. **Blank line after `</summary>` is mandatory** — without it, ADO won't process the code fence as markdown
> 2. **NEVER HTML-encode diff content** — write raw `<p>`, `<span>`, `<div>`, NOT `&lt;p&gt;`, `&lt;span&gt;`, `&lt;div&gt;`. The code fence handles escaping for display. HTML-encoding creates double-encoding that shows literal `&lt;` text to the reader.
> 3. **Always include the triple-backtick code fence** with `diff` language tag — without it, HTML tags in the diff get parsed as actual HTML

Post with the same `mcp__ado__repo_pull_request_thread_write` (`action: "create"`) call.

If a thread fails to post: log the error and continue with remaining issues.

## 5. Post Summary Thread

Post a general PR comment (no `filePath`) with the review summary:

Keep the `Reviewed commit:` line: a pipeline run has no session file, so a later follow-up rebuilds its diff anchor from it (`SKILL.md` 4F-1). Later follow-ups move the anchor with the same line in their `[AI Review] Follow-up` note; the summary itself is never re-posted.

### Without patches

```markdown
**[AI Review] Verdict: <verdict>**

Reviewed <N> files — <M> issues found.
Reviewed commit: `<first 12 chars of review commit>`

<summary text>

| # | Sev | File | Line(s) | Comment |
|---|-----|------|---------|---------|
| 1 | MUST-FIX | `file.js` | L42-L45 | <short description> |
| 2 | QUESTION | `file.js` | L10 | <short description> |
```

### With patches

```markdown
**[AI Review] Verdict: <verdict> — with proposed fixes**

Reviewed <N> files — <M> issues found, <K> with proposed patches.
Reviewed commit: `<first 12 chars of review commit>`

<summary text>

| # | Sev | File | Line(s) | Comment | Patch |
|---|-----|------|---------|---------|-------|
| 1 | MUST-FIX | `file.js` | L42-L45 | <short description> | included |
| 2 | QUESTION | `file.js` | L10 | <short description> | — |

<details>
<summary>Full combined patch (click to expand)</summary>

\`\`\`diff
<full combined patch from pr-<id>.patch>
\`\`\`

To apply all fixes:
\`\`\`bash
git apply pr-fixes.patch
\`\`\`
</details>
```

## 6. Set Vote

In a **local** non-interactive run (autopilot, headless, prompt says `autonomous` — `DX_PIPELINE_MODE` not `true`) the vote would be cast under the developer's own identity, so it is **opt-in per repo**:

```bash
AUTO_VOTE=$(bash .ai/lib/dx-common.sh yaml-val preferences.auto-vote 2>/dev/null)
```

- not `true` (default) — **skip this step**: report the verdict in the summary and record `**Vote:** skipped (local run)` in the session file.
- `true` — cast the vote from the verdict exactly as the **Automation** column below (same clamps, no `AskUserQuestion`), including the `A valid reviewer must be supplied` recovery.

Pipelines vote as their service account and always keep this step.

Determine vote from the verdict in the findings:

| Verdict | Interactive `vote` | ADO int | Automation `vote` (clamped — never positive on a blocking issue, never hard-blocking) |
|---------|-------------|---------|---------|
| `approved` | `Approved` | 10 | `Approved` (+10) |
| `approved-with-suggestions` | `ApprovedWithSuggestions` | 5 | `ApprovedWithSuggestions` (+5) |
| `changes-requested` | `WaitingForAuthor` | -5 | **`NoVote` (0)** |
| `rejected` *(explicit block)* | `Rejected` | -10 | **`NoVote` (0)** |
| *(clear existing vote)* | `NoVote` | 0 | `NoVote` (0) |

Cast the vote via MCP:

```
mcp__ado__repo_pull_request_write
  action: "vote"
  repositoryId: "<repo ID>"
  pullRequestId: <PR ID>
  vote: "<Approved | ApprovedWithSuggestions | WaitingForAuthor | Rejected | NoVote>"
```

**If the vote fails with `A valid reviewer must be supplied`**, the caller is not yet an *individual* reviewer on this PR (being a member of a group reviewer does not count). The `vote` action takes no reviewer ID and does not reliably add the caller first (`@azure-devops/mcp` 2.10.0–2.11.0 `PUT .../reviewers/{self}` is rejected for a non-reviewer), so add yourself, then vote once more:

1. **Your identity ID** is the `author.id` of the `**[AI Review]` summary comment — the one you posted in step 5, or the existing one found by the idempotency check in step 4. Do not guess it from `git config user.email`: in a pipeline that is the build agent, not the token owner.
2. Add yourself as an optional reviewer:
   ```
   mcp__ado__repo_pull_request_write
     action: "update_reviewers"
     repositoryId: "<repo ID>"
     pullRequestId: <PR ID>
     reviewerIds: ["<your identity ID>"]
     reviewerAction: "add"
   ```
3. Repeat the `vote` call above — once. If it fails again, stop retrying: report the vote as failed (`verdict: warn`) with the ADO error text.

Only take this path on that specific error. Do not add yourself pre-emptively: `update_reviewers` on an identity that is already a reviewer is not needed, and a different error (permissions, PR not found) will not be fixed by it.

Detect automation the same way the main skill does (do NOT rely on prompt keywords):

```bash
(
AUTOMATION=0
[ "${DX_PIPELINE_MODE:-}" = "true" ] && AUTOMATION=1
FLAG=".ai/run-context/orchestrating.flag"
if [ -f "$FLAG" ]; then
  MTIME=$(date -r "$FLAG" +%s 2>/dev/null || stat -c %Y "$FLAG" 2>/dev/null || stat -f %m "$FLAG" 2>/dev/null || echo 0)
  if [ $(( $(date +%s) - ${MTIME:-0} )) -lt 7200 ]; then AUTOMATION=1; fi
fi
echo "automation=$AUTOMATION"
exit 0
)
```

**When `AUTOMATION=1`** (pipeline / orchestrated, or a local non-interactive run with `preferences.auto-vote: true`): cast the vote automatically from the verdict, **clamped at both ends**. An autonomous agent must neither hard-block a human's PR nor *approve* one it found a blocking bug in:

- `approved` → `Approved` (+10), `approved-with-suggestions` → `ApprovedWithSuggestions` (+5) — positive votes are fine **only when there is no MUST-FIX**.
- `changes-requested` / `rejected` → **`NoVote` (0)**. Never `WaitingForAuthor`/`Rejected` (don't hard-block), but also never a positive `ApprovedWithSuggestions`/`Approved` — a positive vote counts toward branch-policy minimum-approvals and auto-complete, so approving a PR with a known MUST-FIX would actively help merge the bug. `NoVote` leaves the decision entirely to a human: the bot has stated its concern and explicitly declined to approve.

The findings carry the signal; a human casts any approving **or** blocking vote.

When you clamp a `changes-requested`/`rejected` verdict to `NoVote`, the **summary thread (step 5) MUST state plainly that the bot is NOT approving because of a blocking-level (MUST-FIX) concern, and a human must review before merge** — keep the `MUST-FIX` severity labels on the individual issue comments intact. Do NOT write "neither blocks merge" or any phrasing that softens the MUST-FIX; sharpen it ("not approving — blocking concern flagged for a human"). You MUST NOT call `AskUserQuestion`.

**When `AUTOMATION=0`** (user invoked directly): use `AskUserQuestion` to confirm the vote, map the choice to the enum, then call `repo_pull_request_write` with `action: "vote"`.

## 7. Update Session

Fill `.ai/pr-reviews/pr-<id>-findings.json` (when it exists): for each issue the `thread_id` of its posted thread and `patch: true` when a patch went with it, and `summary_thread_id`; an issue that failed to post keeps `thread_id: null`. Then update the existing session file `.ai/pr-reviews/pr-<id>.md` (or create it if it doesn't exist) with thread IDs from the posted comments and the `**Vote:**` line — the vote cast in step 6, `skipped (local run)` when step 6 was skipped, or `skipped` when the user chose comments only. Follow the same format as `/dx-pr-review` step 10.

## 8. Report

Print a summary of what was posted:

```
Posted <N> review threads to PR #<id>
<if patches: <K> threads include fix patches>
Vote: <verdict>
Threads: <list of thread IDs>
```

## Rules

- **Read-only** — never modifies code, never pushes, only reads saved files and posts to ADO
- **Findings required** — always requires `.ai/pr-reviews/pr-<id>-findings.md` from a prior `/dx-pr-review` run
- **Patches optional** — posts with patches if `.ai/pr-reviews/pr-<id>.patch` exists, plain comments otherwise
- **Continue on failure** — if one thread fails to post, log and continue
- **Collapsible patches** — use `<details>` with mandatory blank line after `</summary>`, never HTML-encode diff content
- **MCP tools are deferred** — always load via ToolSearch before first use
- **URL project precedence** — if a PR URL was provided, use the project from the URL, not from config
- **Automation-safe** — no `AskUserQuestion` calls when running in pipeline context
- **Local vote is opt-in** — a local non-interactive run votes only with `preferences.auto-vote: true`, with the Automation clamps
