#!/bin/sh
# Stage 3 (trusted, no model): post the answer. Everything under /out was written by
# the agent: read as data only, never executed, never followed through a symlink.
set -eu
[ -f /meta/meta.json ] || { echo "no task"; exit 0; }

API="${GITHUB_API_URL:-https://api.github.com}"
meta() { jq -r ".$1" /meta/meta.json; }
repo=$(meta repo); number=$(meta number); comment_id=$(meta comment_id); author=$(meta author)

plain() { [ -f "$1" ] && [ ! -L "$1" ]; }
rc=missing
plain /out/rc && rc=$(head -c 8 /out/rc | tr -cd '0-9')
answer=""; usage=""
if plain /out/events.jsonl; then
  events=$(head -c 5000000 /out/events.jsonl | jq -cR 'fromjson? | objects')
  # The text of the last assistant message that has some.
  answer=$(printf '%s\n' "$events" | jq -rs '[.[] | select(.type == "text")] | if length == 0 then "" else (last.part.messageID as $m | map(select(.part.messageID == $m) | .part.text) | join("\n")) end')
  usage=$(printf '%s\n' "$events" | jq -rs '[.[] | select(.type == "step_finish") | .part] | "steps=\(length) input=\(map(.tokens.input) | add // 0) output=\(map(.tokens.output) | add // 0) cost=\(map(.cost) | add // 0)"')
fi
echo "usage: $usage"

if [ "$rc" = "0" ] && [ -n "$answer" ]; then
  reaction=+1
else
  reaction=-1
  answer="opencode a échoué sur cette demande (code ${rc:-?}). Pas de résultat."
fi
# No mention can leave the agent's text: break every "@name" with a zero-width space.
safe=$(printf '%s' "$answer" | sed "s/@\([A-Za-z0-9]\)/@$(printf '\342\200\213')\1/g" | head -c 60000)
body=$(printf '@%s\n\n%s\n\n_opencode (PoC #46)_' "$author" "$safe")

token=$(node /usr/local/bin/gh-app-token.js)
kind=issues; [ "$(meta event)" = "issue_comment" ] || kind=pulls
resp=$(mktemp)
code=$(jq -n --arg body "$body" '{body: $body}' \
  | curl -sS -o "$resp" -w '%{http_code}' -X POST -H "Authorization: Bearer $token" \
      -H "Accept: application/vnd.github+json" "$API/repos/$repo/issues/$number/comments" -d @-)
[ "$code" = "201" ] || { echo "comment POST failed: HTTP $code" >&2; head -c 800 "$resp" >&2; reaction=-1; }
curl -sS -o /dev/null -X POST -H "Authorization: Bearer $token" -H "Accept: application/vnd.github+json" \
  -d "{\"content\":\"$reaction\"}" "$API/repos/$repo/$kind/comments/$comment_id/reactions" || true
[ "$code" = "201" ] && [ "$reaction" = "+1" ]
