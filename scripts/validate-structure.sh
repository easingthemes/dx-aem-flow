#!/usr/bin/env bash
# validate-structure.sh — Verify plugin structure, versions, and cross-references
#
# Checks:
# 1. Version sync across all plugin + marketplace JSON files
# 2. Plugin manifests don't have agents/skills fields (breaks Claude Code)
# 3. MCP tool prefixes use correct plugin-prefixed names
# 4. Skills referencing agents that exist
# 5. No hardcoded sensitive patterns
# 6. Shell scripts are executable
# 7. shared/ <-> data/lib/ script parity
# 8. Claude Code's own manifest/hook schema (claude plugin validate --json)
# 9. Copilot agent templates: frontmatter on line 1; `model:` is a fallback list
# 10. Shell-capable Copilot agent templates carry the branch guard (check-agent-hooks.sh)
# 11. aem-mcp-server is pinned to the same exact version everywhere
# 12. plugin package.json / package-lock.json match the MCP versions npx starts

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
ERRORS=0
WARNINGS=0

echo "=== Structure Validation ==="
echo

# --- Version sync ---
echo "Checking version sync..."
VERSIONS=$(grep '"version"' \
  "$REPO_ROOT/plugins/dx-core/.claude-plugin/plugin.json" \
  "$REPO_ROOT/plugins/dx-aem/.claude-plugin/plugin.json" \
  "$REPO_ROOT/plugins/dx-automation/.claude-plugin/plugin.json" \
  "$REPO_ROOT/plugins/dx-hub/.claude-plugin/plugin.json" \
  "$REPO_ROOT/.claude-plugin/marketplace.json" \
  | sed 's/.*"version": *"\([^"]*\)".*/\1/' | sort -u)

VERSION_COUNT=$(echo "$VERSIONS" | wc -l | tr -d ' ')
if [ "$VERSION_COUNT" -ne 1 ]; then
  echo "ERROR: Version mismatch across plugin files:"
  grep '"version"' \
    "$REPO_ROOT/plugins/dx-core/.claude-plugin/plugin.json" \
    "$REPO_ROOT/plugins/dx-aem/.claude-plugin/plugin.json" \
    "$REPO_ROOT/plugins/dx-automation/.claude-plugin/plugin.json" \
    "$REPO_ROOT/plugins/dx-hub/.claude-plugin/plugin.json" \
    "$REPO_ROOT/.claude-plugin/marketplace.json"
  ERRORS=$((ERRORS + 1))
else
  echo "  All versions: $VERSIONS"
fi

# --- Plugin manifest safety ---
echo
echo "Checking plugin manifests for forbidden fields..."
for pj in "$REPO_ROOT"/plugins/*/.claude-plugin/plugin.json; do
  plugin=$(basename "$(dirname "$(dirname "$pj")")")
  for field in '"agents"' '"skills"'; do
    if grep -q "$field" "$pj"; then
      echo "ERROR: plugins/$plugin/plugin.json — contains $field field (breaks Claude Code auto-discovery)"
      ERRORS=$((ERRORS + 1))
    fi
  done
done

# --- MCP tool prefix check ---
echo
echo "Checking MCP tool prefixes..."
# Wrong: mcp__figma__ (should be mcp__plugin_dx-core_figma__)
# Wrong: mcp__AEM__ (should be mcp__plugin_dx-aem_AEM__)
BAD_PREFIXES="mcp__figma__|mcp__axe-mcp-server__|mcp__AEM__|mcp__playwright__"
bad_files=$(grep -rl "$BAD_PREFIXES" "$REPO_ROOT/plugins/" 2>/dev/null || true)
if [ -n "$bad_files" ]; then
  echo "ERROR: Found unprefixed MCP tool names (should use mcp__plugin_<name>_ prefix):"
  echo "$bad_files" | sed "s|$REPO_ROOT/||"
  ERRORS=$((ERRORS + 1))
else
  echo "  All MCP tool prefixes correct"
fi

# --- Agent references in skills ---
echo
echo "Checking skill agent references..."
for skill_file in "$REPO_ROOT"/plugins/*/skills/*/SKILL.md; do
  agent_ref=$(grep "^agent:" "$skill_file" 2>/dev/null | head -1 | sed 's/^agent: *//' || true)
  if [ -n "$agent_ref" ]; then
    found=0
    for agent_file in "$REPO_ROOT"/plugins/*/agents/*.md; do
      agent_name=$(grep "^name:" "$agent_file" 2>/dev/null | head -1 | sed 's/^name: *//' || true)
      if [ "$agent_name" = "$agent_ref" ]; then
        found=1
        break
      fi
    done
    if [ $found -eq 0 ]; then
      plugin=$(basename "$(dirname "$(dirname "$skill_file")")")
      skill=$(basename "$(dirname "$skill_file")")
      echo "ERROR: plugins/$plugin/skills/$skill — references agent '$agent_ref' which does not exist"
      ERRORS=$((ERRORS + 1))
    fi
  fi
done

# --- Shell script permissions ---
echo
echo "Checking shell script permissions..."
for sh_file in $(find "$REPO_ROOT/plugins" "$REPO_ROOT/scripts" -name "*.sh" 2>/dev/null); do
  if [ ! -x "$sh_file" ]; then
    rel=$(echo "$sh_file" | sed "s|$REPO_ROOT/||")
    echo "ERROR: $rel — not executable (run chmod +x)"
    ERRORS=$((ERRORS + 1))
  fi
done

# --- Hardcoded sensitive patterns ---
echo
echo "Checking for hardcoded sensitive values..."
SENSITIVE_PATTERNS='sk-ant-api|xai-[A-Za-z0-9]{20}|AKIA[A-Z0-9]{16}'
sensitive_hits=$(grep -rlE "$SENSITIVE_PATTERNS" "$REPO_ROOT/plugins/" "$REPO_ROOT/website/src/" 2>/dev/null || true)
if [ -n "$sensitive_hits" ]; then
  echo "ERROR: Found potentially hardcoded sensitive values:"
  echo "$sensitive_hits" | sed "s|$REPO_ROOT/||"
  ERRORS=$((ERRORS + 1))
else
  echo "  No sensitive patterns found"
fi

# --- shared/ <-> data/lib/ script parity ---
# Scripts that skills call as $CLAUDE_PLUGIN_ROOT/shared/<x>.sh are also shipped
# to installed projects as .ai/lib/<x>.sh (copied from data/lib/). The two copies
# must stay byte-identical or an installed project silently runs older logic.
echo
echo "Checking shared/ <-> data/lib/ script parity..."
parity_checked=0
parity_drift=0
for shared_script in "$REPO_ROOT"/plugins/dx-core/shared/*.sh; do
  [ -e "$shared_script" ] || continue
  lib_script="$REPO_ROOT/plugins/dx-core/data/lib/$(basename "$shared_script")"
  [ -e "$lib_script" ] || continue   # shared-only scripts are fine
  parity_checked=$((parity_checked + 1))
  if ! cmp -s "$shared_script" "$lib_script"; then
    echo "ERROR: drift between shared/ and data/lib/ copies of $(basename "$shared_script")"
    parity_drift=$((parity_drift + 1))
    ERRORS=$((ERRORS + 1))
  fi
done
if [ "$parity_drift" -gt 0 ]; then
  echo "  $parity_drift of $parity_checked paired script(s) drifted — copy shared/ over data/lib/"
else
  echo "  $parity_checked paired script(s) — all identical"
fi

# --- Copilot agent templates ---
# Frontmatter must open on line 1. A leading `<!-- Source: ... -->` comment hid
# it from parsers that anchor `---` at the start of the file (Copilot's own
# instruction parser does), so name/tools/model could be silently dropped.
# `model:` must be a list (newest first) — a single pinned model goes stale, a
# list falls through to the next entry. TODO #228.
echo
echo "Checking Copilot agent templates..."
tpl_checked=0
for t in "$REPO_ROOT"/plugins/*/templates/agents/*.agent.md.template; do
  [ -f "$t" ] || continue
  tpl_checked=$((tpl_checked + 1))
  rel="${t#"$REPO_ROOT"/}"
  if [ "$(head -1 "$t")" != "---" ]; then
    echo "  ERROR: $rel — frontmatter must start on line 1 (move comments below the closing ---)"
    ERRORS=$((ERRORS + 1))
  fi
  model_line=$(awk 'NR==1 && $0=="---" {f=1; next} f && $0=="---" {exit} f && /^model:/ {print; exit}' "$t")
  if [ -n "$model_line" ] && ! echo "$model_line" | grep -qE '^model:[[:space:]]*\['; then
    echo "  ERROR: $rel — model: must be a fallback list, e.g. ['Claude Sonnet 5.5', 'Claude Sonnet 5']"
    ERRORS=$((ERRORS + 1))
  fi
done
echo "  $tpl_checked template(s) checked"

# Copilot CLI v1.0.97+ runs agent-scoped `hooks:` — shell-capable templates
# must carry the canonical branch guard verbatim. TODO #245.
echo
echo "Checking Copilot agent branch guard..."
if ! bash "$REPO_ROOT/scripts/check-agent-hooks.sh" "$REPO_ROOT"; then
  ERRORS=$((ERRORS + 1))
fi

# --- Claude Code schema check ---
# The greps above encode repo rules the tool cannot know (version sync, prefixes).
# This asks the schema owner: `claude plugin validate --json` on the marketplace
# and every plugin. Skips without the CLI locally; fails under CI.
echo
echo "Checking manifests and hooks with claude plugin validate..."
if ! bash "$REPO_ROOT/scripts/check-plugin-schema.sh"; then
  ERRORS=$((ERRORS + 1))
fi

# --- aem-mcp-server pin: the launcher holds the version; every other copy must name the same exact version ---
echo "Checking aem-mcp-server pin..."
AEM_PINS=$(grep -rhoE 'aem-mcp-server@[^"` )]+' \
  "$REPO_ROOT/plugins/dx-aem/.mcp.json" \
  "$REPO_ROOT/plugins/dx-automation/data/pipelines" \
  "$REPO_ROOT/plugins/dx-automation/data/scripts/pipeline-agent.js" 2>/dev/null | sort -u || true)
LAUNCH_VER=$(grep -oE "AEM_MCP_VERSION = '[0-9]+\.[0-9]+\.[0-9]+'" "$REPO_ROOT/plugins/dx-aem/data/lib/aem-mcp-launch.cjs" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' || true)
PIN_COUNT=$(printf '%s\n' "$AEM_PINS" | grep -c . || true)
if [ -z "$LAUNCH_VER" ]; then
  echo "  ERROR: AEM_MCP_VERSION not found in aem-mcp-launch.cjs"; ERRORS=$((ERRORS + 1))
elif [ "$PIN_COUNT" -ne 1 ] || [ "$AEM_PINS" != "aem-mcp-server@$LAUNCH_VER" ]; then
  echo "  ERROR: aem-mcp-server versions differ (launcher: $LAUNCH_VER); found:"; printf '    %s\n' $AEM_PINS; ERRORS=$((ERRORS + 1))
else
  echo "  OK: aem-mcp-server@$LAUNCH_VER everywhere"
fi
echo

# --- MCP lockfiles: package.json / package-lock.json name the versions npx starts ---
echo "Checking MCP server lockfiles..."
LOCK_OUT=$(node -e '
const fs = require("fs"), path = require("path");
const root = process.argv[1];
const errs = [];
const pins = {}; // plugin -> {pkg: version} as launched
const mcp = JSON.parse(fs.readFileSync(path.join(root, "plugins/dx-core/.mcp.json"), "utf8"));
pins["dx-core"] = {};
for (const s of Object.values(mcp.mcpServers)) {
  for (const a of s.args || []) { const m = /^(@?[^@\s]+)@(\d+\.\d+\.\d+)$/.exec(a); if (m) pins["dx-core"][m[1]] = m[2]; }
}
const launch = fs.readFileSync(path.join(root, "plugins/dx-aem/data/lib/aem-mcp-launch.cjs"), "utf8");
const v = /AEM_MCP_VERSION = .(\d+\.\d+\.\d+)./.exec(launch);
pins["dx-aem"] = v ? { "aem-mcp-server": v[1] } : {};
for (const [plugin, want] of Object.entries(pins)) {
  const dir = path.join(root, "plugins", plugin);
  let pkg, lock;
  try { pkg = JSON.parse(fs.readFileSync(path.join(dir, "package.json"), "utf8")); } catch { errs.push(plugin + ": package.json missing or invalid"); continue; }
  try { lock = JSON.parse(fs.readFileSync(path.join(dir, "package-lock.json"), "utf8")); } catch { errs.push(plugin + ": package-lock.json missing or invalid"); continue; }
  const deps = pkg.dependencies || {};
  for (const [name, ver] of Object.entries(want)) {
    if (deps[name] !== ver) errs.push(`${plugin}: package.json has ${name}@${deps[name]}, launched as ${ver}`);
    const got = (lock.packages || {})["node_modules/" + name];
    if (!got || got.version !== ver) errs.push(`${plugin}: package-lock.json has ${name}@${got && got.version}, launched as ${ver}`);
  }
  for (const name of Object.keys(deps)) if (!(name in want)) errs.push(`${plugin}: package.json lists ${name}, which no MCP server launches`);
}
console.log(errs.join("\n"));
' "$REPO_ROOT")
if [ -n "$LOCK_OUT" ]; then
  printf '  ERROR: %s\n' "$LOCK_OUT"; ERRORS=$((ERRORS + 1))
else
  echo "  OK: MCP lockfiles match the launched versions"
fi
echo

# --- Summary ---
echo
echo "=== Summary ==="
echo "Errors: $ERRORS"
echo "Warnings: $WARNINGS"

if [ $ERRORS -gt 0 ]; then
  echo
  echo "FAIL — $ERRORS error(s) found"
  exit 1
else
  echo
  echo "PASS — all structure checks valid"
  exit 0
fi
