#!/bin/bash
# Stands in for the app while the installed guard is checked with the real lid
# (spec section 7).
#
#   tools/guard-lid-check.sh hold <seconds>     ask the guard to hold for that long, then release
#   tools/guard-lid-check.sh vanish <seconds>   ask for that long, then go silent without releasing
#
# Start it, shut the lid, wait, open the lid. It stops when the lid opens and
# reports how long the Mac was asleep and what the guard recorded.
set -u

usage() {
  echo "usage: $0 hold|vanish <seconds>" >&2
  exit 64
}
MODE="${1:-}"
ASK_FOR="${2:-}"
case "$MODE" in hold|vanish) ;; *) usage ;; esac
case "$ASK_FOR" in ''|*[!0-9]*) usage ;; esac

REQUEST="${LID_AWAKE_REQUEST:-/var/run/lid-awake/request/hold}"
STATUS="${LID_AWAKE_STATUS:-/var/run/lid-awake/status.json}"
GUARD_LOG="${LID_AWAKE_LOG:-/var/log/lid-awake.log}"
MAX="${LID_CHECK_MAX:-900}"

if [ ! -d "$(dirname "$REQUEST")" ]; then
  echo "The guard is not running: $(dirname "$REQUEST") does not exist." >&2
  exit 69
fi

lid_is_shut() {
  /usr/sbin/ioreg -r -k AppleClamshellState -d 1 | grep -q '"AppleClamshellState" = Yes'
}

LOG="$(mktemp -t guard-lid-check)"
start=$(date +%s)
last_request=0
stopped_asking=""
shut_at=""
opened_at=""
echo "Asking the guard to hold for ${ASK_FOR}s. Shut the lid now; open it when you want the report."
while :; do
  now=$(date +%s)
  if [ -z "$stopped_asking" ]; then
    if [ $((now - start)) -ge "$ASK_FOR" ]; then
      stopped_asking=$now
      if [ "$MODE" = hold ]; then echo "v1 release finished" > "$REQUEST"; fi
      echo "$now stopped-asking" >> "$LOG"
    elif [ $((now - last_request)) -ge 5 ]; then
      echo "v1 hold 1" > "$REQUEST"
      last_request=$now
    fi
  fi
  if lid_is_shut; then lid=shut; else lid=open; fi
  echo "$now $lid" >> "$LOG"
  if [ "$lid" = shut ] && [ -z "$shut_at" ]; then shut_at=$now; fi
  if [ -n "$shut_at" ] && [ "$lid" = open ]; then opened_at=$now; break; fi
  if [ $((now - start)) -ge "$MAX" ]; then break; fi
  sleep 1
done
if [ -z "$stopped_asking" ] && [ "$MODE" = hold ]; then echo "v1 release finished" > "$REQUEST"; fi

echo
read -r gap gap_start <<<"$(awk '$2 == "shut" || $2 == "open" { if (seen && $1 - prev > max) { max = $1 - prev; at = prev } prev = $1; seen = 1 }
                               END { print max + 0, at + 0 }' "$LOG")"
if [ -z "$shut_at" ]; then
  echo "The lid was never shut."
else
  echo "Lid shut ${shut_at:+$((shut_at - start))}s after the start, for $(( ${opened_at:-$now} - shut_at ))s."
fi
if [ -n "$stopped_asking" ]; then
  echo "Stopped asking $((stopped_asking - start))s after the start ($MODE)."
else
  echo "Was still asking when the check ended."
fi
if [ "$gap" -gt 10 ]; then
  echo "The Mac was asleep for ${gap}s, starting $((gap_start - start))s after the start."
else
  echo "The Mac did not sleep (longest silence ${gap}s)."
fi
echo
echo "Guard status:"
/usr/bin/plutil -extract lastRun json -o - "$STATUS" 2>/dev/null || echo "(no last run recorded)"
echo
echo
echo "Guard log, last lines:"
tail -n 8 "$GUARD_LOG" 2>/dev/null || echo "(no log at $GUARD_LOG)"
echo "Check log: $LOG"
