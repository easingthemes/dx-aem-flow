#!/usr/bin/env bash
# plan-state.sh — the PR-readiness facts of implement.md, read from the file
# instead of from a skill's memory or from dev-all-progress.md.
#
# A model can write "6/6 steps done" to a run result while implement.md still
# says pending, or skip flipping the provenance `verified:` flag that /dx-pr
# hard-gates on. Orchestrators call this before they record a run as done.
#
# Usage:
#   plan-state.sh <spec-dir>                   print the state (KEY=VALUE lines), exit 0
#   plan-state.sh <spec-dir> --require-ready   same, then exit 3 unless pr_ready=yes
#   plan-state.sh <spec-dir> --mark-verified   set provenance verified: true (only
#                                              inside the leading frontmatter), then print
#
# Output:
#   steps_total=<n>       ### Step <id>: headings
#   steps_done=<n>        steps whose **Status:** is done
#   steps_open=<n>        every other step (pending, in-progress, blocked, failed, no status)
#   open=<ids>            space-separated ids of the open steps
#   verified=<v>          true | false | none (no provenance block — pre-migration, never gates)
#   pr_ready=<yes|no>     all steps done, at least one step, and verified is not false
#   reason=<text>         why not ready (empty when ready)
#
# Exit: 0 ok · 1 usage / implement.md missing · 3 --require-ready and not ready

set -uo pipefail

SPEC_DIR="${1:-}"
MODE="${2:-}"
if [ -z "$SPEC_DIR" ] || { [ -n "$MODE" ] && [ "$MODE" != "--require-ready" ] && [ "$MODE" != "--mark-verified" ]; }; then
  echo "usage: plan-state.sh <spec-dir> [--require-ready|--mark-verified]" >&2
  exit 1
fi
IMPL="$SPEC_DIR/implement.md"
[ -f "$IMPL" ] || { echo "ERROR: implement.md not found in $SPEC_DIR" >&2; exit 1; }

# verified: lives in the frontmatter that opens the file (line 1 is ---).
# A "verified:" anywhere else (a code sample in the plan body) is not it.
read_verified() {
  awk '
    NR == 1 { if ($0 !~ /^---[[:space:]]*$/) { print "none"; exit } ; fm = 1; next }
    fm && /^---[[:space:]]*$/ { exit }
    fm && /^[[:space:]]+verified:[[:space:]]*/ {
      v = $0; sub(/^[[:space:]]+verified:[[:space:]]*/, "", v); sub(/[[:space:]#].*$/, "", v)
      print (v == "true" ? "true" : "false"); found = 1; exit
    }
    END { if (!found && fm) print "none" }
  ' "$IMPL" | head -1
}

if [ "$MODE" = "--mark-verified" ]; then
  tmp="$IMPL.tmp.$$"
  awk '
    NR == 1 && /^---[[:space:]]*$/ { fm = 1; print; next }
    fm && /^---[[:space:]]*$/ { fm = 0; print; next }
    fm && /^[[:space:]]+verified:[[:space:]]*false/ { sub(/verified:[[:space:]]*false/, "verified: true") }
    { print }
  ' "$IMPL" > "$tmp" && mv "$tmp" "$IMPL" || { rm -f "$tmp"; echo "ERROR: could not update $IMPL" >&2; exit 1; }
fi

TOTAL=0 DONE=0 OPEN_IDS="" CUR="" CUR_STATUS=""
flush() {
  [ -n "$CUR" ] || return 0
  if [ "$CUR_STATUS" = "done" ]; then DONE=$((DONE + 1)); else OPEN_IDS="$OPEN_IDS $CUR"; fi
}
while IFS= read -r line || [ -n "$line" ]; do
  if [[ "$line" =~ ^###[[:space:]]+Step[[:space:]]+([^:]+): ]]; then
    flush
    CUR="${BASH_REMATCH[1]}" CUR_STATUS="" TOTAL=$((TOTAL + 1))
  elif [ -n "$CUR" ] && [ -z "$CUR_STATUS" ] && [[ "$line" =~ \*\*Status:\*\*[[:space:]]*([A-Za-z_-]+) ]]; then
    CUR_STATUS=$(printf '%s' "${BASH_REMATCH[1]}" | tr '[:upper:]' '[:lower:]')
  fi
done < "$IMPL"
flush
OPEN_IDS="${OPEN_IDS# }"
OPEN=$((TOTAL - DONE))
VERIFIED=$(read_verified)

REASON=""
if [ "$TOTAL" -eq 0 ]; then
  REASON="implement.md has no steps"
elif [ "$OPEN" -gt 0 ]; then
  REASON="$OPEN of $TOTAL steps not done in implement.md (Step $OPEN_IDS)"
fi
if [ "$VERIFIED" = "false" ]; then
  REASON="${REASON:+$REASON; }implement.md provenance verified: false (run /dx-step-verify)"
fi
READY=no; [ -z "$REASON" ] && READY=yes

printf 'steps_total=%s\nsteps_done=%s\nsteps_open=%s\nopen=%s\nverified=%s\npr_ready=%s\nreason=%s\n' \
  "$TOTAL" "$DONE" "$OPEN" "$OPEN_IDS" "$VERIFIED" "$READY" "$REASON"

[ "$MODE" = "--require-ready" ] && [ "$READY" != yes ] && exit 3
exit 0
