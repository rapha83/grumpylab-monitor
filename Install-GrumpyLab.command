#!/bin/bash
# Open in Finder or run with --check to validate prerequisites without connecting.
set -eu
umask 077
cd "$(dirname "$0")"
if ! command -v python3 >/dev/null; then
  echo 'Python 3.9+ required. Instale o Python 3.9 ou posterior.'
  exit 1
fi
exec python3 -I -B scripts/setup_app.py "$@"
