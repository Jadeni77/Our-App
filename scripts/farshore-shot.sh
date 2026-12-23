#!/bin/bash
# A picture of the real game, from a simulator with no window and no taps.
#
#   ./scripts/farshore-shot.sh out.png [seconds] [launch arguments…]
#
# The launch arguments pose the shot — see `Stage` in FarshoreKit. Builds only
# if you pass BUILD=1; otherwise it uses whatever farshore-check.sh last built.
set -euo pipefail
cd "$(dirname "$0")/.."
OUT="$1"; WAIT="${2:-6}"; shift; [ $# -gt 0 ] && shift
DEVICE="${DEVICE:-iPhone 17 Pro}"
BUNDLE=com.jadeni77.Farshore
BUILD="$HOME/Library/Caches/farshore-build"
if [ "${BUILD_FIRST:-0}" = 1 ]; then
  xcodebuild build -project Farshore/Farshore.xcodeproj -scheme Farshore \
    -destination 'generic/platform=iOS Simulator' -derivedDataPath "$BUILD/app" \
    CODE_SIGNING_ALLOWED=NO -quiet 2>&1 | grep -E "error:" | sort -u || true
fi
xcrun simctl bootstatus "$DEVICE" -b >/dev/null 2>&1
xcrun simctl install "$DEVICE" "$BUILD/app/Build/Products/Debug-iphonesimulator/Farshore.app"
xcrun simctl terminate "$DEVICE" $BUNDLE >/dev/null 2>&1 || true
xcrun simctl launch "$DEVICE" $BUNDLE "$@" >/dev/null
sleep "$WAIT"
xcrun simctl io "$DEVICE" screenshot --type=png "$OUT" >/dev/null 2>&1
xcrun simctl terminate "$DEVICE" $BUNDLE >/dev/null 2>&1 || true
