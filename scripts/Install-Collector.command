#!/bin/sh
set -eu
umask 077
cd "$(dirname "$0")"
if ! command -v python3 >/dev/null; then
  echo "Requires Python 3.9+ / Requer Python 3.9+"
  exit 1
fi
case "$#" in
  0) exec python3 -I -B collector.py --setup ;;
  1) if [ "$1" = "--check" ]; then exec python3 -I -B collector.py --check; fi ;;
esac
exit 2
