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
# at its end, and the other one with it. DEVICE="iPhone 16e" takes another one.
set -uo pipefail
cd "$(dirname "$0")/.."
. scripts/farshore-copy.sh
LOGS="$(mktemp -d)"
BUILD="${BUILD:-$HOME/Library/Caches/farshore-build}"
DEVICE="${DEVICE:-iPhone 17 Pro}"
copy_game || exit 1

xcodebuild build -project "$SOURCE/Farshore/Farshore.xcodeproj" -scheme Farshore \
  -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath "$BUILD/app" CODE_SIGNING_ALLOWED=NO -quiet >"$LOGS/app" 2>&1 &
APP=$!
# After a test has failed, Xcode collects reports about the simulator for some minutes before
# it says so, and nobody reads them. Optimised, as the game is on a phone: the tests are done in
# little more than a third of the time.
#
# A machine that has only just been started may not know its simulators yet, and Xcode gives up
# at once on one that it cannot find. That alone is no reason to fail: it is asked again.
run_tests() {
  for ((n = 0; n < 9; n++)); do
    (cd "$SOURCE/Packages/FarshoreKit" && xcodebuild test -scheme FarshoreKit \
      -destination "platform=iOS Simulator,name=$DEVICE" -collect-test-diagnostics never \
      -derivedDataPath "$BUILD/tests" CODE_SIGNING_ALLOWED=NO SWIFT_OPTIMIZATION_LEVEL=-O) >"$LOGS/tests" 2>&1 && return
    grep -q "Unable to find a device matching" "$LOGS/tests" || return 1
    sleep "${PAUSE:-20}"
  done
  echo "No simulator called $DEVICE. There are:"; xcrun simctl list devices available | grep iPhone
  return 1
}
run_tests &
TESTS=$!

STATUS=0
if wait $APP; then echo "App builds."; else STATUS=1; echo "App does NOT build:"; errors_in "$LOGS/app"; fi
if wait $TESTS; then grep -E "Test run with" "$LOGS/tests" | tail -1
else
  STATUS=1; echo "Tests FAILED:"
  # Xcode goes on with whatever is left, and counts only that.
  if grep -qE "^Restarting after|encountered an error" "$LOGS/tests"; then
    echo "The test program stopped in the middle."
    why_it_stopped "$LOGS/tests"
  fi
  errors_in "$LOGS/tests"; grep -E "✘ Test [a-z]|Test run with" "$LOGS/tests" | sort -u | head -30
fi
exit $STATUS
