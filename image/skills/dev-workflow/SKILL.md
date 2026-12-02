---
name: dev-workflow
description: "How work is organised in the IntegratedDynamic repos: one issue per change, one branch and one PR per issue, Closes #n, workers never merge. Use before starting any change."
---

# Dev workflow

Read `docs/AGENTIC_WORKFLOW.md` in the repo you work on; it is the reference. The short version:

1. **Issue first.** A change without an issue is not done. If the task has no issue, ask the management session for one.
2. **One issue, one branch, one PR.** Branch: `<type>/<issue>-<slug>`, for example `fix/12-readme-typo`. Each commit references `#<issue>`.
3. **PR body** says `Closes #<issue>` and gives one or two sentences of what changed and how you checked it.
4. **You never merge, approve, or push to `main`.** `main` needs an approval, and you cannot approve your own PR. Management reviews and merges.
5. **Verify before reporting.** Say what you checked (for example `node --check`, a render, a command output). Do not claim what you did not run.
6. **Report back** with the PR URL, or the exact error, and what you verified.

Never put a token, a key, or the content of `/etc/github-app` in a commit, a PR, an issue, or a message.
