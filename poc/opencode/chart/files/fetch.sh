#!/bin/sh
# Stage 1 (trusted, no model): take one event, decide, clone, write the prompt.
#   /task/prompt.txt and /task/repo  read by the agent
#   /meta/meta.json                  where to answer; the agent never mounts it
# Nothing to do = exit 0 without writing: the next stages then do nothing.
set -eu

TRIGGER="${TRIGGER:-/opencode}"
CLONE_BASE="${CLONE_BASE:-https://github.com}"
API="${GITHUB_API_URL:-https://api.github.com}"

creds=$(cat /etc/nats-client/client-auth 2>/dev/null || true)
NATS_USER=$(printf '%s\n' "$creds" | sed -n 's/^username: //p')
NATS_PASS=$(printf '%s\n' "$creds" | sed -n 's/^password: //p')
nats_cli() {
  if [ -n "$NATS_USER" ]; then
    nats --server "$NATS_URL" --tlsca /etc/nats-ca/ca-cert --user "$NATS_USER" --password "$NATS_PASS" "$@"
  else
    nats --server "$NATS_URL" "$@"
  fi
}

if ! event=$(nats_cli consumer next "$TASK_STREAM" "$TASK_CONSUMER" --count 1 --ack --raw --timeout 10s 2>/dev/null); then
  echo "no event, nothing to do"; exit 0
fi
payload=$(printf '%s' "$event" | jq -r '.data_base64 // empty' | base64 -d 2>/dev/null || true)
[ -n "$payload" ] || payload="$event"
field() { printf '%s' "$payload" | jq -r "$1 // \"\""; }

gh_event=$(field '.headers["X-Github-Event"][0]')
case "$gh_event" in
  issue_comment|pull_request_review_comment) ;;
  *) echo "event '$gh_event' not handled"; exit 0 ;;
esac
[ "$(field .body.action)" = "created" ] || { echo "not a new comment"; exit 0; }
[ "$(field .body.sender.type)" = "User" ] || { echo "sender is not a human"; exit 0; }
# The repository is public: only people of the org or the repository may spend tokens.
association=$(field .body.comment.author_association)
case "$association" in
  OWNER|MEMBER|COLLABORATOR) ;;
  *) echo "author_association '$association' not allowed"; exit 0 ;;
esac
# The trigger starts a line, so a quoted reply ("> /opencode ...") does not fire.
comment=$(field .body.comment.body | tr -d '\r')
printf '%s\n' "$comment" | grep -Eq "^[[:space:]]*${TRIGGER}([[:space:]]|\$)" || { echo "no trigger"; exit 0; }

repo=$(field .body.repository.full_name)
number=$(field '(.body.issue.number // .body.pull_request.number)')
comment_id=$(field .body.comment.id)
is_pr=0
[ -z "$(field '(.body.pull_request.url // .body.issue.pull_request.url)')" ] || is_pr=1

jq -n --arg repo "$repo" --arg number "$number" --arg comment_id "$comment_id" \
  --arg event "$gh_event" --arg author "$(field .body.sender.login)" \
  '{repo: $repo, number: $number, comment_id: $comment_id, event: $event, author: $author}' > /meta/meta.json

# Eyes on the triggering comment. Best effort: a failed reaction never stops the task.
kind=issues; [ "$gh_event" = "issue_comment" ] || kind=pulls
if token=$(node /usr/local/bin/gh-app-token.js); then
  curl -sS -o /dev/null -X POST -H "Authorization: Bearer $token" -H "Accept: application/vnd.github+json" \
    -d '{"content":"eyes"}' "$API/repos/$repo/$kind/comments/$comment_id/reactions" || true
fi

# Anonymous clone: no credential ever lands in the directory the agent reads.
git clone -q "$CLONE_BASE/$repo.git" /task/repo
if [ "$is_pr" = "1" ]; then
  git -C /task/repo fetch -q origin "pull/$number/head:pr-$number"
  git -C /task/repo checkout -q "pr-$number"
fi

what=issue; [ "$is_pr" = "0" ] || what="pull request"
{
  printf 'You answer a comment on %s #%s of the repository %s. Its code is in the current directory' "$what" "$number" "$repo"
  [ "$is_pr" = "0" ] || printf ', checked out on the pull request branch'
  printf '.\nYou cannot push, open pull requests or reach the network. Your last message is posted on the thread as is.\n'
  printf 'Answer in the language of the comment.\n\n'
  printf 'Title: %s\n\n' "$(field '(.body.issue.title // .body.pull_request.title)')"
  printf 'Description:\n%s\n\n' "$(field '(.body.issue.body // .body.pull_request.body)')"
  printf 'Comment (the word %s only calls you):\n%s\n' "$TRIGGER" "$comment"
} > /task/prompt.txt
echo "task: $repo#$number ($what)"
