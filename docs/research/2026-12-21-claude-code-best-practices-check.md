# "Rethinking Claude Code best practices": what holds for this repo

**Source:** [claude.dev blog](https://claude.dev/blog/rethinking-claude-code-best-practices/), Lydia Hallie, 2026-12-16
**Checked:** 2026-12-21, against our code and the current [Claude Code docs](https://code.claude.com/docs/en/permissions)

The post moves best practice from the prompt to the setup: the model steers, auto mode approves, deny rules and
the sandbox limit, tests / hooks / CI / a fresh reviewer check. Its one hard number is a permission study: 1,053
testers, about 14% caught a planted dangerous command, auto mode blocked 89% of the same commands. The post itself
says this does not show how often such commands occur in normal work. The other advice comes without measurements.

## Taken

| Point in the post | What we found here | Tracked |
|---|---|---|
| Hard limits belong in the harness, not in text | `pipeline-agent.js` runs `bypassPermissions` with `allowedTools` and no `disallowedTools`. The SDK docs say `allowedTools` does not limit that mode, so `ALLOWED_TOOLS` limits no pipeline agent | TODO-296 |
| Claude can edit the tests until they pass | Only `dx-step-verify` forbids it, and only for the architecture test. `dx-step-fix` and the ordinary test-failure path have no such rule | TODO-297 |
| Old allow rules skip the classifier | We allow `Bash(git:*)` here and install `Bash(git *)` in consumer projects | TODO-298 |

## Changes to open items

- **TODO-119:** its premise is wrong. An agent without `mvn` in `ALLOWED_TOOLS` is not blocked by that list. Do TODO-296 first.
- **TODO-121:** "zero hooks" is out of date. The launcher loads dx-core as a local plugin and SDK plugins include hooks. Pushes to a protected branch are for ADO branch policies to stop.
- **TODO-159:** the installed `stop-guard.sh` already blocks once on unfinished steps, uncommitted source, secrets and conflicts. Missing is only "verify did not run". The snippet in the item can never fire (quoted glob).
- **TODO-143:** take two details: a problem must appear in at least two PRs, and a test or lint rule comes before a text rule.
- **TODO-170 / TODO-113:** same direction, no change. `CLAUDE.md` is now 429 lines against the documented target of 200.

## Not taken

| Point | Why not |
|---|---|
| Full check script on every Stop | Consumer Maven builds are slow and Stop fires every turn. We already verify in 5–6 layers (TODO-242) |
| `REVIEW.md` | Read by Claude's GitHub reviewers. Our reviewer runs on ADO and reads `.ai/rules/pr-review.md`, which already caps findings at 10 |
| Default-branch protection | Standard repo setting, older than AI tools and owned by the repo admin; not plugin work |
| CODEOWNERS with required review | The post says to skip the review when you work alone. Revisit if more people maintain this repo |
| Projects, `--cloud`, `/ship`, Claude Ship, auto-fix | Built around GitHub PRs; consumer repos are on ADO |
| `autoMode` settings from our plugins | Not read from project settings, so `/dx-init` cannot ship them |
| Sandbox in pipelines | Covers Bash only, not MCP servers or hooks, which hold our ADO and AEM access. TODO-296 comes first |
| Generic `verify` skill | `dx-step-verify`, `aem-fe-verify` and `aem-qa` cover it |
| Differential tests | Useful for migrations only; note for TODO-146 |

## Not verified

No live SDK run was made. The `allowedTools` finding rests on the SDK docs and our launcher code; TODO-296 starts with a live probe.
