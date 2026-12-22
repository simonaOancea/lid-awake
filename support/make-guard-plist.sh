#!/bin/bash
# Writes the guard's launch file.
#
#   support/make-guard-plist.sh <user id> <output file> [extra guard arguments...]
#
# The user id is the account whose requests the guard will accept. Extra
# arguments are passed to the guard as they are, e.g. --time-limit 120.
set -eu

if [ $# -lt 2 ]; then
  echo "usage: $0 <user id> <output file> [extra guard arguments...]" >&2
  exit 64
fi
USER_ID="$1"
OUTPUT="$2"
shift 2

case "$USER_ID" in
  ''|*[!0-9]*) echo "The user id must be a number, not '$USER_ID'." >&2; exit 64 ;;
esac
if [ "$USER_ID" = 0 ]; then
  echo "The user id is root's. Run make without sudo: it asks for the password itself." >&2
  exit 64
fi

LABEL=com.simonaoancea.lid-awake.guard
BUDDY=/usr/libexec/PlistBuddy

rm -f "$OUTPUT"
"$BUDDY" \
  -c "Add :Label string $LABEL" \
  -c "Add :ProgramArguments array" \
  -c "Add :ProgramArguments: string /Library/PrivilegedHelperTools/$LABEL" \
  -c "Add :ProgramArguments: string --uid" \
  -c "Add :ProgramArguments: string $USER_ID" \
  -c "Add :RunAtLoad bool true" \
  -c "Add :KeepAlive bool true" \
  -c "Add :StandardErrorPath string /var/log/lid-awake.err" \
  "$OUTPUT" >/dev/null
for argument in "$@"; do
  "$BUDDY" -c "Add :ProgramArguments: string $argument" "$OUTPUT"
done
/usr/bin/plutil -lint "$OUTPUT" >/dev/null
