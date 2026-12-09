#!/usr/bin/env bash
# End-to-end demo: Claude Code -> OpenTelemetry Collector -> test SIEM (syslog)
# Usage: ./demo.sh setup | start | prompt ["text"] | show | stop
set -euo pipefail
cd "$(dirname "$0")"

OTELCOL_VERSION=0.166.0
BIN=./bin/otelcol-contrib
OUT=./collector/out

is_alive() {
  [ -f "$1" ] && kill -0 "$(cat "$1")" 2>/dev/null
}

port_open() {
  python3 -I - "$1" "$2" <<'PY'
import socket
import sys

sock = socket.socket()
sock.settimeout(0.5)
try:
    sock.connect((sys.argv[1], int(sys.argv[2])))
except OSError:
    sys.exit(1)
finally:
    sock.close()
PY
}

stop_demo() {
  for p in "$OUT"/*.pid; do
    [ -f "$p" ] || continue
    kill "$(cat "$p")" 2>/dev/null || true
    rm -f "$p"
  done
  pkill -f "otelcol-config.demo.yaml" 2>/dev/null || true
  pkill -f "tools/syslog_listener.py" 2>/dev/null || true
}

fail_start() {
  echo "$1" >&2
  stop_demo
  exit 1
}

case "${1:-}" in
  setup)
    os=$(uname -s | tr '[:upper:]' '[:lower:]')
    arch=$(uname -m); case "$arch" in x86_64) arch=amd64 ;; aarch64) arch=arm64 ;; esac
    file=otelcol-contrib_${OTELCOL_VERSION}_${os}_${arch}.tar.gz
    url=https://github.com/open-telemetry/opentelemetry-collector-releases/releases/download/v$OTELCOL_VERSION
    mkdir -p bin && cd bin
    curl -fsSLO "$url/$file" && curl -fsSLO "$url/$file.sha256"
    expected=$(awk '{print $1}' "$file.sha256")
    actual=$( (command -v sha256sum >/dev/null && sha256sum "$file" || shasum -a 256 "$file") | awk '{print $1}')
    [ "$expected" = "$actual" ] || { echo "Checksum mismatch for $file" >&2; exit 1; }
    tar xzf "$file" otelcol-contrib && rm -f "$file" "$file.sha256"
    ./otelcol-contrib --version ;;

  start)
    [ -x "$BIN" ] || { echo "Collector binary not found: $BIN (run ./demo.sh setup first)" >&2; exit 1; }
    if is_alive "$OUT/listener.pid" || is_alive "$OUT/otelcol.pid"; then
      echo "Demo is already running; run ./demo.sh stop first." >&2
      exit 1
    fi
    mkdir -p "$OUT"; : > "$OUT/siem-syslog.log"
    nohup python3 -I tools/syslog_listener.py "$OUT/siem-syslog.log" > "$OUT/syslog_listener.log" 2>&1 & echo $! > "$OUT/listener.pid"
    nohup "$BIN" --config collector/otelcol-config.demo.yaml > "$OUT/otelcol.log" 2>&1 & echo $! > "$OUT/otelcol.pid"

    ready=0; i=0
    while [ "$i" -lt 20 ]; do
      if grep -q "Everything is ready" "$OUT/otelcol.log" 2>/dev/null; then ready=1; break; fi
      if ! is_alive "$OUT/otelcol.pid"; then break; fi
      sleep 0.5; i=$((i + 1))
    done
    [ "$ready" -eq 1 ] || fail_start "Collector failed to start, see $OUT/otelcol.log"

    listener_ready=0; i=0
    while [ "$i" -lt 20 ]; do
      if is_alive "$OUT/listener.pid" && port_open 127.0.0.1 5514; then listener_ready=1; break; fi
      sleep 0.25; i=$((i + 1))
    done
    [ "$listener_ready" -eq 1 ] || fail_start "Syslog listener failed to start on 127.0.0.1:5514, see $OUT/syslog_listener.log"

    echo "Collector listening on 127.0.0.1:4317/4318, test SIEM on 127.0.0.1:5514." ;;

  prompt)
    source client/demo-env.sh
    claude -p "${2:-Run the bash command 'uname -s' and reply in one word.}" --allowedTools "Bash(uname:*)"
    echo "Waiting for telemetry export..."; sleep 8 ;;

  show)
    echo "== Events received by the SIEM =="
    awk '{print $2, $6}' "$OUT/siem-syslog.log" | tail -20
    echo; echo "== Latest prompt / tool call / response =="
    grep -E " (user_prompt|tool_result|tool_decision|assistant_response) " "$OUT/siem-syslog.log" | tail -4 \
      | python3 -I -c 'import sys, json
for line in sys.stdin:
    a = json.loads(line[line.index("{"):])
    keys = ("prompt", "tool_parameters", "decision", "success", "duration_ms", "response")
    print(a["event.name"], {k: a[k] for k in keys if k in a})' ;;

  stop)
    stop_demo
    echo "Stopped." ;;

  *)
    echo "Usage: $0 setup | start | prompt [\"text\"] | show | stop"; exit 1 ;;
esac
