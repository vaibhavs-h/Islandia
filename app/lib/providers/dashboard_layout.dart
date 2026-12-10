import 'dart:ui';

import 'dashboard_tasks.dart';

/// What the expanded dashboard is showing.
/// - [idle]: the full grid of normal stats, no tasks.
/// - [nowPlayingOnly]: a compact grid with a slim Now Playing row under it
///   (music is ambient, so it never hides the stats on its own).
/// - [tasks]: a read-only 20 px stats strip above the task tiles.
enum DashboardMode { idle, nowPlayingOnly, tasks }

/// One tile and where it sits inside the 336 × 112 canvas (the card minus its
/// 12 px padding).
class TilePlacement {
  const TilePlacement(this.task, this.rect, this.size);

  final DashboardTask task;
  final Rect rect;
  final TileSize size;
}

/// The "+N" control that pages through tasks that don't fit.
class SwitcherPlacement {
  const SwitcherPlacement({
    required this.rect,
    required this.hiddenCount,
    required this.next,
    required this.pageIndex,
    required this.pageCount,
  });

  final Rect rect;

  /// How many more tasks sit behind the one showing (the "+N").
  final int hiddenCount;

  /// The task that the next page brings into the slot.
  final DashboardTask next;
  final int pageIndex;
  final int pageCount;
}

class ExpandedLayout {
  const ExpandedLayout({required this.mode, this.tiles = const [], this.switcher});

  final DashboardMode mode;
  final List<TilePlacement> tiles;
  final SwitcherPlacement? switcher;
}

/// The canvas inside the pill's 6 px padding.
const double dashboardCanvasWidth = 348;
const double dashboardCanvasHeight = 124;
const double dashboardHeaderHeight = 20;
const double _primaryTop = 26;
const double _secondaryTop = 84;
const double _switcherWidth = 64;
const double _switcherGap = 6;

/// How many tasks beyond the primary one can be paged through; anything past
/// that is only counted ("+N") — nothing in the app produces that many at once.
const int maxQueuedTasks = 6;

/// Places [sorted] tasks (most important first, see [sortTasks]) for the
/// expanded 360 × 136 card. Never changes the card's size: one task fills the
/// space under the strip; two split it (52 + 40 px); three or more keep the
/// top two in view and put the rest behind a pager, [page] choosing which of
/// them shows in the second slot.
ExpandedLayout layoutExpanded(List<DashboardTask> sorted, {int page = 0}) {
  if (sorted.isEmpty) return const ExpandedLayout(mode: DashboardMode.idle);

  if (sorted.length == 1 && !sorted.first.isTimeBound) {
    return ExpandedLayout(
      mode: DashboardMode.nowPlayingOnly,
      tiles: [
        TilePlacement(
          sorted.first,
          const Rect.fromLTWH(0, _secondaryTop, dashboardCanvasWidth, 40),
          TileSize.secondary,
        ),
      ],
    );
  }

  final first = sorted.first;
  if (sorted.length == 1) {
    return ExpandedLayout(
      mode: DashboardMode.tasks,
      tiles: [TilePlacement(first, const Rect.fromLTWH(0, _primaryTop, dashboardCanvasWidth, 98), TileSize.full)],
    );
  }

  final primary = TilePlacement(first, const Rect.fromLTWH(0, _primaryTop, dashboardCanvasWidth, 52), TileSize.primary);
  final queue = sorted.skip(1).take(maxQueuedTasks).toList();
  if (sorted.length == 2) {
    return ExpandedLayout(
      mode: DashboardMode.tasks,
      tiles: [
        primary,
        TilePlacement(queue.first, const Rect.fromLTWH(0, _secondaryTop, dashboardCanvasWidth, 40), TileSize.secondary),
      ],
    );
  }

  final index = page % queue.length;
  final overflow = sorted.length - 1 - queue.length;
  return ExpandedLayout(
    mode: DashboardMode.tasks,
    tiles: [
      primary,
      TilePlacement(
        queue[index],
        const Rect.fromLTWH(0, _secondaryTop, dashboardCanvasWidth - _switcherWidth - _switcherGap, 40),
        TileSize.secondary,
      ),
    ],
    switcher: SwitcherPlacement(
      rect: const Rect.fromLTWH(dashboardCanvasWidth - _switcherWidth, _secondaryTop, _switcherWidth, 40),
      hiddenCount: queue.length - 1 + overflow,
      next: queue[(index + 1) % queue.length],
      pageIndex: index,
      pageCount: queue.length,
    ),
  );
}

/// What the collapsed 253 × 41 pill shows. With no time-bound task it is the
/// idle row (plus a Now Playing chip when music is on). Otherwise the most
/// important task takes the left, and up to two chips sit right of a divider;
/// beyond that the second chip becomes a "+N" count.
class CollapsedLayout {
  const CollapsedLayout({this.primary, this.chips = const [], this.moreCount = 0, this.ambientNowPlaying});

  /// Null when the pill shows the idle row.
  final DashboardTask? primary;
  final List<DashboardTask> chips;

  /// Shown as a "+N" badge after the two chips when there are more tasks
  /// than chips.
  final int moreCount;

  /// The idle row's Now Playing chip (only when [primary] is null).
  final NowPlayingTask? ambientNowPlaying;

  bool get isIdleRow => primary == null;

  /// The primary slot's width: all 229 px alone, 184 beside one chip, 156
  /// beside two, 128 beside two chips and a "+N".
  double get primaryWidth {
    if (chips.isEmpty && moreCount == 0) return 229;
    if (moreCount > 0) return 128;
    return chips.length >= 2 ? 156 : 184;
  }
}

CollapsedLayout layoutCollapsed(List<DashboardTask> sorted) {
  if (sorted.isEmpty) return const CollapsedLayout();
  final first = sorted.first;
  if (!first.isTimeBound) {
    return CollapsedLayout(ambientNowPlaying: first as NowPlayingTask);
  }
  final others = sorted.skip(1).toList();
  if (others.length <= 2) return CollapsedLayout(primary: first, chips: others);
  return CollapsedLayout(primary: first, chips: others.take(2).toList(), moreCount: others.length - 2);
}
