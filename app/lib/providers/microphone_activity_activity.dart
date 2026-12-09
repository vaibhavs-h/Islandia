import 'package:flutter/material.dart';

import '../engine/activity.dart';
import '../shell/motion_widgets.dart';

/// Real mic-in-use indicator (§04/§05, v1 tier) — persists for as long as
/// MicrophoneActivityProvider reports the mic active, unlike a transient
/// notification; a privacy-relevant indicator should stay up the whole time,
/// same as macOS's own orange dot.
Activity buildMicrophoneActivity() {
  return Activity(
    id: 'microphone-activity',
    priority: ActivityPriority.alert,
    collapsedBuilder: (context, state) => const _MicrophoneActiveContent(),
    expandedBuilder: (context, state) => const _MicrophoneActiveContent(expanded: true),
  );
}

class _MicrophoneActiveContent extends StatelessWidget {
  const _MicrophoneActiveContent({this.expanded = false});

  final bool expanded;

  @override
  Widget build(BuildContext context) {
    const iconWidget = Icon(Icons.mic, color: Color(0xFFFF9F0A), size: 18);
    const textWidget = Text('Microphone in use', style: TextStyle(color: Colors.white, fontSize: 15));
    // The stagger only applies to the expanded card; the collapsed pill is left exactly as it was.
    final icon = expanded ? const StagedIcon(child: iconWidget) : iconWidget;
    final text = expanded ? const StagedText(child: textWidget) : textWidget;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Semantics(
        label: 'Microphone in use.',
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
