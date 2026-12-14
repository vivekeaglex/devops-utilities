#!/usr/bin/env bash
# Restarts coBank: stops the running app and tunnel on the port (stop.sh), then starts them
# again in this terminal (start.sh). Run it from another terminal than the one running the app.
# The public link changes on every restart (Cloudflare quick tunnels are temporary).
#
# Usage:  bash restart.sh [--port 9001] [--no-tunnel]
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PORT=9001
ARGS=("$@")
while [ $# -gt 0 ]; do
    case "$1" in
        --port) PORT="$2"; shift 2 ;;
        --no-tunnel) shift ;;
        -h|--help) sed -n '2,6p' "$0"; exit 0 ;;
        *) echo "Unknown option: $1" >&2; exit 2 ;;
    esac
done

bash "$HERE/stop.sh" --port "$PORT"
echo ""
exec bash "$HERE/start.sh" "${ARGS[@]}"
