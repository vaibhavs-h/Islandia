import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'clock_awareness_provider.dart';
import 'dashboard_tasks.dart';
import 'dashboard_tokens.dart';
import 'duration_format.dart';

const Color _barTrack = Color(0x1FFFFFFF); // white 12%
const Color _hairline = Color(0x14FFFFFF); // white 8%
const Color _chipBorder = Color(0x1AFFFFFF); // white 10%

/// Opacity of progress fills and rings while a timer is paused.
const double _pausedOpacity = 0.38;

const List<FontFeature> _tabular = [FontFeature.tabularFigures()];

/// A running timer ([TimerTask]) or stopwatch ([StopwatchTask]) as a tile of
/// the given [size] and [width].
Widget clockTile(DashboardTask task, TileSize size, double width, DashboardActions actions) {
  final Widget content;
  switch (task) {
    case TimerTask():
      content = _TimerTile(task: task, size: size, actions: actions);
    case StopwatchTask():
      content = _StopwatchTile(task: task, size: size, actions: actions);
    default:
      return SizedBox(width: width, height: size.height);
  }
  return SizedBox(
    key: const ValueKey('clock-tile'),
    width: width,
    height: size.height,
    child: Builder(
      builder: (context) {
        final radius = TileCorners.of(context, base: size == TileSize.full ? 12 : 10);
        Widget surface({required bool imminent}) => Material(
          type: MaterialType.transparency,
          child: DashSurface(
            radius: radius,
            ambient: imminent ? DashColors.warning : null,
            borderColor: imminent ? DashColors.warning.withValues(alpha: 0.3) : null,
            child: ClipRRect(borderRadius: radius, child: content),
          ),
        );
        // A timer with a minute or less left, in the primary or full slot, gets an amber rim.
        if (task is TimerTask && size != TileSize.secondary) {
          return _Ticking(
            interval: const Duration(milliseconds: 500),
            enabled: !task.paused,
            builder: (_) => surface(imminent: _timerRemaining(task) <= TimerTask.imminentWindow),
          );
        }
        return surface(imminent: false);
      },
    ),
  );
}

/// The collapsed pill's primary slot, [width] px wide (225, 174 or 146).
Widget clockCollapsedPrimary(DashboardTask task, double width) {
  switch (task) {
    case TimerTask():
      return _CollapsedTimer(task: task, width: width);
    case StopwatchTask():
      return _CollapsedStopwatch(task: task, width: width);
    default:
      return SizedBox(width: width, height: 41);
  }
}

/// The collapsed chip, 26 × 25: a timer or stopwatch glyph.
Widget clockChip(DashboardTask task) {
  final isTimer = task is TimerTask;
  return Container(
    key: const ValueKey('clock-chip'),
    width: 26,
    height: 25,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: DashColors.chip,
      borderRadius: BorderRadius.circular(12.5),
      border: Border.all(color: _chipBorder),
    ),
    child: Icon(
      isTimer ? Icons.timer_outlined : Icons.av_timer,
      size: 15,
      color: isTimer ? DashColors.warning : DashColors.stopwatch,
    ),
  );
}

// ---------------------------------------------------------------------------
// Shared pieces

/// Rebuilds [builder] every [interval] while [enabled]. Owns its timer and
/// cancels it on dispose.
class _Ticking extends StatefulWidget {
  const _Ticking({required this.interval, required this.builder, this.enabled = true});

  final Duration interval;
  final bool enabled;
  final WidgetBuilder builder;

  @override
  State<_Ticking> createState() => _TickingState();
}

class _TickingState extends State<_Ticking> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(_Ticking old) {
    super.didUpdateWidget(old);
    if (old.enabled != widget.enabled || old.interval != widget.interval) _sync();
  }

  void _sync() {
    _timer?.cancel();
    _timer = null;
    if (widget.enabled) {
      _timer = Timer.periodic(widget.interval, (_) {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context);
}

const Duration _timerTick = Duration(milliseconds: 100);
// Same refresh rate as the existing stopwatch card, so centiseconds count smoothly.
const Duration _stopwatchTick = Duration(milliseconds: 30);

Duration _timerRemaining(TimerTask task) => task.paused ? task.timer.remaining : task.timer.currentRemaining();

double _timerFraction(TimerTask task) {
  final total = task.timer.duration ?? task.timer.remaining;
  if (total <= Duration.zero) return 0;
  return (_timerRemaining(task).inMilliseconds / total.inMilliseconds).clamp(0.0, 1.0);
}

String _timerTitle(TimerTask task) => task.timer.title.isEmpty ? 'Timer' : task.timer.title;

/// A pill or circle button that keeps its taps (the deck opens the task's own
/// card for taps anywhere else), lightens on hover and dips on press.
class _Button extends StatefulWidget {
  const _Button({
    required this.label,
    required this.onTap,
    required this.width,
    required this.height,
    required this.color,
    this.hoverColor,
    required this.child,
  });

  final String label;
  final VoidCallback onTap;
  final double width;
  final double height;
  final Color color;
  final Color? hoverColor;
  final Widget child;

  @override
  State<_Button> createState() => _ButtonState();
}

class _ButtonState extends State<_Button> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(widget.height / 2);
    final hover = widget.hoverColor ?? Color.lerp(widget.color, Colors.white, 0.14)!;
    return Semantics(
      button: true,
      label: widget.label,
      excludeSemantics: true,
      onTap: widget.onTap,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          onTapDown: (_) => setState(() => _pressed = true),
          onTapUp: (_) => setState(() => _pressed = false),
          onTapCancel: () => setState(() => _pressed = false),
          child: AnimatedScale(
            scale: _pressed ? 0.96 : 1.0,
            duration: Duration(milliseconds: _pressed ? 80 : 120),
            curve: Curves.easeOut,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              width: widget.width,
              height: widget.height,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: _hovered ? hover : widget.color, borderRadius: radius),
              child: widget.child,
            ),
          ),
        ),
      ),
    );
  }
}

class _TextButtonLabel extends StatelessWidget {
  const _TextButtonLabel(this.text, this.color, {this.fontSize = 12});

  final String text;
  final Color color;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          text,
          maxLines: 1,
          style: TextStyle(color: color, fontSize: fontSize, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }
}

/// The round Cancel button (a timer's), 30 px on the large cards and 28 px on
/// the slim row; hovering tints it toward critical.
class _CancelButton extends StatelessWidget {
  const _CancelButton({required this.dim, required this.onTap});

  final double dim;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return _Button(
      label: 'Cancel timer',
      width: dim,
      height: dim,
      color: DashColors.control,
      hoverColor: Color.alphaBlend(DashColors.critical.withValues(alpha: 0.18), DashColors.controlHover),
      onTap: onTap,
      child: Icon(Icons.close_rounded, size: dim >= 30 ? 16 : 14, color: DashColors.textPrimary),
    );
  }
}

/// A thin progress line: [track] white 12%, [color] fill, easing to new values.
class _Bar extends StatelessWidget {
  const _Bar({required this.fraction, required this.height, required this.color});

  final double fraction;
  final double height;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(height / 2),
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: fraction, end: fraction),
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOutCubic,
          builder: (context, value, _) => SizedBox(
            height: height,
            child: Stack(
              fit: StackFit.expand,
              children: [
                const ColoredBox(color: _barTrack),
                Align(
                  alignment: Alignment.centerLeft,
                  child: FractionallySizedBox(
                    widthFactor: value.clamp(0.0, 1.0),
                    heightFactor: 1,
                    child: ColoredBox(color: color),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A static hairline standing in for a progress bar on the stopwatch (it has
/// no end to count toward).
class _Hairline extends StatelessWidget {
  const _Hairline({required this.height});

  final double height;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(color: _hairline, borderRadius: BorderRadius.circular(height / 2)),
      child: SizedBox(height: height),
    );
  }
}

/// "·" between a title and a time, sized to match them.
class _Dot extends StatelessWidget {
  const _Dot(this.fontSize);

  final double fontSize;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Text(
        '·',
        maxLines: 1,
        style: TextStyle(color: DashColors.textSecondary, fontSize: fontSize, fontWeight: FontWeight.w600),
      ),
    );
  }
}

/// The muted "Paused" note next to a frozen time.
class _PausedNote extends StatelessWidget {
  const _PausedNote();

  @override
  Widget build(BuildContext context) {
    return const Flexible(
      child: Padding(
        padding: EdgeInsets.only(left: 6),
        child: Text(
          'Paused',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: DashColors.textMuted, fontSize: 11, fontWeight: FontWeight.w400, height: 13 / 11),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Timer tile

class _TimerTile extends StatelessWidget {
  const _TimerTile({required this.task, required this.size, required this.actions});

  final TimerTask task;
  final TileSize size;
  final DashboardActions actions;

  Color get _timeColor => task.paused ? DashColors.textSecondary : DashColors.textPrimary;

  Widget _time(TextStyle style) {
    return _Ticking(
      interval: _timerTick,
      enabled: !task.paused,
      builder: (_) => Text(formatTimerDuration(_timerRemaining(task)), maxLines: 1, style: style),
    );
  }

  Widget _bar(double height) {
    final color = task.paused ? DashColors.warning.withValues(alpha: _pausedOpacity) : DashColors.warning;
    return _Ticking(
      interval: _timerTick,
      enabled: !task.paused,
      builder: (_) => _Bar(fraction: _timerFraction(task), height: height, color: color),
    );
  }

  Widget _cancel(double dim) => _CancelButton(
    dim: dim,
    onTap: () {
      actions.onTimerCancel(task);
      actions.onInteraction();
    },
  );

  void _togglePause() {
    if (task.paused) {
      actions.onTimerResume(task);
    } else {
      actions.onTimerPause(task);
    }
    actions.onInteraction();
  }

  Widget _pausePill(double width) {
    return _Button(
      label: task.paused ? 'Resume timer' : 'Pause timer',
      width: width,
      height: 30,
      color: DashColors.warning,
      onTap: _togglePause,
      child: _TextButtonLabel(task.paused ? 'Resume' : 'Pause', Colors.black),
    );
  }

  Widget _pauseRound() {
    return _Button(
      label: task.paused ? 'Resume timer' : 'Pause timer',
      width: 28,
      height: 28,
      color: DashColors.warning,
      onTap: _togglePause,
      child: Icon(task.paused ? Icons.play_arrow_rounded : Icons.pause_rounded, size: 16, color: Colors.black),
    );
  }

  /// "Pasta · 00:01:30" (and "Paused" when frozen): the title gives way first.
  Widget _titleAndTime({required TextStyle titleStyle, required TextStyle timeStyle, required double dotSize}) {
    return Row(
      children: [
        Flexible(
          child: Text(_timerTitle(task), maxLines: 1, overflow: TextOverflow.ellipsis, style: titleStyle),
        ),
        _Dot(dotSize),
        _time(timeStyle),
        if (task.paused) const _PausedNote(),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    switch (size) {
      case TileSize.full:
        return Stack(
          fit: StackFit.expand,
          children: [
            Positioned(
              left: 12,
              right: 12,
              top: 12,
              height: 17,
              child: Row(
                children: [
                  const Icon(Icons.timer_outlined, size: 13, color: DashColors.warning),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      _timerTitle(task),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: DashType.titleLg.copyWith(color: DashColors.textSecondary),
                    ),
                  ),
                  if (task.paused) const _PausedNote(),
                ],
              ),
            ),
            Positioned(
              left: 12,
              right: 128,
              top: 32,
              height: 30,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: _time(DashType.heroClock.copyWith(color: _timeColor)),
              ),
            ),
            Positioned(
              right: 10,
              top: 26,
              child: Row(children: [_cancel(30), const SizedBox(width: 8), _pausePill(68)]),
            ),
            Positioned(left: 12, right: 12, top: 78, height: 4, child: _bar(4)),
          ],
        );
      case TileSize.primary:
        return Stack(
          fit: StackFit.expand,
          children: [
            const Positioned(left: 10, top: 14, child: Icon(Icons.timer_outlined, size: 14, color: DashColors.warning)),
            Positioned(
              left: 30,
              right: 118,
              top: 12,
              height: 18,
              child: _titleAndTime(
                titleStyle: DashType.primaryTimer,
                timeStyle: DashType.primaryTimer.copyWith(color: _timeColor),
                dotSize: 16,
              ),
            ),
            Positioned(
              right: 10,
              top: 8,
              child: Row(children: [_cancel(30), const SizedBox(width: 6), _pausePill(64)]),
            ),
            Positioned(left: 10, right: 10, top: 45, height: 3, child: _bar(3)),
          ],
        );
      case TileSize.secondary:
        final timeStyle = DashType.title.copyWith(
          color: task.paused ? DashColors.textSecondary : DashColors.warning,
          fontFeatures: _tabular,
        );
        return Stack(
          fit: StackFit.expand,
          children: [
            const Positioned(left: 10, top: 9, child: Icon(Icons.timer_outlined, size: 18, color: DashColors.warning)),
            Positioned(
              left: 34,
              right: 78,
              top: 3,
              height: 28,
              child: Align(
                alignment: Alignment.centerLeft,
                child: _titleAndTime(titleStyle: DashType.title, timeStyle: timeStyle, dotSize: 12),
              ),
            ),
            Positioned(
              right: 10,
              top: 3,
              child: Row(children: [_cancel(28), const SizedBox(width: 6), _pauseRound()]),
            ),
            Positioned(left: 10, right: 10, top: 35, height: 2, child: _bar(2)),
          ],
        );
    }
  }
}

// ---------------------------------------------------------------------------
// Stopwatch tile

class _StopwatchTile extends StatelessWidget {
  const _StopwatchTile({required this.task, required this.size, required this.actions});

  final StopwatchTask task;
  final TileSize size;
  final DashboardActions actions;

  int get _lapNumber => task.stopwatch.laps.length + 1;

  Widget _time(TextStyle style) {
    return _Ticking(
      interval: _stopwatchTick,
      builder: (_) => Text(formatStopwatchDuration(task.stopwatch.currentElapsed()), maxLines: 1, style: style),
    );
  }

  Widget _lapNote() {
    return Flexible(
      child: Padding(
        padding: const EdgeInsets.only(left: 8),
        child: Text('Lap $_lapNumber', maxLines: 1, overflow: TextOverflow.ellipsis, style: DashType.caption),
      ),
    );
  }

  void _run(Future<bool> Function() command) {
    // Fire and forget; a missing or failing native side must not surface as an
    // unhandled error from a button press.
    unawaited(command().catchError((Object _) => false));
    actions.onInteraction();
  }

  Widget _lapButton(double width, double height, {double fontSize = 12}) {
    return _Button(
      label: 'Lap',
      width: width,
      height: height,
      color: DashColors.control,
      hoverColor: DashColors.controlHover,
      onTap: () => _run(ClockAwarenessControl.lap),
      child: _TextButtonLabel('Lap', DashColors.textPrimary, fontSize: fontSize),
    );
  }

  Widget _stopButton(double width, double height) {
    return _Button(
      label: 'Stop stopwatch',
      width: width,
      height: height,
      color: DashColors.stopwatch,
      onTap: () => _run(ClockAwarenessControl.stop),
      // Black on this orange reads far better than white.
      child: _TextButtonLabel('Stop', Colors.black),
    );
  }

  Widget _stopRound() {
    return _Button(
      label: 'Stop stopwatch',
      width: 28,
      height: 28,
      color: DashColors.stopwatch,
      onTap: () => _run(ClockAwarenessControl.stop),
      child: const Icon(Icons.stop_rounded, size: 16, color: Colors.black),
    );
  }

  @override
  Widget build(BuildContext context) {
    switch (size) {
      case TileSize.full:
        return Stack(
          fit: StackFit.expand,
          children: [
            Positioned(
              left: 12,
              right: 12,
              top: 12,
              height: 17,
              child: Row(
                children: [
                  const Icon(Icons.av_timer, size: 13, color: DashColors.stopwatch),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      'Stopwatch',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: DashType.titleLg.copyWith(color: DashColors.textSecondary),
                    ),
                  ),
                  _lapNote(),
                ],
              ),
            ),
            Positioned(
              left: 12,
              right: 128,
              top: 32,
              height: 30,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: _time(DashType.heroClock),
              ),
            ),
            Positioned(
              right: 10,
              top: 26,
              child: Row(children: [_lapButton(52, 30), const SizedBox(width: 6), _stopButton(58, 30)]),
            ),
            const Positioned(left: 12, right: 12, top: 78, height: 2, child: _Hairline(height: 2)),
          ],
        );
      case TileSize.primary:
        return Stack(
          fit: StackFit.expand,
          children: [
            const Positioned(left: 10, top: 14, child: Icon(Icons.av_timer, size: 14, color: DashColors.stopwatch)),
            Positioned(
              left: 30,
              right: 118,
              top: 12,
              height: 18,
              child: Row(children: [_time(DashType.primaryTimer), _lapNote()]),
            ),
            Positioned(
              right: 10,
              top: 8,
              child: Row(children: [_lapButton(48, 30), const SizedBox(width: 6), _stopButton(54, 30)]),
            ),
          ],
        );
      case TileSize.secondary:
        return Stack(
          fit: StackFit.expand,
          children: [
            const Positioned(left: 10, top: 9, child: Icon(Icons.av_timer, size: 18, color: DashColors.stopwatch)),
            Positioned(
              left: 34,
              right: 90,
              top: 3,
              height: 28,
              child: Align(
                alignment: Alignment.centerLeft,
                child: Row(
                  children: [
                    _time(DashType.title.copyWith(color: DashColors.stopwatch, fontFeatures: _tabular)),
                    _lapNote(),
                  ],
                ),
              ),
            ),
            Positioned(
              right: 10,
              top: 3,
              child: Row(children: [_lapButton(44, 28, fontSize: 11.5), const SizedBox(width: 6), _stopRound()]),
            ),
            const Positioned(left: 10, right: 10, top: 35, height: 2, child: _Hairline(height: 2)),
          ],
        );
    }
  }
}

// ---------------------------------------------------------------------------
// Collapsed primary

/// A ring that fills clockwise from the top.
class _RingPainter extends CustomPainter {
  const _RingPainter({required this.fraction, required this.color});

  final double fraction;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 1.8;
    final rect = (Offset.zero & size).deflate(stroke / 2);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, 0, math.pi * 2, false, paint..color = _barTrack);
    final sweep = math.pi * 2 * fraction.clamp(0.0, 1.0);
    if (sweep > 0) canvas.drawArc(rect, -math.pi / 2, sweep, false, paint..color = color);
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.fraction != fraction || old.color != color;
}

class _CollapsedRow extends StatelessWidget {
  const _CollapsedRow({
    required this.width,
    required this.leading,
    required this.color,
    required this.label,
    required this.semantics,
    required this.time,
    this.paused = false,
  });

  final double width;
  final Widget leading;
  final Color color;
  final String label;
  final String semantics;
  final String time;
  final bool paused;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      key: const ValueKey('clock-collapsed'),
      width: width,
      height: 41,
      child: Material(
        type: MaterialType.transparency,
        child: Semantics(
          label: semantics,
          excludeSemantics: true,
          child: Row(
            children: [
              SizedBox(width: 15, height: 15, child: leading),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: DashType.title.copyWith(color: paused ? DashColors.textSecondary : DashColors.textPrimary),
                ),
              ),
              if (paused) ...[
                const Icon(Icons.pause_rounded, size: 10, color: DashColors.textSecondary),
                const SizedBox(width: 3),
              ],
              Text(
                time,
                maxLines: 1,
                style: TextStyle(
                  color: paused ? DashColors.textSecondary : color,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  fontFeatures: _tabular,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CollapsedTimer extends StatelessWidget {
  const _CollapsedTimer({required this.task, required this.width});

  final TimerTask task;
  final double width;

  @override
  Widget build(BuildContext context) {
    final title = _timerTitle(task);
    return _Ticking(
      interval: const Duration(milliseconds: 200),
      enabled: !task.paused,
      builder: (_) {
        final text = formatTimerDuration(_timerRemaining(task));
        final ringColor = task.paused ? DashColors.warning.withValues(alpha: _pausedOpacity) : DashColors.warning;
        return _CollapsedRow(
          width: width,
          leading: CustomPaint(painter: _RingPainter(fraction: _timerFraction(task), color: ringColor)),
          color: DashColors.warning,
          label: title,
          semantics: task.paused ? '$title, paused, $text remaining.' : '$title, $text remaining.',
          time: text,
          paused: task.paused,
        );
      },
    );
  }
}

class _CollapsedStopwatch extends StatelessWidget {
  const _CollapsedStopwatch({required this.task, required this.width});

  final StopwatchTask task;
  final double width;

  @override
  Widget build(BuildContext context) {
    return _Ticking(
      interval: _stopwatchTick,
      builder: (_) {
        final text = formatStopwatchDuration(task.stopwatch.currentElapsed());
        return _CollapsedRow(
          width: width,
          leading: const Icon(Icons.av_timer, size: 15, color: DashColors.stopwatch),
          color: DashColors.stopwatch,
          label: 'Stopwatch',
          semantics: 'Stopwatch, $text elapsed.',
          time: text,
        );
      },
    );
  }
}
