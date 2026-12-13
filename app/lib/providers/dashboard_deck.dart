import 'dart:async';

import 'package:flutter/material.dart';

import '../shell/motion_widgets.dart';
import '../shell/spring_curve.dart';
import 'dashboard_layout.dart';
import 'dashboard_tile_call.dart';
import 'dashboard_tasks.dart';
import 'dashboard_tile_clock.dart';
import 'dashboard_tile_downloads.dart';
import 'dashboard_tile_media.dart';
import 'dashboard_tokens.dart';

/// The small glyph that stands for a task kind.
IconData glyphForTask(DashboardTask task) => switch (task.kind) {
  DashboardTaskKind.nowPlaying => Icons.music_note,
  DashboardTaskKind.download => Icons.arrow_downward,
  DashboardTaskKind.downloadDone => Icons.check,
  DashboardTaskKind.timer => Icons.timer_outlined,
  DashboardTaskKind.stopwatch => Icons.timer,
  DashboardTaskKind.call => Icons.videocam_rounded,
};

/// A task as a tile of the given size, dispatched to the right tile widget.
Widget buildTaskTile(DashboardTask task, TileSize size, double width, DashboardActions actions) {
  return switch (task) {
    NowPlayingTask() => nowPlayingTile(task, size, width, actions),
    DownloadTask() || DownloadDoneTask() => downloadTile(task, size, width, actions),
    TimerTask() || StopwatchTask() => clockTile(task, size, width, actions),
    CallTask() => callTile(task, size, width, actions),
  };
}

/// The collapsed pill's primary slot for a time-bound task.
Widget buildCollapsedPrimary(DashboardTask task, double width) {
  return switch (task) {
    DownloadTask() || DownloadDoneTask() => downloadCollapsedPrimary(task, width),
    TimerTask() || StopwatchTask() => clockCollapsedPrimary(task, width),
    CallTask() => callCollapsedPrimary(task, width),
    NowPlayingTask() => SizedBox(width: width, height: 41),
  };
}

/// A 26 × 25 chip for any task (Now Playing's is 40 wide when [wideNowPlaying]).
Widget buildTaskChip(DashboardTask task, {bool wideNowPlaying = false}) {
  return switch (task) {
    NowPlayingTask() => nowPlayingChip(task, wide: wideNowPlaying),
    DownloadTask() || DownloadDoneTask() => downloadChip(task),
    TimerTask() || StopwatchTask() => clockChip(task),
    CallTask() => callChip(task),
  };
}

/// Lays the expanded card's tiles out inside the 348 × 124 canvas and moves
/// them between layouts: a tile whose slot changes glides to its new rectangle
/// on a critically damped spring (~280 ms); a new tile drops in from 8 px
/// above with a touch of scale (a queue page slides in sideways instead); a
/// removed tile fades and shrinks away (140 ms). The card itself
/// never changes size, so none of this touches the window.
class TileDeck extends StatefulWidget {
  const TileDeck({
    super.key,
    required this.layout,
    required this.actions,
    required this.onNextPage,
    required this.onPreviousPage,
    this.pageDirection = 0,
  });

  final ExpandedLayout layout;

  /// +1 / -1 while the queue is being paged forwards / backwards, else 0: the
  /// tile changing places in the second slot slides sideways rather than drops.
  final int pageDirection;
  final DashboardActions actions;
  final VoidCallback onNextPage;
  final VoidCallback onPreviousPage;

  @override
  State<TileDeck> createState() => _TileDeckState();
}

class _Ghost {
  _Ghost(this.placement);
  final TilePlacement placement;
}

class _TileDeckState extends State<TileDeck> {
  static const Duration _exitDuration = Duration(milliseconds: 140);

  final Map<String, _Ghost> _ghosts = {};
  final Map<String, Timer> _ghostTimers = {};

  /// Bumped each time a tile moves up the deck (a timer closing in on zero
  /// takes the primary slot); the tile pulses an amber rim when its number
  /// changes.
  final Map<String, int> _promotions = {};
  int _promotionCounter = 0;

  @override
  void didUpdateWidget(covariant TileDeck oldWidget) {
    super.didUpdateWidget(oldWidget);
    for (var i = 0; i < widget.layout.tiles.length; i++) {
      final id = widget.layout.tiles[i].task.id;
      final before = oldWidget.layout.tiles.indexWhere((p) => p.task.id == id);
      if (before > i) _promotions[id] = ++_promotionCounter;
    }
    final now = {for (final p in widget.layout.tiles) p.task.id};
    for (final old in oldWidget.layout.tiles) {
      final id = old.task.id;
      if (now.contains(id) || _ghosts.containsKey(id)) continue;
      _ghosts[id] = _Ghost(old);
      _ghostTimers[id] = Timer(_exitDuration + const Duration(milliseconds: 40), () {
        _ghostTimers.remove(id);
        if (mounted) setState(() => _ghosts.remove(id));
      });
    }
    // A tile that came back before its ghost finished: drop the ghost.
    for (final id in now) {
      _ghosts.remove(id);
      _ghostTimers.remove(id)?.cancel();
    }
  }

  @override
  void dispose() {
    for (final t in _ghostTimers.values) {
      t.cancel();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final layout = widget.layout;
    final switcher = layout.switcher;
    final slot2 = layout.tiles.length > 1 ? layout.tiles[1] : null;
    final stackedMedia = layout.mode == DashboardMode.nowPlayingOnly || layout.switcher != null;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        for (final ghost in _ghosts.values)
          Positioned.fromRect(
            key: ValueKey('ghost:${ghost.placement.task.id}'),
            rect: ghost.placement.rect,
            child: IgnorePointer(
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: 1.0, end: 0.0),
                duration: _exitDuration,
                curve: Curves.easeInCubic,
                builder: (context, v, child) => Opacity(
                  opacity: v,
                  child: Transform.translate(
                    offset: Offset(
                      widget.pageDirection != 0 && ghost.placement.size == TileSize.secondary
                          ? -18.0 * widget.pageDirection * (1 - v)
                          : 0,
                      0,
                    ),
                    child: Transform.scale(scale: 0.95 + 0.05 * v, child: child),
                  ),
                ),
                child: _TileBody(placement: ghost.placement, actions: widget.actions, stackedMedia: stackedMedia),
              ),
            ),
          ),
        for (final placement in layout.tiles)
          _AnimatedTile(
            key: ValueKey(placement.task.id),
            placement: placement,
            actions: widget.actions,
            stackedMedia: stackedMedia,
            promotion: _promotions[placement.task.id] ?? 0,
            enterFrom: widget.pageDirection != 0 && placement == slot2 && switcher != null
                ? Offset(18.0 * widget.pageDirection, 0)
                : const Offset(0, -8),
          ),
        // Swiping across the second slot pages the queue, like the switcher.
        if (switcher != null && slot2 != null)
          Positioned.fromRect(
            rect: slot2.rect,
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onHorizontalDragEnd: (details) {
                final v = details.primaryVelocity ?? 0;
                if (v < -80) widget.onNextPage();
                if (v > 80) widget.onPreviousPage();
              },
            ),
          ),
        if (switcher != null)
          Positioned.fromRect(
            rect: switcher.rect,
            child: QueueSwitcher(spec: switcher, onPressed: widget.onNextPage),
          ),
      ],
    );
  }
}

class _AnimatedTile extends StatelessWidget {
  const _AnimatedTile({
    super.key,
    required this.placement,
    required this.actions,
    this.promotion = 0,
    this.stackedMedia = false,
    this.enterFrom = const Offset(0, -8),
  });

  final bool stackedMedia;

  /// Where the tile starts from when it first appears, relative to its slot.
  final Offset enterFrom;

  final TilePlacement placement;
  final DashboardActions actions;

  /// Changes each time the tile is promoted; see [_RimPulse].
  final int promotion;

  @override
  Widget build(BuildContext context) {
    final rect = placement.rect;
    return AnimatedPositioned(
      duration: const Duration(milliseconds: 280),
      curve: SpringCurve.glide,
      left: rect.left,
      top: rect.top,
      width: rect.width,
      height: rect.height,
      // Plays once, when the tile first appears.
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0.0, end: 1.0),
        duration: const Duration(milliseconds: 300),
        curve: SpringCurve.arrive,
        builder: (context, v, child) => Opacity(
          opacity: v.clamp(0.0, 1.0),
          child: Transform.translate(
            offset: enterFrom * (1 - v),
            child: Transform.scale(scale: 0.96 + 0.04 * v, child: child),
          ),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            _TileBody(placement: placement, actions: actions, stackedMedia: stackedMedia),
            Positioned.fill(
              child: IgnorePointer(child: _RimPulse(token: promotion)),
            ),
          ],
        ),
      ),
    );
  }
}

/// A brief amber rim (in over 140 ms, back out over 220 ms) that says "this
/// moved up", played whenever [token] changes.
class _RimPulse extends StatefulWidget {
  const _RimPulse({required this.token});

  final int token;

  @override
  State<_RimPulse> createState() => _RimPulseState();
}

class _RimPulseState extends State<_RimPulse> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 360),
  );

  @override
  void didUpdateWidget(covariant _RimPulse oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.token != oldWidget.token && widget.token != 0) _controller.forward(from: 0);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final v = _controller.value;
        if (v == 0.0 || v == 1.0) return const SizedBox.shrink();
        const peak = 140 / 360;
        final alpha = v < peak ? 0.45 * (v / peak) : 0.45 * (1 - (v - peak) / (1 - peak));
        return DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: const Color(0xFFFF9F0A).withValues(alpha: alpha), width: 1),
          ),
        );
      },
    );
  }
}

/// The tile itself, laid out at its target size and clipped to whatever box it
/// is currently gliding through; when its size class changes (98 → 54 → 40) the
/// old layout cross-fades into the new one (140 ms).
class _TileBody extends StatelessWidget {
  const _TileBody({required this.placement, required this.actions, this.stackedMedia = false});

  final bool stackedMedia;

  final TilePlacement placement;
  final DashboardActions actions;

  @override
  Widget build(BuildContext context) {
    final rect = placement.rect;
    final size = placement.size;
    final atBottom = rect.bottom >= dashboardCanvasHeight - 0.5;
    return ClipRect(
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 140),
        layoutBuilder: (current, previous) => Stack(alignment: Alignment.topLeft, children: [...previous, ?current]),
        child: KeyedSubtree(
          key: ValueKey('${placement.task.id}/${size.name}/${rect.width.round()}'),
          child: OverflowBox(
            alignment: Alignment.topLeft,
            minWidth: 0,
            minHeight: 0,
            maxWidth: rect.width,
            maxHeight: size.height,
            child: SizedBox(
              width: rect.width,
              height: size.height,
              // A click anywhere on the tile that isn't one of its own
              // buttons (those win the tap) opens that task's expanded card.
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => actions.onTaskTap(placement.task, placement.rect),
                child: TileCorners(
                  bottomLeft: atBottom && rect.left <= 0.5,
                  bottomRight: atBottom && rect.right >= dashboardCanvasWidth - 0.5,
                  stackedMedia: stackedMedia,
                  child: buildTaskTile(placement.task, size, rect.width, actions),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The accent a task kind is drawn in (the pager's glyph).
Color _accentForTask(DashboardTask task) => switch (task.kind) {
  DashboardTaskKind.nowPlaying => DashColors.textPrimary,
  DashboardTaskKind.download => DashColors.download,
  DashboardTaskKind.downloadDone => DashColors.charging,
  DashboardTaskKind.timer => DashColors.warning,
  DashboardTaskKind.stopwatch => DashColors.stopwatch,
  DashboardTaskKind.call => DashColors.charging,
};

/// The 64 × 40 control beside the second slot: the next task's glyph, how many
/// more are queued, a chevron, and up to six pager dots. Click it (or swipe the
/// slot) to bring the next task into view.
class QueueSwitcher extends StatelessWidget {
  const QueueSwitcher({super.key, required this.spec, required this.onPressed});

  final SwitcherPlacement spec;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final dots = spec.pageCount.clamp(1, maxQueuedTasks);
    final active = spec.pageIndex.clamp(0, dots - 1);
    final radius = dashboardCorners(bottomRight: true);
    return Semantics(
      button: true,
      label: '${spec.hiddenCount} more ${spec.hiddenCount == 1 ? 'task' : 'tasks'}. Show next.',
      excludeSemantics: true,
      onTap: onPressed,
      child: PressFeedback(
        borderRadius: radius,
        child: Material(
          color: DashColors.pager,
          shape: RoundedRectangleBorder(
            borderRadius: radius,
            side: const BorderSide(color: Color(0x1FFFFFFF)),
          ),
          child: InkWell(
            borderRadius: radius,
            onTap: onPressed,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(4, 7, 4, 6),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(glyphForTask(spec.next), size: 14, color: _accentForTask(spec.next)),
                        const SizedBox(width: 3),
                        Text(
                          '+${spec.hiddenCount}',
                          style: const TextStyle(
                            color: DashColors.textPrimary,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                          maxLines: 1,
                        ),
                        const SizedBox(width: 1),
                        const Icon(Icons.chevron_right, size: 11, color: DashColors.textSecondary),
                      ],
                    ),
                  ),
                  Row(
                    key: const ValueKey('pager-dots'),
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      for (var i = 0; i < dots; i++) ...[
                        if (i > 0) const SizedBox(width: 3),
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 140),
                          width: 3.5,
                          height: 3.5,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: i == active ? Colors.white : const Color(0x42FFFFFF),
                          ),
                        ),
                      ],
                    ],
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
