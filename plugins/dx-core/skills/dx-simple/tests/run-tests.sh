#!/usr/bin/env bash
# Smoke tests for dx-simple helper scripts. Run from repo root.
# Each test prints PASS/FAIL and the script exits non-zero on any failure.
#
# NOTE: -e is intentionally omitted — the run()/expect_exit() helpers capture
# exit codes; with -e a failing test would abort the runner instead of being
# counted as a FAIL.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FIXTURES="$SCRIPT_DIR/fixtures"
SCRIPTS="$SCRIPT_DIR/../scripts"
TMP=$(mktemp -d)
trap "rm -rf $TMP" EXIT

PASSED=0
FAIL=0

run() {
  local name="$1"; shift
  if "$@" >"$TMP/out" 2>"$TMP/err"; then
    echo "PASS: $name"
    PASSED=$((PASSED+1))
  else
    echo "FAIL: $name"
    echo "  stdout: $(cat $TMP/out)"
    echo "  stderr: $(cat $TMP/err)"
    FAIL=$((FAIL+1))
  fi
}

expect_exit() {
  local name="$1" expected="$2"; shift 2
  "$@" >"$TMP/out" 2>"$TMP/err"
  local actual=$?
  if [[ "$actual" == "$expected" ]]; then
    echo "PASS: $name (exit=$actual)"
    PASSED=$((PASSED+1))
  else
    echo "FAIL: $name (expected exit=$expected, got=$actual)"
    echo "  stderr: $(cat $TMP/err)"
    FAIL=$((FAIL+1))
  fi
}

# ===== parse-simple-block tests =====
run "parse: valid block exits 0" \
  "$SCRIPTS/parse-simple-block.sh" "$FIXTURES/raw-story-valid.md" "$TMP/parsed.yaml"

run "parse: yaml contains page-url" \
  bash -c "grep -q '^page-url:' $TMP/parsed.yaml"

expect_exit "parse: missing block exits 2" 2 \
  "$SCRIPTS/parse-simple-block.sh" "$FIXTURES/raw-story-missing-block.md" "$TMP/missing.yaml"

expect_exit "parse: missing file exits 2" 2 \
  "$SCRIPTS/parse-simple-block.sh" "/nonexistent/file.md" "$TMP/missing.yaml"

# page-url is the only strictly required field. Other fields can be inferred
# from story prose by the LLM phases.
cat > "$TMP/raw-no-page-url.md" <<'EOF'
---
ticket: 9999996
---

```simple
element: heading-text="Get started today"
what: "anything"
brand: site
```
EOF
expect_exit "parse: missing page-url exits 3" 3 \
  "$SCRIPTS/parse-simple-block.sh" "$TMP/raw-no-page-url.md" "$TMP/no-page-url.yaml"

# A block with ONLY page-url should parse cleanly — everything else is optional.
cat > "$TMP/raw-page-only.md" <<'EOF'
---
ticket: 9999997
---

```simple
page-url: https://qa-author.example.com/editor.html/content/site/en/home.html
```
EOF
run "parse: only page-url is enough (everything else inferred)" \
  "$SCRIPTS/parse-simple-block.sh" "$TMP/raw-page-only.md" "$TMP/page-only.yaml"

# change-type is no longer a field the parser cares about — beta stories
# that still set it must parse cleanly, and the value is ignored downstream.
cat > "$TMP/raw-beta-type.md" <<'EOF'
---
ticket: 9999995
---

```simple
page-url: https://qa-author.example.com/editor.html/content/site/en/home.html
element: heading-text="Get started today"
change-type: aria-label
what: "trap focus inside modal until Escape"
brand: site
EOF
echo '```' >> "$TMP/raw-beta-type.md"
run "parse: beta change-type field tolerated and ignored" \
  "$SCRIPTS/parse-simple-block.sh" "$TMP/raw-beta-type.md" "$TMP/beta-type.yaml"

# Hex-color fixture: parse must succeed AND output must retain literal `#FF0000`
# (proves inline `#` inside a quoted value is preserved — C1 fix).
run "parse: hex color in what preserved" \
  bash -c "$SCRIPTS/parse-simple-block.sh $FIXTURES/raw-story-hex-color.md $TMP/hex.yaml && grep -q '#FF0000' $TMP/hex.yaml"

# CRLF fixture: parser must succeed on Windows-style line endings.
run "parse: CRLF line endings work" \
  "$SCRIPTS/parse-simple-block.sh" "$FIXTURES/raw-story-crlf.md" "$TMP/crlf.yaml"

run "parse: platform+brand+scope block exits 0" \
  "$SCRIPTS/parse-simple-block.sh" "$FIXTURES/raw-story-platform.md" "$TMP/plat.yaml"

run "parse: yaml preserves platform" \
  bash -c "grep -q '^platform: beta' $TMP/plat.yaml"

run "parse: yaml preserves scope" \
  bash -c "grep -q '^scope: fe' $TMP/plat.yaml"

# Heredoc fixture (the inline-printf form is fragile: backticks in a `bash -c`
# single-quoted string get command-substituted by the outer shell). Same
# assertion — a duplicate platform field must exit 3.
cat > "$TMP/dup.md" <<'EOF'
```simple
page-url: http://x
platform: a
platform: b
```
EOF
expect_exit "parse: duplicate platform exits 3" 3 \
  "$SCRIPTS/parse-simple-block.sh" "$TMP/dup.md" "$TMP/dup.yaml"

# ===== scope-check tests =====
run "scope: mixed plan passes (1 code, 1 auth)" \
  "$SCRIPTS/scope-check.sh" "$FIXTURES/work-plan-mixed.json"

# Generate an oversize fixture in-place
python3 -c "
import json
data = {'authoring': [], 'code': [{'file': f'f{i}.html', 'match-context': 'x'} for i in range(6)]}
print(json.dumps(data))
" > "$TMP/over.json"

expect_exit "scope: 6 files exits 4" 4 \
  "$SCRIPTS/scope-check.sh" "$TMP/over.json"

# ===== update-progress tests =====
TMPSPEC="$TMP/9999999-test"
run "progress: first append creates file" \
  "$SCRIPTS/update-progress.sh" "$TMPSPEC" "Phase 1" "pending"

run "progress: file exists with header" \
  bash -c "test -f $TMPSPEC/simple-progress.md && grep -q '#9999999' $TMPSPEC/simple-progress.md"

run "progress: second call updates same row" \
  "$SCRIPTS/update-progress.sh" "$TMPSPEC" "Phase 1" "done" "ok"

run "progress: row reflects 'done' status" \
  bash -c "grep -q '| Phase 1 | done' $TMPSPEC/simple-progress.md"

run "progress: third call appends new row" \
  "$SCRIPTS/update-progress.sh" "$TMPSPEC" "Phase 2" "in_progress"

run "progress: file now has 2 phase rows" \
  bash -c "test \$(grep -cE '^\| Phase [0-9]+ \|' $TMPSPEC/simple-progress.md) -eq 2"

# Concurrent writers must not lose rows. rules/task-progress.md has subagents and
# forked skills writing the SAME progress file, so this is an expected case, not a
# hypothetical. Before the lock, 25 parallel writers left ~18-22 rows and a shredded
# header; the earlier flock-based attempt was a no-op on stock macOS, which has no
# flock(1) — hence the mkdir mutex. 25 writers, each a distinct phase, all present:
TMPCONC="$TMP/8888888-conc"
mkdir -p "$TMPCONC"
run "progress: 25 concurrent writers keep every row" bash -c '
  errs="'"$TMP"'/conc-writers.err"
  for i in $(seq 1 25); do
    "'"$SCRIPTS"'/update-progress.sh" "'"$TMPCONC"'" "Phase $i" done "n$i" >/dev/null 2>>"$errs" &
  done
  wait
  f="'"$TMPCONC"'/simple-progress.md"
  rows=$(grep -cE "^\| Phase [0-9]+ \| done \|" "$f")
  hdr=$(grep -cE "^\| Phase \| Status \| Note \|" "$f")
  torn=$(grep -vcE "^(\||#|$)" "$f")
  [ "$rows" = 25 ] && [ "$hdr" = 1 ] && [ "$torn" = 0 ] && exit 0
  # Evidence for a CI-only failure (seen on ubuntu-26.04 only): counts, the file,
  # what the writers said, and which mkdir/mv/find answered.
  echo "rows=$rows hdr=$hdr torn=$torn"; cat "$f"
  grep -v "^OK:" "$errs" | sort | uniq -c
  for t in mkdir mv find; do $t --version 2>&1 | head -1; done
  exit 1
'
rm -f "$TMP/conc-writers.err"

# Same race with a mkdir that "succeeds" on an existing dir, as uutils mkdir 0.10
# did on ubuntu-26.04 (TODO-267). The lock must not rest on mkdir's exit code.
FAKEBIN="$TMP/fake-mkdir-bin"; mkdir -p "$FAKEBIN"
printf '#!/usr/bin/env bash\nexec "%s" -p "$@"\n' "$(command -v mkdir)" > "$FAKEBIN/mkdir"; chmod +x "$FAKEBIN/mkdir"
TMPCONC2="$TMP/8888889-conc"; mkdir -p "$TMPCONC2"
run "progress: 25 writers keep every row even if mkdir never fails" bash -c '
  for i in $(seq 1 25); do
    PATH="'"$FAKEBIN"':$PATH" "'"$SCRIPTS"'/update-progress.sh" "'"$TMPCONC2"'" "Phase $i" done "n$i" >/dev/null 2>&1 &
  done
  wait
  rows=$(grep -cE "^\| Phase [0-9]+ \| done \|" "'"$TMPCONC2"'/simple-progress.md")
  [ "$rows" = 25 ] || { echo "rows=$rows"; exit 1; }
'

run "progress: concurrent run leaves no lock or temp files behind" \
  bash -c "test \$(ls -a $TMPCONC | grep -vE '^\.\.?$|^simple-progress\.md$' | wc -l) -eq 0"

# A lock left behind by a killed writer must not wedge later writers: it ages past
# the staleness window and gets reclaimed. Deterministic via a back-dated mtime.
# "Not waited out" is measured in lock waits, not seconds: the writer sleeps once
# per failed attempt and gives up after 200 (printing "lock wait timed out"), so
# a reclaim takes one or two waits and waiting it out takes 200. A wall-clock
# bound failed here under heavy load while the behaviour was right. A `sleep`
# shim on PATH counts the waits.
TMPSTALE="$TMP/7777777-stale"
mkdir -p "$TMPSTALE/simple-progress.md.lock" "$TMP/sleep-shim"
echo 99999 > "$TMPSTALE/simple-progress.md.lock/owner"
printf '#!/bin/sh\necho wait >> "%s"\nexec "%s" "$@"\n' "$TMP/sleep-calls" "$(command -v sleep)" > "$TMP/sleep-shim/sleep"
chmod +x "$TMP/sleep-shim/sleep"
: > "$TMP/sleep-calls"
if touch -t "$(date -v-5M +%Y%m%d%H%M 2>/dev/null || date -d '5 minutes ago' +%Y%m%d%H%M)" "$TMPSTALE/simple-progress.md.lock" 2>/dev/null; then
  run "progress: stale lock is reclaimed, not waited out" bash -c '
    PATH="'"$TMP"'/sleep-shim:$PATH" "'"$SCRIPTS"'/update-progress.sh" "'"$TMPSTALE"'" "Phase 1" done >/dev/null 2>"'"$TMP"'/stale.err"
    waits=$(wc -l < "'"$TMP"'/sleep-calls")
    grep -qE "^\| Phase 1 \| done \|" "'"$TMPSTALE"'/simple-progress.md" &&
      [ ! -e "'"$TMPSTALE"'/simple-progress.md.lock" ] &&
      ! grep -q "lock wait timed out" "'"$TMP"'/stale.err" &&
      [ "$waits" -le 2 ]
  '
else
  echo "SKIP: progress: stale lock reclaim (no back-dating touch available)"
fi

# Releasing the lock by path alone is a live bug, not a style point: if our hold
# outlives the staleness window another writer reclaims the path, and an
# unconditional rmdir then deletes a lock we no longer own. Structural check —
# the behavioural one would need a >60s hold.
run "progress: lock release is gated on the owner stamp" bash -c '
  s="'"$SCRIPTS"'/../../../shared/update-progress.sh"
  test -f "$s" &&
  [ "$(grep -c "LOCK/owner" "$s")" -ge 2 ] &&
  ! grep -q "rmdir \"\$LOCK\"" "$s"
'


# ===== scope-check + progress edge cases =====

# C3: malformed JSON exits 4 (was 5)
echo 'not json' > "$TMP/bad.json"
expect_exit "scope: invalid JSON exits 4" 4 \
  "$SCRIPTS/scope-check.sh" "$TMP/bad.json"

# C3: empty {} object exits 0 (treats missing keys as empty arrays)
echo '{}' > "$TMP/empty.json"
run "scope: empty object passes (defaults to empty arrays)" \
  "$SCRIPTS/scope-check.sh" "$TMP/empty.json"

# C3: missing .code key still works
echo '{"authoring":[]}' > "$TMP/noCode.json"
run "scope: missing .code key defaults to empty" \
  "$SCRIPTS/scope-check.sh" "$TMP/noCode.json"

# C1: phase name with regex metachars is matched literally. The row must not
# only stay unique — the STATUS must actually flip. The old sed-based matcher
# was green on the uniqueness check while silently failing to update the row.
TMPSPEC2="$TMP/8888888-edge"
run "progress: phase 'Phase(A.1)' creates row" \
  "$SCRIPTS/update-progress.sh" "$TMPSPEC2" "Phase(A.1)" "pending"
run "progress: same phase updates same row (no duplicate)" \
  "$SCRIPTS/update-progress.sh" "$TMPSPEC2" "Phase(A.1)" "done"
run "progress: file has exactly 1 row for 'Phase(A.1)'" \
  bash -c "test \$(grep -cF '| Phase(A.1) |' $TMPSPEC2/simple-progress.md) -eq 1"
run "progress: 'Phase(A.1)' row actually flipped to done" \
  bash -c "grep -qF '| Phase(A.1) | done |' $TMPSPEC2/simple-progress.md"

# C1b: a pipe in the PHASE name must not destroy the row or split the table.
run "progress: phase 'Build|Deploy' creates row" \
  "$SCRIPTS/update-progress.sh" "$TMPSPEC2" "Build|Deploy" "in_progress"
run "progress: phase 'Build|Deploy' updates in place" \
  "$SCRIPTS/update-progress.sh" "$TMPSPEC2" "Build|Deploy" "done" "ok"
run "progress: 'Build|Deploy' is one row, status done" \
  bash -c "test \$(grep -c 'Build' $TMPSPEC2/simple-progress.md) -eq 1 && grep -q 'Deploy | done | ok |' $TMPSPEC2/simple-progress.md"
# A literal '|' in a value would add a markdown column. Every table line must
# split into exactly 5 awk fields: "" | c1 | c2 | c3 | "".
run "progress: every table row has exactly 4 columns (step, status, note, updated)" \
  bash -c "awk -F'|' '/^\\|/ && NF != 6 { bad = 1 } END { exit bad + 0 }' $TMPSPEC2/simple-progress.md"

# The Updated column holds the time the row was last written.
TMPSPEC_T="$TMP/5555555-time"
DX_PROGRESS_NOW="2026-01-02T03:04:05Z" "$SCRIPTS/update-progress.sh" "$TMPSPEC_T" "Fetch" "in_progress" 2>/dev/null
run "progress: row carries the Updated time" \
  bash -c "grep -qF '| Fetch | in_progress | — | 2026-01-02T03:04:05Z |' $TMPSPEC_T/simple-progress.md"

# A file started before the Updated column existed keeps three columns.
TMPSPEC_L="$TMP/4444444-legacy"
mkdir -p "$TMPSPEC_L"
printf '# /dx-simple Progress — #4444444\n\n| Phase | Status | Note |\n|---|---|---|\n| Fetch | done | ok |\n' > "$TMPSPEC_L/simple-progress.md"
"$SCRIPTS/update-progress.sh" "$TMPSPEC_L" "Apply" "in_progress" 2>/dev/null
run "progress: legacy 3-column file stays 3 columns" \
  bash -c "awk -F'|' '/^\\|/ && NF != 5 { bad = 1 } END { exit bad + 0 }' $TMPSPEC_L/simple-progress.md && grep -qF '| Apply | in_progress | — |' $TMPSPEC_L/simple-progress.md"

# C2: note with pipe and hash is sanitized, doesn't break table — and the note
# must be stored verbatim, with no sed replacement escapes leaking into it.
TMPSPEC3="$TMP/7777777-special"
run "progress: note with pipe and hash chars" \
  "$SCRIPTS/update-progress.sh" "$TMPSPEC3" "Phase 1" "done" "color #FF0000 | reverted"
run "progress: file has clean row (no sed error, no extra | columns)" \
  bash -c "grep -q '| Phase 1 | done |' $TMPSPEC3/simple-progress.md"
run "progress: note kept verbatim, no backslash escapes leaked" \
  bash -c "grep -qF 'color #FF0000' $TMPSPEC3/simple-progress.md && ! grep -qF '\\#' $TMPSPEC3/simple-progress.md"

# C2b: '&' in a note is a sed replacement metachar — it must not be escaped
# into the file, and the appended value must equal the updated value.
run "progress: note with ampersand on first write (append path)" \
  "$SCRIPTS/update-progress.sh" "$TMPSPEC3" "Phase Amp" "done" "A & B"
run "progress: ampersand note stored verbatim on append" \
  bash -c "grep -qF '| Phase Amp | done | A & B |' $TMPSPEC3/simple-progress.md"
run "progress: same note on update path (in-place)" \
  "$SCRIPTS/update-progress.sh" "$TMPSPEC3" "Phase Amp" "failed" "A & B"
run "progress: append and update produce the same note" \
  bash -c "grep -qF '| Phase Amp | failed | A & B |' $TMPSPEC3/simple-progress.md"

# ===== rollback-authoring + aem-revert tests (offline — no actual HTTP) =====
expect_exit "rollback: missing file exits 5" 5 \
  "$SCRIPTS/rollback-authoring.sh" "/nonexistent/diff.json"

# aem-revert.js without env vars must exit 2 immediately (fail-fast on missing creds)
expect_exit "aem-revert: missing env exits 2" 2 \
  bash -c "unset AEM_QA_URL AEM_QA_USER AEM_QA_PASSWORD; node \"$(cd $SCRIPTS/.. && pwd)/../../data/lib/aem-revert.js\" $FIXTURES/authoring-diff-sample.json"

# ===== visual-diff tests =====
run "visual-diff: identical files = 100% overall" \
  bash -c "$SCRIPTS/visual-diff.sh $FIXTURES/before-blue.png $FIXTURES/before-blue.png | grep -q '\"overall\": 100'"

run "visual-diff: all-different (blue vs red) = 0% overall" \
  bash -c "$SCRIPTS/visual-diff.sh $FIXTURES/before-blue.png $FIXTURES/before-red.png | grep -q '\"overall\": 0'"

run "visual-diff: bbox region reports region-diff" \
  bash -c "$SCRIPTS/visual-diff.sh $FIXTURES/before-blue.png $FIXTURES/before-red.png 0,0,32,32 | grep -q 'region-diff'"

# ===== visual-diff filter reversal tests (G5/G6 correctness) =====
# Generate identical Sub-filtered PNGs at test time, then diff
run "visual-diff: Sub-filtered PNG vs itself = 100%" \
  bash -c "$SCRIPTS/visual-diff.sh $FIXTURES/sub-filtered.png $FIXTURES/sub-filtered.png | grep -q '\"overall\": 100'"

# Verify the parsed pixel data is correct by ensuring px-total matches expectation (8*8=64)
run "visual-diff: Sub-filtered PNG reports correct px-total" \
  bash -c "$SCRIPTS/visual-diff.sh $FIXTURES/sub-filtered.png $FIXTURES/sub-filtered.png | grep -q '\"px-total\": 64'"

# ===== preflight tests =====
# Create temp project with minimal config (a build command is the only
# required key — the dx-simple block itself is now optional).
TMPPROJ="$TMP/proj1"
mkdir -p "$TMPPROJ/.ai/lib"
touch "$TMPPROJ/.ai/lib/dx-common.sh"
cat > "$TMPPROJ/.ai/config.yaml" <<EOF
build:
  compile: "mvn compile"
EOF

# Preflight requires CLAUDE_PLUGIN_ROOT to point at a real plugin tree
# containing dx-simple. tests/ → dx-simple → skills → dx-core (the plugin).
PLUGIN_ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"

run "preflight: minimal config passes (no dx-simple block needed)" \
  bash -c "cd $TMPPROJ && CLAUDE_PLUGIN_ROOT='$PLUGIN_ROOT' $SCRIPTS/preflight.sh"

# Pipeline mode without AEM vars
expect_exit "preflight: pipeline mode without AEM_QA_* exits 7" 7 \
  bash -c "cd $TMPPROJ && unset AEM_QA_URL AEM_QA_USER AEM_QA_PASSWORD; DX_PIPELINE_MODE=true CLAUDE_PLUGIN_ROOT='$PLUGIN_ROOT' $SCRIPTS/preflight.sh"

# CLAUDE_PLUGIN_ROOT missing -> exit 9 (new in this PR — fails fast before
# touching config so we know plugin loader is wired correctly).
expect_exit "preflight: unset CLAUDE_PLUGIN_ROOT exits 9" 9 \
  bash -c "cd $TMPPROJ && unset CLAUDE_PLUGIN_ROOT; $SCRIPTS/preflight.sh"

# CLAUDE_PLUGIN_ROOT pointing somewhere without the skill -> exit 9.
expect_exit "preflight: wrong CLAUDE_PLUGIN_ROOT exits 9" 9 \
  bash -c "cd $TMPPROJ && CLAUDE_PLUGIN_ROOT='/tmp' $SCRIPTS/preflight.sh"

# ===== classify-work tests (chained: parse → classify) =====
run "classify: parse first then classify (high confidence)" \
  bash -c "$SCRIPTS/parse-simple-block.sh $FIXTURES/raw-story-valid.md $TMP/parsed1.yaml && $SCRIPTS/classify-work.sh $TMP/parsed1.yaml $FIXTURES/dialog-map.json $FIXTURES/file-list.json $TMP/plan1.json && jq -e '.confidence.\"G3-classification\" == \"high\"' $TMP/plan1.json"

run "classify: authoring item has ariaLabel property" \
  bash -c "jq -e '.authoring[0].property == \"ariaLabel\"' $TMP/plan1.json"

run "classify: code list is empty (authoring wins)" \
  bash -c "jq -e '.code | length == 0' $TMP/plan1.json"

# ===== classify fixes verification =====
# Fix #1: ticket field populated from frontmatter
run "classify: ticket field populated (was empty bug)" \
  bash -c "$SCRIPTS/parse-simple-block.sh $FIXTURES/raw-story-valid.md $TMP/parsed2.yaml && $SCRIPTS/classify-work.sh $TMP/parsed2.yaml $FIXTURES/dialog-map.json $FIXTURES/file-list.json $TMP/plan2.json && jq -e '.ticket == \"9999999\"' $TMP/plan2.json"

# Fix #2: field-type comes from dialog (textfield in this case, but verifies the wire-through)
run "classify: field-type wired through from dialog" \
  bash -c "jq -e '.authoring[0][\"field-type\"] == \"textfield\"' $TMP/plan2.json"

# Fix #3: classify works without bc (proxy: install a poisoned `bc` shim that fails if invoked,
# then run classify-work.sh — success proves the script never calls bc)
mkdir -p "$TMP/nobc"
cat > "$TMP/nobc/bc" <<'EOF'
#!/bin/sh
echo "bc was invoked but should not have been" >&2
exit 1
EOF
chmod +x "$TMP/nobc/bc"
run "classify: still works without bc dependency" \
  bash -c "PATH=$TMP/nobc:\$PATH $SCRIPTS/classify-work.sh $TMP/parsed2.yaml $FIXTURES/dialog-map.json $FIXTURES/file-list.json $TMP/plan3.json"

# Fix #4: every keyword cluster maps to its own field-name regex (the lookup must also
# work on bash 3.2, the macOS /bin/bash, which has no associative arrays)
cat > "$TMP/dialog-clusters.json" <<'EOF'
{"jcr-path": "/content/x", "resource-type": "mysite/components/x",
 "fields": {"ariaLabel": "textfield", "bgToken": "select", "marginTop": "select", "bodyCopy": "textarea", "iconRef": "pathfield"},
 "values": {}}
EOF
while IFS='|' read -r what field; do
  sed "s/^what:.*/what: $what/" "$TMP/parsed2.yaml" > "$TMP/cluster.yaml"
  run "classify: '$what' picks $field" \
    bash -c "$SCRIPTS/classify-work.sh $TMP/cluster.yaml $TMP/dialog-clusters.json $FIXTURES/file-list.json $TMP/cluster.json && jq -e '.authoring[0].property == \"$field\"' $TMP/cluster.json"
done <<'EOF'
Add an accessibility name|ariaLabel
Use the dark background|bgToken
Increase the padding|marginTop
Swap the logo|iconRef
Fix the wording|bodyCopy
EOF

# ===== block-mvn-deploy hook tests =====
HOOK="$SCRIPT_DIR/../hooks/block-mvn-deploy.sh"

expect_exit "hook: blocks autoInstallPackage in pipeline mode" 2 \
  bash -c "echo '{\"input\":{\"command\":\"mvn clean install -PautoInstallPackage\"}}' | DX_PIPELINE_MODE=true $HOOK"

run "hook: allows mvn compile in pipeline mode" \
  bash -c "echo '{\"input\":{\"command\":\"mvn compile -pl core\"}}' | DX_PIPELINE_MODE=true $HOOK"

run "hook: allows autoInstallPackage when not in pipeline mode" \
  bash -c "echo '{\"input\":{\"command\":\"mvn clean install -PautoInstallPackage\"}}' | $HOOK"

# Regression for PR #147 review (medium): `mvn clean install -DskipTests`
# must NOT be blocked — it builds locally without deploying to AEM.
run "hook: allows 'mvn clean install -DskipTests' in pipeline mode" \
  bash -c "echo '{\"input\":{\"command\":\"mvn clean install -DskipTests\"}}' | DX_PIPELINE_MODE=true $HOOK"

run "hook: allows 'mvn clean install -pl core -am' in pipeline mode" \
  bash -c "echo '{\"input\":{\"command\":\"mvn clean install -pl core -am\"}}' | DX_PIPELINE_MODE=true $HOOK"

expect_exit "hook: blocks sling:install in pipeline mode" 2 \
  bash -c "echo '{\"input\":{\"command\":\"mvn sling:install -Dsling.url=http://localhost:4502\"}}' | DX_PIPELINE_MODE=true $HOOK"

# The payload Claude Code actually sends: the command is in tool_input.
expect_exit "hook: blocks autoInstallPackage (tool_input payload)" 2 \
  bash -c "echo '{\"tool_name\":\"Bash\",\"tool_input\":{\"command\":\"mvn clean install -PautoInstallPackage\"}}' | DX_PIPELINE_MODE=true $HOOK"

expect_exit "hook: blocks content-package:install (tool_input payload)" 2 \
  bash -c "echo '{\"tool_name\":\"Bash\",\"tool_input\":{\"command\":\"mvn content-package:install\"}}' | DX_PIPELINE_MODE=true $HOOK"

run "hook: allows mvn compile (tool_input payload)" \
  bash -c "echo '{\"tool_name\":\"Bash\",\"tool_input\":{\"command\":\"mvn compile -pl core\"}}' | DX_PIPELINE_MODE=true $HOOK"

run "hook: allows autoInstallPackage outside pipeline mode (tool_input payload)" \
  bash -c "echo '{\"tool_name\":\"Bash\",\"tool_input\":{\"command\":\"mvn clean install -PautoInstallPackage\"}}' | $HOOK"

# ===== scope-check line counter regression (PR #147 medium) =====
# A 2-file plan with multi-line replacements (15 + 20 = 35 lines) must be
# counted as 35 lines, not 2. Budget MAX_LINES=50 → still passes.
python3 -c "
import json
data = {
  'authoring': [],
  'code': [
    {'file': 'a.html', 'match-context': 'foo', 'replacement': '\n'.join(['x'] * 15)},
    {'file': 'b.html', 'match-context': 'bar', 'replacement': '\n'.join(['y'] * 20)}
  ]
}
print(json.dumps(data))
" > "$TMP/multiline.json"
run "scope: 2 files × 15+20 lines passes (35 ≤ 50)" \
  "$SCRIPTS/scope-check.sh" "$TMP/multiline.json"
run "scope: reports the actual 35 lines, not '2'" \
  bash -c "$SCRIPTS/scope-check.sh $TMP/multiline.json 2>&1 | grep -q 'lines=35'"

# A 2-file plan with 30 + 30 lines = 60 → must FAIL the 50-line budget
python3 -c "
import json
data = {
  'authoring': [],
  'code': [
    {'file': 'a.html', 'match-context': 'foo', 'replacement': '\n'.join(['x'] * 30)},
    {'file': 'b.html', 'match-context': 'bar', 'replacement': '\n'.join(['y'] * 30)}
  ]
}
print(json.dumps(data))
" > "$TMP/over-lines.json"
expect_exit "scope: 2 files × 30+30 lines exits 4 (60 > 50)" 4 \
  "$SCRIPTS/scope-check.sh" "$TMP/over-lines.json"

# ===== aem-revert URL safety regression (PR #147 high) =====
# A diff with a jcr-path containing "://" must be REJECTED (no HTTP attempt).
# We need fake AEM_QA_* env so the script reaches revertOne(); we expect
# it to print "INVALID jcr-path" and exit 1 (1+ failures).
cat > "$TMP/diff-bad-path.json" <<'EOF'
{
  "writes": [
    {"applied": true, "jcr-path": "https://attacker.example.com/foo", "property": "p", "before": "old"}
  ]
}
EOF
REVERTER="$(cd $SCRIPTS/.. && pwd)/../../data/lib/aem-revert.js"
expect_exit "aem-revert: rejects jcr-path with scheme (URL injection guard)" 1 \
  bash -c "AEM_QA_URL=http://localhost:4502 AEM_QA_USER=u AEM_QA_PASSWORD=p node $REVERTER $TMP/diff-bad-path.json"
run "aem-revert: prints INVALID for url-like jcr-path" \
  bash -c "AEM_QA_URL=http://localhost:4502 AEM_QA_USER=u AEM_QA_PASSWORD=p node $REVERTER $TMP/diff-bad-path.json 2>&1 | grep -q 'INVALID jcr-path'"

# ===== check-g4 tests =====
# Empty .code[] -> trivially pass (authoring-only run).
cat > "$TMP/g4-authoring-only.json" <<'EOF'
{ "code": [], "authoring": [{"jcr-path":"/x","property":"p","before":"a","after":"b","field-type":"textfield","confidence":0.92}] }
EOF
run "g4: empty code array passes" \
  "$SCRIPTS/check-g4.sh" "$TMP/g4-authoring-only.json"

# Deferred placeholder (what classify-work.sh emits) -> MUST fail with exit 4.
cat > "$TMP/g4-deferred.json" <<'EOF'
{
  "code": [
    {"file": "ui/style.css", "match-line": 0, "match-context": "", "replacement": "", "confidence": 0}
  ]
}
EOF
expect_exit "g4: deferred placeholder fails with exit 4" 4 \
  "$SCRIPTS/check-g4.sh" "$TMP/g4-deferred.json"
run "g4: deferred placeholder stderr mentions confidence" \
  bash -c "$SCRIPTS/check-g4.sh $TMP/g4-deferred.json 2>&1 | grep -q 'conf=0'"

# Below threshold (0.84 with min 0.85) -> fail.
cat > "$TMP/g4-below.json" <<'EOF'
{
  "code": [
    {"file": "ui/style.css", "match-line": 12, "match-context": "color: red", "replacement": "color: blue", "confidence": 0.84}
  ]
}
EOF
expect_exit "g4: below threshold fails with exit 4" 4 \
  "$SCRIPTS/check-g4.sh" "$TMP/g4-below.json"

# Above threshold with all fields populated -> pass.
cat > "$TMP/g4-pass.json" <<'EOF'
{
  "code": [
    {"file": "ui/style.css", "match-line": 12, "match-context": "color: red", "replacement": "color: blue", "confidence": 0.92},
    {"file": "ui/style.css", "match-line": 14, "match-context": "padding: 4px", "replacement": "padding: 8px", "confidence": 0.88}
  ]
}
EOF
run "g4: all items above threshold pass" \
  "$SCRIPTS/check-g4.sh" "$TMP/g4-pass.json"

# Confidence ok but match-context empty -> fail (agent didn't actually identify the match).
cat > "$TMP/g4-empty-ctx.json" <<'EOF'
{
  "code": [
    {"file": "ui/style.css", "match-line": 12, "match-context": "", "replacement": "color: blue", "confidence": 0.95}
  ]
}
EOF
expect_exit "g4: empty match-context fails even with high confidence" 4 \
  "$SCRIPTS/check-g4.sh" "$TMP/g4-empty-ctx.json"

# Invalid JSON -> exit 8.
echo "not json" > "$TMP/g4-bad.json"
expect_exit "g4: invalid JSON exits 8" 8 \
  "$SCRIPTS/check-g4.sh" "$TMP/g4-bad.json"

# Missing file -> exit 8.
expect_exit "g4: missing file exits 8" 8 \
  "$SCRIPTS/check-g4.sh" "/nonexistent/work-plan.json"

# Tunable threshold: 0.84 confidence passes when min=0.80.
run "g4: tunable threshold (0.80 min lets 0.84 through)" \
  "$SCRIPTS/check-g4.sh" "$TMP/g4-below.json" "0.80"

# ===== preflight: build-command fallback (only check the grep pattern) =====
# A minimal config with only build.command (no compile / compile-fast) must
# satisfy the build-command check. Preflight has other deps (CLAUDE_PLUGIN_ROOT,
# .ai/lib/dx-common.sh) so we test the grep in isolation.
cat > "$TMP/cfg-cmd-only.yaml" <<'EOF'
build:
  command: mvn clean install
EOF
run "preflight: build.command satisfies build-command check" \
  bash -c "grep -qE '^\s*(compile(-fast)?|command):' $TMP/cfg-cmd-only.yaml"

# Negative: a config with neither -> the grep must fail.
cat > "$TMP/cfg-neither.yaml" <<'EOF'
build:
  artifact: target/app.jar
EOF
expect_exit "preflight: missing all three build keys is detected" 1 \
  bash -c "grep -qE '^\s*(compile(-fast)?|command):' $TMP/cfg-neither.yaml"

# ===== resumable recovery (TODO #141) behavioral fixture =====
# The recovery harness seeds throwaway git repos + bare remotes, so it manages
# its own assertions and exit code. Run it here as one aggregate test.
run "recovery: resume-check + save-state behavioral fixture" \
  bash "$SCRIPT_DIR/../scripts/__tests__/resume-recovery.test.sh"

# ===== dx-common config readers =====
DXC="$SCRIPT_DIR/../../../data/lib/dx-common.sh"
CFG_MULTI="$FIXTURES/config-multi-platform.yaml"

run "yaml_block_val: project.role = frontend" \
  bash -c "export CONFIG_FILE='$CFG_MULTI'; source '$DXC' && [ \"\$(yaml_block_val project role)\" = 'frontend' ]"

run "yaml_block_val: project.platform = beta" \
  bash -c "export CONFIG_FILE='$CFG_MULTI'; source '$DXC' && [ \"\$(yaml_block_val project platform)\" = 'beta' ]"

run "repos_table: emits 5 rows" \
  bash -c "export CONFIG_FILE='$CFG_MULTI'; source '$DXC' && [ \"\$(repos_table | wc -l | xargs)\" = '5' ]"

# grep -P (PCRE) is unavailable on BSD grep (macOS); use a printf-built literal
# TAB pattern instead. Helper output format is unchanged.
run "repos_table: BetaBrandX row has brand=brandx" \
  bash -c "export CONFIG_FILE='$CFG_MULTI'; source '$DXC' && repos_table | grep -q \"\$(printf 'BetaBrandX\tfrontend\tbeta\tbrandx')\""

run "yaml_block_val: strips trailing inline comment" \
  bash -c "printf 'project:\n  role: backend  # the be repo\n' > $TMP/c.yaml; export CONFIG_FILE=$TMP/c.yaml; source '$DXC'; [ \"\$(yaml_block_val project role)\" = 'backend' ]"

# ===== yaml_val =====
# Regression guard: yaml_val used to be a grep|sed|xargs pipeline that neither
# stripped inline `# comments` nor survived the unbalanced quote that stripping
# left behind, so `base-branch: "development"  # e.g., develop, main` resolved
# to garbage (or to nothing, when xargs aborted on the unmatched quote). That
# silently no-op'd pre-review-checks.sh: merge-base failed, and the gate exited
# 0 reporting a pass with zero of its five phases run.
CFG_YV="$TMP/yaml-val.yaml"
cat > "$CFG_YV" <<'YVEOF'
project:
  name: "acme"
scm:
  org: "my-org"
  project: "My Project"
  base-branch: "development"         # e.g., develop, development, main
build:
  compile: mvn compile -pl core      # unquoted, trailing comment
aem:
  author-url: "http://localhost:4502"    # colons in the value
  theme-color: "#0af"
dx-simple:
  recovery:
    trigger-token: "@kai-simple"     # keyword that re-triggers a paused run
    max-attempts: 3
# dx-bug-all:
#   recovery:
#     trigger-token: "@kai-bugfix"
repos:
  - name: Sibling-Repo
    path: ../Sibling-Repo
    role: backend
YVEOF

yv() { bash -c "export CONFIG_FILE='$CFG_YV'; source '$DXC' && [ \"\$(yaml_val '$1')\" = '$2' ]"; }

run "yaml_val: strips inline comment from quoted value"    yv 'scm.base-branch' 'development'
run "yaml_val: strips inline comment from bare value"      yv 'build.compile' 'mvn compile -pl core'
run "yaml_val: keeps colons inside the value"              yv 'aem.author-url' 'http://localhost:4502'
run "yaml_val: keeps a leading # that is not a comment"    yv 'aem.theme-color' '#0af'
run "yaml_val: bare key still matches at any depth"        yv 'base-branch' 'development'
run "yaml_val: dotted path resolves nested keys"           yv 'dx-simple.recovery.trigger-token' '@kai-simple'
run "yaml_val: dotted path reads a numeric scalar"         yv 'dx-simple.recovery.max-attempts' '3'
run "yaml_val: absent key yields empty"                    yv 'scm.nope' ''
run "yaml_val: commented-out block does not match"         yv 'dx-bug-all.recovery.trigger-token' ''
run "yaml_val: dotted path does not bleed into siblings"   yv 'scm.compile' ''

# A bare key used to stop at the first match even when that was a section
# header, so `yaml_val project` returned "" from the top-level project: block
# and /dx-req handed fetch-raw-story.js an empty ADO project.
run "yaml_val: dotted scm.project beside a project: section" yv 'scm.project' 'My Project'
run "yaml_val: bare key skips a section header"             yv 'project' 'My Project'
run "yaml_val: dotted path to a section header yields empty" yv 'dx-simple.recovery' ''

# A dotted path names DIRECT children only. Before the depth guard, a segment that
# failed to match at the child level kept scanning into that sibling's own subtree,
# so 2-segment paths silently resolved to a grandchild's value — e.g.
# 'dx-simple.max-attempts' returned 3 from dx-simple.recovery.max-attempts, and
# 'aem.username' returned the value under aem.author.username. Wrong data,
# no error. The list case matters too: 'repos.path' reached into a list item.
run "yaml_val: 2-segment path does not reach a grandchild"  yv 'dx-simple.max-attempts' ''
run "yaml_val: grandchild token is not matched by parent"   yv 'dx-simple.trigger-token' ''
run "yaml_val: path does not descend into a list item"      yv 'repos.path' ''
run "yaml_val: correct 3-segment path is unaffected"        yv 'dx-simple.recovery.max-attempts' '3'

# ===== repo-guard =====
GUARD="$SCRIPTS/repo-guard.sh"
mkblock() { printf '%s\n' "$@" > "$TMP/blk.yaml"; }

# Wrong platform -> abort (3)
mkblock "page-url: http://x" "platform: alpha" "scope: fe"
expect_exit "guard: wrong platform aborts" 3 "$GUARD" "$TMP/blk.yaml" "$FIXTURES/config-multi-platform.yaml"

# Wrong brand on a frontend self -> abort (3)  [config-multi self is frontend/beta/brandx]
mkblock "page-url: http://x" "platform: beta" "brand: brandy" "scope: fe"
expect_exit "guard: wrong brand aborts" 3 "$GUARD" "$TMP/blk.yaml" "$FIXTURES/config-multi-platform.yaml"

# scope=both in one half -> proceed (0)
mkblock "page-url: http://x" "platform: beta" "brand: brandx" "scope: both"
expect_exit "guard: both proceeds" 0 "$GUARD" "$TMP/blk.yaml" "$FIXTURES/config-multi-platform.yaml"

# single fullstack repo, no fields -> proceed (0) + AUTHORING_OWNER=true
mkblock "page-url: http://x"
run "guard: single fullstack proceeds as owner" \
  bash -c "$GUARD $TMP/blk.yaml $FIXTURES/config-single-platform.yaml | grep -q 'AUTHORING_OWNER=true'"

# frontend self with be-only scope -> abort (3)
mkblock "page-url: http://x" "platform: beta" "scope: be"
expect_exit "guard: fe repo + be scope aborts" 3 "$GUARD" "$TMP/blk.yaml" "$FIXTURES/config-multi-platform.yaml"

# ===== route-targets =====
# The route-targets routing brain moved to dx-hub (KAI-HUB refactor).
# Its tests now live in:
#   plugins/dx-hub/skills/dx-discover-repos/tests/run-tests.sh
# parse-simple-block.sh stays here (the worker still reads the block to make
# the change); only the multi-repo routing resolver moved out.

# Summary
echo "---"
echo "Total: $((PASSED+FAIL)), Pass: $PASSED, Fail: $FAIL"
[[ "$FAIL" == "0" ]] || exit 1
