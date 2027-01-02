#!/bin/bash
# FarshoreKit's own tests, on an iOS Simulator. `farshore-check.sh` runs these
# and builds the app; this is the quick one for a single suite.
#
# **Deliberately not `swift test`.** SwiftPM builds for the host, and this
# package imports UIKit — so `swift test` compiles for macOS and fails the
# moment the first UIKit file lands. A test command that cannot run is not a
# test command.
#
#   ./scripts/farshore-test.sh
#   ./scripts/farshore-test.sh -only-testing:FarshoreKitTests/SessionClockTests
#   DEVICE="iPhone 16e" ./scripts/farshore-test.sh
set -euo pipefail
cd "$(dirname "$0")/../Packages/FarshoreKit"
set -o pipefail
xcodebuild test \
  -scheme FarshoreKit \
  -destination "platform=iOS Simulator,name=${DEVICE:-iPhone 17 Pro}" \
  CODE_SIGNING_ALLOWED=NO \
  "$@" | tail -30
