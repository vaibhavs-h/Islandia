#!/bin/bash
# Records one film scene (clip1 ... clip13) of the real Islandia widgets and encodes it to
# temp/teaser-recordings/<clip>.mp4 (1920x1080, 30 fps, 8 s).
#   usage: ./record.sh clip3
# Build the app first:  flutter build macos --release   (in this folder)
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
N="${1:?usage: record.sh <clip>}"
APP="$HERE/build/macos/Build/Products/Release/pill_gallery.app/Contents/MacOS/pill_gallery"
WORK="$HERE/.work/$N"
OUT="$ROOT/temp/teaser-recordings"
rm -rf "$WORK"; mkdir -p "$WORK" "$OUT"
# The scene runs in slow motion (see _dilation in lib/main.dart) so every frame can be captured.
TEASER_SCENE="$N" TEASER_OUT="$WORK" timeout 2400 "$APP" > "$WORK/run.log" 2>&1 || true
tail -1 "$WORK/run.log"
ffmpeg -v error -y -f rawvideo -pix_fmt rgba -s 1920x1080 -framerate 30 -i "$WORK/frames.raw" \
  -c:v libx264 -preset slow -crf 14 -pix_fmt yuv420p -movflags +faststart "$OUT/$N.mp4"
rm -f "$WORK/frames.raw"
echo "wrote $OUT/$N.mp4"
