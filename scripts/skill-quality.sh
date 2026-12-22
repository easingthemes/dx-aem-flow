#!/usr/bin/env bash
# skill-quality.sh — Periodic quality run over the plugin prompts (local only, uses Claude).
#
# Audit: one headless `claude -p "/claude-api prompt-audit"` per group of files, in a throwaway
# git worktree of HEAD. Produces a report and a patch per group; your working tree is not edited.
# Evals: `claude plugin eval` for the suites of the selected plugins. Off unless asked for.
#
# Usage:
#   scripts/skill-quality.sh                       # show the groups and suites, run nothing
#   scripts/skill-quality.sh --all                 # audit every group
#   scripts/skill-quality.sh --group hub[,core-pr] # audit some groups
#   scripts/skill-quality.sh --since <ref>         # audit the groups changed since <ref> (a release tag)
#   scripts/skill-quality.sh --all --evals         # audit, then evals
#   scripts/skill-quality.sh --all --evals-only    # evals, no audit
#
# Options:
#   --list               print what the other options select, run nothing
#   --resume <dir>       continue an earlier run: skip what already finished in <dir>
#   --out <dir>          output folder (default .ai/logs/skill-quality/<timestamp>)
#   --model <m>          audit model (default opus)
#   --effort <level>     audit effort (default: the model's own)
#   --max-cost <usd>     stop a group's audit at this cost (default 10)
#   -j <n>               audit groups, and cases of an eval suite, at once (default 3, max 8)
#   --eval-runs <n>      runs per eval case (default 1; use 3 to compare two versions)
#   --eval-model <m>     model for the eval runs (default sonnet)
#   --eval-max-cost <usd>  cost ceiling per eval suite (default 3)
#   -h, --help           this help
#
# Env: DX_QUALITY_ROOT overrides the repo root, DX_CLAUDE_BIN the claude binary (tests).
# Exit: 0 = everything selected finished.  1 = a group or suite failed.  2 = usage error.

set -uo pipefail

usage() { sed -n '2,33p' "$0" | sed 's/^# \{0,1\}//'; }
die() { echo "ERROR: $*" >&2; exit 2; }

GROUPS_ALL="hub automation aem aem-templates core-req core-plan-step core-pr core-bug-agent core-setup core-misc core-shared core-templates"

ALL=0; LIST=0; AUDIT=1; EVALS=0
PICK=""; SINCE=""; OUT=""; RESUME=""
MODEL="opus"; EFFORT=""; MAX_COST=10
EVAL_RUNS=1; EVAL_MODEL="sonnet"; EVAL_MAX_COST=3; JOBS=3

while [ $# -gt 0 ]; do
  case "$1" in
    --all) ALL=1; shift; continue ;;
    --list) LIST=1; shift; continue ;;
    --evals) EVALS=1; shift; continue ;;
    --evals-only) EVALS=1; AUDIT=0; shift; continue ;;
    -h|--help) usage; exit 0 ;;
    -j|--group|--since|--resume|--out|--model|--effort|--max-cost|--eval-runs|--eval-model|--eval-max-cost)
      case "${2:-}" in ''|--*) die "$1 needs a value" ;; esac ;;
    *) die "unknown argument: $1 (see --help)" ;;
  esac
  case "$1" in
    -j) JOBS="$2" ;;
    --group) PICK="$PICK $(printf '%s' "$2" | tr ',' ' ')" ;;
    --since) SINCE="$2" ;;
    --resume) RESUME="$2" ;;
    --out) OUT="$2" ;;
    --model) MODEL="$2" ;;
    --effort) EFFORT="$2" ;;
    --max-cost) MAX_COST="$2" ;;
    --eval-runs) EVAL_RUNS="$2" ;;
    --eval-model) EVAL_MODEL="$2" ;;
    --eval-max-cost) EVAL_MAX_COST="$2" ;;
  esac
  shift 2
done

[ $((ALL + $([ -n "$PICK" ] && echo 1 || echo 0) + $([ -n "$SINCE" ] && echo 1 || echo 0))) -le 1 ] \
  || die "use one of --all, --group, --since"
case "$JOBS" in [1-8]) ;; *) die "-j takes 1 to 8" ;; esac
[ -z "$RESUME" ] || [ -z "$OUT" ] || die "use --resume or --out, not both"

ROOT="${DX_QUALITY_ROOT:-$(git rev-parse --show-toplevel)}"
CLAUDE="${DX_CLAUDE_BIN:-claude}"
PROMPT_FILE="docs/reference/skill-audit-prompt.md"
if [ -n "$RESUME" ]; then
  [ -d "$RESUME" ] || die "--resume: no such folder: $RESUME"
  OUT="$(cd "$RESUME" && pwd)"
fi
case "$OUT" in ''|/*) ;; *) OUT="$PWD/$OUT" ;; esac
cd "$ROOT" || die "cannot cd to $ROOT"

# group_of — "<group>\t<path>" for each path on stdin. Every plugin has a catch-all, so a new
# skill or folder always lands in some group.
group_of() {
  awk '{
    g = ""
    if ($0 ~ /^plugins\/dx-hub\//) g = "hub"
    else if ($0 ~ /^plugins\/dx-automation\//) g = "automation"
    else if ($0 ~ /^plugins\/dx-aem\/(templates|data)\//) g = "aem-templates"
    else if ($0 ~ /^plugins\/dx-aem\//) g = "aem"
    else if ($0 ~ /^plugins\/dx-core\/(templates|data)\//) g = "core-templates"
    else if ($0 ~ /^plugins\/dx-core\/skills\//) {
      split($0, a, "/"); s = a[4]
      if (s ~ /^dx-(req|req-.*|dor|ticket-analyze|estimate)$/) g = "core-req"
      else if (s ~ /^dx-(plan|step)(-.*)?$/) g = "core-plan-step"
      else if (s ~ /^dx-pr(-.*)?$/) g = "core-pr"
      else if (s ~ /^dx-((bug|agent)-.*|simple)$/) g = "core-bug-agent"
      else if (s ~ /^dx-(init|doctor|upgrade|scan|adapt|eject|sync|help)$/) g = "core-setup"
      else g = "core-misc"
    }
    else if ($0 ~ /^plugins\/dx-core\//) g = "core-shared"
    if (g != "") print g "\t" $0
  }'
}

# in_scope — keep only prompt files. READMEs, evals and test fixtures are not prompts.
in_scope() {
  grep -E '^plugins/[^/]+/.*\.(md|md\.template)$' \
    | grep -vE '/evals/|/(README|CHANGELOG)[^/]*$|/(tests?|__tests__|fixtures)/' || true
}

FILES="$(git ls-files plugins | in_scope | group_of)"
files_of() { printf '%s\n' "$FILES" | awk -F'\t' -v g="$1" '$1 == g { print $2 }'; }

SELECTED=""
if [ -n "$PICK" ]; then
  for g in $PICK; do
    case " $GROUPS_ALL " in *" $g "*) ;; *) die "unknown group: $g. Groups: $GROUPS_ALL" ;; esac
    SELECTED="$SELECTED $g"
  done
elif [ -n "$SINCE" ]; then
  git rev-parse --verify -q "$SINCE^{commit}" >/dev/null || die "--since: ref not found: $SINCE"
  changed="$(git diff --no-renames --name-only "$SINCE" HEAD -- plugins | in_scope | group_of | cut -f1 | sort -u)"
  for g in $GROUPS_ALL; do
    printf '%s\n' "$changed" | grep -qxF "$g" && SELECTED="$SELECTED $g"
  done
  [ -n "$SELECTED" ] || { echo "No plugin prompts changed since $SINCE."; exit 0; }
else
  SELECTED="$GROUPS_ALL"
  [ $ALL -eq 1 ] || LIST=1
fi

# Eval suites of the selected plugins, "<plugin>/evals/<suite>".
plugin_of() { case "$1" in hub) echo dx-hub ;; automation) echo dx-automation ;; aem*) echo dx-aem ;; *) echo dx-core ;; esac; }
PLUGINS="$(for g in $SELECTED; do plugin_of "$g"; done | sort -u)"
SUITES="$(for p in $PLUGINS; do
  git ls-files "plugins/$p/evals" | awk -F/ 'NF > 4 { print $2 "/evals/" $4 }'
done | sort -u)"

if [ $LIST -eq 1 ]; then
  echo "Audit groups$([ $AUDIT -eq 1 ] || echo ' (off: --evals-only)'):"
  for g in $SELECTED; do
    printf '  %-16s %4d files %6d lines\n' "$g" "$(files_of "$g" | grep -c .)" \
      "$(files_of "$g" | tr '\n' '\0' | xargs -0 cat | wc -l)"
  done
  echo "Eval suites$([ $EVALS -eq 1 ] || echo ' (off: add --evals)'):"
  if [ -n "$SUITES" ]; then printf '%s\n' "$SUITES" | sed 's/^/  /'; else echo "  none"; fi
  [ $ALL -eq 1 ] || [ -n "$PICK$SINCE" ] || printf '\nNothing was run. Pick --all, --group <name> or --since <ref>.\n'
  exit 0
fi

command -v "$CLAUDE" >/dev/null || die "claude CLI not found"
command -v jq >/dev/null || die "jq not found"
[ -n "$OUT" ] || OUT="$ROOT/.ai/logs/skill-quality/$(date +%Y%m%d-%H%M%S)"
mkdir -p "$OUT" || die "cannot create $OUT"
SUMMARY="$OUT/summary.md"
FAILED=0
HEAD_SHA="$(git rev-parse HEAD)"

if [ -n "${ANTHROPIC_API_KEY:-}" ]; then
  echo "WARNING: ANTHROPIC_API_KEY is set, so these runs are billed to the API, not to your subscription."
fi
{
  [ -f "$SUMMARY" ] && echo
  echo "# Skill quality run $(date +%Y-%m-%d\ %H:%M)"
  echo
  echo "Commit \`$HEAD_SHA\`. Costs are what Claude Code reports; on a subscription they count against plan limits."
  echo
  echo "| Part | Result | Cost USD | Output |"
  echo "|---|---|---|---|"
} >> "$SUMMARY"
row() { printf '| %s | %s | %s | %s |\n' "$1" "$2" "$3" "$4"; }

WT_PARENT=""; PIDS=""
cleanup() {
  local p w
  # Jobs run in their own process group (set -m below), so this also stops their claude process.
  for p in $PIDS; do kill -TERM -- "-$p" 2>/dev/null; done
  [ -n "$WT_PARENT" ] || return 0
  wait 2>/dev/null
  for w in "$WT_PARENT"/*/; do
    [ -d "$w" ] && git -C "$ROOT" worktree remove --force "$w" >/dev/null 2>&1
  done
  rm -rf "$WT_PARENT"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

# audit_group <group> <worktree> — runs in the background; leaves its summary row in <group>/row.
audit_group() {
  local g="$1" WT="$2" dir="$OUT/$1" rc cost list f stray result
  list="$(files_of "$g")"
  echo "== $g: auditing $(printf '%s\n' "$list" | grep -c .) files ..."

  # The prompt goes in on stdin: it holds the file list, and stdin has no length limit.
  { echo "/claude-api prompt-audit"; echo; cat "$ROOT/$PROMPT_FILE"
    printf '\nFiles in scope:\n\n'; printf '%s\n' "$list" | sed 's/^/- /'; } > "$dir/prompt.md"

  # No Bash, no MCP, no project settings: the audit can only read, search and edit the worktree.
  set -- -p --output-format json --model "$MODEL" --max-budget-usd "$MAX_COST" \
    --setting-sources user --strict-mcp-config --permission-mode acceptEdits \
    --tools "Read,Glob,Grep,Edit,Skill,WebFetch" --allowedTools "WebFetch(domain:code.claude.com)"
  [ -z "$EFFORT" ] || set -- "$@" --effort "$EFFORT"
  (cd "$WT" && "$CLAUDE" "$@") < "$dir/prompt.md" > "$dir/run.json" 2> "$dir/stderr.log"
  rc=$?
  cost="$(jq -r '(.total_cost_usd // 0) * 100 | round / 100' "$dir/run.json" 2>/dev/null)"

  # Keep only edits to files in scope; name the rest.
  stray=""
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    printf '%s\n' "$list" | grep -qxF "$f" || stray="$stray $f"
  done <<EOF_CHANGED
$(git -C "$WT" diff --name-only; git -C "$WT" ls-files --others --exclude-standard)
EOF_CHANGED
  # shellcheck disable=SC2046 # repo paths have no spaces
  git -C "$WT" diff -- $list > "$dir/proposed.patch"

  if [ $rc -ne 0 ] || ! jq -e '.is_error == false and ((.result // "") != "")' "$dir/run.json" >/dev/null 2>&1; then
    echo "== $g: FAILED (exit $rc). See $dir/run.json and stderr.log"
    row "$g" "**failed**" "${cost:--}" "$g/run.json" > "$dir/row"
    return 1
  fi
  result="$(git -C "$WT" diff --shortstat -- $list | sed 's/^ //')"
  [ -n "$result" ] || result="no edits proposed"
  [ -z "$stray" ] || result="$result; out-of-scope edits dropped:$stray"
  echo "== $g: $result (\$$cost)"
  row "$g" "$result" "$cost" "$g/report.md, $g/proposed.patch" > "$dir/row"
  jq -r '.result' "$dir/run.json" > "$dir/report.md"   # last: its presence means "done" to --resume
}

run_suite() {
  local suite="$1" plugin name dir rc json score cost
  plugin="${suite%%/*}"; name="${suite##*/}"; dir="$OUT/evals/$plugin-$name"
  if [ -f "$dir/done" ]; then
    echo "== eval $suite: already done, skipped"; row "eval $name" "done earlier" "-" "evals/$plugin-$name/" >> "$SUMMARY"; return 0
  fi
  mkdir -p "$dir"
  echo "== eval $suite: $EVAL_RUNS run(s) per case, $EVAL_MODEL ..."
  # A suite with its own prompt.md is one case of its plugin. A folder of cases (routing) loads
  # several plugins, which must sit below the target, so the target is plugins/.
  if [ -f "plugins/$suite/prompt.md" ]; then
    set -- "plugins/$plugin" --case "$name"
  else
    set -- plugins --eval-dir "$suite"
  fi
  # TMPDIR=/tmp keeps the sandbox from finding ~/.claude/skills. Exit 1 only
  # means "a case scored below 1", which is a result to read, so the JSON decides, not the exit code.
  TMPDIR=/tmp "$CLAUDE" plugin eval "$@" --runs "$EVAL_RUNS" --model "$EVAL_MODEL" \
    --max-cost-usd "$EVAL_MAX_COST" --ablation none --scaffold --no-publish --trust-plugin \
    -j "$JOBS" --output-dir "$dir" --allow-tools Write Bash \
    < /dev/null > "$dir/output.log" 2>&1
  rc=$?
  json="$dir/aggregate-result.json"
  # Runs that never started (no sandbox, no login) score 0 like a bad skill does: a suite where
  # every run errored is a failure of the setup, not a score.
  if ! jq -e '[.cases[].arms.with[]] | any(.error == null)' "$json" >/dev/null 2>&1; then
    FAILED=1
    { tail -n 5 "$dir/output.log"; jq -r '[.cases[].arms.with[].error] | unique[]' "$json" 2>/dev/null; } | cut -c1-600 | sed 's/^/   /'
    row "eval $name" "**failed** (exit $rc)" "-" "evals/$plugin-$name/output.log" >> "$SUMMARY"; return 1
  fi
  touch "$dir/done"
  score="$(jq -r '([.cases[].arms.with[] | select(.error != null)] | length) as $err
    | "\(.aggregates.casesPassed)/\(.aggregates.casesTotal) cases passed, score \(.aggregates.overallScore * 100 | round / 100)"
    + ([.cases[] | select(.aggregates.score < 1) | .name] | if length > 0 then "; below 1: " + join(", ") else "" end)
    + (if $err > 0 then "; \($err) run(s) errored" else "" end)' "$json")"
  cost="$(jq -r '.costUsd * 100 | round / 100' "$json")"
  echo "   $score (\$$cost)"
  row "eval $name" "$score" "$cost" "evals/$plugin-$name/report.html" >> "$SUMMARY"
}

if [ $AUDIT -eq 1 ]; then
  [ -f "$PROMPT_FILE" ] || die "missing $PROMPT_FILE"
  if [ -n "$(git status --porcelain -- plugins)" ]; then
    echo "WARNING: plugins/ has uncommitted changes. The audit reads the committed version (HEAD)."
  fi
  WT_PARENT="$(mktemp -d "${TMPDIR:-/tmp}/dx-skill-quality.XXXXXX")" || die "mktemp failed"
  running() { local p n=0; for p in $PIDS; do kill -0 "$p" 2>/dev/null && n=$((n + 1)); done; echo "$n"; }
  for g in $SELECTED; do
    mkdir -p "$OUT/$g"
    if [ -f "$OUT/$g/report.md" ]; then
      echo "== $g: already done, skipped"; row "$g" "done earlier" "-" "$g/report.md" > "$OUT/$g/row"; continue
    fi
    rm -f "$OUT/$g/row"
    while [ "$(running)" -ge "$JOBS" ]; do sleep 1; done
    git worktree add -q --detach "$WT_PARENT/$g" HEAD || die "git worktree add failed"
    set -m; audit_group "$g" "$WT_PARENT/$g" & PIDS="$PIDS $!"; set +m
  done
  wait
  PIDS=""
  for g in $SELECTED; do
    # A group with no row never finished: count it as failed, never as done.
    [ -f "$OUT/$g/row" ] || row "$g" "**failed** (no result)" "-" "$g/" > "$OUT/$g/row"
    [ -f "$OUT/$g/report.md" ] || FAILED=1
    cat "$OUT/$g/row" >> "$SUMMARY"
  done
fi
if [ $EVALS -eq 1 ]; then
  if [ -z "$SUITES" ]; then echo "No eval suites for: $(echo $PLUGINS)"; fi
  for s in $SUITES; do run_suite "$s"; done
fi

echo
echo "Summary: $SUMMARY"
[ $FAILED -eq 0 ] || echo "Something failed. Finish it later with: scripts/skill-quality.sh <same options> --resume $OUT"
exit $FAILED
