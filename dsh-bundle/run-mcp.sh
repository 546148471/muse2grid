#!/usr/bin/env bash
# DSH MCP launcher for Muse2Grid (private fork).
# Path is resolved relative to this script so upstream git pulls need no DSH config edits.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
export MUSE2API_HOME="$ROOT"
export MUSE2API_URL="http://127.0.0.1:18610"
export PYTHONUTF8=1
export PYTHONUNBUFFERED=1
export NO_PROXY="127.0.0.1,localhost,::1"
export no_proxy="127.0.0.1,localhost,::1"
exec "$ROOT/.venv/bin/python" -u "$ROOT/mcp_server.py" "$@"
