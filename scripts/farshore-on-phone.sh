#!/bin/bash
# Put Farshore on a connected iPhone.
#
#   ./scripts/farshore-on-phone.sh
#
# The phone has to be plugged in, unlocked, and trusting this Mac. The first
# run registers com.jadeni77.Farshore with the developer team by itself.
#
# Sharing an island needs a storage area in iCloud, and the first build with it
# registers that too. It can never be deleted again, so this asks before it does.
# ICLOUD=yes or ICLOUD=no is an answer. Without one, and with nobody there to
# ask, the game is installed without sharing.
#
# An iPhone that is new to the developer account has to be put there first. That
# takes one of its 100 places a year, so it is only done with NEWPHONE=yes.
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

AREA="iCloud.$BUNDLE"
AGREED="$HOME/Library/Caches/farshore-build/icloud-agreed"
if [ -z "${ICLOUD:-}" ]; then
  ICLOUD=no
  if [ -e "$AGREED" ]; then
    ICLOUD=yes
  elif [ -t 0 ]; then
    echo "To share an island, the game needs the iCloud storage area $AREA in your Apple developer account."
    echo "This build would create it, and it can never be deleted again."
    read -r -p "Create it? If not, the game is installed all the same, but nobody can be invited. [y/n] " ANSWER
    case "$ANSWER" in [yY]*) ICLOUD=yes ;; esac
  fi
fi
HOW=()
[ "$ICLOUD" = yes ] || HOW+=(FARSHORE_CLOUD= CODE_SIGN_ENTITLEMENTS=)
[ "${NEWPHONE:-}" != yes ] || HOW+=(-allowProvisioningDeviceRegistration)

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
  -derivedDataPath "$BUILD" -quiet ${HOW[@]+"${HOW[@]}"} >"$LOG" 2>&1 \
  || {
    echo "Build failed:"; errors_in "$LOG"
    if grep -qE "registered in your developer account|include the currently selected device" "$LOG"; then
      echo "This iPhone is not in your developer account yet. To put it there: NEWPHONE=yes ./scripts/farshore-on-phone.sh"
      exit 1
    fi
    [ "$ICLOUD" = yes ] && echo "If that is about iCloud: open Farshore/Farshore.xcodeproj, choose $AREA under Signing & Capabilities, and try again. ICLOUD=no installs the game without sharing."
    exit 1
  }
if [ "$ICLOUD" = yes ]; then touch "$AGREED"; else echo "This build cannot share an island."; fi

xcrun devicectl device install app --device "$UDID" "$APP" >/dev/null
echo "Installed."
xcrun devicectl device process launch --device "$UDID" "$BUNDLE" >/dev/null 2>&1 \
  && echo "Running." || echo "Installed, but it would not launch. Is the phone locked?"
