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
# How to call the worker: a comment containing TRIGGER_COMMAND (anywhere), or the label
# TRIGGER_LABEL on an issue or a PR. No @mention: "@klaude" is a real GitHub account
# for someone else, and mentioning it notifies them.
TRIGGER_COMMAND="${TRIGGER_COMMAND:-/klaude}"
TRIGGER_LABEL="${TRIGGER_LABEL:-klaude}"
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

# Which GitHub event this is (Argo keeps the original headers).
gh_event=$(printf '%s' "$payload" | jq -r '.headers["X-Github-Event"][0] // ""')
action=$(printf '%s' "$payload" | jq -r '.body.action // ""')
sender=$(printf '%s' "$payload" | jq -r '.body.sender.type // ""')
repo=$(printf '%s' "$payload" | jq -r '.body.repository.full_name // ""')
number=$(printf '%s' "$payload" | jq -r '.body.issue.number // .body.pull_request.number // ""')
author=$(printf '%s' "$payload" | jq -r '.body.sender.login // ""')

if [ "$sender" != "User" ]; then
  echo "sender is not a human ($sender), ignored"; exit 0
fi

request=""
review=0
key="$gh_event"
[ "$gh_event:$action" = "pull_request:ready_for_review" ] && key="pull_request:ready_for_review"
case "$key" in
  issue_comment|pull_request_review_comment)
    # A new comment that calls the worker: /claude at the start, or the mention.
    [ "$action" = "created" ] || { echo "comment $action, ignored"; exit 0; }
    text=$(printf '%s' "$payload" | jq -r '.body.comment.body // ""')
    comment_id=$(printf '%s' "$payload" | jq -r '.body.comment.id // ""')
    case "$text" in
      *"$TRIGGER_COMMAND"*) request="$text" ;;
      *) echo "no trigger in comment, ignored"; exit 0 ;;
    esac
    ;;
  pull_request:ready_for_review)
    # A PR leaves draft: the worker reviews it, no label or mention needed. A PR still in
    # draft never gets here.
    draft=$(printf '%s' "$payload" | jq -r '.body.pull_request.draft // false')
    [ "$draft" = "false" ] || { echo "PR is still a draft, ignored"; exit 0; }
    review=1
    request=$(printf '%s' "$payload" | jq -r '.body.pull_request | "Review this pull request: \(.title)\n\n\(.body // "")"')
    ;;
  issues|pull_request)
    # The label is the trigger, the title and body are the request. Two ways to get it:
    # added later (action labeled, the label is in .body.label) or set when the item is
    # created (action opened, the label is in .body.issue.labels / .body.pull_request.labels).
    case "$action" in
      labeled)
        label=$(printf '%s' "$payload" | jq -r '.body.label.name // ""')
        ;;
      opened)
        label=$(printf '%s' "$payload" | jq -r --arg t "$TRIGGER_LABEL" \
          '[(.body.issue // .body.pull_request).labels[]?.name] | if index($t) then $t else "" end')
        ;;
      *) echo "$gh_event $action, ignored"; exit 0 ;;
    esac
    [ "$label" = "$TRIGGER_LABEL" ] || { echo "no '$TRIGGER_LABEL' label on this $gh_event ($action), ignored"; exit 0; }
    request=$(printf '%s' "$payload" | jq -r '(.body.issue // .body.pull_request) | "\(.title)\n\n\(.body // "")"')
    ;;
  *)
    echo "event '$gh_event' not handled, ignored"; exit 0 ;;
esac

# Context: an issue is the problem (user or dev story); a pull request is a proposed
# solution; merging the PR on main is the acceptance that closes the issue.
is_pr=0
if [ "$gh_event" = "pull_request" ] || [ "$gh_event" = "pull_request_review_comment" ] \
  || [ -n "$(printf '%s' "$payload" | jq -r '.body.issue.pull_request.url // empty')" ]; then
  is_pr=1
fi
if [ "$is_pr" = "1" ]; then
  kind="pull request"
  context=$(printf '%s' "$payload" | jq -r '(.body.pull_request // .body.issue) | "Title: \(.title)\nBody:\n\(.body // "")"')
else
  kind="issue"
  context=$(printf '%s' "$payload" | jq -r '.body.issue | "Title: \(.title)\nBody:\n\(.body // "")"')
fi

# Reactions show progress on the message that triggered the task: 👀 started, 👍 done, 👎 failed.
# A comment that triggered the task gets the reaction; a label trigger gets it on the issue or PR.
react() {
  if [ -n "${comment_id:-}" ]; then
    url="https://api.github.com/repos/$repo/issues/comments/$comment_id/reactions"
  else
    url="https://api.github.com/repos/$repo/issues/$number/reactions"
  fi
  rtoken=$(node /usr/local/bin/gh-app-token.js)
  curl -sS -o /dev/null -X POST -H "Authorization: Bearer $rtoken" \
    -H "Accept: application/vnd.github+json" -d "{\"content\":\"$1\"}" "$url" || true
}
react eyes

work="$HOME/work/$repo"
rm -rf "$work"
mkdir -p "$(dirname "$work")"
git clone -q "https://github.com/$repo.git" "$work"
if [ "$is_pr" = "1" ]; then
  # Work on the proposal itself: the PR head, not main.
  git -C "$work" fetch -q origin "pull/$number/head:pr-$number"
  git -C "$work" checkout -q "pr-$number"
fi

if [ "$review" = "1" ]; then
  guide='This PR just left draft. Review it with the pr-review skill: read the diff against main on the checked-out branch and answer with the review. Read only: do not modify files, do not commit, do not push, do not merge or approve.'
elif [ "$is_pr" = "1" ]; then
  guide='This is a PR: the proposed solution. Work on the checked-out branch of this PR. For changes, push commits to this branch (never main), and never merge.'
else
  guide='This is an issue: the problem (a user story or a dev story). Propose a solution by opening a pull request, never merge. Do not change code outside that PR.'
fi
prompt=$(printf 'Task requested by @%s on %s #%s (%s).\n\n%s\n\nRequest (the trigger word is part of the comment, ignore it):\n%s\n\nContext:\n%s\n\nAnswer with the result in plain text.' "$author" "$repo" "$number" "$kind" "$guide" "$request" "$context")

# gh (and any git call through the App helper) authenticates with an installation token,
# valid about an hour, which covers one task. Only the claude process and its tools get it.
GH_TOKEN=$(node /usr/local/bin/gh-app-token.js)
export GH_TOKEN

set +e
out=$(cd "$work" && claude -p "$prompt" --output-format text 2>/dev/null)
rc=$?
set -e

quote=$(printf '%s' "$request" | head -n 1 | sed 's/^/> /')
if [ "$rc" -ne 0 ]; then
  body=$(printf '@%s\n\n%s\n\nLe worker a échoué sur cette demande (code %s). Pas de résultat.' "$author" "$quote" "$rc")
else
  body=$(printf '@%s\n\n%s\n\n%s' "$author" "$quote" "$out" | head -c 60000)
fi

token=$(node /usr/local/bin/gh-app-token.js)
# Keep the HTTP status and the GitHub error body in the logs (curl -f hid both).
resp=$(mktemp)
code=$(jq -n --arg body "$body" '{body: $body}' \
  | curl -sS -o "$resp" -w '%{http_code}' -X POST \
      -H "Authorization: Bearer $token" \
      -H "Accept: application/vnd.github+json" \
      -H "Content-Type: application/json" \
      "https://api.github.com/repos/$repo/issues/$number/comments" \
      -d @-)
if [ "$code" != "201" ]; then
  echo "comment POST failed: HTTP $code" >&2
  head -c 800 "$resp" >&2; echo >&2
  react -1
  exit 1
fi
if [ "$rc" -eq 0 ]; then react +1; else react -1; fi
echo "posted result on $repo#$number (exit $rc)"
exit "$rc"
