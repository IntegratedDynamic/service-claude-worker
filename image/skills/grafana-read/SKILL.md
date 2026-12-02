---
name: grafana-read
description: "Read-only checks of the cluster's observability through the Grafana MCP server: dashboards, Prometheus and Loki queries, alerts. Use when asked how a service or the cluster is doing."
---

# Read Grafana

The `grafana` MCP server is connected in your session (`claude mcp list` shows it). Its token is a Viewer token: reads work, writes are refused with 403. Do not try to create or change dashboards, alerts, or data sources. That is a management decision.

Good checks:
- List dashboards, then open the relevant one, instead of guessing a PromQL query.
- For a service: its error rate and latency panels, and the matching Loki logs for the same time window.
- For the cluster: the node and pod panels, and firing alerts.

Report what you saw, with the dashboard name and the time window. Say when a number is from a panel and when it is from your own query. If the MCP server is not connected, say so and stop: do not read the token from the environment to call Grafana by hand.
