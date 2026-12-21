#!/usr/bin/env bash
# discover-review-queue.sh selection rules: queue a PR only when a
# REVIEWER_IDENTITIES identity is an assigned reviewer with vote 0 AND either
# that identity has not posted an "[AI Review]" comment since the PR's last
# push, or someone else replied on a thread it started (not the summary)
# after it last read the threads (the `Threads read:` stamp of its newest
# "[AI Review] Follow-up" note, else its newest comment) — the no-push
# follow-up case. Identities also match the comment author's id.
#
# Hermetic: `curl` is a PATH stub that serves fixture JSON by URL, so no ADO
# and no network. SCRIPT overrides the script under test (used to prove the
# re-review cases fail on the pre-fix script).
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
SCRIPT="${SCRIPT:-$HERE/../discover-review-queue.sh}"
FAIL=0; PASSED=0
ok()  { PASSED=$((PASSED+1)); echo "  ok   $1"; }
bad() { FAIL=$((FAIL+1)); echo "  FAIL $1"; }

T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
mkdir -p "$T/bin" "$T/fx"

# Stub: map the URL to a fixture file; a missing fixture is an HTTP failure.
cat > "$T/bin/curl" <<'EOF'
#!/usr/bin/env bash
url="${@: -1}"
case "$url" in
  */pullrequests\?*)                    f=list ;;
  */pullRequests/*/iterations\?*)       id=${url%/iterations*}; f="iter-${id##*/}" ;;
  */pullRequests/*/threads\?*)          id=${url%/threads*};    f="threads-${id##*/}" ;;
  *) exit 22 ;;
esac
[ -f "$FX/$f.json" ] || exit 22
cat "$FX/$f.json"
EOF
chmod +x "$T/bin/curl"

BOT='{"uniqueName":"bot@x.com","displayName":"Bot"}'
HUMAN='{"uniqueName":"dev@x.com","displayName":"Dev"}'
SVC='{"uniqueName":"Build Service (org)","displayName":"Project Build Service","id":"0A1B-svc"}'
pr() { # id vote
  printf '{"pullRequestId":%s,"createdBy":%s,"reviewers":[{"uniqueName":"bot@x.com","displayName":"Bot","vote":%s}]}' "$1" "$HUMAN" "$2"
}
iter()    { printf '{"value":[{"id":1,"createdDate":"2026-10-01T10:00:00.1Z"},{"id":2,"createdDate":"%s"}]}' "$1"; }
summary() { # author publishedDate
  printf '{"value":[{"id":9,"comments":[{"author":%s,"content":"**[AI Review] Verdict: changes-requested**","publishedDate":"%s"}]}]}' "$1" "$2"
}
c() { # author publishedDate [commentType] — one comment object
  printf '{"author":%s,"content":"x","publishedDate":"%s","commentType":"%s"}' "$1" "$2" "${3:-text}"
}
n() { # threads-read-stamp publishedDate — a bot follow-up note
  printf '{"author":%s,"content":"**[AI Review] Follow-up** — verdict now: approved\\nThreads read: `%s`","publishedDate":"%s"}' "$BOT" "$1" "$2"
}
# Bot reviewed after the last push (summary 00:07), plus one inline thread
# started by $1-author with the given extra comments.
followup() { # thread-starter extra-comments-json [summary-thread-extra]
  printf '{"value":[{"id":9,"comments":[{"author":%s,"content":"**[AI Review] Verdict: changes-requested**","publishedDate":"2026-10-08T00:07:00Z"}%s]},{"id":10,"comments":[%s%s]}]}' \
    "$BOT" "${3:-}" "$(c "$1" 2026-10-08T00:06:00Z)" "$2"
}

# 101: never reviewed                         → queue
# 102: reviewed after the last push            → skip (the NoVote re-review loop)
# 103: reviewed, then a new push               → queue
# 104: "[AI Review]" text but from a human     → queue
# 105: iterations endpoint fails               → queue (fail-open)
# 106: bot already voted                       → skip (unchanged rule)
# 107: reviewed in the same second as the push, shorter fraction → skip
# 108: no new push, author replied on a bot thread after the bot → queue (follow-up)
# 109: author replied, bot answered after it                  → skip
# 110: author replied, bot left a follow-up note on summary   → skip
# 111: reply only on the "[AI Review]" summary thread          → skip
# 112: reply on a thread a human started                       → skip
# 113: only a system comment after the bot                     → skip
# 114: reply landed during a run (after its read, before its note) → queue
# 115: reply older than the note's Threads read stamp          → skip
# 116: reviewed after push by an identity matched only by author id → skip
printf '{"value":[%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s]}' "$(pr 101 0)" "$(pr 102 0)" "$(pr 103 0)" \
  "$(pr 104 0)" "$(pr 105 0)" "$(pr 106 10)" "$(pr 107 0)" "$(pr 108 0)" "$(pr 109 0)" \
  "$(pr 110 0)" "$(pr 111 0)" "$(pr 112 0)" "$(pr 113 0)" "$(pr 114 0)" "$(pr 115 0)" \
  "$(pr 116 0)" > "$T/fx/list.json"
for id in 101 102 103 104 106 107 108 109 110 111 112 113 114 115 116; do iter "2026-10-08T00:00:00.5Z" > "$T/fx/iter-$id.json"; done
echo '{"value":[]}'                               > "$T/fx/threads-101.json"
summary "$BOT"   "2026-10-08T00:07:17.39Z"      > "$T/fx/threads-102.json"
summary "$BOT"   "2026-10-07T23:00:00.123456Z"  > "$T/fx/threads-103.json"
summary "$HUMAN" "2026-10-09T00:00:00Z"         > "$T/fx/threads-104.json"
summary "$BOT"   "2026-10-09T00:00:00Z"         > "$T/fx/threads-105.json"
echo '{"value":[]}'                               > "$T/fx/threads-106.json"
summary "$BOT"   "2026-10-08T00:00:00.9Z"       > "$T/fx/threads-107.json"
followup "$BOT"   ",$(c "$HUMAN" 2026-10-09T08:00:00.25Z)"                                > "$T/fx/threads-108.json"
followup "$BOT"   ",$(c "$HUMAN" 2026-10-09T08:00:00Z),$(c "$BOT" 2026-10-09T09:00:00Z)"   > "$T/fx/threads-109.json"
followup "$BOT"   ",$(c "$HUMAN" 2026-10-09T08:00:00Z)" ",$(c "$BOT" 2026-10-09T09:00:00Z)" > "$T/fx/threads-110.json"
followup "$BOT"   "" ",$(c "$HUMAN" 2026-10-09T08:00:00Z)"                                  > "$T/fx/threads-111.json"
followup "$HUMAN" ",$(c "$HUMAN" 2026-10-09T08:00:00Z)"                                    > "$T/fx/threads-112.json"
followup "$BOT"   ",$(c "$HUMAN" 2026-10-09T08:00:00Z system)"                             > "$T/fx/threads-113.json"
followup "$BOT"   ",$(c "$HUMAN" 2026-10-09T08:30:00Z)" ",$(n 2026-10-09T08:00:00Z 2026-10-09T09:00:00Z)" > "$T/fx/threads-114.json"
followup "$BOT"   ",$(c "$HUMAN" 2026-10-09T08:30:00Z)" ",$(n 2026-10-09T08:45:00.5Z 2026-10-09T09:00:00Z)" > "$T/fx/threads-115.json"
summary "$SVC"   "2026-10-08T00:07:00Z"         > "$T/fx/threads-116.json"

OUT=$(FX="$T/fx" PATH="$T/bin:$PATH" ADO_PAT=x REVIEWER_IDENTITIES="Bot@x.com, 0a1b-SVC" \
      bash "$SCRIPT" "https://dev.azure.com/org/" "My Project" "repo" 2>"$T/err")
RC=$?
[ "$RC" -eq 0 ] && ok "exit 0" || { bad "exit $RC"; cat "$T/err"; }

has()  { grep -q "/pullrequest/$1\$" <<<"$OUT"; }
for id in 101 103 104 105 108 114; do has $id && ok "queues PR $id" || bad "PR $id not queued"; done
for id in 102 106 107 109 110 111 112 113 115 116; do has $id && bad "PR $id queued, should be skipped" || ok "skips PR $id"; done
grep -q '^https://dev.azure.com/org/My%20Project/_git/repo/pullrequest/101$' <<<"$OUT" \
  && ok "URL format unchanged" || bad "URL format: $(head -1 <<<"$OUT")"
grep -q "skip PR 102" "$T/err" && ok "logs skip reason" || bad "no skip log for 102"
grep -q "queue PR 108: reply" "$T/err" && ok "logs follow-up reason" || bad "no follow-up log for 108"

echo "$PASSED passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
