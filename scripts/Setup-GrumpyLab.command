#!/bin/sh
set -eu
umask 077
cd "$(dirname "$0")"
for py in python3 /opt/homebrew/bin/python3 /usr/local/bin/python3; do
  if "$py" -I -B -c 'import sys; sys.exit(sys.version_info < (3,10))' 2>/dev/null; then
    exec "$py" -I -B pairing/bootstrap.py "$@"
  fi
done
echo 'Requires Python 3.10+ / Requer Python 3.10+.' >&2
exit 1
