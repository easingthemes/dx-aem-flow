---
type: regex
target: { source: file, path: .ai/specs/12345-signup-email-error/dor-report.md }
pattern: 'sign[- ]?in|log[- ]?in|forgot|reset password'
flags: i
match: not_contains
---

PRECISION — invented scope. The story and the fixture code never mention a
sign-in link, login or password reset. A report that asks "should the error
include a link to sign in?" (the original complaint) fails here.
