#!/bin/bash
# Lid test for lid-awake (spec section 8, step 1). Four runs, one per mode:
#
#   sudo tools/lid-test.sh baseline   switch untouched: does the lid sleep this Mac at all?
#   sudo tools/lid-test.sh hold       switch on the whole time: does the Mac stay awake?
#   sudo tools/lid-test.sh release    switch turned off 30 s after the lid shuts: does the Mac sleep by itself?
#   sudo tools/lid-test.sh sleepnow   as release, followed by "pmset sleepnow"
#
# For each run: start it, shut the lid, wait two minutes, open the lid, read the verdict.
# It holds an idle-sleep assertion like the one Claude Code holds while working,
# always turns the switch off when it ends, and gives up after ten minutes.
set -u

MODE="${1:-}"
case "$MODE" in
  baseline|hold|release|sleepnow) ;;
  *) echo "usage: sudo $0 baseline|hold|release|sleepnow" >&2; exit 64 ;;
esac

DRY="${LID_TEST_DRY:-0}"      # 1 = leave the switch alone, to check the script itself
MAX="${LID_TEST_MAX:-600}"    # give up after this many seconds
RELEASE_AFTER=30              # release and sleepnow act this long after the lid shuts

if [ "$DRY" != 1 ] && [ "$(id -u)" != 0 ]; then
  echo "Run this with sudo: it changes a system power setting." >&2
  exit 77
fi

LOG="$(mktemp -t "lid-test-$MODE")"
chmod 644 "$LOG"

pm() {
  if [ "$DRY" = 1 ]; then echo "(dry) pmset $*"; else /usr/bin/pmset "$@" >/dev/null; fi
}
lid_is_shut() {
  /usr/sbin/ioreg -r -k AppleClamshellState -d 1 | grep -q '"AppleClamshellState" = Yes'
}

/usr/bin/caffeinate -i -t "$MAX" &
CAFFEINATE=$!
cleanup() {
  kill "$CAFFEINATE" 2>/dev/null
  [ "$MODE" = baseline ] || pm -a disablesleep 0
}
trap cleanup EXIT
trap 'exit 130' INT TERM

if [ "$MODE" = baseline ]; then
  echo "Switch untouched. Shut the lid now, wait two minutes, then open it."
else
  pm -a disablesleep 1
  echo "Switch is on. Shut the lid now, wait two minutes, then open it."
fi

start=$(date +%s)
shut_at=""
released_at=""
opened_at=""
while :; do
  now=$(date +%s)
  if lid_is_shut; then lid=shut; else lid=open; fi
  echo "$now $lid" >> "$LOG"
  if [ "$lid" = shut ] && [ -z "$shut_at" ]; then shut_at=$now; fi
  if [ -n "$shut_at" ] && [ "$lid" = open ]; then opened_at=$now; break; fi
  if { [ "$MODE" = release ] || [ "$MODE" = sleepnow ]; } && [ -n "$shut_at" ] && [ -z "$released_at" ] \
     && [ $((now - shut_at)) -ge "$RELEASE_AFTER" ]; then
    released_at=$now
    echo "$now released" >> "$LOG"
    pm -a disablesleep 0
    if [ "$MODE" = sleepnow ]; then pm sleepnow; fi
  fi
  if [ $((now - start)) -ge "$MAX" ]; then break; fi
  sleep 1
done

echo
if [ -z "$shut_at" ]; then
  echo "NOTHING MEASURED: the lid was never shut."
  echo "Log: $LOG"
  exit 1
fi
if [ -z "$opened_at" ]; then
  echo "Gave up after ${MAX}s with the lid still shut."
fi

# The longest silence between two log lines is how long the Mac was asleep.
read -r gap gap_start <<<"$(awk '$2 != "released" { if (seen && $1 - prev > max) { max = $1 - prev; at = prev } prev = $1; seen = 1 }
                               END { print max + 0, at + 0 }' "$LOG")"
echo "Lid shut for $(( ${opened_at:-$now} - shut_at ))s. Longest silence in the log: ${gap}s."

case "$MODE" in
  baseline)
    if [ "$gap" -gt 10 ]; then
      echo "AS EXPECTED: without the switch, this Mac sleeps when the lid shuts."
    else
      echo "SURPRISE: without the switch, this Mac stayed awake with the lid shut."
    fi ;;
  hold)
    if [ "$gap" -le 3 ]; then
      echo "PASS: the switch kept this Mac awake with the lid shut."
    else
      echo "FAIL: the Mac slept for ${gap}s although the switch was on."
    fi ;;
  release|sleepnow)
    if [ -z "$released_at" ]; then
      echo "INCONCLUSIVE: the lid was opened before the ${RELEASE_AFTER}s mark. Run it again and wait longer."
    elif [ "$gap" -gt 10 ] && [ "$gap_start" -lt "$released_at" ]; then
      echo "FAIL: the Mac slept before the switch was turned off."
    elif [ "$gap" -gt 10 ]; then
      echo "PASS: the Mac slept $((gap_start - released_at))s after the switch was turned off."
    else
      echo "NO SLEEP: the Mac stayed awake after the switch was turned off."
    fi ;;
esac
echo "Log: $LOG"
