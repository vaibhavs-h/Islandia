import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../engine/activity.dart';
import '../shell/motion.dart';
import '../shell/motion_widgets.dart';
import 'byte_size_format.dart';
import 'shelf_provider.dart';

/// The Shelf (§05, Phase 3) — highest tier there is (see
/// ActivityPriority's own doc comment): once something is dragged onto the
/// island, it can never be overlaid by anything else until dragged back
/// out. Collapsed shows a plain icon + filename; the detailed type/size
/// view only exists in the expanded card, per the confirmed spec ("in
/// normal view the island would display a normal icon of the file type...
/// and then the file name and only in shelf case there will be a hover
/// thing... [that] would contain more detailed information about the item
/// like type, size, etc").
///
/// A `copying` snapshot (see ShelfSnapshot's own doc comment — only real
/// for a cross-volume drop, never a same-volume clone) still registers
/// this same activity/id, just rendering the in-progress state instead of
/// the held-item preview; there is no separate "copying" tier or activity.
///
/// [onExitAnimationComplete] fires once the Shelf's own exit transition
/// (see _ShelfExitAnimated) has genuinely finished playing on a real,
/// still-registered snapshot — island_shell.dart's own Shelf listener
/// deliberately does NOT call `_stack.remove('shelf')` the instant an
/// empty/reasoned snapshot arrives; it keeps this activity registered
/// (still rendering the exit animation against the last real content)
/// until this callback says it's safe, then removes it and collapses. See
/// that listener's own doc comment for the full sequencing.
/// True while the Shelf is doing something the user is part of or waiting on —
/// copying a drop in, being dragged out, showing the delete card, or playing
/// its exit — so nothing but a ringing alarm may cover it then.
bool _isBusy(ShelfSnapshot s) => s.isEmpty || s.isCopying || s.pendingDelete || s.isDragging;

Activity buildShelfActivity(ShelfSnapshot snapshot, {required VoidCallback onExitAnimationComplete}) {
  return Activity(
    id: 'shelf',
    priority: _isBusy(snapshot) ? ActivityPriority.shelfActive : ActivityPriority.shelf,
    collapsedBuilder: (context, state) =>
        _ShelfContent(snapshot: snapshot, expanded: false, onExitAnimationComplete: onExitAnimationComplete),
    expandedBuilder: (context, state) =>
        _ShelfContent(snapshot: snapshot, expanded: true, onExitAnimationComplete: onExitAnimationComplete),
  );
}

IconData _iconFor(ShelfItemKind kind) {
  return switch (kind) {
    ShelfItemKind.file => Icons.insert_drive_file,
    ShelfItemKind.folder => Icons.folder,
    ShelfItemKind.text => Icons.text_snippet,
  };
}

String _kindLabel(ShelfItemKind kind) {
  return switch (kind) {
    ShelfItemKind.file => 'File',
    ShelfItemKind.folder => 'Folder',
    ShelfItemKind.text => 'Text',
  };
}

/// The held item's own preview — a 64x64 Finder-icon thumbnail for
/// `.file`/`.folder` (never present for `.text`, which has no on-disk file
/// to render one from — see ShelfSnapshot.thumbnailPng's own comment), a
/// generic type glyph otherwise.
class _ItemPreview extends StatelessWidget {
  const _ItemPreview({required this.snapshot, required this.size});

  final ShelfSnapshot snapshot;
  final double size;

  @override
  Widget build(BuildContext context) {
    final thumbnail = snapshot.thumbnailPng;
    if (thumbnail != null) {
      return Image.memory(thumbnail, width: size, height: size, gaplessPlayback: true);
    }
    return Icon(_iconFor(snapshot.kind!), color: Colors.white70, size: size * 0.75);
  }
}

/// Press-and-drag directly on the item's own preview turns into a real
/// native drag-out — the one gesture the confirmed spec asks for ("the
/// file would be draggable from the expanded view also not just the
/// normal view"), so this same wrapper is reused by both the collapsed and
/// expanded renders rather than each hooking up its own copy. Only
/// `onPanStart` is claimed here (never `onTap`) — island_shell.dart's own
/// outer GestureDetector still owns the tap gesture for everything else on
/// the pill; Flutter's gesture arena resolves the two independently since
/// they listen for different gesture families, not competing claims on the
/// same one.
class _DragOutHandle extends StatelessWidget {
  const _DragOutHandle({required this.enabled, required this.child});

  /// False while pendingDelete/copying/empty/already-dragging — there is
  /// no real held item to hand over yet (or it's already mid-drag), so a
  /// stray press must not ask native to start a second, conflicting drag
  /// session (native's own `isDragSessionActive` guard would already
  /// refuse it, but skipping the call here means no round-trip at all for
  /// a press that could never have done anything).
  final bool enabled;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!enabled) return child;
    return GestureDetector(onPanStart: (_) => ShelfControl.startDragOut(), child: child);
  }
}

/// The one stateful root both collapsed and expanded renders go through. It
/// layers purely presentational motion on top of whatever the plain content
/// would be; none of it changes real state, all of it is keyed off
/// [snapshot] and [expanded] changing from one build to the next (Flutter
/// preserves this State across those rebuilds — see island_shell.dart's own
/// _crossFadedContent/KeyedSubtree doc comment for why: the Shelf's activity id
/// never changes, so this widget's identity never changes either).
///
/// - Arrival: a genuinely different held item ([_ItemIdentity]) plays an
///   entrance — the icon drops in with a little weight, the text settles a beat
///   later ([_ArrivalAnimated]). Replacing one item with another also slides
///   the old one down and away, with a faint rim pulse ([_ReplaceOverlay]).
/// - Copy → held: the finished ring shrinks away as the real icon pops into
///   the same slot ([_CopyMorphOverlay]).
/// - Drag-out / release-to-delete: the payload dims and recedes
///   ([_PayloadFx]); a dashed outline fades in ([_DashLayer]); a red card with
///   a lifting bin lid comes in over it ([_DeleteLayer]).
/// - Exit: [snapshot] going empty with a real [ShelfSnapshot.emptyReason] plays
///   a checkmark (dragged out) or a lid-snap and contract (deleted)
///   ([_ShelfExitAnimated]) against the *last* real snapshot — by the time a
///   snapshot is truly empty there's nothing left in it to animate, which is
///   why [_lastRealSnapshot] exists.
class _ShelfContent extends StatefulWidget {
  const _ShelfContent({required this.snapshot, required this.expanded, required this.onExitAnimationComplete});

  final ShelfSnapshot snapshot;
  final bool expanded;
  final VoidCallback onExitAnimationComplete;

  @override
  State<_ShelfContent> createState() => _ShelfContentState();
}

class _ShelfContentState extends State<_ShelfContent> {
  /// The last snapshot this widget saw that had real content to show
  /// (holding or copying) — kept around specifically so an exit animation
  /// has something to render against once the live [ShelfSnapshot] itself
  /// has already gone empty. Never null after the first real snapshot
  /// arrives; only ever read while actually exiting.
  ShelfSnapshot? _lastRealSnapshot;

  /// Set for the length of the copy → held morph: the finished copy card,
  /// shrinking away on top of the real item arriving underneath.
  ShelfSnapshot? _morphFrom;

  /// Set for the length of a replacement: the item that was just displaced.
  ShelfSnapshot? _outgoing;
  bool _replacing = false;

  @override
  void didUpdateWidget(covariant _ShelfContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = widget.snapshot;
    final previous = oldWidget.snapshot;
    if (!next.isEmpty) {
      _lastRealSnapshot = next;
    }
    if (next.isEmpty || previous.isEmpty) return;
    if (previous.isCopying && !next.isCopying) {
      // Only a determinate ring has a "finished" state worth showing.
      if (previous.copyFraction != null) {
        _morphFrom = ShelfSnapshot.copying(
          previous.displayName!,
          copiedBytes: previous.totalBytes,
          totalBytes: previous.totalBytes,
        );
      }
      _replacing = false;
    } else if (!previous.isCopying &&
        !next.isCopying &&
        (previous.displayName != next.displayName || previous.kind != next.kind)) {
      _outgoing = previous;
      _replacing = true;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.snapshot.isEmpty) {
      _lastRealSnapshot ??= widget.snapshot;
    }

    final exitReason = widget.snapshot.isEmpty ? widget.snapshot.emptyReason : null;
    if (exitReason != null && _lastRealSnapshot != null) {
      return _ShelfExitAnimated(
        snapshot: _lastRealSnapshot!,
        expanded: widget.expanded,
        reason: exitReason,
        onComplete: widget.onExitAnimationComplete,
      );
    }

    // A plain, unremarkable empty snapshot (launch, or an explicit
    // ShelfControl.clear() with no reason worth animating — see
    // ShelfEmptyReason's own doc comment) — nothing to render at all;
    // island_shell.dart never even registers this activity for that case
    // in the first place (see its own listener), so in practice this only
    // renders for one single frame right as a real exit is just starting.
    if (widget.snapshot.isEmpty) {
      return const SizedBox.shrink();
    }

    final snapshot = widget.snapshot;
    final identity = _ItemIdentity.of(snapshot);
    final payload = _ArrivalAnimated(
      // Keyed on the identity itself — without this, Flutter has no reason
      // to ever create a fresh State here at all, so the AnimationController
      // from the FIRST arrival would just keep living forever, already
      // settled, and a genuinely different item replacing it would silently
      // skip the entrance instead of replaying it.
      key: ValueKey(identity),
      identity: identity,
      replacing: _replacing,
      child: _PayloadFx(
        isDragging: snapshot.isDragging,
        pendingDelete: snapshot.pendingDelete,
        child: _PlainShelfContent(snapshot: snapshot, expanded: widget.expanded),
      ),
    );

    // The outlines and the delete card sit OUTSIDE the payload's scale: inside
    // it, the 94% shrink would pull them in about 11px per side horizontally
    // but only about 4px vertically, leaving uneven borders. Out here every
    // edge gets the same inset. This is always the same Stack (payload first,
    // then the two always-present layers), so `payload` keeps its place in the
    // tree — and its arrival animation isn't replayed — whatever is showing.
    return Stack(
      fit: StackFit.expand,
      children: [
        payload,
        Positioned.fill(
          child: IgnorePointer(
            child: _DeleteLayer(active: snapshot.pendingDelete && !snapshot.isCopying, expanded: widget.expanded),
          ),
        ),
        Positioned.fill(
          child: IgnorePointer(child: _DashLayer(active: snapshot.isDragging && !snapshot.pendingDelete)),
        ),
        if (_morphFrom != null)
          Positioned.fill(
            key: const ValueKey('shelf-copy-morph'),
            child: IgnorePointer(
              child: _CopyMorphOverlay(
                snapshot: _morphFrom!,
                expanded: widget.expanded,
                onDone: () {
                  if (mounted) setState(() => _morphFrom = null);
                },
              ),
            ),
          ),
        if (_outgoing != null)
          Positioned.fill(
            key: const ValueKey('shelf-replace-overlay'),
            child: IgnorePointer(
              child: _ReplaceOverlay(
                outgoing: _outgoing!,
                expanded: widget.expanded,
                onDone: () {
                  if (mounted) setState(() => _outgoing = null);
                },
              ),
            ),
          ),
      ],
    );
  }
}

/// What actually identifies "a genuinely different held item," for the
/// arrival animation's own purposes — the Shelf holds exactly one item at
/// a time, so a change in kind/name/size is as reliable a proxy for "a new
/// drag-in just landed" as an id would be. Deliberately excludes
/// isDragging/pendingDelete/thumbnailPng: none of those changing means a
/// *different item* arrived, just the same one's transient state shifting,
/// which must NOT replay the arrival entrance.
class _ItemIdentity {
  const _ItemIdentity({required this.kind, required this.displayName, required this.sizeBytes});

  factory _ItemIdentity.of(ShelfSnapshot snapshot) {
    return _ItemIdentity(kind: snapshot.kind, displayName: snapshot.displayName, sizeBytes: snapshot.sizeBytes);
  }

  final ShelfItemKind? kind;
  final String? displayName;
  final int? sizeBytes;

  @override
  bool operator ==(Object other) =>
      other is _ItemIdentity && other.kind == kind && other.displayName == displayName && other.sizeBytes == sizeBytes;

  @override
  int get hashCode => Object.hash(kind, displayName, sizeBytes);
}

/// Hands the arrival clock to the parts of the held card (icon, text, chip)
/// so each can enter on its own beat. [_Arrives] is the consumer.
class _ArrivalScope extends InheritedWidget {
  const _ArrivalScope({required this.animation, required this.replacing, required super.child});

  final Animation<double> animation;
  final bool replacing;

  static _ArrivalScope? maybeOf(BuildContext context) => context.getInheritedWidgetOfExactType<_ArrivalScope>();

  @override
  bool updateShouldNotify(_ArrivalScope oldWidget) => animation != oldWidget.animation;
}

/// Total length of the arrival clock, in ms.
const int _arrivalMs = 400;

/// One part of the held card entering on the arrival clock: fades in, glides
/// down from [dy] px above, and (optionally) scales up from [scaleFrom]
/// with [curve] — over the window [startMs]…[startMs + durationMs]. Shows
/// its child untouched when there is no arrival in progress.
class _Arrives extends StatelessWidget {
  const _Arrives({
    required this.startMs,
    required this.durationMs,
    required this.child,
    this.dy = 0.0,
    this.scaleFrom = 1.0,
    this.curve = Curves.easeOutCubic,
  });

  final int startMs;
  final int durationMs;
  final double dy;
  final double scaleFrom;
  final Curve curve;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scope = _ArrivalScope.maybeOf(context);
    if (scope == null) return child;
    return AnimatedBuilder(
      animation: scope.animation,
      child: child,
      builder: (context, child) {
        final raw = ((scope.animation.value * _arrivalMs - startMs) / durationMs).clamp(0.0, 1.0);
        if (raw >= 1.0) return child!;
        final shaped = curve.transform(raw);
        Widget result = child!;
        if (scaleFrom != 1.0) result = Transform.scale(scale: scaleFrom + (1.0 - scaleFrom) * shaped, child: result);
        if (dy != 0.0) result = Transform.translate(offset: Offset(0, dy * (1.0 - shaped)), child: result);
        return Opacity(opacity: Curves.easeOutCubic.transform(raw), child: result);
      },
    );
  }
}

/// Plays the arrival clock whenever [identity] changes to a genuinely
/// different value from the last build — a fresh AnimationController is
/// (re)built via a fresh State only when [identity] itself changes (see the
/// ValueKey in _ShelfContentState), which is exactly the "only replay on a
/// real new arrival, never on an unrelated rebuild of the same item" this
/// needs. The outer shell never scales or overshoots; only the parts inside
/// it ([_Arrives]) do.
class _ArrivalAnimated extends StatefulWidget {
  const _ArrivalAnimated({super.key, required this.identity, required this.child, this.replacing = false});

  final _ItemIdentity identity;
  final bool replacing;
  final Widget child;

  @override
  State<_ArrivalAnimated> createState() => _ArrivalAnimatedState();
}

class _ArrivalAnimatedState extends State<_ArrivalAnimated> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: IslandMotion.shelfArrivalDuration);
    // Built mid-expand or mid-collapse (the shell re-creates the collapsed or
    // expanded card as it crossfades): the shell's own staging covers that
    // moment, so the item isn't re-announced on top of it.
    final expansion = context.getInheritedWidgetOfExactType<IslandExpansion>()?.animation;
    final shellMoving = expansion != null && expansion.isAnimating;
    if (shellMoving) {
      _controller.value = 1.0;
    } else {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Widget child = widget.child;
    if (widget.replacing) {
      // A replacement drops the whole card in from above (−8px), on top of
      // the icon's own settle.
      child = AnimatedBuilder(
        animation: _controller,
        child: child,
        builder: (context, child) {
          final raw = ((_controller.value * _arrivalMs - 70) / 260).clamp(0.0, 1.0);
          final shaped = IslandMotion.popCurve.transform(raw);
          return Opacity(
            opacity: Curves.easeOutCubic.transform(raw),
            child: Transform.translate(offset: Offset(0, -8.0 * (1.0 - shaped)), child: child),
          );
        },
      );
    }
    return _ArrivalScope(animation: _controller, replacing: widget.replacing, child: child);
  }
}

/// How the payload (the held item's card) reacts to the pointer and to the
/// drag: a press nudges it to 98%; a drag-out dims it to 45% and shrinks it to
/// 94% (200ms); hovering back over the pill to delete fades it out entirely
/// (100ms, the delete card takes over); dropping the drag restores it
/// (240ms). All implicit — it's simply always tweening toward whichever value
/// the current state says.
class _PayloadFx extends StatefulWidget {
  const _PayloadFx({required this.isDragging, required this.pendingDelete, required this.child});

  final bool isDragging;
  final bool pendingDelete;
  final Widget child;

  @override
  State<_PayloadFx> createState() => _PayloadFxState();
}

class _PayloadFxState extends State<_PayloadFx> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed != value) setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final pending = widget.pendingDelete;
    final dragging = widget.isDragging && !pending;
    final double opacity = pending ? 0.0 : (dragging ? 0.45 : 1.0);
    final double scale = (pending || dragging) ? 0.94 : (_pressed ? 0.98 : 1.0);
    final Duration duration = pending
        ? const Duration(milliseconds: 100)
        : dragging
        ? const Duration(milliseconds: 200)
        : _pressed
        ? const Duration(milliseconds: 80)
        : const Duration(milliseconds: 240);
    final Curve curve = pending
        ? Curves.easeIn
        : dragging
        ? Curves.easeOutCubic
        : _pressed
        ? Curves.easeOut
        : IslandMotion.expansionCurve;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _setPressed(true),
      onPointerUp: (_) => _setPressed(false),
      onPointerCancel: (_) => _setPressed(false),
      child: AnimatedOpacity(
        opacity: opacity,
        duration: duration,
        curve: curve,
        child: AnimatedScale(scale: scale, duration: duration, curve: curve, child: widget.child),
      ),
    );
  }
}

/// The finished copy card shrinking (to 80%) and fading as the real item
/// arrives in the same slot underneath — so "copying" becomes "held" without a
/// jump.
class _CopyMorphOverlay extends StatefulWidget {
  const _CopyMorphOverlay({required this.snapshot, required this.expanded, required this.onDone});

  final ShelfSnapshot snapshot;
  final bool expanded;
  final VoidCallback onDone;

  @override
  State<_CopyMorphOverlay> createState() => _CopyMorphOverlayState();
}

class _CopyMorphOverlayState extends State<_CopyMorphOverlay> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 160),
  );

  @override
  void initState() {
    super.initState();
    _controller.forward().whenComplete(widget.onDone);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final curved = CurvedAnimation(parent: _controller, curve: Curves.easeInCubic);
    return AnimatedBuilder(
      animation: curved,
      builder: (context, _) => Opacity(
        opacity: 1.0 - curved.value,
        child: Transform.scale(
          scale: 1.0 - 0.2 * curved.value,
          child: ColoredBox(
            color: Colors.black,
            child: _CopyingContent(snapshot: widget.snapshot, expanded: widget.expanded),
          ),
        ),
      ),
    );
  }
}

/// A replaced item sliding down and away (140ms, ease-in) while a faint white
/// rim pulses around the pill (240ms, after 50ms), so the swap reads as one
/// event without the pill itself changing size.
class _ReplaceOverlay extends StatefulWidget {
  const _ReplaceOverlay({required this.outgoing, required this.expanded, required this.onDone});

  final ShelfSnapshot outgoing;
  final bool expanded;
  final VoidCallback onDone;

  @override
  State<_ReplaceOverlay> createState() => _ReplaceOverlayState();
}

class _ReplaceOverlayState extends State<_ReplaceOverlay> with SingleTickerProviderStateMixin {
  static const int _totalMs = 290;
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: _totalMs),
  );

  @override
  void initState() {
    super.initState();
    _controller.forward().whenComplete(widget.onDone);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final radius = math.min(24.0, math.min(constraints.maxWidth, constraints.maxHeight) / 2);
        return AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            final e = _controller.value * _totalMs;
            final out = Curves.easeInCubic.transform((e / 140).clamp(0.0, 1.0));
            final rim = ((e - 50) / 240).clamp(0.0, 1.0);
            // 0 → 18% → 0, peaking midway.
            final rimAlpha = 0.18 * math.sin(rim * math.pi);
            return Stack(
              fit: StackFit.expand,
              children: [
                if (out < 1.0)
                  Opacity(
                    opacity: 1.0 - out,
                    child: Transform.translate(
                      offset: Offset(0, (widget.expanded ? 8.0 : 5.0) * out),
                      child: Transform.scale(
                        scale: 1.0 - 0.06 * out,
                        child: ColoredBox(
                          color: Colors.black,
                          child: _PlainShelfContent(snapshot: widget.outgoing, expanded: widget.expanded),
                        ),
                      ),
                    ),
                  ),
                DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(radius),
                    border: Border.all(color: Colors.white.withValues(alpha: rimAlpha), width: 1.5),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

/// Plays exactly once against a fixed, already-final [snapshot] (the last
/// real content _ShelfContentState remembered — this never re-triggers
/// itself, since its own parent doesn't rebuild it with a new snapshot
/// once it's showing) and calls [onComplete] the instant it finishes —
/// island_shell.dart's own Shelf listener is what's actually waiting on
/// that callback before it calls `_stack.remove('shelf')`/collapses (see
/// buildShelfActivity's own doc comment for the full sequencing this
/// enables: the animation plays against real, still-registered content
/// instead of being cut off by an immediate removal).
///
/// [reason] picks between the two deliberately different exit feels:
/// [ShelfEmptyReason.draggedOut] is calmer and confirms success — the dimmed
/// item and outline clear, a green circle pops in and its checkmark draws on,
/// holds a beat, then fades. [ShelfEmptyReason.deleted] is snappier: the bin's
/// lid snaps shut to "catch" the item, then the red card contracts and
/// fades.
class _ShelfExitAnimated extends StatefulWidget {
  const _ShelfExitAnimated({
    required this.snapshot,
    required this.expanded,
    required this.reason,
    required this.onComplete,
  });

  final ShelfSnapshot snapshot;
  final bool expanded;
  final ShelfEmptyReason reason;
  final VoidCallback onComplete;

  @override
  State<_ShelfExitAnimated> createState() => _ShelfExitAnimatedState();
}

class _ShelfExitAnimatedState extends State<_ShelfExitAnimated> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  bool _completed = false;

  @override
  void initState() {
    super.initState();
    final duration = widget.reason == ShelfEmptyReason.draggedOut
        ? IslandMotion.shelfDragOutExitDuration
        : IslandMotion.shelfDeleteExitDuration;
    _controller = AnimationController(vsync: this, duration: duration)
      ..addStatusListener((status) {
        // Guarded on _completed rather than trusting a single
        // AnimationStatus.completed callback to fire only once — belt and
        // suspenders around exactly the kind of double-invocation bug that
        // bit ShelfChannel.swift's own endedAt:operation: earlier this same
        // feature; calling onComplete twice here would ask island_shell.dart
        // to _stack.remove('shelf') a second time, harmless on its own
        // (ActivityStack.remove no-ops on a missing id) but not a pattern
        // worth relying on staying harmless.
        if (status == AnimationStatus.completed && !_completed) {
          _completed = true;
          widget.onComplete();
        }
      })
      ..forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final snapshot = widget.snapshot;
    if (widget.reason == ShelfEmptyReason.draggedOut) return _draggedOut(snapshot);
    if (snapshot.pendingDelete) return _deleted(snapshot);
    // Deleted without the red card ever having shown: contract and fade.
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final p = IslandMotion.shelfExitCurve.transform(_controller.value);
        return Opacity(
          opacity: (1.0 - p).clamp(0.0, 1.0),
          child: Transform.scale(
            scale: 1.0 - 0.12 * p,
            child: _PlainShelfContent(snapshot: snapshot, expanded: widget.expanded),
          ),
        );
      },
    );
  }

  /// Timeline (470ms): payload and dashed outline clear over 100ms; the green
  /// circle pops in at +30ms and its tick draws on at +70ms (see [CheckPop]);
  /// a short hold; the whole thing fades over the last 120ms.
  Widget _draggedOut(ShelfSnapshot snapshot) {
    final total = IslandMotion.shelfDragOutExitDuration.inMilliseconds;
    final size = widget.expanded ? 32.0 : 22.0;
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final e = _controller.value * total;
        final clear = Curves.easeIn.transform((e / 100).clamp(0.0, 1.0));
        final fadeOut = Curves.easeIn.transform(((e - 350) / 120).clamp(0.0, 1.0));
        return Stack(
          fit: StackFit.expand,
          children: [
            Opacity(
              opacity: ((1.0 - clear) * 0.45).clamp(0.0, 1.0),
              child: Transform.scale(
                scale: 0.94,
                child: _PlainShelfContent(snapshot: snapshot, expanded: widget.expanded),
              ),
            ),
            Opacity(opacity: 1.0 - clear, child: const _DashedOutline()),
            Center(
              child: Opacity(
                opacity: (1.0 - fadeOut).clamp(0.0, 1.0),
                child: CheckPop(
                  key: const ValueKey('shelf-exit-check'),
                  size: size,
                  circleColor: Colors.greenAccent,
                  checkColor: Colors.black,
                  delay: const Duration(milliseconds: 30),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  /// Timeline (260ms): the lid snaps shut over the first 90ms; the bin, text
  /// and warning contract (1 → 0.88) and fade over 160ms starting at +40ms;
  /// the red wash fades with them.
  Widget _deleted(ShelfSnapshot snapshot) {
    final total = IslandMotion.shelfDeleteExitDuration.inMilliseconds;
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final e = _controller.value * total;
        final lid = 1.0 - Curves.easeInCubic.transform((e / 90).clamp(0.0, 1.0));
        final contract = Curves.easeInCubic.transform(((e - 40) / 160).clamp(0.0, 1.0));
        return _DeleteCard(
          expanded: widget.expanded,
          wash: 1.0 - contract,
          content: 1.0 - contract,
          contentScale: 1.0 - 0.12 * contract,
          lid: lid,
          warning: 1.0 - contract,
        );
      },
    );
  }
}

/// The plain, unanimated content for a real held item or a copy in progress —
/// factored out so both the live (non-exiting) path and _ShelfExitAnimated's
/// own frozen last-snapshot path render identically, just wrapped in
/// different surrounding animation. (The delete card is its own layer; see
/// [_DeleteLayer].)
class _PlainShelfContent extends StatelessWidget {
  const _PlainShelfContent({required this.snapshot, required this.expanded});

  final ShelfSnapshot snapshot;
  final bool expanded;

  @override
  Widget build(BuildContext context) {
    if (snapshot.isCopying) {
      return _CopyingContent(snapshot: snapshot, expanded: expanded);
    }
    return expanded ? _ShelfExpanded(snapshot: snapshot) : _ShelfCollapsed(snapshot: snapshot);
  }
}

class _ShelfCollapsed extends StatelessWidget {
  const _ShelfCollapsed({required this.snapshot});

  final ShelfSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    final displayName = snapshot.displayName!;
    return Semantics(
      label: '${_kindLabel(snapshot.kind!)} on the Shelf: $displayName.',
      excludeSemantics: true,
      child: _DragOutHandle(
        enabled: !snapshot.isDragging,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Row(
            children: [
              _Arrives(
                startMs: 60,
                durationMs: 340,
                dy: -6,
                scaleFrom: 0.78,
                curve: IslandMotion.popCurve,
                child: _ItemPreview(snapshot: snapshot, size: 22),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: _Arrives(
                  startMs: 90,
                  durationMs: 220,
                  dy: -3,
                  child: Text(
                    displayName,
                    style: const TextStyle(color: Colors.white, fontSize: 14),
                    overflow: TextOverflow.ellipsis,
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

class _ShelfExpanded extends StatelessWidget {
  const _ShelfExpanded({required this.snapshot});

  final ShelfSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    final displayName = snapshot.displayName!;
    final kind = snapshot.kind!;
    final sizeBytes = snapshot.sizeBytes;
    final chip = shelfChipLabel(snapshot);
    final replacing = _ArrivalScope.maybeOf(context)?.replacing ?? false;
    return Semantics(
      label:
          '${_kindLabel(kind)} on the Shelf: $displayName.'
          '${sizeBytes != null ? " ${formatByteSize(sizeBytes)}." : ""} '
          'Drag to move it off the Shelf.',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: _DragOutHandle(
          enabled: !snapshot.isDragging,
          child: Stack(
            // Fills the card so the row stays vertically centred and the
            // corner chip can sit in the bottom-right.
            fit: StackFit.expand,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  // Expanding: the icon scales up 0.86 → 1. Arriving: it
                  // drops in with a little weight (a replacement settles
                  // from 0.84 instead, since the card itself drops in).
                  ExpansionStaged(
                    startMs: IslandMotion.expandedInStartMs,
                    durationMs: 240,
                    scaleFrom: 0.86,
                    child: _Arrives(
                      startMs: replacing ? 70 : 60,
                      durationMs: replacing ? 260 : 340,
                      dy: replacing ? 0 : -6,
                      scaleFrom: replacing ? 0.84 : 0.78,
                      curve: IslandMotion.popCurve,
                      child: _ItemPreview(snapshot: snapshot, size: 56),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    // Three lines, most to least important: the name, a
                    // muted type · size line, then a small hint.
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ExpansionStaged(
                          startMs: 100,
                          durationMs: 220,
                          dy: -5,
                          child: _Arrives(
                            startMs: 90,
                            durationMs: 220,
                            dy: -3,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  displayName,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  shelfDetailLine(snapshot),
                                  style: const TextStyle(color: Colors.white60, fontSize: 13),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 3),
                        ExpansionStaged(
                          startMs: 140,
                          durationMs: 180,
                          child: _Arrives(
                            startMs: 140,
                            durationMs: 220,
                            child: _HintLine(text: snapshot.isDragging ? 'Dragging out…' : shelfHintLine(kind)),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              Positioned(
                right: 0,
                bottom: 0,
                // Fades out with the dimming payload while dragging (and
                // can't be hovered then).
                child: IgnorePointer(
                  ignoring: snapshot.isDragging,
                  child: AnimatedOpacity(
                    opacity: snapshot.isDragging ? 0.0 : 1.0,
                    duration: const Duration(milliseconds: 150),
                    curve: Curves.easeOut,
                    child: ExpansionStaged(
                      startMs: 140,
                      durationMs: 180,
                      child: _Arrives(
                        startMs: 140,
                        durationMs: 220,
                        child: _CornerChip(label: chip, icon: kind == ShelfItemKind.file ? Icons.drag_indicator : null),
                      ),
                    ),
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

/// The small third line. Cross-fades (150ms) when it flips between the
/// resting hint and "Dragging out…".
class _HintLine extends StatelessWidget {
  const _HintLine({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 150),
      switchInCurve: Curves.easeOut,
      switchOutCurve: Curves.easeOut,
      layoutBuilder: (current, previous) => Stack(alignment: Alignment.centerLeft, children: [...previous, ?current]),
      child: Text(
        text,
        key: ValueKey(text),
        style: const TextStyle(color: Colors.white38, fontSize: 12),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }
}

/// "PDF Document · 2.4 MB", "Folder · 46.0 MB", "Text Snippet · 248 words" —
/// the muted second line of the expanded card. Falls back to the plain kind
/// word when the system gave no type name.
String shelfDetailLine(ShelfSnapshot snapshot) {
  final kind = snapshot.kind!;
  final label = switch (kind) {
    ShelfItemKind.text => 'Text Snippet',
    _ => snapshot.kindDescription ?? _kindLabel(kind),
  };
  final extra = switch (kind) {
    ShelfItemKind.text =>
      snapshot.wordCount == null ? null : '${snapshot.wordCount} ${snapshot.wordCount == 1 ? 'word' : 'words'}',
    _ => snapshot.sizeBytes == null ? null : formatByteSize(snapshot.sizeBytes!),
  };
  return extra == null ? label : '$label · $extra';
}

/// The small third line telling the user what the item can do.
String shelfHintLine(ShelfItemKind kind) {
  return switch (kind) {
    ShelfItemKind.text => 'Drag to paste in any editor',
    _ => 'Drag to copy or open',
  };
}

/// The corner chip's label: "14 items" for a folder (when counted), "Text"
/// for a snippet, otherwise the "Drag out" affordance.
String shelfChipLabel(ShelfSnapshot snapshot) {
  switch (snapshot.kind!) {
    case ShelfItemKind.folder:
      final count = snapshot.itemCount;
      if (count == null) return 'Drag out';
      return '$count ${count == 1 ? 'item' : 'items'}';
    case ShelfItemKind.text:
      return 'Text';
    case ShelfItemKind.file:
      return 'Drag out';
  }
}

/// A small outlined label in the card's bottom-right corner. Brightens
/// slightly under the pointer (120ms) — no scale, no bounce.
class _CornerChip extends StatefulWidget {
  const _CornerChip({required this.label, this.icon});

  final String label;
  final IconData? icon;

  @override
  State<_CornerChip> createState() => _CornerChipState();
}

class _CornerChipState extends State<_CornerChip> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOut,
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: _hovered ? 0.1 : 0.0),
          borderRadius: BorderRadius.circular(7),
          border: Border.all(color: _hovered ? Colors.white38 : Colors.white24),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.icon != null) ...[Icon(widget.icon, size: 11, color: Colors.white54), const SizedBox(width: 3)],
            Text(widget.label, style: const TextStyle(color: Colors.white54, fontSize: 11)),
          ],
        ),
      ),
    );
  }
}

/// The dashed outline's own clock: fades in over 180ms (after a 20ms beat)
/// with a single 9px glide — one dash-plus-gap — then stops completely (no
/// marching ants); fades out over 140ms when the drag ends.
class _DashLayer extends StatefulWidget {
  const _DashLayer({required this.active});

  final bool active;

  @override
  State<_DashLayer> createState() => _DashLayerState();
}

class _DashLayerState extends State<_DashLayer> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 200),
    reverseDuration: const Duration(milliseconds: 140),
  );

  @override
  void initState() {
    super.initState();
    if (widget.active) _controller.forward();
  }

  @override
  void didUpdateWidget(covariant _DashLayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active != oldWidget.active) {
      widget.active ? _controller.forward() : _controller.reverse();
    }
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
        if (_controller.value == 0.0) return const SizedBox.shrink();
        final p = Curves.easeOutCubic.transform(((_controller.value - 0.1) / 0.9).clamp(0.0, 1.0));
        return Opacity(
          opacity: p,
          child: RepaintBoundary(child: _DashedOutline(phase: _dashCycle * (1.0 - p))),
        );
      },
    );
  }
}

/// One dash plus one gap, in px.
const double _dashCycle = 9.0;

/// A dashed rounded outline filling its parent, inset a little from the
/// pill's own edge, with the same corner radius rule the shell uses.
class _DashedOutline extends StatelessWidget {
  const _DashedOutline({this.phase = 0.0});

  /// How far the dashes are shifted back along the path, in px (0 at rest).
  final double phase;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final radius = math.min(24.0, math.min(constraints.maxWidth, constraints.maxHeight) / 2);
        return CustomPaint(
          painter: _DashedRRectPainter(radius: radius, phase: phase),
        );
      },
    );
  }
}

class _DashedRRectPainter extends CustomPainter {
  _DashedRRectPainter({required this.radius, required this.phase});

  final double radius;
  final double phase;

  @override
  void paint(Canvas canvas, Size size) {
    // A stroke is centred on its path; half-a-stroke extra keeps the outer
    // edge exactly _outlineInset from the pill, like the red outline's.
    const inset = _outlineInset + _outlineStroke / 2;
    final rect = RRect.fromRectAndRadius(
      Rect.fromLTWH(inset, inset, size.width - inset * 2, size.height - inset * 2),
      Radius.circular(math.max(0, radius - inset)),
    );
    final paint = Paint()
      ..color = Colors.white38
      ..style = PaintingStyle.stroke
      ..strokeWidth = _outlineStroke;
    final path = Path()..addRRect(rect);
    for (final metric in path.computeMetrics()) {
      var distance = -phase;
      while (distance < metric.length) {
        final start = math.max(0.0, distance);
        final end = math.min(distance + 5, metric.length);
        if (end > start) canvas.drawPath(metric.extractPath(start, end), paint);
        distance += _dashCycle;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedRRectPainter oldDelegate) => oldDelegate.radius != radius || oldDelegate.phase != phase;
}

/// A copy in progress. Collapsed: a small ring + "Copying (name)…".
/// Expanded: a larger ring, the name, "X of Y" and a progress bar. The ring
/// and bar are determinate once the total is known, indeterminate before.
class _CopyingContent extends StatelessWidget {
  const _CopyingContent({required this.snapshot, required this.expanded});

  final ShelfSnapshot snapshot;
  final bool expanded;

  @override
  Widget build(BuildContext context) {
    final displayName = snapshot.displayName!;
    final fraction = snapshot.copyFraction;
    final label = 'Copying $displayName…';
    return Semantics(
      label: fraction == null
          ? 'Copying $displayName to the Shelf.'
          : 'Copying $displayName to the Shelf, ${(fraction * 100).floor()} percent.',
      excludeSemantics: true,
      liveRegion: true,
      child: expanded ? _expanded(label, fraction) : _collapsed(label, fraction),
    );
  }

  Widget _collapsed(String label, double? fraction) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(width: 16, height: 16, child: _Ring(fraction: fraction, strokeWidth: 2)),
          const SizedBox(width: 9),
          Flexible(
            child: Text(
              label,
              style: const TextStyle(color: Colors.white, fontSize: 14),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }

  Widget _expanded(String label, double? fraction) {
    final copied = snapshot.copiedBytes;
    final total = snapshot.totalBytes;
    final detail = (copied != null && total != null && total > 0)
        ? 'Copying to Shelf · ${formatByteSize(copied)} of ${formatByteSize(total)}'
        : 'Copying to Shelf';
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Row(
        children: [
          SizedBox(width: 44, height: 44, child: _Ring(fraction: fraction, strokeWidth: 3.5)),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w600),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 3),
                Text(
                  detail,
                  style: const TextStyle(color: Colors.white60, fontSize: 12),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 8),
                _Bar(fraction: fraction),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A ring that eases (250ms, ease-out) between progress values instead of
/// jumping, and brightens as it completes. Isolated in its own repaint
/// boundary so its repaints don't re-rasterize the text beside it.
class _Ring extends StatelessWidget {
  const _Ring({required this.fraction, required this.strokeWidth});

  final double? fraction;
  final double strokeWidth;

  @override
  Widget build(BuildContext context) {
    final value = fraction;
    if (value == null) {
      return RepaintBoundary(
        child: CircularProgressIndicator(strokeWidth: strokeWidth, color: Colors.white70),
      );
    }
    return RepaintBoundary(
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: value),
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOutCubic,
        builder: (context, v, _) => CircularProgressIndicator(
          value: v,
          strokeWidth: strokeWidth,
          color: Color.lerp(Colors.white70, Colors.white, v),
          backgroundColor: Colors.white24,
        ),
      ),
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({required this.fraction});

  final double? fraction;

  @override
  Widget build(BuildContext context) {
    final value = fraction;
    return RepaintBoundary(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(2),
        child: SizedBox(
          height: 4,
          child: value == null
              ? const LinearProgressIndicator(color: Colors.white70, backgroundColor: Colors.white24)
              : TweenAnimationBuilder<double>(
                  tween: Tween(end: value),
                  duration: const Duration(milliseconds: 250),
                  curve: Curves.easeOutCubic,
                  builder: (context, v, _) => LinearProgressIndicator(
                    value: v,
                    color: Color.lerp(Colors.white70, Colors.white, v),
                    backgroundColor: Colors.white24,
                  ),
                ),
        ),
      ),
    );
  }
}

/// The release-to-delete card as its own layer: a faint red wash and edge
/// fading in (180ms), the bin and copy easing in with a slight scale (180ms,
/// after 50ms), the bin's lid lifting once and holding still (220ms, after
/// 70ms), and — expanded — a warning mark (160ms, after 90ms). Reverses (a
/// drag that moves away again) over 160ms. See [_DeleteCard] for the drawing.
class _DeleteLayer extends StatefulWidget {
  const _DeleteLayer({required this.active, required this.expanded});

  final bool active;
  final bool expanded;

  @override
  State<_DeleteLayer> createState() => _DeleteLayerState();
}

class _DeleteLayerState extends State<_DeleteLayer> with SingleTickerProviderStateMixin {
  static const double _total = 310;
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 310),
    reverseDuration: const Duration(milliseconds: 160),
  );

  @override
  void initState() {
    super.initState();
    if (widget.active) _controller.forward();
  }

  @override
  void didUpdateWidget(covariant _DeleteLayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active != oldWidget.active) {
      widget.active ? _controller.forward() : _controller.reverse();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  double _window(double startMs, double endMs, Curve curve) =>
      curve.transform(((_controller.value * _total - startMs) / (endMs - startMs)).clamp(0.0, 1.0));

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        if (_controller.value == 0.0 && !widget.active) return const SizedBox.shrink();
        return _DeleteCard(
          expanded: widget.expanded,
          wash: _window(0, 180, Curves.easeOutCubic),
          content: _window(50, 230, Curves.easeOutCubic),
          contentScale: 0.94 + 0.06 * _window(50, 230, Curves.easeOutCubic),
          lid: _window(70, 290, const Cubic(0.22, 1.0, 0.36, 1.0)),
          warning: _window(90, 250, Curves.easeOutCubic),
        );
      },
    );
  }
}

/// Draws the delete card for the given animation values (all 0..1 except
/// [contentScale]): [wash] the red tint and edge, [content] the bin and text
/// opacity, [lid] how far the bin's lid is open, [warning] the expanded
/// card's warning mark.
class _DeleteCard extends StatelessWidget {
  const _DeleteCard({
    required this.expanded,
    required this.wash,
    required this.content,
    required this.contentScale,
    required this.lid,
    required this.warning,
  });

  final bool expanded;
  final double wash;
  final double content;
  final double contentScale;
  final double lid;
  final double warning;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        Opacity(opacity: wash.clamp(0.0, 1.0), child: const _RedOutline()),
        Opacity(
          opacity: content.clamp(0.0, 1.0),
          child: Transform.scale(
            scale: contentScale,
            child: Semantics(
              label: 'Release to delete this item from the Shelf.',
              excludeSemantics: true,
              liveRegion: true,
              child: expanded ? _expanded() : _collapsed(),
            ),
          ),
        ),
      ],
    );
  }

  Widget _collapsed() {
    return Center(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _Bin(size: 18, lidOpen: lid),
          const SizedBox(width: 8),
          const Flexible(
            child: Text(
              'Release to delete',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: Colors.redAccent, fontSize: 14, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  Widget _expanded() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
      child: Row(
        children: [
          _Bin(size: 48, lidOpen: lid),
          const SizedBox(width: 14),
          const Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Release to delete',
                  style: TextStyle(color: Colors.redAccent, fontSize: 16, fontWeight: FontWeight.w700),
                ),
                SizedBox(height: 3),
                Text('Drop item here to remove from Shelf', style: TextStyle(color: Colors.white60, fontSize: 12)),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Opacity(
            opacity: warning.clamp(0.0, 1.0),
            child: Transform.scale(
              scale: 0.85 + 0.15 * warning.clamp(0.0, 1.0),
              child: const Icon(Icons.warning_amber_rounded, color: Colors.redAccent, size: 22),
            ),
          ),
        ],
      ),
    );
  }
}

/// A bin drawn in two parts so only the lid moves: it lifts (about 1.4/24 of
/// the icon height) and tilts to −14° about its left edge as [lidOpen] goes
/// 0 → 1, then holds still — no wiggle.
class _Bin extends StatelessWidget {
  const _Bin({required this.size, required this.lidOpen});

  final double size;
  final double lidOpen;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: _BinPainter(lidOpen: lidOpen.clamp(0.0, 1.0))),
    );
  }
}

class _BinPainter extends CustomPainter {
  _BinPainter({required this.lidOpen});

  final double lidOpen;

  @override
  void paint(Canvas canvas, Size size) {
    final u = size.width / 24.0;
    final paint = Paint()..color = Colors.redAccent;
    // Body.
    final body = Path()
      ..moveTo(6 * u, 9 * u)
      ..lineTo(18 * u, 9 * u)
      ..lineTo(17.1 * u, 19.6 * u)
      ..arcToPoint(Offset(15.3 * u, 21 * u), radius: Radius.circular(1.8 * u))
      ..lineTo(8.7 * u, 21 * u)
      ..arcToPoint(Offset(6.9 * u, 19.6 * u), radius: Radius.circular(1.8 * u))
      ..close();
    canvas.drawPath(body, paint);
    final slot = Paint()..color = Colors.black.withValues(alpha: 0.5);
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(9.6 * u, 11.2 * u, 1.3 * u, 6.6 * u), Radius.circular(0.65 * u)),
      slot,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(13.1 * u, 11.2 * u, 1.3 * u, 6.6 * u), Radius.circular(0.65 * u)),
      slot,
    );
    // Lid: pivots about its left-bottom corner and lifts a little.
    canvas.save();
    canvas.translate(0, -1.4 * u * lidOpen);
    canvas.translate(4 * u, 7.6 * u);
    canvas.rotate(-14 * math.pi / 180 * lidOpen);
    canvas.translate(-4 * u, -7.6 * u);
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(4 * u, 5.2 * u, 16 * u, 2.4 * u), Radius.circular(1.2 * u)),
      paint,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(9.3 * u, 3 * u, 5.4 * u, 2.4 * u), Radius.circular(1 * u)),
      paint,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BinPainter oldDelegate) => oldDelegate.lidOpen != lidOpen;
}

/// How far every outline sits in from the pill's edge — the same on all four
/// sides.
const double _outlineInset = 3.0;

/// Line thickness of both outlines (red and dashed).
const double _outlineStroke = 2.4;

/// A faint red wash and edge, inset evenly from the pill's edge.
class _RedOutline extends StatelessWidget {
  const _RedOutline();

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final radius = math.min(24.0, math.min(constraints.maxWidth, constraints.maxHeight) / 2);
        return Padding(
          padding: const EdgeInsets.all(_outlineInset),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Colors.redAccent.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(math.max(0, radius - _outlineInset)),
              border: Border.all(color: Colors.redAccent.withValues(alpha: 0.4), width: _outlineStroke),
            ),
          ),
        );
      },
    );
  }
}
