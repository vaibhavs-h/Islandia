import 'package:flutter/material.dart';

import '../engine/activity.dart';

/// Camera-in-use indicator (§04/§05, v1 tier) — see CameraActivityProvider
/// for the (fragile, log-based) source. Persists for as long as the camera
/// stays active, same as the mic indicator, not a one-off notification.
Activity buildCameraActivity() {
  return Activity(
    id: 'camera-activity',
    priority: ActivityPriority.alert,
    collapsedBuilder: (context, state) => const _CameraActiveContent(),
    // A glance, not a card: there is no expanded view. The shell never opens
    // one, and steps back to the normal pill if this takes over an expanded
    // one — this builder only has to look right while that happens.
    expandedBuilder: (context, state) => const _CameraActiveContent(),
    expandable: false,
  );
}

class _CameraActiveContent extends StatelessWidget {
  const _CameraActiveContent();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Semantics(
          label: 'Camera in use.',
          excludeSemantics: true,
          liveRegion: true,
          child: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.videocam, color: Color(0xFF32D74B), size: 18),
              SizedBox(width: 9),
              Text('Camera in use', style: TextStyle(color: Colors.white, fontSize: 15)),
            ],
          ),
        ),
      ),
    );
  }
}
