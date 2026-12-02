#!/bin/sh
# git credential helper for https://github.com: answers `get` with a fresh
# installation token (see gh-app-token.js). Other git operations are ignored.
[ "$1" = get ] || exit 0
echo "username=x-access-token"
echo "password=$(node /usr/local/bin/gh-app-token.js)"
