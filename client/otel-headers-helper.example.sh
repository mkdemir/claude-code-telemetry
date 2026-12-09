#!/usr/bin/env bash
# Example otelHeadersHelper for Claude Code.
#
# Claude Code runs this script and expects a JSON object of HTTP headers with
# string values on stdout, for example: {"Authorization":"Bearer <token>"}
#
# Install:
#   install -m 0755 client/otel-headers-helper.example.sh /usr/local/bin/claude-otel-headers.sh
#
# Then add the following to the managed settings file:
#   "otelHeadersHelper": "/usr/local/bin/claude-otel-headers.sh"
#
# The token is read from CLAUDE_OTEL_TOKEN, or from /etc/claude-code/otel-token
# when the environment variable is not set.
set -euo pipefail

token=${CLAUDE_OTEL_TOKEN:-}
if [ -z "$token" ] && [ -r /etc/claude-code/otel-token ]; then
  token=$(tr -d '\r\n' < /etc/claude-code/otel-token)
fi
if [ -z "$token" ]; then
  echo "claude-otel-headers: set CLAUDE_OTEL_TOKEN or create /etc/claude-code/otel-token" >&2
  exit 1
fi

python3 - "$token" <<'PY'
import json
import sys

print(json.dumps({"Authorization": "Bearer " + sys.argv[1]}))
PY
