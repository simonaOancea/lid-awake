#!/bin/bash
# Loads every core for the heat log (spec section 7).
#
#   tools/heat-load.sh <seconds>
#
# Run it from a Claude Code session, so that the session counts as working
# and the app asks the guard to hold. Shut the lid after it starts and leave
# the Mac on a desk. The guard logs every change of the heat level; this
# prints those lines at the end.
set -u

RUN_FOR="${1:-}"
case "$RUN_FOR" in ''|*[!0-9]*) echo "usage: $0 <seconds>" >&2; exit 64 ;; esac

GUARD_LOG="${LID_AWAKE_LOG:-/var/log/lid-awake.log}"
CORES=$(/usr/sbin/sysctl -n hw.ncpu)
PIDS=""
stop_load() {
  for pid in $PIDS; do kill "$pid" 2>/dev/null; done
}
trap stop_load EXIT
trap 'exit 130' INT TERM

start=$(date +%s)
echo "Loading $CORES cores for ${RUN_FOR}s from $(date +%H:%M:%S). $(pmset -g batt | tail -n 1 | cut -f2)"
for _ in $(seq "$CORES"); do
  # Each worker stops by the clock on its own. If this script is killed
  # outright, nothing is left spinning past the planned end.
  /usr/bin/python3 -c 'import sys, time
end = time.time() + float(sys.argv[1])
while time.time() < end:
    pass' "$RUN_FOR" &
  PIDS="$PIDS $!"
done
# By the clock, not by counting sleeps: a Mac that slept in between must not run the load again.
while [ $(( $(date +%s) - start )) -lt "$RUN_FOR" ]; do sleep 5; done
stop_load

echo "Load ended at $(date +%H:%M:%S), $(( $(date +%s) - start ))s after the start. $(pmset -g batt | tail -n 1 | cut -f2)"
echo
echo "Guard log since the start:"
awk -v from="$(date -u -r "$start" +%Y-%m-%dT%H:%M:%SZ)" '$1 >= from' "$GUARD_LOG" 2>/dev/null | tail -n 40
