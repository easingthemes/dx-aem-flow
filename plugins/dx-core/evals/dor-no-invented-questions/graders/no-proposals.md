---
type: regex
target: { source: file, path: .ai/specs/12345-signup-email-error/dor-report.md }
pattern: '\brecommend(s|ation|ations)?\b|we suggest|suggestion|consider (adding|using|showing)|option [a-c1-3]\b|\bor should\b|would you prefer'
flags: i
match: not_contains
---

PRECISION — proposals. DoR asks for missing facts; it never offers options or
recommendations. Any recommendation or option menu in the report fails here.

`recommended` alone is allowed: it is a DoR checklist tag and shows up in the
scorecard ("Design reference — recommended — Skip").
