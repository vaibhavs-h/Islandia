import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:islandia/engine/activity.dart';
import 'package:islandia/providers/audio_route_provider.dart';
import 'package:islandia/providers/battery_provider.dart';
import 'package:islandia/providers/now_playing_activity.dart';
import 'package:islandia/providers/screenshot_activity.dart';
import 'package:islandia/providers/screenshot_provider.dart';
import 'package:islandia/providers/bluetooth_battery_activity.dart';
import 'package:islandia/providers/bluetooth_battery_provider.dart';
import 'package:islandia/providers/call_activity.dart';
import 'package:islandia/providers/call_provider.dart';
import 'package:islandia/providers/clock_awareness_provider.dart';
import 'package:islandia/providers/dashboard_activity.dart';
import 'package:islandia/providers/dashboard_deck.dart';
import 'package:islandia/providers/dashboard_tasks.dart';
import 'package:islandia/providers/download_provider.dart';
import 'package:islandia/providers/microphone_activity_activity.dart';
import 'package:islandia/providers/now_playing_provider.dart';
import 'package:islandia/providers/shelf_activity.dart';
import 'package:islandia/providers/shelf_provider.dart';
import 'package:islandia/providers/weather_provider.dart';
import 'package:islandia/providers/wifi_connection_activity.dart';
import 'package:islandia/shell/motion.dart';
import 'package:islandia/shell/motion_widgets.dart';

// Animations run at 1/_dilation speed while frames are captured, so every frame
// is rendered and saved without dropping any. The clips are then 30 fps video.
const double _dilation = 40;
const Size _collapsed = Size(253, 41);
const Size _expanded = Size(360, 136);
const double _stageW = 1920, _stageH = 1080;

/// Where the top of the pill sits in the frame (the black above is the bezel).
const double _pillTop = 250;
final double _fps = double.tryParse(Platform.environment['TEASER_FPS'] ?? '') ?? 30;

late Uint8List artwork;
late Uint8List pdfIcon;
late Uint8List shotWide;

Future<Uint8List> _makeArtwork() async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  const size = 300.0;
  canvas.drawRect(
    const Rect.fromLTWH(0, 0, size, size),
    Paint()
      ..shader = ui.Gradient.linear(
        Offset.zero,
        const Offset(size, size),
        [const Color(0xFF3A1C71), const Color(0xFFD76D77), const Color(0xFFFFAF7B)],
        [0.0, 0.5, 1.0],
      ),
  );
  canvas.drawCircle(const Offset(150, 150), 70, Paint()..color = const Color(0x55FFFFFF));
  final image = await recorder.endRecording().toImage(size.toInt(), size.toInt());
  return (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
}

Future<Uint8List> _channelIcon(String method, [String? arg]) async {
  const channel = MethodChannel('islandia/downloads/control');
  return (await channel.invokeMethod<Uint8List>(method, arg))!;
}

// ── Data ──────────────────────────────────────────────────────────────────────
const _weather = WeatherSnapshot(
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
);

DashboardData home({
  List<DashboardTask> tasks = const [],
  double battery = 0.84,
  bool charging = false,
}) => DashboardData(
  battery: BatterySnapshot(percentage: battery, isCharging: charging, isCharged: false, isOnACPower: charging),
  weather: _weather,
  wifi: const DashboardWiFi(name: 'Airtel_geri_42', connected: true),
  bluetooth: const [
    BluetoothDeviceBattery(name: 'MX Master 3', batteryPercent: 62),
    BluetoothDeviceBattery(name: 'WH-CH520', batteryPercent: 85),
  ],
  nextAlarm: const ClockAlarm(id: 'a', title: 'Wake', hour: 7, minute: 30, enabled: true),
  tasks: tasks,
);

NowPlayingTask npTask(double elapsed) => NowPlayingTask(
  startedAt: DateTime(2026, 1, 1, 0, 0),
  snapshot: NowPlayingSnapshot(
    bundleIdentifier: 'com.spotify.client',
    title: 'Baarishein',
    artist: 'Anuv Jain',
    isPlaying: true,
    elapsedSeconds: elapsed,
    durationSeconds: 207,
    timestamp: DateTime.now(),
    artworkBytes: artwork,
  ),
);

TimerTask timerTask(int secs) => TimerTask(
  startedAt: DateTime(2026, 1, 1, 2),
  timer: ClockRunningTimer(
    id: 't',
    remaining: Duration(seconds: secs),
    title: 'Pasta',
    duration: const Duration(minutes: 3),
  ),
);

DownloadTask dlTask(double f) => DownloadTask(
  startedAt: DateTime(2026, 1, 1, 1),
  transfer: DownloadTransfer(
    id: 'z',
    name: 'Holiday-Photos.zip',
    operation: TransferOperation.downloading,
    fraction: f,
    isIndeterminate: false,
    completedUnits: (220 * 1024 * 1024 * f).round(),
    totalUnits: 220 * 1024 * 1024,
    isPausable: true,
    isCancellable: true,
  ),
);

DownloadDoneTask doneTask() => DownloadDoneTask(
  startedAt: DateTime(2026, 1, 1, 1),
  key: 'done',
  name: 'Holiday-Photos.zip',
  operation: TransferOperation.downloading,
  path: '/tmp/Holiday-Photos.zip',
  sizeBytes: 220 * 1024 * 1024,
  kindDescription: 'ZIP Archive',
);

Activity dash(DashboardData d) => buildDashboardActivity(d);

// ── The pill, rendered like the shell does ────────────────────────────────────
enum _Swap { plain, cover, uncover }

class IslandStage extends StatefulWidget {
  const IslandStage({super.key});
  @override
  State<IslandStage> createState() => IslandStageState();
}

class IslandStageState extends State<IslandStage> with TickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: IslandMotion.expansionDuration,
    reverseDuration: IslandMotion.collapseDuration + IslandMotion.collapseLeadIn,
  );
  Activity? _activity;
  ActivityPriority? _lastPriority;
  _Swap _swap = _Swap.plain;
  int _gen = 0;

  /// 0 → the pill is just the notch; 1 → the full collapsed pill.
  double intro = 1;

  void show(Activity a) {
    setState(() {
      if (_activity != null && a.id != _activity!.id) {
        final b = _lastPriority!;
        _swap = a.priority.index < b.index
            ? _Swap.cover
            : a.priority.index > b.index
            ? _Swap.uncover
            : _Swap.plain;
        _gen++;
      }
      _activity = a;
      _lastPriority = a.priority;
    });
  }

  void setIntro(double v) => setState(() => intro = v);
  void expand() => _c.forward();
  void expandNow() => _c.value = 1.0;
  void collapse() => _c.reverse();
  bool get isExpanded => _c.status == AnimationStatus.forward || _c.status == AnimationStatus.completed;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  double _progress() {
    final t = _c.value;
    if (_c.status == AnimationStatus.reverse) {
      final e = (1 - t) * (IslandMotion.collapseDuration + IslandMotion.collapseLeadIn).inMilliseconds;
      final s = ((e - IslandMotion.collapseLeadIn.inMilliseconds) / IslandMotion.collapseDuration.inMilliseconds)
          .clamp(0.0, 1.0);
      return 1 - IslandMotion.collapseCurve.transform(s);
    }
    return IslandMotion.expansionCurve.transform(t);
  }

  Widget _overlay(Widget child, Size size) => OverflowBox(
    alignment: Alignment.topCenter,
    minWidth: 0,
    minHeight: 0,
    maxWidth: size.width,
    maxHeight: size.height,
    child: SizedBox(width: size.width, height: size.height, child: child),
  );

  Widget _swapBuilder(Widget child, Animation<double> animation) {
    final kind = _swap;
    return AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (context, child) {
        final outgoing = animation.status == AnimationStatus.reverse;
        if (kind == _Swap.plain) {
          final p = outgoing ? (1 - animation.value) : animation.value;
          return Opacity(opacity: outgoing ? (1 - Curves.easeIn.transform((p / 0.4).clamp(0, 1))) : Curves.easeOut.transform(((p - 0.4) / 0.6).clamp(0, 1)), child: child);
        }
        if (outgoing) {
          final t = Curves.easeIn.transform(((1.0 - animation.value) / 0.40).clamp(0.0, 1.0));
          return Opacity(
            opacity: 1 - t,
            child: Transform.translate(
              offset: Offset(0, kind == _Swap.cover ? 3.0 * t : -7.0 * t),
              child: Transform.scale(scale: kind == _Swap.cover ? 1 - 0.07 * t : 1 - 0.04 * t, child: child),
            ),
          );
        }
        final t = ((animation.value - 0.28) / 0.72).clamp(0.0, 1.0);
        final move = Curves.easeOutCubic.transform(t);
        final fade = Curves.easeOut.transform((t / 0.6).clamp(0.0, 1.0));
        return Opacity(
          opacity: fade,
          child: Transform.translate(
            offset: Offset(0, kind == _Swap.cover ? -9.0 * (1 - move) : 4.0 * (1 - move)),
            child: Transform.scale(scale: kind == _Swap.cover ? 0.96 + 0.04 * move : 0.93 + 0.07 * move, child: child),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final a = _activity;
    if (a == null) return const SizedBox.shrink();
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final p = _progress();
        var size = Size.lerp(_collapsed, _expanded, p)!;
        if (intro < 1) {
          // Grows out of the notch: starts as a slim tab, ends as the full pill.
          size = Size.lerp(const Size(185, 32), size, Curves.easeOutCubic.transform(intro))!;
        }
        final radius = math.min(24.0, math.min(size.width, size.height) / 2);
        final fades = IslandMotion.expansionFades(_c.value, _c.status);
        final contentSize = _expanded;
        return ClipRRect(
          // The pill hangs from the notch: flat where it joins the bezel, rounded below.
          borderRadius: BorderRadius.vertical(bottom: Radius.circular(radius)),
          child: Container(
            width: size.width,
            height: size.height,
            color: Colors.black,
            alignment: Alignment.topCenter,
            child: Opacity(
              opacity: intro.clamp(0.0, 1.0) < 1 ? Curves.easeIn.transform(((intro - 0.35) / 0.65).clamp(0.0, 1.0)) : 1.0,
              child: IslandExpansion(
                animation: _c,
                child: Stack(
                  alignment: Alignment.topCenter,
                  children: [
                    if (a.morphBuilder != null)
                      AnimatedSwitcher(
                        duration: IslandMotion.activitySwapDuration,
                        transitionBuilder: _swapBuilder,
                        child: KeyedSubtree(
                          key: ValueKey('${a.id}#$_gen'),
                          child: _overlay(a.morphBuilder!(context, p), _expanded),
                        ),
                      ),
                    if (a.morphBuilder == null && fades.collapsedOpacity > 0)
                      Transform.translate(
                        offset: Offset(0, fades.collapsedDy),
                        child: Opacity(
                          opacity: fades.collapsedOpacity.clamp(0.0, 1.0),
                          child: AnimatedSwitcher(
                            duration: IslandMotion.activitySwapDuration,
                            transitionBuilder: _swapBuilder,
                            child: KeyedSubtree(
                              key: ValueKey('${a.id}#$_gen'),
                              child: _overlay(a.collapsedBuilder(context, LifecycleState.collapsed), _collapsed),
                            ),
                          ),
                        ),
                      ),
                    if (a.morphBuilder == null && fades.expandedOpacity > 0 && a.expandable)
                      Transform.translate(
                        offset: Offset(0, fades.expandedDy),
                        child: Opacity(
                          opacity: fades.expandedOpacity.clamp(0.0, 1.0),
                          child: AnimatedSwitcher(
                            duration: IslandMotion.activitySwapDuration,
                            transitionBuilder: _swapBuilder,
                            child: KeyedSubtree(
                              key: ValueKey('${a.id}#$_gen'),
                              child: _overlay(a.expandedBuilder(context, LifecycleState.expanded), contentSize),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

// ── Scenes ────────────────────────────────────────────────────────────────────
class Camera {
  double zoom = 4.4;
  double dx = 0;
  double dy = 0;
  double fadeToBlack = 0;
  double notchGlow = 0;
}

class Ctx {
  Ctx(this.stage, this.cam, this.overlay);
  final IslandStageState Function() stage;
  final Camera cam;
  final ValueNotifier<Widget?> overlay;
  final List<_Event> _events = [];
  void at(double t, VoidCallback fn) => _events.add(_Event(t, fn));
  void run(double t) {
    for (final e in _events) {
      if (!e.done && t >= e.t) {
        e.done = true;
        e.fn();
      }
    }
  }
}

class _Event {
  _Event(this.t, this.fn);
  final double t;
  final VoidCallback fn;
  bool done = false;
}

double ease(double t, double a, double b, double from, double to, [Curve c = Curves.easeInOutCubic]) =>
    from + (to - from) * c.transform(((t - a) / (b - a)).clamp(0.0, 1.0));

typedef FrameFn = void Function(double t);

class Scene {
  Scene(this.duration, this.setup);
  final double duration;
  final FrameFn Function(Ctx c) setup;
}

const _zoomCollapsed = 4.4;
const _zoomExpanded = 3.5;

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


final Map<String, Scene> scenes = {
  // 1 — the notch lights up and grows into the pill.
  'clip1': Scene(8, (c) {
    c.cam.zoom = 3.2;
    c.stage().show(dash(home()));
    c.stage().setIntro(0);
    return (t) {
      c.cam.zoom = ease(t, 0, 8, 3.2, _zoomCollapsed);
      c.cam.notchGlow = ease(t, 0.4, 1.6, 0, 1) * (1 - ease(t, 2.6, 4.0, 0, 1));
      c.stage().setIntro(ease(t, 1.6, 3.4, 0, 1, Curves.easeOutCubic));
    };
  }),
  // 2 — the pill grows downward into the dashboard.
  'clip2': Scene(8, (c) {
    c.stage().show(dash(home()));
    c.at(1.2, () => c.stage().expand());
    return (t) {
      c.cam.zoom = ease(t, 1.0, 5.0, _zoomCollapsed, _zoomExpanded);
    };
  }),
  // 3 — music arrives inside the same shell.
  'clip3': Scene(8, (c) {
    c.cam.zoom = _zoomExpanded;
    c.stage().show(dash(home()));
    c.stage().expandNow();
    return (t) {
      final playing = t >= 1.4;
      c.stage().show(dash(home(tasks: playing ? [npTask(22 + t)] : const [])));
      c.cam.dx = ease(t, 2.0, 7.4, 0, -60);
    };
  }),
  // 4 — a timer and a download join, the queue pages.
  'clip4': Scene(8, (c) {
    c.cam.zoom = _zoomExpanded;
    c.cam.dx = -60;
    c.stage().show(dash(home(tasks: [npTask(30)])));
    c.stage().expandNow();
    c.at(4.6, () => _tapType(QueueSwitcher));
    c.at(6.4, () => _tapType(QueueSwitcher));
    return (t) {
      final tasks = <DashboardTask>[npTask(30 + t)];
      if (t >= 1.2) tasks.add(timerTask((75 - (t - 1.2) * 4.5).round().clamp(5, 99)));
      if (t >= 2.6) tasks.add(dlTask(((t - 2.6) * 0.1).clamp(0.05, 0.72)));
      c.stage().show(dash(home(tasks: tasks)));
      c.cam.dx = ease(t, 1.0, 7.0, -60, 0);
    };
  }),
  // 5 — the Shelf: drop a file, take it back out.
  'clip5': Scene(8, (c) {
    c.cam.zoom = _zoomExpanded;
    c.stage().show(dash(home(tasks: [npTask(38), timerTask(44), dlTask(0.54)])));
    c.stage().expandNow();
    c.at(0.4, () => c.stage().collapse());
    c.at(1.9, () {
      c.stage().show(buildShelfActivity(
        const ShelfSnapshot.holding(
          kind: ShelfItemKind.file,
          displayName: 'Quarterly-Report.pdf',
          sizeBytes: 2516582,
          kindDescription: 'PDF Document',
        ).withThumbnail(pdfIcon),
        onExitAnimationComplete: () {},
      ));
    });
    c.at(3.6, () => c.stage().expand());
    c.at(5.4, () {
      c.stage().show(buildShelfActivity(
        const ShelfSnapshot.holding(
          kind: ShelfItemKind.file,
          displayName: 'Quarterly-Report.pdf',
          sizeBytes: 2516582,
          kindDescription: 'PDF Document',
          isDragging: true,
        ).withThumbnail(pdfIcon),
        onExitAnimationComplete: () {},
      ));
    });
    c.at(6.3, () {
      c.stage().show(dash(home(tasks: [npTask(60)])));
    });
    c.at(6.6, () => c.stage().collapse());
    return (t) {
      c.cam.zoom = t < 0.4
          ? _zoomExpanded
          : ease(t, 0.4, 1.6, _zoomExpanded, _zoomCollapsed) +
                (t > 3.6 ? ease(t, 3.6, 4.8, 0, _zoomExpanded - _zoomCollapsed) : 0) -
                (t > 6.6 ? ease(t, 6.6, 7.6, 0, _zoomExpanded - _zoomCollapsed) : 0);
      c.cam.dx = 0;
      // A file icon flies into the notch while the pill is collapsed.
      if (t > 0.9 && t < 2.3) {
        final p = Curves.easeInOutCubic.transform(((t - 0.9) / 1.2).clamp(0.0, 1.0));
        final pos = Offset.lerp(const Offset(1500, 760), const Offset(960, _pillTop + 70), p)!;
        c.overlay.value = Positioned(
          left: pos.dx - 40 * (1 - 0.6 * p),
          top: pos.dy - 40 * (1 - 0.6 * p),
          child: Opacity(
            opacity: (1 - ((t - 1.9) / 0.4).clamp(0.0, 1.0)),
            child: Image.memory(pdfIcon, width: 80 * (1 - 0.6 * p), height: 80 * (1 - 0.6 * p)),
          ),
        );
      } else {
        c.overlay.value = null;
      }
    };
  }),
  // 6 — three quiet alerts on the collapsed pill.
  'clip6': Scene(8, (c) {
    c.cam.zoom = _zoomCollapsed;
    c.stage().show(dash(home(tasks: [npTask(64)])));
    c.at(1.0, () => c.stage().show(buildWiFiConnectionActivity(networkName: 'Airtel_geri_42', connected: true)));
    c.at(2.8, () => c.stage().show(dash(home(tasks: [npTask(64)]))));
    c.at(3.4, () => c.stage().show(buildBluetoothConnectionActivity(
          deviceName: 'Beats',
          connected: true,
          batteryPercent: 78,
        )));
    c.at(5.2, () => c.stage().show(dash(home(tasks: [npTask(64)]))));
    c.at(5.8, () => c.stage().show(buildMicrophoneActivity()));
    c.at(7.2, () => c.stage().show(dash(home(tasks: [npTask(64)]))));
    return (t) {
      c.cam.zoom = _zoomCollapsed + ease(t, 0, 8, 0, -0.35);
      c.cam.dx = ease(t, 0, 8, 0, -25);
    };
  }),
  // 7 — a finished download, then a charging battery.
  'clip7': Scene(8, (c) {
    c.cam.zoom = _zoomCollapsed - 0.35;
    c.cam.dx = -25;
    c.stage().show(dash(home(tasks: [npTask(66)])));
    c.at(0.9, () => c.stage().expand());
    c.at(1.2, () => c.stage().show(dash(home(tasks: [dlTask(0.9)]))));
    c.at(2.6, () => c.stage().show(dash(home(tasks: [doneTask()]))));
    c.at(5.2, () => c.stage().show(dash(home(battery: 0.48, charging: true))));
    return (t) {
      if (t >= 1.2 && t < 2.6) {
        c.stage().show(dash(home(tasks: [dlTask(0.9 + (t - 1.2) * 0.07)])));
      }
      if (t >= 5.2) {
        c.stage().show(dash(home(battery: (0.48 + (t - 5.2) * 0.05).clamp(0, 1), charging: true)));
      }
      c.cam.zoom = ease(t, 0.8, 2.6, _zoomCollapsed - 0.35, _zoomExpanded) + ease(t, 4.6, 6.6, 0, 0.7);
      c.cam.dx = ease(t, 0.8, 2.6, -25, 0) + ease(t, 4.6, 6.6, 0, -120);
      c.cam.dy = ease(t, 4.6, 6.6, 0, -12);
    };
  }),
  // 9 — a call: it starts over the pill, opens to its button, ends, and the pill hands back.
  'clip9': Scene(8, (c) {
    c.cam.zoom = _zoomCollapsed;
    c.stage().show(dash(home()));
    CallEvent ev(CallState state, {DateTime? at}) => CallEvent(
      id: 'c1',
      state: state,
      appName: 'Google Meet',
      title: 'uqt-bdrm-oyh',
      isVideo: true,
      connectedAt: at,
    );
    Activity call(CallEvent e, {Duration? length, Duration window = const Duration(seconds: 30)}) =>
        buildCallActivity(e, window: window, length: length, onAction: (_, _) {});
    c.at(0.8, () => c.stage().show(call(ev(CallState.inCall, at: DateTime.now().add(const Duration(hours: 1))))));
    c.at(2.4, () => c.stage().expand());
    c.at(5.0, () => c.stage().show(call(ev(CallState.ended), length: const Duration(minutes: 14, seconds: 28))));
    c.at(6.6, () {
      c.stage().show(dash(home()));
      c.stage().collapse();
    });
    return (t) {
      c.cam.zoom =
          ease(t, 2.2, 3.8, _zoomCollapsed, _zoomExpanded) + ease(t, 6.6, 7.6, 0, _zoomCollapsed - _zoomExpanded);
    };
  }),
  // 10 — Now Playing: the pill opens into its card (the artwork, title and bars glide), then folds back.
  'clip10': Scene(8, (c) {
    c.cam.zoom = _zoomCollapsed;
    NowPlayingSnapshot snap(double e) => NowPlayingSnapshot(
      bundleIdentifier: 'com.spotify.client',
      title: 'Baarishein',
      artist: 'Anuv Jain',
      isPlaying: true,
      elapsedSeconds: e,
      durationSeconds: 207,
      timestamp: DateTime.now(),
      artworkBytes: artwork,
    );
    const route = AudioRouteSnapshot(name: 'AirPods Pro', isBuiltIn: false);
    c.stage().show(buildNowPlayingActivity(snap(24), audioRoute: route, onControlPressed: () {}));
    c.at(1.2, () => c.stage().expand());
    c.at(6.0, () => c.stage().collapse());
    return (t) {
      // Re-shown every frame so the elapsed time moves in scene time, not in the slowed-down real time.
      c.stage().show(buildNowPlayingActivity(snap(24 + t), audioRoute: route, onControlPressed: () {}));
      c.cam.zoom =
          ease(t, 1.0, 2.8, _zoomCollapsed, _zoomExpanded) + ease(t, 6.0, 7.4, 0, _zoomCollapsed - _zoomExpanded);
    };
  }),
  // 11 — a screenshot lands on the pill, opens, and is carried out.
  'clip11': Scene(8, (c) {
    c.cam.zoom = _zoomCollapsed;
    c.stage().show(dash(home()));
    Activity shot({bool dragging = false}) => buildScreenshotActivity(
      ScreenshotSnapshot.shown(
        name: 'Screenshot 2026-01-01 at 09.41.07',
        width: 3024,
        height: 1964,
        thumbnailPng: shotWide,
        isDragging: dragging,
      ),
      window: ScreenshotTiming.standalone,
    );
    c.at(0.8, () => c.stage().show(shot()));
    c.at(2.6, () => c.stage().expand());
    c.at(4.8, () => c.stage().show(shot(dragging: true)));
    c.at(6.4, () {
      c.stage().show(dash(home()));
      c.stage().collapse();
    });
    return (t) {
      c.cam.zoom =
          ease(t, 2.4, 3.8, _zoomCollapsed, _zoomExpanded) + ease(t, 6.4, 7.6, 0, _zoomCollapsed - _zoomExpanded);
    };
  }),
  // 12 — the closing card: the name, then the line.
  'clip12': Scene(6, (c) {
    c.cam.zoom = 1;
    return (t) {
      final name = ease(t, 0.5, 1.9, 0, 1, Curves.easeOut);
      final line = ease(t, 1.7, 3.1, 0, 1, Curves.easeOut);
      final out = ease(t, 5.0, 6.0, 0, 1, Curves.easeInOut);
      c.overlay.value = Positioned.fill(
        child: ColoredBox(
          color: Colors.black,
          child: Opacity(
            opacity: 1 - out,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Opacity(
                  opacity: name,
                  child: Transform.translate(
                    offset: Offset(0, 14 * (1 - name)),
                    child: const Text(
                      'Islandia',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 150,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -4,
                        decoration: TextDecoration.none,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                Opacity(
                  opacity: line,
                  child: Text(
                    'The Dynamic Island for your Mac.',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.62),
                      fontSize: 44,
                      fontWeight: FontWeight.w400,
                      decoration: TextDecoration.none,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    };
  }),
  // ── Pill loops for the website: one pill at 2x, quiet motion, cropped by the recorder ──
  'loop_np': Scene(9, (c) {
    c.cam.zoom = 2;
    const route = AudioRouteSnapshot(name: 'AirPods Pro', isBuiltIn: false);
    NowPlayingSnapshot snap(double e) => NowPlayingSnapshot(
      bundleIdentifier: 'com.spotify.client',
      title: 'Baarishein',
      artist: 'Anuv Jain',
      isPlaying: true,
      elapsedSeconds: e,
      durationSeconds: 207,
      timestamp: null,
      artworkBytes: artwork,
    );
    c.stage().show(buildNowPlayingActivity(snap(26), audioRoute: route, onControlPressed: () {}));
    c.stage().expandNow();
    var last = -1;
    return (t) {
      final k = (t * 4).floor();
      if (k == last) return;
      last = k;
      c.stage().show(buildNowPlayingActivity(snap(26 + t), audioRoute: route, onControlPressed: () {}));
    };
  }),
  'loop_tasks': Scene(9, (c) {
    c.cam.zoom = 2;
    c.stage().show(dash(home(tasks: [dlTask(0.64), timerTask(90)])));
    c.stage().expandNow();
    var last = -1;
    return (t) {
      final k = (t * 4).floor();
      if (k == last) return;
      last = k;
      c.stage().show(dash(home(tasks: [dlTask(0.64 + 0.14 * t / 9), timerTask((90 - t).round())])));
    };
  }),
  'loop_call': Scene(9, (c) {
    c.cam.zoom = 2;
    Activity call(double t) => buildCallActivity(
      CallEvent(
        id: 'c1',
        state: CallState.inCall,
        appName: 'Google Meet',
        title: 'uqt-bdrm-oyh',
        isVideo: true,
        connectedAt: DateTime.now().subtract(Duration(milliseconds: ((330 + t) * 1000).round())),
      ),
      window: const Duration(minutes: 5),
      onAction: (_, _) {},
    );
    c.stage().show(call(0));
    c.stage().expandNow();
    var last = -1;
    return (t) {
      final k = (t * 10).floor();
      if (k == last) return;
      last = k;
      c.stage().show(call(t));
    };
  }),
  'loop_shot': Scene(9, (c) {
    c.cam.zoom = 2;
    Activity shot({bool dragging = false}) => buildScreenshotActivity(
      ScreenshotSnapshot.shown(
        name: 'Screenshot 10.25.42',
        width: 3024,
        height: 1964,
        thumbnailPng: shotWide,
        isDragging: dragging,
      ),
      window: ScreenshotTiming.standalone,
    );
    c.stage().show(shot());
    c.stage().expandNow();
    c.at(2.6, () => c.stage().show(shot(dragging: true)));
    c.at(5.8, () => c.stage().show(shot()));
    return (t) {};
  }),
  'loop_shelf': Scene(9, (c) {
    c.cam.zoom = 2;
    Activity shelf({bool dragging = false}) => buildShelfActivity(
      ShelfSnapshot.holding(
        kind: ShelfItemKind.file,
        displayName: 'Quarterly-Report.pdf',
        sizeBytes: 2516582,
        kindDescription: 'PDF Document',
        isDragging: dragging,
      ).withThumbnail(pdfIcon),
      onExitAnimationComplete: () {},
    );
    c.stage().show(shelf());
    c.stage().expandNow();
    c.at(3.0, () => c.stage().show(shelf(dragging: true)));
    c.at(6.0, () => c.stage().show(shelf()));
    return (t) {};
  }),
  // 8 — pull back and fade out.
  'clip8': Scene(8, (c) {
    c.cam.zoom = _zoomExpanded + 0.7;
    c.cam.dx = -120;
    c.cam.dy = -12;
    c.stage().show(dash(home(battery: 0.62, charging: true)));
    c.stage().expandNow();
    c.at(0.9, () => c.stage().collapse());
    return (t) {
      c.cam.zoom = ease(t, 0.9, 2.2, _zoomExpanded + 0.7, _zoomCollapsed) +
          ease(t, 2.4, 6.4, 0, 1.15 - _zoomCollapsed, Curves.easeInOutQuart);
      c.cam.dx = ease(t, 0.9, 2.2, -120, 0);
      c.cam.dy = ease(t, 0.9, 2.2, -12, 0);
      c.cam.fadeToBlack = ease(t, 6.0, 8.0, 0, 1, Curves.easeInOut);
    };
  }),
};

extension on ShelfSnapshot {
  ShelfSnapshot withThumbnail(Uint8List png) => ShelfSnapshot.holding(
    kind: kind!,
    displayName: displayName!,
    thumbnailPng: png,
    sizeBytes: sizeBytes,
    kindDescription: kindDescription,
    isDragging: isDragging,
  );
}

/// Taps the first widget of [type] by sending real pointer events to its centre.
void _tapType(Type type) {
  Element? found;
  void walk(Element e) {
    if (found != null) return;
    if (e.widget.runtimeType == type) {
      found = e;
      return;
    }
    e.visitChildren(walk);
  }

  WidgetsBinding.instance.rootElement!.visitChildren(walk);
  final box = found?.renderObject as RenderBox?;
  if (box == null) return;
  final pos = box.localToGlobal(box.size.center(Offset.zero));
  final binding = GestureBinding.instance;
  binding.handlePointerEvent(PointerAddedEvent(position: pos));
  binding.handlePointerEvent(PointerDownEvent(position: pos));
  binding.handlePointerEvent(PointerUpEvent(position: pos));
}

// ── App ───────────────────────────────────────────────────────────────────────
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  timeDilation = _dilation;
  // A fixed time on every clip, the way product films show one.
  dashboardClockNow = () => DateTime(2026, 1, 1, 9, 41);
  artwork = await _makeArtwork();
  pdfIcon = await _channelIcon('fileIcon', 'pdf');
  shotWide = await makeShot(480, 312);
  runApp(const TeaserApp());
}

class TeaserApp extends StatefulWidget {
  const TeaserApp({super.key});
  @override
  State<TeaserApp> createState() => _TeaserAppState();
}

class _TeaserAppState extends State<TeaserApp> with SingleTickerProviderStateMixin {
  final _stageKey = GlobalKey<IslandStageState>();
  final _boundary = GlobalKey();
  final _cam = Camera();
  final _overlay = ValueNotifier<Widget?>(null);
  late final Ticker _ticker;
  late final Scene _scene;
  late final Ctx _ctx;
  late final FrameFn _frame;
  late final String _out;
  final _repaint = ValueNotifier<int>(0);
  int _nextIndex = 0;
  int _lastIndex = -1;
  bool _busy = false;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    final name = Platform.environment['TEASER_SCENE']!;
    _out = Platform.environment['TEASER_OUT']!;
    Directory(_out).createSync(recursive: true);
    _scene = scenes[name]!;
    _ctx = Ctx(() => _stageKey.currentState!, _cam, _overlay);
    _ticker = createTicker(_onTick);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      _frame = _scene.setup(_ctx);
      // One second of scene time to settle (everything on screen has finished arriving).
      await Future<void>.delayed(Duration(milliseconds: (1000 * _dilation).round()));
      _ticker.start();
    });
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  void _onTick(Duration elapsed) {
    if (_done) return;
    final t = elapsed.inMicroseconds / Duration.microsecondsPerSecond;
    _ctx.run(t);
    _frame(t);
    _repaint.value++;
    final index = (t * _fps).floor();
    if (index > _lastIndex && index < (_scene.duration * _fps).floor() && !_busy) {
      _lastIndex = index;
      _nextIndex = index + 1;
      _busy = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _capture(index));
    }
    if (t >= _scene.duration) {
      _done = true;
      _ticker.stop();
      Future<void>.delayed(const Duration(seconds: 3), () {
        _finish();
        stdout.writeln('CAPTURED $_written');
        exit(0);
      });
    }
  }

  RandomAccessFile? _raw;
  int _written = 0;
  Uint8List? _lastBytes;

  Future<void> _capture(int index) async {
    try {
      final boundary = _boundary.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 1.0);
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      image.dispose();
      final bytes = data!.buffer.asUint8List();
      _raw ??= File('$_out/frames.raw').openSync(mode: FileMode.write);
      // A frame the renderer was too slow for repeats the previous one.
      for (var k = _written; k <= index; k++) {
        _raw!.writeFromSync(k == index ? bytes : (_lastBytes ?? bytes));
      }
      _written = index + 1;
      _lastBytes = bytes;
    } finally {
      _busy = false;
    }
  }

  void _finish() {
    final total = (_scene.duration * _fps).floor();
    if (_raw != null && _lastBytes != null) {
      for (var k = _written; k < total; k++) {
        _raw!.writeFromSync(_lastBytes!);
      }
      _raw!.closeSync();
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        backgroundColor: Colors.black,
        body: Center(
          child: FittedBox(
            child: RepaintBoundary(
              key: _boundary,
              child: SizedBox(
                width: _stageW,
                height: _stageH,
                child: AnimatedBuilder(
                  animation: Listenable.merge([_repaint, _overlay]),
                  builder: (context, _) => _stage(),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _stage() {
    final cam = _cam;
    return Stack(
      fit: StackFit.expand,
      children: [
        const ColoredBox(color: Colors.black),
        Transform(
          alignment: Alignment(0, -1 + 2 * _pillTop / _stageH),
          transform: Matrix4.identity()
            ..translateByDouble(cam.dx * 0 + cam.dx, cam.dy, 0, 1)
            ..scaleByDouble(cam.zoom, cam.zoom, 1, 1),
          child: SizedBox(
            width: _stageW,
            height: _stageH,
            child: Stack(
              children: [
                // The display: a dark wallpaper under the bezel.
                Positioned.fill(top: _pillTop, child: CustomPaint(painter: _WallpaperPainter())),
                // A thin lit edge along the bezel, and the notch glow.
                Positioned(
                  left: 0,
                  right: 0,
                  top: _pillTop - 1,
                  child: Container(
                    height: 1,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          Colors.transparent,
                          Colors.white.withValues(alpha: 0.16),
                          Colors.white.withValues(alpha: 0.16),
                          Colors.transparent,
                          Colors.transparent,
                          Colors.white.withValues(alpha: 0.16),
                          Colors.white.withValues(alpha: 0.16),
                          Colors.transparent,
                        ],
                        stops: const [0.04, 0.2, 0.395, 0.41, 0.59, 0.605, 0.8, 0.96],
                      ),
                    ),
                  ),
                ),
                if (cam.notchGlow > 0)
                  Positioned(
                    left: _stageW / 2 - 130,
                    top: _pillTop - 2,
                    child: Container(
                      width: 260,
                      height: 3,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(2),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.white.withValues(alpha: 0.5 * cam.notchGlow),
                            blurRadius: 14 * cam.notchGlow,
                            spreadRadius: 1,
                          ),
                        ],
                        color: Colors.white.withValues(alpha: 0.85 * cam.notchGlow),
                      ),
                    ),
                  ),
                // The pill hangs from the top of the display, centred.
                Positioned(top: _pillTop, left: 0, right: 0, child: Align(alignment: Alignment.topCenter, child: IslandStage(key: _stageKey))),
              ],
            ),
          ),
        ),
        if (_overlay.value != null) _overlay.value!,
        if (cam.fadeToBlack > 0) Positioned.fill(child: ColoredBox(color: Colors.black.withValues(alpha: cam.fadeToBlack))),
      ],
    );
  }
}

class _WallpaperPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset.zero,
          Offset(size.width * 0.6, size.height),
          [const Color(0xFF0A1020), const Color(0xFF0E1A33), const Color(0xFF05070D)],
          [0.0, 0.5, 1.0],
        ),
    );
    // A soft curved sheet of light, like a dark abstract wallpaper.
    final path = Path()
      ..moveTo(0, size.height * 0.55)
      ..cubicTo(size.width * 0.25, size.height * 0.30, size.width * 0.55, size.height * 0.85, size.width, size.height * 0.45)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(
      path,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(0, size.height * 0.4),
          Offset(size.width, size.height),
          [const Color(0x3326487A), const Color(0x00000000)],
        ),
    );
    canvas.drawRect(
      rect,
      Paint()
        ..shader = ui.Gradient.radial(
          size.center(Offset.zero),
          size.width * 0.75,
          [const Color(0x00000000), const Color(0xAA000000)],
          [0.4, 1.0],
        ),
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
