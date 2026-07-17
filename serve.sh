#!/usr/bin/env bash
#
# serve.sh — serve the soundboard locally.
#
# The page fetches audio with XHR and decodes it via the Web Audio API, which
# browsers block over file:// URLs (CORS). So it needs a real HTTP server, even
# though everything is local.
#
# Usage:
#   ./serve.sh [port]        # default 8777
#
set -euo pipefail

PORT="${1:-8777}"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WEB="$HERE/web"

[[ -d "$WEB" ]] || { echo "error: no web/ directory — run ./web-encode.sh first" >&2; exit 1; }

if lsof -ti:"$PORT" >/dev/null 2>&1; then
    echo "error: port $PORT is already in use. Free it with:" >&2
    echo "  lsof -ti:$PORT | xargs kill" >&2
    exit 1
fi

echo "Soundboard → http://127.0.0.1:$PORT"
echo "Ctrl-C to stop."
cd "$WEB"
exec python3 -m http.server "$PORT"
