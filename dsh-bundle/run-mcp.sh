#!/usr/bin/env bash
# DSH MCP launcher for Muse2Grid (fork bundle 1.2.0).
#
# Portable: no machine-specific paths are baked in. The muse2grid checkout
# (backend + .venv + mcp_server.py) is located via, in order:
#   1. $MUSE2GRID_HOME
#   2. the parent of this script's directory (running from a checkout)
#   3. the pointer file ~/.dsh/muse2grid-home (first line = checkout path)
#   4. common checkout locations under $HOME
# If the backend (default http://127.0.0.1:18610) does not answer /healthz,
# it is started detached (log: ${TMPDIR:-/tmp}/muse2grid-backend.log,
# rotated at 5MB, pid in muse2grid-backend.pid) and probed for up to ~15s
# before the MCP server is exec'd. Set MUSE2GRID_NO_AUTOSTART=1 to disable.
# Probing uses the checkout venv python (no curl dependency) and checks the
# healthz identity: a stale backend or a foreign process on the port only
# earns a stderr warning -- nothing is ever killed automatically.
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
  echo "Installing the DSH plugin alone is not enough; bootstrap the backend checkout:" >&2
  echo "  1. git clone https://github.com/546148471/muse2grid.git ~/muse2grid" >&2
  echo "  2. cd ~/muse2grid && ./setup.sh        # or: $SCRIPT_DIR/bootstrap.sh ~/muse2grid" >&2
  echo "  3. mkdir -p ~/.dsh && echo ~/muse2grid > ~/.dsh/muse2grid-home" >&2
  exit 1
fi

export MUSE2API_HOME="$ROOT"
export MUSE2API_URL="${MUSE2API_URL:-http://127.0.0.1:18610}"
# In-app check/upgrade must target this fork, never upstream (would
# overwrite local divergences). Respect an explicit override.
export MUSE2API_REPOSITORY="${MUSE2API_REPOSITORY:-546148471/muse2grid}"
export PYTHONUTF8=1
export PYTHONUNBUFFERED=1
export NO_PROXY="127.0.0.1,localhost,::1"
export no_proxy="127.0.0.1,localhost,::1"

LOG="${TMPDIR:-/tmp}/muse2grid-backend.log"
PIDFILE="${TMPDIR:-/tmp}/muse2grid-backend.pid"

# probe_identity: prints "service<TAB>version<TAB>bundle_version<TAB>commit"
# for a /healthz 200, nothing otherwise. Venv python, no curl needed.
probe_identity() {
  "$ROOT/.venv/bin/python" - "$MUSE2API_URL/healthz" <<'PY' 2>/dev/null || true
import json, sys, urllib.request
try:
    with urllib.request.urlopen(sys.argv[1], timeout=2) as r:
        data = json.load(r)
    if data.get("status") == "ok":
        print("\t".join(str(data.get(k) or "") for k in
                        ("service", "version", "bundle_version", "commit")))
except Exception:
    pass
PY
}

check_identity() {
  # $1 = probe_identity output. Warn-only on stale/foreign backend.
  local svc _ver bundle commit head want_bundle
  IFS="$(printf '\t')" read -r svc _ver bundle commit <<EOF
$1
EOF
  if [ -z "$svc" ]; then
    echo "muse2grid: WARNING backend on $MUSE2API_URL answers /healthz without identity (pre-1.2.0 backend or foreign process); reusing it, not killing anything. Restart it to pick up bundle 1.2.0." >&2
    return
  fi
  if [ "$svc" != "muse2grid" ]; then
    echo "muse2grid: WARNING port occupant on $MUSE2API_URL identifies as '$svc', not muse2grid; not auto-starting, MCP calls will fail until the port is freed." >&2
    return
  fi
  head="$(git -C "$ROOT" rev-parse HEAD 2>/dev/null || true)"
  if [ -n "$commit" ] && [ -n "$head" ] && [ "$commit" != "$head" ]; then
    echo "muse2grid: WARNING running backend commit ${commit:0:7} != checkout HEAD ${head:0:7} (stale backend reused; restart it to update, nothing was killed)." >&2
  fi
  want_bundle="$("$ROOT/.venv/bin/python" -c 'import json,sys; print(json.load(open(sys.argv[1])).get("version",""))' "$SCRIPT_DIR/package.json" 2>/dev/null || true)"
  if [ -n "$bundle" ] && [ -n "$want_bundle" ] && [ "$bundle" != "$want_bundle" ]; then
    echo "muse2grid: WARNING running backend bundle_version $bundle != installed bundle $want_bundle (stale backend reused)." >&2
  fi
}

IDENTITY="$(probe_identity)"
if [ -n "$IDENTITY" ]; then
  check_identity "$IDENTITY"
elif [ "${MUSE2GRID_NO_AUTOSTART:-}" != "1" ]; then
  # Parse host/port incl. bracketed IPv6: http://[::1]:18610
  HOSTPORT="${MUSE2API_URL#*://}"; HOSTPORT="${HOSTPORT%%/*}"
  case "$HOSTPORT" in
    \[*\]:*) HOST="${HOSTPORT%%]:*}"; HOST="${HOST#[}"; PORT="${HOSTPORT##*:}" ;;
    \[*\])   HOST="${HOSTPORT#[}"; HOST="${HOST%]}"; PORT="18610" ;;
    *:*)     HOST="${HOSTPORT%%:*}"; PORT="${HOSTPORT##*:}" ;;
    *)       HOST="$HOSTPORT"; PORT="18610" ;;
  esac
  case "$HOST" in
    127.0.0.1|localhost) BIND="127.0.0.1" ;;
    ::1)                 BIND="::1" ;;
    *)                   BIND="" ;;
  esac
  if [ -n "$BIND" ]; then
    LOCK="${TMPDIR:-/tmp}/muse2grid-backend.lock.d"
    if [ -d "$LOCK" ]; then
      LOCK_MTIME="$(stat -f %m "$LOCK" 2>/dev/null || stat -c %Y "$LOCK" 2>/dev/null || echo 0)"
      if [ $(( $(date +%s) - LOCK_MTIME )) -gt 120 ]; then rmdir "$LOCK" 2>/dev/null || true; fi
    fi
    LOCK_HELD=0
    if mkdir "$LOCK" 2>/dev/null; then
      LOCK_HELD=1
      # Rotate an oversized log before appending forever.
      if [ -f "$LOG" ]; then
        LOG_SIZE="$(stat -f %z "$LOG" 2>/dev/null || stat -c %s "$LOG" 2>/dev/null || echo 0)"
        if [ "$LOG_SIZE" -gt 5242880 ]; then mv -f "$LOG" "$LOG.1" 2>/dev/null || true; fi
      fi
      echo "muse2grid: backend not answering, starting on $BIND:$PORT (log: $LOG)" >&2
      ( cd "$ROOT" || exit 1
        nohup "$ROOT/.venv/bin/python" -m uvicorn app:app \
          --host "$BIND" --port "$PORT" \
          >>"$LOG" 2>&1 </dev/null &
        echo $! > "$PIDFILE" ) \
        >/dev/null 2>&1 </dev/null
    else
      echo "muse2grid: backend start already in progress, waiting" >&2
    fi
    for _ in $(seq 1 30); do
      IDENTITY="$(probe_identity)"
      [ -n "$IDENTITY" ] && break
      sleep 0.5
    done
    if [ -n "$IDENTITY" ]; then
      check_identity "$IDENTITY"
    else
      echo "muse2grid: backend still not answering $MUSE2API_URL/healthz; starting MCP anyway. Last log lines ($LOG):" >&2
      tail -n 30 "$LOG" >&2 2>/dev/null || echo "muse2grid: (no backend log yet)" >&2
    fi
    if [ "$LOCK_HELD" = "1" ]; then rmdir "$LOCK" 2>/dev/null || true; fi
  else
    echo "muse2grid: $MUSE2API_URL not answering and not local; not auto-starting" >&2
  fi
fi

exec "$ROOT/.venv/bin/python" -u "$ROOT/mcp_server.py" "$@"
