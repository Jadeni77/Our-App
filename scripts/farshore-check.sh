#!/bin/bash
# Everything that has to be true before a Farshore change is merged: the app
# builds, and the game's own tests pass. Both at once, in separate build
# folders, because neither depends on the other.
#
# Not `swift test`: SwiftPM builds for the Mac, and this package is UIKit and
# SceneKit.
set -uo pipefail
cd "$(dirname "$0")/.."
LOGS="$(mktemp -d)"
# Outside the repo on purpose: macOS tags files under ~/Desktop with metadata
# that code signing refuses.
BUILD="${BUILD:-$HOME/Library/Caches/farshore-build}"

xcodebuild build -project Farshore/Farshore.xcodeproj -scheme Farshore \
  -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath "$BUILD/app" CODE_SIGNING_ALLOWED=NO -quiet >"$LOGS/app" 2>&1 &
APP=$!
(cd Packages/FarshoreKit && xcodebuild test -scheme FarshoreKit \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' \
  -derivedDataPath "$BUILD/tests" CODE_SIGNING_ALLOWED=NO) >"$LOGS/tests" 2>&1 &
TESTS=$!

STATUS=0
if wait $APP; then echo "App builds."; else STATUS=1; echo "App does NOT build:"; grep -E "error:" "$LOGS/app" | sort -u | head -20; fi
if wait $TESTS; then grep -E "Test run with" "$LOGS/tests" | tail -1
else STATUS=1; echo "Tests FAILED:"; grep -E "error:|✘ Test [a-z]|Test run with" "$LOGS/tests" | sort -u | head -30; fi
exit $STATUS
