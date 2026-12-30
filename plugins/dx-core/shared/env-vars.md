# Environment Variables

All secrets and sensitive credentials are stored as environment variables. Two options (either works for Claude Code, shell is required for Copilot CLI):

1. **Shell profile** (`~/.bashrc` or `~/.zshrc`) — `export VAR=value`. Works for both Claude Code and Copilot CLI. Best for machine-wide settings like `AEM_INSTANCES`.

**Claude Code plugin option (alternative for `AEM_INSTANCES` and `BASIC_AUTH_SITES`).** dx-aem declares an `aem_instances` and dx-core a `basic_auth_sites` option (`sensitive`, stored in secure storage, set via `/plugin configure`). It only feeds the MCP servers (AEM MCP, Playwright Basic Auth). The shell env var wins when both are set, and Copilot CLI ignores the option. Skills and `dx-common.sh` still read the env var, so set it in the shell if you use those.

2. **`.claude/settings.local.json`** — `"env": { "VAR": "value" }`. Auto-gitignored, per-project. Claude Code only (Copilot CLI does not read this file). **Not for `BASIC_AUTH_SITES`** — that one goes in the shell profile (or an ADO secret pipeline variable) only.

## How to Resolve Credentials

Skills never print a credential. Check **presence** only — `[ -n "${VAR_NAME:-}" ] && echo set` — never `echo $VAR_NAME`.

1. **Environment variable** — presence check as above. For `AEM_INSTANCES`, resolve the one field a tool needs with `bash .ai/lib/dx-common.sh aem-instance <name> [field]` instead of echoing the whole variable.
2. **Report missing** — name the variable and point to the format below.

`BASIC_AUTH_SITES` is never read by a skill at all: the browser init page and `dx-common.sh curl-basic-auth` apply it. There is no `.ai/config.yaml` fallback for it (the old QA-only Basic Auth block under `aem:` is no longer read; `/dx-doctor` reports leftovers).

## Variable Reference

### Base (dx-core)

| Variable | Purpose | Used By |
|----------|---------|---------|
| `BASIC_AUTH_SITES` | HTTP Basic Auth logins for protected sites (QA/Stage publishers, staging). Format: `name:url:user:pass` entries joined by `,`; `user`/`pass` percent-encoded when they contain `,` or `%` (`%2C`, `%25`); only `pass` may contain `:` (as `%3A`) — `user` must not, since Basic Auth splits at the first colon. Example: `qa:https://qa.example.com:user:pass,uat:https://uat.example.com:user:pass`; a port stays in the URL (`qa:https://qa.example.com:8443:user:pass`). Set it in the **shell profile with single quotes** (`export BASIC_AUTH_SITES='...'`) so Claude Code and Copilot CLI both see it; in ADO pipelines it is a **secret pipeline variable**. Never in `settings.local.json` or `.ai/config.yaml`. Separate from the AEM author login (`AEM_INSTANCES`). | basic-auth rule, `playwright-basic-auth.cjs` (plugin `data/lib`, Playwright `--init-page`), `dx-common.sh curl-basic-auth` |
| `AXE_API_KEY` | Deque axe API key for accessibility testing | dx-axe, axe MCP server |

### AEM (dx-aem)

| Variable | Purpose | Used By |
|----------|---------|---------|
| `AEM_INSTANCES` | AEM MCP multi-instance config — also the single source for the **AEM author form login** in browser agents (resolve via `bash .ai/lib/dx-common.sh aem-instance <name>`). Format: `name:host:user:pass` comma-separated (leave out `:user:pass` for SSO, see `AEM_AUTH`). Example: `local:http://localhost:4502:admin:admin,qa:https://qa-author.example.com:user:pass` | AEM MCP `.mcp.json` (stdio transport); Playwright agents (form login) |
| `AEM_AUTH` | Optional. How to log in to AEM. `auto` (default) decides per `AEM_INSTANCES` entry: with `user:pass` → those credentials; without, localhost → `admin/admin`; without, any other host (`qa:https://qa-author.example.com`) → the user signs in with their own SSO in a browser window on the first AEM MCP call. `browser`: SSO for all entries, `user:pass` ignored. SSO needs Chrome or Edge on the user's machine, so pipelines must keep `user:pass`. Claude Code alternative: the dx-aem `aem_auth` option (env var wins; helper scripts read only the env var). The session is saved in `~/.aem-mcp/sessions/`; a script gets its cookie with `npx -y aem-mcp-server@1.10.0 -H <host> --session-cookie` (writes also need a CSRF token, see dx-aem `shared/aem-mcp-tools.md`). | AEM MCP launcher, `aem-playwright-auth.sh` |

### Automation (dx-automation) — Pipeline Only

These are set as ADO pipeline variables or AWS Lambda env vars, NOT in `settings.local.json`:

| Variable | Purpose |
|----------|---------|
| `ANTHROPIC_API_KEY` | Claude API key for agent pipelines |
| `ADO_PAT` / `AZURE_DEVOPS_PAT` | Azure DevOps Personal Access Token |
| `FIGMA_PERSONAL_ACCESS_TOKEN` | Figma API token (DevAgent pipeline) |
| `AWS_ACCESS_KEY_ID` | AWS credentials for DynamoDB/SQS/S3 |
| `AWS_SECRET_ACCESS_KEY` | AWS secret key |
| `BASIC_USER` / `BASIC_PASS` | Lambda webhook Basic Auth |
| `WEBHOOK_SECRET` | Lambda webhook shared secret |

## Template (settings.local.json)

```json
{
  "env": {
    "AXE_API_KEY": "",
    "AEM_INSTANCES": "local:http://localhost:4502:admin:admin,qa:https://qa-author.example.com:USER:PASS"
  }
}
```

Created by `/dx-init` (base vars) and `/aem-init` (AEM vars). Updated by `/dx-upgrade` (merges new keys).
