import 'dart:async';

import 'package:flutter/material.dart';

import '../shell/motion_widgets.dart';
import 'clock_awareness_provider.dart';
import 'dashboard_tasks.dart';
import 'duration_format.dart';

const Color _cardFill = Color(0xFF141416);
const Color _chipFill = Color(0xFF1C1C1E);
const Color _buttonFill = Color(0xFF27272A);
const Color _secondaryText = Color(0xFFA1A1AA);
const Color _timerAccent = Color(0xFFFF9F0A);
const Color _stopwatchAccent = Color(0xFFFF6933);
const Color _cardBorder = Color(0x14FFFFFF); // white 8%
const Color _chipBorder = Color(0x1AFFFFFF); // white 10%
const Color _barTrack = Color(0x24FFFFFF); // white 14%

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
  final radius = BorderRadius.circular(size == TileSize.full ? 16 : 14);
  return SizedBox(
    key: const ValueKey('clock-tile'),
    width: width,
    height: size.height,
    child: Material(
      type: MaterialType.transparency,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: _cardFill,
          borderRadius: radius,
          border: Border.all(color: _cardBorder),
        ),
        child: ClipRRect(borderRadius: radius, child: content),
      ),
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

/// The collapsed chip, 26 × 24: a timer or stopwatch glyph.
Widget clockChip(DashboardTask task) {
  final isTimer = task is TimerTask;
  return Container(
    key: const ValueKey('clock-chip'),
    width: 26,
    height: 24,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: _chipFill,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: _chipBorder),
    ),
    child: Icon(isTimer ? Icons.timer_outlined : Icons.av_timer, size: 14, color: isTimer ? _timerAccent : _stopwatchAccent),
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

class _Button extends StatelessWidget {
  const _Button({
    required this.label,
    required this.onTap,
    required this.width,
    required this.height,
    required this.color,
    required this.child,
  });

  final String label;
  final VoidCallback onTap;
  final double width;
  final double height;
  final Color color;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(height / 2);
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: PressFeedback(
        borderRadius: radius,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Container(
            width: width,
            height: height,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: color, borderRadius: radius),
            child: child,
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
        child: Text(text, maxLines: 1, style: TextStyle(color: color, fontSize: fontSize, fontWeight: FontWeight.w600)),
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(horizontal: 3),
      child: Text('\u00B7', maxLines: 1, style: TextStyle(color: _secondaryText, fontSize: 12)),
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({required this.fraction, required this.height, required this.color, this.radius = 0});

  final double fraction;
  final double height;
  final Color color;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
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
                  child: FractionallySizedBox(widthFactor: value.clamp(0.0, 1.0), heightFactor: 1, child: ColoredBox(color: color)),
                ),
              ],
            ),
          ),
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

  Widget _time(double fontSize, Color color) {
    return _Ticking(
      interval: _timerTick,
      enabled: !task.paused,
      builder: (_) => Text(
        formatTimerDuration(_timerRemaining(task)),
        maxLines: 1,
        style: TextStyle(color: color, fontSize: fontSize, fontWeight: FontWeight.w600, fontFeatures: _tabular),
      ),
    );
  }

  Widget _bar(double height, {double radius = 0}) {
    return _Ticking(
      interval: _timerTick,
      enabled: !task.paused,
      builder: (_) => _Bar(fraction: _timerFraction(task), height: height, color: _timerAccent, radius: radius),
    );
  }

  Widget _cancel(double dim) {
    return _Button(
      label: 'Cancel timer',
      width: dim,
      height: dim,
      color: _buttonFill,
      onTap: () {
        actions.onTimerCancel(task);
        actions.onInteraction();
      },
      child: Icon(Icons.close_rounded, size: dim >= 30 ? 16 : 14, color: Colors.white),
    );
  }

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
      color: _timerAccent,
      onTap: _togglePause,
      child: _TextButtonLabel(task.paused ? 'Resume' : 'Pause', Colors.black),
    );
  }

  Widget _pauseRound() {
    return _Button(
      label: task.paused ? 'Resume timer' : 'Pause timer',
      width: 28,
      height: 28,
      color: _timerAccent,
      onTap: _togglePause,
      child: Icon(task.paused ? Icons.play_arrow_rounded : Icons.pause_rounded, size: 16, color: Colors.black),
    );
  }

  Widget _titleAndTime({required double titleSize, required double timeSize, required Color timeColor}) {
    return Row(
      children: [
        Flexible(
          child: Text(
            _timerTitle(task),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: Colors.white, fontSize: titleSize, fontWeight: FontWeight.w500),
          ),
        ),
        const _Dot(),
        _time(timeSize, timeColor),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    switch (size) {
      case TileSize.full:
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                height: 30,
                child: Row(
                  children: [
                    const Icon(Icons.timer_outlined, size: 14, color: _timerAccent),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        _timerTitle(task),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: _secondaryText, fontSize: 12),
                      ),
                    ),
                    _cancel(30),
                    const SizedBox(width: 8),
                    _pausePill(68),
                  ],
                ),
              ),
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FittedBox(fit: BoxFit.scaleDown, child: _time(24, task.paused ? _secondaryText : Colors.white)),
                ),
              ),
              _bar(4, radius: 2),
            ],
          ),
        );
      case TileSize.primary:
        return Stack(
          fit: StackFit.expand,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              child: Row(
                children: [
                  const Icon(Icons.timer_outlined, size: 14, color: _timerAccent),
                  const SizedBox(width: 6),
                  Expanded(child: _titleAndTime(titleSize: 13, timeSize: 17, timeColor: task.paused ? _secondaryText : Colors.white)),
                  const SizedBox(width: 8),
                  _cancel(30),
                  const SizedBox(width: 6),
                  _pausePill(60),
                ],
              ),
            ),
            Positioned(left: 0, right: 0, bottom: 0, child: _bar(3)),
          ],
        );
      case TileSize.secondary:
        return Stack(
          fit: StackFit.expand,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              child: Row(
                children: [
                  const Icon(Icons.timer_outlined, size: 14, color: _timerAccent),
                  const SizedBox(width: 4),
                  Expanded(child: _titleAndTime(titleSize: 12, timeSize: 13, timeColor: task.paused ? _secondaryText : _timerAccent)),
                  const SizedBox(width: 4),
                  _cancel(28),
                  const SizedBox(width: 4),
                  _pauseRound(),
                ],
              ),
            ),
            Positioned(left: 0, right: 0, bottom: 0, child: _bar(2.5)),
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

  Widget _time(double fontSize, Color color) {
    return _Ticking(
      interval: _stopwatchTick,
      builder: (_) => Text(
        formatStopwatchDuration(task.stopwatch.currentElapsed()),
        maxLines: 1,
        style: TextStyle(color: color, fontSize: fontSize, fontWeight: FontWeight.w600, fontFeatures: _tabular),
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
      color: _buttonFill,
      onTap: () => _run(ClockAwarenessControl.lap),
      child: _TextButtonLabel('Lap', Colors.white, fontSize: fontSize),
    );
  }

  Widget _stopButton(double width, double height, {double fontSize = 12}) {
    return _Button(
      label: 'Stop stopwatch',
      width: width,
      height: height,
      color: _stopwatchAccent,
      onTap: () => _run(ClockAwarenessControl.stop),
      // Black on this orange reads far better than white.
      child: _TextButtonLabel('Stop', Colors.black, fontSize: fontSize),
    );
  }

  @override
  Widget build(BuildContext context) {
    switch (size) {
      case TileSize.full:
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                height: 30,
                child: Row(
                  children: [
                    const Icon(Icons.av_timer, size: 14, color: _stopwatchAccent),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Stopwatch · Lap $_lapNumber',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: _secondaryText, fontSize: 11),
                      ),
                    ),
                    _lapButton(52, 30),
                    const SizedBox(width: 6),
                    _stopButton(58, 30),
                  ],
                ),
              ),
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FittedBox(fit: BoxFit.scaleDown, child: _time(24, Colors.white)),
                ),
              ),
            ],
          ),
        );
      case TileSize.primary:
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          child: Row(
            children: [
              const Icon(Icons.av_timer, size: 14, color: _stopwatchAccent),
              const SizedBox(width: 6),
              Expanded(
                child: Row(
                  children: [
                    _time(17, Colors.white),
                    const _Dot(),
                    Flexible(
                      child: Text(
                        'Lap $_lapNumber',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: _secondaryText, fontSize: 12),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              _lapButton(48, 30),
              const SizedBox(width: 6),
              _stopButton(52, 30),
            ],
          ),
        );
      case TileSize.secondary:
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          child: Row(
            children: [
              const Icon(Icons.av_timer, size: 14, color: _stopwatchAccent),
              const SizedBox(width: 4),
              Expanded(
                child: Row(
                  children: [
                    _time(13, _stopwatchAccent),
                    const _Dot(),
                    Flexible(
                      child: Text(
                        'Lap $_lapNumber',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: _secondaryText, fontSize: 12),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 4),
              _lapButton(42, 28, fontSize: 11),
              const SizedBox(width: 4),
              _stopButton(46, 28, fontSize: 11),
            ],
          ),
        );
    }
  }
}

// ---------------------------------------------------------------------------
// Collapsed primary

class _CollapsedRow extends StatelessWidget {
  const _CollapsedRow({
    required this.width,
    required this.icon,
    required this.color,
    required this.label,
    required this.semantics,
    required this.time,
  });

  final double width;
  final IconData icon;
  final Color color;
  final String label;
  final String semantics;
  final Widget time;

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
              Icon(icon, size: 16, color: color),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w500),
                ),
              ),
              time,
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
        return _CollapsedRow(
          width: width,
          icon: Icons.timer_outlined,
          color: _timerAccent,
          label: title,
          semantics: '$title, $text remaining.',
          time: Text(
            text,
            maxLines: 1,
            style: const TextStyle(color: _timerAccent, fontSize: 12, fontWeight: FontWeight.w600, fontFeatures: _tabular),
          ),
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
          icon: Icons.av_timer,
          color: _stopwatchAccent,
          label: 'Stopwatch',
          semantics: 'Stopwatch, $text elapsed.',
          time: Text(
            text,
            maxLines: 1,
            style: const TextStyle(color: _stopwatchAccent, fontSize: 12, fontWeight: FontWeight.w600, fontFeatures: _tabular),
          ),
        );
      },
    );
  }
}
