# Issue 312 — accepted follow-ups

**Issue:** [easingthemes/dx-aem-flow#312](https://github.com/easingthemes/dx-aem-flow/issues/312)
**Decision comment:** [issuecomment-7857404687](https://github.com/easingthemes/dx-aem-flow/issues/312#issuecomment-7857404687)
**Date:** 2026-12-19

Issue #312 is a local dashboard usage report, not a reproducible bug. Three skill gaps are accepted. Each has its own implementation plan and can ship as its own PR.

| Part | Plan | Skill change | Tracker |
|------|------|--------------|---------|
| PR 1 | [dx-pr-answer run-result contract](2026-12-19-dx-pr-answer-run-result.md) | Start the run marker as soon as a PR id is known (after the list fetch in list mode); write a result on every exit, including early stops | TODO-293 |
| PR 2 | [prep/req network boundary](2026-12-19-prep-req-network-boundary.md) | `/dx-prep` and `/dx-req` research stay on the local tree and configured MCP; no live page fetches | TODO-294 |
| PR 3 | [review/push hardening](2026-12-19-review-push-hardening.md) | Reviewer stops repeating the same file read; PR skills refuse bare `--force` / `-f` | TODO-295 |

Implement in that order. PR 1 is the only one that left runs with no result file. PR 2 and PR 3 are independent of each other.

## Out of scope for all three

- Changing dashboard watcher rules (`unknown_host`, `secret_read`, `pipe_shell`, `force_push`, `loop_stuck`)
- Treating every watcher hit as a dx skill bug
- Adding a `unknown_host` max-0 eval, or a "blocked after two shell calls" eval
- dx-automation pipeline or Lambda changes
- Labeling #312 as a multi-skill outage

## Public-repo rule

Plans, tests, commits, and PRs use placeholders only (`my-org`, `my-project`, `my-repo`, `12345`). Do not copy consumer hosts, ticket ids, or people from the original report.
