import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:islandia/main.dart';

const _window = MethodChannel('islandia/window');
const _battery = EventChannel('islandia/battery/updates');
const _calls = EventChannel('islandia/call-activity/updates');

/// Drives the real shell through the call channel: what a call does to the pill,
/// the surface it takes, how long it keeps it, and what comes back.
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
      _calls,
      MockStreamHandler.inline(
        onListen: (arguments, events) {
          sink = events;
        },
        onCancel: (arguments) => sink = null,
      ),
    );
  }

  tearDown(() {
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_window, null);
    messenger.setMockStreamHandler(_battery, null);
    messenger.setMockStreamHandler(_calls, null);
    sink = null;
  });

  Future<void> boot(WidgetTester tester) async {
    mockChannels();
    await tester.pumpWidget(const IslandiaApp());
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
  }

  Future<void> send(
    WidgetTester tester,
    String state, {
    String id = 'c1',
    String? name,
    String app = 'FaceTime',
  }) async {
    sink!.success({'id': id, 'state': state, 'appName': app, 'title': ?name, 'video': false});
    await tester.pump();
    // The swap between two pills settles in under a second; the old one is
    // dropped on the frame after it finishes. Everything below counts from here.
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 200));
  }

  /// The dashboard's battery reading is on screen only when nothing covers it.
  bool dashboardShowing(WidgetTester tester) => find.text('100%').evaluate().isNotEmpty;

  testWidgets('an incoming call covers the dashboard and holds the surface for as long as it rings', (tester) async {
    await boot(tester);
    expect(dashboardShowing(tester), isTrue);

    await send(tester, 'incoming', name: 'Aarav Mehta');
    expect(find.text('Aarav Mehta'), findsOneWidget);
    expect(dashboardShowing(tester), isFalse);

    // A minute later it is still ringing, still on top.
    await tester.pump(const Duration(minutes: 1));
    expect(find.text('Aarav Mehta'), findsOneWidget);

    // The caller gives up: a beat to read it, then the dashboard is back.
    await send(tester, 'missed', name: 'Aarav Mehta');
    expect(find.text('Missed'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text('Aarav Mehta'), findsNothing);
    expect(dashboardShowing(tester), isTrue);
  });

  testWidgets('an expanded incoming call keeps its buttons: the island does not fold away while it rings', (
    tester,
  ) async {
    await boot(tester);
    await send(tester, 'incoming', name: 'Aarav Mehta');
    await tester.tap(find.text('Aarav Mehta'));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(find.text('Open'), findsOneWidget);

    await tester.pump(const Duration(seconds: 20));
    expect(find.text('Open'), findsOneWidget, reason: 'still expanded, still ringing');
  });

  testWidgets('joining a meeting shows for five seconds, then the dashboard returns', (tester) async {
    await boot(tester);
    await send(tester, 'inCall', name: 'Standup', app: 'Discord');
    expect(find.text('Standup'), findsOneWidget);
    expect(dashboardShowing(tester), isFalse);

    await tester.pump(const Duration(seconds: 3));
    expect(find.text('Standup'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1, milliseconds: 500));
    await tester.pumpAndSettle();
    expect(find.text('Standup'), findsNothing);
    expect(dashboardShowing(tester), isTrue);
  });

  testWidgets('expanding the pill starts the five seconds over; the island folding itself away does not', (
    tester,
  ) async {
    await boot(tester);
    await send(tester, 'waiting', name: 'Product Review', app: 'Google Meet');
    await tester.pump(const Duration(seconds: 2));

    // The user opens it (a change of view): five fresh seconds.
    await tester.tap(find.text('Product Review'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(seconds: 3));
    expect(find.textContaining('Waiting for host to admit you'), findsOneWidget, reason: '3.5 s since it opened');

    // Five seconds after opening, the island folds away on its own and the window
    // ends with it: it is not extended by a second five.
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text('Product Review'), findsNothing);
    expect(dashboardShowing(tester), isTrue);
  });

  testWidgets('the pointer resting on a brief call pill holds it', (tester) async {
    await boot(tester);
    await send(tester, 'outgoing', name: 'Rohan Sharma', app: 'Slack');
    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer(location: tester.getCenter(find.text('Rohan Sharma')));
    await tester.pump();

    await tester.pump(const Duration(seconds: 12));
    expect(find.text('Rohan Sharma'), findsOneWidget);

    await gesture.moveTo(const Offset(-1, -1));
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(find.text('Rohan Sharma'), findsNothing);
  });
}
