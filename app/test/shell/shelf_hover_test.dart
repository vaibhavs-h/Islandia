import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:islandia/main.dart';

const _window = MethodChannel('islandia/window');
const _battery = EventChannel('islandia/battery/updates');
const _shelf = EventChannel('islandia/shelf/updates');

/// The Shelf's hover rules in the real shell: a drop leaves it collapsed, the
/// next fresh hover opens it, and it folds back five seconds after the pointer
/// leaves.
void main() {
  MockStreamHandlerEventSink? sink;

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
      _shelf,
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
    messenger.setMockStreamHandler(_shelf, null);
    sink = null;
  });

  Future<void> boot(WidgetTester tester) async {
    mockChannels();
    await tester.pumpWidget(const IslandiaApp());
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
  }

  Future<void> drop(WidgetTester tester) async {
    sink!.success({
      'state': 'holding',
      'kind': 'file',
      'displayName': 'report.pdf',
      'kindDescription': 'PDF Document',
      'sizeBytes': 2048,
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

  // The type line is only in the expanded card.
  bool expanded(WidgetTester tester) => find.textContaining('PDF Document').evaluate().isNotEmpty;

  testWidgets('a drop leaves the Shelf collapsed even though the pointer is still on it', (tester) async {
    await boot(tester);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(-1, -1));

    await drop(tester);
    expect(find.text('report.pdf'), findsOneWidget);
    expect(expanded(tester), isFalse);

    // The pointer arrives where it dropped: that is the drop, not a hover.
    await mouse.moveTo(tester.getCenter(find.text('report.pdf')));
    await settleOpen(tester);
    expect(expanded(tester), isFalse);
  });

  testWidgets('the next fresh hover opens it, and it folds back five seconds after the pointer leaves', (tester) async {
    await boot(tester);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(-1, -1));

    await drop(tester);
    await mouse.moveTo(tester.getCenter(find.text('report.pdf')));
    await settleOpen(tester);
    expect(expanded(tester), isFalse);

    // Away, then back: a real hover.
    await mouse.moveTo(const Offset(-1, -1));
    await tester.pump(const Duration(milliseconds: 100));
    await mouse.moveTo(tester.getCenter(find.text('report.pdf')));
    await settleOpen(tester);
    expect(expanded(tester), isTrue);

    // Still hovering: it stays open however long that is.
    await tester.pump(const Duration(seconds: 12));
    expect(expanded(tester), isTrue);

    // Leaving starts the five seconds.
    await mouse.moveTo(const Offset(-1, -1));
    await tester.pump(const Duration(seconds: 3));
    expect(expanded(tester), isTrue);
    await tester.pump(const Duration(seconds: 2, milliseconds: 200));
    await tester.pumpAndSettle();
    expect(expanded(tester), isFalse);
    expect(find.text('report.pdf'), findsOneWidget);
  });

  testWidgets('a pointer that only passes through does not open the Shelf', (tester) async {
    await boot(tester);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(-1, -1));

    await drop(tester);
    // Away, then a brief pass over it: no dwell, no opening.
    await mouse.moveTo(tester.getCenter(find.text('report.pdf')));
    await tester.pump(const Duration(milliseconds: 100));
    await mouse.moveTo(const Offset(-1, -1));
    await tester.pump(const Duration(milliseconds: 100));
    await mouse.moveTo(tester.getCenter(find.text('report.pdf')));
    await tester.pump(const Duration(milliseconds: 40));
    await mouse.moveTo(const Offset(-1, -1));
    await settleOpen(tester);
    expect(expanded(tester), isFalse);
  });
}
