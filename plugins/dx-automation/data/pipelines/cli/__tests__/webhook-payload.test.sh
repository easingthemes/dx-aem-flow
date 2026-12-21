#!/usr/bin/env bash
# Webhook payload must reach the listener scripts through env, never through
# ${{ }} expansion inside the script body. ADO expands ${{ }} into the script
# text before bash runs, so a normal comment ("doesn't", `npm run build`, a line
# starting with ##vso[) would otherwise be parsed as shell or as a logging command.
#
# Hermetic: extracts the step script from the YAML, stubs ADO macros, runs it
# with a hostile comment in env. No ADO, no network. PIPELINE_DIR overrides the
# pipeline directory (used to prove the test fails on the old YAML).
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
DIR="${PIPELINE_DIR:-$HERE/..}"
FAIL=0; PASSED=0
ok()   { PASSED=$((PASSED+1)); echo "  ok   $1"; }
bad()  { FAIL=$((FAIL+1)); echo "  FAIL $1"; }

# 1. Structural: every Hook.resource expression sits on a HOOK_* env line.
for f in ado-cli-bug-fix.yml ado-cli-dor.yml ado-cli-hub.yml ado-cli-simple.yml; do
  stray=$(grep -nE '\$\{\{[^}]*Hook\.resource' "$DIR/$f" | grep -v 'contains(' \
          | grep -vE '^[0-9]+:[[:space:]]+HOOK_[A-Z_]+: \$\{\{' || true)
  if [ -z "$stray" ]; then ok "$f: payload only in env"; else bad "$f: payload in script body: $stray"; fi
done

# Print the body of the `- bash: |` step whose displayName is $2, dedented.
extract() {
  awk -v want="$2" '
    /^  - bash: \|$/ { inb=1; buf=""; next }
    inb && /^    displayName: / {
      d=$0; sub(/^    displayName: "/, "", d); sub(/"$/, "", d)
      if (d == want) { printf "%s", buf; exit }
      inb=0; next }
    inb { l=$0; sub(/^      /, "", l); buf = buf l "\n" }
  ' "$1"
}

T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
mkdir -p "$T/src/.ai/automation/registries"
echo '{"simple":{"workerPipelineId":11,"writes":true},"dor":{"workerPipelineId":12,"writes":false,"fanOut":false}}' \
  > "$T/src/.ai/automation/registries/agents.json"

# Normal comment text that breaks unquoted scripts, plus a logging-command line.
COMMENT="<div>@kai-simple doesn't work, try \`touch $T/pwned1\` or \$(touch $T/pwned2)</div>
##vso[task.setvariable variable=ROUTE_STATUS]hacked"

run_step() { # file, displayName
  # Emulate ADO: ${{ }} is pasted into the script text before bash runs, so a
  # payload expression left in the body receives the raw comment.
  extract "$DIR/$1" "$2" \
    | COMMENT="$COMMENT" perl -pe 's/\$\{\{[^}]*System\.History[^}]*\}\}/$ENV{COMMENT}/g;
                                   s/\$\{\{[^}]*Hook\.resource\.id\s*\}\}/42/g;
                                   s/\$\{\{[^}]*Hook\.resource\.rev\s*\}\}/7/g' \
    | sed -e "s#\$(Build.SourcesDirectory)#$T/src#g" -e "s#\$(Pipeline.Workspace)#$T/ws#g" \
          -e 's/\${{[^}]*}}//g' > "$T/step.sh"
  [ -s "$T/step.sh" ] || { bad "$1: step '$2' not found"; return 1; }
  ( cd "$T" && HOOK_WI_ID=42 HOOK_REV=7 HOOK_COMMENT="$COMMENT" HOOK_COMMENTER="Ann O'Neil" \
      HOOK_PROJECT=p HOOK_STATE=Active HOOK_WI_TYPE=Bug ADO_PAT=x bash "$T/step.sh" ) > "$T/out" 2>&1
}

# 2. Hub: tag still parsed from the comment, nothing executed, no injected variable.
rm -f "$T"/pwned*
if run_step ado-cli-hub.yml "Parse @kai tag + resolve agent"; then ok "hub: step exits 0"; else bad "hub: step failed: $(tail -3 "$T/out")"; fi
grep -q 'ROUTE_STATUS]ok' "$T/out" && grep -q 'AGENT_TAG]simple' "$T/out" \
  && ok "hub: @kai-simple routed" || bad "hub: tag not routed: $(tail -3 "$T/out")"
ls "$T"/pwned* >/dev/null 2>&1 && bad "hub: comment text executed as shell" || ok "hub: comment not executed"
grep -q '^##vso\[task.setvariable variable=ROUTE_STATUS\]hacked' "$T/out" \
  && bad "hub: comment injected a logging command" || ok "hub: no injected logging command"

# 3. Bug-fix: webhook context log prints the comment without executing it.
rm -f "$T"/pwned*
if run_step ado-cli-bug-fix.yml "Resolve bug ID + execution mode (clone target in hub mode)"; then ok "bug-fix: step exits 0"; else bad "bug-fix: step failed: $(tail -3 "$T/out")"; fi
grep -q 'WI_ID\]42' "$T/out" && ok "bug-fix: work item id from webhook" || bad "bug-fix: no WI_ID"
ls "$T"/pwned* >/dev/null 2>&1 && bad "bug-fix: comment text executed as shell" || ok "bug-fix: comment not executed"
grep -q '^##vso\[task.setvariable variable=ROUTE_STATUS\]hacked' "$T/out" \
  && bad "bug-fix: comment injected a logging command" || ok "bug-fix: no injected logging command"

# 4. Story-level agents (fanOut: false) are flagged; others default to fan-out.
SAVED="$COMMENT"; COMMENT="<div>@kai-simple please</div>"
run_step ado-cli-hub.yml "Parse @kai tag + resolve agent" || bad "hub: simple parse failed: $(tail -3 "$T/out")"
grep -q 'FAN_OUT]true' "$T/out" && ok "hub: simple defaults to fanOut=true" || bad "hub: simple FAN_OUT not true"
COMMENT="<div>@kai-dor please</div>"
run_step ado-cli-hub.yml "Parse @kai tag + resolve agent" || bad "hub: dor parse failed: $(tail -3 "$T/out")"
grep -q 'AGENT_TAG]dor' "$T/out" && grep -q 'FAN_OUT]false' "$T/out" \
  && ok "hub: dor flagged fanOut=false" || bad "hub: dor not flagged: $(tail -3 "$T/out")"
COMMENT="$SAVED"

# 5. Story-level queue step: exactly one POST, no targetRepo, hub project by default.
mkdir -p "$T/bin"
cat > "$T/bin/curl" <<'STUB'
#!/usr/bin/env bash
out=""; data=""; url=""
while [ $# -gt 0 ]; do case "$1" in -o) out="$2"; shift;; -d) data="$2"; shift;; http*) url="$1";; esac; shift; done
printf '%s\t%s\n' "$url" "$(printf '%s' "$data" | jq -c .)" >> "$CURL_LOG"
[ -n "$out" ] && echo '{"id":99}' > "$out"; printf 200
STUB
chmod +x "$T/bin/curl"
extract "$DIR/ado-cli-hub.yml" "Queue worker once (story-level agent)" \
  | sed -e 's#\$(System.CollectionUri)#https://ado.example/org/#g' -e 's#\$(System.TeamProject)#hub-proj#g' > "$T/q.sh"
if [ -s "$T/q.sh" ]; then
  : > "$T/curl.log"
  ( PATH="$T/bin:$PATH" CURL_LOG="$T/curl.log" ROUTE_STATUS=ok FAN_OUT=false WORKER_PROJECT= \
      WORKER_PIPELINE_ID=12 WI_ID=42 COMMENT_ID=7 AGENT_TAG=dor HUB_EVENT_ID=e1 ADO_PAT=x bash "$T/q.sh" ) > "$T/out" 2>&1 \
    && ok "hub: story-level queue exits 0" || bad "hub: story-level queue failed: $(tail -3 "$T/out")"
  [ "$(wc -l < "$T/curl.log")" -eq 1 ] && ok "hub: queued exactly once" || bad "hub: queued $(wc -l < "$T/curl.log") times"
  grep -q '/hub-proj/_apis/pipelines/12/runs' "$T/curl.log" && ok "hub: queued in hub project" || bad "hub: wrong URL: $(cat "$T/curl.log")"
  grep -q 'targetRepo' "$T/curl.log" && bad "hub: story-level run got targetRepo" || ok "hub: no targetRepo"
  grep -q '"workItemId":"42"' "$T/curl.log" && grep -q '"commentId":"7"' "$T/curl.log" \
    && ok "hub: workItemId + commentId passed" || bad "hub: params missing: $(cat "$T/curl.log")"
  : > "$T/curl.log"
  ( PATH="$T/bin:$PATH" CURL_LOG="$T/curl.log" ROUTE_STATUS=ok FAN_OUT=true ADO_PAT=x bash "$T/q.sh" ) > "$T/out" 2>&1
  [ ! -s "$T/curl.log" ] && ok "hub: fan-out agent not queued by story-level step" || bad "hub: story-level step queued a fan-out agent"
else
  bad "hub: story-level queue step not found"
fi

# 6. Discovery + fan-out steps are skipped for story-level agents.
for step in "Install Claude Code (for discovery)" "Discover target repos (/dx-discover-repos)" "Queue workers (fan-out, one run per repo)"; do
  awk -v want="    displayName: \"$step\"" '$0==want{getline; print; exit}' "$DIR/ado-cli-hub.yml" \
    | grep -q "ne(variables\['FAN_OUT'\], 'false')" && ok "hub: '$step' gated on fanOut" || bad "hub: '$step' not gated on fanOut"
done

echo "$PASSED passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
