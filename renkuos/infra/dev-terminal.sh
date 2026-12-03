#!/bin/sh
# dev-terminal.sh <title> <command [args...]>
# Run a long build in a Terminal window on the renku-build desktop so it can
# be watched on the VM's display. The launcher returns immediately; the build
# streams to its own timestamped log (build-mesa.latest for build-mesa.sh).
#   dev-terminal.sh "mesa diag2" /boot/home/build-mesa.sh
TERMINAL=/boot/system/apps/Terminal
[ -x "$TERMINAL" ] || { echo "error: no Terminal app" >&2; exit 1; }
title=${1:-build}
[ $# -ge 2 ] || { echo "usage: $0 <title> <command [args...]>" >&2; exit 2; }
shift
nohup "$TERMINAL" -t "$title" "$@" >/dev/null 2>&1 &
