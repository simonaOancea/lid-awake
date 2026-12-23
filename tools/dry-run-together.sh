#!/bin/bash
# Runs the dry-run guard and the dry-run app together against made-up
# working sessions, without root and without touching the sleep switch
# (spec section 7).
#
#   tools/dry-run-together.sh
#
# A made-up session works for 25 seconds. The lid is open at first and
# "shuts" after 8 seconds. Expect a soft tick every ten seconds and one
# falling tone from the speakers. Then a second session starts with the lid
# already shut: it must not be held. It takes about two and a half minutes
# and ends with PASS or FAIL.
set -u
cd "$(dirname "$0")/.."

swift build 2>&1 | tail -n 1
WORK="$(mktemp -d -t lid-awake-together)"
SUITE=com.simonaoancea.lid-awake.dry-run
mkdir -p "$WORK/sessions" "$WORK/run"
defaults delete "$SUITE" 2>/dev/null

GUARD=""
APP=""
cleanup() {
  [ -n "$APP" ] && kill "$APP" 2>/dev/null
  [ -n "$GUARD" ] && kill "$GUARD" 2>/dev/null
  defaults delete "$SUITE" 2>/dev/null
}
trap cleanup EXIT

# A session record like Claude Code's, pointing at a process that really runs.
session() {
  sleep "$1" &
  local pid=$!
  local started now_ms
  started="$(LC_ALL=C TZ=UTC ps -o lstart= -p "$pid" | sed 's/ *$//')"
  now_ms="$(( $(date +%s) * 1000 ))"
  echo "{\"pid\":$pid,\"cwd\":\"/work/nothing-threw\",\"startedAt\":$now_ms,\"procStart\":\"$started\",\"status\":\"busy\",\"statusUpdatedAt\":$now_ms}" \
    > "$WORK/sessions/$pid.json"
}

# The dry-run guard cannot change its lid, so "shutting the lid" is a second
# guard that takes over from the first, as after a guard restart.
guard() {
  .build/debug/lid-awake-guard --dry-run --run-dir "$WORK/run" --fake "lid=$1,battery=80" >> "$WORK/guard.log" 2>&1 &
  GUARD=$!
}

session 25
guard open
sleep 1
.build/debug/lid-awake --dry-run --run-dir "$WORK/run" --sessions-dir "$WORK/sessions" > "$WORK/app.log" 2>&1 &
APP=$!

echo "Running. The session works for 25s with the lid open, then shut."
sleep 8
kill "$GUARD"; sleep 1
guard shut
echo "The lid is shut. The app waits 60s after the work before it releases."
sleep 95

echo "A second session starts working with the lid already shut."
session 8
sleep 14

# The lid opens: the dry-run guard cannot change its lid, so its last status
# is rewritten by hand with the lid open, as the real guard would write it.
kill "$GUARD"; GUARD=""
sleep 1
/usr/bin/python3 - "$WORK/run/status.json" <<'PY'
import json, os, sys, time
path = sys.argv[1]
status = json.load(open(path))
status["lidClosed"] = False
status["updatedAt"] = time.time() + 3
status.pop("lidShutSince", None)
json.dump(status, open(path + ".new", "w"))
os.rename(path + ".new", path)
PY
sleep 4

echo
echo "Guard:"; grep -v "would run pmset sleepnow" "$WORK/guard.log" | sed 's/^/  /'
echo "App:"; sed 's/^/  /' "$WORK/app.log"
echo

failed=0
expect() {
  if grep -q "$2" "$1"; then echo "ok    $3"; else echo "FAIL  $3"; failed=1; fi
}
expect "$WORK/guard.log" "idle -> holding .* lid=open" "the guard held when the session was working"
expect "$WORK/guard.log" "idle -> holding .* lid=shut" "the hold went on when the lid shut"
expect "$WORK/app.log" "asking -> grace" "the app noticed the work had stopped"
expect "$WORK/app.log" "sound: finished" "the falling tone played with the lid shut"
expect "$WORK/app.log" "grace -> idle" "the app released after the grace period"
expect "$WORK/guard.log" "holding -> idle reason=finished lid=shut" "the guard ended the run as finished"
expect "$WORK/guard.log" "would run pmset sleepnow" "the guard asked for sleep"
expect "$WORK/app.log" "not holding: work began with the lid already shut" "the app refused work that began with the lid shut"
if [ "$(grep -c "idle -> holding .* lid=shut" "$WORK/guard.log")" = 1 ]; then
  echo "ok    the guard was not asked to hold a second time"
else
  echo "FAIL  the guard was not asked to hold a second time"; failed=1
fi
expect "$WORK/app.log" "summary: Lid shut .* Claude finished at " "the summary appeared when the lid opened"
if [ "$failed" = 0 ]; then echo "PASS"; else echo "FAIL (logs are in $WORK)"; fi
exit "$failed"
