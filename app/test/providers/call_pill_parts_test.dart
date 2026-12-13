import 'dart:convert';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:islandia/providers/call_pill_parts.dart';
import 'package:islandia/providers/call_pill_tokens.dart';
import 'package:islandia/providers/call_provider.dart';

Future<void> _pump(WidgetTester tester, Widget child, {bool reduceMotion = false}) => tester.pumpWidget(
  MaterialApp(
    home: MediaQuery(
      data: MediaQueryData(disableAnimations: reduceMotion),
      child: Material(
        color: Colors.black,
        child: Align(alignment: Alignment.topLeft, child: child),
      ),
    ),
  ),
);

/// Tears the tree down so every timer and loop is disposed.
Future<void> _unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(milliseconds: 300));
}

const _style = TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w600);

CallEvent _event({String app = 'Google Meet', String? appId, Uint8List? icon, bool video = false}) => CallEvent(
  id: 'a',
  state: CallState.inCall,
  appName: app,
  appId: appId,
  icon: icon,
  isVideo: video,
  connectedAt: DateTime(2026),
);

void main() {
  group('RollingDuration', () {
    testWidgets('a fixed length is a still mm:ss, and h:mm:ss past an hour', (tester) async {
      await _pump(tester, const RollingDuration(fixed: Duration(minutes: 5, seconds: 12), style: _style));
      expect(find.text('05:12'), findsOneWidget);
      await _pump(tester, const RollingDuration(fixed: Duration(hours: 1, minutes: 9, seconds: 38), style: _style));
      expect(find.text('1:09:38'), findsOneWidget);
      await _pump(tester, const RollingDuration(fixed: Duration(minutes: 72, seconds: 5), style: _style));
      expect(find.text('1:12:05'), findsOneWidget);
      await _unmount(tester);
    });

    testWidgets('a fixed length never ticks and runs nothing', (tester) async {
      await _pump(tester, const RollingDuration(fixed: Duration(minutes: 5, seconds: 12), style: _style));
      await tester.pump(const Duration(seconds: 5));
      expect(find.text('05:12'), findsOneWidget);
      expect(tester.hasRunningAnimations, isFalse);
      await _unmount(tester);
    });

    testWidgets('it counts up every second from the time the call connected', (tester) async {
      var now = DateTime(2026, 1, 1, 12, 0, 0);
      final since = DateTime(2026, 1, 1, 11, 58, 45);
      await _pump(tester, RollingDuration(since: since, now: () => now, style: _style));
      expect(find.text('01:15'), findsOneWidget);

      now = now.add(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('01:16'), findsOneWidget);

      now = now.add(const Duration(seconds: 3));
      await tester.pump(const Duration(seconds: 3));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('01:19'), findsOneWidget);
      await _unmount(tester);
    });

    testWidgets('only the digit that changes rolls; the rest hold still', (tester) async {
      var now = DateTime(2026, 1, 1, 12, 0, 0);
      final since = DateTime(2026, 1, 1, 11, 58, 45);
      await _pump(tester, RollingDuration(since: since, now: () => now, style: _style));
      now = now.add(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(milliseconds: 60));
      // Mid-roll: the old and the new last digit are both on screen; the others are single and unchanged.
      expect(find.text('5'), findsWidgets, reason: 'the outgoing digit lifts away');
      expect(find.text('6'), findsOneWidget, reason: 'the incoming digit rises in');
      expect(find.text('0'), findsOneWidget);
      expect(find.text('1'), findsNWidgets(2), reason: 'the two 1s of "01:1x" are untouched');
      expect(find.text(':'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('01:16'), findsOneWidget);
      await _unmount(tester);
    });

    testWidgets('rolling never changes its width, so nothing around it moves', (tester) async {
      var now = DateTime(2026, 1, 1, 12, 0, 0);
      final since = DateTime(2026, 1, 1, 11, 58, 49);
      await _pump(tester, RollingDuration(since: since, now: () => now, style: _style));
      final before = tester.getSize(find.byType(RollingDuration)).width;
      for (var i = 0; i < 4; i++) {
        now = now.add(const Duration(seconds: 1));
        await tester.pump(const Duration(seconds: 1));
        await tester.pump(const Duration(milliseconds: 80));
        expect(tester.getSize(find.byType(RollingDuration)).width, before, reason: 'mid-roll $i');
        await tester.pump(const Duration(milliseconds: 300));
        expect(tester.getSize(find.byType(RollingDuration)).width, before, reason: 'settled $i');
      }
      await _unmount(tester);
    });

    testWidgets('crossing an hour just shows the longer text', (tester) async {
      var now = DateTime(2026, 1, 1, 12, 0, 0);
      final since = DateTime(2026, 1, 1, 11, 0, 1);
      await _pump(tester, RollingDuration(since: since, now: () => now, style: _style));
      expect(find.text('59:59'), findsOneWidget);
      now = now.add(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('1:00:00'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });

    testWidgets('with reduce motion on, a changed digit simply swaps', (tester) async {
      var now = DateTime(2026, 1, 1, 12, 0, 0);
      final since = DateTime(2026, 1, 1, 11, 58, 45);
      await _pump(tester, RollingDuration(since: since, now: () => now, style: _style), reduceMotion: true);
      now = now.add(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('01:16'), findsOneWidget, reason: 'no roll in between');
      expect(tester.hasRunningAnimations, isFalse);
      await _unmount(tester);
    });

    testWidgets('it stops its timer when it is removed', (tester) async {
      await _pump(tester, RollingDuration(since: DateTime(2026), style: _style));
      await _unmount(tester);
      await tester.pump(const Duration(seconds: 3));
      expect(tester.takeException(), isNull);
    });
  });

  group('LiveDot', () {
    testWidgets('it breathes: opacity and scale move over the loop', (tester) async {
      await _pump(tester, const LiveDot(size: 8));
      double opacity() => tester
          .widget<FadeTransition>(find.descendant(of: find.byType(LiveDot), matching: find.byType(FadeTransition)))
          .opacity
          .value;
      final a = opacity();
      await tester.pump(const Duration(milliseconds: 1200));
      final b = opacity();
      expect(a, isNot(closeTo(b, 0.05)));
      expect(a, inInclusiveRange(0.45, 1.0));
      expect(b, inInclusiveRange(0.45, 1.0));
      expect(tester.hasRunningAnimations, isTrue);
      expect(tester.getSize(find.byType(LiveDot)), const Size(8, 8));
      await _unmount(tester);
    });

    testWidgets('under reduce motion it stands perfectly still', (tester) async {
      await _pump(tester, const LiveDot(size: 8), reduceMotion: true);
      await tester.pump(const Duration(milliseconds: 1200));
      expect(tester.hasRunningAnimations, isFalse);
      expect(find.descendant(of: find.byType(LiveDot), matching: find.byType(FadeTransition)), findsNothing);
      expect(find.descendant(of: find.byType(LiveDot), matching: find.byType(Transform)), findsNothing);
      await _unmount(tester);
    });
  });

  group('OpenCapsule', () {
    testWidgets('a tap calls it, and a screen reader hears the label', (tester) async {
      final handle = tester.ensureSemantics();
      var taps = 0;
      await _pump(tester, OpenCapsule(label: 'Open Google Meet', onTap: () => taps++));
      expect(find.text('Open'), findsOneWidget);
      expect(find.byIcon(Icons.north_east_rounded), findsOneWidget);
      expect(find.bySemanticsLabel('Open Google Meet'), findsOneWidget);
      await tester.tap(find.text('Open'));
      expect(taps, 1);
      handle.dispose();
      await _unmount(tester);
    });

    testWidgets('the sheet draws one capsule everywhere: regular and compact are the same height', (tester) async {
      await _pump(tester, OpenCapsule(label: 'Open', onTap: () {}));
      expect(tester.getSize(find.byType(AnimatedContainer)).height, CallPillTokens.openHeight);
      await _pump(tester, OpenCapsule(label: 'Open', compact: true, onTap: () {}));
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.getSize(find.byType(AnimatedContainer)).height, CallPillTokens.openHeight);
      await _unmount(tester);
    });

    testWidgets('hovering lightens it and nudges the arrow up and to the right', (tester) async {
      await _pump(tester, OpenCapsule(label: 'Open', onTap: () {}));
      Color fill() =>
          ((tester.widget<AnimatedContainer>(find.byType(AnimatedContainer)).decoration!) as BoxDecoration).color!;
      expect(fill(), const Color(0xFF242428));
      final before = tester.getTopLeft(find.byIcon(Icons.north_east_rounded));

      final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await gesture.addPointer(location: tester.getCenter(find.text('Open')));
      await gesture.moveTo(tester.getCenter(find.text('Open')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(fill(), const Color(0xFF323238));
      final after = tester.getTopLeft(find.byIcon(Icons.north_east_rounded));
      expect(after.dx - before.dx, closeTo(1.5, 0.2));
      expect(after.dy - before.dy, closeTo(-1.5, 0.2));
      await gesture.removePointer();
      await _unmount(tester);
    });

    testWidgets('pressing dips it to 96%, and reduce motion keeps only the colour', (tester) async {
      await _pump(tester, OpenCapsule(label: 'Open', onTap: () {}));
      final gesture = await tester.startGesture(tester.getCenter(find.text('Open')));
      await tester.pump(const Duration(milliseconds: 120));
      expect(tester.widget<AnimatedScale>(find.byType(AnimatedScale)).scale, 0.96);
      await gesture.up();
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.widget<AnimatedScale>(find.byType(AnimatedScale)).scale, 1.0);

      await _pump(tester, OpenCapsule(label: 'Open', onTap: () {}), reduceMotion: true);
      final calm = await tester.startGesture(tester.getCenter(find.text('Open')));
      await tester.pump(const Duration(milliseconds: 120));
      expect(tester.widget<AnimatedScale>(find.byType(AnimatedScale)).scale, 1.0);
      final fill =
          ((tester.widget<AnimatedContainer>(find.byType(AnimatedContainer)).decoration!) as BoxDecoration).color;
      expect(fill, const Color(0xFF1E1E22), reason: 'the colour still answers');
      await calm.up();
      await _unmount(tester);
    });
  });

  group('CallMarkSquircle', () {
    ShapeDecoration fillOf(WidgetTester tester) {
      final boxes = tester.widgetList<DecoratedBox>(
        find.descendant(of: find.byType(CallMarkSquircle), matching: find.byType(DecoratedBox)),
      );
      return boxes.map((b) => b.decoration).whereType<ShapeDecoration>().firstWhere((d) => d.color != null);
    }

    testWidgets('it is the size it is asked for, with a squircle of radius size × 0.28', (tester) async {
      await _pump(tester, CallMarkSquircle(event: _event(), size: 36));
      expect(tester.getSize(find.byType(CallMarkSquircle)), const Size(36, 36));
      final shape = fillOf(tester).shape as RoundedSuperellipseBorder;
      expect(shape.borderRadius, BorderRadius.circular(36 * 0.28));
      await _unmount(tester);
    });

    testWidgets('Google Meet, Slack and Teams sit on a light tile so their colours do not sink', (tester) async {
      for (final app in ['Google Meet', 'Slack', 'Microsoft Teams']) {
        await _pump(tester, CallMarkSquircle(event: _event(app: app), size: 28));
        expect(fillOf(tester).color, CallPillTokens.brandLightTile, reason: app);
      }
      await _pump(tester, CallMarkSquircle(event: _event(app: 'Discord'), size: 28));
      expect(fillOf(tester).color, const Color(0xFF5865F2));
      await _unmount(tester);
    });

    testWidgets('a native app shows its own icon as its mark, and a web call keeps the service tile', (tester) async {
      final png = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
      );
      // Discord on the Mac: its real icon, not a drawn tile.
      await _pump(
        tester,
        CallMarkSquircle(
          event: _event(app: 'Discord', appId: 'com.hnc.Discord', icon: png),
          size: 36,
        ),
      );
      await tester.pump();
      expect(find.byType(Image), findsOneWidget);
      expect(tester.getSize(find.byType(Image)), const Size(36, 36));
      expect(find.byIcon(Icons.headset_mic_rounded), findsNothing);

      // Google Meet in Brave: the icon is the browser's, so the Meet tile is used instead.
      await _pump(
        tester,
        CallMarkSquircle(
          event: _event(app: 'Google Meet', appId: 'com.brave.Browser', icon: png),
          size: 36,
        ),
      );
      expect(find.byType(Image), findsNothing);
      expect(fillOf(tester).color, CallPillTokens.brandLightTile);

      // A web service with no tile of its own never borrows the browser's icon: a phone.
      await _pump(
        tester,
        CallMarkSquircle(
          event: _event(app: 'Whereby', appId: 'com.google.Chrome', icon: png),
          size: 36,
        ),
      );
      expect(find.byType(Image), findsNothing);
      expect(find.byIcon(Icons.phone), findsOneWidget);

      await _pump(tester, CallMarkSquircle(event: _event(app: ''), size: 28));
      expect(fillOf(tester).color, CallPillTokens.markUnknownBg);
      expect(find.byIcon(Icons.phone), findsOneWidget);
      await _pump(tester, CallMarkSquircle(event: _event(app: '', video: true), size: 28));
      expect(find.byIcon(Icons.videocam_rounded), findsOneWidget);
      await _unmount(tester);
    });

    testWidgets('dim is 72%', (tester) async {
      await _pump(tester, CallMarkSquircle(event: _event(), size: 36, dim: true));
      expect(
        tester
            .widget<Opacity>(find.descendant(of: find.byType(CallMarkSquircle), matching: find.byType(Opacity)))
            .opacity,
        closeTo(0.72, 0.001),
      );
      await _pump(tester, CallMarkSquircle(event: _event(), size: 36));
      expect(find.descendant(of: find.byType(CallMarkSquircle), matching: find.byType(Opacity)), findsNothing);
      await _unmount(tester);
    });

    testWidgets('CallAppMark still draws the same mark', (tester) async {
      await _pump(tester, CallAppMark(event: _event(), size: 22));
      expect(find.byType(CallMarkSquircle), findsOneWidget);
      expect(tester.getSize(find.byType(CallMarkSquircle)), const Size(22, 22));
      await _unmount(tester);
    });
  });
}
