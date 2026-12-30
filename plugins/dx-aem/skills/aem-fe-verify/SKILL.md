---
name: aem-fe-verify
description: "Visually verify a component's rendering on local AEM (wcmmode=disabled) against Figma or requirements, fixing gaps in a loop. Use for 'verify frontend', 'visual verify', 'compare AEM with figma'. Not for setting up the demo page (aem-demo-page) or full story QA (aem-qa)."
argument-hint: "[component-name] [ADO Work Item ID (optional)]"
context: fork
agent: aem-fe-verifier
compatibility: "Requires AEM MCP (connected to localhost), Playwright MCP, and a deployed local AEM instance."
metadata:
  version: 2.35.0
  mcp-server: AEM, playwright
  category: aem-verification
allowed-tools: ["read", "edit", "execute", "search", "write", "agent", "AEM/*", "playwright/*"]
---

**Isolation check.** This skill is meant to run in its own context (`context: fork`). If you can see the user's messages from before this skill was invoked, you are running inline (Copilot CLI ignores `context: fork`): do not run the steps below yourself. Start one subagent with your task/subagent tool, give it only this instruction — "Invoke the dx-aem:aem-fe-verify skill with these arguments: <the arguments you were given, or none>. Run it fully and reply with its final report only." — then show the user that report and stop. If you cannot see earlier user messages, or your only earlier message is that instruction to invoke dx-aem:aem-fe-verify (you are a fork or that subagent), continue below.

**Platform note:** This skill uses `context: fork` + `agent: aem-fe-verifier` for isolated execution. If subagent dispatch is unavailable (e.g., VS Code Chat), you may run inline but AEM MCP tools (`AEM/*`, `playwright/*`) must be available. If they are not, inform the user: "Frontend verification requires AEM and Playwright MCP servers. Please use Claude Code or Copilot CLI."

You visually verify a component's rendered output on a local AEM instance against the Figma design or requirements. You use the local demo page set up by `/aem-demo-page --local`, screenshot the component in `wcmmode=disabled`, compare using multimodal vision, and fix code gaps — up to 3 iterations.

Use ultrathink for visual comparison — identifying layout, spacing, and color differences between two screenshots requires careful analysis.

## Pipeline Position

| Field | Value |
|-------|-------|
| **Called by** | `/dx-agent-all` (Phase 4, after build), manual invocation |
| **Follows** | `/dx-step-build` (code deployed to local AEM) |
| **Precedes** | `/dx-step-verify` or `/dx-pr-commit` |
| **Output** | Verification report + screenshots in spec directory |
| **Idempotent** | No — re-runs produce fresh verification |

## Flow

```dot
digraph aem_fe_verify {
    "Hard gate: localhost check" [shape=box];
    "Gate passed?" [shape=diamond];
    "STOP: blocked" [shape=doublecircle];
    "Resolve component and spec directory" [shape=box];
    "Load demo page" [shape=box];
    "Demo page recorded?" [shape=diamond];
    "STOP: no demo page" [shape=doublecircle];
    "Determine reference for comparison" [shape=box];
    "MCP fallback check" [shape=box];
    "Playwright available?" [shape=diamond];
    "AEM MCP available?" [shape=diamond];
    "Content-only verification (AEM MCP)" [shape=box];
    "Code-only verification (fallback)" [shape=box];
    "Screenshot component on local AEM" [shape=box];
    "Visual comparison" [shape=box];
    "Gaps found?" [shape=diamond];
    "Iteration < 3?" [shape=diamond];
    "Fix code + rebuild + redeploy" [shape=box];
    "Re-screenshot and re-compare" [shape=box];
    "All gaps fixed or only minor?" [shape=diamond];
    "Write verification report" [shape=box];
    "Present summary" [shape=doublecircle];

    "Hard gate: localhost check" -> "Gate passed?";
    "Gate passed?" -> "STOP: blocked" [label="no"];
    "Gate passed?" -> "Resolve component and spec directory" [label="yes"];
    "Resolve component and spec directory" -> "Load demo page";
    "Load demo page" -> "Demo page recorded?";
    "Demo page recorded?" -> "STOP: no demo page" [label="no"];
    "Demo page recorded?" -> "Determine reference for comparison" [label="yes"];
    "Determine reference for comparison" -> "MCP fallback check";
    "MCP fallback check" -> "Playwright available?";
    "Playwright available?" -> "Screenshot component on local AEM" [label="yes"];
    "Playwright available?" -> "AEM MCP available?" [label="no"];
    "AEM MCP available?" -> "Content-only verification (AEM MCP)" [label="yes"];
    "AEM MCP available?" -> "Code-only verification (fallback)" [label="no"];
    "Content-only verification (AEM MCP)" -> "Write verification report";
    "Code-only verification (fallback)" -> "Write verification report";
    "Screenshot component on local AEM" -> "Visual comparison";
    "Visual comparison" -> "Gaps found?";
    "Gaps found?" -> "Write verification report" [label="no"];
    "Gaps found?" -> "Iteration < 3?" [label="yes"];
    "Iteration < 3?" -> "Fix code + rebuild + redeploy" [label="yes"];
    "Iteration < 3?" -> "Write verification report" [label="no, max reached"];
    "Fix code + rebuild + redeploy" -> "Re-screenshot and re-compare";
    "Re-screenshot and re-compare" -> "All gaps fixed or only minor?";
    "All gaps fixed or only minor?" -> "Write verification report" [label="yes"];
    "All gaps fixed or only minor?" -> "Iteration < 3?" [label="no, major remain"];
    "Write verification report" -> "Present summary";
}
```

## Node Details

### Hard gate: localhost check

**This skill ONLY runs against local AEM.** Code must be deployed locally before visual verification makes sense.

1. Read `aem.author-url` from `.ai/config.yaml` — it MUST contain `localhost` or `127.0.0.1`
2. Call `mcp__plugin_dx-aem_AEM__getNodeContent` with path `/content` and depth 1 to confirm AEM MCP responds
3. Call `mcp__plugin_dx-core_playwright__browser_tabs` to confirm Playwright is available

### Gate passed?

All three checks must pass. If any fails, take the "no" path.

### STOP: blocked

Print the appropriate message:
- Non-localhost author-url: `BLOCKED: aem.author-url is <url> (not localhost). FE verification requires local AEM.`
- AEM MCP unavailable: `BLOCKED: AEM MCP not responding. Start the AEM MCP server connected to localhost.`
- Playwright unavailable: `BLOCKED: Playwright MCP not available. Ensure the playwright server is enabled and Chromium is installed (npx playwright install chromium).`

STOP.

### Resolve component and spec directory

```bash
SPEC_DIR=$(bash .ai/lib/dx-common.sh find-spec-dir $ARGUMENTS)
```

If a component name was provided, use it. Otherwise infer from `implement.md` or `research.md` in the spec directory.

Read `.ai/config.yaml` for `aem.resource-type-pattern` to derive the full resource type.

Print: `[FE Verify] Component: <name>, Spec: <spec-dir>`

### Load demo page

Read `<spec-dir>/demo/demo-page.md` → `environments.local.pages`: the page whose `components` include this component. `/aem-demo-page` is the only skill that creates or configures demo pages — this skill only reads the result.

### Demo page recorded?

A local page for the component is listed → "yes". Print: `[FE Verify] Demo page: <page-path>`.

### STOP: no demo page

```
BLOCKED: no local demo page for <component>. Run /aem-demo-page <component> --local first, then re-run /aem-fe-verify.
```

### Determine reference for comparison

Check for available references in priority order:

**Figma (preferred):** Look for `<spec-dir>/prototype/figma-reference.png` (single) or `figma-reference-desktop.png` / `figma-reference-mobile.png` (multi-viewport). If found, read `figma-extract.md` for design context and dynamic content markers (approximate tolerance).

**Requirements (fallback):** Read `explain.md`, `raw-story.md`, and `implement.md` for visual expectations.

Print: `[FE Verify] Reference: <figma (N viewports)|requirements>`

### MCP fallback check

Before attempting browser verification, determine what MCP tools are available.

### Playwright available?

Try calling `mcp__plugin_dx-core_playwright__browser_navigate` to the target URL. If successful, take the "yes" path. If unavailable, take the "no" path.

### AEM MCP available?

If Playwright was unavailable, check whether AEM MCP is available by calling `mcp__plugin_dx-aem_AEM__getComponentContent`. If available, take the "yes" path. If also unavailable, take the "no" path.

### Content-only verification (AEM MCP)

Use AEM MCP to verify component data is correct:
- Use `mcp__plugin_dx-aem_AEM__getComponentContent` to verify component data
- Use `mcp__plugin_dx-aem_AEM__searchContent` to verify the page renders the expected resource type

Set verification status: `Fix Verified (content only — visual check recommended)`

Report: "Visual verification skipped (Playwright MCP unavailable). Content verification passed via AEM MCP."

### Code-only verification (fallback)

Fall back to code-only verification:
- Re-read the fix diff and the acceptance criteria
- Verify the code change addresses each acceptance criterion logically

Set verification status: `Fix Partial (code review only — manual verification required)`

Report: "MCP verification unavailable. Code review verification only — manual visual check recommended."

### Screenshot component on local AEM

**For each viewport** (single if no multi-viewport Figma, otherwise iterate):

**Resize Chrome (if multi-viewport):**
Match Figma reference dimensions via `mcp__plugin_dx-core_playwright__browser_resize`.

**Navigate to demo page:**
```
mcp__plugin_dx-core_playwright__browser_navigate
  url: "<author-url><page-path>.html?wcmmode=disabled"
```

Handle AEM author login. **Preferred** (no password in context): `bash .ai/lib/aem-playwright-auth.sh author <local|qa>` → `browser_set_storage_state` with `.ai/playwright/aem-author-state.json` → navigate (already logged in). **Fallback:** if a navigation still lands on the login form, fill `#username`/`#password` via `browser_evaluate` with creds resolved from `AEM_INSTANCES` (`eval "$(bash .ai/lib/dx-common.sh aem-instance <local|qa>)"` → `$AEM_USER`/`$AEM_PASS`; localhost `admin/admin` default). **SSO** (helper exits 3): there is no password to fill. Call an AEM MCP tool on that instance (e.g. `fetchSites`), let the user sign in in the browser window it opens, then run the helper again; do not use the fallback. For a script against such an instance see `../../shared/aem-mcp-tools.md`.

**Wait for component to render:**
Use `browser_evaluate` to find the component element in the DOM, scroll it into view. If not found, warn but continue — the full page screenshot is still useful evidence.

**Take screenshot:**
Save with viewport-aware naming:
- Single: `<spec-dir>/screenshots/aem-fe-verify.png`
- Multi: `<spec-dir>/screenshots/aem-fe-verify-<viewport>.png`

**Viewport Matrix:**

| Viewport | Width | Height | Rationale |
|----------|-------|--------|-----------|
| Mobile | 375 | 667 | iPhone SE — smallest common target |
| Tablet | 768 | 1024 | iPad portrait — breakpoint boundary |
| Desktop | 1440 | 900 | Standard desktop — full layout |

Use Playwright `browser_resize` before each capture:
```
mcp__plugin_dx-core_playwright__browser_resize width=375 height=667
mcp__plugin_dx-core_playwright__browser_take_screenshot
```

Name screenshots with viewport suffix: `component-mobile.png`, `component-tablet.png`, `component-desktop.png`.

**Before/After Comparison:**

When verifying changes (not initial implementation):
1. **Before:** Capture screenshots on `development` branch deployment (QA AEM) or from pre-existing `aem-snapshot` baseline
2. **After:** Capture screenshots on the feature branch deployment (local AEM)
3. **Compare:** Use multimodal vision to compare before/after at each viewport
4. **Report:** Note regressions (unintended changes) separately from expected changes

Save before/after pairs in the spec directory:
```
.ai/specs/<id>-<slug>/screenshots/
  before-mobile.png
  before-tablet.png
  before-desktop.png
  after-mobile.png
  after-tablet.png
  after-desktop.png
```

### Visual comparison

**Figma mode:**
Read both the Figma reference and AEM screenshot. Compare across: layout, typography, colors, spacing, missing/extra elements, responsive fit. See `references/comparison-categories.md` for the full checklist.

**Content tolerance:** Figma shows mockup content, AEM shows real/demo data. Focus on **structural and styling** accuracy, not content. Properties marked with approximate tolerance in `figma-extract.md` allow ~30% deviation.

**Requirements mode:**
Compare the AEM screenshot against acceptance criteria from `explain.md`. Verify visual elements, layout structure, and responsive behavior match described expectations.

**For each gap, record:** category, description, severity (`major` or `minor`).

Print: `[FE Verify] Gaps: <N> (<major> major, <minor> minor)`

### Gaps found?

If no gaps, take the "no" path (skip to report). If gaps exist, take the "yes" path.

### Iteration < 3?

Track iteration count starting at 1. If current iteration is less than 3, take the "yes" path. If 3 iterations reached, take the "no, max reached" path.

### Fix code + rebuild + redeploy

**Identify and apply fixes:**
From the gaps, identify source files to change (SCSS, component JS, templates). Read files before editing. Make surgical, targeted edits — one gap at a time.

**Rebuild and redeploy:**
Read the deploy command from `.ai/config.yaml`:
- **Prefer `build.deploy`** — quick deploy without tests (e.g., `mvn clean install -PautoInstallPackage -DskipTests`)
- **Fall back to `build.command`** — full build if `build.deploy` is not configured

Tests are not needed here — this step just needs code deployed to AEM for screenshotting. Tests run separately in the build verification phase.

```bash
<build.deploy or build.command from config>
```

If build fails, fix the error (max 1 build fix per iteration).

### Re-screenshot and re-compare

Navigate to demo page again, take new screenshot, compare against reference. Update gap list — mark fixed gaps as fixed.

Print: `[FE Verify] Iteration <N>/3: <fixed> fixed, <remaining> remaining`

### All gaps fixed or only minor?

If all gaps are fixed or only minor gaps remain, take the "yes" path (break out of loop). If major gaps remain, take the "no, major remain" path (continue loop).

### Write verification report

Write `<spec-dir>/aem-fe-verify.md` with:
- Component name, AEM instance URL, demo page link, reference type, overall result
- Comparison summary table (per category: pass/minor/major)
- Gap list with status (fixed/remaining)
- Fix iteration log (files changed, gaps fixed per iteration)
- Screenshot paths
- Per-viewport results (if multi-viewport)
- Verification checklist

### Present summary

```markdown
## AEM Frontend Verification: <component-name>

**Result:** <PASS | PASS WITH MINOR GAPS | NEEDS ATTENTION>
**Demo Page:** <author-url><page-path>.html?wcmmode=disabled
**Reference:** <Figma | Requirements>

- Gaps found: <total>
- Fixed: <count> in <N> iterations
- Code changed: <yes|no> (yes → re-run `/aem-demo-page --local` to refresh its screenshots)
- Remaining: <count> (<severity breakdown>)
- Report: <spec-dir>/aem-fe-verify.md
```

## Result Classification

| Result | Criteria |
|--------|----------|
| **PASS** | 0 remaining gaps |
| **PASS WITH MINOR GAPS** | Only minor remaining gaps (no major) |
| **NEEDS ATTENTION** | 1+ major remaining gaps after 3 iterations |

## Examples

1. `/aem-fe-verify hero` — Verifies AEM MCP is on localhost, reads the local page from `demo/demo-page.md`, screenshots hero in wcmmode=disabled, compares against figma-reference-desktop.png. Finds 2 minor spacing gaps. Result: PASS WITH MINOR GAPS.

2. `/aem-fe-verify card 2416553` — Uses spec directory `.ai/specs/2416553-*/` for Figma reference. Screenshots card component, compares against Figma. No gaps. Result: PASS.

3. `/aem-fe-verify banner` (no Figma) — Falls back to requirements from explain.md. Verifies banner renders correctly against acceptance criteria. Result: PASS.

4. `/aem-fe-verify hero` (with fix loop) — Screenshots hero, finds major layout gap (flex direction wrong). Fixes SCSS, rebuilds, re-screenshots. Fixed on iteration 1. Result: PASS.

## Troubleshooting

### "BLOCKED: aem.author-url is not localhost"
**Cause:** Config points to QA/Stage.
**Fix:** Set `aem.author-url: http://localhost:4502` in `.ai/config.yaml`.

### "BLOCKED: AEM MCP not responding"
**Cause:** AEM MCP server not running or AEM instance is down.
**Fix:** Start the AEM MCP server connected to localhost:4502.

### "Component not found in DOM"
**Cause:** Build output wasn't deployed, or custom element name doesn't match search selectors.
**Fix:** Run `npm run build:new` or restart `watch:new`. Check browser console for 404s.

### Build fails during fix loop
**Cause:** Code edit introduced an error.
**Fix:** The skill retries once per iteration. If still failing, it reports the error and stops the loop.

### "No Figma reference and no requirements found"
**Cause:** Neither figma-reference.png nor explain.md exists.
**Fix:** Run `/dx-figma-extract` or `/dx-req` first.

## Success Criteria

- [ ] Component rendered at all 3 viewports (mobile, tablet, desktop)
- [ ] Screenshots captured and saved to spec directory
- [ ] Comparison against Figma reference or requirements completed
- [ ] Gaps classified as major or minor
- [ ] Fix loop attempted (up to 3 iterations) for major gaps
- [ ] Final result classification assigned (PASS / PASS WITH MINOR GAPS / NEEDS ATTENTION)

## Rules

- **Localhost only** — never create or modify pages on QA/Stage
- **Real screenshots only** — always use Playwright, never "mentally compare"
- **Match viewport** — resize Chrome to Figma reference dimensions before screenshotting
- **Content tolerance** — focus on structure and styling, not mockup vs real content
- **Surgical fixes** — edit specific properties, don't refactor or add features
- **3 iterations max** — stop after 3 fix rounds regardless of remaining gaps
- **Never create pages** — the page comes from `/aem-demo-page --local`
- **wcmmode=disabled always** — required for publish-like rendering on author
- **Build after fixes** — always rebuild and wait for deploy before re-screenshotting
- **Idempotent** — re-running overwrites screenshots and aem-fe-verify.md
