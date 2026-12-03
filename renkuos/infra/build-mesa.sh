#!/bin/bash
# Build mesa from the recipe. Watch on the VM desktop with
#   dev-terminal.sh "mesa build" /boot/home/build-mesa.sh
# and from anywhere with
#   ssh user@renku-build 'tail -f /boot/home/logs/build-mesa.latest'
set -e
cd /boot/home/haikuports
export LIBRARY_PATH=/boot/system/lib
mkdir -p /boot/home/logs
LOG=/boot/home/logs/build-mesa-$(date -u +%Y%m%d-%H%M%S).log
ln -sfn "$LOG" /boot/home/logs/build-mesa.latest
rc=0
python3.14 -u /boot/system/bin/haikuporter -y -j12 -G mesa 2>&1 | tee -a "$LOG" || rc=$?
[ $rc -eq 0 ] && echo MESA_RECIPE_DONE >> "$LOG" || echo "Error: Build has failed (rc=$rc)" >> "$LOG"
exit $rc
