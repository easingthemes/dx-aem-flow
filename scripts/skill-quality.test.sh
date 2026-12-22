#!/usr/bin/env bash
# skill-quality.test.sh — hermetic: a throwaway repo and a stub `claude`; no model is called.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
SCRIPT="$HERE/skill-quality.sh"
PASS=0; FAIL=0
ok() { PASS=$((PASS + 1)); }
bad() { echo "FAIL: $1"; FAIL=$((FAIL + 1)); }
check() { if eval "$2"; then ok; else bad "$1"; fi; }   # check <name> <condition>

T="$(mktemp -d "${TMPDIR:-/tmp}/skill-quality-test.XXXXXX")"
trap 'rm -rf "$T"' EXIT
R="$T/repo"
mkdir -p "$R/docs/reference" "$R/plugins/dx-core/evals/one" "$R/plugins/dx-core/evals/many/a" "$T/tmp"
add() { mkdir -p "$R/$(dirname "$1")"; echo "text" > "$R/$1"; }
for s in dx-req dx-dor dx-plan dx-step-all dx-pr dx-pr-review dx-prep dx-bug-fix dx-simple dx-simplify dx-init dx-new-thing; do
  add "plugins/dx-core/skills/$s/SKILL.md"
done
add plugins/dx-core/newdir/x.md
add plugins/dx-core/templates/agents/A.agent.md.template
add plugins/dx-hub/skills/dx-hub-init/SKILL.md
add plugins/dx-hub/README.md
add plugins/dx-aem/skills/aem-qa/SKILL.md
add plugins/dx-aem/templates/rules/r.md.template
add plugins/dx-automation/skills/auto-x/SKILL.md
add plugins/dx-core/evals/one/prompt.md
add plugins/dx-core/evals/one/README.md
add plugins/dx-core/evals/many/a/prompt.md
echo "KEEP LIST" > "$R/docs/reference/skill-audit-prompt.md"
echo ".ai/logs/" > "$R/.gitignore"
g() { git -C "$R" "$@"; }
g init -q; g config user.email t@example.com; g config user.name t; g config commit.gpgsign false
g add -A; g commit -qm one; BASE="$(g rev-parse HEAD)"

# Stub: records its arguments; the audit edits one file in scope and one outside it.
cat > "$T/claude" <<'STUB'
#!/usr/bin/env bash
echo "$*" >> "$STUB_LOG"
if [ "$1" = plugin ]; then
  while [ $# -gt 0 ]; do [ "$1" = --output-dir ] && out="$2"; shift; done
  err=null; [ "${STUB_MODE:-}" = nosandbox ] && err='"sandbox required"'
  echo "{\"aggregates\":{\"casesPassed\":0,\"casesTotal\":1,\"overallScore\":0.83},\"costUsd\":0.152,\"cases\":[{\"name\":\"c1\",\"aggregates\":{\"score\":0.83},\"arms\":{\"with\":[{\"error\":$err}]}}]}" > "$out/aggregate-result.json"
  exit 1
fi
in="$(cat)"
f="$(printf '%s\n' "$in" | sed -n 's/^- \(plugins\/.*\)/\1/p' | head -1)"
if [ "${STUB_MODE:-}" = slow ]; then echo $$ > "$STUB_LOG.pid"; sleep 30; fi
case "${STUB_MODE:-}:$f" in
  fail:plugins/dx-hub/*) echo '{"is_error":true,"result":"limit","total_cost_usd":0.5}'; exit 1 ;;
esac
echo edited >> "$f"; echo stray >> .gitignore
echo '{"is_error":false,"result":"REPORT BODY","total_cost_usd":1.234}'
STUB
chmod +x "$T/claude"
export STUB_LOG="$T/log" DX_QUALITY_ROOT="$R" DX_CLAUDE_BIN="$T/claude" TMPDIR="$T/tmp"
unset ANTHROPIC_API_KEY
run() { OUTPUT="$(bash "$SCRIPT" "$@" 2>&1)"; RC=$?; }
clean() { [ -z "$(g status --porcelain)" ] && [ "$(g worktree list | wc -l)" -eq 1 ] && [ -z "$(ls "$T/tmp")" ]; }
: > "$STUB_LOG"

# No selection: shows the plan, never calls claude.
run
check "bare run exits 0" '[ $RC -eq 0 ]'
check "bare run calls nothing" '[ ! -s "$STUB_LOG" ]'
check "bare run says so" 'printf "%s" "$OUTPUT" | grep -q "Nothing was run"'
# Grouping. dx-prep and dx-simplify must not fall into the pr / simple groups, and an unknown
# skill or folder must still land somewhere.
lines() { printf '%s\n' "$OUTPUT" | awk -v g="$1" '$1 == g { print $2 }'; }
check "core-pr: 2" '[ "$(lines core-pr)" = 2 ]'
check "core-req: 2" '[ "$(lines core-req)" = 2 ]'
check "core-plan-step: 2" '[ "$(lines core-plan-step)" = 2 ]'
check "core-bug-agent: 2" '[ "$(lines core-bug-agent)" = 2 ]'
check "core-misc catches prep, simplify, new" '[ "$(lines core-misc)" = 3 ]'
check "core-shared catches a new folder" '[ "$(lines core-shared)" = 1 ]'
check "hub: README is not a prompt" '[ "$(lines hub)" = 1 ]'

# Usage errors.
for a in "--group nope" "--all --group hub" "--bogus" "--group" "--since nosuchref" "--all -j 0"; do
  # shellcheck disable=SC2086
  run $a; check "usage error: $a" '[ $RC -eq 2 ]'
done

# --since selects only what changed.
echo more >> "$R/plugins/dx-aem/skills/aem-qa/SKILL.md"; g commit -qam two
run --since "$BASE" --list
check "--since picks aem only" '[ "$(lines aem)" = 1 ] && [ -z "$(lines hub)" ]'
run --since HEAD; check "--since with no change" '[ $RC -eq 0 ] && printf "%s" "$OUTPUT" | grep -q "No plugin prompts changed"'

# Audit: report, scoped patch, clean repo, evals off by default.
O="$T/out1"; run --group hub,aem --out "$O"
check "audit exits 0" '[ $RC -eq 0 ]'
check "report saved" 'grep -q "REPORT BODY" "$O/hub/report.md" && [ -f "$O/aem/report.md" ]'
check "patch applies" 'g apply --check "$O/hub/proposed.patch"'
check "patch has only scoped files" '! grep -q gitignore "$O/hub/proposed.patch"'
check "stray edit reported" 'grep -q "out-of-scope edits dropped: .gitignore" "$O/summary.md"'
check "cost in summary" 'grep -q "1.23" "$O/summary.md"'
check "prompt has keep list and command first" '[ "$(head -1 "$O/hub/prompt.md")" = "/claude-api prompt-audit" ] && grep -q "KEEP LIST" "$O/hub/prompt.md"'
check "no Bash tool in the audit" 'grep -q -- "--tools Read,Glob,Grep,Edit,Skill,WebFetch " "$STUB_LOG"'
check "evals off by default" '! grep -q "plugin eval" "$STUB_LOG"'
check "repo and worktrees clean" clean

# One group fails: exit 1, the other is kept, --resume runs only the failed one.
O="$T/out2"; STUB_MODE=fail run --group hub,aem --out "$O"
check "failure exits 1" '[ $RC -eq 1 ]'
check "failure in summary" 'grep -q "| hub | \*\*failed\*\*" "$O/summary.md"'
check "failed group has no report" '[ ! -f "$O/hub/report.md" ] && [ -f "$O/aem/report.md" ]'
: > "$STUB_LOG"; run --group hub,aem --resume "$O"
check "resume finishes" '[ $RC -eq 0 ] && [ -f "$O/hub/report.md" ]'
check "resume runs one group" '[ "$(wc -l < "$STUB_LOG")" -eq 1 ]'

# Evals only: both suite shapes, a low score is a result.
: > "$STUB_LOG"; O="$T/out3"; run --group core-req --evals-only --out "$O"
check "low score still exits 0" '[ $RC -eq 0 ]'
check "single-case suite" 'grep -q "plugin eval plugins/dx-core --case one " "$STUB_LOG"'
check "folder-of-cases suite" 'grep -q "plugin eval plugins --eval-dir dx-core/evals/many " "$STUB_LOG"'
check "no audit" '! grep -q -- "-p --output-format" "$STUB_LOG"'
check "score in summary" 'grep -q "score 0.83; below 1: c1 | 0.15 |" "$O/summary.md"'
# Runs that never started must not look like a score.
O="$T/out4"; STUB_MODE=nosandbox run --group core-req --evals-only --out "$O"
check "errored runs fail the suite" '[ $RC -eq 1 ] && grep -q "\*\*failed\*\*" "$O/summary.md"'
check "error is shown" 'printf "%s" "$OUTPUT" | grep -q "sandbox required"'
run --group hub --evals-only --out "$T/out5"
check "plugin without suites" '[ $RC -eq 0 ] && printf "%s" "$OUTPUT" | grep -q "No eval suites"'

# Interrupt: stops claude and removes the worktrees.
rm -f "$STUB_LOG.pid"
STUB_MODE=slow bash "$SCRIPT" --group hub --out "$T/out6" >/dev/null 2>&1 & pid=$!
n=0; while [ ! -s "$STUB_LOG.pid" ] && [ $n -lt 100 ]; do sleep 0.1; n=$((n + 1)); done
kill -TERM $pid; wait $pid 2>/dev/null; rc=$?
check "interrupt exit code" '[ $rc -eq 143 ]'
n=0; while kill -0 "$(cat "$STUB_LOG.pid")" 2>/dev/null && [ $n -lt 50 ]; do sleep 0.1; n=$((n + 1)); done
check "interrupt stops claude" '! kill -0 "$(cat "$STUB_LOG.pid")" 2>/dev/null'
check "interrupt cleans up" clean

echo "skill-quality: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
