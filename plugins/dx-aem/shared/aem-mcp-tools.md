# AEM MCP — which tool when

Tool names are short here; the full name is `mcp__plugin_dx-aem_AEM__<tool>`.

- **Bulk reads** (a whole site section, many pages): `exportContent` once, then read the JSON file with a script. It writes the subtree to a local file and returns only a summary. Do not make one MCP call per page.
- **Before editing an existing page:** `createPageVersion`, once per page. It can be restored in AEM (Timeline). Not needed on a page created in the same run.
- **All search hits:** `searchContent` returns 20 by default. When `hasMore` is true, call it again with `offset` = `nextOffset`, or use `limit: -1` for all. Never report a count from a partial result.
- **Exact value:** `getProperty`. `getNodeContent` cuts long strings, unless `maxValueLength: 0`.
- **Node reads:** `getNodeContent` `depth: 0` is the node alone. "Too many nodes" means: use a smaller depth.
- **DAM:** `listAssets`, `createAssetFolder`. `updateAsset` changes metadata only, there is no binary upload. `deleteAsset` works only under `/content/dam`.

## Scripts that call AEM directly

Use the MCP tools first. When a script really is needed, get the login with `bash .ai/lib/dx-common.sh aem-instance <name>`. If user and pass come back empty, the instance uses SSO: reuse the session of the MCP server. Never print the cookie, and never ask the user for a password.

```bash
AEM_URL="$(bash .ai/lib/dx-common.sh aem-instance qa url)"
# Exits 1 without a valid session: any AEM MCP call on that instance, or --login instead of --session-cookie, opens the sign-in window
COOKIE="$(npx -y aem-mcp-server@1.10.0 -H "$AEM_URL" --session-cookie)" || exit 1

# The cookie goes through stdin (-K -), so it is not visible in the process list
aem_curl() { printf 'header = "Cookie: %s"\n' "$COOKIE" | curl -fsS -K - "$@"; }

aem_curl "$AEM_URL/content/my-site/en.1.json"

# Writes also need a CSRF token
TOKEN="$(aem_curl "$AEM_URL/libs/granite/csrf/token.json" | jq -r .token)"
aem_curl -H "CSRF-Token: $TOKEN" --data-urlencode "jcr:title=New title" "$AEM_URL/content/my-site/en/page/jcr:content"
```

Not for pipelines: nobody can sign in there, so `AEM_INSTANCES` must have `user:pass`.
