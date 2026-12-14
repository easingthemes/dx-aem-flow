#!/usr/bin/env bash
# Hermetic tests for data/lib/plan-state.sh. No network, no git.
set -uo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
PS="$HERE/../plan-state.sh"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

PASSED=0 FAIL=0
check() { # name expected actual
  if [ "$2" = "$3" ]; then PASSED=$((PASSED + 1)); else FAIL=$((FAIL + 1)); printf 'FAIL %s\n  expected: %s\n  actual:   %s\n' "$1" "$2" "$3"; fi
}
val() { printf '%s\n' "$1" | sed -n "s/^$2=//p"; }

plan() { # dir verified(true|false|none) status...
  local d="$TMP/$1" v="$2"; shift 2
  mkdir -p "$d"
  {
    if [ "$v" != none ]; then
      printf -- '---\nprovenance:\n  agent: dx-plan\n  model: opus\n  confidence: medium\n  verified: %s\n---\n' "$v"
    fi
    printf '# Implementation Plan\n\n'
    local n=1
    for s in "$@"; do
      printf '### Step %s: Title %s\n**Status:** %s\n\n**What:** x\n\n' "$n" "$n" "$s"
      n=$((n + 1))
    done
  } > "$d/implement.md"
  printf '%s' "$d"
}

# --- the consumer report: committed and pushed, every step left pending ---
d=$(plan pending false pending pending pending pending pending pending)
out=$(bash "$PS" "$d" --require-ready); rc=$?
check "all pending: exit 3" 3 "$rc"
check "all pending: total" 6 "$(val "$out" steps_total)"
check "all pending: done" 0 "$(val "$out" steps_done)"
check "all pending: open ids" "1 2 3 4 5 6" "$(val "$out" open)"
check "all pending: not ready" no "$(val "$out" pr_ready)"
check "all pending: reason names steps and verify" yes \
  "$(val "$out" reason | grep -q 'Step 1 2 3 4 5 6' && val "$out" reason | grep -q 'verified: false' && echo yes)"
out=$(bash "$PS" "$d"); rc=$?
check "plain mode never fails on state" 0 "$rc"

# --- all done but never verified ---
d=$(plan unverified false done done done)
out=$(bash "$PS" "$d" --require-ready); rc=$?
check "unverified: exit 3" 3 "$rc"
check "unverified: verified false" false "$(val "$out" verified)"
check "unverified: reason is verify only" "implement.md provenance verified: false (run /dx-step-verify)" "$(val "$out" reason)"

# --- mark verified, then ready ---
out=$(bash "$PS" "$d" --mark-verified); rc=$?
check "mark: exit 0" 0 "$rc"
check "mark: verified true" true "$(val "$out" verified)"
check "mark: frontmatter rewritten" 1 "$(grep -c '^  verified: true$' "$d/implement.md")"
check "mark: other provenance kept" 1 "$(grep -c '^  agent: dx-plan$' "$d/implement.md")"
out=$(bash "$PS" "$d" --require-ready); rc=$?
check "ready: exit 0" 0 "$rc"
check "ready: pr_ready" yes "$(val "$out" pr_ready)"
check "ready: reason empty" "" "$(val "$out" reason)"

# --- mark only touches the leading frontmatter ---
d=$(plan body true done)
printf '```yaml\n  verified: false\n```\n' >> "$d/implement.md"
bash "$PS" "$d" --mark-verified >/dev/null
check "mark: body sample untouched" 1 "$(grep -c '^  verified: false$' "$d/implement.md")"
check "body sample does not read as verified" yes "$(val "$(bash "$PS" "$d")" pr_ready)"

# --- pre-migration file (no provenance) never gates on verify ---
d=$(plan premig none done done)
out=$(bash "$PS" "$d" --require-ready); rc=$?
check "no provenance: verified none" none "$(val "$out" verified)"
check "no provenance: ready" 0 "$rc"
bash "$PS" "$d" --mark-verified >/dev/null
check "no provenance: mark adds nothing" 0 "$(grep -c 'verified' "$d/implement.md")"

# --- mixed statuses, R-steps, in_progress spelling, missing status ---
d="$TMP/mixed"; mkdir -p "$d"
cat > "$d/implement.md" <<'EOF'
---
provenance:
  verified: true
---
### Step 1: A
**Status:** done
### Step 2: B
**Status:** in_progress
### Step 3: C
**Status:** Done
### Step R1: Corrective
**Status:** blocked
### Step 4: No status line
EOF
out=$(bash "$PS" "$d" --require-ready); rc=$?
check "mixed: exit 3" 3 "$rc"
check "mixed: total" 5 "$(val "$out" steps_total)"
check "mixed: done (case-insensitive)" 2 "$(val "$out" steps_done)"
check "mixed: open ids" "2 R1 4" "$(val "$out" open)"

# --- no steps ---
d="$TMP/empty"; mkdir -p "$d"; printf '# Plan\n' > "$d/implement.md"
out=$(bash "$PS" "$d" --require-ready); rc=$?
check "no steps: exit 3" 3 "$rc"
check "no steps: reason" "implement.md has no steps" "$(val "$out" reason)"

# --- usage errors ---
bash "$PS" "$TMP/missing" >/dev/null 2>&1; check "missing implement.md: exit 1" 1 "$?"
bash "$PS" >/dev/null 2>&1; check "no args: exit 1" 1 "$?"
bash "$PS" "$d" --bogus >/dev/null 2>&1; check "bad flag: exit 1" 1 "$?"

echo "plan-state: $PASSED passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
