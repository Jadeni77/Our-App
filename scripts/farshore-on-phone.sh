#!/bin/bash
# Put Farshore on a connected iPhone.
#
#   ./scripts/farshore-on-phone.sh
#
# The phone has to be plugged in, unlocked, and trusting this Mac. The first
# run registers com.jadeni77.Farshore with the developer team by itself.
set -euo pipefail
cd "$(dirname "$0")/.."
. scripts/farshore-copy.sh
BUNDLE=com.jadeni77.Farshore
LOG="$(mktemp)"
BUILD="$HOME/Library/Caches/farshore-build/device"
APP="$BUILD/Build/Products/Release-iphoneos/Farshore.app"

UDID=$(xcrun xctrace list devices 2>/dev/null \
  | sed -n '/^== Devices ==/,/^== Devices Offline ==/p' \
  | grep -oE '\(00[0-9A-F]{6}-[0-9A-F]{16}\)' | head -1 | tr -d '()' || true)
[ -n "${UDID:-}" ] || { echo "No iPhone found. Plug it in, unlock it, and trust this Mac."; exit 1; }

echo "Building…"
copy_game
# Put together anew every time. When only a picture or a word has changed, Xcode copies it
# into the app that is there and does not sign that again, and a phone turns away an app
# that was changed after it was signed.
rm -rf "$APP"
# Release: the island is lit and simulated every frame, and a debug build runs
# that several times slower than the game anyone would judge.
xcodebuild build -project "$SOURCE/Farshore/Farshore.xcodeproj" -scheme Farshore -configuration Release \
  -destination "platform=iOS,id=$UDID" -allowProvisioningUpdates \
  -derivedDataPath "$BUILD" -quiet >"$LOG" 2>&1 \
  || { echo "Build failed:"; errors_in "$LOG"; exit 1; }

xcrun devicectl device install app --device "$UDID" "$APP" >/dev/null
echo "Installed."
xcrun devicectl device process launch --device "$UDID" "$BUNDLE" >/dev/null 2>&1 \
  && echo "Running." || echo "Installed, but it would not launch. Is the phone locked?"
