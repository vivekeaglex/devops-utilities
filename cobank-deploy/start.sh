#!/usr/bin/env bash
# Starts the coBank deployable (app.jar + static/ beside this script) on one port and, unless
# --no-tunnel, opens a Cloudflare quick tunnel to it and prints the public trycloudflare.com link.
# Ctrl+C stops the backend and the tunnel together. Shell twin of start.ps1.
#
# Usage:  ./start.sh [--port 9001] [--no-tunnel]
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PORT=9001
TUNNEL=1

while [ $# -gt 0 ]; do
    case "$1" in
        --port) PORT="$2"; shift 2 ;;
        --no-tunnel) TUNNEL=0; shift ;;
        -h|--help) sed -n '2,6p' "$0"; exit 0 ;;
        *) echo "Unknown option: $1" >&2; exit 2 ;;
    esac
done

JAR="$HERE/app.jar"
STATIC="$HERE/static"
[ -f "$JAR" ] || { echo "Missing $JAR: run deploy/build-deployable.sh first" >&2; exit 1; }
[ -f "$STATIC/index.html" ] || { echo "Missing $STATIC/index.html: run deploy/build-deployable.sh first" >&2; exit 1; }

# Datasource settings: KEY=VALUE lines, # for comments; the last uncommented line of a key wins.
if [ -f "$HERE/.env" ]; then
    while IFS= read -r line || [ -n "$line" ]; do
        line="${line%$'\r'}"
        if [[ "$line" =~ ^[[:space:]]*([A-Za-z_][A-Za-z0-9_]*)[[:space:]]*=[[:space:]]*(.*)$ ]]; then
            key="${BASH_REMATCH[1]}"
            val="${BASH_REMATCH[2]}"
            val="${val%"${val##*[![:space:]]}"}"
            val="${val#\"}"; val="${val%\"}"
            export "$key=$val"
        fi
    done < "$HERE/.env"
fi
[ -n "${SPRING_DATASOURCE_URL:-}" ] || {
    echo "SPRING_DATASOURCE_URL is not set: copy .env.example to .env in $HERE and fill in the database settings" >&2; exit 1; }

# Java 21 or newer runs app.jar; say so plainly rather than with a JVM stack trace.
command -v java >/dev/null 2>&1 || {
    echo "Java is not installed or not on PATH: install Java 21+ (e.g. sudo apt install openjdk-21-jre-headless)" >&2; exit 1; }
JAVA_MAJOR="$(java -version 2>&1 | sed -n 's/.*version "\([0-9]*\)\.\{0,1\}\([0-9]*\).*/\1 \2/p' | head -1)"
if [ -n "$JAVA_MAJOR" ]; then
    set -- $JAVA_MAJOR
    MAJOR="$1"; [ "$MAJOR" = "1" ] && MAJOR="$2"
    if [ "$MAJOR" -lt 21 ] 2>/dev/null; then
        echo "Java $MAJOR found ($(command -v java)); coBank needs Java 21 or newer" >&2; exit 1
    fi
fi

TUNNEL_PID=""
PUBLIC_URL=""
ORIGINS="http://localhost:$PORT,http://127.0.0.1:$PORT"

cleanup() {
    [ -n "$TUNNEL_PID" ] && kill "$TUNNEL_PID" 2>/dev/null || true
}
trap cleanup EXIT INT TERM

if [ "$TUNNEL" -eq 1 ]; then
    command -v cloudflared >/dev/null 2>&1 || {
        echo "cloudflared is not installed or not on PATH, or pass --no-tunnel" >&2; exit 1; }
    CF_LOG="$HERE/cloudflared.log"
    rm -f "$CF_LOG"
    echo "Opening Cloudflare quick tunnel to http://localhost:$PORT ..."
    cloudflared tunnel --url "http://localhost:$PORT" --no-autoupdate > "$CF_LOG" 2>&1 &
    TUNNEL_PID=$!
    for _ in $(seq 1 60); do
        PUBLIC_URL="$(grep -o 'https://[a-z0-9-]*\.trycloudflare\.com' "$CF_LOG" 2>/dev/null | head -1 || true)"
        [ -n "$PUBLIC_URL" ] && break
        kill -0 "$TUNNEL_PID" 2>/dev/null || break
        sleep 0.5
    done
    if [ -n "$PUBLIC_URL" ]; then
        ORIGINS="$ORIGINS,$PUBLIC_URL"
        echo "$PUBLIC_URL" > "$HERE/public-url.txt"
    else
        echo "WARN: no tunnel URL yet: see $CF_LOG. The app still starts locally." >&2
    fi
fi

# The page and the API share one origin, so CORS only matters for other callers; the tunnel
# URL is added anyway in case a proxy rewrites the Host header.
export CORS_ALLOWED_ORIGINS="$ORIGINS"

# Spring wants a file: URL; under Git Bash on Windows, java needs C:/... rather than /c/...
STATIC_PATH="$STATIC"
command -v cygpath >/dev/null 2>&1 && STATIC_PATH="$(cygpath -m "$STATIC")"
JAR_PATH="$JAR"
command -v cygpath >/dev/null 2>&1 && JAR_PATH="$(cygpath -m "$JAR")"

echo ""
echo "================================================================="
echo "  Local   : http://localhost:$PORT"
[ -n "$PUBLIC_URL" ] && echo "  Public  : $PUBLIC_URL"
echo "  Swagger : http://localhost:$PORT/swagger-ui.html"
echo "  (the public link may take ~30s after the backend is up to resolve)"
echo "================================================================="
echo ""

java -jar "$JAR_PATH" "--server.port=$PORT" "--spring.web.resources.static-locations=file:$STATIC_PATH/"
