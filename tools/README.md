# Tools

Two small Flutter macOS apps that render the **real** Islandia widgets (`app/`) so the marketing
material always matches the product. They are not part of the shipped app.

| Folder | What it makes | Output |
| --- | --- | --- |
| [`pill-gallery/`](pill-gallery) | A PNG of every state of every pill (collapsed and expanded), plus a contact sheet per group | the folder you point `PILL_OUT` at, e.g. `temp/pill-screenshots` |
| [`teaser-recorder/`](teaser-recorder) | Frame-by-frame recordings of scenes (the teaser film's clips and the website's pill loops), and the script that cuts the film | `temp/teaser-recordings/`, `temp/islandia-teaser.mp4`, `web/public/assets/loop-*.mp4` |

Both depend on `../../app` by path, so they pick up every change to the app.
Needs Flutter, Xcode and `ffmpeg`.

## pill-gallery

```sh
cd tools/pill-gallery
PILL_OUT=../../temp/pill-screenshots flutter run -d macos
# only some groups:  PILL_GROUPS=calls,screenshot PILL_OUT=... flutter run -d macos
```

It prints `saved <group>` for each group and `ALL-DONE` when finished; quit it afterwards.

## teaser-recorder

Scenes run in slow motion (`_dilation` in `lib/main.dart`) so that every frame can be captured.

```sh
cd tools/teaser-recorder
flutter build macos --release

./record.sh clip3                     # one film scene -> temp/teaser-recordings/clip3.mp4
python3 edit.py                       # cut all clips into temp/islandia-teaser.mp4 (captions, crossfades)

# website pill loops -> web/public/assets/loop-<name>.mp4
FPS=15 ./record_loop.sh loop_np now-playing
FPS=15 ./record_loop.sh loop_tasks tasks
FPS=10 ./record_loop.sh loop_call call
./record_loop.sh loop_shot screenshot
./record_loop.sh loop_shelf shelf
```

While recording, leave the Mac alone: keep the display awake (`caffeinate -d -i -t 3600`) and run
nothing heavy, or frames are dropped and the result freezes. Check the last line the script
prints: `CAPTURED <n>` should equal the number of frames in the scene (`seconds x fps`).
Pills with constantly moving parts (now playing, tasks, call) need the lower `FPS` shown above.
