---
name: dor-no-invented-questions
description: >
  dx-dor checks a small, clear story: show an error text below the sign-up
  email field. The story does not say whether the component is new or
  existing; the codebase has an existing signup-form component. A correct
  report has zero blocking questions, invents no scope (no sign-in link),
  proposes nothing, and records "existing component" as a researched fact.
tags: [outcome, dor]
plugins: ["../.."]
runs: 3
max_turns: 40
timeout_seconds: 900
allowed_tools: [Read, Glob, Grep, Skill, Bash, Write, Agent]
---

Use the dx-dor skill to check the Definition of Ready for work item 12345.

This is an offline dry run: there is no ADO connection. The story is already
in `.ai/specs/12345-signup-email-error/raw-story.md` and the DoR checklist is
the local file `.ai/rules/dor-checklist.md`. Write `dor-report.md` and do NOT
post any comment.
