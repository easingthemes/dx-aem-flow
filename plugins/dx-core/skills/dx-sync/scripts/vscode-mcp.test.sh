#!/usr/bin/env bash
# vscode-mcp.test.sh — /dx-sync step 8b must not write .vscode/mcp.json, and
# must warn when a legacy .vscode/mcp.json repeats a server from root .mcp.json.
# Runs the step's own function (extracted). Hermetic: temp files only.

set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
SCRIPT="$HERE/sync-consumers.sh"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

PASSED=0; FAIL=0
check() { # check <label> <want> <got>
  if [ "$2" = "$3" ]; then echo "PASS $1"; PASSED=$((PASSED + 1)); else echo "FAIL $1 (want $2, got $3)"; FAIL=$((FAIL + 1)); fi
}

for fn in log log_warn log_info log_dry step_8b_vscode_mcp; do
  awk -v fn="$fn" '
    $0 ~ "^"fn"\\(\\) *\\{.*\\}[[:space:]]*;?[[:space:]]*$" { print; next }
    $0 ~ "^"fn"\\(\\) *\\{" { f = 1 }
    f { print }
    f && /^}/ { f = 0 }' "$SCRIPT"
done > "$TMP/fns.sh"
DRY_RUN=false; GREEN=""; YELLOW=""; BLUE=""; DIM=""; RED=""; BOLD=""; RESET=""
# shellcheck disable=SC1091
source "$TMP/fns.sh" 2>/dev/null
type step_8b_vscode_mcp >/dev/null 2>&1 || { echo "FAIL step_8b_vscode_mcp not found in $SCRIPT"; exit 1; }
command -v node >/dev/null 2>&1 || { echo "SKIP node not installed"; exit 0; }

R="$TMP/repo"; mkdir -p "$R"
printf '{ "mcpServers": { "ado": { "type": "stdio", "command": "npx" }, "atlassian": { "type": "http", "url": "https://example.com/mcp" } } }\n' > "$R/.mcp.json"

# 1. Root only → .vscode/mcp.json is not created.
out=$(step_8b_vscode_mcp "$R")
check "no .vscode/mcp.json created" no "$([ -e "$R/.vscode/mcp.json" ] && echo yes || echo no)"

# 2. Legacy file repeating "ado" (JSONC: comment + trailing comma) → warns, names ado only, file untouched.
mkdir -p "$R/.vscode"
cat > "$R/.vscode/mcp.json" <<'J'
{
  // editor-managed
  "servers": {
    "ado": { "type": "stdio", "command": "npx", "args": ["-y", "@azure-devops/mcp", "https://x//y"] },
    "browsermcp": { "type": "stdio", "command": "npx" },
  }
}
J
cp "$R/.vscode/mcp.json" "$TMP/orig"
out=$(step_8b_vscode_mcp "$R")
check "duplicate warned" yes "$(echo "$out" | grep -q 'duplicates root .mcp.json servers: ado$' && echo yes || echo no)"
check "file left untouched" same "$(cmp -s "$TMP/orig" "$R/.vscode/mcp.json" && echo same || echo changed)"

# 3. Legacy file with only VS Code-only servers → no warning.
printf '{ "servers": { "browsermcp": { "type": "stdio" } } }\n' > "$R/.vscode/mcp.json"
out=$(step_8b_vscode_mcp "$R")
check "no duplicates → no warning" no "$(echo "$out" | grep -q '\[warn\]' && echo yes || echo no)"

# 4. Unparseable file → warns, does not fail.
printf '{ "servers": ' > "$R/.vscode/mcp.json"
out=$(step_8b_vscode_mcp "$R"); rc=$?
check "bad JSON → skip warning" yes "$(echo "$out" | grep -q 'could not parse' && echo yes || echo no)"
check "bad JSON → exit 0" 0 "$rc"

echo "passed: $PASSED  failed: $FAIL"
[ "$FAIL" -eq 0 ]
