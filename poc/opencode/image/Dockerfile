# Executor image of the opencode PoC (#46): the opencode binary and nothing else of ours.
# No token, no script: the chart mounts agent.sh and the managed config.
FROM debian:bookworm-slim

ARG OPENCODE_VERSION=2.4.4
ARG OPENCODE_SHA256=c70a43cb2fbbf9724aaba2c7fa47124f5af434f382083fab01508e08ed51c93c
ARG TARGETARCH_SUFFIX=x64

RUN apt-get update \
 && apt-get install -y --no-install-recommends git curl ca-certificates jq ripgrep tini \
 && rm -rf /var/lib/apt/lists/* \
 && curl -fsSL -o /tmp/opencode.tar.gz https://github.com/anomalyco/opencode/releases/download/v${OPENCODE_VERSION}/opencode-linux-${TARGETARCH_SUFFIX}.tar.gz \
 && echo "${OPENCODE_SHA256}  /tmp/opencode.tar.gz" | sha256sum -c - \
 && tar -xzf /tmp/opencode.tar.gz -C /usr/local/bin opencode \
 && rm /tmp/opencode.tar.gz \
 && useradd --uid 1000 --create-home agent \
 && opencode --version

USER 1000
WORKDIR /home/agent
ENTRYPOINT ["/usr/bin/tini", "--"]
