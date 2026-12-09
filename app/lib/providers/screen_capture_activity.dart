import 'package:flutter/material.dart';

import '../engine/activity.dart';
import '../shell/motion_widgets.dart';

/// Screen capture indicator (§04/§05, v1 tier) — see
/// ScreenCaptureActivityProvider for the source. "Screen Recording" is
/// macOS's own label for this indicator regardless of whether it's an
/// actual recording, a screen share, or a one-off screenshot — matched here
/// on purpose rather than trying to word it more precisely than the system
/// indicator does.
Activity buildScreenCaptureActivity() {
  return Activity(
    id: 'screen-capture-activity',
    priority: ActivityPriority.alert,
    collapsedBuilder: (context, state) => const _ScreenCaptureActiveContent(),
    expandedBuilder: (context, state) => const _ScreenCaptureActiveContent(expanded: true),
  );
}

class _ScreenCaptureActiveContent extends StatelessWidget {
  const _ScreenCaptureActiveContent({this.expanded = false});

  final bool expanded;

  @override
  Widget build(BuildContext context) {
    const iconWidget = Icon(Icons.screen_share, color: Color(0xFFBF5AF2), size: 18);
    const textWidget = Text('Screen Recording', style: TextStyle(color: Colors.white, fontSize: 15));
    // The stagger only applies to the expanded card; the collapsed pill is left exactly as it was.
    final icon = expanded ? const StagedIcon(child: iconWidget) : iconWidget;
    final text = expanded ? const StagedText(child: textWidget) : textWidget;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Semantics(
        label: 'Screen Recording.',
        excludeSemantics: true,
        liveRegion: true,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            icon,
            const SizedBox(width: 9),
            text,
          ],
        ),
      ),
    );
  }
}
