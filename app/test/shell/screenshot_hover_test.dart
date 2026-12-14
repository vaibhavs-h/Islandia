import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart' show CustomPaint;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:islandia/main.dart';

const _window = MethodChannel('islandia/window');
const _battery = EventChannel('islandia/battery/updates');
const _shot = EventChannel('islandia/screenshot/updates');
const _capture = EventChannel('islandia/screen-capture-activity/updates');

/// The screenshot pill in the real shell: pointing at it opens it, with no click.
void main() {
  MockStreamHandlerEventSink? sink;
  MockStreamHandlerEventSink? captureSink;

  void mockChannels() {
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_window, (call) async {
      if (call.method == 'notchGeometry') {
        return {
          'screenWidth': 1512.0,
          'screenHeight': 982.0,
          'safeAreaTop': 32.0,
          'menuBarHeight': 0.0,
          'backingScaleFactor': 2.0,
        };
      }
      return null;
    });
    messenger.setMockStreamHandler(
      _battery,
      MockStreamHandler.inline(
        onListen: (arguments, events) {
          events.success({'percentage': 1.0, 'isCharging': false, 'isCharged': true, 'isOnACPower': true});
        },
      ),
    );
    messenger.setMockStreamHandler(
      _capture,
      MockStreamHandler.inline(
        onListen: (arguments, events) {
          captureSink = events;
        },
      ),
    );
    messenger.setMockStreamHandler(
      _shot,
      MockStreamHandler.inline(
        onListen: (arguments, events) {
          sink = events;
        },
        onCancel: (arguments) {
          sink = null;
        },
      ),
    );
  }

  tearDown(() {
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_window, null);
    messenger.setMockStreamHandler(_battery, null);
    messenger.setMockStreamHandler(_shot, null);
    messenger.setMockStreamHandler(_capture, null);
    sink = null;
    captureSink = null;
  });

  Future<void> boot(WidgetTester tester) async {
    mockChannels();
    await tester.pumpWidget(const IslandiaApp());
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
  }

  Future<void> arrive(WidgetTester tester) async {
    sink!.success({
      'state': 'shown',
      'name': 'Screenshot 2026-12-14 at 10.25.42',
      'width': 3024,
      'height': 1964,
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 200));
  }

  Future<void> settleOpen(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  // The hint line is only in the expanded card.
  bool expanded(WidgetTester tester) => find.text('Drag it into any app').evaluate().isNotEmpty;

  testWidgets('a screenshot arrives collapsed, and pointing at it opens it', (tester) async {
    await boot(tester);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(-1, -1));

    await arrive(tester);
    expect(find.text('Screenshot 10.25.42'), findsOneWidget);
    expect(expanded(tester), isFalse);

    await mouse.moveTo(tester.getCenter(find.text('Screenshot 10.25.42')));
    await settleOpen(tester);
    expect(expanded(tester), isTrue);
    expect(find.text('Show in Finder'), findsOneWidget);

    // Let its 30 seconds run out so no timer outlives the test.
    await mouse.moveTo(const Offset(-1, -1));
    await tester.pump(const Duration(seconds: 40));
  });

  testWidgets('it folds back after the pointer leaves', (tester) async {
    await boot(tester);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(-1, -1));

    await arrive(tester);
    await mouse.moveTo(tester.getCenter(find.text('Screenshot 10.25.42')));
    await settleOpen(tester);
    expect(expanded(tester), isTrue);

    await mouse.moveTo(const Offset(-1, -1));
    await tester.pump(const Duration(seconds: 6));
    await settleOpen(tester);
    expect(expanded(tester), isFalse);

    await tester.pump(const Duration(seconds: 40));
  });

  testWidgets('a pointer that only passes through does not open it; resting on it does (after about 110 ms)', (tester) async {
    await boot(tester);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(-1, -1));
    await arrive(tester);

    final on = tester.getCenter(find.text('Screenshot 10.25.42'));
    await mouse.moveTo(on);
    await tester.pump(const Duration(milliseconds: 50));
    await mouse.moveTo(const Offset(-1, -1));
    await settleOpen(tester);
    expect(expanded(tester), isFalse, reason: 'it left before the dwell was up');

    await mouse.moveTo(on);
    await tester.pump(const Duration(milliseconds: 60));
    expect(expanded(tester), isFalse, reason: 'not yet');
    await settleOpen(tester);
    expect(expanded(tester), isTrue);

    await mouse.moveTo(const Offset(-1, -1));
    await tester.pump(const Duration(seconds: 40));
  });

  testWidgets('it folds back about two seconds after the pointer leaves, not five', (tester) async {
    await boot(tester);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(-1, -1));
    await arrive(tester);
    await mouse.moveTo(tester.getCenter(find.text('Screenshot 10.25.42')));
    await settleOpen(tester);
    expect(expanded(tester), isTrue);

    await mouse.moveTo(const Offset(-1, -1));
    await tester.pump(const Duration(milliseconds: 1500));
    expect(expanded(tester), isTrue, reason: 'still inside the two seconds');
    await tester.pump(const Duration(milliseconds: 1000));
    await settleOpen(tester);
    expect(expanded(tester), isFalse);

    await tester.pump(const Duration(seconds: 40));
  });

  testWidgets('when the screenshot is cleared (for example after Show in Finder) the pill goes and the island folds', (tester) async {
    await boot(tester);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(-1, -1));
    await arrive(tester);
    await mouse.moveTo(tester.getCenter(find.text('Screenshot 10.25.42')));
    await settleOpen(tester);
    expect(expanded(tester), isTrue);

    sink!.success({'state': 'none'});
    await tester.pump();
    await settleOpen(tester);
    expect(find.text('Drag it into any app'), findsNothing);
    expect(find.text('Screenshot 10.25.42'), findsNothing);

    await mouse.moveTo(const Offset(-1, -1));
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('a successful drag-out plays a check, then the pill goes', (tester) async {
    await boot(tester);
    await arrive(tester);
    sink!.success({'state': 'none', 'reason': 'draggedOut'});
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.byWidgetPredicate((w) => w is CustomPaint && w.painter.runtimeType.toString() == '_CheckPainter'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byWidgetPredicate((w) => w is CustomPaint && w.painter.runtimeType.toString() == '_CheckPainter'), findsNothing);
    expect(find.text('Screenshot 10.25.42'), findsNothing);
  });

  testWidgets('dropping it back plays the bin closing, then the pill goes', (tester) async {
    await boot(tester);
    await arrive(tester);
    sink!.success({'state': 'none', 'reason': 'deleted'});
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Release to delete'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Release to delete'), findsNothing);
  });

  testWidgets('when its time runs out the pill lifts away and what was under it is back', (tester) async {
    await boot(tester);
    await arrive(tester);
    expect(find.text('Screenshot 10.25.42'), findsOneWidget);
    await tester.pump(const Duration(seconds: 31));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Screenshot 10.25.42'), findsNothing);
  });

  testWidgets('the countdown keeps running while the pointer is on the pill: it does not hold or start over', (tester) async {
    await boot(tester);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(-1, -1));
    await arrive(tester);
    await mouse.moveTo(tester.getCenter(find.text('Screenshot 10.25.42')));
    await settleOpen(tester);
    expect(expanded(tester), isTrue);

    // Resting on it for the whole 30 seconds, it still goes when its time is up.
    await tester.pump(const Duration(seconds: 31));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Screenshot 10.25.42'), findsNothing);
    await mouse.moveTo(const Offset(-1, -1));
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('the banner stays until the screenshot pill takes over, then the pill ends and the dashboard is back (no banner)', (tester) async {
    await boot(tester);
    captureSink!.success(true);
    await tester.pump(const Duration(milliseconds: 30));
    captureSink!.success(false);
    await tester.pump(const Duration(seconds: 7));
    tester.takeException(); // the test font is wider than the banner's text
    expect(find.text('Screen Recording'), findsOneWidget, reason: 'still the banner: past the usual 5 seconds');

    await arrive(tester);
    expect(find.text('Screenshot 10.25.42'), findsOneWidget);
    expect(find.text('Screen Recording'), findsNothing);

    await tester.pump(const Duration(seconds: 31));
    await tester.pump(const Duration(milliseconds: 600));
    tester.takeException();
    expect(find.text('Screenshot 10.25.42'), findsNothing);
    expect(find.text('Screen Recording'), findsNothing, reason: 'the banner does not come back');
    await tester.pump(const Duration(seconds: 5));
  });
}
