import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../engine/activity.dart';
import 'call_motion.dart' show kCurveCollapse, kCurveExpand, kCurvePop;
import 'screenshot_provider.dart';

/// How long the screenshot holds the pill: briefly over a Shelf that is holding something (the Shelf
/// is what the user is working with), long enough to actually drag it somewhere otherwise.
abstract final class ScreenshotTiming {
  static const Duration overShelf = Duration(seconds: 5);
  static const Duration standalone = Duration(seconds: 30);

  /// The closing beats: a check after a drag-out, the bin closing after a delete.
  static const Duration draggedOutBeat = Duration(milliseconds: 560);
  static const Duration deletedBeat = Duration(milliseconds: 340);
}

/// The screenshot that was just taken, on the pill so it can be dragged straight into another app. It
/// holds the surface for [window] then goes (and the island deletes its copy); a drag in flight keeps it
/// there until the drag ends. Dropping it back on the island deletes it at once.
///
/// Its collapsed and expanded views are one layout that moves between the two (see [Activity.morphBuilder]):
/// the thumbnail and the name glide from the one place to the other as the pill opens.
Activity buildScreenshotActivity(ScreenshotSnapshot snapshot, {required Duration window}) {
  return Activity(
    id: screenshotActivityId,
    priority: ActivityPriority.screenshot,
    // The perimeter timer border (a shell overlay) is this pill's countdown cue, in place of the hairline.
    holdCue: false,
    autoDismissAfter: switch (snapshot.exit) {
      ScreenshotExit.draggedOut => ScreenshotTiming.draggedOutBeat,
      ScreenshotExit.deleted => ScreenshotTiming.deletedBeat,
      ScreenshotExit.none => snapshot.isDragging || snapshot.pendingDelete ? null : window,
    },
    collapsedBuilder: (context, state) => _ScreenshotMorph(snapshot: snapshot, t: 0),
    expandedBuilder: (context, state) => _ScreenshotMorph(snapshot: snapshot, t: 1),
    morphBuilder: (context, t) => _ScreenshotMorph(snapshot: snapshot, t: t),
  );
}

const String screenshotActivityId = 'screenshot';

/// Colours, sizes and timings of the screenshot pill (from the approved design sheet).
abstract final class ScreenshotTokens {
  static const Color matte = Color(0xFF111113);
  static const Color button = Color(0xFF1C1C20);
  static const Color buttonHover = Color(0xFF2A2A30);
  static const Color buttonPress = Color(0xFF161619);
  static const Color deleteFill = Color(0xFF1F0A0B);
  static const Color deleteBorder = Color(0xEBFF453A); // #FF453A at 92%
  static const Color deleteText = Color(0xFFFF5E57);
  static const Color confirm = Color(0xFF30D158);

  static const Size collapsed = Size(253, 41);
  static const Size expanded = Size(360, 136);

  /// The pill shapes: collapsed is a stadium, expanded a 24 pt rounded rectangle.
  static const double collapsedRadius = 20.5;
  static const double expandedRadius = 24;

  /// The arrival's length and each part's start (ms), the sheet's stagger.
  static const int arriveMs = 340;
  static const int thumbStart = 25, nameStart = 65, metaStart = 95, hintStart = 120, buttonStart = 145;

  /// A second screenshot taking over from the one showing.
  static const int replaceMs = 300;
}

double _lerp(double a, double b, double t) => a + (b - a) * t;

/// 0..1 progress of [t] through the window [from]..[to].
double _window(double t, double from, double to) => ((t - from) / (to - from)).clamp(0.0, 1.0);

class _ScreenshotMorph extends StatefulWidget {
  const _ScreenshotMorph({required this.snapshot, required this.t});

  final ScreenshotSnapshot snapshot;

  /// 0 collapsed, 1 expanded.
  final double t;

  @override
  State<_ScreenshotMorph> createState() => _ScreenshotMorphState();
}

class _ScreenshotMorphState extends State<_ScreenshotMorph> with TickerProviderStateMixin {
  late final AnimationController _arrive = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: ScreenshotTokens.arriveMs),
  )..forward();

  /// A second screenshot replacing this one: the old one slides away while the new one arrives.
  late final AnimationController _replace = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: ScreenshotTokens.replaceMs),
  );

  /// The bin's lid: open while the dragged screenshot is back over the island, shut when it is dropped.
  late final AnimationController _lid = AnimationController(vsync: this, duration: const Duration(milliseconds: 220));

  /// The closing beat (a check after a drag-out, the bin closing after a delete).
  late final AnimationController _exit = AnimationController(vsync: this, duration: const Duration(milliseconds: 560));

  ScreenshotSnapshot? _outgoing;

  bool get _binOpen => widget.snapshot.pendingDelete && widget.snapshot.exit == ScreenshotExit.none;

  @override
  void initState() {
    super.initState();
    if (_binOpen) _lid.forward();
    if (widget.snapshot.exit == ScreenshotExit.deleted) _lid.value = 1;
    if (widget.snapshot.exit != ScreenshotExit.none) _startExit();
  }

  @override
  void didUpdateWidget(covariant _ScreenshotMorph old) {
    super.didUpdateWidget(old);
    final was = old.snapshot;
    final now = widget.snapshot;
    // A different screenshot while one is showing: the old one slides away, the new one arrives.
    if (was.name != now.name &&
        was.exit == ScreenshotExit.none &&
        now.exit == ScreenshotExit.none &&
        !was.pendingDelete) {
      _outgoing = was;
      _arrive.forward(from: 0);
      _replace.forward(from: 0).whenComplete(() {
        if (mounted) setState(() => _outgoing = null);
      });
    }
    final wasOpen = was.pendingDelete && was.exit == ScreenshotExit.none;
    if (_binOpen && !wasOpen) {
      _lid.animateTo(1, duration: Duration(milliseconds: _reduce ? 140 : 220), curve: kCurvePop);
    } else if (!_binOpen && wasOpen && now.exit == ScreenshotExit.none) {
      _lid.animateTo(0, duration: Duration(milliseconds: _reduce ? 90 : 140), curve: kCurveCollapse);
    }
    if (now.exit != ScreenshotExit.none && was.exit == ScreenshotExit.none) _startExit();
  }

  void _startExit() {
    if (widget.snapshot.exit == ScreenshotExit.deleted) {
      // The lid snaps shut, catching the file.
      _lid.animateTo(0, duration: const Duration(milliseconds: 90), curve: kCurveCollapse);
    }
    _exit.forward(from: 0);
  }

  @override
  void dispose() {
    _arrive.dispose();
    _replace.dispose();
    _lid.dispose();
    _exit.dispose();
    super.dispose();
  }

  bool get _reduce => MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  /// One part arriving: it starts [start] ms in, fades, and rises from [dy] / grows from [scaleFrom].
  Widget _in(Widget child, {required int start, int ms = 220, double dy = -4, double scaleFrom = 1, Curve? curve}) {
    return AnimatedBuilder(
      animation: _arrive,
      child: child,
      builder: (context, child) {
        final elapsed = _arrive.value * ScreenshotTokens.arriveMs;
        if (_arrive.value >= 1) return child!;
        if (_reduce) return Opacity(opacity: (elapsed / 150).clamp(0.0, 1.0), child: child);
        final p = ((elapsed - start) / ms).clamp(0.0, 1.0);
        final move = kCurveExpand.transform(p);
        final scale = _lerp(scaleFrom, 1, (curve ?? kCurveExpand).transform(p));
        return Opacity(
          opacity: Curves.easeOut.transform(p),
          child: Transform.translate(
            offset: Offset(0, dy * (1 - move)),
            child: scale == 1 ? child : Transform.scale(scale: scale, child: child),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final snapshot = widget.snapshot;
    final t = widget.t.clamp(0.0, 1.0);
    final size = Size(
      _lerp(ScreenshotTokens.collapsed.width, ScreenshotTokens.expanded.width, t),
      _lerp(ScreenshotTokens.collapsed.height, ScreenshotTokens.expanded.height, t),
    );
    final radius = _lerp(ScreenshotTokens.collapsedRadius, ScreenshotTokens.expandedRadius, t);
    final deleting = snapshot.pendingDelete;
    final dragging = snapshot.isDragging && !deleting;
    final reduce = _reduce;
    final ms = reduce ? 140 : 200;

    final live = snapshot.exit == ScreenshotExit.none;
    final face = AnimatedScale(
      scale: dragging && !reduce ? 0.94 : 1,
      duration: Duration(milliseconds: ms),
      curve: kCurveExpand,
      child: AnimatedOpacity(
        opacity: deleting ? 0 : (dragging ? 0.42 : 1),
        duration: Duration(milliseconds: ms),
        curve: kCurveExpand,
        child: _Face(snapshot: snapshot, t: t, size: size, reveal: _in),
      ),
    );

    final body = Semantics(
      label: switch (snapshot.exit) {
        ScreenshotExit.draggedOut => 'Screenshot handed over.',
        ScreenshotExit.deleted => 'Screenshot deleted.',
        ScreenshotExit.none =>
          deleting
              ? 'Release to delete this screenshot.'
              : 'Screenshot ${snapshot.shortName}, ${snapshot.dimensions}. Drag it into another app, or drop it back here to delete it.',
      },
      excludeSemantics: true,
      child: MouseRegion(
        cursor: snapshot.isDragging ? SystemMouseCursors.grabbing : SystemMouseCursors.grab,
        // Only a pan is claimed here, never a tap: the shell's own tap handling still opens and closes the pill.
        child: GestureDetector(
          onPanStart: snapshot.isDragging || !live ? null : (_) => ScreenshotControl.startDragOut(),
          child: SizedBox(
            width: size.width,
            height: size.height,
            child: Stack(
              fit: StackFit.expand,
              children: [
                // The screenshot that is being replaced slides down and away.
                if (_outgoing != null)
                  Positioned.fill(
                    child: IgnorePointer(
                      child: AnimatedBuilder(
                        animation: _replace,
                        builder: (context, child) {
                          final p = _reduce ? _replace.value : (_replace.value * ScreenshotTokens.replaceMs / 130).clamp(0.0, 1.0);
                          final out = kCurveCollapse.transform(p);
                          return Opacity(
                            opacity: 1 - out,
                            child: Transform.translate(
                              offset: Offset(0, _reduce ? 0 : 7 * out),
                              child: Transform.scale(scale: _reduce ? 1 : 1 - 0.06 * out, child: child),
                            ),
                          );
                        },
                        child: _Face(snapshot: _outgoing!, t: t, size: size, reveal: null),
                      ),
                    ),
                  ),
                // The face: cleared at once after a drag-out (the check takes its place).
                Positioned.fill(
                  child: AnimatedBuilder(
                    animation: _exit,
                    child: face,
                    builder: (context, child) {
                      if (snapshot.exit != ScreenshotExit.draggedOut) return child!;
                      final p = (_exit.value * 560 / 100).clamp(0.0, 1.0);
                      return Opacity(opacity: 1 - p, child: child);
                    },
                  ),
                ),
                // The crimson Release to delete card (and what the bin does when it is dropped).
                Positioned.fill(
                  child: IgnorePointer(
                    child: AnimatedBuilder(
                      animation: Listenable.merge([_lid, _exit]),
                      builder: (context, _) {
                        // After the drop the card contracts and fades (35..185 ms of the beat).
                        final p = snapshot.exit == ScreenshotExit.deleted
                            ? kCurveCollapse.transform(((_exit.value * 340 - 35) / 150).clamp(0.0, 1.0))
                            : 0.0;
                        return AnimatedOpacity(
                          opacity: deleting ? 1 - p : 0,
                          duration: Duration(milliseconds: deleting ? 180 : 120),
                          child: Transform.scale(
                            scale: reduce ? 1 : 1 - 0.12 * p,
                            child: _DeleteFace(t: t, radius: radius, lid: _lid.value),
                          ),
                        );
                      },
                    ),
                  ),
                ),
                // The dashed outline that marks the slot a dragged screenshot came from.
                Positioned.fill(
                  child: IgnorePointer(
                    child: AnimatedOpacity(
                      opacity: dragging ? 1 : 0,
                      duration: const Duration(milliseconds: 120),
                      child: CustomPaint(painter: _DashedSlotPainter(radius: radius)),
                    ),
                  ),
                ),
                if (snapshot.exit == ScreenshotExit.draggedOut)
                  Positioned.fill(
                    child: IgnorePointer(
                      child: AnimatedBuilder(
                        animation: _exit,
                        builder: (context, _) => _CheckBeat(elapsedMs: _exit.value * 560, reduce: reduce),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    return Align(alignment: Alignment.topCenter, child: body);
  }
}

typedef _Reveal = Widget Function(Widget child, {required int start, int ms, double dy, double scaleFrom, Curve? curve});

/// The thumbnail, as one shape that moves and grows between its two places: a 24 pt circle collapsed, a
/// recessed 120 x 80 matte expanded. The picture inside keeps its own shape (it fills the circle, and fits
/// the matte), moving smoothly between the two.
class _MorphThumb extends StatelessWidget {
  const _MorphThumb({required this.snapshot, required this.rect, required this.t});

  final ScreenshotSnapshot snapshot;
  final Rect rect;
  final double t;

  @override
  Widget build(BuildContext context) {
    final png = snapshot.thumbnailPng;
    final pad = _lerp(0, 4, t);
    final inner = Size(math.max(0, rect.width - 2 * pad), math.max(0, rect.height - 2 * pad));
    final ratio = snapshot.height == 0 ? 1.5 : snapshot.width / snapshot.height;
    // The picture, normalised to height 1: covering the circle at first, then fitting inside the matte.
    final cover = math.max(inner.width / ratio, inner.height);
    final contain = math.min(inner.width / ratio, inner.height);
    final scale = _lerp(cover, contain, t);
    final innerRadius = math.min(_lerp(12, 8, t), math.min(inner.width, inner.height) / 2);
    return Container(
      width: rect.width,
      height: rect.height,
      padding: EdgeInsets.all(pad),
      decoration: BoxDecoration(
        color: Color.lerp(ScreenshotTokens.button, ScreenshotTokens.matte, t),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white.withValues(alpha: _lerp(0.12, 0.06, t))),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(innerRadius),
        child: png == null
            ? Center(child: Icon(Icons.crop_original, color: Colors.white54, size: _lerp(12, 22, t)))
            : OverflowBox(
                maxWidth: ratio * scale,
                maxHeight: scale,
                minWidth: 0,
                minHeight: 0,
                child: SizedBox(
                  width: ratio * scale,
                  height: scale,
                  child: Image.memory(png, fit: BoxFit.fill, gaplessPlayback: true),
                ),
              ),
      ),
    );
  }
}

/// The pill's content at [t] (0 collapsed, 1 expanded) inside a window of [size]: the thumbnail and the
/// name glide between their two places; the size, the hint and the button come in as it opens.
class _Face extends StatelessWidget {
  const _Face({required this.snapshot, required this.t, required this.size, required this.reveal});

  final ScreenshotSnapshot snapshot;
  final double t;
  final Size size;

  /// The arrival's stagger; null for a face that is only there to leave (it does not arrive again).
  final _Reveal? reveal;

  Widget _arrive(Widget child, {required int start, double dy = -4, double scaleFrom = 1, Curve? curve}) =>
      reveal == null ? child : reveal!(child, start: start, dy: dy, scaleFrom: scaleFrom, curve: curve);

  @override
  Widget build(BuildContext context) {
    final thumbRect = // Collapsed: a 24 pt circle concentric with the pill's rounded end (its centre 20.5 from the edge and
    // from the top), so the gap to the timer border is the same all the way round.
    Rect.lerp(const Rect.fromLTWH(8.5, 8.5, 24, 24), const Rect.fromLTWH(18, 28, 120, 80), t)!;
    final nameLeft = _lerp(42.5, 152, t);
    // Collapsed: 2 pt above the box centre, because a line of text sits low in its box (the descender room).
    final nameTop = _lerp(11, 26, t);
    final nameHeight = _lerp(15, 18, t);
    final nameRight = _lerp(27, 26, t);
    final metaOpacity = _window(t, 0.30, 0.65);
    final hintOpacity = _window(t, 0.40, 0.75);
    final buttonOpacity = _window(t, 0.50, 0.90);
    Widget meta(double opacity, double top, Widget child, {double right = 12, int start = 0}) => Positioned(
      left: 152,
      top: top,
      right: right,
      child: _arrive(
        Opacity(opacity: opacity, child: Transform.translate(offset: Offset(0, -5 * (1 - opacity)), child: child)),
        start: start,
      ),
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        Positioned.fromRect(
          rect: thumbRect,
          child: _arrive(
            _MorphThumb(snapshot: snapshot, rect: thumbRect, t: t),
            start: ScreenshotTokens.thumbStart,
            dy: -6,
            scaleFrom: 0.76,
            curve: kCurvePop,
          ),
        ),
        Positioned(
          left: nameLeft,
          top: nameTop,
          width: math.max(0, size.width - nameLeft - nameRight),
          height: nameHeight,
          child: _arrive(
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                snapshot.shortName,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: _lerp(12.5, 14, t),
                  fontWeight: FontWeight.w600,
                  letterSpacing: _lerp(-0.1, -0.15, t),
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            start: ScreenshotTokens.nameStart,
          ),
        ),
        if (metaOpacity > 0)
          meta(
            metaOpacity,
            48,
            Text(
              snapshot.isDragging ? 'Dragging…' : '${snapshot.dimensions} · PNG',
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.6),
                fontSize: 11.5,
                fontWeight: FontWeight.w500,
                fontFeatures: const [ui.FontFeature.tabularFigures()],
                height: 1.3,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            start: ScreenshotTokens.metaStart,
          ),
        if (hintOpacity > 0)
          meta(
            hintOpacity,
            66,
            Text(
              'Drag it into any app',
              style: TextStyle(color: Colors.white.withValues(alpha: 0.38), fontSize: 11, height: 1.3),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            start: ScreenshotTokens.hintStart,
          ),
        if (buttonOpacity > 0)
          Positioned(
            left: 152,
            top: 86,
            right: 0,
            child: _arrive(
              Opacity(
                opacity: buttonOpacity,
                child: Transform.translate(
                  offset: Offset(0, -5 * (1 - buttonOpacity)),
                  // Scales down rather than overflowing while the card is still growing out of the collapsed pill.
                  child: IgnorePointer(
                    ignoring: buttonOpacity < 0.6,
                    child: const Align(
                      alignment: Alignment.centerLeft,
                      child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: _ShowInFinder()),
                    ),
                  ),
                ),
              ),
              start: ScreenshotTokens.buttonStart,
            ),
          ),
      ],
    );
  }
}

/// While the dragged screenshot is back over the island: letting go deletes it. A crimson card with a bin
/// (its lid lifted by [lid]), the same shape as the pill; its content moves from the centred collapsed form
/// to the left-aligned expanded one with [t].
class _DeleteFace extends StatelessWidget {
  const _DeleteFace({required this.t, required this.radius, required this.lid});

  final double t;
  final double radius;
  final double lid;

  @override
  Widget build(BuildContext context) {
    final collapsedContent = Center(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _Bin(size: 16, lid: lid),
          const SizedBox(width: 8),
          const Flexible(
            child: Text(
              'Release to delete',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: ScreenshotTokens.deleteText, fontSize: 12.5, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
    final expandedContent = Padding(
      padding: const EdgeInsets.only(left: 22, right: 18),
      child: Row(
        children: [
          _Bin(size: 38, lid: lid),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Release to delete',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: ScreenshotTokens.deleteText, fontSize: 13.5, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 3),
                Text(
                  'Drop the screenshot here to remove it',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: Colors.white.withValues(alpha: 0.6), fontSize: 11.5),
                ),
              ],
            ),
          ),
        ],
      ),
    );
    return Padding(
      padding: const EdgeInsets.all(1.5),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: ScreenshotTokens.deleteFill,
          borderRadius: BorderRadius.circular(radius - 1.5),
          border: Border.all(color: ScreenshotTokens.deleteBorder, width: 2),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (t < 1) Opacity(opacity: 1 - _window(t, 0, 0.5), child: collapsedContent),
            if (t > 0) Opacity(opacity: _window(t, 0.5, 1), child: expandedContent),
          ],
        ),
      ),
    );
  }
}

/// A bin drawn in two parts so only the lid moves: it lifts a little and tilts about its left edge as
/// [lid] goes 0 → 1 (open), and snaps back when it is dropped.
class _Bin extends StatelessWidget {
  const _Bin({required this.size, required this.lid});

  final double size;
  final double lid;

  @override
  Widget build(BuildContext context) => CustomPaint(size: Size.square(size), painter: _BinPainter(lid: lid));
}

class _BinPainter extends CustomPainter {
  const _BinPainter({required this.lid});

  final double lid;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = math.max(1.5, s * 0.075)
      ..color = ScreenshotTokens.deleteText;
    // The body.
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTRB(s * 0.24, s * 0.36, s * 0.76, s * 0.90), Radius.circular(s * 0.09)),
      stroke,
    );
    // The lid and its handle, tilting about the lid's left end.
    canvas.save();
    canvas.translate(0, -s * 0.06 * lid);
    final pivot = Offset(s * 0.14, s * 0.27);
    canvas.translate(pivot.dx, pivot.dy);
    canvas.rotate(-14 * math.pi / 180 * lid);
    canvas.translate(-pivot.dx, -pivot.dy);
    canvas.drawLine(Offset(s * 0.14, s * 0.27), Offset(s * 0.86, s * 0.27), stroke);
    canvas.drawLine(Offset(s * 0.38, s * 0.27), Offset(s * 0.38, s * 0.16), stroke);
    canvas.drawLine(Offset(s * 0.38, s * 0.16), Offset(s * 0.62, s * 0.16), stroke);
    canvas.drawLine(Offset(s * 0.62, s * 0.16), Offset(s * 0.62, s * 0.27), stroke);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BinPainter old) => old.lid != lid;
}

/// The green check after a successful drag-out: the circle pops in, the tick draws itself, it holds
/// a moment and lifts away (the pill underneath then rises). With Reduce Motion it just fades.
class _CheckBeat extends StatelessWidget {
  const _CheckBeat({required this.elapsedMs, required this.reduce});

  final double elapsedMs;
  final bool reduce;

  @override
  Widget build(BuildContext context) {
    final pop = reduce ? _window(elapsedMs, 0, 140) : kCurvePop.transform(_window(elapsedMs, 25, 215));
    final tick = reduce ? 1.0 : Curves.easeOut.transform(_window(elapsedMs, 65, 225));
    final lift = reduce ? _window(elapsedMs, 420, 560) : _window(elapsedMs, 330, 460);
    final scale = reduce ? 1.0 : _lerp(0.72, 1, pop);
    return Center(
      child: Opacity(
        opacity: ((reduce ? pop : _window(elapsedMs, 25, 100)) * (1 - lift)).clamp(0.0, 1.0),
        child: Transform.translate(
          offset: Offset(0, reduce ? 0 : -6 * lift),
          child: Transform.scale(
            scale: scale,
            child: SizedBox(width: 30, height: 30, child: CustomPaint(painter: _CheckPainter(progress: tick))),
          ),
        ),
      ),
    );
  }
}

class _CheckPainter extends CustomPainter {
  const _CheckPainter({required this.progress});

  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawCircle(size.center(Offset.zero), size.width / 2, Paint()..color = ScreenshotTokens.confirm);
    final path = Path()
      ..moveTo(size.width * 0.28, size.height * 0.52)
      ..lineTo(size.width * 0.43, size.height * 0.67)
      ..lineTo(size.width * 0.73, size.height * 0.35);
    final metric = path.computeMetrics().first;
    canvas.drawPath(
      metric.extractPath(0, metric.length * progress),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = 2.6
        ..color = Colors.white,
    );
  }

  @override
  bool shouldRepaint(_CheckPainter old) => old.progress != progress;
}

/// The dashed outline that marks the slot a dragged screenshot came from.
class _DashedSlotPainter extends CustomPainter {
  const _DashedSlotPainter({required this.radius});

  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    const inset = 2.5, dash = 5.0, gap = 4.0;
    final rect = Offset.zero & size;
    final path = Path()..addRRect(RRect.fromRectAndRadius(rect.deflate(inset), Radius.circular(radius - inset)));
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round
      ..color = Colors.white.withValues(alpha: 0.32);
    for (final metric in path.computeMetrics()) {
      for (var d = 0.0; d < metric.length; d += dash + gap) {
        canvas.drawPath(metric.extractPath(d, (d + dash).clamp(0, metric.length)), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DashedSlotPainter old) => old.radius != radius;
}

/// Forgets Finder's icon, so a test can start from nothing.
@visibleForTesting
void resetFinderIconCache() {
  _ShowInFinderState._finderIcon = null;
  _ShowInFinderState._finderIconRequested = false;
}

/// "Show in Finder": selects the screenshot, where macOS saved it, in a Finder window. The pill goes
/// shortly afterwards (the native side dismisses it once the check has shown).
class _ShowInFinder extends StatefulWidget {
  const _ShowInFinder();

  @override
  State<_ShowInFinder> createState() => _ShowInFinderState();
}

class _ShowInFinderState extends State<_ShowInFinder> {
  /// Finder's own icon, fetched once for the whole app (null until it arrives, or if it cannot be had: the
  /// folder glyph stands in).
  static Uint8List? _finderIcon;
  static bool _finderIconRequested = false;

  bool _hovered = false;
  bool _pressed = false;
  bool _confirmed = false;
  Timer? _confirmTimer;

  @override
  void initState() {
    super.initState();
    if (!_finderIconRequested) {
      _finderIconRequested = true;
      ScreenshotControl.finderIcon().then((icon) {
        if (icon == null) {
          _finderIconRequested = false; // try again next time
          return;
        }
        _finderIcon = icon;
        if (mounted) setState(() {});
      });
    }
  }

  @override
  void dispose() {
    _confirmTimer?.cancel();
    super.dispose();
  }

  void _tap() {
    ScreenshotControl.reveal();
    setState(() => _confirmed = true);
    _confirmTimer?.cancel();
    _confirmTimer = Timer(const Duration(milliseconds: 600), () {
      if (mounted) setState(() => _confirmed = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final fill = _pressed
        ? ScreenshotTokens.buttonPress
        : (_hovered ? ScreenshotTokens.buttonHover : ScreenshotTokens.button);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      // Its own gestures, so a press here never starts the drag the rest of the pill does.
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _pressed = true),
        onTapCancel: () => setState(() => _pressed = false),
        onTapUp: (_) => setState(() => _pressed = false),
        onTap: _tap,
        onPanStart: (_) {},
        child: AnimatedScale(
          scale: _pressed && !reduce ? 0.96 : 1,
          duration: Duration(milliseconds: _pressed ? 75 : 140),
          curve: _pressed ? kCurveExpand : kCurvePop,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            curve: kCurveExpand,
            constraints: const BoxConstraints(minWidth: 114, minHeight: 28),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: fill,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.white.withValues(alpha: _hovered ? 0.22 : 0.14), width: 0.5),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 160),
                  child: _confirmed
                      ? const Icon(Icons.check_rounded, key: ValueKey('ok'), size: 13, color: ScreenshotTokens.confirm)
                      : (_finderIcon != null
                            ? Image.memory(
                                _finderIcon!,
                                key: const ValueKey('finder'),
                                width: 15,
                                height: 15,
                                filterQuality: FilterQuality.high,
                                gaplessPlayback: true,
                              )
                            : const Icon(Icons.folder_open_rounded, key: ValueKey('folder'), size: 13, color: Colors.white70)),
                ),
                const SizedBox(width: 5),
                const Text(
                  'Show in Finder',
                  style: TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w500),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
