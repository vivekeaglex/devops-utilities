#!/usr/bin/env bash
# Stops a running coBank (the java app.jar on the port) and its Cloudflare quick tunnel.
# Only those two are touched: other Java programs and other tunnels keep running.
#
# Usage:  bash stop.sh [--port 9001]
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PORT=9001
while [ $# -gt 0 ]; do
    case "$1" in
        --port) PORT="$2"; shift 2 ;;
        -h|--help) sed -n '2,5p' "$0"; exit 0 ;;
        *) echo "Unknown option: $1" >&2; exit 2 ;;
    esac
done

# Git Bash on Windows: java and cloudflared are Windows processes that ps/kill here cannot see.
if command -v cygpath >/dev/null 2>&1; then
    exec powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$(cygpath -w "$HERE/stop.ps1")" -Port "$PORT"
fi

port_free() {
    if command -v ss >/dev/null 2>&1; then
        ! ss -ltn "sport = :$PORT" 2>/dev/null | grep -q LISTEN
    elif command -v lsof >/dev/null 2>&1; then
        ! lsof -t -iTCP:"$PORT" -sTCP:LISTEN >/dev/null 2>&1
    else
        true
    fi
}

APP_PIDS="$(pgrep -f "app\.jar.*--server\.port=$PORT( |$)" || true)"
TUNNEL_PIDS="$(pgrep -f "cloudflared.*localhost:$PORT( |$|/)" || true)"

if [ -z "$APP_PIDS" ] && [ -z "$TUNNEL_PIDS" ]; then
    echo "coBank is not running on port $PORT."
    exit 0
fi

for pid in $APP_PIDS; do echo "Stopping app (java, port $PORT) (PID $pid)..."; done
for pid in $TUNNEL_PIDS; do echo "Stopping Cloudflare tunnel to port $PORT (PID $pid)..."; done

# Ask politely first (Spring Boot shuts down gracefully on SIGTERM), then insist after 30s.
kill $APP_PIDS $TUNNEL_PIDS 2>/dev/null || true
for _ in $(seq 1 60); do
    ALIVE=""
    for pid in $APP_PIDS $TUNNEL_PIDS; do kill -0 "$pid" 2>/dev/null && ALIVE="$ALIVE $pid"; done
    [ -z "$ALIVE" ] && break
    sleep 0.5
done
if [ -n "${ALIVE:-}" ]; then
    echo "Still running after 30s, forcing:$ALIVE"
    kill -9 $ALIVE 2>/dev/null || true
    sleep 1
fi

rm -f "$HERE/public-url.txt"
if port_free; then
    echo "coBank stopped (port $PORT is free)."
else
    echo "WARN: port $PORT is still in use." >&2
    exit 1
fi
