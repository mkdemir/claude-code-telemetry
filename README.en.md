# Claude Code Telemetry → SIEM

**English** | [Türkçe](README.md)

![Claude Code Telemetry → SIEM](assets/cover-github.png)

A reference integration that forwards Claude Code activity (prompts, model responses, tool and command calls, cost, errors) to a SIEM. It is built on Claude Code's **built-in OpenTelemetry support** and the standard **OpenTelemetry Collector**.

![Workflow Diagram](assets/workflow-diagram.svg)

```
Claude Code ──OTLP──► OpenTelemetry Collector ──► SIEM
(managed settings)    ├─ optional masking          (syslog RFC5424, HTTP event collector,
                      ├─ enrichment                 OTLP or JSON file)
                      └─ batching
```

## Contents

| Path | Description |
|---|---|
| `client/managed-settings.json` | Enterprise client configuration for production |
| `client/demo-env.sh` | Environment variables for the local demo |
| `client/otel-headers-helper.example.sh` | Example `otelHeadersHelper` script for dynamic OTLP authentication |
| `collector/otelcol-config.yaml` | Production Collector template |
| `collector/otelcol-config.demo.yaml` | Local demo Collector configuration |
| `collector/docker-compose.yaml` | Run the Collector as a container |
| `collector/logrotate.conf` | Example logrotate configuration for the `file/logs` and `file/metrics` outputs |
| `tools/syslog_listener.py` | Stand-in SIEM receiver for the demo (syslog, TCP 5514) |
| `samples/` | Masked sample records: flattened view (`otel-events.json`) and real `file/logs` output (`otel-logs.jsonl`) |
| `demo.sh` | End-to-end demo script |

## Quick start

Requirements: Linux or macOS (amd64/arm64), Python 3, `curl`, Claude Code.

Tested with: Claude Code 2.1.337, otelcol-contrib 0.166.0.

```bash
./demo.sh setup     # download the official otelcol-contrib release and verify its checksum
./demo.sh start     # start the Collector and the test SIEM receiver
./demo.sh prompt    # run a Claude Code call with telemetry enabled
./demo.sh show      # list the events received by the SIEM
./demo.sh stop
```

To see a denied action, ask for a command that is not allowed:

```bash
./demo.sh prompt "Run 'ls /etc' and reply in one word."
```

<details>
<summary>Running manually without the script</summary>

In three terminals, from the repository root:

```bash
# 1) Test SIEM receiver
mkdir -p collector/out && python3 tools/syslog_listener.py collector/out/siem-syslog.log

# 2) Collector
./bin/otelcol-contrib --config collector/otelcol-config.demo.yaml

# 3) Claude Code
source client/demo-env.sh
claude -p "Run 'uname -s' and reply in one word." --allowedTools "Bash(uname:*)"
```

Output is written to `collector/out/`: `otel-logs.jsonl` (logs, OTLP/JSON), `otel-metrics.jsonl` (metrics, OTLP/JSON) and `siem-syslog.log` (records received by the syslog receiver). The syslog exporter does not carry metrics, so metrics are written to a separate file. Collector and receiver logs are in `otelcol.log` and `syslog_listener.log`; on a failed start, `./demo.sh start` points to these files.
</details>

## Collected data

Every event carries these context fields: `session.id`, `prompt.id`, `user.id`, `user.email`, `user.account_uuid`, `organization.id`, `terminal.type` and `event.timestamp`. `prompt.id` links all events produced by the same prompt. Custom tags can be added with `OTEL_RESOURCE_ATTRIBUTES`.

| Event | Content |
|---|---|
| `user_prompt` | Prompt length; the text when `OTEL_LOG_USER_PROMPTS=1` |
| `assistant_response` | Response length and model; the text when `OTEL_LOG_ASSISTANT_RESPONSES=1` |
| `tool_decision` | Tool name, `accept`/`reject`, decision source, permission mode |
| `tool_result` | Success, duration, error type; full command and parameters when `OTEL_LOG_TOOL_DETAILS=1` |
| `api_request`, `api_error` | Model, token counts, cost, duration, HTTP status |
| `permission_mode_changed`, `mcp_server_connection`, `auth`, `plugin_loaded`, `hook_execution_*` | Security and compliance context |

Metrics: `claude_code.session.count`, `claude_code.token.usage`, `claude_code.cost.usage`, `claude_code.lines_of_code.count`, `claude_code.commit.count`, `claude_code.pull_request.count`, `claude_code.code_edit_tool.decision`, `claude_code.active_time.total`.

**Content logging is off by default.** Content logging means recording the actual text of events, not just their metadata: for example the prompt text instead of only `prompt_length`, or the full command instead of only `tool_name` and `duration_ms`. Prompt, response and command contents are recorded only when the corresponding `OTEL_LOG_*` variables are explicitly enabled. Most content-based detections (e.g. `curl | sh`, secrets pasted into prompts) require it. Content is truncated at about 60 KB. Extended thinking content is never exported.

> **Note:** The "off by default" behaviour applies when the `OTEL_LOG_*` variables are not defined at all. The `client/managed-settings.json` example in this repo deliberately keeps content logging **enabled** so that content-based detections can work (`OTEL_LOG_USER_PROMPTS`, `OTEL_LOG_ASSISTANT_RESPONSES`, `OTEL_LOG_TOOL_DETAILS` = `1`). If you do not want content logging in production, set these values to `0` or remove the lines.

See the official documentation for all fields and events: [Monitoring](https://code.claude.com/docs/en/monitoring-usage).

## Production deployment

1. **Collector:** Configure the SIEM destination in `collector/otelcol-config.yaml`, then run the Collector; `docker compose -f collector/docker-compose.yaml up -d` is enough for a single node. That command starts a single container and therefore does not provide high availability; if you need HA, run multiple Collector replicas with the same configuration (e.g. a Kubernetes Deployment/StatefulSet or several hosts) behind a load balancer. The container runs as UID 10001, so create `collector/out` first and make it writable for that user. The `file/logs` and `file/metrics` outputs use `append: true` so restarts do not truncate them; rotate them outside the Collector with `copytruncate`, as in the `collector/logrotate.conf` example. The syslog exporter does not carry metrics, so add an OTLP-capable exporter such as `otlphttp/metrics` to the metrics pipeline to send them to the SIEM. The template's OTLP receivers have no TLS or authentication; enable both before exposing them (see the comment in the config).
2. **Client:** Update the endpoint in `client/managed-settings.json` and distribute it via MDM or GPO (`/etc/claude-code/managed-settings.json` on Linux). Users cannot override managed settings, and project-level settings files cannot change the telemetry destination.
3. **Authentication:** Use `OTEL_EXPORTER_OTLP_HEADERS` for static headers. If you need dynamic tokens, install `client/otel-headers-helper.example.sh` as e.g. `/usr/local/bin/claude-otel-headers.sh` and add `"otelHeadersHelper": "/usr/local/bin/claude-otel-headers.sh"` to the managed settings file. The template does not include that line; the script reads the token from `CLAUDE_OTEL_TOKEN` or `/etc/claude-code/otel-token` and returns a valid JSON object. mTLS is also supported.
4. **Verification:** Run `/status` in Claude Code and check the Telemetry row. For troubleshooting, use `claude --debug-file <file>`.

> **Note:** The Collector's syslog exporter reads RFC5424 fields from log attributes. Without the `transform/syslog` processor, syslog messages are sent empty. The processor also merges resource attributes into log attributes, so source tags such as `log.source` appear in the message.

## Example detections

| Scenario | Condition |
|---|---|
| Remote script execution | `tool_result`, `tool_name=Bash`, `tool_parameters` contains `curl … \| sh` |
| Permission checks disabled | `permission_mode_changed`, `to_mode=bypassPermissions` |
| Secret leaked in a prompt | `user_prompt`, `prompt` matches a key or private key pattern |
| Unapproved MCP server | `mcp_server_connection`, `status=connected`, server not on the allowlist |
| Repeated denials | Many `tool_decision decision=reject` in one session within a short time |
| Cost anomaly | Daily `cost_usd` per user exceeds a threshold |

## Security and privacy

Prompt and command contents may include source code, secrets and personal data. Before enabling content logging:

- Complete a privacy assessment (GDPR or local equivalent) and inform users.
- Define retention, access control and encryption.
- `user.email` is forwarded in plain text so that SIEM analysts can attribute activity to a user. To hash or drop it, or other unneeded fields, enable the commented `attributes/pii` processor in `collector/otelcol-config.yaml`. The `hash` action is unsalted SHA-256: anyone who knows or guesses an email address can match it to its hash. Use `delete` when real anonymisation is required.

## References

- [Claude Code: Monitoring](https://code.claude.com/docs/en/monitoring-usage)
- [Claude Code: Settings](https://code.claude.com/docs/en/settings)
- [anthropics/claude-code-monitoring-guide](https://github.com/anthropics/claude-code-monitoring-guide)
- [OpenTelemetry Collector](https://opentelemetry.io/docs/collector/)

## License

[MIT](LICENSE)
