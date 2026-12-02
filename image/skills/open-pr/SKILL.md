---
name: open-pr
description: "Push a branch and open a pull request on a IntegratedDynamic repo from the pod, with the GitHub App token. Use when a change is ready for review."
---

# Open a PR

Preconditions: the change is committed on a branch named `<type>/<issue>-<slug>`, and an issue exists. If either is missing, stop and ask (see the dev-workflow skill).

1. Push the branch. Git already has the App credential helper, and commits are authored as `claude-remote`:
   ```sh
   git push -u origin HEAD
   ```
2. Open the PR through the API. The token comes from the local socket of the token sidecar, so it never sits in a file:
   ```sh
   TOKEN=$(node /usr/local/bin/gh-app-token.js)
   curl -s -X POST -H "Authorization: Bearer $TOKEN" -H "Accept: application/vnd.github+json" \
     https://api.github.com/repos/IntegratedDynamic/<repo>/pulls \
     -d '{"title":"<type>: <summary>","head":"<branch>","base":"main","body":"Closes #<issue>\n\n<one or two sentences>"}'
   ```
   Read the `html_url` of the response and report it. Check the response for `message` (an error) before you assume success.
3. Do not merge. Do not approve. Do not delete the branch.

Notes: `jq` is not installed in the pod. Read JSON with `node -e`, not `jq`. A PR with no commit difference from `main` is refused with 422: that means the change is empty, not that access is missing.
