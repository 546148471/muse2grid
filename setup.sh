#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"
echo "=== Muse2Grid Setup (macOS / Linux) ==="

# Python 3.12 is the supported runtime (see .python-version); prefer it.
PY="$(command -v python3.12 || command -v python3 || true)"
if [ -z "$PY" ]; then
  echo "Error: python3.12 (preferred) or python3 (3.10+) is required." >&2
  exit 1
fi
case "$("$PY" -c 'import sys; print("%d.%d" % sys.version_info[:2])')" in
  3.12) ;;
  *) echo "Warning: using $("$PY" --version 2>&1); 3.12 is the tested runtime." >&2 ;;
esac

if [ ! -x ".venv/bin/python" ]; then
  echo "Creating virtual environment (.venv)..."
  "$PY" -m venv .venv
fi

echo "Installing dependencies (locked)..."
.venv/bin/python -m pip install --upgrade pip --quiet
if [ -f requirements-lock.txt ]; then
  .venv/bin/pip install -r requirements-lock.txt --quiet
else
  .venv/bin/pip install -r requirements.txt -r requirements-mcp.txt --quiet
fi

if [ ! -f ".env" ]; then
  KEY="m2a_$(.venv/bin/python -c 'import secrets; print(secrets.token_hex(24))')"
  sed "s/m2a_change_me_to_a_strong_secret_key/${KEY}/g" .env.example > .env
  echo "Created .env with a newly generated API Key (stored in .env; not printed)."
  chmod 600 .env 2>/dev/null || true
else
  echo ".env already exists (kept unchanged)."
fi

echo ""
echo "Setup complete!"
echo "Start server: .venv/bin/python -m uvicorn app:app --host 127.0.0.1 --port 18610"
echo "Dashboard:    http://127.0.0.1:18610/admin"
