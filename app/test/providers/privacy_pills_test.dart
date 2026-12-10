import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:islandia/engine/activity.dart';
import 'package:islandia/providers/camera_activity_activity.dart';
import 'package:islandia/providers/microphone_activity_activity.dart';
import 'package:islandia/providers/screen_capture_activity.dart';

void main() {
  final builders = {
    'microphone': (buildMicrophoneActivity, 'Microphone in use'),
    'camera': (buildCameraActivity, 'Camera in use'),
    'screen recording': (buildScreenCaptureActivity, 'Screen Recording'),
  };

  for (final entry in builders.entries) {
    final (build, label) = entry.value;
    group('${entry.key} pill', () {
      test('has no expanded view: the shell never opens it', () {
        final a = build();
        expect(a.expandable, isFalse);
        expect(a.priority, ActivityPriority.alert);
      });

      testWidgets('its text and icon sit in the middle of the pill', (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Center(
              child: SizedBox(
                key: const ValueKey('pill'),
                width: 600, // wide, because the test font is far wider than the real one
                height: 41,
                child: Builder(builder: (context) => build().collapsedBuilder(context, LifecycleState.collapsed)),
              ),
            ),
          ),
        );
        final pill = tester.getRect(find.byKey(const ValueKey('pill')));
        final text = tester.getRect(find.text(label));
        final icon = tester.getRect(find.byType(Icon));
        final content = icon.expandToInclude(text);
        expect(content.center.dx, closeTo(pill.center.dx, 1));
      });
    });
  }
}
