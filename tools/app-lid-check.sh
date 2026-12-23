#!/bin/bash
# Watches a lid check of the installed app and guard (spec section 7).
#
#   tools/app-lid-check.sh <seconds> [kill]
#
# Run it from a Claude Code session: the session counts as working for as
# long as this runs, so the app asks the guard to hold. Shut the lid after it
# starts. It ends after <seconds>, or 20 seconds after the lid is opened
# again, whichever comes first.
#
# With `kill` it kills the app once, 20 seconds after the lid shuts. macOS
# must restart it and the Mac must stay held (spec section 7, lid test 2).
#
# At the end it reports when the Mac slept and what the guard and app logged.
set -u

usage() {
  echo "usage: $0 <seconds> [kill]" >&2
  exit 64
}
RUN_FOR="${1:-}"
KILL="${2:-}"
case "$RUN_FOR" in ''|*[!0-9]*) usage ;; esac
case "$KILL" in ''|kill) ;; *) usage ;; esac

STATUS="${LID_AWAKE_STATUS:-/var/run/lid-awake/status.json}"
GUARD_LOG="${LID_AWAKE_LOG:-/var/log/lid-awake.log}"
APP_LOG="${LID_AWAKE_APP_LOG:-$HOME/Library/Logs/lid-awake.log}"

lid_is_shut() {
  /usr/sbin/ioreg -r -k AppleClamshellState -d 1 | grep -q '"AppleClamshellState" = Yes'
}

LOG="$(mktemp -t app-lid-check)"
start=$(date +%s)
shut_at=""
opened_at=""
killed_at=""
echo "Watching for ${RUN_FOR}s from $(date +%H:%M:%S). Shut the lid now."
while :; do
  now=$(date +%s)
  if lid_is_shut; then lid=shut; else lid=open; fi
  echo "$now $lid" >> "$LOG"
  if [ "$lid" = shut ] && [ -z "$shut_at" ]; then shut_at=$now; fi
  if [ -n "$shut_at" ] && [ "$lid" = open ] && [ -z "$opened_at" ]; then opened_at=$now; fi
  if [ "$KILL" = kill ] && [ -n "$shut_at" ] && [ -z "$killed_at" ] && [ $((now - shut_at)) -ge 20 ]; then
    killed_at=$now
    pkill -9 -x lid-awake && echo "$now killed-app" >> "$LOG"
  fi
  if [ -n "$opened_at" ] && [ $((now - opened_at)) -ge 20 ]; then break; fi
  if [ $((now - start)) -ge "$RUN_FOR" ]; then break; fi
  sleep 1
done

echo
read -r gap gap_start <<<"$(awk '$2 == "shut" || $2 == "open" { if (seen && $1 - prev > max) { max = $1 - prev; at = prev } prev = $1; seen = 1 }
                               END { print max + 0, at + 0 }' "$LOG")"
if [ -z "$shut_at" ]; then
  echo "The lid was never shut."
elif [ -z "$opened_at" ]; then
  echo "Lid shut $((shut_at - start))s after the start and still shut at the end, $((now - shut_at))s later."
else
  echo "Lid shut $((shut_at - start))s after the start, for $((opened_at - shut_at))s."
fi
if [ -n "$killed_at" ]; then
  echo "Killed the app $((killed_at - start))s after the start. Running now: $(pgrep -x lid-awake | tr '\n' ' ')"
fi
if [ "$gap" -gt 10 ]; then
  echo "The Mac was asleep for ${gap}s, starting $((gap_start - start))s after the start."
else
  echo "The Mac did not sleep (longest silence ${gap}s)."
fi
echo
echo "Guard's last run:"
/usr/bin/plutil -extract lastRun json -o - "$STATUS" 2>/dev/null || echo "(no last run recorded)"
echo
echo
echo "Guard log since the start:"
awk -v from="$(date -u -r "$start" +%Y-%m-%dT%H:%M:%SZ)" '$1 >= from' "$GUARD_LOG" 2>/dev/null | tail -n 30
echo
echo "App log since the start:"
awk -v from="$(date -u -r "$start" +%Y-%m-%dT%H:%M:%SZ)" '$1 >= from' "$APP_LOG" 2>/dev/null | tail -n 30
echo "Check log: $LOG"
