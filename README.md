<h1 align="center">Islandia</h1>

<p align="center">The Dynamic Island for your Mac.</p>

<p align="center">
  <img src=".github/assets/readme/hero.png" alt="Islandia's expanded pill showing weather, battery, Wi-Fi, Bluetooth and Now Playing" width="900">
</p>

Islandia turns the space around the notch into one calm, native surface for what is happening on your Mac: music, downloads, timers, calls, screenshots and system alerts. It stays small until you reach for it.

<table>
  <tr>
    <td width="50%"><img src=".github/assets/readme/now-playing.png" alt="Now Playing card"><p align="center"><sub>Now Playing: seek, volume and an output picker</sub></p></td>
    <td width="50%"><img src=".github/assets/readme/screenshot.png" alt="Screenshot pill"><p align="center"><sub>Drag a screenshot straight into any app</sub></p></td>
  </tr>
  <tr>
    <td width="50%"><img src=".github/assets/readme/tasks.png" alt="A timer and a download on the dashboard"><p align="center"><sub>Timers and downloads, side by side</sub></p></td>
    <td width="50%"><img src=".github/assets/readme/call.png" alt="A call on the pill"><p align="center"><sub>Your call, at a glance</sub></p></td>
  </tr>
  <tr>
    <td width="50%"><img src=".github/assets/readme/shelf.png" alt="The Shelf holding a file"><p align="center"><sub>A shelf for whatever you are carrying</sub></p></td>
    <td width="50%"><img src=".github/assets/readme/dashboard.png" alt="The dashboard"><p align="center"><sub>The dashboard: weather, battery, Wi-Fi, Bluetooth</sub></p></td>
  </tr>
</table>

## What it does

- **Dashboard**: weather, battery, Wi-Fi and Bluetooth device battery in one pill, with every running task on it.
- **Now Playing**: system-wide media with controls, scrubbing, volume and output switching. Podcast apps get 15-second skips and speed.
- **Downloads and copies**: live progress, real file names, and Show in Finder when they finish.
- **Clock**: timers, the stopwatch and alarms mirrored from the Clock app, with working controls.
- **Calls**: a pill and a dashboard tile while you are in a call, including calls in the browser.
- **Screenshots**: the new screenshot lands on the pill, ready to drag out.
- **The Shelf**: drop a file, folder or text on the notch and take it back out later.
- **Alerts and privacy**: Wi-Fi, Bluetooth, weather and earthquake alerts, plus mic, camera and screen-recording indicators.
- **Lock screen**: a Now Playing card on the lock screen.

More detail on every activity is in [docs/DETAILS.md](docs/DETAILS.md).

## Repository

| Folder | What is in it |
| --- | --- |
| [`app/`](app) | The macOS app (Flutter UI, Swift for everything AppKit-only) |
| [`web/`](web) | This website (Next.js) |
| [`tools/`](tools) | Helper apps that render the real widgets into screenshots, the teaser film and the website's pill loops |
| [`scripts/`](scripts) | Release scripts, e.g. `make-dmg.sh` |
| [`brand/`](brand) | Logo sources |
| [`docs/`](docs) | Feature-by-feature details and architecture notes |

## Download

Islandia is free. Get the DMG from the website, open it and drag Islandia to Applications. It is not signed with an Apple Developer certificate yet, so macOS asks you to confirm once on first launch (System Settings > Privacy & Security > Open Anyway on macOS 15 or later; right-click > Open before that).

## Permissions

Islandia asks for Accessibility, Automation, Bluetooth, Location and access to some folders. Each one turns on a single feature, none is required, and it never asks for the microphone, camera or screen recording. The website's FAQ lists every permission and why.

## Requirements

macOS 12 or later. A notch is not required. Call detection needs macOS 14.2, and the lock-screen card uses real Liquid Glass on macOS 26 and a frosted blur before that.

## Build from source

```sh
git clone https://github.com/vaibhavs-h/Islandia.git && cd Islandia/app
flutter run -d macos
```

It is a borderless overlay with no Dock icon. Quit it from the menu-bar icon (Quit Islandia), with `q` in the terminal, or `killall islandia`. Run the tests with `flutter test` and `flutter analyze`.

To package a release as a DMG (written to `dist/`): `scripts/make-dmg.sh --build`; add `--publish` to copy it to the website's `web/public/downloads/`. It signs ad hoc unless you set `SIGN_IDENTITY` (and `NOTARY_PROFILE` to notarize); see the comments at the top of the script.

The marketing site lives in `web/`:

```sh
cd web && npm install && npm run dev
```

Set `NEXT_PUBLIC_SITE_URL` to the site's public address in production so the social-card image links resolve.

## License

Proprietary. All rights reserved, except the vendored `mediaremote-adapter` in `app/macos/Runner/Resources/MediaRemoteAdapter/`, which is BSD-3-Clause. Islandia is not affiliated with Apple.
