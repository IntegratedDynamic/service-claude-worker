#!/bin/sh
# One headless task per Job (KEDA ScaledJob, one Job per message).
# Normal path: take one task from the NATS stream, run it, post the result on the
# issue or PR it came from. Manual path: if TASK is set, run that prompt and print the result.
set -eu

NATS_URL="${NATS_URL:-nats://eventbus-default-js-svc.service-claude-worker.svc:4222}"
TASK_STREAM="${TASK_STREAM:-CLAUDE_TASKS}"
TASK_CONSUMER="${TASK_CONSUMER:-claude-worker}"
# EventBus TLS (own CA) and user, mounted from the Argo Events secrets.
creds=$(cat /etc/nats-client/client-auth 2>/dev/null || true)
NATS_USER=$(printf '%s\n' "$creds" | sed -n 's/^username: //p')
NATS_PASS=$(printf '%s\n' "$creds" | sed -n 's/^password: //p')
nats_cli() { nats --server "$NATS_URL" --tlsca /etc/nats-ca/ca-cert --user "$NATS_USER" --password "$NATS_PASS" "$@"; }

mkdir -p "$HOME/.claude/skills"
cp -r /usr/local/share/claude-skills/. "$HOME/.claude/skills/"
git config --global credential.https://github.com.helper '!/usr/local/bin/gh-app-git-credential.sh'
git config --global user.name "claude-worker"
git config --global user.email "claude-worker@users.noreply.github.com"

# Manual path: prompt only, no queue, no comment.
if [ -n "${TASK:-}" ]; then
  exec claude -p "$TASK" --output-format text
fi

# Take one message. Acked on receipt: a crash mid-task is reported by the comment below, not retried.
if ! msg=$(nats_cli consumer next "$TASK_STREAM" "$TASK_CONSUMER" --count 1 --ack --raw --timeout 10s 2>/dev/null); then
  echo "no task on $TASK_STREAM, nothing to do"
  exit 0
fi

repo=$(printf '%s' "$msg" | jq -r '.repository')
number=$(printf '%s' "$msg" | jq -r '.number')
author=$(printf '%s' "$msg" | jq -r '.author')
request=$(printf '%s' "$msg" | jq -r '.comment')

# The Sensor passes every human comment (the expr filter cannot match text here).
# Only a comment that starts with /claude is a task; the others end without a result.
case "$request" in
  /claude*) ;;
  *) echo "not a /claude command, ignored"; exit 0 ;;
esac

work="$HOME/work/$repo"
rm -rf "$work"
mkdir -p "$(dirname "$work")"
git clone -q "https://github.com/$repo.git" "$work"

prompt=$(printf 'Task requested by @%s in a GitHub comment on %s #%s.\n\nRequest (the /claude trigger is part of the comment, ignore it):\n%s\n\nWork in this repository checkout. Open a pull request for changes, never merge. Answer with the result in plain text.' "$author" "$repo" "$number" "$request")

set +e
out=$(cd "$work" && claude -p "$prompt" --output-format text 2>/dev/null)
rc=$?
set -e

if [ "$rc" -ne 0 ]; then
  body="The Claude worker failed on this task (exit code $rc). No result to show."
else
  body=$(printf 'Claude worker result:\n\n%s' "$out" | head -c 60000)
fi

token=$(node /usr/local/bin/gh-app-token.js)
jq -n --arg body "$body" '{body: $body}' \
  | curl -fsS -X POST \
      -H "Authorization: Bearer $token" \
      -H "Accept: application/vnd.github+json" \
      -H "Content-Type: application/json" \
      "https://api.github.com/repos/$repo/issues/$number/comments" \
      -d @- >/dev/null
echo "posted result on $repo#$number (exit $rc)"
exit "$rc"
