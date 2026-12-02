#!/bin/sh
# One headless task per Job (KEDA ScaledJob, one Job per message).
# Input: one event of Argo Events' GitHub EventSource, on stream "default" (subject
# default.github.claude-worker). Only a created comment from a human that starts with
# /claude is a task; everything else ends with exit 0 and no comment.
# Manual path: if TASK is set, run that prompt and print the result.
set -eu

NATS_URL="${NATS_URL:-nats://eventbus-default-js-svc.service-claude-worker.svc:4222}"
TASK_STREAM="${TASK_STREAM:-default}"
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

# Take one event. Acked on receipt: a crash mid-task is reported by the comment below, not retried.
if ! event=$(nats_cli consumer next "$TASK_STREAM" "$TASK_CONSUMER" --count 1 --ack --raw --timeout 10s 2>/dev/null); then
  echo "no event on $TASK_STREAM, nothing to do"
  exit 0
fi

# The stream holds a CloudEvent; the GitHub payload is base64 in .data_base64, and
# Argo wraps it as {headers, body}. Decode once, then read .body.
payload=$(printf '%s' "$event" | jq -r '.data_base64 // empty' | base64 -d 2>/dev/null || true)
[ -n "$payload" ] || payload="$event"

action=$(printf '%s' "$payload" | jq -r '.body.action // ""')
sender=$(printf '%s' "$payload" | jq -r '.body.sender.type // ""')
request=$(printf '%s' "$payload" | jq -r '.body.comment.body // ""')

if [ "$action" != "created" ] || [ "$sender" != "User" ]; then
  echo "not a human comment ($action, $sender), ignored"
  exit 0
fi
case "$request" in
  /claude*) ;;
  *) echo "not a /claude command, ignored"; exit 0 ;;
esac

repo=$(printf '%s' "$payload" | jq -r '.body.repository.full_name')
number=$(printf '%s' "$payload" | jq -r '.body.issue.number')
author=$(printf '%s' "$payload" | jq -r '.body.comment.user.login')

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
