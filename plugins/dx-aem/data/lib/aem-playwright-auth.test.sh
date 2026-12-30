#!/usr/bin/env bash
# Hermetic: SSO paths of aem-playwright-auth.sh and the aem-instance parser. No network:
# curl is a stub that records it was called.
set -uo pipefail
LIB="$(cd "$(dirname "$0")" && pwd)"
COMMON="$LIB/../../../dx-core/data/lib/dx-common.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASSED=0; FAIL=0
check() { if [ "$2" = "$3" ]; then PASSED=$((PASSED + 1)); else FAIL=$((FAIL + 1)); echo "FAIL: $1 — expected '$2', got '$3'"; fi; }

inst() { AEM_INSTANCES="$1" bash "$COMMON" aem-instance qa 2>/dev/null | tr '\n' ' '; }
check "user:pass" "AEM_URL=https://qa.example.com AEM_USER=u AEM_PASS=p " "$(inst 'qa:https://qa.example.com:u:p')"
check "port user:pass" "AEM_URL=http://h:4502 AEM_USER=u AEM_PASS=p " "$(inst 'qa:http://h:4502:u:p')"
check "numeric password" "AEM_URL=http://h AEM_USER=u AEM_PASS=123 " "$(inst 'qa:http://h:u:123')"
check "SSO entry" "AEM_URL=https://qa.example.com AEM_USER= AEM_PASS= " "$(inst 'x:http://h:u:p,qa:https://qa.example.com')"
check "SSO entry with port" "AEM_URL=https://qa.example.com:8443 AEM_USER= AEM_PASS= " "$(inst 'qa:https://qa.example.com:8443')"

check "localhost without login" "AEM_URL=http://localhost:4502 AEM_USER=admin AEM_PASS=admin " "$(inst 'qa:http://localhost:4502')"
check "localhost lookalike is remote" "AEM_URL=http://localhost.example.com AEM_USER= AEM_PASS= " "$(inst 'qa:http://localhost.example.com')"
check "colon in password" "AEM_URL=https://h:8443 AEM_USER=u AEM_PASS=a:b " "$(inst 'qa:https://h:8443:u:a:b')"
check "localhost, no protocol" "AEM_URL=http://localhost:4502 AEM_USER=admin AEM_PASS=admin " "$(inst 'qa:localhost:4502')"
check "remote, no protocol" "AEM_URL=http://host.example.com:4502 AEM_USER=user AEM_PASS=pass " "$(inst 'qa:host.example.com:4502:user:pass')"
hint() { AEM_INSTANCES="$1" bash "$COMMON" aem-instance qa ${2:-} 2>&1 >/dev/null | grep -c -- '--session-cookie'; }
check "SSO entry: hint on stderr" 1 "$(hint 'qa:https://qa.example.com')"
check "SSO entry, url only: no hint" 0 "$(hint 'qa:https://qa.example.com' url)"
check "localhost: no hint" 0 "$(hint 'qa:http://localhost:4502')"
check "user:pass: no hint" 0 "$(hint 'qa:https://qa.example.com:u:p')"
EVAL_COPY="$LIB/../../../dx-core/evals/plan-validate-finds-gap/resources/spec/.ai/lib/dx-common.sh"
fn() { sed -n '/^aem_instance() {/,/^}/p' "$1"; }
check "eval fixture has the same parser" "$(fn "$COMMON")" "$(fn "$EVAL_COPY")"
check "user without password: error" "" "$(inst 'qa:https://h:u')"

mkdir -p "$TMP/bin" "$TMP/home/sessions" "$TMP/work/.ai/lib"
cp "$COMMON" "$TMP/work/.ai/lib/dx-common.sh"
printf '#!/bin/sh\necho called > "%s"\nprintf "Set-Cookie: login-token=form; Path=/\\r\\n"\n' "$TMP/curl-called" > "$TMP/bin/curl"
chmod +x "$TMP/bin/curl"
cd "$TMP/work" || exit 1
STATE=.ai/playwright/aem-author-state.json
auth() { rm -f "$TMP/curl-called"; PATH="$TMP/bin:$PATH" AEM_MCP_HOME="$TMP/home" AEM_AUTH="$1" AEM_INSTANCES="$2" bash "$LIB/aem-playwright-auth.sh" author qa >"$TMP/out" 2>&1; }
session() { # <host> <expires>
  local key; key="$(node -p 'require("crypto").createHash("sha256").update(process.argv[1]).digest("hex").slice(0,16)' "$1")"
  printf '{"host":"%s","savedAt":1,"cookies":[{"name":"login-token","value":"sso-secret","domain":"qa.example.com","path":"/","expires":%s}]}' "$1" "$2" > "$TMP/home/sessions/$key.json"
}

auth "" "qa:https://qa.example.com"; check "SSO, no session: exit 3" 3 "$?"
check "SSO, no session: no state file" no "$([ -e "$STATE" ] && echo yes || echo no)"
session https://qa.example.com 1000; auth "" "qa:https://qa.example.com"; check "SSO, expired: exit 3" 3 "$?"

session https://qa.example.com -1
auth "" "qa:https://qa.example.com/"; check "SSO entry: exit 0" 0 "$?"
check "SSO entry: cookie" "sso-secret qa.example.com true -1" "$(jq -r '.cookies[0] | "\(.value) \(.domain) \(.secure) \(.expires)"' "$STATE")"
check "SSO entry: no token printed" 0 "$(grep -c sso-secret "$TMP/out")"
check "SSO entry: no form login" no "$([ -e "$TMP/curl-called" ] && echo yes || echo no)"
check "SSO entry: file is private" 600 "$(node -p '(require("fs").statSync(process.argv[1]).mode & 0o777).toString(8)' "$STATE")"

session http://qa.example.com -1; auth "" "qa:qa.example.com"; check "SSO entry, no protocol: session found" 0 "$?"
auth browser "qa:https://qa.example.com:u:p"; check "AEM_AUTH=browser wins over user:pass" "0 sso-secret" "$? $(jq -r '.cookies[0].value' "$STATE")"
auth "" "qa:https://qa.example.com:u:p"; check "default: form login" "0 form" "$? $(jq -r '.cookies[0].value' "$STATE")"

echo "aem-playwright-auth: $PASSED passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
