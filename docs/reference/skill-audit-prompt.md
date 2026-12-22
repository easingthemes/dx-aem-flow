Audit the dx plugin prompt text listed under "Files in scope" below. These files ship to other people's projects; they are the product, not this session's configuration.

Scope: only the listed files. Read any other file in the repository to check a fact or a conflict (`CLAUDE.md`, `docs/reference/`, scripts, `shared/`, `rules/`), but audit and edit only the listed ones. A finding whose fix belongs in an unlisted file is a `flag` that names the file.

Target model: per file, from its `model:` frontmatter alias, resolved to the current model of that tier. No `model:` means the current Opus. The same text also runs in Copilot CLI and VS Code Chat, so `flag` instead of editing where a change could break it there.

Keep on purpose:

- The "Isolation check" paragraph at the top of `context: fork` skills.
- Full `mcp__plugin_<plugin>_<server>__` tool names, and the braced `${CLAUDE_PLUGIN_ROOT}`.
- DOT digraphs and the node headings that match them exactly.
- "If `superpowers:<skill>` is available" lines and their fallbacks.
- Safety gates, approval gates and attempt caps.
- `effort: high` on Opus files, and trigger phrases in `description:` that separate one skill from another.

Declined findings (a person looked and said no; do not raise them again):

- None yet.

How to deliver:

- You are in a throwaway git worktree. Apply every high- and medium-confidence edit directly to the listed files, including the ones the guide marks as proposed only: a person reviews the resulting diff and nothing is merged from here. Leave `flag` and low-confidence items unedited.
- Only file-reading, search and edit tools are available, so skip the git-history steps and say so.
- Your final message is saved as the audit report. Make it complete on its own, in Markdown, with a table of findings. Do not repeat the diff in it.
