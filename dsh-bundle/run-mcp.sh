#!/usr/bin/env bash
# DSH MCP launcher for Muse2Grid (fork bundle).
#
# Portable: no machine-specific paths are baked in. The muse2grid checkout
# (backend + .venv + mcp_server.py) is located via, in order:
#   1. $MUSE2GRID_HOME
#   2. the parent of this script's directory (running from a checkout)
#   3. the pointer file ~/.dsh/muse2grid-home (first line = checkout path)
#   4. common checkout locations under $HOME
# If the backend (default http://127.0.0.1:18610) does not answer /healthz,
# it is started detached (log: ${TMPDIR:-/tmp}/muse2grid-backend.log) and
# probed for up to ~15s before the MCP server is exec'd. Set
# MUSE2GRID_NO_AUTOSTART=1 to disable auto-start.
# NOTE: stdout is the MCP protocol channel; all diagnostics go to stderr.
set -euo pipefail

SOURCE="$0"
while [ -L "$SOURCE" ]; do
  DIR="$(cd "$(dirname "$SOURCE")" && pwd)"
  SOURCE="$(readlink "$SOURCE")"
  case "$SOURCE" in /*) ;; *) SOURCE="$DIR/$SOURCE" ;; esac
done
SCRIPT_DIR="$(cd "$(dirname "$SOURCE")" && pwd)"

is_checkout() { [ -n "$1" ] && [ -f "$1/mcp_server.py" ] && [ -x "$1/.venv/bin/python" ]; }

ROOT=""
POINTER=""
if [ -f "$HOME/.dsh/muse2grid-home" ]; then
  IFS= read -r POINTER < "$HOME/.dsh/muse2grid-home" || true
fi
# An explicit MUSE2GRID_HOME is authoritative; otherwise probe candidates.
if [ -n "${MUSE2GRID_HOME:-}" ]; then
  CANDIDATES=("$MUSE2GRID_HOME")
else
  CANDIDATES=("$SCRIPT_DIR/.." "$POINTER" \
              "$HOME/Desktop/dsh/release/muse2grid" "$HOME/muse2grid" \
              "$HOME/Desktop/muse2grid")
fi
for cand in "${CANDIDATES[@]}"; do
  if is_checkout "$cand"; then ROOT="$(cd "$cand" && pwd)"; break; fi
done
if [ -z "$ROOT" ]; then
  echo "muse2grid: cannot locate checkout (need mcp_server.py + .venv/bin/python)." >&2
  echo "Set MUSE2GRID_HOME or write the checkout path to ~/.dsh/muse2grid-home." >&2
  exit 1
fi

export MUSE2API_HOME="$ROOT"
export MUSE2API_URL="${MUSE2API_URL:-http://127.0.0.1:18610}"
export PYTHONUTF8=1
export PYTHONUNBUFFERED=1
export NO_PROXY="127.0.0.1,localhost,::1"
export no_proxy="127.0.0.1,localhost,::1"

probe() { curl -fsS --max-time 2 "$MUSE2API_URL/healthz" >/dev/null 2>&1; }

if [ "${MUSE2GRID_NO_AUTOSTART:-}" != "1" ] && ! probe; then
  # Only auto-start a local backend; a remote MUSE2API_URL is left alone.
  HOSTPORT="${MUSE2API_URL#*://}"; HOSTPORT="${HOSTPORT%%/*}"
  HOST="${HOSTPORT%%:*}"; PORT="${HOSTPORT##*:}"
  case "$HOST" in
    127.0.0.1|localhost|::1)
      LOCK="${TMPDIR:-/tmp}/muse2grid-backend.lock.d"
      # Clear a stale lock left by a crashed launcher (>120s old).
      if [ -d "$LOCK" ]; then
        LOCK_MTIME="$(stat -f %m "$LOCK" 2>/dev/null || stat -c %Y "$LOCK" 2>/dev/null || echo 0)"
        if [ $(( $(date +%s) - LOCK_MTIME )) -gt 120 ]; then rmdir "$LOCK" 2>/dev/null || true; fi
      fi
      LOCK_HELD=0
      if mkdir "$LOCK" 2>/dev/null; then
        LOCK_HELD=1
        echo "muse2grid: backend not answering, starting on $HOST:$PORT (log: ${TMPDIR:-/tmp}/muse2grid-backend.log)" >&2
        # Detach fully: the subshell must not hold the MCP stdio pipes
        # or stay alive as the backend's parent.
        ( cd "$ROOT" || exit 1
          nohup "$ROOT/.venv/bin/python" -m uvicorn app:app \
            --host 127.0.0.1 --port "$PORT" \
            >>"${TMPDIR:-/tmp}/muse2grid-backend.log" 2>&1 </dev/null & ) \
          >/dev/null 2>&1 </dev/null
      else
        echo "muse2grid: backend start already in progress, waiting" >&2
      fi
      for _ in $(seq 1 30); do probe && break; sleep 0.5; done
      probe || echo "muse2grid: backend still not answering $MUSE2API_URL/healthz; starting MCP anyway" >&2
      # Release before exec (an EXIT trap would not survive exec).
      if [ "$LOCK_HELD" = "1" ]; then rmdir "$LOCK" 2>/dev/null || true; fi
      ;;
    *)
      echo "muse2grid: $MUSE2API_URL not answering and not local; not auto-starting" >&2
      ;;
  esac
fi

exec "$ROOT/.venv/bin/python" -u "$ROOT/mcp_server.py" "$@"
