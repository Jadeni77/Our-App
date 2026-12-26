#!/bin/bash
# Everything that has to be true before a Farshore change is merged: the app
# builds, and the game's own tests pass. Both at once, in separate build
# folders, because neither depends on the other.
#
# Not `swift test`: SwiftPM builds for the Mac, and this package is UIKit and
# SceneKit.
#
# One at a time. To check two checkouts at once, give each a build folder, or the
# second one changes the tests the first is running: BUILD=/some/folder. That is most
# of a gigabyte, and so there is one for all of them otherwise. And start the simulator
# before both, xcrun simctl boot "iPhone 17 Pro": a check that had to start it stops it
# at its end, and the other one with it.
set -uo pipefail
cd "$(dirname "$0")/.."
. scripts/farshore-copy.sh
LOGS="$(mktemp -d)"
BUILD="${BUILD:-$HOME/Library/Caches/farshore-build}"
copy_game || exit 1

xcodebuild build -project "$SOURCE/Farshore/Farshore.xcodeproj" -scheme Farshore \
  -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath "$BUILD/app" CODE_SIGNING_ALLOWED=NO -quiet >"$LOGS/app" 2>&1 &
APP=$!
# After a test has failed, Xcode collects reports about the simulator for some minutes before
# it says so, and nobody reads them. Optimised, as the game is on a phone: the tests are done in
# little more than a third of the time.
(cd "$SOURCE/Packages/FarshoreKit" && xcodebuild test -scheme FarshoreKit \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' -collect-test-diagnostics never \
  -derivedDataPath "$BUILD/tests" CODE_SIGNING_ALLOWED=NO SWIFT_OPTIMIZATION_LEVEL=-O) >"$LOGS/tests" 2>&1 &
TESTS=$!

STATUS=0
if wait $APP; then echo "App builds."; else STATUS=1; echo "App does NOT build:"; errors_in "$LOGS/app"; fi
if wait $TESTS; then grep -E "Test run with" "$LOGS/tests" | tail -1
else
  STATUS=1; echo "Tests FAILED:"
  # Xcode goes on with whatever is left, and counts only that.
  if grep -q "^Restarting after" "$LOGS/tests"; then
    echo "The test program stopped in the middle and was started again. The reason is in the newest xctest report in ~/Library/Logs/DiagnosticReports."
  fi
  errors_in "$LOGS/tests"; grep -E "✘ Test [a-z]|Test run with" "$LOGS/tests" | sort -u | head -30
fi
exit $STATUS
