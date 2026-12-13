import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart' show Icons;
import 'package:flutter/widgets.dart' show Opacity, ValueKey;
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

  testWidgets('joining a meeting shows for five seconds, then the dashboard returns', (tester) async {
    await boot(tester);
    await send(tester, 'inCall', name: 'Standup', app: 'Discord');
    expect(find.text('Standup'), findsOneWidget);
    expect(dashboardShowing(tester), isFalse);

    await tester.pump(const Duration(seconds: 3));
    expect(find.text('Standup'), findsOneWidget);
    expect(find.byKey(const ValueKey('call-collapsed')), findsNothing, reason: 'the brief pill is still up');
    await tester.pump(const Duration(seconds: 1, milliseconds: 500));
    // The live dot never stops breathing, so this cannot wait for everything to settle.
    await tester.pump(const Duration(seconds: 1));
    // The brief pill is gone, but the call is still going: the dashboard keeps its row.
    expect(find.byKey(const ValueKey('call-collapsed')), findsOneWidget);
    expect(find.text('Standup'), findsOneWidget);
  });

  testWidgets('expanding the pill starts the five seconds over; the island folding itself away does not', (
    tester,
  ) async {
    await boot(tester);
    await send(tester, 'inCall', name: 'Product Review', app: 'Google Meet');
    await tester.pump(const Duration(seconds: 2));

    // The user opens it (a change of view): five fresh seconds.
    await tester.tap(find.text('Product Review'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(seconds: 3));
    expect(find.text('Open'), findsOneWidget, reason: '3.5 s since it opened');

    // Five seconds after opening, the island folds away on its own and the window
    // ends with it: it is not extended by a second five.
    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Open'), findsNothing, reason: 'the card has folded away');
    expect(find.byKey(const ValueKey('call-collapsed')), findsOneWidget);
  });

  testWidgets('the pointer resting on a brief call pill holds it', (tester) async {
    await boot(tester);
    await send(tester, 'inCall', name: 'Rohan Sharma', app: 'Slack');
    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer(location: tester.getCenter(find.text('Rohan Sharma')));
    await tester.pump();

    await tester.pump(const Duration(seconds: 12));
    expect(find.text('Rohan Sharma'), findsOneWidget);
    expect(find.byKey(const ValueKey('call-collapsed')), findsNothing, reason: 'still held');

    await gesture.moveTo(const Offset(-1, -1));
    await tester.pump(const Duration(seconds: 6));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byKey(const ValueKey('call-collapsed')), findsOneWidget, reason: 'let go: back on the dashboard');
  });

  testWidgets('leaving a call says it ended, then the dashboard is back without the call', (tester) async {
    await boot(tester);
    await send(tester, 'inCall', name: 'Standup', app: 'Discord');
    await tester.pump(const Duration(seconds: 6));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byKey(const ValueKey('call-collapsed')), findsOneWidget, reason: 'going on, on the dashboard');

    await send(tester, 'ended', name: 'Standup', app: 'Discord');
    expect(find.byIcon(Icons.phone), findsOneWidget, reason: 'the Call ended pill');
    expect(find.text('Standup'), findsOneWidget);
    expect(find.byKey(const ValueKey('call-collapsed')), findsNothing);

    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byIcon(Icons.phone), findsNothing);
    expect(find.byKey(const ValueKey('call-collapsed')), findsNothing);
    expect(dashboardShowing(tester), isTrue);
  });

  // ── Level-1 transitions between pieces ────────────────────────────────────────────────────────

  double visibleOf(Finder f) {
    var o = 1.0;
    for (final e in find.ancestor(of: f, matching: find.byType(Opacity)).evaluate()) {
      o *= (e.widget as Opacity).opacity;
    }
    return o;
  }

  /// Samples a finder every 20 ms for [ms]: (opacity, top y) while it is on screen, null while it is not.
  Future<List<(double, double)?>> trace(WidgetTester tester, Finder f, int ms) async {
    final out = <(double, double)?>[];
    for (var t = 0; t < ms; t += 20) {
      await tester.pump(const Duration(milliseconds: 20));
      out.add(f.evaluate().isEmpty ? null : (visibleOf(f), tester.getTopLeft(f.first).dy));
    }
    return out;
  }

  testWidgets('a call arriving is not solid at first, then settles', (tester) async {
    await boot(tester);
    sink!.success({'id': 'c1', 'state': 'inCall', 'appName': 'Discord', 'title': 'Standup', 'video': false});
    await tester.pump();
    final samples = await trace(tester, find.text('Standup'), 600);
    final first = samples.firstWhere((s) => s != null)!;
    expect(first.$1, lessThan(0.6), reason: 'it fades in, it does not pop');
    expect(samples.last!.$1, closeTo(1.0, 0.01));
    await tester.pump(const Duration(seconds: 7));
  });

  testWidgets('the dashboard row takes over from the joined pill with a plain fade: no drop, no lift', (tester) async {
    await boot(tester);
    await send(tester, 'inCall', name: 'Standup', app: 'Discord');
    await tester.pump(const Duration(seconds: 3));
    final row = find.byKey(const ValueKey('call-collapsed'));
    final samples = await trace(tester, row, 3000);
    final seen = samples.whereType<(double, double)>().toList();
    expect(seen, isNotEmpty);
    expect(seen.first.$1, lessThan(0.5), reason: 'it fades in');
    final y = seen.last.$2;
    expect(seen.every((s) => (s.$2 - y).abs() < 0.6), isTrue, reason: 'it does not move while it fades in');
  });

  testWidgets('the dashboard gives way to the ended pill with a plain fade', (tester) async {
    await boot(tester);
    await send(tester, 'inCall', name: 'Standup', app: 'Discord');
    await tester.pump(const Duration(seconds: 7));
    sink!.success({'id': 'c1', 'state': 'ended', 'appName': 'Discord', 'title': 'Standup', 'video': false});
    await tester.pump();
    final samples = await trace(tester, find.byIcon(Icons.phone), 800);
    final seen = samples.whereType<(double, double)>().toList();
    expect(seen, isNotEmpty);
    expect(seen.first.$1, lessThan(0.3), reason: 'it fades in, it does not pop');
    expect(seen.last.$1, closeTo(1.0, 0.01));
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('the ended pill leaves by lifting away, not by fading in place', (tester) async {
    await boot(tester);
    await send(tester, 'inCall', name: 'Standup', app: 'Discord');
    await tester.pump(const Duration(seconds: 7));
    await send(tester, 'ended', name: 'Standup', app: 'Discord');
    final settledY = tester.getTopLeft(find.byIcon(Icons.phone)).dy;
    final samples = await trace(tester, find.byIcon(Icons.phone), 3500);
    final lifted = samples.whereType<(double, double)>().map((s) => s.$2 - settledY).reduce((a, b) => a < b ? a : b);
    expect(lifted, lessThan(-3.0), reason: 'it rises into the notch as it leaves');
  });
}
