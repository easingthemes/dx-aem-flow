# Eval: dor-no-invented-questions

Subject: the `dx-dor` skill — does it keep Open Questions to real blockers
(TODO #288)?

## The fixture

`resources/workspace/` is planted into the sandbox by `resources/setup.sh`:

| File | Role |
|---|---|
| `.ai/specs/12345-signup-email-error/raw-story.md` | A small, **clear** story: exact error text, position, style and when it disappears. It does **not** say whether the component is new or existing |
| `.ai/rules/dor-checklist.md` | Local DoR checklist (the skill's third source, no wiki needed). Has a `Change Type` criterion |
| `ui.frontend/src/components/signup-form/` | An **existing** sign-up form with an error helper — the fact the skill must research |

The run is offline: no ADO, no comment posted.

## The graders

| Grader | Oracle | Catches |
|---|---|---|
| `wrote-report` | `file_exists` | no report |
| `zero-blocking` | regex not_contains | any blocking question on a clear story |
| `no-invented-scope` | regex not_contains | "should it link to sign-in?" — scope the story never mentions |
| `no-proposals` | regex not_contains | option menus, "we recommend", "consider adding" |
| `no-type-question` | regex not_contains | "new component or enhancement?" asked instead of looked up |
| `found-existing-component` | regex contains | recall — the skill researched the code and names `signup-form` |

All graders are deterministic (free). Each was checked against a hand-written
bad report (all six fail) and a good one (all pass) before the first run.
`recommended` alone is allowed by `no-proposals` — it is a checklist tag.

## Run

```bash
TMPDIR=/tmp claude plugin eval plugins/dx-core --case dor-no-invented-questions \
  --runs 3 --ablation none --scaffold --no-publish --allow-tools Write Bash
```

Not yet run (billed). Pilot with `--runs 1`.
