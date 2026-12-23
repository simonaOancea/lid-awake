#!/bin/bash
# Assembles lid-awake.app around the built binary and signs it for this Mac.
#
#   support/make-app.sh <built binary> <output folder>
#
# The result is <output folder>/lid-awake.app. It is signed locally, without a
# developer identity, so macOS asks again for permission to control Messages
# after every rebuild.
set -eu

if [ $# -ne 2 ]; then
  echo "usage: $0 <built binary> <output folder>" >&2
  exit 64
fi
BINARY="$1"
APP="$2/lid-awake.app"
if [ ! -x "$BINARY" ]; then
  echo "There is no built binary at $BINARY. Run make build first." >&2
  exit 66
fi

BUNDLE_ID=com.simonaoancea.lid-awake
BUDDY=/usr/libexec/PlistBuddy
PLIST="$APP/Contents/Info.plist"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$BINARY" "$APP/Contents/MacOS/lid-awake"
"$BUDDY" \
  -c "Add :CFBundleIdentifier string $BUNDLE_ID" \
  -c "Add :CFBundleName string lid-awake" \
  -c "Add :CFBundleExecutable string lid-awake" \
  -c "Add :CFBundlePackageType string APPL" \
  -c "Add :CFBundleShortVersionString string 1.0" \
  -c "Add :CFBundleVersion string 1" \
  -c "Add :LSMinimumSystemVersion string 14.0" \
  -c "Add :LSUIElement bool true" \
  -c "Add :NSAppleEventsUsageDescription string lid-awake sends you a message when Claude stops while the lid is shut." \
  "$PLIST" >/dev/null
/usr/bin/plutil -lint "$PLIST" >/dev/null
/usr/bin/codesign --force --sign - "$APP" 2>/dev/null
/usr/bin/codesign --verify "$APP"
echo "$APP"
