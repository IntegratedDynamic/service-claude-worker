# Headless Claude worker: runs `claude -p` once per task (one Job per task, see KEDA ScaledJob).
# Same managed policy, skills and MCP config as the remote sessions (service-claude-remote).
FROM node:22-bookworm-slim

ARG CLAUDE_CODE_VERSION=2.1.333

RUN apt-get update \
 && apt-get install -y --no-install-recommends git curl ca-certificates tini jq unzip \
 && rm -rf /var/lib/apt/lists/* \
 && npm install -g @anthropic-ai/claude-code@${CLAUDE_CODE_VERSION} \
 && npm cache clean --force

# NATS CLI, pinned and checked: takes one task from the CLAUDE_TASKS stream.
ARG NATS_CLI_VERSION=0.5.2
ARG NATS_CLI_SHA256=9dddf92072bba154c11a08165718fb6ee42af1f25ce4f1bb284d2fc141abcff2
RUN curl -fsSL -o /tmp/natscli.zip https://github.com/nats-io/natscli/releases/download/v${NATS_CLI_VERSION}/nats-${NATS_CLI_VERSION}-linux-amd64.zip \
 && echo "${NATS_CLI_SHA256}  /tmp/natscli.zip" | sha256sum -c - \
 && unzip -j -o /tmp/natscli.zip "*/nats" -d /usr/local/bin \
 && rm /tmp/natscli.zip && chmod 0755 /usr/local/bin/nats

# GitHub CLI, pinned and checked: lets the worker read issues, PRs and reviews of the repo.
ARG GH_CLI_VERSION=2.106.0
ARG GH_CLI_SHA256=a476449fa9625413c54a3734eded62e9e480e49f421ff08e7f3b3879c059a033
RUN curl -fsSL -o /tmp/gh.tar.gz https://github.com/cli/cli/releases/download/v${GH_CLI_VERSION}/gh_${GH_CLI_VERSION}_linux_amd64.tar.gz \
 && echo "${GH_CLI_SHA256}  /tmp/gh.tar.gz" | sha256sum -c - \
 && tar -xzf /tmp/gh.tar.gz -C /tmp gh_${GH_CLI_VERSION}_linux_amd64/bin/gh \
 && mv /tmp/gh_${GH_CLI_VERSION}_linux_amd64/bin/gh /usr/local/bin/gh \
 && rm -rf /tmp/gh.tar.gz /tmp/gh_${GH_CLI_VERSION}_linux_amd64 && chmod 0755 /usr/local/bin/gh

# Grafana MCP server, pinned and checked (same release as service-claude-remote).
ARG MCP_GRAFANA_VERSION=2.4.0
ARG MCP_GRAFANA_SHA256=6758ec29de0c300f662a4c74682048e7ab34722515296095928dd0d9c9bfc01f
RUN curl -fsSL -o /tmp/mcp-grafana.tar.gz https://github.com/grafana/mcp-grafana/releases/download/v${MCP_GRAFANA_VERSION}/mcp-grafana_Linux_x86_64.tar.gz \
 && echo "${MCP_GRAFANA_SHA256}  /tmp/mcp-grafana.tar.gz" | sha256sum -c - \
 && tar -xzf /tmp/mcp-grafana.tar.gz -C /usr/local/bin mcp-grafana \
 && rm /tmp/mcp-grafana.tar.gz && chmod 0755 /usr/local/bin/mcp-grafana

COPY gh-app-token.js /usr/local/bin/gh-app-token.js
COPY gh-app-git-credential.sh /usr/local/bin/gh-app-git-credential.sh
COPY run-task.sh /usr/local/bin/run-task.sh
RUN chmod 0755 /usr/local/bin/gh-app-token.js /usr/local/bin/gh-app-git-credential.sh /usr/local/bin/run-task.sh

# Managed policy, memory and MCP config: read-only at runtime, outside the home dir.
RUN mkdir -p /etc/claude-code /usr/local/share/claude-skills
COPY managed-settings.json /etc/claude-code/managed-settings.json
COPY mcp.json /etc/claude-code/managed-mcp.json
COPY CLAUDE.md /etc/claude-code/CLAUDE.md
COPY skills /usr/local/share/claude-skills

# The node user (uid 1000) runs the task; it has no home state of its own.
USER node
WORKDIR /home/node
ENTRYPOINT ["/usr/bin/tini", "--", "/usr/local/bin/run-task.sh"]
