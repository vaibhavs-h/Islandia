import 'package:flutter/material.dart';

/// Where every element of a call pill sits, as DATA, in points relative to its container: the
/// 348 × 124 card of the expanded pill, a dashboard tile (348 wide), or the collapsed pill's
/// content box. The widgets place each element with `Positioned` from these tables, so a
/// transition between two presentations can interpolate the same element between two rects
/// (the motion phase) instead of swapping layouts.
///
/// The numbers are measured from the approved design sheet (the image wins over the written
/// spec). The sheet draws its expanded pill about 119 pt tall where the real shell is 136, so
/// sizes and horizontal positions are the sheet's, the top row is anchored to the top and the
/// bottom row to the bottom, and the extra height is split around the divider.

/// A line of text: the box it sits in (the text is vertically centred in it) and its style.
@immutable
class CallText {
  const CallText({required this.rect, required this.size, required this.weight, this.letterSpacing = 0});

  final Rect rect;
  final double size;
  final FontWeight weight;
  final double letterSpacing;

  CallText shifted(double dx, double dy) => CallText(
    rect: rect.shift(Offset(dx, dy)),
    size: size,
    weight: weight,
    letterSpacing: letterSpacing,
  );
}

/// All the elements of one presentation. Anything a presentation does not have is null.
@immutable
class CallLayout {
  const CallLayout({
    required this.size,
    required this.mark,
    required this.title,
    this.subtitle,
    this.divider,
    this.dot,
    this.duration,
    this.open,
    this.handset,
    this.endedLabel,
  });

  /// The container: the card, tile or collapsed content box this layout fills.
  final Size size;

  /// The app mark's square.
  final Rect mark;
  final CallText title;
  final CallText? subtitle;

  /// The 1 px hairline across the expanded joined and ended cards.
  final Rect? divider;

  /// The live dot's square (its centre and diameter).
  final Rect? dot;

  /// The running length: its left edge and vertical centre are what matter; [CallText.rect]'s
  /// width is how much room it has.
  final CallText? duration;

  /// The Open capsule.
  final Rect? open;

  /// The ended card's handset glyph and the right-hand "✓ Ended".
  final Rect? handset;
  final Rect? endedLabel;

  /// This layout in a container [width] wide (a tile beside the queue pager is narrower than the
  /// card): the Open capsule stays on the right edge, and with [clusterRight] so does the live dot
  /// and the length (the primary and slim rows); the title and subtitle give up the room.
  CallLayout fitted(double width, {required bool clusterRight}) {
    final dx = width - size.width;
    if (dx == 0) return this;
    Rect? shift(Rect? r) => r?.shift(Offset(dx, 0));
    CallText? grow(CallText? t) => t == null
        ? null
        : CallText(
            rect: Rect.fromLTWH(t.rect.left, t.rect.top, (t.rect.width + dx).clamp(40, 1000), t.rect.height),
            size: t.size,
            weight: t.weight,
            letterSpacing: t.letterSpacing,
          );
    return CallLayout(
      size: Size(width, size.height),
      mark: mark,
      title: grow(title)!,
      subtitle: grow(subtitle),
      divider: divider,
      dot: clusterRight ? shift(dot) : dot,
      duration: clusterRight && duration != null
          ? CallText(
              rect: duration!.rect.shift(Offset(dx, 0)),
              size: duration!.size,
              weight: duration!.weight,
              letterSpacing: duration!.letterSpacing,
            )
          : duration,
      open: shift(open),
      handset: handset,
      endedLabel: shift(endedLabel),
    );
  }
}

abstract final class CallLayouts {
  // ── shared sizes ───────────────────────────────────────────────────────────
  static const double cardWidth = 348;
  static const double cardHeight = 124;

  /// The Open capsule, the same size in every presentation.
  static const Size openSize = Size(64.4, 24.3);
  static const double openRightInset = 12.6;

  static const double titleSize = 14.8;
  static const double subtitleSize = 11.75;
  static const double rowTitleSize = 12;
  static const double rowSubtitleSize = 11.5;

  /// Where the joined and ended cards' bottom row sits (its vertical centre), the divider, and
  /// their widths. The row is the sheet's 20.4 pt above the card's bottom edge.
  static const double _joinedRowCenter = cardHeight - 20.4;
  static const double _joinedDividerY = 74;

  static Rect _box(double left, double centerY, double width, double height) =>
      Rect.fromLTWH(left, centerY - height / 2, width, height);

  static Rect _square(double left, double centerY, double d) => Rect.fromLTWH(left, centerY - d / 2, d, d);

  static Rect _open(double centerY) =>
      Rect.fromLTWH(cardWidth - openRightInset - openSize.width, centerY - openSize.height / 2, openSize.width, openSize.height);

  // ── expanded joined card (348 × 124) ───────────────────────────────────────
  static final CallLayout joinedExpanded = CallLayout(
    size: const Size(cardWidth, cardHeight),
    mark: const Rect.fromLTWH(13, 10.5, 42, 42),
    title: CallText(rect: _box(67.2, 22.4, 268, 20), size: titleSize, weight: FontWeight.w600, letterSpacing: -0.15),
    subtitle: CallText(rect: _box(67.2, 41.4, 268, 16), size: subtitleSize, weight: FontWeight.w400),
    divider: const Rect.fromLTWH(12.5, _joinedDividerY, cardWidth - 25, 1),
    dot: _square(12.5, _joinedRowCenter, 10),
    duration: CallText(
      rect: _box(30.8, _joinedRowCenter, 90, 22),
      size: 17,
      weight: FontWeight.w600,
      letterSpacing: -0.3,
    ),
    open: _open(_joinedRowCenter + 1),
  );

  // ── expanded ended card (348 × 124): the same card, dimmed ─────────────────
  static final CallLayout endedExpanded = CallLayout(
    size: const Size(cardWidth, cardHeight),
    mark: joinedExpanded.mark,
    title: joinedExpanded.title,
    subtitle: joinedExpanded.subtitle,
    divider: joinedExpanded.divider,
    duration: CallText(
      rect: _box(30.2, _joinedRowCenter, 90, 22),
      size: 17,
      weight: FontWeight.w600,
      letterSpacing: -0.3,
    ),
    handset: _square(13.2, _joinedRowCenter, 12.5),
    endedLabel: _box(cardWidth - 12.6 - 62, _joinedRowCenter, 62, 18),
  );

  // ── dashboard tiles (348 wide; tile-relative) ──────────────────────────────
  /// Full tile, 348 × 98, alone under the stats strip.
  static final CallLayout ongoingFull = CallLayout(
    size: const Size(cardWidth, 98),
    mark: const Rect.fromLTWH(11, 11, 35, 35),
    title: CallText(rect: _box(56.9, 20.3, 206, 18), size: titleSize, weight: FontWeight.w600, letterSpacing: -0.15),
    subtitle: CallText(rect: _box(56.9, 39.0, 206, 15), size: subtitleSize, weight: FontWeight.w400),
    dot: _square(11.1, 98 - 16.7, 6),
    duration: CallText(rect: _box(21.6, 98 - 16.7, 80, 18), size: 14, weight: FontWeight.w500, letterSpacing: -0.2),
    open: _open(39.0),
  );

  /// Primary tile, 348 × 52, with a sibling row below it.
  static final CallLayout ongoingPrimary = CallLayout(
    size: const Size(cardWidth, 52),
    mark: const Rect.fromLTWH(11, 14, 24, 24),
    title: CallText(rect: _box(43.0, 18.4, 142, 16), size: rowTitleSize, weight: FontWeight.w600, letterSpacing: -0.1),
    subtitle: CallText(rect: _box(43.0, 34.3, 142, 14), size: rowSubtitleSize, weight: FontWeight.w400),
    dot: _square(220.1, 26, 6),
    duration: CallText(rect: _box(230.2, 26, 40, 18), size: 14, weight: FontWeight.w500, letterSpacing: -0.2),
    open: Rect.fromLTWH(cardWidth - 11.6 - openSize.width, 26 - openSize.height / 2, openSize.width, openSize.height),
  );

  /// Slim tile, 348 × 40, under another task.
  static final CallLayout ongoingSecondary = CallLayout(
    size: const Size(cardWidth, 40),
    mark: const Rect.fromLTWH(11, 8, 24, 24),
    title: CallText(rect: _box(43.0, 20, 142, 16), size: rowTitleSize, weight: FontWeight.w600, letterSpacing: -0.1),
    dot: _square(220.1, 20, 6),
    duration: CallText(rect: _box(230.2, 20, 40, 18), size: 14, weight: FontWeight.w500, letterSpacing: -0.2),
    open: Rect.fromLTWH(cardWidth - 11.6 - openSize.width, 20 - openSize.height / 2, openSize.width, openSize.height),
  );

  // ── collapsed (pill 253 × 41): relative to a content box 8 in from each side ─
  /// The collapsed pill's content box is the pill less 8 on each side (237 wide); on the
  /// dashboard the primary slot is that wide when it has no chips, and narrower with them.
  static const double collapsedInset = 8;
  static const double collapsedHeight = 41;
  static const double _collapsedCenter = collapsedHeight / 2 - 0.5;
  static const double collapsedMark = 26;
  static const double _collapsedTitleLeft = 35;

  /// The collapsed layout for a content box [width] wide. [ended] swaps the live dot for the
  /// handset; [showDot] drops the dot (the narrower slots beside chips).
  static CallLayout collapsed(double width, {bool ended = false, bool showDot = true}) {
    // Room for "h:mm:ss" at 12 pt; the length is right-aligned in it (see callDurationBox's
    // [alignRight]) so the dot and the handset sit against the text, not a fixed gap away.
    const durationWidth = 50.0;
    final durationLeft = width - durationWidth;
    final dotLeft = durationLeft - 4.6 - 6;
    final handsetLeft = durationLeft - 5.4 - 11;
    final clusterLeft = ended ? handsetLeft : (showDot ? dotLeft : durationLeft);
    return CallLayout(
      size: Size(width, collapsedHeight),
      mark: _square(0, _collapsedCenter, collapsedMark),
      title: CallText(
        rect: _box(_collapsedTitleLeft, _collapsedCenter, clusterLeft - _collapsedTitleLeft - 8, 16),
        size: rowTitleSize,
        weight: FontWeight.w600,
        letterSpacing: -0.1,
      ),
      dot: ended || !showDot ? null : _square(dotLeft, _collapsedCenter, 6),
      handset: ended ? _square(handsetLeft, _collapsedCenter, 11) : null,
      duration: CallText(
        rect: _box(durationLeft, _collapsedCenter, durationWidth, 16),
        size: 12,
        weight: FontWeight.w600,
        letterSpacing: -0.1,
      ),
    );
  }
}
