import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:islandia/providers/audio_route_provider.dart';
import 'package:islandia/providers/clock_awareness_provider.dart';
import 'package:islandia/providers/dashboard_layout.dart';
import 'package:islandia/providers/dashboard_tasks.dart';
import 'package:islandia/providers/download_provider.dart';
import 'package:islandia/providers/now_playing_provider.dart';

final _t0 = DateTime(2026, 1, 1, 12);

NowPlayingTask _np() => NowPlayingTask(
  startedAt: _t0,
  snapshot: const NowPlayingSnapshot(bundleIdentifier: 'x', title: 'Song', isPlaying: true),
  route: null as AudioRouteSnapshot?,
);

DownloadTask _dl(String id, {int minute = 0}) => DownloadTask(
  startedAt: _t0.add(Duration(minutes: minute)),
  transfer: DownloadTransfer(
    id: id,
    name: '$id.zip',
    operation: TransferOperation.downloading,
    fraction: 0.5,
    isIndeterminate: false,
  ),
);

TimerTask _timer(String id, Duration remaining, {int minute = 0}) => TimerTask(
  startedAt: _t0.add(Duration(minutes: minute)),
  timer: ClockRunningTimer(id: id, remaining: remaining, title: 'T', duration: const Duration(minutes: 10)),
);

StopwatchTask _sw() => StopwatchTask(
  startedAt: _t0,
  stopwatch: const ClockRunningStopwatch(id: 's', elapsed: Duration(seconds: 5)),
);

void main() {
  group('sortTasks', () {
    test('imminent timer, then transfers, then a longer timer or stopwatch, then Now Playing', () {
      final sorted = sortTasks([
        _np(),
        _sw(),
        _dl('d'),
        _timer('soon', const Duration(seconds: 30)),
        _timer('long', const Duration(minutes: 5)),
      ]);
      expect(sorted.first.id, 'timer:soon');
      expect(sorted[1].id, 'download:d');
      expect(sorted.last.id, 'now-playing');
      expect({sorted[2].id, sorted[3].id}, {'stopwatch', 'timer:long'});
    });

    test('within a rank the most recently started comes first', () {
      final sorted = sortTasks([_dl('old'), _dl('new', minute: 5)]);
      expect(sorted.map((t) => t.id), ['download:new', 'download:old']);
    });

    test('a timer crosses into the imminent rank at exactly 60 seconds', () {
      expect(_timer('a', const Duration(seconds: 60)).rank, 0);
      expect(_timer('a', const Duration(seconds: 61)).rank, 2);
    });
  });

  group('layoutExpanded', () {
    test('no tasks is the idle grid', () {
      expect(layoutExpanded(const []).mode, DashboardMode.idle);
    });

    test('music alone keeps the stats and adds a 40 px row pinned at y = 84', () {
      final l = layoutExpanded([_np()]);
      expect(l.mode, DashboardMode.nowPlayingOnly);
      expect(l.tiles.single.rect, const Rect.fromLTWH(0, 84, 348, 40));
      expect(l.tiles.single.size, TileSize.secondary);
    });

    test('one time-bound task fills the space under the strip (98 px)', () {
      final l = layoutExpanded([_dl('a')]);
      expect(l.mode, DashboardMode.tasks);
      expect(l.tiles.single.rect, const Rect.fromLTWH(0, 26, 348, 98));
      expect(l.tiles.single.size, TileSize.full);
    });

    test('two tasks split 52 + 40 (6 px apart) and add up to the 124 px canvas', () {
      final l = layoutExpanded([_dl('a'), _np()]);
      expect(l.tiles[0].rect, const Rect.fromLTWH(0, 26, 348, 52));
      expect(l.tiles[1].rect, const Rect.fromLTWH(0, 84, 348, 40));
      expect(l.tiles[1].rect.bottom, dashboardCanvasHeight);
      expect(l.switcher, isNull);
      // strip 20 + gap 6 + 52 + gap 6 + 40 = 124
      expect(20 + 6 + 52 + 6 + 40, dashboardCanvasHeight);
    });

    test('three tasks keep two in view and put a 64 px switcher beside the second', () {
      final l = layoutExpanded([_timer('t', const Duration(seconds: 30)), _dl('a'), _np()]);
      expect(l.tiles[1].rect, const Rect.fromLTWH(0, 84, 278, 40));
      expect(l.switcher!.rect, const Rect.fromLTWH(284, 84, 64, 40));
      expect(l.switcher!.hiddenCount, 1);
      expect(278 + 6 + 64, dashboardCanvasWidth);
    });

    test('paging cycles the second slot through the queue and wraps', () {
      final tasks = sortTasks([_timer('t', const Duration(seconds: 30)), _dl('a'), _sw(), _np()]);
      final ids = [for (var p = 0; p < 4; p++) layoutExpanded(tasks, page: p).tiles[1].task.id];
      expect(ids.take(3).toSet().length, 3, reason: 'each queued task gets a turn');
      expect(ids[3], ids[0], reason: 'wraps back to the first');
      expect(layoutExpanded(tasks, page: 0).switcher!.hiddenCount, 2);
    });

    test('more tasks than the queue holds are counted, not paged', () {
      final tasks = sortTasks([for (var i = 0; i < 10; i++) _dl('d$i', minute: i)]);
      final l = layoutExpanded(tasks);
      expect(l.switcher!.pageCount, maxQueuedTasks);
      expect(l.switcher!.hiddenCount, 10 - 1 - 1);
    });
  });

  group('layoutCollapsed', () {
    test('no tasks is the idle row; music alone adds only a chip to it', () {
      expect(layoutCollapsed(const []).isIdleRow, isTrue);
      final l = layoutCollapsed([_np()]);
      expect(l.isIdleRow, isTrue);
      expect(l.ambientNowPlaying, isNotNull);
    });

    test('one time-bound task takes the whole 229 px row', () {
      final l = layoutCollapsed([_timer('t', const Duration(minutes: 5))]);
      expect(l.primary!.id, 'timer:t');
      expect(l.chips, isEmpty);
      expect(l.primaryWidth, 229);
    });

    test('a second task is a chip and the primary narrows to 184', () {
      final l = layoutCollapsed([_dl('a'), _np()]);
      expect(l.chips.length, 1);
      expect(l.primaryWidth, 184);
    });

    test('three tasks: two chips, primary 156', () {
      final l = layoutCollapsed([_dl('a'), _sw(), _np()]);
      expect(l.chips.length, 2);
      expect(l.moreCount, 0);
      expect(l.primaryWidth, 156);
    });

    test('four or more: two chips and a +N count (the primary narrows to 128)', () {
      final l = layoutCollapsed(sortTasks([_dl('a'), _dl('b', minute: 1), _sw(), _np()]));
      expect(l.chips.length, 2);
      expect(l.moreCount, 1);
      expect(l.primaryWidth, 128);
    });
  });
}
