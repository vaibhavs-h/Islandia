import 'dart:async';

import 'package:flutter/material.dart';

import '../engine/activity.dart';
import '../shell/motion.dart';
import '../shell/motion_widgets.dart';
import 'call_provider.dart';
import 'dashboard_tokens.dart';
import 'duration_format.dart';

/// The id every call pill registers under. There is only ever one call surface;
/// a second call replaces the first inside it (see [_CallSwitcher]).
const String callActivityId = 'call';

/// Colours the call pills add to the dashboard's tokens.
abstract final class CallColors {
  static const Color green = DashColors.charging; // #30D158
  static const Color sky = DashColors.download; // #38BDF8
  static const Color amber = DashColors.warning; // #FF9F0A
  static const Color red = DashColors.critical; // #FF5E57

  /// The pill's own fill and edge for a missed or declined call: the same near
  /// black red as a ringing timer.
  static const Color missedSurface = Color(0xFF150A0A);
  static const Color missedEdge = Color(0xFFFF453A);

  /// The dark red a finished call's glyph sits in.
  static const Color endedDisc = Color(0xFF3A1E1D);

  static const Color accept = Color(0xFF30D158);
  static const Color acceptHover = Color(0xFF3EE066);
  static const Color decline = Color(0xFFFF453A);
  static const Color declineHover = Color(0xFFFF5F55);
  static const Color leave = Color(0xFF2A1214);
  static const Color leaveHover = Color(0xFF3A191C);

  /// The monogram disc, lit from the top left.
  static const Color monogramLight = Color(0xFF55595F);
  static const Color monogramDark = Color(0xFF2B2C30);
}

/// How an app shows on a call pill: a small coloured tile with a glyph, the way
/// the designs draw FaceTime, Zoom, Meet, Teams, Discord and Slack. Anything
/// else falls back to the app's own icon (native sends it) or a plain phone.
class CallBrand {
  const CallBrand({required this.tile, required this.glyph, required this.glyphColor, this.circular = false});

  final Color tile;
  final IconData glyph;
  final Color glyphColor;

  /// WhatsApp's mark is a circle; the others are rounded squares.
  final bool circular;

  /// A white tile cannot be a solid disc behind a white glyph; it sits on a
  /// dark disc with its glyph in colour instead.
  bool get onLight => tile == Colors.white;

  static const Map<String, CallBrand> _known = {
    'facetime': CallBrand(tile: Color(0xFF30D158), glyph: Icons.videocam_rounded, glyphColor: Colors.white),
    'whatsapp': CallBrand(tile: Color(0xFF25D366), glyph: Icons.call_rounded, glyphColor: Colors.white, circular: true),
    'zoom': CallBrand(tile: Color(0xFF0A84FF), glyph: Icons.videocam_rounded, glyphColor: Colors.white),
    'teams': CallBrand(tile: Colors.white, glyph: Icons.groups_rounded, glyphColor: Color(0xFF5059C9)),
    'discord': CallBrand(tile: Color(0xFF5865F2), glyph: Icons.headset_mic_rounded, glyphColor: Colors.white),
    'slack': CallBrand(tile: Colors.white, glyph: Icons.tag_rounded, glyphColor: Color(0xFF611F69)),
    'meet': CallBrand(tile: Colors.white, glyph: Icons.videocam_rounded, glyphColor: Color(0xFF00832D)),
    'telegram': CallBrand(tile: Color(0xFF2AABEE), glyph: Icons.send_rounded, glyphColor: Colors.white),
    'skype': CallBrand(tile: Color(0xFF00AFF0), glyph: Icons.call_rounded, glyphColor: Colors.white),
    'webex': CallBrand(tile: Color(0xFF07C160), glyph: Icons.videocam_rounded, glyphColor: Colors.white),
    'signal': CallBrand(tile: Color(0xFF3A76F0), glyph: Icons.chat_bubble_rounded, glyphColor: Colors.white),
  };

  /// The brand for an app or service name ("Google Meet", "Microsoft Teams"),
  /// or null when it is not one the designs draw.
  static CallBrand? of(String appName) {
    final name = appName.toLowerCase();
    for (final entry in _known.entries) {
      if (name.contains(entry.key)) return entry.value;
    }
    return null;
  }
}

/// Called when a button on the pill is pressed.
typedef CallActionHandler = void Function(CallEvent event, CallAction action);

/// How long "Connected" (the check) shows before the pill moves on to the
/// running length.
const Duration callConnectedBeat = Duration(milliseconds: 1100);

/// A call or meeting on the pill. [window] is how long it stays before handing
/// back (null: until it ends, as an incoming call does). [length] is how long
/// the call lasted, for the ended state.
Activity buildCallActivity(CallEvent event, {Duration? window, Duration? length, required CallActionHandler onAction}) {
  final missed = event.state == CallState.missed || event.state == CallState.declined;
  return Activity(
    id: callActivityId,
    priority: ActivityPriority.call,
    autoDismissAfter: window,
    holdCue: window != null && !event.state.isExit,
    holdsExpanded: event.state.isRinging,
    // The collapsed pill itself turns red; expanded, the pill stays black and
    // its card carries the red.
    surface: missed
        ? const ActivitySurface(
            background: CallColors.missedSurface,
            edge: CallColors.missedEdge,
            edgeCollapsed: 0.9,
            edgeExpanded: 0,
            expandedBackground: Colors.black,
          )
        : null,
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
  CallBrand? get brand => hasApp ? CallBrand.of(event.appName) : null;

  /// A call in progress is a meeting or a call with no person to show: its
  /// face is the app, not initials.
  bool get isMeeting => state == CallState.waiting || state == CallState.connected || state == CallState.inCall;

  /// Line 1: who or what, falling back to the app and then to a generic line.
  String get name {
    if (hasTitle) return event.title!.trim();
    if (hasApp) return event.appName.trim();
    return 'Call in progress';
  }

  /// The app as line 2 names it: "FaceTime Audio", "Slack Huddle", "Zoom". Null
  /// when line 1 already is the app.
  String? get source {
    if (!hasApp || !hasTitle || state == CallState.ended) return null;
    return sourceLabel;
  }

  String get sourceLabel {
    final app = event.appName.trim();
    final lower = app.toLowerCase();
    if (lower == 'facetime') return event.isVideo ? 'FaceTime Video' : 'FaceTime Audio';
    if (lower == 'slack') return 'Slack Huddle';
    return app;
  }

  String get kind => event.isVideo ? 'Video' : 'Voice';

  /// The status words, without their colour.
  String get status => switch (state) {
    CallState.incoming => event.isVideo ? 'Incoming video' : 'Incoming call',
    CallState.outgoing => 'Calling…',
    CallState.waiting => 'Waiting for host to admit you',
    CallState.connected => 'Connected',
    CallState.inCall => hasApp || hasTitle ? kind : 'Active call',
    CallState.ended => 'Call ended',
    CallState.missed => 'Missed call',
    CallState.declined => 'Declined',
  };

  Color get accent => switch (state) {
    CallState.incoming || CallState.connected || CallState.inCall => CallColors.green,
    CallState.outgoing => CallColors.sky,
    CallState.waiting => CallColors.amber,
    CallState.missed || CallState.declined => CallColors.red,
    CallState.ended => DashColors.textSecondary,
  };

  /// The ring's colour is the state's: green ringing in, sky calling out,
  /// amber waiting, green once connected.
  Color get ringColor => switch (state) {
    CallState.outgoing => CallColors.sky,
    CallState.waiting => CallColors.amber,
    _ => CallColors.green,
  };

  /// The faint wash on the expanded card: its colour, where it is lit from and
  /// how strongly. Only some states have one.
  ({Color color, Alignment from, double alpha})? get wash => switch (state) {
    CallState.incoming when !event.isVideo && event.can(CallAction.accept) && event.can(CallAction.decline) => (
      color: CallColors.green,
      from: const Alignment(0.55, -1.1),
      alpha: 0.14,
    ),
    CallState.waiting => (color: CallColors.amber, from: const Alignment(-0.7, 0.0), alpha: 0.09),
    CallState.connected => (color: CallColors.green, from: const Alignment(-0.7, 0.0), alpha: 0.12),
    _ => null,
  };

  IconData get glyph => switch (state) {
    CallState.ended || CallState.missed || CallState.declined => Icons.call_end_rounded,
    _ => event.isVideo ? Icons.videocam_rounded : Icons.call_rounded,
  };

  /// "MM:SS" since the call connected; null when that is not known.
  String? duration(DateTime now) {
    final since = event.connectedAt;
    if (since == null) return null;
    final d = now.difference(since);
    return formatDuration(d.isNegative ? Duration.zero : d);
  }

  String? get lengthText => length == null ? null : formatDuration(length!);

  String get semantics {
    final who = hasTitle ? event.title!.trim() : (hasApp ? event.appName.trim() : 'a call');
    final via = hasApp ? ' on ${event.appName.trim()}' : '';
    return switch (state) {
      CallState.incoming => 'Incoming ${event.isVideo ? 'video' : 'voice'} call from $who$via. Press to open.',
      CallState.outgoing => 'Calling $who$via.',
      CallState.waiting => '$who$via. Waiting for host to admit you.',
      CallState.connected => 'Connected to $who$via.',
      CallState.inCall => hasTitle || hasApp ? 'In a ${kind.toLowerCase()} call, $who$via.' : 'Call in progress.',
      CallState.ended => 'Call ended${lengthText == null ? '' : ', $lengthText'}.',
      CallState.missed => 'Missed call from $who$via.',
      CallState.declined => 'Declined call from $who$via.',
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
  /// The ringing ripple, the glyph's tilt and the calling dots: one loop that
  /// only runs while the call is actually ringing.
  late final AnimationController _ring = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600));

  /// The waiting room's slow breathing.
  late final AnimationController _breath = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  );

  /// The arrival: the face pops in, then the buttons rise.
  late final AnimationController _arrive = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 360),
  );

  Timer? _tick;
  final DateTime _createdAt = DateTime.now();
  bool _reduce = false;

  CallState get _state => widget.event.state;

  @override
  void initState() {
    super.initState();
    _syncLoops();
    _syncTick();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (_reduce) {
      _arrive.value = 1;
    } else if (!_arrive.isAnimating && _arrive.value == 0) {
      _arrive.forward();
    }
    _syncLoops();
  }

  @override
  void didUpdateWidget(covariant _CallBody old) {
    super.didUpdateWidget(old);
    _syncLoops();
    _syncTick();
  }

  void _syncLoops() {
    final ringing = !_reduce && (_state == CallState.incoming || _state == CallState.outgoing);
    if (ringing && !_ring.isAnimating) {
      _ring.repeat();
    } else if (!ringing && _ring.isAnimating) {
      _ring.stop();
    }
    final waiting = !_reduce && _state == CallState.waiting;
    if (waiting && !_breath.isAnimating) {
      _breath.repeat(reverse: true);
    } else if (!waiting && _breath.isAnimating) {
      _breath.stop();
    }
  }

  /// Only a call in progress has anything that changes with time: the running
  /// length, and "Connected" giving way to it.
  void _syncTick() {
    final needs = _state == CallState.connected || _state == CallState.inCall;
    if (needs && _tick == null) {
      _tick = Timer.periodic(const Duration(milliseconds: 250), (_) {
        if (mounted) setState(() {});
      });
    } else if (!needs) {
      _tick?.cancel();
      _tick = null;
    }
  }

  @override
  void dispose() {
    _tick?.cancel();
    _ring.dispose();
    _breath.dispose();
    _arrive.dispose();
    super.dispose();
  }

  /// "Connected" and its check hold for a beat, then the call just runs.
  bool get _showingConnectedBeat {
    if (_state != CallState.connected) return false;
    final since = widget.event.connectedAt ?? _createdAt;
    return DateTime.now().difference(since) < callConnectedBeat;
  }

  @override
  Widget build(BuildContext context) {
    final copy = CallCopy(widget.event, length: widget.length);
    final body = widget.expanded ? _buildExpanded(copy) : _buildCollapsed(copy);
    return Semantics(label: copy.semantics, excludeSemantics: true, liveRegion: true, child: body);
  }

  // ── collapsed (253 × 41) ───────────────────────────────────────────────────
  static TextStyle _name(double size, FontWeight weight, [Color color = Colors.white]) =>
      TextStyle(color: color, fontSize: size, fontWeight: weight, letterSpacing: -0.1, height: 1.2);

  Widget _buildCollapsed(CallCopy copy) {
    final state = _state;
    final beat = _showingConnectedBeat;

    final Widget text;
    switch (state) {
      case CallState.outgoing:
        text = _twoLine(
          Text(copy.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: _name(11.5, FontWeight.w600)),
          _Ellipsis(base: 'Calling', loop: _ring, color: CallColors.sky),
        );
      case CallState.ended:
        text = _twoLine(
          Text(
            copy.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: _name(11.5, FontWeight.w600, const Color(0xFFE5E5EA)),
          ),
          Text(
            copy.lengthText == null ? 'Ended' : 'Ended · ${copy.lengthText}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: DashColors.textMuted,
              fontSize: 10.5,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        );
      case CallState.missed:
      case CallState.declined:
        text = _twoLine(
          Text(copy.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: _name(11.5, FontWeight.w600)),
          Text(
            state == CallState.missed ? 'Missed' : 'Declined',
            maxLines: 1,
            style: const TextStyle(color: CallColors.red, fontSize: 10.5, fontWeight: FontWeight.w500),
          ),
        );
      case CallState.incoming:
        final plain = !copy.hasTitle;
        text = Text(
          plain && copy.hasApp ? '${copy.name} · Incoming call' : copy.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: plain ? _name(12, FontWeight.w500) : _name(12.5, FontWeight.w600),
        );
      case CallState.waiting:
      case CallState.connected:
      case CallState.inCall:
        final unknown = !copy.hasTitle && !copy.hasApp;
        text = Text(
          copy.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: unknown ? _name(12, FontWeight.w500) : _name(12, FontWeight.w600),
        );
    }

    // A call that just ended, was missed or declined is a single centred group.
    if (state.isExit) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Center(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _collapsedFace(copy, beat),
              const SizedBox(width: 6),
              Flexible(child: text),
            ],
          ),
        ),
      );
    }

    final trailing = _collapsedTrailing(copy, beat);
    return Padding(
      padding: const EdgeInsets.fromLTRB(7, 0, 8, 0),
      child: Row(
        children: [
          _collapsedFace(copy, beat),
          const SizedBox(width: 6),
          Expanded(child: text),
          if (trailing != null) ...[const SizedBox(width: 8), trailing],
        ],
      ),
    );
  }

  Widget _twoLine(Widget line1, Widget line2) =>
      Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [line1, line2]);

  /// The 28 pt slot on the left: a ring round the face while it rings or waits,
  /// a solid disc once connected, a dim one once over.
  Widget _collapsedFace(CallCopy copy, bool beat) {
    final state = _state;
    final event = widget.event;
    const slot = 30.0;

    Widget face;
    Color? ring;
    switch (state) {
      case CallState.incoming:
      case CallState.outgoing:
        ring = copy.ringColor;
        face = _PersonFace(event: event, copy: copy, size: 22, collapsed: true);
      case CallState.waiting:
        ring = copy.ringColor;
        face = _BrandDisc(size: 22, event: event, copy: copy, collapsed: true, dark: const Color(0xFF18181A));
      case CallState.connected:
      case CallState.inCall:
        if (beat) {
          face = const CheckPop(size: 24, circleColor: CallColors.green, checkColor: Colors.white);
        } else if (!copy.hasApp && !copy.hasTitle) {
          face = const Icon(Icons.call_rounded, size: 17, color: CallColors.green);
        } else {
          face = _LiveFace(size: 25, icon: copy.glyph, event: event, copy: copy);
        }
      case CallState.ended:
      case CallState.missed:
      case CallState.declined:
        final missed = state != CallState.ended;
        face = Container(
          width: 24,
          height: 24,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: missed ? const Color(0xFF381414) : const Color(0xFF2A1414),
            shape: BoxShape.circle,
          ),
          child: Icon(Icons.call_end_rounded, size: 13, color: missed ? CallColors.red : const Color(0xFFC94038)),
        );
    }

    return _ArriveHero(
      animation: _arrive,
      child: SizedBox(
        width: slot,
        height: slot,
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.center,
          children: [
            if (ring != null)
              Positioned.fill(
                child: _Ring(
                  state: state,
                  color: ring,
                  loop: _ring,
                  breath: _breath,
                  reduce: _reduce,
                  width: state == CallState.waiting ? 2.0 : 1.5,
                  glow: true,
                  // Ripples stay inside the 41 pt pill.
                  maxRipple: 34 / slot,
                ),
              ),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 180),
              child: KeyedSubtree(key: ValueKey('${state.name}/$beat'), child: face),
            ),
          ],
        ),
      ),
    );
  }

  Widget? _collapsedTrailing(CallCopy copy, bool beat) {
    final now = DateTime.now();
    final unknown = !copy.hasTitle && !copy.hasApp;
    final timeColor = unknown ? DashColors.textMuted : const Color(0xFF98989D);
    switch (_state) {
      case CallState.incoming:
        final video = widget.event.isVideo;
        return _GlyphDot(
          icon: video ? Icons.videocam_rounded : Icons.call_rounded,
          color: CallColors.green,
          loop: _ring,
          tilt: !video,
          nod: video,
        );
      case CallState.outgoing:
        return _GlyphDot(
          icon: widget.event.isVideo ? Icons.videocam_rounded : Icons.call_rounded,
          color: CallColors.sky,
        );
      case CallState.waiting:
        return const _TrailingText('Waiting', color: CallColors.amber, key: ValueKey('waiting'));
      case CallState.connected:
        if (beat) return const _TrailingText('Connected', color: CallColors.green, key: ValueKey('connected'));
        return _TrailingText(copy.duration(now) ?? '', color: timeColor, time: true, key: const ValueKey('time'));
      case CallState.inCall:
        return _TrailingText(copy.duration(now) ?? '', color: timeColor, time: true, key: const ValueKey('time'));
      case CallState.ended:
      case CallState.missed:
      case CallState.declined:
        return null;
    }
  }

  // ── expanded (360 × 136: a 348 × 124 card inside the 6 pt margin) ──────────
  Widget _buildExpanded(CallCopy copy) {
    return _state.isExit ? _buildExit(copy) : _buildTwoRow(copy);
  }

  /// The wash that lights the card in the state's colour.
  Widget _wash(({Color color, Alignment from, double alpha}) wash) {
    return Positioned.fill(
      child: IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            gradient: RadialGradient(
              center: wash.from,
              radius: 1.0,
              colors: [
                wash.color.withValues(alpha: wash.alpha),
                wash.color.withValues(alpha: 0),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Who and what on top (a 44 pt face), the button row underneath. A 348 × 124
  /// card inside the pill's 6 pt margin, 14 pt of padding all round.
  Widget _buildTwoRow(CallCopy copy) {
    final wash = copy.wash;
    return Padding(
      padding: const EdgeInsets.all(6),
      child: DashSurface(
        radius: BorderRadius.circular(18),
        child: SizedBox.expand(
          child: Stack(
            children: [
              ?(wash == null ? null : _wash(wash)),
              Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  children: [
                    SizedBox(
                      height: 44,
                      child: Row(
                        children: [
                          _expandedFace(copy),
                          const SizedBox(width: 12),
                          Expanded(child: _expandedText(copy)),
                        ],
                      ),
                    ),
                    const Spacer(),
                    _ArriveStage(
                      animation: _arrive,
                      startMs: 110,
                      durationMs: 150,
                      dy: 4,
                      child: SizedBox(height: 34, child: _buttons()),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// A call that just ended, was missed or declined: the card alone.
  Widget _buildExit(CallCopy copy) {
    final missed = _state == CallState.missed || _state == CallState.declined;
    // The face and the words are one group, centred in the card both ways.
    final content = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Center(
        child: SizedBox(
          height: 44,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _expandedFace(copy),
              const SizedBox(width: 12),
              Flexible(child: _expandedText(copy)),
            ],
          ),
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.all(6),
      child: missed
          ? DecoratedBox(
              decoration: BoxDecoration(
                color: CallColors.missedSurface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: CallColors.missedEdge.withValues(alpha: 0.85), width: 1.5),
              ),
              child: SizedBox.expand(child: content),
            )
          : DashSurface(
              radius: BorderRadius.circular(18),
              child: SizedBox.expand(child: content),
            ),
    );
  }

  /// Line 1 the name; line 2 "Source · Status" in grey, with only a few
  /// status words in colour ("Connected", and everything on a missed call).
  Widget _expandedText(CallCopy copy) {
    final now = DateTime.now();
    final state = _state;
    final beat = _showingConnectedBeat;
    final source = copy.source;

    var statusWord = copy.status;
    String? tail;
    var coloured = false;
    switch (state) {
      case CallState.connected:
        if (beat) {
          coloured = true;
        } else {
          statusWord = copy.kind;
          tail = copy.duration(now);
        }
      case CallState.inCall:
        tail = copy.duration(now);
      case CallState.ended:
        tail = copy.lengthText;
      case CallState.missed:
      case CallState.declined:
        coloured = true;
      case CallState.incoming:
      case CallState.outgoing:
      case CallState.waiting:
    }
    final statusColor = coloured ? copy.accent : _subColor;
    final inProgress = state == CallState.inCall || (state == CallState.connected && !beat);
    final base = inProgress || state == CallState.ended ? _sub.copyWith(color: const Color(0xFF98989D)) : _sub;

    final Widget line2;
    if (state.isExit) {
      // One line that gives up its end first, so the app's name only shortens
      // when there is genuinely no room.
      line2 = Text.rich(
        TextSpan(
          style: base,
          children: [
            TextSpan(
              text: statusWord,
              style: base.copyWith(color: statusColor),
            ),
            if (tail != null) TextSpan(text: ' · $tail'),
            if (source != null)
              TextSpan(
                text: ' · $source',
                style: base.copyWith(color: coloured ? statusColor : null),
              ),
          ],
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      );
    } else {
      // The source gives way first: the status is the part that matters. It
      // only shortens when the rest of the line leaves it no room.
      line2 = LayoutBuilder(
        builder: (context, constraints) {
          double width(String text, TextStyle style) {
            final painter = TextPainter(
              text: TextSpan(text: text, style: style),
              maxLines: 1,
              textDirection: TextDirection.ltr,
            )..layout();
            return painter.width;
          }

          final statusStyle = base.copyWith(color: statusColor);
          final rest =
              (source == null ? 0 : width(' · ', base)) +
              width(statusWord, statusStyle) +
              (tail == null ? 0.0 : width(' · $tail', base));
          final room = (constraints.maxWidth - rest).clamp(0.0, constraints.maxWidth);
          return Row(
            children: [
              if (source != null) ...[
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: room),
                  child: Text(source, maxLines: 1, overflow: TextOverflow.ellipsis, style: base),
                ),
                Text(' · ', maxLines: 1, style: base),
              ],
              Flexible(
                child: Text(statusWord, maxLines: 1, overflow: TextOverflow.ellipsis, style: statusStyle),
              ),
              if (tail != null) Text(' · $tail', maxLines: 1, style: base),
            ],
          );
        },
      );
    }

    return _ArriveStage(
      animation: _arrive,
      startMs: 40,
      durationMs: 200,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            copy.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: DashType.titleLg.copyWith(
              fontSize: 14.5,
              color: state == CallState.ended ? const Color(0xFFE5E5EA) : DashColors.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 180),
            transitionBuilder: (child, animation) => FadeTransition(
              opacity: animation,
              child: SlideTransition(
                position: Tween(begin: const Offset(0, 0.25), end: Offset.zero).animate(animation),
                child: child,
              ),
            ),
            layoutBuilder: (current, previous) =>
                Stack(alignment: Alignment.centerLeft, children: [...previous, ?current]),
            child: KeyedSubtree(
              key: ValueKey('${state.name}/${beat ? 'beat' : 'run'}'),
              child: SizedBox(height: 14, child: line2),
            ),
          ),
        ],
      ),
    );
  }

  static const Color _subColor = DashColors.textSecondary;
  static const TextStyle _sub = TextStyle(
    color: _subColor,
    fontSize: 11.5,
    fontWeight: FontWeight.w400,
    height: 14 / 11.5,
    fontFeatures: [FontFeature.tabularFigures()],
  );

  /// The 44 pt face. No ring on a person; a meeting or call in progress shows
  /// the app (ringed while waiting or just admitted, a tile with a mic or camera
  /// badge once live).
  Widget _expandedFace(CallCopy copy) {
    final state = _state;
    final event = widget.event;
    const size = 44.0;
    final beat = _showingConnectedBeat;

    final Widget face;
    switch (state) {
      case CallState.waiting:
        face = _RingedFace(
          size: size,
          ring: _Ring(
            state: state,
            color: CallColors.amber,
            loop: _ring,
            breath: _breath,
            reduce: _reduce,
            width: 2,
            glow: true,
          ),
          child: _BrandDisc(size: 38, event: event, copy: copy, collapsed: false, dark: const Color(0xFF18181A)),
        );
      case CallState.connected when beat:
        face = _RingedFace(
          size: size,
          ring: DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: const Color(0xFF112A19),
              border: Border.all(color: CallColors.green, width: 2),
              boxShadow: [BoxShadow(color: CallColors.green.withValues(alpha: 0.3), blurRadius: 8)],
            ),
          ),
          child: const CheckPop(size: 30, circleColor: Colors.transparent, checkColor: CallColors.green),
        );
      case CallState.connected:
      case CallState.inCall:
        face = (copy.brand != null || event.icon != null)
            ? _AppTile(size: size, event: event, copy: copy)
            : Container(
                width: size,
                height: size,
                alignment: Alignment.center,
                decoration: const BoxDecoration(color: DashColors.control, shape: BoxShape.circle),
                child: Icon(copy.glyph, size: 19, color: Colors.white),
              );
      case CallState.ended:
      case CallState.missed:
      case CallState.declined:
      case CallState.incoming:
      case CallState.outgoing:
        face = copy.hasTitle
            ? _PersonFace(event: event, copy: copy, size: size, collapsed: false)
            : (copy.brand != null || event.icon != null)
            ? _BrandDisc(size: size, event: event, copy: copy, collapsed: false)
            : Container(
                width: size,
                height: size,
                alignment: Alignment.center,
                decoration: const BoxDecoration(color: DashColors.control, shape: BoxShape.circle),
                child: Icon(copy.glyph, size: 19, color: Colors.white),
              );
    }
    return _ArriveHero(animation: _arrive, child: face);
  }

  // ── buttons ────────────────────────────────────────────────────────────────
  /// The row under the card's text: one full-width "Open", or two where the
  /// source app lets us do more.
  Widget _buttons() {
    final e = widget.event;
    void act(CallAction a) => widget.onAction(e, a);
    Widget open() => _CallButton(
      label: 'Open',
      background: DashColors.control,
      hover: DashColors.controlHover,
      foreground: DashColors.textPrimary,
      onTap: () => act(CallAction.open),
    );
    switch (_state) {
      case CallState.incoming:
        if (e.can(CallAction.accept) && e.can(CallAction.decline)) {
          return Row(
            children: [
              Expanded(
                child: _CallButton(
                  label: 'Decline',
                  background: CallColors.decline,
                  hover: CallColors.declineHover,
                  foreground: Colors.white,
                  onTap: () => act(CallAction.decline),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _CallButton(
                  label: e.isVideo ? 'Accept Video' : 'Accept',
                  icon: e.isVideo ? Icons.videocam_rounded : null,
                  background: CallColors.accept,
                  hover: CallColors.acceptHover,
                  foreground: Colors.white,
                  onTap: () => act(CallAction.accept),
                ),
              ),
            ],
          );
        }
        return open();
      case CallState.outgoing:
      case CallState.waiting:
      case CallState.connected:
      case CallState.inCall:
        if (e.can(CallAction.leave)) {
          return Row(
            children: [
              Expanded(child: open()),
              const SizedBox(width: 8),
              Expanded(
                child: _CallButton(
                  label: _state == CallState.outgoing ? 'Cancel' : 'Leave',
                  icon: Icons.call_end_rounded,
                  background: CallColors.leave,
                  hover: CallColors.leaveHover,
                  foreground: CallColors.red,
                  onTap: () => act(CallAction.leave),
                ),
              ),
            ],
          );
        }
        return open();
      case CallState.ended:
      case CallState.missed:
      case CallState.declined:
        return const SizedBox.shrink();
    }
  }
}

// ── pieces ───────────────────────────────────────────────────────────────────

/// The app's mark: a small tile in its colour with a glyph (a circle for
/// WhatsApp), or the app's own icon when it is not one the designs draw.
class _AppMark extends StatelessWidget {
  const _AppMark({required this.size, required this.event, required this.copy, this.radius});

  final double size;
  final CallEvent event;
  final CallCopy copy;
  final double? radius;

  @override
  Widget build(BuildContext context) {
    final r = radius ?? size * 0.26;
    final brand = copy.brand;
    if (brand != null) {
      return Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: brand.tile,
          shape: brand.circular ? BoxShape.circle : BoxShape.rectangle,
          borderRadius: brand.circular ? null : BorderRadius.circular(r),
        ),
        child: Icon(brand.glyph, size: size * 0.62, color: brand.glyphColor),
      );
    }
    final icon = event.icon;
    if (icon != null) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(r),
        child: Image.memory(icon, width: size, height: size, gaplessPlayback: true),
      );
    }
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: DashColors.control, borderRadius: BorderRadius.circular(r)),
      child: Icon(copy.glyph, size: size * 0.6, color: Colors.white),
    );
  }
}

/// A small mark in the corner of a face, cut out of it by a dark outline.
class _Badge extends StatelessWidget {
  const _Badge({required this.child, required this.size, required this.cutout, required this.radius});

  final Widget child;
  final double size;
  final Color cutout;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size + 3,
      height: size + 3,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: cutout, borderRadius: BorderRadius.circular(radius + 1.5)),
      child: child,
    );
  }
}

/// The ring round the face: ripples while ringing (two, half a loop apart), a
/// slow breath while waiting, a still thin line otherwise.
class _Ring extends StatelessWidget {
  const _Ring({
    required this.state,
    required this.color,
    required this.loop,
    required this.breath,
    required this.reduce,
    required this.width,
    this.glow = false,
    this.maxRipple = 1.48,
  });

  final CallState state;
  final Color color;
  final Animation<double> loop;
  final Animation<double> breath;
  final bool reduce;
  final double width;
  final bool glow;

  /// How far a ripple grows, as a multiple of the ring.
  final double maxRipple;

  @override
  Widget build(BuildContext context) {
    Widget circle(double opacity, {bool withGlow = false}) => DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: color.withValues(alpha: opacity),
          width: width,
        ),
        boxShadow: withGlow ? [BoxShadow(color: color.withValues(alpha: 0.35 * opacity), blurRadius: 5)] : null,
      ),
    );

    if (state == CallState.incoming || state == CallState.outgoing) {
      if (reduce) return circle(1, withGlow: glow);
      return AnimatedBuilder(
        animation: loop,
        builder: (context, _) {
          Widget ripple(double phase) {
            final t = Curves.easeOutCubic.transform((loop.value + phase) % 1.0);
            return Opacity(
              opacity: 0.42 * (1 - t),
              child: Transform.scale(scale: 1.0 + (maxRipple - 1.0) * t, child: circle(1)),
            );
          }

          return Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(child: circle(1, withGlow: glow)),
              Positioned.fill(child: ripple(0)),
              Positioned.fill(child: ripple(0.5)),
            ],
          );
        },
      );
    }
    if (state == CallState.waiting) {
      if (reduce) return circle(0.95, withGlow: glow);
      return AnimatedBuilder(
        animation: breath,
        builder: (context, _) {
          final t = Curves.easeInOutSine.transform(breath.value);
          return Opacity(
            opacity: 0.55 + 0.45 * t,
            child: Transform.scale(
              scale: 0.985 + 0.03 * t,
              child: circle(1, withGlow: glow),
            ),
          );
        },
      );
    }
    return circle(0.9, withGlow: glow);
  }
}

/// A face with a ring drawn round it.
class _RingedFace extends StatelessWidget {
  const _RingedFace({required this.ring, required this.size, required this.child});

  final Widget ring;
  final double size;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          Positioned.fill(child: ring),
          Center(child: child),
        ],
      ),
    );
  }
}

/// The person: their photo, else their initials on a lit grey disc — with the
/// app's mark as a badge in the corner. A call that ended dims the face and
/// greys the badge; a missed one tints both red.
class _PersonFace extends StatelessWidget {
  const _PersonFace({required this.event, required this.copy, required this.size, required this.collapsed});

  final CallEvent event;
  final CallCopy copy;
  final double size;
  final bool collapsed;

  static String initialsOf(String name) {
    final words = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return '';
    final first = String.fromCharCode(words.first.runes.first).toUpperCase();
    if (words.length == 1) return first;
    return first + String.fromCharCode(words.last.runes.first).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final state = copy.state;
    final ended = state == CallState.ended;
    final missed = state == CallState.missed || state == CallState.declined;
    final hasMark = copy.brand != null || event.icon != null;

    // Nobody to show but the app: the app is the face.
    if (!copy.hasTitle && event.avatar == null) {
      return _BrandDisc(size: size, event: event, copy: copy, collapsed: collapsed);
    }

    final avatar = event.avatar;
    final initials = _PersonFace.initialsOf(copy.name);
    Widget face;
    if (avatar != null) {
      face = ClipOval(
        child: Image.memory(avatar, width: size, height: size, fit: BoxFit.cover, gaplessPlayback: true),
      );
    } else {
      face = Container(
        width: size,
        height: size,
        // Collapsed, the badge takes the lower right: the initials sit up and left.
        alignment: collapsed ? const Alignment(-0.14, -0.24) : Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: missed ? const Color(0xFF3B1B1D) : null,
          gradient: missed
              ? null
              : const RadialGradient(
                  center: Alignment(-0.45, -0.6),
                  radius: 1.0,
                  colors: [CallColors.monogramLight, CallColors.monogramDark],
                ),
        ),
        child: Text(
          initials,
          style: TextStyle(
            color: missed ? const Color(0xFFF2B8B5) : Colors.white,
            fontSize: collapsed ? 9 : 16,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.1,
          ),
        ),
      );
    }
    if (ended) face = Opacity(opacity: 0.65, child: face);
    if (!hasMark) return face;

    final mark = collapsed ? 11.0 : 17.0;
    final brand = copy.brand;
    final Widget badgeChild = ended
        ? Container(
            width: mark,
            height: mark,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: const Color(0xFF48484A), borderRadius: BorderRadius.circular(4)),
            child: Icon(brand?.glyph ?? Icons.videocam_rounded, size: mark * 0.66, color: const Color(0xFFC7C7CC)),
          )
        : _AppMark(size: mark, event: event, copy: copy, radius: collapsed ? 3 : 4.5);
    return Stack(
      clipBehavior: Clip.none,
      children: [
        face,
        Positioned(
          right: collapsed ? -5 : -5,
          bottom: collapsed ? -5 : -5,
          child: _Badge(
            size: mark,
            cutout: collapsed ? Colors.black : (missed ? CallColors.missedSurface : DashColors.card),
            radius: brand?.circular == true ? (mark + 3) / 2 : (collapsed ? 3 : 4.5),
            child: badgeChild,
          ),
        ),
      ],
    );
  }
}

/// The app standing in for a person: collapsed, a solid disc in its colour with
/// a white glyph (a dark disc with its glyph in colour when its tile is white);
/// expanded, its tile on a dark disc.
class _BrandDisc extends StatelessWidget {
  const _BrandDisc({required this.size, required this.event, required this.copy, required this.collapsed, this.dark});

  final double size;
  final CallEvent event;
  final CallCopy copy;
  final bool collapsed;

  /// A dark disc to sit on, when the face is not the app's own colour.
  final Color? dark;

  @override
  Widget build(BuildContext context) {
    final brand = copy.brand;
    final icon = event.icon;
    if (brand == null) {
      return Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: dark ?? DashColors.control, shape: BoxShape.circle),
        child: icon == null
            ? Icon(copy.glyph, size: size * 0.5, color: Colors.white)
            : Image.memory(icon, width: size * 0.6, height: size * 0.6),
      );
    }
    if (dark == null && !brand.onLight) {
      // The app's colour, dark: a tinted disc with its glyph in the colour.
      return Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: Color.alphaBlend(brand.tile.withValues(alpha: 0.22), const Color(0xFF0B0B0D)),
          shape: BoxShape.circle,
        ),
        child: Icon(brand.glyph, size: size * (collapsed ? 0.56 : 0.58), color: brand.tile),
      );
    }
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: dark ?? DashColors.control, shape: BoxShape.circle),
      child: _AppMark(size: size * (collapsed ? 0.62 : 0.56), event: event, copy: copy, radius: collapsed ? 4 : 6),
    );
  }
}

/// A call in progress on the collapsed pill: a solid green disc, a white
/// glyph, the app's mark in the corner.
class _LiveFace extends StatelessWidget {
  const _LiveFace({required this.size, required this.icon, required this.event, required this.copy});

  final double size;
  final IconData icon;
  final CallEvent event;
  final CallCopy copy;

  @override
  Widget build(BuildContext context) {
    final disc = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: const BoxDecoration(color: CallColors.green, shape: BoxShape.circle),
      child: Icon(icon, size: size * 0.56, color: Colors.white),
    );
    final hasMark = copy.brand != null || event.icon != null;
    if (!hasMark) return disc;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        disc,
        Positioned(
          right: -4,
          bottom: -4,
          child: _Badge(
            size: 12,
            cutout: Colors.black,
            radius: copy.brand?.circular == true ? 7.5 : 3,
            child: _AppMark(size: 12, event: event, copy: copy, radius: 3),
          ),
        ),
      ],
    );
  }
}

/// The app's tile with a green mic or camera badge: how a call in progress
/// reads on the expanded card.
class _AppTile extends StatelessWidget {
  const _AppTile({required this.size, required this.event, required this.copy});

  final double size;
  final CallEvent event;
  final CallCopy copy;

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        _AppMark(size: size, event: event, copy: copy, radius: 10),
        Positioned(
          right: -4,
          bottom: -4,
          child: _Badge(
            size: 15,
            cutout: DashColors.card,
            radius: 9,
            child: Container(
              width: 15,
              height: 15,
              alignment: Alignment.center,
              decoration: const BoxDecoration(color: CallColors.green, shape: BoxShape.circle),
              child: Icon(event.isVideo ? Icons.videocam_rounded : Icons.mic_rounded, size: 9.5, color: Colors.white),
            ),
          ),
        ),
      ],
    );
  }
}

/// The 24 pt disc on the right of the collapsed pill. While ringing the glyph
/// tilts (a phone) or nods (a camera) for the first half of each loop and rests
/// for the second.
class _GlyphDot extends StatelessWidget {
  const _GlyphDot({required this.icon, required this.color, this.loop, this.tilt = false, this.nod = false});

  final IconData icon;
  final Color color;
  final Animation<double>? loop;
  final bool tilt;
  final bool nod;

  @override
  Widget build(BuildContext context) {
    final glyph = Icon(icon, size: 14, color: color);
    Widget inner = glyph;
    final l = loop;
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (l != null && !reduce && (tilt || nod)) {
      inner = AnimatedBuilder(
        animation: l,
        child: glyph,
        builder: (context, child) {
          // 0..0.4375 of the loop moves; the rest rests.
          final p = (l.value / 0.4375).clamp(0.0, 1.0);
          if (tilt) {
            // 0 → −10° → +10° → 0°
            final a = p >= 1
                ? 0.0
                : (p < 0.25 ? -p / 0.25 : (p < 0.75 ? -1 + (p - 0.25) / 0.25 : 1 - (p - 0.75) / 0.25));
            return Transform.rotate(angle: a * 10 * 3.14159265 / 180, child: child);
          }
          final wave = p >= 1 ? 0.0 : Curves.easeInOutSine.transform(p);
          final s = wave < 0.5 ? wave * 2 : (1 - wave) * 2;
          return Transform.scale(scaleX: 1 + 0.06 * s, scaleY: 1 - 0.05 * s, child: child);
        },
      );
    }
    return Container(
      width: 26,
      height: 26,
      alignment: Alignment.center,
      decoration: const BoxDecoration(color: DashColors.control, shape: BoxShape.circle),
      child: inner,
    );
  }
}

class _TrailingText extends StatelessWidget {
  const _TrailingText(this.text, {super.key, required this.color, this.time = false});

  final String text;
  final Color color;

  /// The running length: regular weight, tabular.
  final bool time;

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 180),
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: SlideTransition(
          position: Tween(begin: const Offset(0, 0.3), end: Offset.zero).animate(animation),
          child: child,
        ),
      ),
      layoutBuilder: (current, previous) => Stack(alignment: Alignment.centerRight, children: [...previous, ?current]),
      child: Padding(
        key: ValueKey('$text/$color'),
        padding: const EdgeInsets.only(right: 2),
        child: Text(
          text,
          maxLines: 1,
          style: TextStyle(
            color: color,
            fontSize: time ? 11.5 : 11,
            fontWeight: time ? FontWeight.w400 : FontWeight.w500,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ),
    );
  }
}

/// "Calling" with three dots that rise and fall one after another.
class _Ellipsis extends StatelessWidget {
  const _Ellipsis({required this.base, required this.loop, required this.color});

  final String base;
  final Animation<double> loop;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    const style = TextStyle(fontSize: 11, fontWeight: FontWeight.w400, height: 1.2);
    final s = style.copyWith(color: color);
    if (reduce) return Text('$base…', maxLines: 1, style: s);
    return AnimatedBuilder(
      animation: loop,
      builder: (context, _) {
        // 1200 ms per dot cycle against the 1600 ms loop.
        final cycle = (loop.value * 1600 / 1200) % 1.0;
        double dot(int i) {
          final p = ((cycle - i * (200 / 1200)) % 1.0 + 1.0) % 1.0;
          final tri = p < 0.5 ? p * 2 : (1 - p) * 2;
          return 0.25 + 0.75 * Curves.easeInOut.transform(tri);
        }

        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(base, maxLines: 1, style: s),
            for (var i = 0; i < 3; i++)
              Opacity(
                opacity: dot(i),
                child: Text('.', style: s),
              ),
          ],
        );
      },
    );
  }
}

/// The arrival of the face: scale 0.82 → 1 with a touch of overshoot, starting
/// 55 ms in and taking 260 ms.
class _ArriveHero extends StatelessWidget {
  const _ArriveHero({required this.animation, required this.child});

  final Animation<double> animation;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (context, child) {
        if (animation.value >= 1) return child!;
        final e = animation.value * 360;
        final p = ((e - 55) / 260).clamp(0.0, 1.0);
        final pop = IslandMotion.popCurve.transform(p);
        return Opacity(
          opacity: Curves.easeOut.transform(p),
          child: Transform.scale(scale: 0.82 + 0.18 * pop, child: child),
        );
      },
    );
  }
}

/// A part of the card that fades in (and rises [dy] px) over its own window of
/// the arrival.
class _ArriveStage extends StatelessWidget {
  const _ArriveStage({
    required this.animation,
    required this.startMs,
    required this.durationMs,
    required this.child,
    this.dy = 0,
  });

  final Animation<double> animation;
  final int startMs;
  final int durationMs;
  final double dy;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (context, child) {
        if (animation.value >= 1) return child!;
        final p = Curves.easeOutCubic.transform(((animation.value * 360 - startMs) / durationMs).clamp(0.0, 1.0));
        return Opacity(
          opacity: p,
          child: Transform.translate(offset: Offset(0, dy * (1 - p)), child: child),
        );
      },
    );
  }
}

/// A button of the card's bottom row: 34 pt tall, softly rounded.
class _CallButton extends StatefulWidget {
  const _CallButton({
    required this.label,
    required this.background,
    required this.hover,
    required this.foreground,
    required this.onTap,
    this.icon,
  });

  final String label;
  final IconData? icon;
  final Color background;
  final Color hover;
  final Color foreground;
  final VoidCallback onTap;

  @override
  State<_CallButton> createState() => _CallButtonState();
}

class _CallButtonState extends State<_CallButton> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return Semantics(
      button: true,
      label: widget.label,
      excludeSemantics: true,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => setState(() => _pressed = true),
          onTapUp: (_) => setState(() => _pressed = false),
          onTapCancel: () => setState(() => _pressed = false),
          onTap: widget.onTap,
          child: AnimatedScale(
            scale: _pressed && !reduce ? 0.96 : 1.0,
            duration: Duration(milliseconds: _pressed ? 75 : 130),
            curve: Curves.easeOut,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              curve: Curves.easeOut,
              height: 34,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: _hovered ? widget.hover : widget.background,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (widget.icon != null) ...[
                    Icon(widget.icon, size: 14, color: widget.foreground),
                    const SizedBox(width: 6),
                  ],
                  Flexible(
                    child: Text(
                      widget.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: widget.foreground,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.1,
                      ),
                    ),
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
