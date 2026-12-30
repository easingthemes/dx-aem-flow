#!/usr/bin/env bash
# aem-playwright-auth.sh — produce Playwright auth artifacts for AEM browser agents.
#
# WHY: keeps AEM credentials OUT of the model/transcript. The password is read
# from AEM_INSTANCES (the same single source the AEM MCP server uses) INSIDE this
# script and exchanged server-side for a session cookie. The model only ever
# references the produced file path (via browser_set_storage_state) — it never
# sees the secret. This is the Playwright analog of how the AEM MCP server
# receives `-I ${AEM_INSTANCES}` and authenticates server-side.
#
# Scope: AEM author login only (login-token cookie -> storageState JSON). Basic Auth
# on QA/stage sites is a separate layer handled by dx-core: BASIC_AUTH_SITES and
# the `basic-auth` rule (applied inside the browser by the playwright init-page).
#
# Usage:
#   aem-playwright-auth.sh author <local|qa>   # AEM author login  -> .ai/playwright/aem-author-state.json
#
# Author flow (runtime, decoupled from MCP launch):
#   1) bash .ai/lib/aem-playwright-auth.sh author qa
#   2) browser_set_storage_state  path: ".ai/playwright/aem-author-state.json"   (needs --caps=storage)
#   3) browser_navigate  url: "<author-url>..."   -> already authenticated
#
# SSO: for a remote instance without user:pass, or with AEM_AUTH=browser, no password is
# used. The script reuses the session the AEM MCP server saved after the user's
# browser sign-in (${AEM_MCP_HOME:-~/.aem-mcp}/sessions/, supported file format, see its README).
#
# Exit: 0 ok, 1 usage/cred error, 2 login failed, 3 SSO sign-in needed.

set -euo pipefail

OUT_DIR=".ai/playwright"
STATE_FILE="$OUT_DIR/aem-author-state.json"

# jq is used to emit valid JSON regardless of special chars in tokens/passwords.
command -v jq >/dev/null 2>&1 || { echo "ERROR: jq is required (brew install jq / apt-get install jq)" >&2; exit 1; }

# Locate dx-common.sh (consumer .ai/lib, or alongside this script in the plugin).
_common() {
  local c
  for c in ".ai/lib/dx-common.sh" "$(dirname "$0")/dx-common.sh" "$(dirname "$0")/../../../dx-core/data/lib/dx-common.sh"; do
    [ -f "$c" ] && { printf '%s' "$c"; return 0; }
  done
  return 1
}

# Turn the AEM MCP server's saved SSO session for $1 into a storageState file.
# File name and shape are the server's own: sha256(host without trailing /)[0:16].json
aem_sso_state() {
  AEM_URL="$1" STATE_FILE="$STATE_FILE" node -e '
    const fs = require("fs"), os = require("os"), path = require("path");
    const host = process.env.AEM_URL.replace(/\/+$/, "");
    const key = require("crypto").createHash("sha256").update(host).digest("hex").slice(0, 16);
    const home = process.env.AEM_MCP_HOME || path.join(os.homedir(), ".aem-mcp");
    let cookies = [];
    try { cookies = JSON.parse(fs.readFileSync(path.join(home, "sessions", key + ".json"), "utf8")).cookies || []; } catch {}
    const now = Date.now() / 1000;
    cookies = cookies.filter((c) => !(c.expires > 0) || c.expires > now + 30);
    if (!cookies.some((c) => c.name === "login-token" && c.value)) process.exit(3);
    const secure = host.startsWith("https:");
    const out = process.env.STATE_FILE;
    fs.mkdirSync(path.dirname(out), { recursive: true });
    fs.rmSync(out, { force: true }); // so the 0600 mode applies
    fs.writeFileSync(out, JSON.stringify({ cookies: cookies.map((c) => ({
      name: c.name, value: c.value, domain: c.domain, path: c.path || "/",
      expires: c.expires > 0 ? c.expires : -1, httpOnly: true, secure, sameSite: "Lax" })), origins: [] }), { mode: 0o600 });
  '
}

aem_author_login() {
  local instance="${1:-local}" common
  common="$(_common)" || { echo "ERROR: dx-common.sh not found (run /dx-init)" >&2; return 1; }

  # Resolve URL/user/pass from AEM_INSTANCES (sets $AEM_URL $AEM_USER $AEM_PASS).
  eval "$(bash "$common" aem-instance "$instance" 2>/dev/null)" || {
    echo "ERROR: cannot resolve instance '$instance' from AEM_INSTANCES" >&2; return 1; }
  local mode
  mode="$(printf '%s' "${AEM_AUTH:-auto}" | tr -d '[:space:]' | tr '[:upper:]' '[:lower:]')"
  if [ -n "${AEM_URL:-}" ] && { [ "$mode" = "browser" ] || [ -z "${AEM_USER:-}${AEM_PASS:-}" ]; }; then
    aem_sso_state "$AEM_URL" || {
      echo "ERROR: no valid SSO session for '$instance' ($AEM_URL)" >&2
      echo "  Call any AEM MCP tool on this instance (e.g. fetchSites), let the user sign in in the browser window, then run this again." >&2
      return 3; }
    echo "wrote $STATE_FILE  (author=$instance, SSO session)"
    return 0
  fi

  [ -n "${AEM_URL:-}" ] && [ -n "${AEM_USER:-}" ] && [ -n "${AEM_PASS:-}" ] || {
    echo "ERROR: AEM_INSTANCES missing url/user/pass for '$instance'" >&2; return 1; }

  local scheme host secure
  scheme="${AEM_URL%%://*}"
  host="$(printf '%s' "$AEM_URL" | sed -E 's#^[a-z]+://##; s#/.*$##; s#:.*$##')"
  [ "$scheme" = "https" ] && secure="true" || secure="false"

  # AEM form login over HTTP. _charset_=utf-8 is REQUIRED or the 302 carries no cookie.
  local headers token
  headers="$(curl -sS -i -o - -X POST \
      --data-urlencode "_charset_=utf-8" \
      --data-urlencode "j_username=$AEM_USER" \
      --data-urlencode "j_password=$AEM_PASS" \
      "$AEM_URL/libs/granite/core/content/login.html/j_security_check" 2>/dev/null || true)"
  # Extract the login-token value; strip the trailing CR (CRLF headers) and any
  # "; Path=..." suffix. tr handles the bare "login-token=x\r" case too.
  token="$(printf '%s' "$headers" | grep -i '^set-cookie:[[:space:]]*login-token=' | head -1 \
            | sed -E 's/^[^=]*=//; s/;.*$//' | tr -d '\r\n' || true)"

  if [ -z "$token" ]; then
    echo "ERROR: AEM author login failed (no login-token returned) for $AEM_URL" >&2
    echo "  Check AEM_INSTANCES creds for '$instance' and that the author is reachable." >&2
    return 2
  fi

  mkdir -p "$OUT_DIR"
  # Playwright storageState. expires:-1 = session cookie; httpOnly so only CDP/Playwright can set it.
  # jq encodes the token/host safely (a stray " or \ would otherwise corrupt the JSON).
  jq -n --arg tok "$token" --arg host "$host" --argjson secure "$secure" \
    '{cookies:[{name:"login-token",value:$tok,domain:$host,path:"/",expires:-1,httpOnly:true,secure:$secure,sameSite:"Lax"}],origins:[]}' \
    > "$STATE_FILE"
  echo "wrote $STATE_FILE  (author=$instance host=$host)"
}

cmd="${1:-}"; [ $# -gt 0 ] && shift || true
case "$cmd" in
  author) aem_author_login "${1:-local}" ;;
  *) echo "Usage: aem-playwright-auth.sh author <local|qa>" >&2; exit 1 ;;
esac
