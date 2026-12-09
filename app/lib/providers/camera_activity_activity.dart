import 'package:flutter/material.dart';

import '../engine/activity.dart';
import '../shell/motion_widgets.dart';

/// Camera-in-use indicator (§04/§05, v1 tier) — see CameraActivityProvider
/// for the (fragile, log-based) source. Persists for as long as the camera
/// stays active, same as the mic indicator, not a one-off notification.
Activity buildCameraActivity() {
  return Activity(
    id: 'camera-activity',
    priority: ActivityPriority.alert,
    collapsedBuilder: (context, state) => const _CameraActiveContent(),
    expandedBuilder: (context, state) => const _CameraActiveContent(expanded: true),
  );
}

class _CameraActiveContent extends StatelessWidget {
  const _CameraActiveContent({this.expanded = false});

  final bool expanded;

  @override
  Widget build(BuildContext context) {
    const iconWidget = Icon(Icons.videocam, color: Color(0xFF32D74B), size: 18);
    const textWidget = Text('Camera in use', style: TextStyle(color: Colors.white, fontSize: 15));
    // The stagger only applies to the expanded card; the collapsed pill is left exactly as it was.
    final icon = expanded ? const StagedIcon(child: iconWidget) : iconWidget;
    final text = expanded ? const StagedText(child: textWidget) : textWidget;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Semantics(
        label: 'Camera in use.',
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
