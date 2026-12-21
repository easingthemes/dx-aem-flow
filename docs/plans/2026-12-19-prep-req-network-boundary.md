# Prep / req network boundary Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** `/dx-prep` and `/dx-req` research never fetch live QA, UAT, author, or publish pages. URLs in tickets and specs stay locators for local files and configured MCP.

**Architecture:** Add one network-boundary rule to the three places the model actually reads during prep and research: `dx-prep` Rules, `dx-req` Rules, and `dx-req/references/research-patterns.md`. Keep the existing AEM MCP discovery fallback. Pin the rule with a new hermetic grep suite.

**Tech Stack:** Markdown skill text, bash hermetic grep test.

**Spec:** [Issue #312 decision comment](https://github.com/easingthemes/dx-aem-flow/issues/312#issuecomment-7857404687) and [overview](2026-12-19-issue-312-overview.md).

## Global Constraints

- Public repo: placeholders only. Sample URLs in the skill text use `https://qa.example.com/...` or `http://localhost:4502`, never a consumer host.
- `/dx-prep` still does no new research of its own. It coordinates `/dx-req` and `/dx-plan`.
- `/dx-req` Phase 1 still fetches the work item through ADO/Jira MCP or `.ai/lib/fetch-raw-story.js`. That is tracker I/O, not a live page fetch.
- `/dx-req` Phase 4 step 5b may still call `mcp__plugin_dx-aem_AEM__getNodeContent` and `mcp__plugin_dx-aem_AEM__searchContent` when `component-discovery.md` is missing. That is configured AEM MCP, not `curl` of a page URL.
- Do not add a dashboard `unknown_host` max-0 eval. Writing a URL into a spec file is not a live fetch.
- Do not change dx-automation.
- Do not raise `LISTING_BASELINE`. Do not edit skill `description` lines.

## Review Focus

- A ticket that contains a QA or UAT page URL: research records the URL as text and looks for local templates; it does not `curl` or open the page.
- `/dx-prep` asked to "check the live page": it refuses and continues from spec files.
- Explore subagent prompt includes the no-live-fetch rule, so a child agent does not browse either.
- AEM MCP discovery fallback still allowed when discovery data is missing.
- Local author at the configured `aem.url` is still out of scope for prep/req research; verification skills own live checks.

---

## File Structure

| File | Responsibility |
|------|----------------|
| `plugins/dx-core/skills/dx-prep/SKILL.md` | Prep Rules: no live page fetch |
| `plugins/dx-core/skills/dx-req/SKILL.md` | Req Rules: research stays local / MCP |
| `plugins/dx-core/skills/dx-req/references/research-patterns.md` | Same rule for Explore agents and synthesis |
| `plugins/dx-core/data/lib/tests/prep-req-network.test.sh` | New hermetic suite |
| `docs/reference/skill-catalog.md` | Optional one-clause update on the dx-prep and dx-req rows |

Allowed during prep/req:

- Read files in the repo and `.ai/specs/`
- ADO / Jira tracker MCP already required by the skill
- Wiki / Confluence publish already required by `/dx-prep`
- AEM MCP discovery fallback already documented in dx-req Phase 4 step 5b
- Copy a URL from the ticket into `research.md` as a locator

Forbidden during prep/req:

- `curl`, `wget`, WebFetch, Playwright, or a browser against a page URL
- Fetching QA, UAT, author, publish, or preview hosts to "see the current page"
- Treating a URL in `raw-story.md` as a command to open it

## Rule text (paste verbatim)

Use this bullet in all three files:

```markdown
- **No live page fetches** — do not `curl`, `wget`, WebFetch, Playwright, or open a browser against QA, UAT, author, publish, or preview URLs. A URL in the ticket or a spec file is a locator for local code and configured MCP, not a page to download. ADO/Jira tracker MCP, wiki/Confluence publish, and the documented AEM MCP discovery fallback stay allowed.
```

---

### Task 1: Failing grep suite

**Files:**
- Create: `plugins/dx-core/data/lib/tests/prep-req-network.test.sh`

**Interfaces:**
- Consumes: the three skill/reference files
- Produces: a suite CI will discover (`*.test.sh` under `plugins/`)

- [ ] **Step 1: Write the suite**

```bash
#!/usr/bin/env bash
# Hermetic check that dx-prep and dx-req research forbid live page fetches.
# No network, no git.
set -uo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
CORE="$(cd "$HERE/../../.." && pwd)"
PREP="$CORE/skills/dx-prep/SKILL.md"
REQ="$CORE/skills/dx-req/SKILL.md"
PAT="$CORE/skills/dx-req/references/research-patterns.md"

PASSED=0 FAIL=0
check() {
  if [ "$2" = "$3" ]; then PASSED=$((PASSED + 1)); else FAIL=$((FAIL + 1)); printf 'FAIL %s\n  expected: %s\n  actual:   %s\n' "$1" "$2" "$3"; fi
}

has_rule() { grep -q 'No live page fetches' "$1" && echo yes || echo no; }

check "prep has rule" yes "$(has_rule "$PREP")"
check "req has rule" yes "$(has_rule "$REQ")"
check "research-patterns has rule" yes "$(has_rule "$PAT")"
check "rule names curl" yes "$(grep -q 'curl' "$PAT" && echo yes)"
check "rule keeps AEM MCP fallback" yes "$(grep -q 'AEM MCP discovery fallback' "$REQ" && echo yes)"
check "prep rule keeps wiki publish" yes "$(grep -q 'wiki/Confluence publish' "$PREP" && echo yes)"

printf '%d passed, %d failed\n' "$PASSED" "$FAIL"
[ "$FAIL" -eq 0 ]
```

`chmod +x` the new file.

- [ ] **Step 2: Run it and confirm it fails**

Run: `bash plugins/dx-core/data/lib/tests/prep-req-network.test.sh`

Expected: FAIL on `prep has rule`, `req has rule`, `research-patterns has rule`, `rule names curl`, `rule keeps AEM MCP fallback`, and `prep rule keeps wiki publish`.

- [ ] **Step 3: Commit the failing suite if committing per task**

```bash
git add plugins/dx-core/data/lib/tests/prep-req-network.test.sh
git commit -m "$(cat <<'EOF'
test(dx-core): pin prep/req no-live-fetch rule

EOF
)"
```

---

### Task 2: Add the rule to the three files

**Files:**
- Modify: `plugins/dx-core/skills/dx-prep/SKILL.md` (`## Rules`)
- Modify: `plugins/dx-core/skills/dx-req/SKILL.md` (`## Rules`)
- Modify: `plugins/dx-core/skills/dx-req/references/research-patterns.md` (`## Rules`, and the Explore-agent prompt block under Per-Agent Output Budget)
- Modify: `docs/reference/skill-catalog.md` only if the dx-prep / dx-req rows should mention the boundary

**Interfaces:**
- Consumes: verbatim rule text above
- Produces: files the Task 1 suite greps

- [ ] **Step 1: dx-prep Rules**

Append the verbatim bullet to `## Rules`. Also add one sentence under the intro line "you do no new research": live pages are not a research source; ADO MCP and wiki publish are the expected remote calls.

- [ ] **Step 2: dx-req Rules**

Append the verbatim bullet to `## Rules`.

- [ ] **Step 3: research-patterns.md**

Append the verbatim bullet to `## Rules`.

In the Explore-agent prompt under **Per-Agent Output Budget**, add one line to the `Output rules:` block:

```
- No live page fetches: do not curl, wget, or open QA/UAT/author/publish URLs; search the local tree.
```

- [ ] **Step 4: Run the suite and validators**

Run:

```bash
bash plugins/dx-core/data/lib/tests/prep-req-network.test.sh
bash scripts/validate-skills.sh
bash scripts/test.sh --group lib
```

`skill:dx-prep` is not a `scripts/test.sh` group (`dx-prep` has no `skills/dx-prep/tests/`). The new suite lives under `data/lib/tests/`, so `--group lib` is the matching group.

Expected: `prep-req-network.test.sh` prints `0 failed`. Validators exit 0.

- [ ] **Step 5: Commit**

```bash
git add plugins/dx-core/skills/dx-prep/SKILL.md \
  plugins/dx-core/skills/dx-req/SKILL.md \
  plugins/dx-core/skills/dx-req/references/research-patterns.md \
  plugins/dx-core/data/lib/tests/prep-req-network.test.sh \
  docs/reference/skill-catalog.md
git commit -m "$(cat <<'EOF'
fix(dx-core): keep dx-prep and dx-req research off live pages

EOF
)"
```

---

## Done when

```bash
bash plugins/dx-core/data/lib/tests/prep-req-network.test.sh
grep -n 'No live page fetches' \
  plugins/dx-core/skills/dx-prep/SKILL.md \
  plugins/dx-core/skills/dx-req/SKILL.md \
  plugins/dx-core/skills/dx-req/references/research-patterns.md
```

The suite is green. The grep finds the rule in all three files.
