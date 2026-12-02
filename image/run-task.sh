#!/bin/sh
# One headless task: the prompt is in $TASK, the result goes to stdout.
# The caller (the Job) reads stdout and posts it on the issue or PR.
set -eu
: "${TASK:?TASK is required}"
mkdir -p "$HOME/.claude/skills"
cp -r /usr/local/share/claude-skills/. "$HOME/.claude/skills/"
git config --global credential.https://github.com.helper '!/usr/local/bin/gh-app-git-credential.sh'
git config --global user.name "claude-worker"
git config --global user.email "claude-worker@users.noreply.github.com"
# Auth: CLAUDE_CODE_OAUTH_TOKEN (claude setup-token), from the ESO secret. Never a login file.
exec claude -p "$TASK" --output-format text
