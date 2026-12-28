#!/usr/bin/env bash
# One-click bootstrap for a new device (fork bundle 1.2.0).
# Installing the DSH plugin alone is not enough: the backend checkout
# (app.py + .venv + mcp_server.py) must exist locally. This script clones
# the fork if needed, runs setup.sh (locked deps, Python 3.12 preferred),
# and writes the ~/.dsh/muse2grid-home pointer the launcher reads.
# Usage: bootstrap.sh [checkout-dir]   (default ~/muse2grid)
#        bootstrap.sh --dry-run [dir]  (print the plan, change nothing)
set -euo pipefail

DRY=0
if [ "${1:-}" = "--dry-run" ]; then DRY=1; shift; fi
DEST="${1:-$HOME/muse2grid}"
REPO="https://github.com/546148471/muse2grid.git"

run() { echo "+ $*"; [ "$DRY" = "1" ] || "$@"; }

if [ -f "$DEST/mcp_server.py" ]; then
  echo "checkout already present: $DEST (skipping clone)"
else
  run git clone "$REPO" "$DEST"
fi
if [ "$DRY" = "1" ]; then
  echo "+ (cd $DEST && ./setup.sh)"
  echo "+ mkdir -p $HOME/.dsh && echo $DEST > $HOME/.dsh/muse2grid-home"
  echo "dry-run only; nothing changed."
  exit 0
fi
(cd "$DEST" && ./setup.sh)
mkdir -p "$HOME/.dsh"
printf '%s\n' "$DEST" > "$HOME/.dsh/muse2grid-home"
echo "bootstrap done: checkout=$DEST pointer=$HOME/.dsh/muse2grid-home"
echo "Next: restart DSH, then import a muse.ai account at http://127.0.0.1:18610/admin"
echo "      (API key is in $DEST/.env; it is never printed here)."
