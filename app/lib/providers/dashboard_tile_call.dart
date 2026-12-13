import 'package:flutter/material.dart';

import 'call_activity.dart';
import 'call_layouts.dart';
import 'call_motion.dart';
import 'call_pill_parts.dart';
import 'call_pill_tokens.dart';
import 'call_provider.dart';
import 'dashboard_tasks.dart';
import 'dashboard_tokens.dart';
import 'duration_format.dart';

/// What a call tile calls the app for a screen reader and the Open button.
String _appLabel(CallEvent e) => e.appName.trim().isEmpty ? 'Call' : e.appName.trim();

/// How long the call has been going, in words a screen reader can say.
String _lengthLabel(CallEvent e) {
  final at = e.connectedAt;
  if (at == null) return '00:00';
  final d = DateTime.now().difference(at);
  return formatDuration(d.isNegative ? Duration.zero : d);
}

/// A call or meeting that is still going, as a tile of the given [size] and [width]. Open is on
/// the tile; a click anywhere else is Open too.
Widget callTile(CallTask task, TileSize size, double width, DashboardActions actions) {
  return SizedBox(
    key: const ValueKey('call-tile'),
    width: width,
    height: size.height,
    child: Builder(
      builder: (context) {
        final radius = TileCorners.of(context, base: size == TileSize.full ? 12 : 10);
        return Material(
          type: MaterialType.transparency,
          child: _TileFeel(
            radius: radius,
            child: ClipRRect(
              borderRadius: radius,
              child: _CallTile(task: task, size: size, width: width, actions: actions),
            ),
          ),
        );
      },
    ),
  );
}

/// The tile body's hover and press (motion spec #08): the card lightens on hover, dips slightly
/// when pressed and springs back on release. Reduce Motion: the colour only, and a press dims
/// the tile instead. It listens with raw pointer events, so the dashboard's own tap (a click on
/// the tile opens the call) is untouched.
class _TileFeel extends StatefulWidget {
  const _TileFeel({required this.radius, required this.child});

  final BorderRadius radius;
  final Widget child;

  @override
  State<_TileFeel> createState() => _TileFeelState();
}

class _TileFeelState extends State<_TileFeel> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Listener(
        onPointerDown: (_) => setState(() => _pressed = true),
        onPointerUp: (_) => setState(() => _pressed = false),
        onPointerCancel: (_) => setState(() => _pressed = false),
        child: AnimatedOpacity(
          opacity: _pressed && reduce ? 0.84 : 1.0,
          duration: CallMotion.pressDown,
          child: AnimatedScale(
            scale: _pressed && !reduce ? 0.985 : 1.0,
            duration: _pressed ? CallMotion.pressDown : CallMotion.release,
            curve: _pressed ? kCurveExpand : kCurveSettle,
            child: TweenAnimationBuilder<Color?>(
              tween: ColorTween(end: _hovered ? CallPillTokens.cardBgHover : CallPillTokens.cardBg),
              duration: reduce ? const Duration(milliseconds: 100) : CallMotion.hover,
              curve: kCurveExpand,
              builder: (context, fill, child) =>
                  DashSurface(radius: widget.radius, fill: fill ?? CallPillTokens.cardBg, child: child),
              child: widget.child,
            ),
          ),
        ),
      ),
    );
  }
}

class _CallTile extends StatelessWidget {
  const _CallTile({required this.task, required this.size, required this.width, required this.actions});

  final CallTask task;
  final TileSize size;
  final double width;
  final DashboardActions actions;

  CallEvent get _e => task.event;

  @override
  Widget build(BuildContext context) {
    final copy = CallCopy(_e);
    final full = size == TileSize.full;
    final base = switch (size) {
      TileSize.full => CallLayouts.ongoingFull,
      TileSize.primary => CallLayouts.ongoingPrimary,
      TileSize.secondary => CallLayouts.ongoingSecondary,
    };
    // A narrower tile (beside the queue pager) keeps its right-hand cluster on the right edge.
    final l = base.fitted(width, clusterRight: !full);
    final subtitle = full
        ? copy.subtitle
        // A titled call's second line in the smaller tiles is the service.
        : (copy.hasTitle && copy.hasApp ? _appLabel(_e) : copy.subtitle);

    return Stack(
      children: [
        Positioned.fromRect(
          rect: l.mark,
          child: CallMarkSquircle(event: _e, size: l.mark.width),
        ),
        Positioned.fromRect(rect: l.title.rect, child: callTextBox(l.title, copy.name, CallPillTokens.textPrimary)),
        if (l.subtitle != null)
          Positioned.fromRect(
            rect: l.subtitle!.rect,
            child: callTextBox(l.subtitle!, subtitle, CallPillTokens.textSecondary),
          ),
        if (full) ...[
          Positioned.fromRect(
            rect: l.dot!,
            child: LiveDot(size: l.dot!.width),
          ),
          Positioned.fromRect(
            rect: l.duration!.rect,
            child: callDurationBox(
              l.duration!,
              since: _e.connectedAt,
              fixed: _e.connectedAt == null ? Duration.zero : null,
            ),
          ),
        ] else
          // The dot and the length sit against the Open capsule, so a call past an hour (h:mm:ss)
          // never runs under it.
          Positioned(
            left: 0,
            right: width - l.open!.left + 10,
            top: l.duration!.rect.top,
            height: l.duration!.rect.height,
            child: Align(
              alignment: Alignment.centerRight,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  LiveDot(size: l.dot!.width),
                  const SizedBox(width: 4.6),
                  callDurationBox(
                    l.duration!,
                    since: _e.connectedAt,
                    fixed: _e.connectedAt == null ? Duration.zero : null,
                  ),
                ],
              ),
            ),
          ),
        Positioned.fromRect(
          rect: l.open!,
          child: OpenCapsule(
            label: 'Open ${_appLabel(_e)}',
            onTap: () {
              actions.onCallAction(task, CallAction.open);
              actions.onInteraction();
            },
          ),
        ),
      ],
    );
  }
}

/// The collapsed pill's primary slot, [width] wide: the app's mark, the call's name and the
/// running length. [width] is the content box (the pill less 8 on each side when alone); with
/// chips beside it a narrower slot drops the live dot so the name and the whole length keep their
/// room.
Widget callCollapsedPrimary(CallTask task, double width) {
  final e = task.event;
  final copy = CallCopy(e);
  final l = CallLayouts.collapsed(width, showDot: width > 190);
  return SizedBox(
    key: const ValueKey('call-collapsed'),
    width: width,
    height: CallLayouts.collapsedHeight,
    child: Material(
      type: MaterialType.transparency,
      child: Semantics(
        label: '${copy.name}, in a call for ${_lengthLabel(e)}.',
        excludeSemantics: true,
        child: Stack(
          children: [
            Positioned.fromRect(
              rect: l.mark,
              child: CallMarkSquircle(event: e, size: l.mark.width, circular: true),
            ),
            Positioned.fromRect(rect: l.title.rect, child: callTextBox(l.title, copy.name, CallPillTokens.textPrimary)),
            callCollapsedTail(
              leadSlot: 10.6,
              lead: l.dot == null ? null : LiveDot(size: l.dot!.width),
              duration: callDurationBox(
                l.duration!,
                since: e.connectedAt,
                fixed: e.connectedAt == null ? Duration.zero : null,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// The collapsed chip, 26 × 25: the call's mark in a live-green rim.
Widget callChip(CallTask task) {
  return Container(
    key: const ValueKey('call-chip'),
    width: CallPillTokens.chipSize.width,
    height: CallPillTokens.chipSize.height,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: CallPillTokens.chipBg,
      borderRadius: BorderRadius.circular(CallPillTokens.rChip),
      border: Border.all(color: CallPillTokens.liveChipBorder),
    ),
    child: CallMarkSquircle(event: task.event, size: CallPillTokens.markChip),
  );
}
