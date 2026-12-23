#!/bin/bash
# Writes the app's login item: a launch file that starts the app at login and
# restarts it if it crashes.
#
#   support/make-agent-plist.sh <path of the app's binary> <error log> <output file>
set -eu

if [ $# -ne 3 ]; then
  echo "usage: $0 <path of the app's binary> <error log> <output file>" >&2
  exit 64
fi
BINARY="$1"
ERROR_LOG="$2"
OUTPUT="$3"

LABEL=com.simonaoancea.lid-awake
BUDDY=/usr/libexec/PlistBuddy

rm -f "$OUTPUT"
# KeepAlive with SuccessfulExit false: a crash is restarted, Quit in the menu is not.
# ProcessType Interactive: macOS does not slow the app down as background work.
"$BUDDY" \
  -c "Add :Label string $LABEL" \
  -c "Add :ProgramArguments array" \
  -c "Add :ProgramArguments: string $BINARY" \
  -c "Add :RunAtLoad bool true" \
  -c "Add :KeepAlive dict" \
  -c "Add :KeepAlive:SuccessfulExit bool false" \
  -c "Add :ProcessType string Interactive" \
  -c "Add :LimitLoadToSessionType string Aqua" \
  -c "Add :AssociatedBundleIdentifiers array" \
  -c "Add :AssociatedBundleIdentifiers: string $LABEL" \
  -c "Add :StandardErrorPath string $ERROR_LOG" \
  "$OUTPUT" >/dev/null
/usr/bin/plutil -lint "$OUTPUT" >/dev/null
