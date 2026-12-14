#!/bin/bash
# Records one pill loop for the website: the pill at 2x, cropped, with its last half second
# cross-faded into its first so the loop has no jump. Writes web/public/assets/loop-<name>.mp4.
#   usage: [FPS=15] ./record_loop.sh loop_np now-playing
#   scenes -> names: loop_np now-playing | loop_tasks tasks | loop_call call | loop_shot screenshot | loop_shelf shelf
# Notes: leave the Mac alone while it records (the display must stay awake and nothing heavy
# should run, or frames are dropped); pills with constantly moving parts (now-playing, tasks,
# call) record cleanly at FPS=15 or FPS=10, the static ones at the default 30.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
N="${1:?usage: record_loop.sh <scene> <name>}"
NAME="${2:?usage: record_loop.sh <scene> <name>}"
FPS="${FPS:-30}"
APP="$HERE/build/macos/Build/Products/Release/pill_gallery.app/Contents/MacOS/pill_gallery"
WORK="$HERE/.work/$N"
DEST="$ROOT/web/public/assets"
rm -rf "$WORK"; mkdir -p "$WORK"
TEASER_FPS="$FPS" TEASER_SCENE="$N" TEASER_OUT="$WORK" timeout 2400 "$APP" > "$WORK/run.log" 2>&1 || true
tail -1 "$WORK/run.log"
ffmpeg -v error -y -f rawvideo -pix_fmt rgba -s 1920x1080 -framerate "$FPS" -i "$WORK/frames.raw" -filter_complex \
  "[0:v]crop=720:272:600:250,format=yuv420p,split=3[a][b][c];[a]trim=0:0.5,setpts=PTS-STARTPTS[h];[b]trim=8.5:9,setpts=PTS-STARTPTS[t];[c]trim=0.5:8.5,setpts=PTS-STARTPTS[m];[t][h]xfade=transition=fade:duration=0.5:offset=0[x];[x][m]concat=n=2:v=1[o]" \
  -map "[o]" -c:v libx264 -preset slow -crf 24 -pix_fmt yuv420p -movflags +faststart -an "$DEST/loop-$NAME.mp4"
rm -f "$WORK/frames.raw"
echo "wrote $DEST/loop-$NAME.mp4"
