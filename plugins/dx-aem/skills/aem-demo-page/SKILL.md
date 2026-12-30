---
name: aem-demo-page
description: "Set up an AEM demo page for a story or component — find or create the page, configure the component, screenshot the dialog (if it changed) and the author preview. QA by default (post-merge), --local while developing."
argument-hint: "[work-item-id] [component...] [--local]"
context: fork
agent: aem-demo-page-capture
compatibility: "Requires AEM MCP and Playwright MCP. QA mode uploads screenshots to the work item (ADO)."
allowed-tools: ["read", "edit", "execute", "search", "write", "AEM/*", "playwright/*", "ado/*"]
---

**Isolation check.** This skill is meant to run in its own context (`context: fork`). If you can see the user's messages from before this skill was invoked, you are running inline (Copilot CLI ignores `context: fork`): do not run the steps below yourself. Start one subagent with your task/subagent tool, give it only this instruction — "Invoke the dx-aem:aem-demo-page skill with these arguments: <the arguments you were given, or none>. Run it fully and reply with its final report only." — then show the user that report and stop. If you cannot see earlier user messages, or your only earlier message is that instruction to invoke dx-aem:aem-demo-page (you are a fork or that subagent), continue below.

**Platform note:** needs AEM MCP (`AEM/*`) and Playwright MCP (`playwright/*`). If they are not available, say: "aem-demo-page requires AEM and Playwright MCP servers. Please use Claude Code or Copilot CLI." and stop — after writing a `failed` run result (start + end, `--next "/aem-demo-page <args>"`, `--metric fail_at=mcp`; see [Run Result](#run-result)).

You set up one demo page per component on AEM, configure it, and capture two screenshots: the dialog (only when the dialog changed) and the author preview (`?wcmmode=disabled`). The same page serves developer testing (`--local`, before the PR), QA and the demo call (QA, after merge). Your output, `demo/demo-page.md`, is read by `/dx-doc-gen` and `/dx-qa-handoff`.

## Flow

```dot
digraph aem_demo_page {
    "Parse arguments and load config" [shape=box];
    "Instance configured?" [shape=diamond];
    "STOP: instance not configured" [shape=doublecircle];
    "Resolve spec dir and components" [shape=box];
    "Component identified?" [shape=diamond];
    "STOP: no component" [shape=doublecircle];
    "Other repo ready?" [shape=diamond];
    "STOP: cross-repo dependency" [shape=doublecircle];
    "Detect dialog changes" [shape=box];
    "QA run?" [shape=diamond];
    "Deploy gate" [shape=box];
    "Deployed to QA?" [shape=diamond];
    "STOP: not deployed to QA" [shape=doublecircle];
    "Find local source page" [shape=box];
    "Select or create page" [shape=box];
    "Configure component" [shape=box];
    "Diff dialog against baseline" [shape=box];
    "Capture screenshots" [shape=box];
    "Upload to work item?" [shape=diamond];
    "Upload screenshots" [shape=box];
    "Write demo-page.md" [shape=box];
    "Present summary" [shape=doublecircle];

    "Parse arguments and load config" -> "Instance configured?";
    "Instance configured?" -> "STOP: instance not configured" [label="no"];
    "Instance configured?" -> "Resolve spec dir and components" [label="yes"];
    "Resolve spec dir and components" -> "Component identified?";
    "Component identified?" -> "STOP: no component" [label="no"];
    "Component identified?" -> "Other repo ready?" [label="yes"];
    "Other repo ready?" -> "STOP: cross-repo dependency" [label="no"];
    "Other repo ready?" -> "Detect dialog changes" [label="yes / single repo"];
    "Detect dialog changes" -> "QA run?";
    "QA run?" -> "Deploy gate" [label="yes"];
    "QA run?" -> "Select or create page" [label="no (local)"];
    "Deploy gate" -> "Deployed to QA?";
    "Deployed to QA?" -> "STOP: not deployed to QA" [label="no"];
    "Deployed to QA?" -> "Find local source page" [label="yes / cannot tell"];
    "Find local source page" -> "Select or create page";
    "Select or create page" -> "Configure component";
    "Configure component" -> "Diff dialog against baseline";
    "Diff dialog against baseline" -> "Capture screenshots";
    "Capture screenshots" -> "Upload to work item?";
    "Upload to work item?" -> "Upload screenshots" [label="QA + work item"];
    "Upload to work item?" -> "Write demo-page.md" [label="no"];
    "Upload screenshots" -> "Write demo-page.md";
    "Write demo-page.md" -> "Present summary";
}
```

## Node Details

### Parse arguments and load config

From `$ARGUMENTS`: a numeric token is the work item ID; `--local` selects the local instance; any other token is a component name. Default instance: **QA**.

Start the run as the first action after parsing (see [Run Result](#run-result)) — `RUN_ID_KEY` is the work item ID, else the first component name. Arguments with neither → start as soon as **Resolve spec dir and components** finds one (the spec dir's work item ID, else the first component):

```bash
bash .ai/lib/run-result.sh --start --skill aem-demo-page --id <RUN_ID_KEY> --progress-file demo-page-progress.md
```

**Progress** — once the spec dir is known (**Resolve spec dir and components**), one row per step in `demo-page-progress.md`, each `in_progress` before it starts: `Checks` (instance, component, other repo, deploy gate) → `Find local source page` (`skipped` for local runs) → `Select or create page` → `Configure component` → `Capture screenshots` → `Upload screenshots` (`skipped` for local runs or Jira) → `Write demo-page.md`. A STOP leaves `Checks` `blocked` with the reason. Command and rules: `../../../dx-core/shared/run-result.md` § 2 — dx-aem runs the project copy:

```bash
DX_PROGRESS_FILE="demo-page-progress.md" DX_PROGRESS_TITLE="/aem-demo-page Progress" DX_PROGRESS_LABEL="Step" \
  bash .ai/lib/update-progress.sh "$SPEC_DIR" "<step>" "<status>" "<note>"
```

Read `.ai/config.yaml`:
- `aem.author-url` (default `http://localhost:4502`), `aem.author-url-qa`, `aem.publish-url-qa`
- `aem.component-path`, `aem.resource-type-pattern`, `aem.component-prefix`, `aem.demo-parent-path`, `aem.content-paths`
- `scm.base-branch`, `scm.org`, `scm.project`

Set `ENV` = `qa` or `local`, `AUTHOR_URL` accordingly. Every AEM MCP call in this run passes `instance: "<ENV>"`.

### Instance configured?

QA run needs `aem.author-url-qa`. Local run always passes (localhost default).

### STOP: instance not configured

```
BLOCKED: aem.author-url-qa is not set in .ai/config.yaml. Set it, or run /aem-demo-page --local.
```

Run result: `--status blocked --next "set aem.author-url-qa, then /aem-demo-page <id>" --metric fail_at=config`.

### Resolve spec dir and components

```bash
SPEC_DIR=$(bash .ai/lib/dx-common.sh find-spec-dir <work-item-id-if-given>)
```

No spec dir and no component name → ask for one (interactive) or STOP (non-interactive, `../../../dx-core/shared/interaction-mode.md`). A component name without a spec dir is fine: write output under `.ai/specs/demo-<component>/`.

Components, first match wins: the arguments → `demo/demo-page.md` from an earlier run → `implement.md` step titles and file paths (`<aem.component-path>/<name>/…`) → `explain.md`. Several components are fine — handle each one in the nodes below.

**New component?** — not present under `aem.component-path` on the target instance (`getNodeContent` on `<component-path>/<name>` fails) or created by this story (`implement.md` creates its folder).

### Component identified?

At least one component resolved → "yes".

### STOP: no component

```
Cannot identify the component — pass it: /aem-demo-page <component> [<work-item-id>]
```

Run result: `--status blocked --next "/aem-demo-page <component> <id>" --metric fail_at=component`.

### Other repo ready?

A story can need changes in more than one repo (separate backend and frontend repos). A demo page built from half the change shows the wrong thing, so check before writing anything to AEM.

Read `repos` in `.ai/config.yaml` and the "Repos Required" / "Cross-Repo Scope" section of `explain.md` or `research.md`. No other repo listed, or no spec dir → "yes / single repo".

When another repo's change is a prerequisite for what the page shows:
- **Backend repo** can show dialog, HTL, model/exporter and component-definition changes; it cannot show rendering that needs new frontend code from the other repo.
- **Frontend repo** can show styling, JS and rendering changes when the backend part is already on the instance; it cannot show anything that needs backend code not yet deployed.

- **Local:** the prerequisite is not deployed to local AEM by this repo's build → "no", unless the user says it is.
- **QA:** fetch the work item's PR relations (ADO `mcp__ado__wit_work_item` `expand: "Relations"`). For **each** prerequisite repo: no PR linked for that repo → "no"; a PR in it that is not completed → "no". Every prerequisite repo has a PR and all of them are completed → "yes", and print `Assuming <repo> is deployed to QA (its PR is merged; only this repo's part is checked by the deploy gate).` A merged PR is not proof of a QA deploy — the deploy gate below checks only this repo's part.

### STOP: cross-repo dependency

```
Cross-repo dependency — <other repo> must be deployed to <ENV> first (<what it provides>; <no PR linked | PR not completed | not deployed locally>). Re-run /aem-demo-page after that deploy.
```

Write nothing to AEM. `/dx-post-merge` treats this like "not deployed to QA" and stops.

Run result: `--status blocked --next "/aem-demo-page <id> after the <other repo> deploy" --metric fail_at=cross-repo`.

### Detect dialog changes

Per component, `DIALOG_CHANGED` = the change touches `**/<name>/_cq_dialog/**`, or the component is new.

- **Local:** `git diff --name-only origin/<scm.base-branch>...HEAD` plus `git diff --name-only HEAD` (uncommitted).
- **QA**, first that works:
  1. `.branch` in the spec dir names a branch that still exists → `git diff --name-only origin/<scm.base-branch>...<branch>` using its merge-base.
  2. The merge commit on the base branch: `git log origin/<scm.base-branch> --format=%H -1 --grep="<work-item-id>"` → `git show --name-only --format= -m --first-parent <sha>`.
  3. Unknown → treat as changed and note `dialog change unknown — screenshot taken anyway`.

### QA run?

`ENV` = `qa` → "yes".

### Deploy gate

Confirms the merged change is on QA before anything is written to it. Per component:

- **New component:** the component node exists on QA (`getNodeContent <component-path>/<name>`).
- **Dialog changed:** collect `name="./…"` values from the repo's `<name>/_cq_dialog/.content.xml`; collect `name` properties from QA's `<component-path>/<name>/_cq_dialog` (`getNodeContent`, depth 10). Every repo field present on QA → deployed.
- **Neither (FE/HTL/Java only):** no reliable JCR signal → `cannot tell`. Print `Deploy state unknown for <name> (no dialog change) — make sure the QA build ran.` and continue.

### Deployed to QA?

Any component that fails its check → "no".

### STOP: not deployed to QA

```
Not deployed to QA yet: <component> (<missing fields | component missing>). Re-run after the QA deploy.
```

Write nothing to QA. (`/dx-post-merge` stops here too.)

Run result: `--status blocked --next "/aem-demo-page <id> after the QA deploy" --metric fail_at=deploy-gate`.

### Find local source page

QA runs only. The developer tested the change on a local page, usually with several instances of the component (variants, edge cases, long text, empty optional fields). That page is a better QA demo than one instance with mock data, so use it as the source.

Local AEM is **read-only** here: only `getPageProperties`, `scanPageComponents`, `getNodeContent` with `instance: "local"`. Never write to local.

Per component, first page that exists on local and has ≥1 instance of the component (`scanPageComponents`, match `sling:resourceType`):
1. `environments.local.pages[].path` in `demo/demo-page.md` (from `/aem-demo-page --local`).
2. `<aem.demo-parent-path>/<spec-slug>` on local.

Found → `LOCAL_SOURCE` = the page path + every instance of the component on it, in page order: node path relative to the page (`jcr:content/root/container/hero_123`), and the full subtree (`getNodeContent`, depth 10 — multifield items and child nodes are part of the variant). Print `Local source: <path> (<N> instances of <component>)`.

Local not reachable, or no page found → no source, carry on as before. Print `No local source page for <component> — using QA data.` Not an error.

### Select or create page

Read `../../shared/demo-page-setup.md` and apply it: Page Selection Rule, structure discovery, page creation, `demo/page-structure.md` cache.

- **QA run with `LOCAL_SOURCE`:** the QA page is the same JCR path, when that path is under `aem.demo-parent-path` (a demo page — create it on QA with the local page's template and container chain if missing). When the local page is outside `aem.demo-parent-path` (a production page), do not write to it on QA — use `<aem.demo-parent-path>/<spec-slug>` on QA instead (create if missing). Either way the page gets the component instances from the local source (see **Configure component**), even for an existing component.
- **QA run with a local entry in `demo-page.md` but no `LOCAL_SOURCE`** (local not reachable): try that page path first — the same JCR path is what the developer tested. Use it if it exists on QA with the component; create it there if the component is new.
- **Existing component:** reuse the best representative existing page; do not create one.
- **New component:** create `<aem.demo-parent-path>/<spec-slug>` (fallback `<language-root>/demo/<spec-slug>`), recreate the container chain, add the component.

Record per page: path, `created` (true/false), components on it.

### Configure component

Only on pages this skill created, or a component this skill added. Never change authored values on a reused production page. Before the first change on a page that already existed, call `createPageVersion` on it (backup).

**With `LOCAL_SOURCE` (QA):** copy every local instance to the QA page, in the same order and container:
- Same node name exists on QA → `updateComponent` with the local properties; missing → `addComponent` with the local `sling:resourceType`, then `updateComponent`. Recreate child nodes (multifield items) from the local subtree. Leave QA nodes that are not on local alone.
- Copy authored properties only; skip `jcr:*`, `cq:*` and `sling:*` except `sling:resourceType`.
- References (`fileReference`, image/link paths under `/content/dam` or `/content`): check each on QA (`getNodeContent`). Missing on QA → keep the value and note `missing on QA: <path>` in the summary — do not upload assets or create pages for them.
- Then mock only the new/changed fields that are still empty after the copy.

Record per instance: node path, `source: local`, the field values.

Per `demo-page-setup.md` → Demo Data Configuration: real values from an existing authored instance first; mock only new fields with no real data (`Test <label>`, booleans `true`, selects first option). Make sure every **new or changed** dialog field has a value, so the preview shows the change. Record the field values set.

### Diff dialog against baseline

Only when `$SPEC_DIR/aem-before.md` exists (from `/aem-snapshot`) and the run is local. Walk the current dialog (`getNodeContent` on `_cq_dialog`, depth 10) and compare field names with the baseline tables: `added`, `removed`, `unchanged`. A removed field that the plan does not remove is a **regression** — say so in the summary.

### Capture screenshots

Follow the agent's "Dialog screenshot" and "Preview screenshot" procedures. Authenticate first with `bash .ai/lib/aem-playwright-auth.sh author <ENV>`.

- Dialog — only when `DIALOG_CHANGED`: `demo/<ENV>/dialog-<component>.png` (plus `-<tab>` files for other tabs with changed fields).
- Preview — always: `<AUTHOR_URL><page>.html?wcmmode=disabled` → `demo/<ENV>/preview-<component>.png`.

A failed capture is not fatal: record `missing: <reason>` for that screenshot and continue.

### Upload to work item?

QA run, a work item ID is known, and `tracker.provider` is `ado` (default). Otherwise skip — local screenshots stay local; for Jira print `Screenshots not uploaded (Jira attachments not supported yet).`

### Upload screenshots

Per QA screenshot — named `<id>-<file>` so re-runs replace the earlier copy:

```bash
bash .ai/lib/upload-attachment.sh --org "<scm.org>" --project "<scm.project>" --id <id> \
  --file "$SPEC_DIR/demo/qa/<file>" --name "<id>-<file>"
```

Stdout is the attachment URL. On failure, keep going without a URL and note the error (`no credentials` → set `ADO_PAT` or `az login`).

### Write demo-page.md

Write `$SPEC_DIR/demo/demo-page.md`. Keep the other environment's block if the file exists — replace only `environments.<ENV>`.

```markdown
---
work-item: <id or null>
environments:
  <ENV>:
    updated: <ISO-8601>
    author-url: <AUTHOR_URL>
    dialog-changed: <true|false|unknown>
    dialog-diff: { added: [...], removed: [...], unchanged: [...] }   # local, with aem-before.md only
    pages:
      - path: <page path>
        created: <true|false>
        author-edit: <AUTHOR_URL>/editor.html<page>.html
        author-preview: <AUTHOR_URL><page>.html?wcmmode=disabled
        publisher: <aem.publish-url-qa><page>.html        # qa only
        components:
          - name: <component>
            new: <true|false>
            node: <component node path>
            fields: { <name>: <value>, ... }               # values this run set or found
            source: <local|qa>                             # qa only: copied from the local page, or QA data
        local-source: <local page path or null>            # qa only
    screenshots:
      - { file: demo/<ENV>/dialog-<component>.png, kind: dialog, component: <component>, url: <attachment URL> }   # url: qa only
      - { file: demo/<ENV>/preview-<component>.png, kind: preview, component: <component>, url: <attachment URL> }
---
# Demo page — <story title or component>

| Env | Page | Edit | Preview |
|-----|------|------|---------|
| <ENV> | `<path>` | [Edit](<author-edit>) | [Preview](<author-preview>) |

<notes: regressions, missing screenshots, deploy-state warnings>
```

Facts only — field descriptions for editors are written by `/dx-doc-gen`.

### Present summary

```markdown
## aem-demo-page complete — <ENV>

**Page:** <path> (<created|reused>) — [Edit](<url>) · [Preview](<url>)
**Local source:** <local path, N instances copied | none — QA data>   (qa only)
**Components:** <name> (<new|updated>), dialog <changed|unchanged|unknown>
**Screenshots:** <list> (<uploaded to #id | local only>)
**Dialog diff:** <N added, N removed> (local, with baseline)
**Output:** `<spec-dir>/demo/demo-page.md`
**Next:** <local: "/aem-fe-verify <component>" | qa: "/dx-doc-gen <id>, then /dx-qa-handoff <id>">
```

Then write the run result as the last action (`done`; see [Run Result](#run-result)).

## Run Result

Machine-readable outcome for a tool that started this skill (dashboard, script, hub), per `../../../dx-core/shared/run-result.md`. Never fail the run because of it.

The helper is dx-core's `run-result.sh`, run from the project's `.ai/lib/` copy — like `upload-attachment.sh` above (dx-aem's `${CLAUDE_PLUGIN_ROOT}` is not dx-core's root). If `.ai/lib/run-result.sh` is missing, print `Run result not written — run /dx-upgrade to install .ai/lib/run-result.sh.` once and carry on.

**Start** — in **Parse arguments and load config**. **End** — last action of **every** exit, after the final message, with the same `--id`:

```bash
bash .ai/lib/run-result.sh --skill aem-demo-page --id <RUN_ID_KEY> --status <done|blocked|failed> \
  --next "<next step or none>" --work-item "<work item url, if any>" \
  --summary "<one line, e.g. qa: page reused, 2 screenshots uploaded>" \
  --metric env=<qa|local> --metric pages=<n> --metric pages_created=<n> --metric screenshots=<n> --metric screenshots_uploaded=<n> [--metric fail_at=<node>]
```

| Exit | `--status` | `--next` |
|------|------------|----------|
| Present summary (a missing screenshot or failed upload is noted in `--summary`, still `done`) | `done` | the summary's **Next** line |
| STOP: instance not configured, no component, cross-repo dependency, not deployed to QA | `blocked` | as given at each STOP |
| AEM / Playwright MCP unavailable or failing, page could not be created or configured | `failed` | `/aem-demo-page <args>` |

Only when nothing names the run — no work item ID, no spec dir, no component — is there no id to write under. Under `/dx-post-merge` this is its own file (`aem-demo-page-<id>.json`).

## Examples

1. `/aem-demo-page hero --local` — while developing: reuses the best page with hero on local AEM, dialog changed in the branch → captures dialog + preview into `demo/local/`, diffs the dialog against `aem-before.md`.
2. `/aem-demo-page 12345` — after merge: deploy gate passes, finds the local demo page with 4 hero variants, recreates it on QA at the same path with the same 4 instances, captures on QA, uploads `12345-dialog-hero.png` and `12345-preview-hero.png` to the work item.
3. `/aem-demo-page 12345` before the QA deploy — the new `variant` field is missing on QA → `Not deployed to QA yet`, nothing written.

## Rules

- **Whole change or nothing** — when the story spans repos, wait until every prerequisite repo is deployed to the instance.
- **One instance to write** — every write carries `instance: "<ENV>"`. A QA run reads the local page as source (read-only) and never writes to local; a local run never touches QA.
- **Local page is the QA source** — when the developer's local page exists, its component instances (all variants) go to QA; QA data and mocks only when there is no local source.
- **Page Selection Rule** — reuse for existing components, create only for new ones; never edit authored values on a reused page.
- **Dialog screenshot only when the dialog changed** (or the component is new).
- **Preview from the author** (`wcmmode=disabled`) — no publish, no publisher polling.
- **Idempotent, not cached** — reuse the page, re-capture the screenshots every run; there is no "already up to date" skip.
- **Read config for every URL and path** — never hardcode hosts, content paths or component paths.
