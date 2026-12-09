# Sample data

Both files contain the same masked records from a test run (`claude -p ...`) and show the two representations used by this repository:

- `otel-events.json` — a flattened, human-readable view: one object per event with `resource`, `body` and `attributes`. It is convenient for reading and diffing, but it is **not** the raw exporter output.
- `otel-logs.jsonl` — the format written by the Collector's `file/logs` exporter: one line per export batch, containing an OTLP/JSON `resourceLogs` payload. Metrics are written separately to `otel-metrics.jsonl` by the `file/metrics` exporter (`resourceMetrics` payload); they are not included in this sample set.

Attribute values keep their original OTLP types (strings, booleans, integers and doubles). In the OTLP/JSON file these become `stringValue`, `boolValue`, `intValue` (encoded as a string) and `doubleValue`.

All identifiers (session, prompt, message, request and tool IDs) and timestamps are synthetic. They keep the same relationships as the original run (for example, events from one prompt still share a `prompt.id`), but they cannot be linked back to a real session.

The syslog sample includes the resource attributes (`log.source`, `service.name`, etc.) that the `transform/syslog` processor merges into each message.
