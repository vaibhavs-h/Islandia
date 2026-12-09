import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../shell/motion_widgets.dart';
import 'byte_size_format.dart';
import 'dashboard_tasks.dart';
import 'download_activity.dart' show completedSizeText;
import 'download_provider.dart';

// ── Palette (matches the dashboard cards) ───────────────────────────────────
const Color _cardFill = Color(0xFF141416);
const Color _chipFill = Color(0xFF1C1C1E);
const Color _buttonFill = Color(0xFF27272A);
const Color _secondaryText = Color(0xFFA1A1AA);
const Color _mutedText = Color(0xFF8E8E93);
const Color _accent = Color(0xFF38BDF8);
const Color _green = Color(0xFF30D158);
const Color _red = Color(0xFFFF453A);

const Color _cardBorder = Color.fromRGBO(255, 255, 255, 0.08);
const Color _chipBorder = Color.fromRGBO(255, 255, 255, 0.10);
const Color _track = Color.fromRGBO(255, 255, 255, 0.14);

const Duration _ease = Duration(milliseconds: 250);

/// A transfer ([DownloadTask]) or a just-finished one ([DownloadDoneTask]) as
/// a tile of the given [size] and [width].
Widget downloadTile(DashboardTask task, TileSize size, double width, DashboardActions actions) {
  return switch (task) {
    DownloadTask t => _InProgressTile(transfer: t.transfer, size: size, width: width, actions: actions),
    DownloadDoneTask t => MouseRegion(
      onEnter: (_) => actions.onDownloadDoneHover(t, true),
      onExit: (_) => actions.onDownloadDoneHover(t, false),
      child: _DoneTile(task: t, size: size, width: width, actions: actions),
    ),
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

/// The collapsed chip: a progress ring (or a green check when finished),
/// 26 × 24.
Widget downloadChip(DashboardTask task) {
  final Widget content = switch (task) {
    DownloadTask t => _Ring(
      size: 14,
      strokeWidth: 2,
      fraction: t.transfer.isIndeterminate ? null : t.transfer.fraction,
      paused: t.transfer.isPaused,
    ),
    DownloadDoneTask _ => const CheckPop(size: 14, circleColor: _green, checkColor: Colors.white),
    _ => const SizedBox.shrink(),
  };
  return Container(
    width: 26,
    height: 24,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: _chipFill,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: _chipBorder),
    ),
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

/// Per-size measurements of a tile.
class _Dims {
  const _Dims({
    required this.padH,
    required this.padV,
    required this.icon,
    required this.doneIcon,
    required this.button,
    required this.bar,
    required this.radius,
    required this.finderW,
    required this.finderH,
  });

  final double padH;
  final double padV;
  final double icon;
  final double doneIcon;
  final double button;
  final double bar;
  final double radius;
  final double finderW;
  final double finderH;

  static const _Dims full = _Dims(
    padH: 12,
    padV: 10,
    icon: 40,
    doneIcon: 32,
    button: 30,
    bar: 4,
    radius: 16,
    finderW: 104,
    finderH: 30,
  );
  static const _Dims primary = _Dims(
    padH: 10,
    padV: 6,
    icon: 28,
    doneIcon: 24,
    button: 30,
    bar: 3,
    radius: 14,
    finderW: 98,
    finderH: 28,
  );
  static const _Dims secondary = _Dims(
    padH: 8,
    padV: 3,
    icon: 18,
    doneIcon: 18,
    button: 28,
    bar: 2.5,
    radius: 14,
    finderW: 96,
    finderH: 28,
  );

  static _Dims of(TileSize size) => switch (size) {
    TileSize.full => full,
    TileSize.primary => primary,
    TileSize.secondary => secondary,
  };
}

/// The tile's own surface: fill, 1px hairline border (painted over the content
/// so it takes no layout space) and rounded clip. [bar], when given, is pinned
/// flush to the bottom edge.
class _TileFrame extends StatelessWidget {
  const _TileFrame({required this.width, required this.size, required this.child, this.bar, this.semanticsLabel});

  final double width;
  final TileSize size;
  final Widget child;
  final Widget? bar;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final dims = _Dims.of(size);
    final radius = BorderRadius.circular(dims.radius);
    return Semantics(
      container: true,
      label: semanticsLabel,
      child: Container(
        width: width,
        height: size.height,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(color: _cardFill, borderRadius: radius),
        foregroundDecoration: BoxDecoration(
          borderRadius: radius,
          border: Border.all(color: _cardBorder),
        ),
        child: Stack(
          children: [
            Positioned.fill(
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: dims.padH, vertical: dims.padV),
                child: child,
              ),
            ),
            if (bar != null) Positioned(left: 0, right: 0, bottom: 0, height: dims.bar, child: bar!),
          ],
        ),
      ),
    );
  }
}

/// A horizontal progress bar eased over 250ms. A null [fraction] draws a plain
/// static bar (no ticker): a transfer of unknown size has nothing to fill.
class _Bar extends StatelessWidget {
  const _Bar({
    super.key,
    required this.fraction,
    required this.height,
    required this.color,
    this.rounded = true,
    this.dimmed = false,
  });

  final double? fraction;
  final double height;
  final Color color;
  final bool rounded;
  final bool dimmed;

  @override
  Widget build(BuildContext context) {
    final fill = dimmed ? _mutedText : color;
    final f = fraction;
    final Widget body = f == null
        ? ColoredBox(color: color.withAlpha(90))
        : TweenAnimationBuilder<double>(
            tween: Tween<double>(end: f.clamp(0.0, 1.0)),
            duration: _ease,
            curve: Curves.easeOutCubic,
            builder: (context, value, _) => Align(
              alignment: Alignment.centerLeft,
              child: FractionallySizedBox(
                widthFactor: value,
                heightFactor: 1,
                child: ColoredBox(color: fill),
              ),
            ),
          );
    return RepaintBoundary(
      child: SizedBox(
        height: height,
        child: ClipRRect(
          borderRadius: rounded ? BorderRadius.circular(height / 2) : BorderRadius.zero,
          child: ColoredBox(color: _track, child: body),
        ),
      ),
    );
  }
}

/// A circular progress ring, eased over 250ms. Null [fraction] draws a static
/// full ring in a muted tint (no spinner).
class _Ring extends StatelessWidget {
  const _Ring({required this.size, required this.strokeWidth, required this.fraction, this.paused = false});

  final double size;
  final double strokeWidth;
  final double? fraction;
  final bool paused;

  @override
  Widget build(BuildContext context) {
    final f = fraction;
    final color = paused ? _mutedText : _accent;
    return RepaintBoundary(
      child: SizedBox(
        width: size,
        height: size,
        child: f == null
            ? CustomPaint(
                painter: _RingPainter(value: 1, color: color.withAlpha(90), strokeWidth: strokeWidth),
              )
            : TweenAnimationBuilder<double>(
                tween: Tween<double>(end: f.clamp(0.0, 1.0)),
                duration: _ease,
                curve: Curves.easeOutCubic,
                builder: (context, value, _) => CustomPaint(
                  painter: _RingPainter(value: value, color: color, strokeWidth: strokeWidth),
                ),
              ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter({required this.value, required this.color, required this.strokeWidth});

  final double value;
  final Color color;
  final double strokeWidth;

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
    canvas.drawArc(rect, -math.pi / 2, math.pi * 2 * value.clamp(0.0, 1.0), false, arc);
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.value != value || old.color != color || old.strokeWidth != strokeWidth;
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

class _FinderIcon extends StatelessWidget {
  const _FinderIcon({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: FutureBuilder<Uint8List?>(
        future: DownloadControl.finderIcon(),
        builder: (context, snapshot) {
          final bytes = snapshot.data;
          if (bytes == null) {
            return Icon(Icons.folder_open_rounded, color: Colors.white, size: size - 2);
          }
          return Image.memory(bytes, width: size, height: size, gaplessPlayback: true);
        },
      ),
    );
  }
}

/// A round pause / resume / cancel button. Hover tints it with [hoverTint].
class _RoundButton extends StatefulWidget {
  const _RoundButton({
    super.key,
    required this.size,
    required this.icon,
    required this.label,
    required this.onTap,
    this.hoverTint,
  });

  final double size;
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color? hoverTint;

  @override
  State<_RoundButton> createState() => _RoundButtonState();
}

class _RoundButtonState extends State<_RoundButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tint = widget.hoverTint;
    final fill = _hovered && tint != null ? Color.alphaBlend(tint.withAlpha(46), _buttonFill) : _buttonFill;
    return PressFeedback(
      borderRadius: BorderRadius.circular(widget.size / 2),
      child: Semantics(
        container: true,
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
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              curve: Curves.easeOut,
              width: widget.size,
              height: widget.size,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: fill, shape: BoxShape.circle),
              child: Icon(widget.icon, color: Colors.white, size: widget.size >= 30 ? 17 : 15),
            ),
          ),
        ),
      ),
    );
  }
}

class _FinderButton extends StatelessWidget {
  const _FinderButton({required this.width, required this.height, required this.fontSize, required this.onTap});

  final double width;
  final double height;
  final double fontSize;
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
              decoration: BoxDecoration(color: _buttonFill, borderRadius: BorderRadius.circular(height / 2)),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const _FinderIcon(size: 14),
                    const SizedBox(width: 4),
                    Text(
                      'Show in Finder',
                      maxLines: 1,
                      softWrap: false,
                      style: TextStyle(color: Colors.white, fontSize: fontSize, fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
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

  List<Widget> _buttons(_Dims dims, double gap) {
    return [
      if (t.isPausable) ...[
        SizedBox(width: gap),
        _RoundButton(
          key: const ValueKey('dashboard-tile-pause-resume'),
          size: dims.button,
          icon: t.isPaused ? Icons.play_arrow_rounded : Icons.pause_rounded,
          label: t.isPaused ? 'Resume download' : 'Pause download',
          onTap: () {
            if (t.isPaused) {
              DownloadControl.resume(t.id);
            } else {
              DownloadControl.pause(t.id);
            }
            actions.onInteraction();
          },
        ),
      ],
      if (t.isCancellable) ...[
        SizedBox(width: gap),
        _RoundButton(
          key: const ValueKey('dashboard-tile-cancel'),
          size: dims.button,
          icon: Icons.close_rounded,
          label: 'Cancel download',
          hoverTint: _red,
          onTap: () {
            DownloadControl.cancel(t.id);
            actions.onInteraction();
          },
        ),
      ],
    ];
  }

  /// "64% · 142.0 MB of 220.0 MB", "Paused · 64%", "Downloading".
  Widget _meta(double fontSize) {
    final f = _fraction;
    final spans = <InlineSpan>[];
    void sep() {
      if (spans.isNotEmpty) spans.add(const TextSpan(text: ' · '));
    }

    if (t.isPaused) spans.add(const TextSpan(text: 'Paused'));
    if (f != null) {
      sep();
      spans.add(
        TextSpan(
          text: '${_percent(f)}%',
          style: const TextStyle(color: _accent, fontWeight: FontWeight.w600),
        ),
      );
    }
    if (t.hasByteSizes) {
      sep();
      final total = t.totalUnits!;
      final done = t.completedUnits!.clamp(0, total);
      spans.add(TextSpan(text: '${formatByteSize(done)} of ${formatByteSize(total)}'));
    } else if (spans.isEmpty) {
      spans.add(TextSpan(text: _verb(t.operation)));
    }
    return Text.rich(
      TextSpan(children: spans),
      maxLines: 1,
      softWrap: false,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(color: _secondaryText, fontSize: fontSize),
    );
  }

  Widget _bar(_Dims dims, {required bool rounded}) => _Bar(
    key: const ValueKey('dashboard-tile-bar'),
    fraction: _fraction,
    height: dims.bar,
    color: _accent,
    rounded: rounded,
    dimmed: t.isPaused,
  );

  @override
  Widget build(BuildContext context) {
    final dims = _Dims.of(size);
    final f = _fraction;
    final label =
        '${_verb(t.operation)} ${t.name}${t.isPaused ? ', paused' : ''}${f == null ? '' : ', ${_percent(f)} percent'}.';
    final icon = _FileIcon(fileName: t.name, fallback: _icon(t.operation), size: dims.icon);

    switch (size) {
      case TileSize.full:
        return _TileFrame(
          width: width,
          size: size,
          semanticsLabel: label,
          child: Row(
            children: [
              icon,
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      t.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 2),
                    _meta(11),
                    const SizedBox(height: 7),
                    _bar(dims, rounded: true),
                  ],
                ),
              ),
              ..._buttons(dims, 8),
            ],
          ),
        );
      case TileSize.primary:
        return _TileFrame(
          width: width,
          size: size,
          semanticsLabel: label,
          bar: _bar(dims, rounded: false),
          child: Row(
            children: [
              icon,
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      t.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                    _meta(11),
                  ],
                ),
              ),
              ..._buttons(dims, 6),
            ],
          ),
        );
      case TileSize.secondary:
        return _TileFrame(
          width: width,
          size: size,
          semanticsLabel: label,
          bar: _bar(dims, rounded: false),
          child: Row(
            children: [
              icon,
              const SizedBox(width: 6),
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        t.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w500),
                      ),
                    ),
                    if (t.isPaused)
                      const Text(
                        ' · Paused',
                        maxLines: 1,
                        softWrap: false,
                        style: TextStyle(color: _secondaryText, fontSize: 12, fontWeight: FontWeight.w500),
                      )
                    else if (f != null)
                      Text(
                        ' · ${_percent(f)}%',
                        maxLines: 1,
                        softWrap: false,
                        style: const TextStyle(color: _accent, fontSize: 12, fontWeight: FontWeight.w500),
                      ),
                  ],
                ),
              ),
              ..._buttons(dims, 2),
            ],
          ),
        );
    }
  }
}

// ── Finished ────────────────────────────────────────────────────────────────

class _DoneTile extends StatelessWidget {
  const _DoneTile({required this.task, required this.size, required this.width, required this.actions});

  final DownloadDoneTask task;
  final TileSize size;
  final double width;
  final DashboardActions actions;

  void _reveal() {
    final p = task.path;
    if (p != null) DownloadControl.reveal(p);
    actions.onInteraction();
    // Done with it: let the finished tile fold away now.
    actions.onDownloadDoneDismiss(task);
  }

  @override
  Widget build(BuildContext context) {
    final dims = _Dims.of(size);
    final past = _pastTense(task.operation);
    final bytes = task.sizeBytes;
    final detail = bytes == null ? past : '$past · ${completedSizeText(bytes)}';
    final check = CheckPop(size: dims.doneIcon, circleColor: _green, checkColor: Colors.white);
    final hasButton = task.path != null;
    final finder = hasButton
        ? _FinderButton(
            width: dims.finderW,
            height: dims.finderH,
            fontSize: size == TileSize.full ? 11 : 12,
            onTap: _reveal,
          )
        : null;
    Widget bar(bool rounded) => _Bar(fraction: 1, height: dims.bar, color: _green, rounded: rounded);
    final label = '$detail. ${task.name}.';

    switch (size) {
      case TileSize.full:
        return _TileFrame(
          width: width,
          size: size,
          semanticsLabel: label,
          child: Row(
            children: [
              check,
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      task.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      detail,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: _secondaryText, fontSize: 11),
                    ),
                    const SizedBox(height: 7),
                    bar(true),
                  ],
                ),
              ),
              if (finder != null) ...[const SizedBox(width: 8), finder],
            ],
          ),
        );
      case TileSize.primary:
        return _TileFrame(
          width: width,
          size: size,
          semanticsLabel: label,
          bar: bar(false),
          child: Row(
            children: [
              check,
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      task.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                    Text(
                      detail,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: _secondaryText, fontSize: 11),
                    ),
                  ],
                ),
              ),
              if (finder != null) ...[const SizedBox(width: 6), finder],
            ],
          ),
        );
      case TileSize.secondary:
        return _TileFrame(
          width: width,
          size: size,
          semanticsLabel: label,
          bar: bar(false),
          child: Row(
            children: [
              check,
              const SizedBox(width: 6),
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        task.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w500),
                      ),
                    ),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 84),
                      child: Text(
                        ' · $past',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: _secondaryText, fontSize: 12, fontWeight: FontWeight.w500),
                      ),
                    ),
                  ],
                ),
              ),
              if (finder != null) ...[const SizedBox(width: 6), finder],
            ],
          ),
        );
    }
  }
}

// ── Collapsed pill ──────────────────────────────────────────────────────────

class _CollapsedProgress extends StatelessWidget {
  const _CollapsedProgress({required this.transfer, required this.width});

  final DownloadTransfer transfer;
  final double width;

  @override
  Widget build(BuildContext context) {
    final f = transfer.isIndeterminate ? null : transfer.fraction;
    return SizedBox(
      width: width,
      height: 41,
      child: Semantics(
        label:
            '${transfer.name}, ${transfer.isPaused
                ? 'paused'
                : f == null
                ? 'in progress'
                : '${_percent(f)} percent'}.',
        excludeSemantics: true,
        child: Row(
          children: [
            _Ring(size: 18, strokeWidth: 2.4, fraction: f, paused: transfer.isPaused),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                transfer.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w500),
              ),
            ),
            if (f != null) ...[
              const SizedBox(width: 8),
              Text(
                '${_percent(f)}%',
                maxLines: 1,
                softWrap: false,
                style: const TextStyle(
                  color: _accent,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  fontFeatures: [FontFeature.tabularFigures()],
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
            const CheckPop(size: 16, circleColor: _green, checkColor: Colors.white),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w500),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
