#!/bin/bash
# Takes the picture on the app's icon again: the island itself, at sunset for the
# ordinary one and after dark for the dark one, with the third made from the
# first for the system to colour.
#
#   ./scripts/farshore-icon.sh
#
# Uses whatever was last built, or BUILD_FIRST=1 to build it. Needs ffmpeg.
set -euo pipefail
cd "$(dirname "$0")/.."
SET=Farshore/Farshore/Assets.xcassets/AppIcon.appiconset
SHOTS="$(mktemp -d)"
AT="screen bare who 0 clearing 22 ef -6.2 er -1.3 eu 0.6 af 23.6 ar 7.9 au 2.45 fov 28"
WIDTH=2622 QUALITY=100 ./scripts/farshore-shot.sh "$SHOTS/icon" "$AT hour 0.705" "$AT hour 0.80"

# The middle of the picture, at the size the system asks for, a little firmer
# than the game has it because it will be seen a centimetre across.
square() { ffmpeg -v error -y -i "$1" -vf "crop=ih:ih,scale=1024:1024:flags=lanczos,$2,format=rgb24" -frames:v 1 "$SET/$3"; }
square "$SHOTS/icon-1.jpg" "eq=contrast=1.10:saturation=1.12:brightness=-0.02,vignette=PI/5.5" icon.png &
square "$SHOTS/icon-2.jpg" "eq=contrast=1.12:saturation=1.10,vignette=PI/5.5" icon-dark.png &
square "$SHOTS/icon-1.jpg" "hue=s=0,curves=all='0/0 0.35/0.16 0.7/0.5 1/0.92',vignette=PI/5" icon-tinted.png &
wait
ls -la "$SET"
