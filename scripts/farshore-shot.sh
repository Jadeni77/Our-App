#!/bin/bash
# Pictures of the real game, from a simulator with no window and no taps.
#
#   ./scripts/farshore-shot.sh out "time 0.3 heading -1.57" "time 0.68 x 230 z 250"
#
# writes out-1.jpg, out-2.jpg … one per pose, from one launch. What a pose can
# say is in `Stage`, in FarshoreKit. BUILD_FIRST=1 builds the app first;
# otherwise it uses whatever was last built. SETTLE is how many seconds longer to
# wait than the game says it needs; ARGS go to the app, for another language:
# ARGS="-AppleLanguages (zh-Hans)".
set -euo pipefail
cd "$(dirname "$0")/.."
. scripts/farshore-copy.sh
OUT="$1"; shift
DEVICE="${DEVICE:-iPhone 17 Pro}"
BUNDLE=com.jadeni77.Farshore
BUILD="${BUILD:-$HOME/Library/Caches/farshore-build}"
if [ "${BUILD_FIRST:-0}" = 1 ]; then
  LOG="$(mktemp)"
  copy_game
  xcodebuild build -project "$SOURCE/Farshore/Farshore.xcodeproj" -scheme Farshore \
    -destination 'generic/platform=iOS Simulator' -derivedDataPath "$BUILD/app" \
    ARCHS=arm64 CODE_SIGNING_ALLOWED=NO -quiet >"$LOG" 2>&1 \
    || { errors_in "$LOG"; exit 1; }
fi
xcrun simctl bootstatus "$DEVICE" -b >/dev/null 2>&1
xcrun simctl install "$DEVICE" "$BUILD/app/Build/Products/Debug-iphonesimulator/Farshore.app"
SCRIPT="$(IFS=';'; echo "$*")"

# The game says when a pose is on the screen, so nothing here has to guess. The
# listener is there before the thing it listens for; `alarm` is for a game that
# never gets that far. The longest pose, a whole catch, takes half a minute.
ready() { perl -e 'alarm 90; exec @ARGV' xcrun simctl spawn "$DEVICE" notifyutil -1 farshore.stage.ready >/dev/null & READY=$!; sleep 0.4; }
ready
xcrun simctl launch --terminate-running-process "$DEVICE" $BUNDLE -stage "$SCRIPT" ${ARGS:-} >/dev/null
for ((i = 1; i <= $#; i++)); do
  if [ $i -gt 1 ]; then ready; xcrun simctl spawn "$DEVICE" notifyutil -p farshore.stage.next; fi
  wait $READY || { echo "Pose $i never came up."; exit 1; }
  sleep "${SETTLE:-0.3}"
  xcrun simctl io "$DEVICE" screenshot --type=png "$OUT-$i.png" >/dev/null 2>&1
  # The simulator hands back the phone upright; the game is played on its side.
  (sips -r 270 -Z "${WIDTH:-1600}" -s format jpeg -s formatOptions "${QUALITY:-80}" "$OUT-$i.png" --out "$OUT-$i.jpg" >/dev/null 2>&1; rm "$OUT-$i.png") &
done
wait
xcrun simctl terminate "$DEVICE" $BUNDLE >/dev/null 2>&1 || true
