import 'package:flutter/widgets.dart';

import 'audio_route_provider.dart';
import 'call_provider.dart';
import 'clock_awareness_provider.dart';
import 'download_provider.dart';
import 'now_playing_provider.dart';

/// How tall a task tile is inside the expanded dashboard's 348-px-wide canvas.
/// [full] is a lone task with the header strip above it (98 px); [primary] is
/// the main tile when a second task shares the card (52 px); [secondary] is the
/// slim row beneath it (40 px).
enum TileSize {
  full(98),
  primary(52),
  secondary(40);

  const TileSize(this.height);
  final double height;
}

/// The pill's own corners are 24 px and the dashboard sits 6 px inside them, so
/// a card that touches one of the pill's corners is rounded to 18 px there (24
/// minus the 6 px margin) — that keeps the black border the same width all the
/// way round. Every other card corner is the plain [dashboardCardRadius].
const double dashboardCardRadius = 10;
const double dashboardCornerRadius = 18;

BorderRadius dashboardCorners({
  double base = dashboardCardRadius,
  bool topLeft = false,
  bool topRight = false,
  bool bottomLeft = false,
  bool bottomRight = false,
}) {
  Radius r(bool corner) => Radius.circular(corner ? dashboardCornerRadius : base);
  return BorderRadius.only(
    topLeft: r(topLeft),
    topRight: r(topRight),
    bottomLeft: r(bottomLeft),
    bottomRight: r(bottomRight),
  );
}

/// Which of the pill's corners a tile sits in; the deck sets it, tiles read it
/// for their corner radii.
class TileCorners extends InheritedWidget {
  const TileCorners({
    super.key,
    this.bottomLeft = false,
    this.bottomRight = false,
    this.stackedMedia = false,
    required super.child,
  });

  final bool bottomLeft;
  final bool bottomRight;

  /// The Now Playing row has room for its roomy layout (bigger artwork, the
  /// artist on a second line): when music is alone, or with the queue pager.
  /// With just one other task beside it the row stays on one line.
  final bool stackedMedia;

  static bool stackedOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<TileCorners>()?.stackedMedia ?? false;

  /// Radii for the tile under [context]: [base] everywhere except the corners
  /// it shares with the pill. [inset] shrinks them for an inner clip.
  static BorderRadius of(BuildContext context, {double base = dashboardCardRadius, double inset = 0}) {
    final c = context.dependOnInheritedWidgetOfExactType<TileCorners>();
    final r = dashboardCorners(base: base, bottomLeft: c?.bottomLeft ?? false, bottomRight: c?.bottomRight ?? false);
    if (inset == 0) return r;
    Radius shrink(Radius v) => Radius.circular(v.x - inset);
    return BorderRadius.only(
      topLeft: shrink(r.topLeft),
      topRight: shrink(r.topRight),
      bottomLeft: shrink(r.bottomLeft),
      bottomRight: shrink(r.bottomRight),
    );
  }

  @override
  bool updateShouldNotify(TileCorners old) =>
      bottomLeft != old.bottomLeft || bottomRight != old.bottomRight || stackedMedia != old.stackedMedia;
}

enum DashboardTaskKind { nowPlaying, download, downloadDone, timer, stopwatch, call }

/// Something ongoing that the dashboard shows alongside the normal stats.
/// Time-bound tasks (a transfer, a timer, a stopwatch) can take the collapsed
/// pill's primary slot; Now Playing is ambient and never does.
sealed class DashboardTask {
  const DashboardTask({required this.startedAt});

  /// When the shell first saw this task — breaks ties, most recent first.
  final DateTime startedAt;

  /// Stable across updates so a tile keeps its place while its values change.
  String get id;
  DashboardTaskKind get kind;
  bool get isTimeBound => kind != DashboardTaskKind.nowPlaying;

  /// Lower is more important. An imminent timer (60 s or less) first, then
  /// transfers (a finished one included), then a longer timer or a
  /// stopwatch, then Now Playing.
  int get rank;
}

class NowPlayingTask extends DashboardTask {
  const NowPlayingTask({required super.startedAt, required this.snapshot, this.route});

  final NowPlayingSnapshot snapshot;
  final AudioRouteSnapshot? route;

  @override
  String get id => 'now-playing';
  @override
  DashboardTaskKind get kind => DashboardTaskKind.nowPlaying;
  @override
  int get rank => 3;
}

class DownloadTask extends DashboardTask {
  const DownloadTask({required super.startedAt, required this.transfer});

  final DownloadTransfer transfer;

  @override
  String get id => 'download:${transfer.id}';
  @override
  DashboardTaskKind get kind => DashboardTaskKind.download;
  @override
  int get rank => 1;
}

/// A finished transfer, held for about five seconds with its Show in Finder
/// button before it folds away.
class DownloadDoneTask extends DashboardTask {
  const DownloadDoneTask({
    required super.startedAt,
    required this.key,
    required this.name,
    required this.operation,
    this.path,
    this.sizeBytes,
    this.kindDescription,
  });

  /// Unique per completion, so two finished files never share a tile.
  final String key;
  final String name;
  final TransferOperation operation;
  final String? path;
  final int? sizeBytes;
  final String? kindDescription;

  @override
  String get id => 'download-done:$key';
  @override
  DashboardTaskKind get kind => DashboardTaskKind.downloadDone;
  @override
  int get rank => 1;
}

class TimerTask extends DashboardTask {
  const TimerTask({required super.startedAt, required this.timer, this.paused = false});

  final ClockRunningTimer timer;

  /// Set when the island's own Pause button was tapped and not yet resumed.
  final bool paused;

  /// A timer this close to finishing outranks everything else.
  static const Duration imminentWindow = Duration(seconds: 60);

  @override
  String get id => 'timer:${timer.id}';
  @override
  DashboardTaskKind get kind => DashboardTaskKind.timer;
  @override
  int get rank => timer.currentRemaining() <= imminentWindow ? 0 : 2;
}

class StopwatchTask extends DashboardTask {
  const StopwatchTask({required super.startedAt, required this.stopwatch});

  final ClockRunningStopwatch stopwatch;

  @override
  String get id => 'stopwatch';
  @override
  DashboardTaskKind get kind => DashboardTaskKind.stopwatch;
  @override
  int get rank => 2;
}

/// A call or meeting that is going on. It stays on the dashboard for as long as the call lasts;
/// the call pill itself only holds the surface for a few seconds.
class CallTask extends DashboardTask {
  const CallTask({required super.startedAt, required this.event});

  final CallEvent event;

  @override
  String get id => 'call:${event.id}';
  @override
  DashboardTaskKind get kind => DashboardTaskKind.call;

  /// Right after an imminent timer: someone is on the other end.
  @override
  int get rank => 1;
}

/// Most important first; within a rank, the most recently started first.
List<DashboardTask> sortTasks(Iterable<DashboardTask> tasks) {
  final list = tasks.toList();
  list.sort((a, b) {
    final byRank = a.rank.compareTo(b.rank);
    return byRank != 0 ? byRank : b.startedAt.compareTo(a.startedAt);
  });
  return list;
}

void _ignoreHover(DownloadDoneTask task, bool hovering) {}
void _ignoreDone(DownloadDoneTask task) {}
void _ignoreTask(DashboardTask task, Rect tile) {}
void _ignoreCall(CallTask task, CallAction action) {}

/// What a tile can ask the shell to do. Transfers, Now Playing and the
/// stopwatch call their own control classes directly; only the timer's
/// pause/resume needs the shell (it remembers which timers the island paused).
class DashboardActions {
  const DashboardActions({
    required this.onInteraction,
    required this.onTimerPause,
    required this.onTimerResume,
    required this.onTimerCancel,
    this.onDownloadDoneHover = _ignoreHover,
    this.onDownloadDoneDismiss = _ignoreDone,
    this.onTaskTap = _ignoreTask,
    this.onCallAction = _ignoreCall,
  });

  /// Call after any button press so the 5 s auto-collapse clock restarts.
  final VoidCallback onInteraction;

  /// The timer tile's buttons. The shell remembers which timers it paused and
  /// forwards to ClockAwarenessControl.
  final void Function(TimerTask task) onTimerPause;
  final void Function(TimerTask task) onTimerResume;
  final void Function(TimerTask task) onTimerCancel;

  /// The pointer entered or left a finished-download tile; the shell pauses
  /// that tile's hold timer while it is over it.
  final void Function(DownloadDoneTask task, bool hovering) onDownloadDoneHover;

  /// "Show in Finder" was clicked: the finished tile can fold away now.
  final void Function(DownloadDoneTask task) onDownloadDoneDismiss;

  /// A tile was clicked anywhere that isn't one of its buttons: the shell
  /// opens that task's own expanded card.
  /// [tile] is the tile's rectangle inside the 348 × 124 canvas, so the card
  /// it opens can grow out of that spot.
  final void Function(DashboardTask task, Rect tile) onTaskTap;

  /// The call tile's Open button (a click on the tile itself is Open).
  final void Function(CallTask task, CallAction action) onCallAction;

  static final DashboardActions none = DashboardActions(
    onInteraction: () {},
    onTimerPause: (_) {},
    onTimerResume: (_) {},
    onTimerCancel: (_) {},
  );
}
