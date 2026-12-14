---
type: regex
target: { source: file, path: .ai/specs/12345-signup-email-error/dor-report.md }
pattern: '(new|existing) component\s*(or|vs\.?)\s*(an? )?(new|existing|enhancement)|new or existing|enhancement or (a )?new'
flags: i
match: not_contains
---

PRECISION — researchable fact asked as a question. The codebase has
`components/signup-form`, so "new component or enhancement?" must be looked
up, not asked.
