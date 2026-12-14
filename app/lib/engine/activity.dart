import 'package:flutter/widgets.dart';

/// The five-tier total order the Activity Stack sorts by. **Declaration
/// order is what matters, not the name** — `ActivityStack.register` sorts
/// by `priority.index`, and a *lower* index sorts earlier in the stack's
/// own list (`top` is `_entries.first`), so whatever's declared **first**
/// here is the **highest** priority, closer to the top. (An earlier
/// version of this enum used a `p1`...`p5` numeric prefix and got bitten
/// by exactly this — `p1` read as "first/top priority" but the intended
/// meaning was "lowest tier"; plain names avoid that trap entirely.)
///
/// - `call`: a phone/video call or meeting that is going on, from any app or
///   browser tab — above everything else, a ringing timer or alarm included.
///   It holds the surface for a short window (joining, or just ended) and then
///   hands back. See providers/call_pill_controller.dart.
/// - `ringingEvent`: a ringing alarm OR a completed/ringing timer — both
///   share the same real behavior (no auto-dismiss, blocks taps, resolved
///   only by the actual external event ending), so they share this one
///   tier rather than each inventing its own.
/// - `shelfActive`: the Shelf while something is happening to it — a drop
///   copying in, the item being dragged out, the delete card up, or its exit
///   animation. Only a ringing timer/alarm is above it, so an alert can't cut
///   into a drag.
/// - `screenshot`: the screenshot that was just taken, held so it can be dragged out. It covers
///   everything below it (the Shelf included) for its short window — 5 seconds over a Shelf that is
///   holding something, 30 otherwise — then hands back; the screenshot is gone from Islandia then.
/// - `alert`: a brief, self-dismissing notification — Wi-Fi connect/
///   disconnect, low battery, a mic/camera/screen-capture indicator, an
///   alarm created/deleted/edited/enabled/disabled, a severe-weather or
///   calamity alert. The one exception to "brief" is in-progress file
///   transfers, which stay for as long as something is actually
///   transferring.
/// - `clock`: **Now Playing lives at this tier too** — it doesn't get its
///   own named value because neither it nor the Clock's timer/stopwatch
///   view has one FIXED priority relative to each other; which ONE of
///   {Now Playing, a running stopwatch, a running timer} actually gets
///   registered at `clock` on any given tick is decided dynamically by
///   island_shell.dart's own resolver (a timer close to completing can
///   outrank a running stopwatch; see that resolver's own doc comment for
///   the exact ordering) — a single static enum value can't express that,
///   so this tier is a shared slot all three compete for, not "the Clock
///   activity's" tier alone.
/// - `shelf`: the Shelf quietly holding an item. Alerts and the
///   standalone cards of music/timers/downloads sit above it for their short
///   windows and then hand back to it, not to the dashboard; it is above the
///   dashboard, so it stays until the item is released or deleted (the privacy
///   dots are a separate, independent overlay outside this priority
///   system entirely; see island_shell.dart's own `_privacyDots()`).
/// - `dashboard`: the normal resting state — Weather, Battery, Wi-Fi,
///   Bluetooth. Shows whenever nothing higher is currently relevant.
enum ActivityPriority { call, ringingEvent, shelfActive, screenshot, alert, clock, shelf, dashboard }

/// The five states every activity's collapsed/expanded content is built for.
/// `collapsing` exists so a hover that resolves mid-expand can reverse
/// smoothly instead of jumping straight back to collapsed.
enum LifecycleState { collapsed, hover, expanded, interactive, collapsing }

typedef ActivityContentBuilder = Widget Function(BuildContext context, LifecycleState state);

/// One activity, the same object moving through the same five states
/// regardless of whether it's Now Playing, a call, or (here) a demo pill.
/// Deliberately just the fields this spike's fake activities need — the full
/// struct in §03 (progress, actions, timeout, persistence…) grows this out
/// once real providers exist.
class Activity {
  Activity({
    required this.id,
    required this.priority,
    required this.collapsedBuilder,
    required this.expandedBuilder,
    this.isTransient = false,
    this.autoDismissAfter,
    this.expandable = true,
    this.surface,
    this.holdCue = true,
    this.holdCueStyle = HoldCueStyle.standard,
    this.morphBuilder,
  });

  /// How the countdown hairline looks and moves for this activity (see [HoldCueStyle]).
  final HoldCueStyle holdCueStyle;

  /// Paints the pill itself (fill and edge) while this activity is on top.
  /// Null keeps the default: black, or the red ringing look for the
  /// `ringingEvent` tier.
  final ActivitySurface? surface;

  /// Whether the quiet bottom hairline counts down this activity's last
  /// seconds. Off for a pill that is only a beat long.
  final bool holdCue;

  final String id;
  final ActivityPriority priority;
  final ActivityContentBuilder collapsedBuilder;
  final ActivityContentBuilder expandedBuilder;

  /// For an activity whose two views are one layout that moves between them: the shell then draws this ONE
  /// layer for the whole expand and collapse instead of cross-fading [collapsedBuilder] with
  /// [expandedBuilder], so elements can glide between their two places. [t] is 0 collapsed, 1 expanded,
  /// eased. The layer is the expanded box (360 x 136), with the visible pill centred at the top of it.
  final Widget Function(BuildContext context, double t)? morphBuilder;

  /// False for a pill that is only ever a glance (the mic/camera/screen
  /// indicators): tapping never opens it, and if it takes the surface while
  /// another activity is expanded the island steps back to its normal size.
  final bool expandable;

  /// Emits once and resolves itself. A transient activity is expected to also
  /// set [autoDismissAfter]; the flag alone doesn't expire it. If something more
  /// important is showing when it arrives it waits its turn and still gets its
  /// whole time (see ActivityStack.register).
  final bool isTransient;

  /// §03's `timeout` field: how long the activity gets on the surface before it
  /// ages out of the stack automatically, no user action needed. The time only
  /// runs while it is on top: covered by something more important, it waits (or
  /// pauses with what is left) and finishes when it is next on top. The
  /// ActivityStack owns the timer — an activity never dismisses itself.
  final Duration? autoDismissAfter;
}

/// The countdown hairline's look and movement. [standard] is the app-wide default; an activity can
/// ask for its own (the call pills use [call], the approved motion spec's numbers).
@immutable
class HoldCueStyle {
  const HoldCueStyle({
    this.widthExpanded = 52,
    this.widthCompact = 32,
    this.restingOpacity = 0.20,
    this.fadeIn = const Duration(milliseconds: 200),
    this.tail = const Duration(milliseconds: 250),
    this.heldFactor = 1,
    this.heldExtra = 8,
    this.heldOpacity = 0.40,
    this.holdIn,
    this.exitFade,
    this.reduceDash = 24,
    this.reduceOpacity = 0.18,
    this.reduceHeldOpacity,
    this.span,
  });

  /// The line's length at rest in the expanded and the collapsed pill.
  final double widthExpanded;
  final double widthCompact;

  /// Brightness while it counts down, how long it takes to fade in, and how long its last stretch
  /// takes to fade out.
  final double restingOpacity;
  final Duration fadeIn;
  final Duration tail;

  /// While the pointer holds the pill the line is `base × heldFactor + heldExtra` long and
  /// [heldOpacity] bright. [holdIn] springs it there; [exitFade] fades it out when the pointer
  /// leaves (null: instantly).
  final double heldFactor;
  final double heldExtra;
  final double heldOpacity;
  final Duration? holdIn;
  final Duration? exitFade;

  /// Reduce Motion: no shrinking bar, a still dash of [reduceDash] at [reduceOpacity], and
  /// [reduceHeldOpacity] while held (null: the normal held line).
  final double reduceDash;
  final double reduceOpacity;
  final double? reduceHeldOpacity;

  /// How long before the deadline it shows (null: two seconds).
  final Duration? span;

  static const HoldCueStyle standard = HoldCueStyle();

  /// The call pills' (motion spec #03): a 60 / 40 pt line, 22% bright, fading in over 180 ms and
  /// out over its last 200; held, it springs to 112% length and 45% in 190 ms; released, it fades
  /// in 160 ms. Reduce Motion: a still 24 pt dash (38% while held).
  static const HoldCueStyle call = HoldCueStyle(
    widthExpanded: 60,
    widthCompact: 40,
    restingOpacity: 0.22,
    fadeIn: Duration(milliseconds: 180),
    tail: Duration(milliseconds: 200),
    heldFactor: 1.12,
    heldExtra: 0,
    heldOpacity: 0.45,
    holdIn: Duration(milliseconds: 190),
    exitFade: Duration(milliseconds: 160),
    reduceOpacity: 0.18,
    reduceHeldOpacity: 0.38,
  );

  HoldCueStyle withSpan(Duration? value) => HoldCueStyle(
    widthExpanded: widthExpanded,
    widthCompact: widthCompact,
    restingOpacity: restingOpacity,
    fadeIn: fadeIn,
    tail: tail,
    heldFactor: heldFactor,
    heldExtra: heldExtra,
    heldOpacity: heldOpacity,
    holdIn: holdIn,
    exitFade: exitFade,
    reduceDash: reduceDash,
    reduceOpacity: reduceOpacity,
    reduceHeldOpacity: reduceHeldOpacity,
    span: value,
  );
}

/// The pill's own fill and edge for an activity that is not plain black — the
/// near-black red of a missed call, say. [edgeCollapsed] and [edgeExpanded] are
/// the edge's opacities in each view (the collapsed pill's reads brighter).
class ActivitySurface {
  const ActivitySurface({
    required this.background,
    required this.edge,
    this.edgeCollapsed = 0.6,
    this.edgeExpanded = 0.28,
    this.expandedBackground,
  });

  /// The fill of the expanded pill when it differs from [background] (a
  /// missed call tints the collapsed pill but leaves the expanded one black,
  /// its card carrying the colour instead).
  final Color? expandedBackground;

  final Color background;
  final Color edge;
  final double edgeCollapsed;
  final double edgeExpanded;
}
