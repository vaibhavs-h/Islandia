import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../shell/motion_widgets.dart';
import 'byte_size_format.dart';
import 'dashboard_tasks.dart';
import 'dashboard_tokens.dart';
import 'download_activity.dart' show completedDetailLine, completedSizeText;
import 'download_provider.dart';

const Color _track = Color(0x1FFFFFFF); // white 12%
const Duration _ease = Duration(milliseconds: 250);

/// How long a finished download is held before it folds away; the hairline
/// along its bottom edge depletes over exactly this long.
const Duration downloadDoneHold = Duration(seconds: 5);

/// A transfer ([DownloadTask]) or a just-finished one ([DownloadDoneTask]) as
/// a tile of the given [size] and [width].
Widget downloadTile(DashboardTask task, TileSize size, double width, DashboardActions actions) {
  return switch (task) {
    DownloadTask t => _InProgressTile(transfer: t.transfer, size: size, width: width, actions: actions),
    DownloadDoneTask t => _DoneTile(task: t, size: size, width: width, actions: actions),
    _ => SizedBox(width: width, height: size.height),
  };
}

/// The collapsed pill's primary slot, [width] px wide (225, 174 or 146).
Widget downloadCollapsedPrimary(DashboardTask task, double width) {
  return switch (task) {
    DownloadTask t => _CollapsedProgress(transfer: t.transfer, width: width),
    DownloadDoneTask t => _CollapsedDone(name: t.name, width: width),
    _ => SizedBox(width: width, height: 41),
  };
}

/// The collapsed chip: a 15 px progress ring (or a charging-green check when
/// finished) on the chip fill, 26 × 25.
Widget downloadChip(DashboardTask task) {
  final Widget content = switch (task) {
    DownloadTask t => _Ring(
      size: 15,
      strokeWidth: 2,
      fraction: t.transfer.isIndeterminate ? null : t.transfer.fraction,
      paused: t.transfer.isPaused,
    ),
    DownloadDoneTask _ => const CheckPop(size: 15, circleColor: DashColors.charging, checkColor: Colors.white),
    _ => const SizedBox.shrink(),
  };
  return Container(
    width: 26,
    height: 25,
    alignment: Alignment.center,
    decoration: BoxDecoration(color: DashColors.chip, borderRadius: BorderRadius.circular(12.5)),
    child: content,
  );
}

// ── Shared helpers ──────────────────────────────────────────────────────────

/// Whole percent, rounded down — 99.6% must read 99%, never 100%.
int _percent(double fraction) => (fraction * 100 + 1e-9).floor().clamp(0, 100);

String _verb(TransferOperation operation) {
  return switch (operation) {
    TransferOperation.downloading => 'Downloading',
    TransferOperation.receiving => 'Receiving',
    TransferOperation.copying => 'Copying',
    TransferOperation.uploading => 'Uploading',
    TransferOperation.decompressing => 'Extracting',
    TransferOperation.compressing => 'Compressing',
    TransferOperation.duplicating => 'Duplicating',
    TransferOperation.other => 'Transferring',
  };
}

String _pastTense(TransferOperation operation) {
  return switch (operation) {
    TransferOperation.downloading || TransferOperation.receiving => 'Downloaded',
    TransferOperation.copying || TransferOperation.duplicating => 'Copied',
    TransferOperation.uploading => 'Uploaded',
    TransferOperation.decompressing => 'Extracted',
    TransferOperation.compressing => 'Compressed',
    TransferOperation.other => 'Done',
  };
}

IconData _icon(TransferOperation operation) {
  return switch (operation) {
    TransferOperation.downloading || TransferOperation.receiving => Icons.arrow_downward,
    TransferOperation.uploading => Icons.arrow_upward,
    TransferOperation.copying || TransferOperation.duplicating => Icons.copy_all,
    TransferOperation.decompressing || TransferOperation.compressing => Icons.folder_zip,
    TransferOperation.other => Icons.swap_vert,
  };
}

/// "142 of 220 MB": both figures in the total's unit, no decimals once the
/// total is three digits.
String _compactBytes(int done, int total) {
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  var unit = 0;
  var scale = 1.0;
  while (total / scale >= 1024 && unit < units.length - 1) {
    scale *= 1024;
    unit++;
  }
  final digits = total / scale >= 100 || unit == 0 ? 0 : 1;
  return '${(done / scale).toStringAsFixed(digits)} of ${(total / scale).toStringAsFixed(digits)} ${units[unit]}';
}

TextStyle _tabular(TextStyle style) => style.copyWith(fontFeatures: const [FontFeature.tabularFigures()]);

BorderRadius _radiusFor(BuildContext context, TileSize size) =>
    TileCorners.of(context, base: size == TileSize.full ? 12 : 10);

/// The tile's own surface: [DashSurface] (card fill, lit hairline, optional
/// ambient wash / rim), clipped to its corners, with [children] positioned in
/// a Stack. The size comes from [size] and [width].
class _Frame extends StatelessWidget {
  const _Frame({
    required this.width,
    required this.size,
    required this.children,
    this.semanticsLabel,
    this.ambient,
    this.borderColor,
  });

  final double width;
  final TileSize size;
  final List<Widget> children;
  final String? semanticsLabel;
  final Color? ambient;
  final Color? borderColor;

  @override
  Widget build(BuildContext context) {
    final radius = _radiusFor(context, size);
    return Semantics(
      container: true,
      label: semanticsLabel,
      child: DashSurface(
        radius: radius,
        ambient: ambient,
        borderColor: borderColor,
        width: width,
        height: size.height,
        child: ClipRRect(
          borderRadius: radius,
          child: Stack(fit: StackFit.expand, children: children),
        ),
      ),
    );
  }
}

/// A horizontal progress bar (track white 12%, rounded) with the fill eased
/// over 250 ms. A null [fraction] is a transfer of unknown size: a segment
/// sweeps across the track (still, once [still]).
class _Bar extends StatefulWidget {
  const _Bar({super.key, required this.fraction, required this.height, required this.color, this.still = false});

  final double? fraction;
  final double height;
  final Color color;
  final bool still;

  @override
  State<_Bar> createState() => _BarState();
}

class _BarState extends State<_Bar> with SingleTickerProviderStateMixin {
  late final AnimationController _sweep = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );

  bool get _sweeping => widget.fraction == null && !widget.still;

  @override
  void initState() {
    super.initState();
    if (_sweeping) _sweep.repeat();
  }

  @override
  void didUpdateWidget(_Bar old) {
    super.didUpdateWidget(old);
    if (_sweeping && !_sweep.isAnimating) {
      _sweep.repeat();
    } else if (!_sweeping && _sweep.isAnimating) {
      _sweep.stop();
    }
  }

  @override
  void dispose() {
    _sweep.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final f = widget.fraction;
    final Widget body = f == null
        ? LayoutBuilder(
            builder: (context, box) {
              final segment = box.maxWidth * 0.36;
              return AnimatedBuilder(
                animation: _sweep,
                builder: (context, _) {
                  final x = widget.still ? 0.0 : -segment + (box.maxWidth + segment) * _sweep.value;
                  return Stack(
                    children: [
                      Positioned(
                        left: x,
                        top: 0,
                        bottom: 0,
                        width: segment,
                        child: ColoredBox(color: widget.color),
                      ),
                    ],
                  );
                },
              );
            },
          )
        : TweenAnimationBuilder<double>(
            tween: Tween<double>(end: f.clamp(0.0, 1.0)),
            duration: _ease,
            curve: Curves.easeOutCubic,
            builder: (context, value, _) => Align(
              alignment: Alignment.centerLeft,
              child: FractionallySizedBox(
                widthFactor: value,
                heightFactor: 1,
                child: ColoredBox(color: widget.color),
              ),
            ),
          );
    return RepaintBoundary(
      child: SizedBox(
        height: widget.height,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(widget.height / 2),
          child: ColoredBox(color: _track, child: body),
        ),
      ),
    );
  }
}

/// A circular progress ring, eased over 250 ms. A null [fraction] draws a
/// short arc that rotates (held still while [paused]).
class _Ring extends StatefulWidget {
  const _Ring({required this.size, required this.strokeWidth, required this.fraction, this.paused = false});

  final double size;
  final double strokeWidth;
  final double? fraction;
  final bool paused;

  @override
  State<_Ring> createState() => _RingState();
}

class _RingState extends State<_Ring> with SingleTickerProviderStateMixin {
  late final AnimationController _spin = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100));

  bool get _spinning => widget.fraction == null && !widget.paused;

  @override
  void initState() {
    super.initState();
    if (_spinning) _spin.repeat();
  }

  @override
  void didUpdateWidget(_Ring old) {
    super.didUpdateWidget(old);
    if (_spinning && !_spin.isAnimating) {
      _spin.repeat();
    } else if (!_spinning && _spin.isAnimating) {
      _spin.stop();
    }
  }

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final f = widget.fraction;
    final color = DashColors.download.withValues(alpha: widget.paused ? 0.4 : 1);
    return RepaintBoundary(
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: f == null
            ? AnimatedBuilder(
                animation: _spin,
                builder: (context, _) => CustomPaint(
                  painter: _RingPainter(
                    value: 0.28,
                    start: -math.pi / 2 + _spin.value * math.pi * 2,
                    color: color,
                    strokeWidth: widget.strokeWidth,
                  ),
                ),
              )
            : TweenAnimationBuilder<double>(
                tween: Tween<double>(end: f.clamp(0.0, 1.0)),
                duration: _ease,
                curve: Curves.easeOutCubic,
                builder: (context, value, _) => CustomPaint(
                  painter: _RingPainter(value: value, color: color, strokeWidth: widget.strokeWidth),
                ),
              ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter({required this.value, required this.color, required this.strokeWidth, this.start = -math.pi / 2});

  final double value;
  final Color color;
  final double strokeWidth;
  final double start;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(strokeWidth / 2);
    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..color = _track;
    canvas.drawOval(rect, track);
    if (value <= 0) return;
    final arc = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..color = color;
    canvas.drawArc(rect, start, math.pi * 2 * value.clamp(0.0, 1.0), false, arc);
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.value != value || old.color != color || old.strokeWidth != strokeWidth || old.start != start;
}

/// The Finder file-type icon for the file, by extension; a plain glyph until
/// (or unless) it loads.
class _FileIcon extends StatelessWidget {
  const _FileIcon({required this.fileName, required this.fallback, required this.size});

  final String fileName;
  final IconData fallback;
  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: fileName.isEmpty
          ? Icon(fallback, color: Colors.white70, size: size * 0.7)
          : FutureBuilder<Uint8List?>(
              key: ValueKey('dashboard-file-icon-$fileName'),
              future: DownloadControl.fileIcon(fileName),
              builder: (context, snapshot) {
                final bytes = snapshot.data;
                if (bytes == null) {
                  return Icon(fallback, color: Colors.white70, size: size * 0.7);
                }
                return Image.memory(bytes, width: size, height: size, gaplessPlayback: true);
              },
            ),
    );
  }
}

/// A round pause / resume / cancel button. The fill is [fill] (default the
/// control grey), [hoverFill] under the pointer; [hoverTint] blends a color at
/// 18% over the hover fill (cancel goes red). Pressing nudges it to 0.94.
class _RoundButton extends StatefulWidget {
  const _RoundButton({
    super.key,
    required this.size,
    required this.icon,
    required this.label,
    required this.onTap,
    this.fill = DashColors.control,
    this.hoverFill = DashColors.controlHover,
    this.iconColor = Colors.white,
    this.hoverTint,
  });

  final double size;
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color fill;
  final Color hoverFill;
  final Color iconColor;
  final Color? hoverTint;

  @override
  State<_RoundButton> createState() => _RoundButtonState();
}

class _RoundButtonState extends State<_RoundButton> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final tint = widget.hoverTint;
    final hovered = tint != null ? Color.alphaBlend(tint.withValues(alpha: 0.18), widget.fill) : widget.hoverFill;
    return Semantics(
      container: true,
      button: true,
      label: widget.label,
      excludeSemantics: true,
      onTap: widget.onTap,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (_) => setState(() => _pressed = true),
          onPointerUp: (_) => setState(() => _pressed = false),
          onPointerCancel: (_) => setState(() => _pressed = false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onTap,
            child: AnimatedScale(
              scale: _pressed ? 0.94 : 1,
              duration: Duration(milliseconds: _pressed ? 80 : 120),
              curve: Curves.easeOut,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 120),
                curve: Curves.easeOut,
                width: widget.size,
                height: widget.size,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: _hovered ? hovered : widget.fill, shape: BoxShape.circle),
                child: Icon(widget.icon, color: widget.iconColor, size: widget.size >= 30 ? 17 : 15),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// "Show in Finder": a translucent pill (white 12% fill, 16% hairline).
class _FinderButton extends StatelessWidget {
  const _FinderButton({required this.width, required this.height, required this.onTap});

  final double width;
  final double height;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return PressFeedback(
      borderRadius: BorderRadius.circular(height / 2),
      child: Semantics(
        container: true,
        button: true,
        label: 'Show in Finder',
        excludeSemantics: true,
        onTap: onTap,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            key: const ValueKey('dashboard-tile-show-in-finder'),
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: Container(
              width: width,
              height: height,
              padding: const EdgeInsets.symmetric(horizontal: 6),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: const Color(0x1FFFFFFF),
                borderRadius: BorderRadius.circular(height / 2),
                border: Border.all(color: const Color(0x29FFFFFF)),
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text('Show in Finder', maxLines: 1, softWrap: false, style: DashType.body),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ── In progress ─────────────────────────────────────────────────────────────

class _InProgressTile extends StatelessWidget {
  const _InProgressTile({required this.transfer, required this.size, required this.width, required this.actions});

  final DownloadTransfer transfer;
  final TileSize size;
  final double width;
  final DashboardActions actions;

  DownloadTransfer get t => transfer;

  double? get _fraction => t.isIndeterminate ? null : t.fraction;

  /// The pause/resume and cancel buttons the transfer supports, in order.
  List<Widget> _buttons(double button) {
    return [
      if (t.isPausable)
        _RoundButton(
          key: const ValueKey('dashboard-tile-pause-resume'),
          size: button,
          icon: t.isPaused ? Icons.play_arrow_rounded : Icons.pause_rounded,
          label: t.isPaused ? 'Resume download' : 'Pause download',
          // Paused: a high-contrast Resume (accent circle, dark glyph).
          fill: t.isPaused ? DashColors.download : DashColors.control,
          hoverFill: t.isPaused ? const Color(0xFF6FCFF9) : DashColors.controlHover,
          iconColor: t.isPaused ? const Color(0xFF04141D) : Colors.white,
          onTap: () {
            if (t.isPaused) {
              DownloadControl.resume(t.id);
            } else {
              DownloadControl.pause(t.id);
            }
            actions.onInteraction();
          },
        ),
      if (t.isCancellable)
        _RoundButton(
          key: const ValueKey('dashboard-tile-cancel'),
          size: button,
          icon: Icons.close_rounded,
          label: 'Cancel download',
          hoverTint: DashColors.critical,
          onTap: () {
            DownloadControl.cancel(t.id);
            actions.onInteraction();
          },
        ),
    ];
  }

  Widget _buttonRow(double button, double gap) {
    final buttons = _buttons(button);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < buttons.length; i++) ...[if (i > 0) SizedBox(width: gap), buttons[i]],
      ],
    );
  }

  double _buttonsWidth(double button, double gap) {
    final n = _buttons(button).length;
    return n == 0 ? 0 : n * button + (n - 1) * gap;
  }

  /// "64% · 142.0 MB of 220.0 MB", "Paused · 64% · …", "Downloading · Unknown size".
  Widget _meta(TextStyle base, {required bool compact}) {
    final f = _fraction;
    final paused = t.isPaused;
    final accent = paused ? DashColors.textSecondary : DashColors.download;
    final spans = <InlineSpan>[];
    void sep() {
      if (spans.isNotEmpty) spans.add(const TextSpan(text: ' · '));
    }

    if (paused) {
      spans.add(
        const TextSpan(
          text: 'Paused',
          style: TextStyle(color: DashColors.textMuted),
        ),
      );
    }
    if (f == null) {
      sep();
      spans.add(TextSpan(text: '${_verb(t.operation)} · Unknown size'));
    } else {
      if (!compact) {
        sep();
        spans.add(
          TextSpan(
            text: '${_percent(f)}%',
            style: TextStyle(color: accent, fontWeight: FontWeight.w600),
          ),
        );
      }
      if (t.hasByteSizes) {
        sep();
        final total = t.totalUnits!;
        final done = t.completedUnits!.clamp(0, total);
        spans.add(
          TextSpan(text: compact ? _compactBytes(done, total) : '${formatByteSize(done)} of ${formatByteSize(total)}'),
        );
      }
    }
    return Text.rich(
      TextSpan(children: spans),
      maxLines: 1,
      softWrap: false,
      overflow: TextOverflow.ellipsis,
      style: _tabular(base.copyWith(color: DashColors.textSecondary)),
    );
  }

  Widget _bar({required double height}) => _Bar(
    key: const ValueKey('dashboard-tile-bar'),
    fraction: _fraction,
    height: height,
    color: DashColors.download.withValues(alpha: t.isPaused ? 0.4 : 1),
    still: t.isPaused,
  );

  @override
  Widget build(BuildContext context) {
    final f = _fraction;
    final label =
        '${_verb(t.operation)} ${t.name}${t.isPaused ? ', paused' : ''}${f == null ? '' : ', ${_percent(f)} percent'}.';
    final accent = t.isPaused ? DashColors.textSecondary : DashColors.download;

    switch (size) {
      case TileSize.full:
        final bw = _buttonsWidth(30, 6);
        final textRight = bw == 0 ? 12.0 : 12 + bw + 10;
        return _Frame(
          width: width,
          size: size,
          semanticsLabel: label,
          children: [
            Positioned(
              left: 12,
              top: 16,
              child: _FileIcon(fileName: t.name, fallback: _icon(t.operation), size: 42),
            ),
            Positioned(
              left: 64,
              right: textRight,
              top: 20,
              child: Text(t.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: DashType.titleLg),
            ),
            Positioned(left: 64, right: textRight, top: 40, child: _meta(DashType.body, compact: false)),
            if (bw > 0) Positioned(right: 12, top: 22, child: _buttonRow(30, 6)),
            Positioned(left: 12, right: 12, top: 78, height: 4, child: _bar(height: 4)),
          ],
        );
      case TileSize.primary:
        final bw = _buttonsWidth(30, 6);
        final textRight = bw == 0 ? 10.0 : 10 + bw + 8;
        return _Frame(
          width: width,
          size: size,
          semanticsLabel: label,
          children: [
            Positioned(
              left: 10,
              top: 8,
              child: _FileIcon(fileName: t.name, fallback: _icon(t.operation), size: 28),
            ),
            Positioned(
              left: 46,
              right: textRight,
              top: 7,
              child: Row(
                children: [
                  Flexible(
                    child: Text(t.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: DashType.title),
                  ),
                  if (f != null)
                    Text(
                      ' · ${_percent(f)}%',
                      maxLines: 1,
                      softWrap: false,
                      style: _tabular(DashType.title.copyWith(color: accent)),
                    ),
                ],
              ),
            ),
            Positioned(left: 46, right: textRight, top: 25, child: _meta(DashType.caption, compact: true)),
            if (bw > 0) Positioned(right: 10, top: 9, child: _buttonRow(30, 6)),
            Positioned(left: 10, right: 10, top: 45, height: 3, child: _bar(height: 3)),
          ],
        );
      case TileSize.secondary:
        final bw = _buttonsWidth(28, 4);
        final textRight = bw == 0 ? 10.0 : 10 + bw + 8;
        return _Frame(
          width: width,
          size: size,
          semanticsLabel: label,
          children: [
            Positioned(
              left: 10,
              top: 8,
              child: _FileIcon(fileName: t.name, fallback: _icon(t.operation), size: 18),
            ),
            Positioned(
              left: 36,
              right: textRight,
              top: 0,
              height: 34,
              child: Row(
                children: [
                  Flexible(
                    child: Text(t.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: DashType.title),
                  ),
                  if (t.isPaused)
                    Text(
                      ' · Paused',
                      maxLines: 1,
                      softWrap: false,
                      style: DashType.title.copyWith(color: DashColors.textMuted),
                    )
                  else if (f != null)
                    Text(
                      ' · ${_percent(f)}%',
                      maxLines: 1,
                      softWrap: false,
                      style: _tabular(DashType.title.copyWith(color: accent)),
                    ),
                ],
              ),
            ),
            if (bw > 0) Positioned(right: 10, top: 3, child: _buttonRow(28, 4)),
            Positioned(left: 10, right: 10, top: 35, height: 2, child: _bar(height: 2)),
          ],
        );
    }
  }
}

// ── Finished ────────────────────────────────────────────────────────────────

class _DoneTile extends StatefulWidget {
  const _DoneTile({required this.task, required this.size, required this.width, required this.actions});

  final DownloadDoneTask task;
  final TileSize size;
  final double width;
  final DashboardActions actions;

  @override
  State<_DoneTile> createState() => _DoneTileState();
}

class _DoneTileState extends State<_DoneTile> with SingleTickerProviderStateMixin {
  /// 0 → 1 over [downloadDoneHold]; the bottom hairline is `1 - value` wide.
  late final AnimationController _hold = AnimationController(vsync: this, duration: downloadDoneHold)..forward();

  DownloadDoneTask get task => widget.task;

  @override
  void dispose() {
    _hold.dispose();
    super.dispose();
  }

  void _hover(bool hovering) {
    if (hovering) {
      _hold.stop();
    } else if (!_hold.isCompleted) {
      _hold.forward();
    }
    widget.actions.onDownloadDoneHover(task, hovering);
  }

  void _reveal() {
    final p = task.path;
    if (p != null) DownloadControl.reveal(p);
    widget.actions.onInteraction();
    // Done with it: let the finished tile fold away now.
    widget.actions.onDownloadDoneDismiss(task);
  }

  @override
  Widget build(BuildContext context) {
    final size = widget.size;
    final past = _pastTense(task.operation);
    final bytes = task.sizeBytes;
    final label = '${bytes == null ? past : '$past · ${completedSizeText(bytes)}'}. ${task.name}.';
    // "220.0 MB · ZIP Archive" (the slim row keeps just the size).
    final sizeText = bytes == null ? null : completedSizeText(bytes);
    final detail = size == TileSize.secondary
        ? (sizeText ?? past)
        : (completedDetailLine(sizeBytes: bytes, kind: task.kindDescription) ?? past);
    final hasButton = task.path != null;

    final (double circle, double pad, double barHeight) = switch (size) {
      TileSize.full => (32, 12, 3),
      TileSize.primary => (26, 10, 3),
      TileSize.secondary => (20, 10, 2),
    };
    final finderW = size == TileSize.full ? 104.0 : 96.0;
    final finderH = size == TileSize.full ? 30.0 : 28.0;
    final textRight = hasButton ? pad + finderW + 8 : pad;
    final check = CheckPop(size: circle, circleColor: DashColors.charging, checkColor: Colors.white);

    final List<Widget> content = switch (size) {
      TileSize.full => [
        Positioned(left: pad, top: 21, child: check),
        Positioned(
          left: 56,
          right: textRight,
          top: 20,
          child: Text(task.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: DashType.titleLg),
        ),
        Positioned(
          left: 56,
          right: textRight,
          top: 40,
          child: Text(detail, maxLines: 1, overflow: TextOverflow.ellipsis, style: DashType.caption),
        ),
        if (hasButton) Positioned(right: pad, top: 22, child: _finder(finderW, finderH)),
      ],
      TileSize.primary => [
        Positioned(left: pad, top: 13, child: check),
        Positioned(
          left: 44,
          right: textRight,
          top: 7,
          child: Text(task.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: DashType.title),
        ),
        Positioned(
          left: 44,
          right: textRight,
          top: 25,
          child: Text(detail, maxLines: 1, overflow: TextOverflow.ellipsis, style: DashType.caption),
        ),
        if (hasButton) Positioned(right: pad, top: 12, child: _finder(finderW, finderH)),
      ],
      TileSize.secondary => [
        Positioned(left: pad, top: 7, child: check),
        Positioned(
          left: 36,
          right: textRight,
          top: 0,
          height: 36,
          child: Row(
            children: [
              Flexible(
                child: Text(task.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: DashType.title),
              ),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 76),
                child: Text(
                  ' · $detail',
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                  style: _tabular(DashType.body.copyWith(color: DashColors.textSecondary)),
                ),
              ),
            ],
          ),
        ),
        if (hasButton) Positioned(right: pad, top: 4, child: _finder(finderW, finderH)),
      ],
    };

    return MouseRegion(
      onEnter: (_) => _hover(true),
      onExit: (_) => _hover(false),
      child: _Frame(
        width: widget.width,
        size: size,
        semanticsLabel: label,
        ambient: DashColors.charging,
        borderColor: DashColors.charging.withValues(alpha: 0.3),
        children: [
          ...content,
          // The hold timer: depletes right to left over [downloadDoneHold].
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: _hold,
                builder: (context, _) => Align(
                  alignment: Alignment.bottomLeft,
                  child: FractionallySizedBox(
                    key: const ValueKey('dashboard-tile-hold'),
                    widthFactor: 1 - _hold.value,
                    child: SizedBox(
                      height: barHeight,
                      child: const ColoredBox(color: DashColors.charging),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _finder(double w, double h) => _FinderButton(width: w, height: h, onTap: _reveal);
}

// ── Collapsed pill ──────────────────────────────────────────────────────────

class _CollapsedProgress extends StatelessWidget {
  const _CollapsedProgress({required this.transfer, required this.width});

  final DownloadTransfer transfer;
  final double width;

  @override
  Widget build(BuildContext context) {
    final f = transfer.isIndeterminate ? null : transfer.fraction;
    final paused = transfer.isPaused;
    final textColor = paused ? DashColors.textSecondary : DashColors.textPrimary;
    return SizedBox(
      width: width,
      height: 41,
      child: Semantics(
        label:
            '${transfer.name}, ${paused
                ? 'paused'
                : f == null
                ? 'in progress'
                : '${_percent(f)} percent'}.',
        excludeSemantics: true,
        child: Row(
          children: [
            _Ring(size: 16, strokeWidth: 2.2, fraction: f, paused: paused),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                transfer.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: DashType.title.copyWith(color: textColor),
              ),
            ),
            if (paused) ...[
              const SizedBox(width: 6),
              const Icon(Icons.pause_rounded, size: 10, color: DashColors.textSecondary),
            ],
            if (f != null) ...[
              const SizedBox(width: 6),
              Text(
                '${_percent(f)}%',
                maxLines: 1,
                softWrap: false,
                style: _tabular(
                  DashType.title.copyWith(color: paused ? DashColors.textSecondary : DashColors.download),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CollapsedDone extends StatelessWidget {
  const _CollapsedDone({required this.name, required this.width});

  final String name;
  final double width;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      height: 41,
      child: Semantics(
        label: 'Finished. $name.',
        excludeSemantics: true,
        child: Row(
          children: [
            const CheckPop(size: 16, circleColor: DashColors.charging, checkColor: Colors.white),
            const SizedBox(width: 8),
            Expanded(
              child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: DashType.title),
            ),
            const SizedBox(width: 6),
            Text(
              'Done',
              maxLines: 1,
              softWrap: false,
              style: DashType.body.copyWith(color: DashColors.charging, fontWeight: FontWeight.w600),
            ),
          ],
        ),
      ),
    );
  }
}
