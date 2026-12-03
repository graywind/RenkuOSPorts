#!/bin/sh
# dev-session.sh <name> <command [args...]>
# Run a long build in a named abduco session so it can be watched and
# re-attached instead of only landing in a log file.
#   launch: dev-session.sh mesa /boot/home/build-mesa.sh
#   watch:  ssh -t user@renku-build 'abduco -a mesa'   (or a VM Terminal)
#   detach: Ctrl-\   (default abduco detach key)
ABDUCO=$HOME/config/non-packaged/bin/abduco
[ -x "$ABDUCO" ] || { echo "error: abduco not found" >&2; exit 1; }
name=${1:-}
[ -n "$name" ] || { echo "usage: $0 <name> <command [args...]>" >&2; exit 2; }
shift
[ $# -gt 0 ] || { echo "usage: $0 <name> <command [args...]>" >&2; exit 2; }
exec "$ABDUCO" -A "$name" "$@"
