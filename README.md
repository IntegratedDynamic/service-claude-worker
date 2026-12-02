# service-claude-worker

Headless Claude worker for the IntegratedDynamic org, on the staging cluster.

A GitHub event (a `/claude` comment on an issue or PR) becomes a task. The task runs
`claude -p` in a short-lived Job, with the same managed policy, skills and MCP servers as
the remote sessions (service-claude-remote). The result is posted back on the thread.

## Flow

1. GitHub webhook -> Argo Events EventSource (`github`) -> Sensor.
2. The Sensor publishes the task to a NATS JetStream subject, on a dedicated EventBus in
   this service's namespace.
3. A KEDA ScaledJob (`nats-jetstream` scaler) starts one Job per message, and scales to zero
   when the queue is empty.
4. The Job runs `claude -p` with the task as prompt, using the App token for git and PRs.
5. The Job comments the result on the issue or PR.

## Automatic review

A `pull_request` event with `ready_for_review` (a PR leaves draft) starts a read-only review
with the `pr-review` skill. The review is posted as a comment on the PR. Drafts trigger
nothing. The label and mention triggers are unchanged.

## Rules

- Workers never merge or approve. Main needs an approval, and the App cannot approve its own PR.
- Auth is a `claude setup-token` token from OpenBao (synced by ESO), never a login file.
- Every change goes through an issue and a PR, like service-claude-remote (see its
  docs/AGENTIC_WORKFLOW.md).

## Status

Design only. Work is tracked in the issues.
