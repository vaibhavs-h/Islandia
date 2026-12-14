# Islandia

> **The Dynamic Island for your Mac.**

Islandia is a native macOS app that turns the dead space around the notch and menu bar into a persistent "island" — like iPhone's Dynamic Island, but for the Mac. One shell, one state machine, many activities: Now Playing, battery, Bluetooth, Wi-Fi, the Clock app, and more all move through the same collapsed → hover → expanded → interactive → collapse lifecycle, so nothing has to invent its own UI.

This repo has three main parts (see the README for the full layout):

* **`app/`** — the macOS app (Flutter + Swift). The core system activities, weather, the Shelf, downloads, screenshots, calls, the lock-screen card and the unified dashboard are built, with a menu-bar icon to quit. What remains is real-hardware verification, a settings window, and signing and notarization.
* **`web/`** — the marketing site (Next.js). Built, with a free DMG download served from the site.
* **`tools/`** — helper apps that render the real widgets into screenshots, the teaser film and the website's pill loops.

---

## ⚡ Key Capabilities

**Working today:**

* **The dashboard (the resting pill)**: one pill for the everyday things. Collapsed (253×41): the 24-hour time on the left; Wi-Fi, Bluetooth device battery and the Mac's battery on the right, all at one size. Expanded (360×136, never resized, a 6 px black margin all round): a four-card grid — weather (temperature, condition, feels-like and place, humidity / UV / wind), battery with the next alarm (a Mac with no battery gets a dedicated alarm card), the Wi-Fi network, and Bluetooth devices. Cards that touch a corner of the pill follow its curve (18 px); all other corners are 10 px. Edge states are handled: charging, low battery (≤ 20%, orange), critical (≤ 15%, red), no Wi-Fi, no Bluetooth device, weather not yet loaded, Wi-Fi unreadable (Location off). It also shows every ongoing task at once: **music** is ambient (a small circular-artwork chip beside the stats, or a slim row under a compact stats grid, tinted with the artwork's own colour and with a soft hover sheen in that colour), while a **download, copy, timer or stopwatch** is a task — collapsed, the most important takes the left of the pill with up to two chips and a "+N"; expanded, the stats shrink to a one-line strip (weather, Wi-Fi, battery, time) over the task cards (one task fills the card, two stack at 52 + 40 px, three or more keep two in view with a 64×40 pager). Order: a timer with 60 seconds or less left (it also gets an amber rim), then transfers, then a longer timer or the stopwatch, then music. A finished download holds for 5 seconds with a Show in Finder button and a hairline counting the hold down (hovering pauses it; clicking the button ends it). The cards are designed on shared tokens (`dashboard_tokens.dart`): colours, type, and a card surface with a top-lit hairline.
* **The priority queue, with a time limit on standalone cards**: top to bottom — a call or meeting (below); a ringing timer or alarm; the Shelf while something is happening to it (a drop copying, a drag-out, the delete card); brief alerts (Wi-Fi, Bluetooth, alarms created/edited, severe weather, earthquakes/floods, downloads finishing — 3 s each — and the mic/camera/screen banners, 5 s); then one of music / timer / stopwatch / transfer; then the Shelf holding an item; then the dashboard. Within a tier the newest wins. When music starts it gets its own card for 10 s, and a timer, stopwatch or transfer for 5 s, in whatever view (collapsed or expanded) the pill is in; changing the view, pressing one of its buttons, or resting the pointer on it restarts that time. Alerts count their seconds again if you change the view while they are up. When a card's time is up the pill returns to what was underneath — the Shelf if it holds an item, otherwise the dashboard (which shows the task too) — in the same view. Releasing or deleting the Shelf item returns to the dashboard. Clicking a task tile on the dashboard (not one of its buttons) opens that task's own card; it stays while the pointer is on it and, after 5 s without it, the island collapses straight to the dashboard. Dashboard buttons (pause, cancel, lap, previous/next, play) keep the island expanded and work in place. The mic/camera/screen banners have no expanded view: they fold an open pill back to normal size. A faint hairline in the bottom edge counts down the last seconds before a card hands back and stays full while the pointer is on the pill. A pill that has a time limit only spends it while it is on top: if something more important is already showing, it waits its turn and still gets its whole time; if something more important arrives while it is showing, its clock stops and picks up with what was left (the music, timer and transfer cards' windows above are managed separately and keep running underneath).
* **Now Playing**: Real system-wide media info (title, artist, artwork, elapsed/duration) via the private MediaRemote framework, plus working play/pause/next/previous controls. Spacebar (while expanded and the window is key) and hardware media keys (F7/F8/F9, in any state) control playback — media keys are left to macOS's own routing rather than double-sent, so Islandia only resets its own auto-collapse clock on one. Tapping the artwork/title activates the source app (browser tabs correctly bring the browser forward, not its internal media process) and, with Accessibility permission granted, un-minimizes and raises its window. The collapsed pill shows animated bars while it plays and morphs into the expanded card, which has a draggable progress bar, a volume slider, an output picker, and for podcast apps 15-second skips and a speed control. Auto-hides after sitting paused for a minute with no change. It shows as its own full card for its short window when music starts, and otherwise lives on the dashboard (an artwork chip collapsed; a slim row with previous/play-pause/next and a progress bar expanded). When a second app (a YouTube tab) takes over the system's single "now playing" slot and then stops, a player still putting out audio behind it (Spotify, Music…) is brought back instead of leaving the pill empty; its buttons then drive that app directly.
* **Battery**: Live charge percentage and charging state via IOKit, event-driven (no polling). Shown on the dashboard (green while charging, orange at 20% or less, red at 15% or less).
* **Output device**: Shows "via AirPods Pro" (etc.) whenever audio isn't on the built-in speakers, via CoreAudio.
* **Bluetooth accessory battery & connectivity** — two independent paths, since macOS's own Bluetooth APIs split the same way:
  * **BLE devices** (Magic Mouse/Keyboard/Trackpad, many third-party accessories): live battery via the standard GATT Battery Service, with a 15s backstop poll since macOS has no push notification for a newly-connected peripheral.
  * **Classic devices** (headphones, earbuds, speakers — anything paired over A2DP): CoreBluetooth can't see these at all, so connect/disconnect comes from IOBluetooth instead. Battery for these comes from `bluetoothd`'s own diagnostic log (the same source macOS's own Bluetooth menu reads) — no root access or packet sniffing needed.
  * Either path surfaces a brief connect/disconnect notification; not AirPods, which use a separate undocumented protocol (see Planned).
* **Download & file-transfer progress**: Live progress for anything saving into `~/Downloads` — the file's type icon and name, a progress bar with a percentage that counts smoothly, size and time remaining in the expanded view, pause/resume and cancel buttons (when the downloading app supports them), and, when it finishes, a completed card with the file icon, name, size and kind and a "Show in Finder" button that stays 5 seconds (pressing the button ends it a moment later). A Chromium browser's temporary "Unconfirmed" name is replaced by the real one once known. A transfer gets its own standalone card for its short window when it starts (several are summarised, e.g. "3 transfers"), then lives on the dashboard as a task tile until it finishes; unknown-size transfers show a plain "Downloading" with no percentage. Uses macOS's public file-progress API (the same one Finder and the Dock's Downloads stack read) rather than guessing from partial files, so it shows exactly what apps like Safari and Chromium browsers publish — an app that doesn't publish progress simply isn't shown.
* **Wi-Fi network join/leave**: A brief notification when the current network changes, via CoreWLAN's real push API; the network already joined when monitoring starts is reported quietly (no banner) so the dashboard can show it. Reading the network name requires Location Services authorization (an Apple-imposed anti-tracking gate, not a sandboxing issue) — silent with no fallback until granted.
* **Microphone-, camera-, and screen-capture-in-use indicators**: Mic via a public CoreAudio property (doesn't work for Bluetooth microphones, only built-in/wired — needs no microphone permission of its own). Camera and screen capture both via the same underlying signal — WindowServer's own `StatusIndicator` logging, the same one driving macOS's own menu-bar dots, confirmed working for both native apps and browser-based (WebRTC) camera access. All three follow iOS's own privacy-indicator pattern: full prominence for 5 seconds, then recede to a small persistent dot at the pill's edge (or a brief fixed dot instead of a banner, for anything shorter than that) — overlaid on top of whatever else the island is showing, expanded or not, so a privacy signal can never be hidden.
* **macOS Clock app mirroring** — timers, a stopwatch (with laps), and alarms, read from Clock's own private state and, for timers and the stopwatch, genuinely controllable from the island:
  * **Timers**: countdown, progress bar, Cancel and Pause/Resume — pressing the island's buttons presses Clock's own real buttons via Accessibility UI-scripting.
  * **Stopwatch**: elapsed time plus a live lap table (fastest/slowest highlighted, ranked across the full history) matching Clock's own Stopwatch tab; Lap and Stop drive the real app the same way.
  * **Alarms**: a brief notification when one is created, deleted, edited (time changes), or enabled/disabled — diffed from successive reads of Clock's own state, since there's no push API for any of this. A ringing timer or alarm takes over the island (a red-tinted pill with Dismiss/Repeat or Snooze/Stop) until it's dealt with; those buttons press the system notification's own buttons through Accessibility (not yet verified against a real banner). Several timers are listed on the dashboard; Pause/Cancel currently act on whichever timer Clock lists first, because the native side can't pick a row.
  * The one real limitation: a command can't reach Clock while its window sits on a macOS Space that isn't currently active (some other app full-screen, or a different desktop) — a genuine WindowServer/Accessibility restriction with no public workaround (the same one window-management tools like `yabai`/`AltTab` hit), not a bug. The island shows a brief "Can't Reach Clock" message rather than silently doing nothing when this happens.
* **Weather & disaster alerts**: Open-Meteo conditions (temperature, feels-like, humidity, UV, wind, place name via reverse geocoding) on the dashboard, a brief alert when conditions turn severe, and earthquake/flood alerts from public feeds.
* **The Shelf**: drag a file, folder or text onto the notch and it stays there until you drag it back out or onto the pill to delete it. Collapsed it shows an icon and name; expanded (on hover) it shows type, size, a folder's item count or a snippet's word count, and a corner chip. Same-volume drops are instant; cross-volume drops copy with real progress. Every state is animated: arrival, replacement, dimmed drag-out with a dashed outline, a red release-to-delete card with a lifting bin lid, and a checkmark or lid-snap exit. It is the highest-priority activity — nothing covers it. A drop leaves it collapsed; the next fresh hover opens it, and it folds back five seconds after the pointer leaves. Dropping from a slow source (an iCloud-synced folder, say) shows the copying state after 0.3 s instead of sitting silent.
* **A lock-screen Now Playing card**: while the Mac is locked and a player is active, a Liquid Glass card (real `NSGlassEffectView` on macOS 26+, a frosted blur before that) sits low on the lock screen, between the clock and your avatar, with artwork, title, artist, a scrubbable progress bar, volume, previous / play-pause / next and an output picker. The tint follows the system appearance. A paused player stays for five minutes. It lives in a window that sits in a dedicated window-server space at level 400 — found by experiment, that is what keeps it above the lock screen and clickable (higher-level spaces are hidden once the lock screen is up). It moves like the rest of the app: the glass rises in first and the content resolves inside it in a short stagger (with a soft highlight sweeping across after a fresh lock, a lighter arrival when music starts while already locked, and a near-instant one on waking the display), the title, artist and artwork hand over on a track change (sliding the way you pressed Next or Previous), the play/pause and output glyphs pop when they change, the glass resizes smoothly between its two heights, and Reduce Motion turns all of it into plain fades. Two hidden preferences until the control panel exists: `islandia.lockCard.enabled` (default on) and `islandia.lockCard.hideDetails` (default off: controls only, no title or artwork).
* **A screenshot pill**: after a screenshot the island shows it for 30 seconds so it can be dragged straight into another app (a private copy; the original is never moved). Dropping it back on the island deletes the copy; Show in Finder reveals the original. macOS may ask once for access to the screenshot folder.
* **A menu-bar icon**: a small Islandia icon in the macOS menu bar with one item, "Quit Islandia" (⌘Q). Quitting also stops the helper processes the app started (the media adapter and the `log stream` readers). The icon is the `StatusBarIcon` image set; `StatusItemController.swift` installs it.
* **Stays put while you swipe between Spaces**: the Island's window lives in its own always-on-top space, so a three-finger swipe between desktops or full-screen apps no longer makes it disappear.

* **Calls and meetings** *(ongoing calls only; checked on real Discord and Google Meet calls)*: while a call is going on Islandia shows it — a pill for 5 s when it starts, then a tile on the dashboard for as long as it lasts (the app's mark, a running length, the meeting's name where there is one, and Open, which takes you to the call, to the right tab for a web call) — and when it ends a "Call ended" pill with how long it lasted. A call is "going on" when the app's microphone has been open for a moment: that needs no permission for a native app (Discord, FaceTime, Zoom, Teams, Slack, WhatsApp, Telegram, Signal…) and only macOS Automation for a browser, which Islandia asks for every tab's title so a meeting in a background tab, a minimized window or another Space is found (Google Meet, Zoom/Teams web, WhatsApp Web…). A browser call lasts while the browser's microphone is open and its call tab is there, so music in another tab never keeps it alive; muting never ends one. Google Meet's pre-join screen already has the microphone open, so it counts as a call too. Incoming and outgoing rings, waiting rooms, missed and declined calls are deliberately not detected. Accessibility is not asked for; if you have given it, a native meeting app's window title names the call. In a debug build, `curl 'localhost:48877/?state=inCall&app=Google%20Meet&name=abc-defg-hij&since=120'` and then `state=ended` play a call (see `call_simulator.dart`).
* **Motion**: one shared set of timings and curves (340 ms expand, 250 ms collapse, staggered expanded cards, press/hover feedback on buttons), with the pill's size animated natively and its content on matching clocks. When one activity replaces another the swap depends on who is more important: a new arrival drops in over the old one, which recedes, and when it ends it lifts away while what was underneath rises back (a distinct return, not the arrival played backwards). Dashboard tiles glide between layouts and the queue pager slides sideways on critically damped springs; a clicked tile's card grows out of the tile; the battery card blooms its rim once when charging starts or it turns low or critical; numbers roll when they change. Reduce Motion gets plain fades.
* **Multi-display / notch-less support**: Live-repositions on display connect/disconnect, no restart needed.

Islandia only ever *reflects* state — nothing in its own interface starts a task (no in-app timer, no way to place a call from it). Everything above is something already happening elsewhere that the island surfaces, never something it originates; the app's own in-app countdown timer was removed in favor of mirroring the real Clock app for exactly this reason.

Several of the above depend on undocumented sources rather than a public API: camera/screen-capture and Clock's alarm-ringing state (both a private system log), Bluetooth Classic accessory battery (`bluetoothd`'s own log), and Clock's timer/stopwatch/alarm state itself (a private preferences file). Any of these could change or go silent on any macOS update with no notice — the deliberate, consistent failure mode everywhere this applies is silence, never a crash. The lock-screen card and the swipe fix also use a few private SkyLight window-space calls, loaded at runtime: if macOS removes one, the window behaves as an ordinary one again (no lock-screen card, the pill drops out during a swipe) rather than failing.

**Planned, not yet built:**
* A low-battery alert, and per-timer Pause/Cancel targeting (needs Accessibility row selection in Clock)
* AirPods battery (needs their undocumented Bluetooth protocol, not the standard GATT service above — deferred until there's real AirPods hardware on hand to verify a decoder against)
* A control panel behind the menu-bar icon (Settings, Launch at login), per-activity on/off switches including per-app call detection, a permissions list (Accessibility, Location, Bluetooth, Automation), the few timings, and About
* Calls and meetings: ongoing calls are checked on Discord and Google Meet; Zoom, Teams, WhatsApp, Slack, Telegram and Signal desktop have not been tried

---

## 🏗️ Architecture Overview

```
                      ┌────────────────────────────────────────┐
                      │         Flutter (Dart) App Shell        │
                      │  Activity Engine, priority stack, UI    │
                      └───────────────────┬────────────────────┘
                                          │  platform channels
                                          ▼
                      ┌────────────────────────────────────────┐
                      │      Swift Native Bridge (macos/Runner) │
                      │  The window itself IS the pill —        │
                      │  a borderless, non-activating NSWindow  │
                      └───────────────────┬────────────────────┘
       │          │           │           │           │           │
       ▼          ▼           ▼           ▼           ▼           ▼
  ┌─────────┐┌─────────┐┌───────────┐┌───────────┐┌──────────┐┌──────────┐
  │MediaRe- ││CoreAudio││  IOKit /  ││  Private  ││ CoreWLAN ││WindowSer-│
  │mote /   ││/CoreWLAN││CoreBlue-  ││  Clock    ││          ││ver logs /│
  │ IOKit   ││         ││tooth/IOBt ││  state    ││          ││bluetoothd│
  └─────────┘└─────────┘└───────────┘└───────────┘└──────────┘└──────────┘
```

* **App shell**: Flutter compiled to native macOS. The window is a hand-rolled, borderless `NSWindow` (`.nonactivatingPanel`) whose *frame is the pill itself* — there's no invisible canvas around it, so anything outside its bounds is click-through for free. (Considered `macos_window_utils`; it only manipulates a standard window and doesn't support the non-activating/click-through/all-Spaces behavior this needs, so the window is hand-written instead.) Not sandboxed — the app spawns log-watching subprocesses, reads another app's private preferences, and drives Clock via Accessibility, none of which are compatible with the App Sandbox.
* **Native bridge** (`app/macos/Runner/`): one Swift file per integration, each isolating a fragile or privileged dependency so it can never take the rest of the app down:
  * `NowPlayingChannel.swift` — MediaRemote is locked down to Apple-signed processes since macOS 15.4. Worked around via the vendored, open-source [`mediaremote-adapter`](https://github.com/ungive/mediaremote-adapter) (BSD-3-Clause, see `app/macos/Runner/Resources/MediaRemoteAdapter/LICENSE`): `/usr/bin/perl` — which macOS trusts — dynamically loads a small bundled framework and streams JSON over stdout. Islandia manages that subprocess; it never touches MediaRemote directly. Also handles hardware media keys (global + local `NSEvent` monitors) and activating the source app (with an Accessibility-gated un-minimize/raise as a best-effort fallback).
  * `BatteryStreamHandler.swift` — IOKit power-source notifications.
  * `AudioRouteChannel.swift` — CoreAudio default-output-device tracking.
  * `BluetoothBatteryChannel.swift` — CoreBluetooth, standard GATT Battery Service only.
  * `BluetoothClassicChannel.swift` — IOBluetooth for Classic (A2DP) connect/disconnect, plus a `log stream` against `bluetoothd`'s own `CBPowerSource` category for battery.
  * `WiFiConnectionChannel.swift` — CoreWLAN's `CWEventDelegate`, gated on Location Services authorization for reading the SSID; reports the starting network as a "baseline" event.
  * `WeatherChannel.swift` / `LocationProvider.swift` — Open-Meteo requests and CoreLocation + reverse geocoding for the place name.
  * `CalamityAlertChannel.swift` — public earthquake/flood feeds.
  * `DownloadProgressChannel.swift` — publishes in-flight transfers from `NSProgress`' file-progress API, plus a finished event with size and kind, pause/resume/cancel, Finder reveal, and file icons.
  * `ShelfChannel.swift` / `ShelfCopier.swift` — the Shelf's drag-in/drag-out sessions, item details, and cross-volume copy with real byte progress; clearing the old item and building the icon happen off the main thread.
  * `IslandSpace.swift` — loads the few SkyLight calls that put a window into its own always-on-top space (the Island's, and a second one at level 400 for the lock-screen card), and asks the window server to confirm membership.
  * `MainFlutterWindow.swift` holds an activity assertion for the life of the app: Islandia is a background agent, and without it macOS naps it and timers meant to fire in a fraction of a second were measured running 30 to 110 seconds late.
  * `LockScreenCard.swift` / `LockCardView.swift` / `LockCardChannel.swift` — the lock-screen card: the panel and lock/unlock handling, the SwiftUI card inside the glass view, and the channel to `lib/providers/lock_card_bridge.dart`, which forwards Now Playing and the output device and runs the card's buttons.
  * `RingingNotificationController.swift` — presses the Dismiss/Repeat/Snooze/Stop actions on the system's ringing notification through Accessibility.
  * `MicrophoneActivityChannel.swift` — CoreAudio's `kAudioDevicePropertyDeviceIsRunningSomewhere` on the default input device; reads a HAL property, never opens an audio stream, so it needs no microphone permission of its own.
  * `CameraActivityChannel.swift` / `ScreenCaptureActivityChannel.swift` — both thin wrappers around `WindowServerStatusIndicatorAdapter.swift`, which spawns `/usr/bin/log stream` against WindowServer's own `StatusIndicator` logging (the same signal behind macOS's own menu-bar dots), with a one-shot backfill on launch/restart and crash-restart with backoff. No public API exists for either at all; it's a log message format, not a documented one.
  * `ClockPreferencesReader.swift` — reads Clock's own timer/stopwatch/alarm state straight out of its private preferences file; no public API exists.
  * `ClockAlarmRingingWatcher.swift` — the plist can't distinguish "just fired, still ringing" from "already dismissed," so this watches a separate private log for the alert-tone play/stop lines that can.
  * `ClockUIController.swift` / `ClockStopwatchController.swift` / `ClockTimerController.swift` — Accessibility UI-scripting to actually press Clock's own real buttons (Clock has no AppleScript dictionary beyond the generic `application` suite).
  * `ClockActivityChannel.swift` — combines all of the above into one stream + one command channel for the Dart side.
  * `CallActivityChannel.swift` / `CallActivityAdapter.swift` / `CallSessionTracker.swift` / `CallCatalog.swift` / `CallSystemWatchers.swift` — calls and meetings: per-process CoreAudio input/output (checked again every second, since macOS does not always announce a change) decides who is in a call, a browser's tab titles (Automation) say which service it is, and a pure state machine turns that into `inCall` and `ended` events.
  * `NowPlayingChannel.swift` also holds the CoreAudio output probe (which apps are making sound, polled only while Dart has a second player to check on) and Play/Pause/Next for Spotify and Music through Automation.
  * `IslandWindowChannel.swift` — window frame/position, notch geometry, outside-click detection, live screen-change handling.
  * `MainFlutterWindow.swift` — the window itself.

---

## 🛠️ Tech Stack

* **App Shell** (`app/`): [Flutter](https://flutter.dev/) (Dart) for the UI/Activity Engine, Swift for everything AppKit-only (window behavior, MediaRemote, CoreAudio, CoreBluetooth/IOBluetooth, CoreWLAN, Accessibility).
* **Marketing Site** (`web/`): [Next.js 16](https://nextjs.org/) (App Router), React 19, TypeScript, Tailwind CSS 4, Lucide React Icons, `clsx`, `tailwind-merge`. Motion is plain CSS plus small `IntersectionObserver` hooks (no animation library); the pill animations are short silent videos recorded from the real app (see `tools/`).
* **Distribution**: a free direct download of a DMG served from our own website, not the Mac App Store — a deliberate choice, since several core features here (private-API log scraping, Accessibility UI-scripting on another app) wouldn't survive App Store review anyway. `scripts/make-dmg.sh` builds the DMG (ad-hoc signed by default; with a Developer ID certificate and a notary profile it signs the app with the hardened runtime and notarizes the DMG). Until it is signed and notarized, macOS asks users to confirm once on first launch (Open Anyway on macOS 15+). One fully-furnished release rather than a frequent-update cadence — no in-app auto-update mechanism planned.
* **Permissions requested** (each switches on a single feature; the app runs without any of them, and the website's FAQ explains the same list): **Accessibility** (pressing Clock and ringing-banner buttons, raising the source app's window, reading a call window's title); **Automation** (controlling Spotify or Music, and reading a browser's tab titles to find calls); **Bluetooth** (accessory battery and connect/disconnect); **Location** (weather and disaster alerts; macOS also requires it to read the Wi-Fi network's name); **Files and folders** (Downloads for live progress, Desktop or the screenshot folder to find new screenshots, and, if macOS asks, other apps' data to show a browser download's real name). Notably *not* the microphone, camera or screen recording — the privacy indicators read out-of-band system signals instead.

---

## 📁 Repository Structure

```text
├── app/                          # The macOS app (Flutter + Swift)
│   ├── lib/
│   │   ├── engine/                # Activity model, the priority stack
│   │   ├── shell/                 # The Island widget, window channel, motion (tokens + shared widgets), geometry, privacy indicators
│   │   ├── providers/             # Real data sources and their activities: Now Playing, Battery, Audio Route, Bluetooth,
│   │   │                          # Wi-Fi, Weather, Calamity, Downloads, Shelf, Mic/Camera/Screen, Clock; plus the unified
│   │   │                          # dashboard (dashboard_activity/deck/layout/tasks + one tile file per task kind)
│   │   └── main.dart
│   ├── test/                      # Mirrors lib/ — unit tests for the engine/providers/geometry,
│   │   │                          # widget tests for the shell and privacy indicators
│   └── macos/Runner/              # Native Swift bridge (see Architecture above), incl. the menu-bar icon (StatusItemController)
├── web/                          # Marketing site (Next.js App Router, Tailwind 4)
│   ├── src/app/                   # Page, layout, global styles and motion tokens, API route, icons
│   ├── src/components/            # layout/ (bars, bands, bezel), interactive/ (hero video, pill loops, FAQ, form), motion/, sections/
│   ├── src/content/copy.ts        # All of the site's copy
│   └── public/assets/             # Pill stills (pill-*.png), pill loops (loop-*.mp4), teaser film, logo
├── tools/                        # Helper apps that render the real widgets into marketing material (see tools/README.md)
│   ├── pill-gallery/              # PNG of every state of every pill
│   └── teaser-recorder/           # Teaser film clips, the film editor and the website's pill loops
├── brand/                        # Source files for the logo (logo.svg) and the menu-bar glyph
├── docs/                         # This file
├── temp/                          # Local scratch and reference material (gitignored)
└── README.md
```

---

## 🚀 Running things

**Marketing site:**

```bash
cd web
npm run dev
```

Then open [http://localhost:3000](http://localhost:3000).

**Packaging a release:**

```bash
scripts/make-dmg.sh --build            # build the release app and write dist/Islandia-<version>.dmg
scripts/make-dmg.sh --build --publish  # ...and copy it to web/public/downloads/Islandia.dmg (what the site serves)
```

After publishing a new version, update `DOWNLOAD` (version and size) in `web/src/content/copy.ts`. Set `SIGN_IDENTITY` (and `NOTARY_PROFILE` to notarize) to sign for distribution; the comments at the top of the script explain both.

**Website environment:** `NEXT_PUBLIC_SITE_URL` (the site's public address) makes the social-card image links resolve correctly in production.

**Download counter:** every Download button goes to `/download`, which counts the download in Supabase (one row per UTC day, see `web/supabase/schema.sql`) and then redirects to `/downloads/Islandia.dmg`. Crawlers and `HEAD` requests are not counted, and a failing database never blocks a download. Set `SUPABASE_URL`, `SUPABASE_SECRET_KEY` (the `sb_secret_…` key, server-only; the older `SUPABASE_SERVICE_ROLE_KEY` also works) and `STATS_SECRET` in the host's environment. To read the numbers, open the site, open the browser console and run `islandia.downloads("<STATS_SECRET>")`; the command only calls `/api/downloads`, which answers 401 without the password.

**The app:**

```bash
cd app
flutter run -d macos
```

It's a borderless overlay with no Dock icon, so it won't take normal keyboard focus by default — quit it with the menu-bar icon (Quit Islandia), with `q` in that terminal, or `killall islandia`.

```bash
cd app
flutter test      # unit + widget tests
flutter analyze   # static analysis
```

**Keeping permissions between builds.** Debug builds are ad-hoc signed, so every rebuild is a "new app" to macOS and it forgets the Accessibility, Automation and Bluetooth permissions. To keep them, put a self-signed code-signing certificate named `Islandia Local Dev` in your login keychain and add `CODE_SIGN_IDENTITY = Islandia Local Dev` to `app/macos/Runner/Configs/Local.xcconfig` (git-ignored, optional). Grant the permissions once more after the next build and they stay. To re-open the same build without rebuilding (and keep its grants), use `open app/build/macos/Build/Products/Debug/islandia.app`.

---

## 🗺️ Roadmap

Tracked in detail against the full build blueprint in `temp/ROADMAP_PROGRESS.md` (gitignored, local-only). In short:

1. **Core Shell & Activity Engine** *(done)* — the borderless pill, live notch detection, the priority stack, shared animation.
2. **Core System Activities** *(mostly done)* — Now Playing, Battery, Audio Route, Bluetooth (BLE + Classic accessory battery/connectivity), Wi-Fi connect/disconnect, microphone/camera/screen-capture-in-use, and macOS Clock mirroring (timers, stopwatch, alarms — read *and* controlled) are all real. AirPods battery remains blocked (v1 tier) on their undocumented protocol — deferred until real hardware is on hand to verify a decoder against.
3. **Weather & the Shelf** *(mostly done)* — Open-Meteo weather and the Shelf (drag in, drag out, delete, cross-volume copy progress) are built and animated; the lock-screen Now Playing card and the screenshot drag-out pill are built.
4. **Power-User Activities** *(done)* — downloads/file-transfer progress, now also shown as tiles on the dashboard.
   * **The unified dashboard** *(built, needs real-hardware checks)* — the resting pill plus every ongoing task at once, with the standalone-card windows described above.
5. **Website** *(built)* — a one-page site in `web/` (hero film, feature chapters with live pill loops, FAQ and a free DMG download), in dark and light.
6. **Communications & Live Activities** *(ongoing calls built and checked on real calls)* — calls/meetings, deliberately last since they depend on the least stable APIs: the joined/ongoing/ended call pills and the dashboard tile. Incoming and outgoing rings, waiting rooms, sports, travel and navigation from this phase's plan are not built.
7. **Ship** — a small settings window first (menu-bar icon, activity toggles, permissions), then a free direct download from our own website only (no App Store). The first release ships unsigned, with a "how to open Islandia" guide on the download page (macOS's Open Anyway steps); Apple Developer Program enrollment and notarization come later, so macOS accepts the download without a warning.
8. **Intelligence, Windows & Future** *(later)* — an AI command layer, an all-displays mode, a Windows port.

---

## 🛡️ License

Proprietary. All rights reserved, except the vendored `mediaremote-adapter` under `app/macos/Runner/Resources/MediaRemoteAdapter/`, which is BSD-3-Clause (© Jonas van den Berg and contributors) — see the `LICENSE` file alongside it.
