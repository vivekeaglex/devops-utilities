#!/usr/bin/env bash
# Builds one deployable folder holding the backend jar and the built frontend
# (shell twin of build-deployable.ps1, for Linux/macOS servers and Git Bash).
#
#   deploy/out/cobank/
#     app.jar     Spring Boot API (cbsapi)
#     static/     built coBankFrontend, served by the same jar on the same port
#     start.sh    starts the jar and, unless --no-tunnel, a Cloudflare quick tunnel
#     start.ps1   the same for Windows PowerShell (start.bat wraps it for cmd / double-click)
#     README.md, .env.example, Dockerfile
#     .env        datasource settings copied from the backend .env (stays local: never share it)
#
#   deploy/out/cobank-<yyyyMMdd-HHmm>.zip (or .tar.gz)   the same folder without .env and logs:
#                                                        the package to hand to another machine
#
# The frontend is built with VITE_API_BASE_URL=/api/v1, so the browser calls the API on the
# origin it loaded the page from: one port locally, one trycloudflare.com link publicly.
#
# Usage:  build-deployable.sh [--frontend-dir ../coBankFrontend] [--skip-backend] [--skip-frontend]
#         (set BACKEND_DIR to your coBankBackend checkout; default /c/vc/github/coBankBackend)
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BACKEND_DIR="${BACKEND_DIR:-/c/vc/github/coBankBackend}"
FRONTEND_DIR="$BACKEND_DIR/../coBankFrontend"
SKIP_BACKEND=0
SKIP_FRONTEND=0

while [ $# -gt 0 ]; do
    case "$1" in
        --frontend-dir) FRONTEND_DIR="$2"; shift 2 ;;
        --skip-backend) SKIP_BACKEND=1; shift ;;
        --skip-frontend) SKIP_FRONTEND=1; shift ;;
        -h|--help) sed -n '2,15p' "$0"; exit 0 ;;
        *) echo "Unknown option: $1" >&2; exit 2 ;;
    esac
done

FRONTEND_DIR="$(cd "$FRONTEND_DIR" && pwd)"
OUT_DIR="$SCRIPT_DIR/out/cobank"
mkdir -p "$OUT_DIR"

if [ "$SKIP_BACKEND" -eq 0 ]; then
    echo "[1/3] Building backend (mvnw package, tests skipped)..."
    (cd "$BACKEND_DIR" && sh ./mvnw -B -q -DskipTests package)
    JAR="$(ls -S "$BACKEND_DIR"/cbsapi/target/*.jar 2>/dev/null | grep -v -e '\.original$' -e '-plain\.jar$' | head -1 || true)"
    [ -n "$JAR" ] || { echo "No runnable jar in cbsapi/target" >&2; exit 1; }
    cp "$JAR" "$OUT_DIR/app.jar"
    echo "      app.jar <- $(basename "$JAR")"
fi

if [ "$SKIP_FRONTEND" -eq 0 ]; then
    echo "[2/3] Building frontend (vite build, API at /api/v1)..."
    (
        cd "$FRONTEND_DIR"
        [ -d node_modules ] || npm install --no-audit --no-fund
        # The API base goes in through a throwaway env file for a "deploy" mode, not an
        # environment variable: Git Bash rewrites a leading-slash value such as /api/v1 into
        # C:/Program Files/Git/api/v1 when it hands the environment to node. .env.deploy.local
        # outranks the frontend's own .env files and is gitignored there (.env.*).
        unset VITE_API_BASE_URL
        DEPLOY_ENV="$FRONTEND_DIR/.env.deploy.local"
        trap 'rm -f "$DEPLOY_ENV"' EXIT
        printf 'VITE_API_BASE_URL=/api/v1\n' > "$DEPLOY_ENV"
        npx vite build --mode deploy --outDir "$OUT_DIR/static" --emptyOutDir
    )
    # The built app must call /api/v1 on its own origin; anything else (a rewritten path, a
    # host from the frontend's .env) would break every call from the deployed page.
    if ! grep -q '"/api/v1"' "$OUT_DIR"/static/assets/*.js; then
        echo "ERROR: built frontend does not use /api/v1 as its API base:" >&2
        grep -o '"[^"]*api/v1"' "$OUT_DIR"/static/assets/*.js | head -3 >&2 || true
        exit 1
    fi
fi

echo "[3/4] Packaging start scripts, README and settings..."
for f in start.sh start.ps1 start.bat stop.sh stop.ps1 stop.bat restart.sh restart.ps1 restart.bat README.md .env.example Dockerfile; do
    cp "$SCRIPT_DIR/$f" "$OUT_DIR/"
done
chmod +x "$OUT_DIR/start.sh" "$OUT_DIR/stop.sh" "$OUT_DIR/restart.sh"
if [ -f "$BACKEND_DIR/.env" ]; then
    cp "$BACKEND_DIR/.env" "$OUT_DIR/.env"
else
    echo "WARN: no $BACKEND_DIR/.env: put SPRING_DATASOURCE_URL/USERNAME/PASSWORD in $OUT_DIR/.env before starting." >&2
fi

# The shareable archive leaves out .env (database password), logs and the last tunnel link.
echo "[4/4] Creating shareable archive (no .env, no logs)..."
STAMP="$(date +%Y%m%d-%H%M)"
WIN_TAR="/c/Windows/System32/tar.exe"
(
    cd "$SCRIPT_DIR/out"
    if command -v zip >/dev/null 2>&1; then
        ARCHIVE="cobank-$STAMP.zip"
        zip -qr "$ARCHIVE" cobank -x 'cobank/.env' 'cobank/*.log' 'cobank/public-url.txt'
    elif [ -x "$WIN_TAR" ]; then
        # Git Bash on Windows: the system bsdtar writes zip files.
        ARCHIVE="cobank-$STAMP.zip"
        "$WIN_TAR" -a -c -f "$ARCHIVE" --exclude 'cobank/.env' --exclude '*.log' --exclude 'cobank/public-url.txt' cobank
    else
        ARCHIVE="cobank-$STAMP.tar.gz"
        tar -czf "$ARCHIVE" --exclude 'cobank/.env' --exclude '*.log' --exclude 'cobank/public-url.txt' cobank
    fi
    echo "$SCRIPT_DIR/out/$ARCHIVE" > "$SCRIPT_DIR/out/.last-package"
)
PACKAGE="$(cat "$SCRIPT_DIR/out/.last-package")"
rm -f "$SCRIPT_DIR/out/.last-package"

echo ""
echo "Deployable ready: $OUT_DIR"
echo "Start it (with a public Cloudflare link):  $OUT_DIR/start.sh"
echo "Local only:                                $OUT_DIR/start.sh --no-tunnel"
echo "Shareable package (for any machine):       $PACKAGE ($(du -m "$PACKAGE" | cut -f1) MB)"
