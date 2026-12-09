---
name: pr-review
description: "Review a pull request that just left draft and write the review as the answer (posted as a PR comment). Read only. Use when the task says to review a PR."
---

# Review a PR

Read only. Never edit a file, commit, push, merge or approve. The PR branch is checked out; `main` is `origin/main`.

1. List what changed: `git diff --stat origin/main...HEAD`, then read the diff and the touched files.
2. Check the PR against its linked issue (`Closes #n`) and the repo conventions (README, CLAUDE.md, docs).
3. Run cheap checks that fit the change (for example `sh -n`, `node --check`, a template render). Say what you ran.
4. Answer with this plain-text review, citing files (`path:line`) in every point:
   - **Blocking**: must be fixed before merge.
   - **Risks**: could break something, security, edge cases.
   - **Suggestions**: optional improvements.
   - **Verified**: what you ran or read.
   Write "none" for an empty section. Do not pad.
