#!/usr/bin/env bash
# branch-guard-hook.test.sh — Watch the branch guard fire, and not fire.
#
# Covers the PreToolUse guard in hooks/hooks.json (plugin, read by Claude Code
# and Copilot CLI) and templates/hooks/branch-guard-hooks.json.template (the
# Copilot repo-hooks copy /dx-init installs). For each file:
#   1. the matcher selects the Bash tool, evaluated the way Claude Code does
#      (code.claude.com/docs/en/hooks: letters/digits/_/-/space/,/| only →
#      exact list; anything else → unanchored JS regex). `Bash(git commit*)` as
#      a matcher took the regex path and matched nothing, so the guard never ran.
#   2. the command itself filters on "git commit" in the hook's stdin — `if` is
#      best-effort in Claude Code and unknown to Copilot, so the matcher alone
#      would block every Bash call on main.
# Hermetic: throwaway git repos, no global git config, no network.

set -uo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
PLUGIN="$(cd "$HERE/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
# The plugin hook runs ${CLAUDE_PLUGIN_ROOT}/hooks/scripts/commit-guard.sh; the template is inline.
export CLAUDE_PLUGIN_ROOT="$PLUGIN"

PASSED=0; FAIL=0
check() { # check <label> <want> <got>
  if [ "$2" = "$3" ]; then echo "PASS $1"; PASSED=$((PASSED + 1)); else echo "FAIL $1 (want $2, got $3)"; FAIL=$((FAIL + 1)); fi
}

repo() { # repo <branch> → path
  local d; d="$(mktemp -d "$TMP/r-XXXXXX")"
  git -C "$d" init -q -b "$1" && echo "$d"
}

for f in "$PLUGIN/hooks/hooks.json" "$PLUGIN/templates/hooks/branch-guard-hooks.json.template"; do
  name="${f#"$PLUGIN"/}"
  # Prints: <matches Bash 0|1> TAB <command>
  read -r -d '' info < <(node -e '
    const d = JSON.parse(require("fs").readFileSync(process.argv[1], "utf8"));
    const isGuard = h => /Do not commit on|commit-guard\.sh/.test(h.command);
    const e = (d.hooks.PreToolUse || []).find(x => x.hooks.some(isGuard));
    if (!e) { console.log("0\t"); process.exit(); }
    const m = e.matcher ?? "";
    const hit = (m === "" || m === "*") ? true
      : /^[A-Za-z0-9_\- ,|]*$/.test(m) ? m.split(/[|,]/).map(s => s.trim()).includes("Bash")
      : new RegExp(m).test("Bash");
    const h = e.hooks.find(isGuard);
    process.stdout.write((hit ? 1 : 0) + "\t" + h.command);
  ' "$f")
  matches="${info%%$'\t'*}"; cmd="${info#*$'\t'}"
  check "$name: matcher selects Bash" 1 "$matches"

  run() { # run <branch> <tool command> → exit code
    local d; d="$(repo "$1")"
    (cd "$d" && printf '{"tool_name":"Bash","tool_input":{"command":"%s"}}' "$2" | bash -c "$cmd" >/dev/null 2>&1); echo $?
  }
  check "$name: git commit on main is blocked" 2 "$(run main 'git commit -m x')"
  check "$name: git commit on develop is blocked" 2 "$(run develop 'git commit -am x')"
  check "$name: other Bash on main is allowed" 0 "$(run main 'ls -la')"
  check "$name: git commit on feature branch is allowed" 0 "$(run feature/x 'git commit -m x')"

  # Worktrees: kai runs each ticket in a linked worktree on feature/<id>-<slug>
  # while the main checkout stays on main. The branch must come from the folder
  # the commit runs in (input cwd, git -C, cd … &&), not the hook process's cwd.
  main="$(repo main)"
  git -C "$main" -c user.email=t@example.com -c user.name=t commit -q --allow-empty -m init
  wt="$TMP/r-wt"; git -C "$main" worktree add -q -b feature/123-x "$wt"
  wrun() { # wrun <process cwd> <input cwd> <tool command> → exit code
    (cd "$1" && printf '{"tool_name":"Bash","cwd":"%s","tool_input":{"command":"%s"}}' "$2" "$3" | bash -c "$cmd" >/dev/null 2>&1); echo $?
  }
  check "$name: worktree on feature, main checkout on main → allowed" 0 "$(wrun "$main" "$wt" 'git commit -m x')"
  check "$name: input cwd on main, process in worktree → blocked" 2 "$(wrun "$wt" "$main" 'git commit -m x')"
  check "$name: git -C <main checkout> commit from worktree → blocked" 2 "$(wrun "$wt" "$wt" "git -C $main commit -m x")"
  check "$name: git -C <worktree> commit from main → allowed" 0 "$(wrun "$main" "$main" "git -C $wt commit -m x")"
  check "$name: cd <worktree> && git commit from main → allowed" 0 "$(wrun "$main" "$main" "cd $wt && git commit -m x")"
  check "$name: cd <main> && git commit from worktree → blocked" 2 "$(wrun "$wt" "$wt" "cd $main && git commit -m x")"
  check "$name: relative git -C resolved against input cwd" 2 "$(wrun "$wt" "$TMP" "git -C ${main#"$TMP"/} commit -m x")"
  check "$name: missing target dir falls back to input cwd" 0 "$(wrun "$main" "$wt" "cd /no/such/dir && git commit -m x")"
  check "$name: git -C elsewhere, not a commit → allowed" 0 "$(wrun "$main" "$main" "git -C $main status")"
  rm -rf "$TMP"/r-*
done

echo "=== $PASSED passed, $FAIL failed ==="
[ "$FAIL" -eq 0 ]
