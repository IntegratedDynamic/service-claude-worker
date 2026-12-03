#!/bin/sh
# Stage 2 (untrusted): the executor. No secret, no GitHub token, no queue.
# Contract, the only thing an engine has to honour to replace opencode:
#   in   /task/prompt.txt, /task/repo
#   out  /out/events.jsonl, /out/rc
# Always exits 0 so that the publish stage runs and reports the failure.
[ -f /task/prompt.txt ] || { echo "no task"; exit 0; }

export HOME=/tmp/home
mkdir -p "$HOME"
# Never load config or plugins from the cloned repository: a plugin is arbitrary
# code, run at start-up, from a branch anyone can propose.
export OPENCODE_DISABLE_PROJECT_CONFIG=1
export OPENCODE_DISABLE_MODELS_FETCH=1
export OPENCODE_DISABLE_AUTOUPDATE=1
# Not a key: the llm-proxy sidecar replaces it with the real one.
export OPENROUTER_API_KEY=set-by-llm-proxy

# The proxy sidecar may still be starting.
for _ in $(seq 30); do curl -s -o /dev/null "$PROXY_URL/healthz" && break; sleep 1; done

cd /task/repo || { echo 1 > /out/rc; exit 0; }
# --standalone: private server for this run. --title: no second model call for a title.
timeout "${TASK_TIMEOUT:-900}" opencode run --standalone --format json --title task \
  "$(cat /task/prompt.txt)" </dev/null >/out/events.jsonl
rc=$?
echo "$rc" > /out/rc
cat /out/events.jsonl
echo "opencode exit $rc"
exit 0
