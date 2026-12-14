# Wiki Parsing Rules

## Fetch DoR Checklist

The DoR checklist rarely changes between tickets, but the wiki resolution path is expensive — a tree-traversal `wiki` (`action: "get_page"`) call against a parent section can return a ~270kB JSON blob describing every nested page (≈65–80k tokens). Issue #136 showed that landing on every `/dx-dor` run was the second-largest Phase 1 context cost. The fetch path below caches the resolved content on disk and never lets the raw tree blob reach the parent thread.

### Cache-first

Before any MCP call, check `.ai/cache/dor-checklist.md`:

```bash
CACHE=.ai/cache/dor-checklist.md
META=.ai/cache/dor-checklist.meta.json
TTL_SECONDS=86400  # 24h — checklists are stable

if [ -f "$CACHE" ] && [ -f "$META" ]; then
  AGE=$(($(date +%s) - $(stat -c %Y "$CACHE" 2>/dev/null || stat -f %m "$CACHE")))
  if [ "$AGE" -lt "$TTL_SECONDS" ]; then
    echo "DoR checklist cache hit ($CACHE, age ${AGE}s)"
    # Read $CACHE and proceed to "Parse Wiki Content"
  fi
fi
```

`$META` records the resolved source path / page ID and last-fetched timestamp so a re-run can short-circuit. To force a refresh: `rm .ai/cache/dor-checklist.md` or pass `--no-cache` to `/dx-dor`. Override TTL via `dor.cache-ttl-seconds` in `.ai/config.yaml` (default `86400`).

### Cache miss — resolve once, cache the body

Read `.ai/config.yaml` and attempt each source in order:

1. **ADO Wiki** — if `scm.wiki-dor-url` is configured:
   ```
   mcp__ado__wiki  action: "get_page_content"  url: <scm.wiki-dor-url>
   ```
   The URL form is the cheap path — no tree traversal. Pass the **full** URL exactly as configured. If `scm.wiki-dor-url` is missing or the call fails with a path-resolution error, fall back to the search path below.

   **Search fallback (issue #136 — never traverse the parent tree):**
   ```
   mcp__ado__search_wiki  searchText: "<DoR page title from scm.wiki-dor-page-title or 'Definition of Ready'>"
   ```
   Take the top hit, then call `wiki` (`action: "get_page_content"`) with that hit's path. Do **not** call `wiki` (`action: "get_page"`) against a parent section to enumerate children — that returns the full subtree JSON (~270kB) which is the exact failure mode #136 documents.

   **If a tree fetch is genuinely unavoidable** (e.g., disambiguating multiple candidate pages), dispatch it to a subagent with this contract:
   > "Use `mcp__ado__wiki` with `action: "get_page"` for path `<X>`. Return ONLY the resolved `gitItemPath` of the page whose title matches `<title>`. Do not paste the JSON tree."
   The raw blob then stays in the subagent context and only the resolved path crosses back.

   On success, write the markdown body to `.ai/cache/dor-checklist.md` and metadata to `.ai/cache/dor-checklist.meta.json`:
   ```json
   {"source": "ado-wiki", "url": "...", "gitItemPath": "...", "fetched_at": "<ISO-8601>"}
   ```

2. **Confluence** — if `confluence.dor-page-title` + `confluence.space-key` are configured:
   ```
   mcp__atlassian__confluence_search  cql: "title = '<dor-page-title>' AND space = '<space-key>'"
   ```
   Extract page ID, then `mcp__atlassian__confluence_get_page  page_id: "<id>"`. Cache the body to `.ai/cache/dor-checklist.md` with `{"source":"confluence","page_id":"<id>","fetched_at":"<ts>"}`.

3. **Local file** — if `.ai/rules/dor-checklist.md` exists, read it (same checkbox format as wiki). No caching needed (already on disk).

4. **None available** — print error and STOP:
   `No DoR checklist source found. Configure scm.wiki-dor-url, confluence.dor-page-title, or create .ai/rules/dor-checklist.md.`

## Parse Wiki Content

### Section Detection
- Regex: `^## (\d+)\. (.+)$` — section number + title
- Non-numbered `##` headings (e.g., `## Scoring`) are metadata, not checklist sections

### Criterion Detection
- Regex: `^- \[ \] \*\*(.+?)\*\* `(.+?)` — (.+)$`
- Captures: name, tag (mandatory/required/recommended/human), hint
- Tag behavior: `mandatory` — HARD GATE: Fail blocks entire verdict regardless of score; `required` — Fail if missing (contributes to count-based threshold); `recommended` — Warn if missing; `human` — always Warn

### Skip Trigger Detection
- Regex: `^> \*\*Skip:\*\* (.+)$` after a section's criteria
- If story's change type matches skip trigger — all criteria in that section get Skip

### Scoring Detection
- Look for `## Scoring` heading (no number prefix), parse `- <condition> → **<verdict>**`
- **Mandatory gate (always applies, before count-based scoring):** If ANY `mandatory` criterion has status Fail → verdict is "Needs more detail" regardless of other scores
- Default count-based thresholds (if wiki doesn't define `## Scoring`): all required pass — Ready; 1-2 fail — Can proceed; 3+ fail — Needs more detail

## Evaluation Logic

For each wiki-parsed section, evaluate each non-skipped criterion:
1. Read the criterion's hint text (after the `—`) as natural-language guidance
2. Search `raw-story.md` for evidence matching that hint
3. Score: evidence found — Pass; not found + `mandatory` — Fail (HARD GATE); not found + `required` — Fail; not found + `recommended` — Warn; `human` — always Warn

**Common evidence patterns:** non-empty title, AC heading with testable conditions, Relations section with parent Feature, Figma URL with `node-id=`, image refs (`![](...)` / `<img>`), markdown tables with expected columns, change-type keywords (new feature, enhancement, config, content, bug fix, technical).

Hints are natural language — the agent interprets using its understanding of the story content.

## Extract Structured BA Data

Parse `raw-story.md` to extract structured data for downstream phases:

- **Component:** name, type (New/Existing), AEM page URL
- **Dialog Fields:** extract table as-is if found (Field | Type | Options | Default | Change)
- **Design:** Figma URL with `node-id=`, desktop/mobile screenshot references
- **Scope:** brands, markets, out-of-scope bullet list

For each field: if not found, write "(not provided)".

## Generate Open Questions

Open questions are **optional**. Zero questions is the expected result for a clear story — never add a question to reach a count.

### What a question is (and is not)

A question asks the BA for a **missing or contradictory business fact** that blocks implementation. Every question must:
- **Be anchored** — point to the story text it comes from (a gap, a contradiction, an unclear line). No anchor → invented → drop it.
- **Stay inside the story's scope** — if the story doesn't mention a behaviour, it is out of scope. Don't ask whether to add it.
- **Ask, not propose** — no option menus ("A, B or C?"), no "we recommend", no "consider adding", no suggested solutions.

Example — story: "Show an error text below the sign-up email field when the email is already registered."
- ❌ "Should the error text include a link to the sign-in page?" — invented scope, nothing in the story mentions a link.
- ❌ "Should we show the error inline or as a toast?" — option menu; the story already says "below the field".
- ❌ "Is this a new component or an enhancement?" — researchable fact (see Research Candidates).
- ✅ "AC says 'show the error on blur', description says 'on submit' — which one?" — anchored contradiction.
- ✅ (no questions at all) — the common, correct outcome for this story.

### Draft candidates

From the evaluation, draft candidate questions. Then drop every candidate caught by the pragmatism rules (`.ai/rules/pragmatism.md`, else the plugin's `rules/pragmatism.md` — `../../rules/pragmatism.md` from the skill folder; all filters) and by these:
1. Trust the story over the parent — refinement is intentional
2. Implementation detail, not requirement — build what the story says
3. Edge case with obvious answer — don't re-ask
4. Don't re-ask what the story already answers
5. Reuse-first — assume existing flows unless story says otherwise
6. DoR data is trusted — passed sections are settled

### Research Candidates

A candidate that asks for a **fact** (not a business decision) is researched, not asked: is the component new or existing, where does it live, how does it behave today, does a similar label/pattern exist, which brands/markets use it.

Research is bounded and read-only — it only settles candidates, it does not re-evaluate the story:
- Sources, in order: `raw-story.md` + comments, linked pages already fetched, `.ai/` project files (e.g. component index / seed data, if present), then the codebase (Glob/Grep for the component name, labels, i18n keys). Never AEM writes, never ADO writes.
- Budget: about 5 lookups in total. For codebase search, dispatch one `dx-file-resolver` subagent with all candidates at once so raw search output stays out of this context.
- Never ask the BA how existing code works.
- **Change type is always confirmed** with one lookup when the code is in the workspace, even if the story hints at it — the component path it finds is reused by later phases.

Outcome per candidate:
- **Answered** → becomes an **Assumption** that states the fact and its source, e.g. `Existing component — found at <path>` → change type is Enhancement. An assumption is a found fact, never a proposal or a recommendation.
- **Not answerable and blocks implementation** → keep as a question (Blocking).
- **Not answerable, does not block** → drop it. A developer can build what the story says.

A researched fact can also settle a criterion: e.g. the **Change Type** criterion passes with note `existing component found at <path>` instead of failing.

### Codebase-Informed Questions

If `research.md` already exists in `$SPEC_DIR` (re-run after `/dx-req` Phase 4), also check it for contradictions between story and code, unsupported variants and multi-brand implications. Same rules apply: anchored, in scope, no proposals.

## dor-report.md Output Format

Write `$SPEC_DIR/dor-report.md`:

```markdown
# DoR Report: <Title> (ADO #<id>)

**Score:** <passes>/<total applicable> (<percentage>%)
**Verdict:** <Ready for Development / Can proceed — expect clarification / Needs more detail — MANDATORY criteria not met: <list>>
**DoR Source:** <wiki URL or local file path>

## Scorecard

| # | Section | Status | Notes |
|---|---------|--------|-------|
<!-- One row per wiki-parsed section -->
<!-- mandatory failures show status "MANDATORY FAIL" (distinct from regular "Fail") -->
<!-- Gaps section: mandatory failures listed first with "MANDATORY" prefix -->

## Extracted BA Data

### Component
- **Name:** <name or "(not provided)">  **Type:** <New / Existing>  **AEM Page:** <URL>

### Dialog Fields
<!-- Table if found, otherwise "No dialog field details provided." -->

### Design
- **Figma:** <URL with node-id>  **Desktop:** <status>  **Mobile:** <status>

### Scope
- **Brands:** <list>  **Markets:** <list>  **Out of Scope:** <list or "(not stated)">

## Gaps Requiring BA Action
<!-- Each gap = one specific ask. If none: "No gaps — story is well-prepared." -->

## Open Questions
<!-- Optional. If none: "No open questions — story is clear." Never add questions to fill this section. -->

### Blocking
- [ ] <Question> — _story: "<quoted story text it comes from>"_
### Non-blocking
<!-- Rare: only a genuine ambiguity/contradiction that does not block start. Never "nice to have" ideas. -->
- [ ] **[<topic>]** <Question> — _story: "<quoted story text>"_
### Assumptions
<!-- Facts found by research, each with its source. Never proposals, options or recommendations. -->
- [ ] <Fact> — _source: <file path / story field / linked page>_

## Codebase-Informed Questions
<!-- Only if research.md exists in $SPEC_DIR. Omit otherwise. -->

## Agent Optimization
- <item> — <impact>
- **Estimated research reduction:** <percentage>%

---
**Total open questions:** <count> | **Blocking:** <count> | **With assumptions:** <count>
```

## Rules

- **Evidence-based scoring** — every Pass/Fail/Warn must reference what was found (or not) in raw-story.md
- **No padding** — 0 questions and all Pass is a GOOD outcome for a well-specified story. There is no minimum and no target count
- **No invention, no proposals** — never add scope the story doesn't mention, never offer options or recommendations
- **Developer perspective** — questions about what blocks implementation, not project management
- **Research before asking** — answer fact questions from story, project files and codebase first (bounded, see Research Candidates)
- **Respect the BA's work** — collaborative tone, not critical
- **Hard limit: ~50 lines of questions** — Open Questions + Assumptions must not exceed this
- **Brevity is respect** — BA should read and respond in 5 minutes
- **Extract everything** — even if a section fails, extract partial data
- **Two-pass design** — first pass on raw-story.md + bounded research; a re-run after `/dx-req` Phase 4 also reads research.md
- **Dynamic sections** — scorecard rows come from wiki-parsed sections, not a fixed list
