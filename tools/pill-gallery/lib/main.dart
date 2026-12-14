import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:islandia/engine/activity.dart';
import 'package:islandia/providers/battery_provider.dart';
import 'package:islandia/providers/bluetooth_battery_activity.dart';
import 'package:islandia/providers/bluetooth_battery_provider.dart';
import 'package:islandia/providers/calamity_alert_activity.dart';
import 'package:islandia/providers/calamity_alert_provider.dart';
import 'package:islandia/providers/call_activity.dart';
import 'package:islandia/providers/call_provider.dart';
import 'package:islandia/providers/camera_activity_activity.dart';
import 'package:islandia/providers/clock_alarm_activity.dart';
import 'package:islandia/providers/clock_awareness_activity.dart';
import 'package:islandia/providers/clock_awareness_provider.dart';
import 'package:islandia/providers/dashboard_activity.dart';
import 'package:islandia/providers/dashboard_tasks.dart';
import 'package:islandia/providers/download_provider.dart';
import 'package:islandia/providers/microphone_activity_activity.dart';
import 'package:islandia/providers/audio_route_provider.dart';
import 'package:islandia/providers/now_playing_activity.dart';
import 'package:islandia/providers/now_playing_provider.dart';
import 'package:islandia/providers/screen_capture_activity.dart';
import 'package:islandia/providers/screenshot_activity.dart';
import 'package:islandia/providers/screenshot_provider.dart';
import 'package:islandia/providers/shelf_activity.dart';
import 'package:islandia/providers/shelf_provider.dart';
import 'package:islandia/providers/weather_activity.dart';
import 'package:islandia/providers/weather_provider.dart';
import 'package:islandia/providers/wifi_connection_activity.dart';
import 'package:islandia/shell/privacy_indicator.dart';

const Size collapsedSize = Size(253, 41);
const Size expandedSize = Size(360, 136);

class Case {
  Case(this.group, this.name, this.build, {this.dots = false, this.note});
  final String group;
  final String name;
  final Activity Function() build;

  /// Overlay the three privacy dots on top, as the shell does.
  final bool dots;

  /// Plain-language description printed under the pill on the sheet.
  final String? note;
}

late Uint8List artwork;
late Uint8List pdfIcon;
late Uint8List folderIcon;
late Uint8List shotWide;

/// Discord's real icon, as macOS hands it to the app (a 96 px PNG); used by the call cases.
late Uint8List discordIcon;
late Uint8List shotTall;
late Uint8List shotSquare;

/// A stand-in screenshot: a wallpaper with a window on it, at the shape asked for (the real one is 3024x1964).
Future<Uint8List> makeShot(int w, int h, {Color a = const Color(0xFF3B3F8F), Color b = const Color(0xFFB36AD8)}) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  final rect = Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble());
  canvas.drawRect(rect, Paint()..shader = ui.Gradient.linear(rect.topLeft, rect.bottomRight, [a, b]));
  final win = Rect.fromLTWH(w * 0.12, h * 0.16, w * 0.76, h * 0.68);
  canvas.drawRRect(RRect.fromRectAndRadius(win, Radius.circular(w * 0.025)), Paint()..color = const Color(0xFF1C1C1E));
  final bar = Rect.fromLTWH(win.left, win.top, win.width, h * 0.07);
  canvas.drawRRect(RRect.fromRectAndCorners(bar, topLeft: Radius.circular(w * 0.025), topRight: Radius.circular(w * 0.025)), Paint()..color = const Color(0xFF2C2C2E));
  for (var i = 0; i < 3; i++) {
    canvas.drawCircle(Offset(win.left + w * (0.035 + 0.03 * i), bar.center.dy), w * 0.009, Paint()..color = [const Color(0xFFFF5F57), const Color(0xFFFEBC2E), const Color(0xFF28C840)][i]);
  }
  for (var i = 0; i < 6; i++) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(win.left + w * 0.04, win.top + h * (0.12 + 0.085 * i), w * (0.5 - 0.04 * (i % 3)), h * 0.03), Radius.circular(h * 0.015)),
      Paint()..color = Colors.white.withValues(alpha: 0.16),
    );
  }
  final image = await recorder.endRecording().toImage(w, h);
  return (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
}

Future<Uint8List> makeArtwork() async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  const size = 300.0;
  final paint = Paint()
    ..shader = ui.Gradient.linear(
      Offset.zero,
      const Offset(size, size),
      [const Color(0xFF3A1C71), const Color(0xFFD76D77), const Color(0xFFFFAF7B)],
      [0.0, 0.5, 1.0],
    );
  canvas.drawRect(const Rect.fromLTWH(0, 0, size, size), paint);
  canvas.drawCircle(const Offset(150, 150), 70, Paint()..color = const Color(0x55FFFFFF));
  final image = await recorder.endRecording().toImage(size.toInt(), size.toInt());
  return (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
}

Future<Uint8List> channelIcon(String method, [String? arg]) async {
  const channel = MethodChannel('islandia/downloads/control');
  return (await channel.invokeMethod<Uint8List>(method, arg))!;
}

List<Case> buildCases() {
  final now = DateTime.now();
  NowPlayingSnapshot np({
    bool playing = true,
    String title = 'Baarishein',
    String? artist = 'Anuv Jain',
    bool art = true,
    double elapsed = 22,
    double duration = 207,
  }) {
    return NowPlayingSnapshot(
      bundleIdentifier: 'com.spotify.client',
      title: title,
      artist: artist,
      isPlaying: playing,
      elapsedSeconds: elapsed,
      durationSeconds: duration,
      timestamp: now,
      artworkBytes: art ? artwork : null,
    );
  }

  WeatherSnapshot weather({
    int code = 0,
    bool day = true,
    double temp = 21,
    bool severe = false,
    String? place = 'Preet Vihar',
  }) {
    return WeatherSnapshot(
      temperatureCelsius: temp,
      apparentTemperatureCelsius: temp - 2,
      humidityPercent: 58,
      weatherCode: code,
      isSevere: severe,
      isDay: day,
      uvIndex: 4,
      windSpeedKmh: 7,
      windDirectionDegrees: 220,
      placeName: place,
    );
  }

  BatterySnapshot battery(double pct, {bool charging = false, bool charged = false, bool ac = false}) =>
      BatterySnapshot(percentage: pct, isCharging: charging, isCharged: charged, isOnACPower: ac);

  const alarm = ClockAlarm(id: 'a', title: 'Wake up', hour: 7, minute: 30, enabled: true);
  const timer = ClockRunningTimer(
    id: 't',
    remaining: Duration(minutes: 1, seconds: 30),
    title: 'Pasta',
    duration: Duration(minutes: 3),
  );
  const timerLong = ClockRunningTimer(
    id: 't2',
    remaining: Duration(minutes: 24, seconds: 12),
    title: 'Bread proofing',
    duration: Duration(minutes: 45),
  );
  const stopwatch = ClockRunningStopwatch(
    id: 's',
    elapsed: Duration(minutes: 1, seconds: 23, milliseconds: 450),
    laps: [
      Duration(seconds: 24, milliseconds: 310),
      Duration(seconds: 31, milliseconds: 80),
      Duration(seconds: 19, milliseconds: 520),
    ],
  );
  const timerSnapshot = ClockAwarenessSnapshot(isAlarmRinging: false, timers: [timer, timerLong], stopwatch: null);
  const stopwatchSnapshot = ClockAwarenessSnapshot(isAlarmRinging: false, timers: [], stopwatch: stopwatch);
  const ringingSnapshot = ClockAwarenessSnapshot(
    isAlarmRinging: true,
    timers: [ClockRunningTimer(id: 't', remaining: Duration.zero, title: 'Pasta')],
    stopwatch: null,
  );

  DownloadTransfer transfer({
    String id = '1',
    String name = 'Holiday-Photos.zip',
    TransferOperation op = TransferOperation.downloading,
    double fraction = 0.42,
    bool indeterminate = false,
    int? done = 4200000,
    int? total = 10000000,
    double? seconds = 95,
    bool paused = false,
  }) {
    return DownloadTransfer(
      id: id,
      name: name,
      operation: op,
      fraction: fraction,
      isIndeterminate: indeterminate,
      completedUnits: done,
      totalUnits: total,
      secondsRemaining: seconds,
      isPausable: true,
      isPaused: paused,
      isCancellable: true,
    );
  }

  ShelfSnapshot shelf({
    ShelfItemKind kind = ShelfItemKind.file,
    String name = 'Quarterly-Report.pdf',
    Uint8List? thumb,
    int? size = 2516582,
    String? kindDescription,
    int? itemCount,
    int? wordCount,
    bool pendingDelete = false,
    bool dragging = false,
  }) {
    return ShelfSnapshot.holding(
      kind: kind,
      displayName: name,
      thumbnailPng: thumb,
      sizeBytes: size,
      kindDescription: kindDescription,
      itemCount: itemCount,
      wordCount: wordCount,
      pendingDelete: pendingDelete,
      isDragging: dragging,
    );
  }

  return [
    // --- Dashboard (resting state)

    Case('tasks', 'music-only', () => buildDashboardActivity(_home(tasks: [_npTask()]))),
    Case('tasks', 'download-only', () => buildDashboardActivity(_home(tasks: [_dlTask('Holiday-Photos.zip', 0.64)]))),
    Case('tasks', 'timer-only', () => buildDashboardActivity(_home(tasks: [_timerTask('Pasta', 90)]))),
    Case('tasks', 'stopwatch-only', () => buildDashboardActivity(_home(tasks: [_swTask()]))),
    Case(
      'tasks',
      'download-and-music',
      () => buildDashboardActivity(_home(tasks: [_dlTask('Holiday-Photos.zip', 0.64), _npTask()])),
    ),
    Case(
      'tasks',
      'timer-and-download',
      () => buildDashboardActivity(_home(tasks: [_timerTask('Pasta', 90), _dlTask('Holiday-Photos.zip', 0.64)])),
    ),
    Case(
      'tasks',
      'three-tasks',
      () => buildDashboardActivity(
        _home(tasks: [_timerTask('Pasta', 42), _dlTask('Holiday-Photos.zip', 0.64), _npTask()]),
      ),
    ),
    Case(
      'tasks',
      'four-tasks',
      () => buildDashboardActivity(
        _home(tasks: [_timerTask('Pasta', 42), _dlTask('Holiday-Photos.zip', 0.64), _swTask(), _npTask()]),
      ),
    ),
    Case('dashboard', 'weather-clear-night', () => buildDashboardActivity(_homeWith(weather(day: false, temp: 14)))),
    Case('dashboard', 'weather-cloudy', () => buildDashboardActivity(_homeWith(weather(code: 3, temp: 17)))),
    Case('dashboard', 'weather-fog', () => buildDashboardActivity(_homeWith(weather(code: 45, temp: 9)))),
    Case('dashboard', 'weather-rain', () => buildDashboardActivity(_homeWith(weather(code: 61, temp: 12)))),
    Case('dashboard', 'weather-snow', () => buildDashboardActivity(_homeWith(weather(code: 71, temp: -2)))),
    Case('dashboard', 'weather-thunderstorm', () => buildDashboardActivity(_homeWith(weather(code: 95, temp: 24)))),
    Case('tasks', 'music-paused', () => buildDashboardActivity(_home(tasks: [_npTask(playing: false)]))),
    Case(
      'tasks',
      'music-long-title',
      () => buildDashboardActivity(
        _home(
          tasks: [
            _npTask(title: 'A Really Quite Long Song Title That Keeps Going', artist: 'An Artist With A Long Name'),
          ],
        ),
      ),
    ),
    Case(
      'tasks',
      'download-paused',
      () => buildDashboardActivity(_home(tasks: [_dlTask('Holiday-Photos.zip', 0.64, paused: true)])),
    ),
    Case(
      'tasks',
      'download-unknown-size',
      () => buildDashboardActivity(_home(tasks: [_dlTask('stream.mp4', 0, indeterminate: true)])),
    ),
    Case(
      'tasks',
      'copy-in-progress',
      () => buildDashboardActivity(_home(tasks: [_dlTask('Project-Archive.zip', 0.4, op: TransferOperation.copying)])),
    ),
    Case(
      'tasks',
      'two-downloads',
      () => buildDashboardActivity(
        _home(tasks: [_dlTask('Holiday-Photos.zip', 0.64), _dlTask('Movie.mkv', 0.18, minute: 5)]),
      ),
    ),
    Case('tasks', 'timer-paused', () => buildDashboardActivity(_home(tasks: [_timerTask('Pasta', 150, paused: true)]))),
    Case(
      'tasks',
      'timer-and-stopwatch',
      () => buildDashboardActivity(_home(tasks: [_timerTask('Pasta', 150), _swTask()])),
    ),
    Case(
      'tasks',
      'imminent-timer-and-music',
      () => buildDashboardActivity(_home(tasks: [_timerTask('Pasta', 25), _npTask()])),
    ),

    Case(
      'tasks',
      'download-done',
      () => buildDashboardActivity(
        _home(
          tasks: [
            DownloadDoneTask(
              startedAt: DateTime.now(),
              key: 'k',
              name: 'Holiday-Photos.zip',
              operation: TransferOperation.downloading,
              path: '/tmp/a.zip',
              sizeBytes: 220 * 1024 * 1024,
              kindDescription: 'ZIP Archive',
            ),
            _npTask(),
          ],
        ),
      ),
    ),
    Case(
      'dashboard',
      'idle',
      () => buildDashboardActivity(
        DashboardData(
          battery: battery(0.84),
          weather: weather(),
          wifi: const DashboardWiFi(name: 'Airtel_geri_42', connected: true),
          bluetooth: const [
            BluetoothDeviceBattery(name: 'MX Master 3', batteryPercent: 62),
            BluetoothDeviceBattery(name: 'WH-CH520', batteryPercent: 85),
          ],
          nextAlarm: const ClockAlarm(id: 'a', title: 'Wake', hour: 7, minute: 30, enabled: true),
        ),
      ),
    ),
    Case(
      'dashboard',
      'charging',
      () => buildDashboardActivity(
        DashboardData(
          battery: battery(0.48, charging: true, ac: true),
          weather: weather(),
          wifi: const DashboardWiFi(name: 'Airtel_geri_42', connected: true),
          bluetooth: const [BluetoothDeviceBattery(name: 'WH-CH520', batteryPercent: 85)],
        ),
      ),
    ),
    Case(
      'dashboard',
      'low-battery-no-wifi',
      () => buildDashboardActivity(
        DashboardData(
          battery: battery(0.08),
          weather: weather(temp: 31),
          wifi: const DashboardWiFi(name: '', connected: false),
          bluetooth: const [BluetoothDeviceBattery(name: 'WH-CH520', batteryPercent: 85)],
        ),
      ),
    ),
    Case(
      'dashboard',
      'no-bluetooth-no-alarm',
      () => buildDashboardActivity(
        DashboardData(
          battery: battery(0.72),
          weather: weather(code: 61, temp: 9),
          wifi: const DashboardWiFi(name: 'Home', connected: true),
        ),
      ),
    ),
    Case(
      'dashboard',
      'three-devices',
      () => buildDashboardActivity(
        DashboardData(
          battery: battery(1.0, charged: true, ac: true),
          weather: weather(day: false, temp: 14),
          wifi: const DashboardWiFi(name: 'Airtel_geri_42', connected: true),
          bluetooth: const [
            BluetoothDeviceBattery(name: 'Magic Mouse', batteryPercent: 20),
            BluetoothDeviceBattery(name: 'Keys', batteryPercent: 50),
            BluetoothDeviceBattery(name: 'Pods', batteryPercent: 80),
          ],
          nextAlarm: const ClockAlarm(id: 'a', title: 'Alarm', hour: 6, minute: 5, enabled: true),
        ),
      ),
    ),

    // --- Now Playing
    ...(() {
      NowPlayingSnapshot np({
        String title = 'Baarishein',
        String? artist = 'Anuv Jain',
        bool playing = true,
        bool art = true,
        double? duration = 207,
      }) => NowPlayingSnapshot(
        bundleIdentifier: 'com.spotify.client',
        title: title,
        artist: artist,
        isPlaying: playing,
        elapsedSeconds: 24,
        durationSeconds: duration,
        timestamp: DateTime.now(),
        artworkBytes: art ? artwork : null,
      );
      Activity build(NowPlayingSnapshot s, {AudioRouteSnapshot? route}) =>
          buildNowPlayingActivity(s, audioRoute: route, onControlPressed: () {});
      const speakers = AudioRouteSnapshot(name: 'MacBook Pro Speakers', isBuiltIn: true);
      const airpods = AudioRouteSnapshot(name: 'AirPods Pro', isBuiltIn: false);
      return [
        Case('now-playing', 'playing-built-in', () => build(np(), route: speakers),
            note: 'Playing to the Mac: 56 pt artwork, green live bars, the progress track between its times, the transport row centred, and the laptop output button at the right (it opens the output picker).'),
        Case('now-playing', 'paused', () => build(np(playing: false), route: speakers),
            note: 'Paused: the artwork keeps its size but goes quiet (colour drains, a little darker), the bars become four still dots, the play glyph shows and the progress fill dims.'),
        Case('now-playing', 'playing-airpods', () => build(np(), route: airpods),
            note: 'Playing to AirPods: the output button becomes a capsule with the device glyph and its name.'),
        Case('now-playing', 'no-artwork-no-artist', () => build(np(art: false, artist: null), route: speakers),
            note: 'No artwork: a neutral tile with a music note. No artist: the title centres in the space.'),
        Case('now-playing', 'long-title', () => build(np(title: 'A Really Quite Long Song Title That Goes On And On', artist: 'An Artist With A Rather Long Name Indeed'), route: speakers)),
        Case('now-playing', 'no-duration-stream', () => build(np(duration: null), route: speakers),
            note: 'A stream with no length: no progress bar or times, and the transport row moves up to fill the space.'),
      ];
    })(),

    // --- Clock
    Case('clock', 'timer-ringing', () => buildTimerRingingActivity(ringingSnapshot)),
    Case('clock', 'alarm-ringing', () => buildAlarmRingingActivity(alarm: alarm)),

    // --- Alerts (brief notifications)
    Case('alerts', 'wifi-connected', () => buildWiFiConnectionActivity(networkName: 'Airtel_geri_42', connected: true)),
    Case(
      'alerts',
      'wifi-disconnected',
      () => buildWiFiConnectionActivity(networkName: 'Airtel_geri_42', connected: false),
    ),
    Case(
      'alerts',
      'bluetooth-connected',
      () => buildBluetoothConnectionActivity(deviceName: 'WH-CH520', connected: true, batteryPercent: 100),
    ),
    Case(
      'alerts',
      'bluetooth-disconnected',
      () => buildBluetoothConnectionActivity(deviceName: 'WH-CH520', connected: false),
    ),
    Case('alerts', 'alarm-created', () => buildAlarmAlertActivity(alarm: alarm, kind: AlarmChangeKind.created)),
    Case('alerts', 'alarm-deleted', () => buildAlarmAlertActivity(alarm: alarm, kind: AlarmChangeKind.deleted)),
    Case('alerts', 'alarm-edited', () => buildAlarmAlertActivity(alarm: alarm, kind: AlarmChangeKind.edited)),
    Case('alerts', 'alarm-enabled', () => buildAlarmAlertActivity(alarm: alarm, kind: AlarmChangeKind.enabled)),
    Case('alerts', 'alarm-disabled', () => buildAlarmAlertActivity(alarm: alarm, kind: AlarmChangeKind.disabled)),
    Case('alerts', 'severe-weather', () => buildSevereWeatherAlertActivity(weather(code: 95, severe: true, temp: 31))),
    Case(
      'alerts',
      'calamity-earthquake',
      () => buildCalamityAlertActivity(
        const CalamityAlert(
          id: 'e1',
          kind: 'earthquake',
          headline: 'M 5.2 earthquake',
          place: '42 km N of New Delhi',
          source: 'usgs',
        ),
      ),
    ),
    Case(
      'alerts',
      'calamity-flood',
      () => buildCalamityAlertActivity(
        const CalamityAlert(
          id: 'f1',
          kind: 'flood',
          headline: 'Flood warning — Yamuna',
          place: '18 km from you',
          source: 'gdacs',
        ),
      ),
    ),

    // --- Privacy (full-prominence banners; the dots are separate)
    Case('privacy', 'microphone-in-use', () => buildMicrophoneActivity()),
    Case('privacy', 'camera-in-use', () => buildCameraActivity()),
    Case('privacy', 'screen-recording', () => buildScreenCaptureActivity()),

    // --- Calls and meetings (only a call that is going on, and its end)
    ...(() {
      final at = DateTime.now();
      CallEvent ev(
        CallState state, {
        String? title,
        String app = '',
        bool video = false,
        DateTime? connectedAt,
        String? appId,
        Uint8List? icon,
      }) => CallEvent(
        id: 'c',
        state: state,
        appName: app,
        title: title,
        isVideo: video,
        connectedAt: connectedAt,
        appId: appId,
        icon: icon,
      );
      // Discord's real icon, as macOS hands it to the app (a 96 px PNG).
      final discord = discordIcon;
      Activity call(CallEvent e, {Duration? length}) =>
          buildCallActivity(e, window: const Duration(seconds: 5), length: length, onAction: (_, _) {});
      CallTask task(CallEvent e) => CallTask(startedAt: DateTime(2026, 1, 1), event: e);
      final meet = ev(
        CallState.inCall,
        title: 'uqt-bdrm-oyh',
        app: 'Google Meet',
        video: true,
        connectedAt: at.subtract(const Duration(minutes: 5, seconds: 12)),
      );
      return [
        Case(
          'calls',
          'joined-voice',
          () => call(
            ev(
              CallState.inCall,
              app: 'Discord',
              appId: 'com.hnc.Discord',
              icon: discord,
              connectedAt: at.subtract(const Duration(minutes: 14, seconds: 28)),
            ),
          ),
          note:
              'A call has started (the app\'s microphone has been open for a moment). The pill shows it for 5 seconds in whichever view it was in, then hands back to the dashboard, which keeps the call on show. A chat app like Discord names no call, only the app.',
        ),
        Case(
          'calls',
          'joined-video-meet',
          () => call(meet),
          note: 'A web call: the service (Google Meet) and the meeting code from the tab, with a camera badge when the camera is on.',
        ),
        Case(
          'calls',
          'joined-meeting-topic',
          () => call(
            ev(
              CallState.inCall,
              title: 'Frontend Standup',
              app: 'Zoom',
              connectedAt: at.subtract(const Duration(minutes: 8, seconds: 12)),
            ),
          ),
          note: 'A meeting app that has a topic in its window title (needs Accessibility) shows it.',
        ),
        Case(
          'calls',
          'joined-unknown',
          () => call(ev(CallState.inCall, connectedAt: at.subtract(const Duration(minutes: 3, seconds: 15)))),
          note: 'Fallback: nothing is known about the call.',
        ),
        Case(
          'calls',
          'long-name',
          () => call(
            ev(
              CallState.inCall,
              title: 'Quarterly Engineering Architecture Review With Everyone',
              app: 'Microsoft Teams',
              connectedAt: at.subtract(const Duration(minutes: 3)),
            ),
          ),
          note: 'Long titles truncate with an ellipsis; the pill never changes size.',
        ),
        Case(
          'calls',
          'ended',
          () => call(
            ev(CallState.ended, title: 'uqt-bdrm-oyh', app: 'Google Meet', video: true),
            length: const Duration(minutes: 5, seconds: 12),
          ),
          note:
              'The call was left: a closing pill with how long it lasted. It stays 2.5 seconds when its own pill had already handed back (0.9 seconds if that pill was still up), then the pill returns to what was underneath.',
        ),
        Case(
          'calls',
          'ended-app-only',
          () => call(
            ev(CallState.ended, app: 'Discord', appId: 'com.hnc.Discord', icon: discord),
            length: const Duration(minutes: 14, seconds: 28),
          ),
        ),
        Case(
          'calls',
          'ongoing-on-the-dashboard',
          () => buildDashboardActivity(_home(tasks: [task(meet)])),
          note:
              'After the 5 seconds the call stays on the dashboard for as long as it lasts: the app\'s mark, the meeting code and Google Meet · Video, Open (which takes you to the call, to the right tab for a web call) at the top right, and the running length in white with a small green live dot at the bottom left. Collapsed, it takes the primary slot as the call\'s title (or the app name when it has none), the dot and the length.',
        ),
        Case(
          'calls',
          'ongoing-with-music',
          () => buildDashboardActivity(_home(tasks: [task(meet), _npTask()])),
          note:
              'The call ranks above music, a timer or a stopwatch; the other task takes the slim row below. The call row keeps the mark, title, service, the dot and length, and Open; collapsed, the dot gives way to the music chip.',
        ),
      ];
    })(),

    // --- Screenshot
    Case(
      'screenshot',
      'arrival',
      () => buildScreenshotActivity(
        ScreenshotSnapshot.shown(name: 'Screenshot 2026-12-14 at 10.25.42', width: 3024, height: 1964, thumbnailPng: shotWide),
        window: ScreenshotTiming.standalone,
      ),
      note: 'A screenshot was just taken. Collapsed: a round thumbnail and the time it was taken (macOS\'s long name is shortened). Expanded (opens when the pointer rests on the pill, no click): the thumbnail keeping its own shape, the name, the pixel size, a hint, and a Show in Finder button. It holds the pill for 30 seconds, then goes (the island deletes its own copy; the original file on disk is never touched), and the pill returns to what was underneath. Pressing and dragging anywhere on it starts a real file drag.',
    ),
    Case(
      'screenshot',
      'over-the-shelf',
      () => buildScreenshotActivity(
        ScreenshotSnapshot.shown(name: 'Screenshot 2026-12-14 at 10.25.42', width: 3024, height: 1964, thumbnailPng: shotWide),
        window: ScreenshotTiming.overShelf,
      ),
      note: 'The same pill when the Shelf is holding something: it covers the Shelf for only 5 seconds, then the Shelf is back. Looks identical; only the time is shorter.',
    ),
    Case(
      'screenshot',
      'dragging-out',
      () => buildScreenshotActivity(
        ScreenshotSnapshot.shown(name: 'Screenshot 2026-12-14 at 10.25.42', width: 3024, height: 1964, thumbnailPng: shotWide, isDragging: true),
        window: ScreenshotTiming.standalone,
      ),
      note: 'A drag-out is in flight (the file is being carried to another app). The time stops while it lasts. Expanded, the size line reads Dragging.... Dropped on another app it is simply done; dropped nowhere it goes back to normal with its full time again.',
    ),
    Case(
      'screenshot',
      'release-to-delete',
      () => buildScreenshotActivity(
        ScreenshotSnapshot.shown(name: 'Screenshot 2026-12-14 at 10.25.42', width: 3024, height: 1964, thumbnailPng: shotWide, isDragging: true, pendingDelete: true),
        window: ScreenshotTiming.standalone,
      ),
      note: 'The dragged screenshot is back over the island: letting go deletes the island\'s copy at once (the original file stays). The pill swaps to a red Release to delete. No time runs.',
    ),
    Case(
      'screenshot',
      'portrait',
      () => buildScreenshotActivity(
        ScreenshotSnapshot.shown(name: 'Screenshot 2026-12-14 at 10.25.42', width: 1200, height: 2400, thumbnailPng: shotTall),
        window: ScreenshotTiming.standalone,
      ),
      note: 'A tall selection: the expanded thumbnail keeps its shape inside an 80 pt tall box.',
    ),
    Case(
      'screenshot',
      'square',
      () => buildScreenshotActivity(
        ScreenshotSnapshot.shown(name: 'Screenshot 2026-12-14 at 10.25.42', width: 800, height: 800, thumbnailPng: shotSquare),
        window: ScreenshotTiming.standalone,
      ),
    ),
    Case(
      'screenshot',
      'custom-name',
      () => buildScreenshotActivity(
        ScreenshotSnapshot.shown(name: 'checkout-page-bug-before-the-fix-final-v2', width: 1920, height: 1080, thumbnailPng: shotWide),
        window: ScreenshotTiming.standalone,
      ),
      note: 'A file name that is not macOS\'s own is kept whole and truncated with an ellipsis when it is long.',
    ),
    Case(
      'screenshot',
      'no-thumbnail',
      () => buildScreenshotActivity(
        const ScreenshotSnapshot.shown(name: 'Screenshot 2026-12-14 at 10.25.42', width: 3024, height: 1964),
        window: ScreenshotTiming.standalone,
      ),
      note: 'Fallback if the picture could not be read: a plain image glyph in the thumbnail slot.',
    ),

    // --- Shelf
    Case(
      'shelf',
      'file',
      () => buildShelfActivity(
        shelf(thumb: pdfIcon, kindDescription: 'PDF Document'),
        onExitAnimationComplete: () {},
      ),
      note: 'A file is being held on the Shelf. Collapsed: the file\'s real Finder icon plus its name (cut off with "..." if too long). Expanded (opens when the cursor hovers over the pill): large icon on the left; to its right three lines, most to least important: the name in bold, a muted "file type · size" line (type is Finder\'s own wording, e.g. "PDF Document"), and a small hint "Drag to copy or open". A small outlined "Drag out" chip sits in the bottom-right corner.',
    ),
    Case(
      'shelf',
      'folder',
      () => buildShelfActivity(
        shelf(
          kind: ShelfItemKind.folder,
          name: 'Project Assets',
          thumb: folderIcon,
          size: 48234496,
          kindDescription: 'Folder',
          itemCount: 14,
        ),
        onExitAnimationComplete: () {},
      ),
      note: 'A folder is being held. Same layout as a file: Finder folder icon and name when collapsed; large icon, bold name, "Folder · total size" and the same hint when expanded. The bottom-right chip shows how many items are directly inside the folder ("14 items") instead of "Drag out".',
    ),
    Case(
      'shelf',
      'text',
      () => buildShelfActivity(
        shelf(
          kind: ShelfItemKind.text,
          name: 'Meeting notes: ship the downloads pill on Friday',
          size: null,
          wordCount: 248,
        ),
        onExitAnimationComplete: () {},
      ),
      note: 'Selected text that was dragged onto the pill. Text has no file icon, so a generic document glyph is used. The text itself is the title (cut off with "..." when long); the muted line reads "Text Snippet · 248 words"; the hint says "Drag to paste in any editor"; the bottom-right chip just says "Text".',
    ),
    Case(
      'shelf',
      'copying',
      () => buildShelfActivity(
        const ShelfSnapshot.copying('Quarterly-Report.pdf', copiedBytes: 1258291, totalBytes: 2516582),
        onExitAnimationComplete: () {},
      ),
      note: 'Shown only while a dropped item is being copied (for example from another disk), before it is ready to hold. Collapsed: a small progress ring plus "Copying <name>...". Expanded: a larger ring on the left; on the right the title, a muted "Copying to Shelf · 1.2 MB of 2.4 MB" line and a thin progress bar. Ring and bar fill as bytes are copied (shown here half done). Nothing can be dragged out yet.',
    ),
    Case(
      'shelf',
      'release-to-delete',
      () => buildShelfActivity(
        shelf(thumb: pdfIcon, kindDescription: 'PDF Document', pendingDelete: true, dragging: true),
        onExitAnimationComplete: () {},
      ),
      note: 'Appears while the user drags the held item back and hovers it over the pill itself. The whole pill takes on a faint red wash and red edge. Collapsed: a red bin icon + "Release to delete". Expanded: a large red bin on the left; the title "Release to delete" with the explanation "Drop item here to remove from Shelf" under it; and a warning mark on the right. Letting go deletes the item.',
    ),
    Case(
      'shelf',
      'being-dragged-out',
      () => buildShelfActivity(
        shelf(thumb: pdfIcon, kindDescription: 'PDF Document', dragging: true),
        onExitAnimationComplete: () {},
      ),
      note: 'The user has grabbed the held item and is dragging it out toward Finder or another app. The pill gets a dashed outline and fades/shrinks slightly (shown dimmed here). Expanded: same layout as a held file, but the hint line becomes "Dragging out..." and the corner chip disappears. When the drop lands the pill empties with a short green checkmark flash.',
    ),

    // --- Downloads
  ];
}

class Pill extends StatelessWidget {
  const Pill({super.key, required this.activity, required this.expanded, this.dots = false});
  final Activity activity;
  final bool expanded;
  final bool dots;

  @override
  Widget build(BuildContext context) {
    final size = expanded ? expandedSize : collapsedSize;
    final radius = [24.0, size.width / 2, size.height / 2].reduce((a, b) => a < b ? a : b);
    final surface = activity.surface;
    final tint =
        (expanded ? surface?.expandedBackground : null) ??
        surface?.background ??
        (activity.priority == ActivityPriority.ringingEvent ? const Color(0xFF150A0A) : Colors.black);
    final state = expanded ? LifecycleState.expanded : LifecycleState.collapsed;
    final content = expanded ? activity.expandedBuilder(context, state) : activity.collapsedBuilder(context, state);
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: Container(
        width: size.width,
        height: size.height,
        color: tint,
        alignment: Alignment.topCenter,
        child: Stack(
          fit: StackFit.expand,
          children: [
            OverflowBox(
              alignment: Alignment.topCenter,
              minWidth: 0,
              minHeight: 0,
              maxWidth: size.width,
              maxHeight: size.height,
              child: SizedBox(width: size.width, height: size.height, child: content),
            ),
            if (surface != null && (expanded ? surface.edgeExpanded : surface.edgeCollapsed) > 0)
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(radius),
                    border: Border.all(
                      color: surface.edge.withValues(alpha: expanded ? surface.edgeExpanded : surface.edgeCollapsed),
                      width: 1.5,
                    ),
                  ),
                ),
              )
            else if (activity.priority == ActivityPriority.ringingEvent)
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(radius),
                    border: Border.all(
                      color: const Color(0xFFFF453A).withValues(alpha: expanded ? 0.28 : 0.6),
                      width: 1.5,
                    ),
                  ),
                ),
              ),
            if (dots) ..._dots(expanded),
          ],
        ),
      ),
    );
  }

  List<Widget> _dots(bool expanded) {
    const colors = [Color(0xFFFF9F0A), Color(0xFF32D74B), Color(0xFFBF5AF2)];
    const labels = ['Microphone in use.', 'Camera in use.', 'Screen Recording.'];
    return [
      for (var i = 0; i < 3; i++)
        PrivacyIndicatorDot(
          transition: const AlwaysStoppedAnimation(1.0),
          color: colors[i],
          label: labels[i],
          rightOffset: 12.0 * (i + 1),
          compactRightOffset: 13.0 + i * 6.0,
          compactTopInset: 4.0,
          compactT: expanded ? 1.0 : 0.0,
        ),
    ];
  }
}

class GalleryApp extends StatefulWidget {
  const GalleryApp({super.key});
  @override
  State<GalleryApp> createState() => _GalleryAppState();
}

class _GalleryAppState extends State<GalleryApp> {
  List<Case> _cases = const [];
  String _group = '';
  final _sheetKey = GlobalKey();
  final Map<String, GlobalKey> _pillKeys = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _run());
  }

  GlobalKey _key(String id) => _pillKeys.putIfAbsent(id, GlobalKey.new);

  Future<void> _save(GlobalKey key, String path, double ratio) async {
    final boundary = key.currentContext!.findRenderObject() as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: ratio);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    final file = File(path)..createSync(recursive: true);
    file.writeAsBytesSync(data!.buffer.asUint8List());
  }

  Future<void> _run() async {
    final out = Platform.environment['PILL_OUT']!;
    artwork = await makeArtwork();
    discordIcon = (await rootBundle.load('assets/discord_icon.png')).buffer.asUint8List();
    shotWide = await makeShot(480, 312);
    shotTall = await makeShot(240, 480, a: const Color(0xFF0F766E), b: const Color(0xFF86EFAC));
    shotSquare = await makeShot(400, 400, a: const Color(0xFFB45309), b: const Color(0xFFFDE68A));
    pdfIcon = await channelIcon('fileIcon', 'pdf');
    folderIcon = await channelIcon('folderIcon');
    final all = buildCases();
    final only = Platform.environment['PILL_GROUPS']?.split(',');
    final groups = <String>{
      for (final c in all)
        if (only == null || only.contains(c.group)) c.group,
    };
    for (final group in groups) {
      setState(() {
        _group = group;
        _cases = all.where((c) => c.group == group).toList();
      });
      await Future<void>.delayed(const Duration(milliseconds: 2200));
      await WidgetsBinding.instance.endOfFrame;
      for (final c in _cases) {
        for (final expanded in [false, true]) {
          if (expanded && !c.build().expandable) continue;
          final id = '${c.group}/${c.name}/$expanded';
          await _save(_key(id), '$out/$group/${c.name}-${expanded ? 'expanded' : 'collapsed'}.png', 3);
        }
      }
      await _save(_sheetKey, '$out/_overview-$group.png', 2);
      stdout.writeln('saved $group (${_cases.length})');
    }
    stdout.writeln('ALL-DONE');
    exit(0);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(),
      home: Scaffold(
        backgroundColor: const Color(0xFF2C2C2E),
        body: OverflowBox(
          alignment: Alignment.topLeft,
          minWidth: 0,
          minHeight: 0,
          maxWidth: 1000,
          maxHeight: double.infinity,
          child: RepaintBoundary(
            key: _sheetKey,
            child: Container(
              width: 1000,
              color: const Color(0xFF2C2C2E),
              padding: const EdgeInsets.all(28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _group.toUpperCase(),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      decoration: TextDecoration.none,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _group == 'privacy'
                        ? 'collapsed 253×41   ·   no expanded view'
                        : 'collapsed 253×41   ·   expanded 360×136',
                    style: TextStyle(color: Colors.white54, fontSize: 13, decoration: TextDecoration.none),
                  ),
                  if (_intros[_group] != null) ...[
                    const SizedBox(height: 16),
                    Container(
                      width: 900,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: const Color(0xFF3A3A3C),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        _intros[_group]!,
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 13,
                          height: 1.4,
                          decoration: TextDecoration.none,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 20),
                  for (final c in _cases)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 22),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              SizedBox(
                                width: 190,
                                child: Text(
                                  c.name,
                                  style: const TextStyle(
                                    color: Colors.white70,
                                    fontSize: 13,
                                    decoration: TextDecoration.none,
                                  ),
                                ),
                              ),
                              RepaintBoundary(
                                key: _key('${c.group}/${c.name}/false'),
                                child: Pill(activity: c.build(), expanded: false, dots: c.dots),
                              ),
                              if (c.build().expandable) ...[
                                const SizedBox(width: 28),
                                RepaintBoundary(
                                  key: _key('${c.group}/${c.name}/true'),
                                  child: Pill(activity: c.build(), expanded: true, dots: c.dots),
                                ),
                              ],
                            ],
                          ),
                          if (c.note != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 8, left: 190),
                              child: SizedBox(
                                width: 640,
                                child: Text(
                                  c.note!,
                                  style: const TextStyle(
                                    color: Colors.white60,
                                    fontSize: 12,
                                    height: 1.4,
                                    decoration: TextDecoration.none,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

const _intros = <String, String>{
  'now-playing': 'NOW PLAYING (expanded 360x136): the card shown while music plays. Artwork at (16,14) 56 pt, title (clicking it opens the music app; hovering underlines it) and artist, live bars at the top right, a progress track flanked by elapsed and total time, previous / play-pause / next centred, and the output button at the bottom right. Pressing the output button takes the card over with the Audio Output picker (a row per output with a check on the one in use, a spinner while connecting, a failure banner with Retry); it is not drawn here because it is a state of the card, not a separate pill.',
  'screenshot': 'SCREENSHOT PILL: after a screenshot the island shows it so it can be dragged straight into another app. Priority: above everything except a call and a ringing alarm/timer. It holds the pill for 30 seconds, or 5 seconds when the Shelf is holding something (then the Shelf is back); when its time is up the island deletes its own copy and hands back to whatever was underneath. The user can: drag it out (press and drag anywhere on the pill, in either view), drop it back on the island to delete the island copy, press Show in Finder (expanded view), or just point at it to open the expanded view. While the pointer rests on it the time does not run; during a drag it does not run either. The macOS purple screen-capture banner is not shown for a screenshot (only the small corner dot). NOT BUILT YET, wanted: a whitish/grey bar along the pill\'s border that shrinks with the remaining time; when it is gone the screenshot is dismissed. Today the pill has no countdown cue except the short bottom hairline that every brief pill shows in its last 2 seconds.',
  'calls': 'CALLS AND MEETINGS: only a call that is going on, and its end. A call is going on when an app\'s microphone has been open for a moment (Discord, FaceTime, Zoom, Teams, Slack...) or, for a browser, when a tab says it is a call (Google Meet, WhatsApp Web...). It shows as a pill for 5 seconds in whichever view the pill was in (collapsed 253x41 or expanded 360x136), then lives on the dashboard as a tile for as long as it lasts, and when it is left a Call ended pill shows how long it lasted. Incoming and outgoing rings, waiting rooms, missed and declined calls are not detected. Open is the only button.',
  'dashboard': 'THE DASHBOARD (resting state): the pill people see most of the time when nothing else is happening. Collapsed (253x41): the 24-hour clock on the left; Wi-Fi, Bluetooth device battery and Mac battery on the right. Expanded (360x136, 6px margin, pure-black shell): a 4-card grid - weather (temperature, condition, feels-like and place, humidity / UV / wind), battery with the next alarm (a Mac with no battery shows a dedicated alarm card), Wi-Fi network, and Bluetooth devices. Cards that touch a pill corner follow its 18px curve; all other corners are 10px. Edge states: charging, low (<=20%) and critical (<=15%) battery, no Wi-Fi, no Bluetooth device, different weather. Shelf drops, ringing timers/alarms and brief alerts take over the pill temporarily.',
  'tasks': 'THE DASHBOARD WITH ONGOING TASKS: music, downloads/copies, timers and a stopwatch can run at the same time. Music is ambient (a small circular-artwork chip next to the normal stats, or a slim row under a compact stats grid when expanded, tinted with the artwork colour). A download, timer or stopwatch is a TASK: collapsed, the most important task takes the left of the pill with up to two chips and a +N count; expanded (still 360x136), the stats shrink to a read-only strip (weather, Wi-Fi, battery, time) above the task cards - one task fills the card (98px), two stack (52px + 40px), three or more keep two in view with a 64x40 pager. Order: a timer with 60s or less, then transfers, then a longer timer or stopwatch, then music. A finished download holds for 5 seconds (a hairline counts it down) with a Show in Finder button.',
  'shelf': 'ABOUT: Islandia is a macOS app that turns the top-centre of the screen (the notch area) into a Dynamic-Island-style black pill that is always on top of the menu bar. It is 253x41 collapsed; clicking (or, for the Shelf, hovering) expands it to a 360x136 card.\n\nTHE SHELF: a temporary holding spot. The user drags a file, folder or piece of selected text onto the pill and it stays there until they take it back out. It holds exactly ONE item at a time (a new drop replaces the old one). It is the highest-priority pill in the app: nothing else (music, timers, weather, alerts) can cover it until the item is dragged out or deleted. Interactions: hover = expand to the detail card; press-and-drag on the item (collapsed or expanded) = drag it out to any app or folder; drag it back onto the pill and release = delete it. The pill itself is always black.',
};

void main() => runApp(const GalleryApp());

DashboardData _home({List<DashboardTask> tasks = const []}) => DashboardData(
  battery: const BatterySnapshot(percentage: 0.84, isCharging: false, isCharged: false, isOnACPower: false),
  weather: const WeatherSnapshot(
    temperatureCelsius: 21,
    apparentTemperatureCelsius: 19,
    humidityPercent: 58,
    weatherCode: 0,
    isSevere: false,
    isDay: true,
    uvIndex: 4,
    windSpeedKmh: 7,
    windDirectionDegrees: 225,
    placeName: 'Preet Vihar',
  ),
  wifi: const DashboardWiFi(name: 'Airtel_geri_42', connected: true),
  bluetooth: const [
    BluetoothDeviceBattery(name: 'MX Master 3', batteryPercent: 62),
    BluetoothDeviceBattery(name: 'WH-CH520', batteryPercent: 85),
  ],
  nextAlarm: const ClockAlarm(id: 'a', title: 'Wake', hour: 7, minute: 30, enabled: true),
  tasks: tasks,
);
DashboardData _homeWith(WeatherSnapshot w) => DashboardData(
  battery: const BatterySnapshot(percentage: 0.84, isCharging: false, isCharged: false, isOnACPower: false),
  weather: w,
  wifi: const DashboardWiFi(name: 'Airtel_geri_42', connected: true),
  bluetooth: const [
    BluetoothDeviceBattery(name: 'MX Master 3', batteryPercent: 62),
    BluetoothDeviceBattery(name: 'WH-CH520', batteryPercent: 85),
  ],
  nextAlarm: const ClockAlarm(id: 'a', title: 'Wake', hour: 7, minute: 30, enabled: true),
);
NowPlayingTask _npTask({bool playing = true, String title = 'Blinding Lights', String? artist = 'The Weeknd'}) =>
    NowPlayingTask(
      startedAt: DateTime(2026),
      snapshot: NowPlayingSnapshot(
        bundleIdentifier: 'com.spotify.client',
        title: title,
        artist: artist,
        isPlaying: playing,
        elapsedSeconds: 84,
        durationSeconds: 200,
      ),
    );
DownloadTask _dlTask(
  String name,
  double f, {
  bool paused = false,
  bool indeterminate = false,
  TransferOperation op = TransferOperation.downloading,
  int minute = 0,
}) => DownloadTask(
  startedAt: DateTime(2026, 1, 1, 1, minute),
  transfer: DownloadTransfer(
    id: name,
    name: name,
    operation: op,
    fraction: f,
    isIndeterminate: indeterminate,
    completedUnits: indeterminate ? null : (142 * 1024 * 1024 * f / 0.64).round(),
    totalUnits: indeterminate ? null : 220 * 1024 * 1024,
    isPausable: true,
    isPaused: paused,
    isCancellable: true,
  ),
);
TimerTask _timerTask(String title, int secs, {bool paused = false, String? id}) => TimerTask(
  startedAt: DateTime(2026, 1, 1, 2),
  paused: paused,
  timer: ClockRunningTimer(
    id: id ?? 't',
    remaining: Duration(seconds: secs),
    title: title,
    duration: const Duration(minutes: 5),
  ),
);
StopwatchTask _swTask() => StopwatchTask(
  startedAt: DateTime(2026, 1, 1, 0, 30),
  stopwatch: const ClockRunningStopwatch(
    id: 's',
    elapsed: Duration(seconds: 83),
    laps: [Duration(seconds: 20), Duration(seconds: 41)],
  ),
);

NowPlayingTask _npWith(NowPlayingSnapshot snapshot) => NowPlayingTask(startedAt: DateTime(2026), snapshot: snapshot);
DownloadDoneTask _doneTask(TransferOperation op, String name) => DownloadDoneTask(
  startedAt: DateTime.now(),
  key: name,
  name: name,
  operation: op,
  path: '/tmp/$name',
  sizeBytes: 220 * 1024 * 1024,
  kindDescription: 'ZIP Archive',
);
