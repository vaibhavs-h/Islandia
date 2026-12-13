import 'package:flutter/material.dart';

import '../engine/activity.dart';
import 'call_motion.dart';
import 'call_layouts.dart';
import 'call_pill_parts.dart';
import 'call_pill_tokens.dart';
import 'call_provider.dart';
import 'dashboard_tokens.dart';
import 'duration_format.dart';

export 'call_pill_parts.dart' show CallAppMark, CallBrand;

/// The id every call pill registers under. There is only ever one call surface;
/// a second call replaces the first inside it (see [_CallSwitcher]).
const String callActivityId = 'call';

/// Colours the call pills add to the dashboard's tokens.
abstract final class CallColors {
  static const Color green = DashColors.charging; // #30D158
}

/// Called when a button on the pill is pressed.
typedef CallActionHandler = void Function(CallEvent event, CallAction action);

/// A call or meeting on the pill: joining, or just ended. [window] is how long it stays before
/// handing back. [length] is how long the call lasted, for the ended state.
Activity buildCallActivity(
  CallEvent event, {
  required Duration window,
  Duration? length,
  required CallActionHandler onAction,
}) {
  return Activity(
    id: callActivityId,
    priority: ActivityPriority.call,
    autoDismissAfter: window,
    // The joined pill counts down its last 2 s; a Call ended pill that arrives on its own (2.5 s) its
    // last 1.5 s. The 0.9 s beat of a call ending under its own pill is too short to count.
    holdCue: !event.state.isExit || window > const Duration(seconds: 1),
    holdCueStyle: event.state.isExit
        ? HoldCueStyle.call.withSpan(CallMotion.endedHairlineSpan)
        : HoldCueStyle.call.withSpan(CallMotion.hairlineSpan),
    collapsedBuilder: (context, state) => CallPill(event: event, length: length, expanded: false, onAction: onAction),
    expandedBuilder: (context, state) => CallPill(event: event, length: length, expanded: true, onAction: onAction),
  );
}

/// What the pill says for one call, with the fallbacks for missing data.
class CallCopy {
  CallCopy(this.event, {this.length});

  final CallEvent event;
  final Duration? length;

  CallState get state => event.state;

  bool get hasApp => event.appName.trim().isNotEmpty;
  bool get hasTitle => (event.title ?? '').trim().isNotEmpty;
  String get _app => event.appName.trim();

  /// Line 1 while the call is going on: the meeting's title, falling back to the app and then
  /// to a generic line.
  String get name {
    if (hasTitle) return event.title!.trim();
    if (hasApp) return _app;
    return 'Call in progress';
  }

  /// Line 1 of a call that ended: the same, but a call nobody knows anything about is just "Call".
  String get endedName {
    if (hasTitle) return event.title!.trim();
    if (hasApp) return _app;
    return 'Call';
  }

  String get kind => event.isVideo ? 'Video' : 'Voice';

  /// What the Open button names for a screen reader.
  String get openLabel => hasApp ? _app : 'call';

  /// Line 2. A titled call names its app and what kind of call it is ("Google Meet · Video"); a
  /// call with no title (Discord) has the app as line 1 and says "Voice · Live"; a call nobody
  /// knows anything about says "Active call · Voice". Once over, the last words are "Call ended".
  String get subtitle {
    if (state == CallState.ended) {
      if (hasTitle) return hasApp ? '$_app · Call ended' : 'Call ended';
      if (hasApp) return '$kind · Call ended';
      return 'Call ended';
    }
    if (hasTitle) return hasApp ? '$_app · $kind' : kind;
    if (hasApp) return '$kind · Live';
    return 'Active call · $kind';
  }

  String? get lengthText => length == null ? null : formatDuration(length!);

  String get semantics {
    final who = hasTitle ? event.title!.trim() : (hasApp ? _app : 'a call');
    final via = hasApp ? ' on $_app' : '';
    return switch (state) {
      CallState.inCall => hasTitle || hasApp ? 'In a ${kind.toLowerCase()} call, $who$via.' : 'Call in progress.',
      CallState.ended => 'Call ended${lengthText == null ? '' : ', $lengthText'}.',
    };
  }
}

/// The pill's content for one call, collapsed or expanded.
class CallPill extends StatelessWidget {
  const CallPill({super.key, required this.event, required this.expanded, required this.onAction, this.length});

  final CallEvent event;
  final bool expanded;
  final Duration? length;
  final CallActionHandler onAction;

  @override
  Widget build(BuildContext context) {
    return _CallSwitcher(
      callId: event.id,
      child: _CallBody(
        key: ValueKey('${event.id}/$expanded'),
        event: event,
        length: length,
        expanded: expanded,
        onAction: onAction,
      ),
    );
  }
}

/// A different call taking the surface slides: the old one leaves to the left
/// (fading in 120 ms), the new one comes in from the right a beat later. The
/// same call changing state is not a swap and passes straight through.
class _CallSwitcher extends StatelessWidget {
  const _CallSwitcher({required this.callId, required this.child});

  final String callId;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return AnimatedSwitcher(
      duration: reduce ? const Duration(milliseconds: 140) : const Duration(milliseconds: 280),
      // Tight constraints: the content fills the pill (and so centres in it).
      layoutBuilder: (current, previous) =>
          Stack(fit: StackFit.expand, alignment: Alignment.topCenter, children: [...previous, ?current]),
      transitionBuilder: (child, animation) {
        if (reduce) return FadeTransition(opacity: animation, child: child);
        return AnimatedBuilder(
          animation: animation,
          child: child,
          builder: (context, child) {
            final leaving = animation.status == AnimationStatus.reverse;
            if (leaving) {
              final t = Curves.easeIn.transform(((1 - animation.value) / 0.43).clamp(0.0, 1.0));
              return Opacity(
                opacity: 1 - t,
                child: Transform.translate(offset: Offset(-18 * t, 0), child: child),
              );
            }
            final t = Curves.easeOutCubic.transform(((animation.value - 0.14) / 0.86).clamp(0.0, 1.0));
            return Opacity(
              opacity: t,
              child: Transform.translate(offset: Offset(18 * (1 - t), 0), child: child),
            );
          },
        );
      },
      child: KeyedSubtree(key: ValueKey<String>(callId), child: child),
    );
  }
}

class _CallBody extends StatefulWidget {
  const _CallBody({super.key, required this.event, required this.expanded, required this.onAction, this.length});

  final CallEvent event;
  final bool expanded;
  final Duration? length;
  final CallActionHandler onAction;

  @override
  State<_CallBody> createState() => _CallBodyState();
}

class _CallBodyState extends State<_CallBody> with TickerProviderStateMixin {
  /// Arrival clock: the joined stagger is 300 ms; a pill that arrives already ended also brings in
  /// its handset and "Ended" (to 330 ms). Reduce Motion: everything together in 150 ms.
  late final AnimationController _arrive = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: widget.event.state.isExit ? 340 : CallMotion.staggerMs),
  );

  /// How ended the look is: 0 while the call is going, 1 once it has ended. A pill whose call ends
  /// while it is on screen runs this 0 -> 1 in place (motion spec #09/#11/#13).
  late final AnimationController _end = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: CallMotion.endMs),
    value: widget.event.state.isExit ? 1 : 0,
  );

  /// Reduce Motion: a 160 ms fade into the ended look instead of the choreography.
  late final AnimationController _reducedFade = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: CallMotion.endReducedMs),
    value: 1,
  );

  bool _reduce = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (_reduce) _arrive.duration = const Duration(milliseconds: CallMotion.reducedMs);
    if (!_arrive.isAnimating && _arrive.value == 0) _arrive.forward();
  }

  @override
  void didUpdateWidget(covariant _CallBody old) {
    super.didUpdateWidget(old);
    final wasEnded = old.event.state.isExit;
    if (!wasEnded && widget.event.state.isExit) {
      if (_reduce) {
        _end.value = 1;
        _reducedFade.forward(from: 0.35);
      } else {
        _end.forward(from: 0);
      }
    }
  }

  @override
  void dispose() {
    _arrive.dispose();
    _end.dispose();
    _reducedFade.dispose();
    super.dispose();
  }

  bool get _ended => _end.value > 0;

  // ── the clocks ─────────────────────────────────────────────────────────────────────────────────

  double get _arriveMs => _arrive.value * _arrive.duration!.inMilliseconds;
  double get _endMs => _end.value * CallMotion.endMs;

  /// 0..1 progress of an arrival part (it starts [start] ms in and lasts [ms]).
  double _arrival(int start, int ms) {
    if (_arrive.value >= 1) return 1;
    if (_reduce) return (_arriveMs / CallMotion.reducedMs).clamp(0.0, 1.0);
    return ((_arriveMs - start) / ms).clamp(0.0, 1.0);
  }

  /// 0..1 progress of a part of the going-to-ended morph, eased by [curve].
  double _morph(int start, int ms, [Curve curve = Curves.linear]) {
    if (_end.value >= 1) return 1;
    if (_end.value <= 0) return 0;
    if (_reduce) return 1;
    return curve.transform(((_endMs - start) / ms).clamp(0.0, 1.0));
  }

  /// One part of the arrival: it fades in, moves by [dy], and grows from [scaleFrom] (or draws in
  /// along x from [scaleXFrom]).
  Widget _in(
    Widget child, {
    required int start,
    required int ms,
    double dy = 0,
    double scaleFrom = 1,
    Curve scaleCurve = kCurveExpand,
    double scaleXFrom = 1,
    Alignment alignment = Alignment.center,
  }) {
    if (_arrive.value >= 1) return child;
    final p = _arrival(start, ms);
    final move = _reduce ? 1.0 : kCurveExpand.transform(p);
    var out = child;
    final scale = _reduce ? 1.0 : scaleFrom + (1 - scaleFrom) * scaleCurve.transform(p);
    if (scale != 1) out = Transform.scale(scale: scale, alignment: alignment, child: out);
    if (scaleXFrom != 1 && !_reduce) {
      out = Transform.scale(scaleX: scaleXFrom + (1 - scaleXFrom) * move, alignment: Alignment.centerLeft, child: out);
    }
    if (dy != 0 && !_reduce) out = Transform.translate(offset: Offset(0, dy * (1 - move)), child: out);
    return Opacity(opacity: Curves.easeOutCubic.transform(p), child: out);
  }

  @override
  Widget build(BuildContext context) {
    final copy = CallCopy(widget.event, length: widget.length);
    return Semantics(
      label: copy.semantics,
      excludeSemantics: true,
      liveRegion: true,
      child: FadeTransition(
        opacity: _reducedFade,
        child: AnimatedBuilder(
          animation: Listenable.merge([_arrive, _end]),
          builder: (context, _) => widget.expanded ? _buildExpanded(copy) : _buildCollapsed(copy),
        ),
      ),
    );
  }

  Widget _mark(Rect rect, double dimT, {int start = CallMotion.markStart, int ms = CallMotion.markMs, bool circular = false}) {
    final mark = Opacity(
      opacity: 1 - (1 - CallPillTokens.endedMarkOpacity) * dimT,
      child: CallMarkSquircle(event: widget.event, size: rect.width, circular: circular),
    );
    return Positioned.fromRect(
      rect: rect,
      child: _in(mark, start: start, ms: ms, dy: -4, scaleFrom: 0.84, scaleCurve: kCurvePop),
    );
  }

  /// The live event's copy, for the words that fade out as the call ends.
  CallCopy get _liveCopy => CallCopy(
    CallEvent(
      id: widget.event.id,
      state: CallState.inCall,
      appName: widget.event.appName,
      appId: widget.event.appId,
      title: widget.event.title,
      isVideo: widget.event.isVideo,
      connectedAt: widget.event.connectedAt,
      icon: widget.event.icon,
      actions: widget.event.actions,
    ),
  );

  // ── collapsed (253 × 41): a 237 wide content box, 8 in from each side ─────────────────────────
  Widget _buildCollapsed(CallCopy copy) {
    final event = widget.event;
    final width = CallPillTokens.collapsedPill.width - 2 * CallLayouts.collapsedInset;
    final live = CallLayouts.collapsed(width);
    final over = CallLayouts.collapsed(width, ended: true);

    final dimT = _morph(0, CallMotion.endMarkMs, kCurveBreath);
    final titleT = _morph(0, CallMotion.endTitleMs, kCurveBreath);
    final durationT = _morph(0, CallMotion.endDurationMs, kCurveBreath);
    final dotT = _morph(0, CallMotion.endDotMs, kCurveCollapse);
    final glyphT = _morph(CallMotion.endedCollapsedGlyphStart, CallMotion.endedCollapsedGlyphMs, kCurveExpand);
    final titleRect = Rect.lerp(live.title.rect, over.title.rect, titleT)!;
    final title = CallText(
      rect: titleRect,
      size: live.title.size,
      weight: live.title.weight,
      letterSpacing: live.title.letterSpacing,
    );
    // A pill that arrives already ended brings its handset in with the arrival; one that was live
    // brings it in as the call ends.
    final glyph = _arrival(CallMotion.endedFreshGlyphStart, CallMotion.endedFreshGlyphMs) * glyphT;
    final showLength = !_ended || widget.length != null;

    Widget row(Widget child) => _in(child, start: CallMotion.collapsedRowStart, ms: CallMotion.collapsedRowMs, dy: -6);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: CallLayouts.collapsedInset),
      child: Stack(
        children: [
          _mark(live.mark, dimT, start: CallMotion.collapsedMarkStart, ms: CallMotion.collapsedMarkMs, circular: true),
          Positioned.fromRect(
            rect: title.rect,
            child: row(
              callTextBox(
                title,
                _end.value >= 1 ? copy.endedName : copy.name,
                Color.lerp(CallPillTokens.textPrimary, CallPillTokens.endedTitle, titleT)!,
              ),
            ),
          ),
          // The live dot, then the handset it turns into, then the length: packed against the right
          // edge. An ended call whose length nobody knows shows none (nothing to count or freeze).
          callCollapsedTail(
            leadSlot: _ended ? 16.4 : 10.6,
            lead: _ended
                ? Opacity(
                    opacity: glyph,
                    child: Transform.translate(
                      offset: Offset(0, -4 * (1 - glyph)),
                      child: const Icon(Icons.phone, size: 11, color: CallPillTokens.endedHandset),
                    ),
                  )
                : (_end.value < 1
                      ? Opacity(
                          opacity: 1 - dotT,
                          child: Transform.scale(scale: 1 - 0.5 * dotT, child: LiveDot(size: live.dot!.width)),
                        )
                      : null),
            duration: row(
              showLength
                  ? callDurationBox(
                      live.duration!,
                      since: event.connectedAt,
                      fixed: _ended ? widget.length : (event.connectedAt == null ? Duration.zero : null),
                      color: Color.lerp(CallPillTokens.textPrimary, CallPillTokens.endedDuration, durationT),
                    )
                  : const SizedBox.shrink(),
            ),
          ),
        ],
      ),
    );
  }

  // ── expanded (360 × 136: a 348 × 124 card inside the 6 pt margin) ──────────────────────────────
  Widget _buildExpanded(CallCopy copy) {
    final event = widget.event;
    final live = CallLayouts.joinedExpanded;
    final over = CallLayouts.endedExpanded;
    final video = event.isVideo;

    // The going-to-ended morph (all 0 on a live pill, all 1 on an ended one).
    final dimT = _morph(0, CallMotion.endMarkMs, kCurveBreath);
    final titleT = _morph(0, CallMotion.endTitleMs, kCurveBreath);
    final durationT = _morph(0, CallMotion.endDurationMs, kCurveBreath);
    final subtitleT = _morph(0, CallMotion.endSubtitleMs, Curves.easeInOut);
    final dotT = _morph(0, CallMotion.endDotMs, kCurveCollapse);
    final openT = _morph(0, CallMotion.endOpenMs, kCurveCollapse);
    final settleT = _morph(0, CallMotion.endSettleMs, kCurveSettle);
    final glyphT = _morph(CallMotion.endedGlyphStart, CallMotion.endedGlyphMs, kCurveExpand);

    // A pill that arrives already ended brings its handset and "Ended" in with the arrival.
    final handset = _arrival(CallMotion.endedFreshGlyphStart, CallMotion.endedFreshGlyphMs) * glyphT;
    final label = _arrival(CallMotion.endedFreshLabelStart, CallMotion.endedFreshLabelMs) * glyphT;

    final titleColor = Color.lerp(CallPillTokens.textPrimary, CallPillTokens.endedTitle, titleT)!;
    final durationRect = Rect.lerp(live.duration!.rect, over.duration!.rect, settleT)!;
    final duration = CallText(
      rect: durationRect,
      size: live.duration!.size,
      weight: live.duration!.weight,
      letterSpacing: live.duration!.letterSpacing,
    );
    final liveSub = _liveCopy.subtitle;
    final overSub = copy.state == CallState.ended ? copy.subtitle : CallCopy(event, length: widget.length).subtitle;

    return Padding(
      padding: const EdgeInsets.all(CallPillTokens.pillMargin),
      child: DashSurface(
        radius: BorderRadius.circular(CallPillTokens.rCard),
        child: SizedBox.expand(
          child: Stack(
            children: [
              _mark(live.mark, dimT),
              Positioned.fromRect(
                rect: live.title.rect,
                child: _in(
                  callTextBox(live.title, _end.value >= 1 ? copy.endedName : copy.name, titleColor),
                  start: CallMotion.titleStart,
                  ms: CallMotion.titleMs,
                  dy: -4,
                ),
              ),
              Positioned.fromRect(
                rect: live.subtitle!.rect,
                child: _in(
                  Stack(
                    alignment: Alignment.centerLeft,
                    children: [
                      // The going-on words fade out as the ended ones fade in, in the same place.
                      if (_end.value < 1)
                        Opacity(
                          opacity: 1 - subtitleT,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Flexible(
                                child: callTextBox(live.subtitle!, liveSub, CallPillTokens.textSecondary, fill: false),
                              ),
                              if (video) ...[
                                const SizedBox(width: 6),
                                const Icon(Icons.videocam_rounded, size: 14, color: CallPillTokens.textSecondary),
                              ],
                            ],
                          ),
                        ),
                      if (_ended)
                        Opacity(
                          opacity: subtitleT,
                          child: callTextBox(live.subtitle!, overSub, CallPillTokens.endedSubtitle, fill: false),
                        ),
                    ],
                  ),
                  start: CallMotion.titleStart,
                  ms: CallMotion.titleMs,
                  dy: -4,
                ),
              ),
              Positioned.fromRect(
                rect: live.divider!,
                // The divider draws in left to right on arrival and then stays fixed.
                child: _in(
                  const ColoredBox(color: CallPillTokens.cardDivider),
                  start: CallMotion.dividerStart,
                  ms: CallMotion.dividerMs,
                  scaleXFrom: 0,
                ),
              ),
              if (_ended)
                Positioned.fromRect(
                  rect: over.handset!,
                  child: Opacity(
                    opacity: handset,
                    child: Transform.translate(
                      offset: Offset(0, 3 * (1 - handset)),
                      child: const Icon(Icons.phone, size: 12.5, color: CallPillTokens.endedHandset),
                    ),
                  ),
                ),
              if (_end.value < 1)
                Positioned.fromRect(
                  rect: live.dot!,
                  child: _in(
                    Opacity(
                      opacity: 1 - dotT,
                      child: Transform.scale(
                        scale: 1 - 0.5 * dotT,
                        child: LiveDot(size: live.dot!.width),
                      ),
                    ),
                    start: CallMotion.rowStart,
                    ms: CallMotion.rowMs,
                    dy: 4,
                  ),
                ),
              Positioned.fromRect(
                rect: duration.rect,
                child: _in(
                  callDurationBox(
                    duration,
                    since: event.connectedAt,
                    fixed: _ended
                        ? (widget.length ?? Duration.zero)
                        : (event.connectedAt == null ? Duration.zero : null),
                    color: Color.lerp(CallPillTokens.textPrimary, CallPillTokens.endedDuration, durationT),
                  ),
                  start: CallMotion.rowStart,
                  ms: CallMotion.rowMs,
                  dy: 4,
                ),
              ),
              if (_ended)
                Positioned.fromRect(
                  rect: over.endedLabel!,
                  child: Opacity(
                    opacity: label,
                    child: Transform.translate(
                      offset: Offset(0, 3 * (1 - label)),
                      child: const Align(
                        alignment: Alignment.centerRight,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.check_rounded, size: 13, color: CallPillTokens.endedLabel),
                            SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                'Ended',
                                maxLines: 1,
                                softWrap: false,
                                overflow: TextOverflow.clip,
                                style: TextStyle(
                                  color: CallPillTokens.endedLabel,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w400,
                                  height: 1.2,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              if (_end.value < 1)
                Positioned.fromRect(
                  rect: live.open!,
                  child: IgnorePointer(
                    ignoring: _ended,
                    child: _in(
                      Opacity(
                        opacity: 1 - openT,
                        child: Transform.scale(
                          scale: 1 - 0.08 * openT,
                          child: OpenCapsule(
                            label: 'Open ${copy.openLabel}',
                            onTap: () => widget.onAction(widget.event, CallAction.open),
                          ),
                        ),
                      ),
                      start: CallMotion.openStart,
                      ms: CallMotion.openMs,
                      scaleFrom: 0.94,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
