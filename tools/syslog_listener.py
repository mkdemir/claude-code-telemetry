"""Minimal RFC5424-over-TCP receiver used as a stand-in SIEM for the local demo.

Usage: python3 tools/syslog_listener.py <output-file> [port]   (default port: 5514)
"""
import socketserver
import sys

DEFAULT_PORT = 5514


class Server(socketserver.ThreadingTCPServer):
    allow_reuse_address = True
    daemon_threads = True


def main():
    if len(sys.argv) not in (2, 3):
        print(f"usage: {sys.argv[0]} <output-file> [port]", file=sys.stderr)
        return 2

    try:
        port = int(sys.argv[2]) if len(sys.argv) == 3 else DEFAULT_PORT
    except ValueError:
        print(f"invalid port: {sys.argv[2]!r}", file=sys.stderr)
        return 2

    try:
        out = open(sys.argv[1], "a", buffering=1)
    except OSError as exc:
        print(f"cannot open output file {sys.argv[1]!r}: {exc}", file=sys.stderr)
        return 1

    class Handler(socketserver.StreamRequestHandler):
        def handle(self):
            try:
                for line in self.rfile:
                    out.write(line.decode(errors="replace"))
            except OSError as exc:
                print(f"connection error: {exc}", file=sys.stderr, flush=True)

    try:
        server = Server(("127.0.0.1", port), Handler)
    except OSError as exc:
        print(f"cannot listen on 127.0.0.1:{port}: {exc}", file=sys.stderr)
        return 1

    print(f"listening on 127.0.0.1:{port}", flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()
    return 0


if __name__ == "__main__":
    sys.exit(main())
