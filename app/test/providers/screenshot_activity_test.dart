

import 'package:fake_async/fake_async.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:islandia/engine/activity.dart';
import 'package:islandia/engine/activity_stack.dart';
import 'package:islandia/providers/screenshot_activity.dart';
import 'package:islandia/providers/screenshot_provider.dart';
import 'package:islandia/providers/shelf_activity.dart';
import 'package:islandia/providers/shelf_provider.dart';

ScreenshotSnapshot _shot({bool dragging = false, bool pendingDelete = false}) => ScreenshotSnapshot.shown(
  name: 'Screenshot 2026-12-14 at 10.25.42',
  width: 3024,
  height: 1964,
  isDragging: dragging,
  pendingDelete: pendingDelete,
);

Future<void> _pump(WidgetTester tester, Activity activity, {bool expanded = false}) {
  return tester.pumpWidget(
    MaterialApp(
      home: Material(
        child: Builder(
          builder: (context) => expanded
              ? activity.expandedBuilder(context, LifecycleState.expanded)
              : activity.collapsedBuilder(context, LifecycleState.collapsed),
        ),
      ),
    ),
  );
}

void main() {
  group('the snapshot', () {
    test('shortens macOS\'s long file name to the time', () {
      expect(_shot().shortName, 'Screenshot 10.25.42');
      expect(_shot().dimensions, '3024 × 1964');
    });

    test('keeps a name that is not macOS\'s own as it is', () {
      const snapshot = ScreenshotSnapshot.shown(name: 'my-bug', width: 1, height: 1);
      expect(snapshot.shortName, 'my-bug');
    });
  });

  group('the activity', () {
    test('sits above the Shelf and the alerts, below a call and a ringing alarm', () {
      final order = ActivityPriority.values;
      expect(order.indexOf(ActivityPriority.screenshot), greaterThan(order.indexOf(ActivityPriority.shelfActive)));
      expect(order.indexOf(ActivityPriority.screenshot), lessThan(order.indexOf(ActivityPriority.alert)));
      expect(order.indexOf(ActivityPriority.screenshot), lessThan(order.indexOf(ActivityPriority.shelf)));
    });

    test('has the time it was given, and none while it is being dragged', () {
      expect(buildScreenshotActivity(_shot(), window: ScreenshotTiming.standalone).autoDismissAfter, const Duration(seconds: 30));
      expect(buildScreenshotActivity(_shot(), window: ScreenshotTiming.overShelf).autoDismissAfter, const Duration(seconds: 5));
      expect(buildScreenshotActivity(_shot(dragging: true), window: ScreenshotTiming.standalone).autoDismissAfter, isNull);
      expect(buildScreenshotActivity(_shot(pendingDelete: true), window: ScreenshotTiming.standalone).autoDismissAfter, isNull);
    });

    testWidgets('collapsed: the thumbnail and the name', (tester) async {
      await _pump(tester, buildScreenshotActivity(_shot(), window: ScreenshotTiming.standalone));
      expect(find.text('Screenshot 10.25.42'), findsOneWidget);
    });

    testWidgets('expanded: the name, the size and the hint', (tester) async {
      await _pump(tester, buildScreenshotActivity(_shot(), window: ScreenshotTiming.standalone), expanded: true);
      expect(find.text('Screenshot 10.25.42'), findsOneWidget);
      expect(find.textContaining('3024 × 1964'), findsOneWidget);
      expect(find.text('Drag it into any app'), findsOneWidget);
    });

    testWidgets('expanded: Show in Finder asks the native side to reveal the screenshot', (tester) async {
      final calls = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('islandia/screenshot/control'),
        (call) async {
          calls.add(call.method);
          return null;
        },
      );
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
          const MethodChannel('islandia/screenshot/control'),
          null,
        ),
      );
      await _pump(tester, buildScreenshotActivity(_shot(), window: ScreenshotTiming.standalone), expanded: true);
      await tester.tap(find.text('Show in Finder'));
      await tester.pump();
      expect(calls, ['reveal']);
    });

    testWidgets('while dragging the pill recedes and the size line says Dragging', (tester) async {
      await _pump(tester, buildScreenshotActivity(_shot(dragging: true), window: ScreenshotTiming.standalone), expanded: true);
      await tester.pumpAndSettle();
      expect(find.text('Dragging…'), findsOneWidget);
      final dim = tester.widgetList<AnimatedOpacity>(find.byType(AnimatedOpacity)).any((o) => o.opacity == 0.42);
      expect(dim, isTrue);
    });

    testWidgets('Show in Finder confirms with a check for a moment', (tester) async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('islandia/screenshot/control'),
        (call) async => null,
      );
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
          const MethodChannel('islandia/screenshot/control'),
          null,
        ),
      );
      await _pump(tester, buildScreenshotActivity(_shot(), window: ScreenshotTiming.standalone), expanded: true);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Show in Finder'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byIcon(Icons.check_rounded), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.folder_open_rounded), findsOneWidget);
    });

    testWidgets('the button shows the real Finder icon when macOS gives it, the folder glyph otherwise', (tester) async {
      // 1x1 transparent PNG.
      final png = Uint8List.fromList(const [
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
        0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, 0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
        0x89, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0xF8, 0xFF, 0xFF, 0x3F,
        0x00, 0x05, 0xFE, 0x02, 0xFE, 0xA7, 0x35, 0x81, 0x84, 0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E,
        0x44, 0xAE, 0x42, 0x60, 0x82,
      ]);
      resetFinderIconCache();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('islandia/screenshot/control'),
        (call) async => call.method == 'finderIcon' ? png : null,
      );
      addTearDown(resetFinderIconCache);
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
          const MethodChannel('islandia/screenshot/control'),
          null,
        ),
      );
      await _pump(tester, buildScreenshotActivity(_shot(), window: ScreenshotTiming.standalone), expanded: true);
      // The icon arrives over the platform channel, which needs the real event loop.
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('finder')), findsOneWidget);
      expect(find.byIcon(Icons.folder_open_rounded), findsNothing);
    });

    testWidgets('collapsed has no Show in Finder (there is no room), only the card does', (tester) async {
      await _pump(tester, buildScreenshotActivity(_shot(), window: ScreenshotTiming.standalone));
      expect(find.text('Show in Finder'), findsNothing);
    });

    testWidgets('back over the island it says release to delete, in both views', (tester) async {
      final activity = buildScreenshotActivity(_shot(pendingDelete: true), window: ScreenshotTiming.standalone);
      await _pump(tester, activity);
      await tester.pumpAndSettle();
      expect(find.text('Release to delete'), findsOneWidget);
      await _pump(tester, activity, expanded: true);
      await tester.pumpAndSettle();
      expect(find.text('Release to delete'), findsOneWidget);
    });

    testWidgets('a thumbnail that arrived is drawn', (tester) async {
      final png = Uint8List.fromList(const [
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52, //
        0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, 0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
        0x89, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0xF8, 0xFF, 0xFF, 0x3F,
        0x00, 0x05, 0xFE, 0x02, 0xFE, 0xA7, 0x35, 0x81, 0x84, 0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E,
        0x44, 0xAE, 0x42, 0x60, 0x82,
      ]);
      final snapshot = ScreenshotSnapshot.shown(name: 'x', width: 1, height: 1, thumbnailPng: png);
      await _pump(tester, buildScreenshotActivity(snapshot, window: ScreenshotTiming.standalone));
      expect(find.byType(Image), findsOneWidget);
    });
  });

  group('the morph between the two views', () {
    Future<void> pumpAt(WidgetTester tester, double t, {ScreenshotSnapshot? snapshot}) {
      final activity = buildScreenshotActivity(snapshot ?? _shot(), window: ScreenshotTiming.standalone);
      return tester.pumpWidget(
        MaterialApp(
          home: Material(child: Builder(builder: (context) => activity.morphBuilder!(context, t))),
        ),
      );
    }

    Size thumb(WidgetTester tester) =>
        tester.getSize(find.byWidgetPredicate((w) => w.runtimeType.toString() == '_MorphThumb'));

    double nameSize(WidgetTester tester) => tester.widget<Text>(find.text('Screenshot 10.25.42')).style!.fontSize!;

    testWidgets('the thumbnail grows from the 24 pt circle to the 120 x 80 matte, and the name from 12.5 to 14', (tester) async {
      await pumpAt(tester, 0);
      await tester.pumpAndSettle();
      expect(thumb(tester), const Size(24, 24));
      expect(nameSize(tester), 12.5);
      await pumpAt(tester, 0.5);
      expect(thumb(tester).width, inExclusiveRange(24, 120));
      expect(thumb(tester).height, inExclusiveRange(24, 80));
      expect(nameSize(tester), inExclusiveRange(12.5, 14));
      await pumpAt(tester, 1);
      expect(thumb(tester), const Size(120, 80));
      expect(nameSize(tester), 14);
    });

    testWidgets('the size, the hint and the button only come in as it opens', (tester) async {
      await pumpAt(tester, 0);
      await tester.pumpAndSettle();
      expect(find.text('Drag it into any app'), findsNothing);
      expect(find.text('Show in Finder'), findsNothing);
      await pumpAt(tester, 1);
      await tester.pumpAndSettle();
      expect(find.text('Drag it into any app'), findsOneWidget);
      expect(find.text('Show in Finder'), findsOneWidget);
    });
  });

  group('closing beats', () {
    Future<void> pumpExpanded(WidgetTester tester, ScreenshotSnapshot snapshot) =>
        _pump(tester, buildScreenshotActivity(snapshot, window: ScreenshotTiming.standalone), expanded: true);

    CustomPaint? checkPaint(WidgetTester tester) => tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .where((c) => c.painter.runtimeType.toString() == '_CheckPainter')
        .firstOrNull;

    test('each is a short timed pill of its own', () {
      final shot = _shot();
      expect(
        buildScreenshotActivity(shot.leaving(ScreenshotExit.draggedOut), window: ScreenshotTiming.standalone).autoDismissAfter,
        ScreenshotTiming.draggedOutBeat,
      );
      expect(
        buildScreenshotActivity(shot.leaving(ScreenshotExit.deleted), window: ScreenshotTiming.standalone).autoDismissAfter,
        ScreenshotTiming.deletedBeat,
      );
    });

    testWidgets('after a drag-out the face clears and a green check pops in, holds, and lifts away', (tester) async {
      await pumpExpanded(tester, _shot().leaving(ScreenshotExit.draggedOut));
      await tester.pump(const Duration(milliseconds: 250));
      expect(checkPaint(tester), isNotNull);
      final face = tester.widgetList<Opacity>(find.byType(Opacity)).any((o) => o.opacity == 0);
      expect(face, isTrue, reason: 'the screenshot itself is gone from view');
      await tester.pump(const Duration(milliseconds: 400));
      final checkOpacity = tester.widget<Opacity>(find.ancestor(of: find.byWidgetPredicate((w) => w is CustomPaint && w.painter.runtimeType.toString() == '_CheckPainter'), matching: find.byType(Opacity)).first);
      expect(checkOpacity.opacity, 0, reason: 'the check has lifted away by the end of the beat');
    });

    testWidgets('after a delete the crimson card is up, the lid shuts, and it contracts away', (tester) async {
      await pumpExpanded(tester, _shot(pendingDelete: true));
      await tester.pumpAndSettle();
      expect(find.text('Release to delete'), findsOneWidget);
      await pumpExpanded(tester, _shot().leaving(ScreenshotExit.deleted));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Release to delete'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 300));
      final cardOpacity = tester.widgetList<AnimatedOpacity>(find.byType(AnimatedOpacity)).map((o) => o.opacity);
      expect(cardOpacity, contains(0.0));
    });
  });

  group('a second screenshot', () {
    testWidgets('slides the old one away while the new one arrives', (tester) async {
      Future<void> show(String name) => _pump(
        tester,
        buildScreenshotActivity(
          ScreenshotSnapshot.shown(name: name, width: 100, height: 100),
          window: ScreenshotTiming.standalone,
        ),
      );
      await show('Screenshot 2026-12-14 at 10.00.00');
      await tester.pumpAndSettle();
      await show('Screenshot 2026-12-14 at 10.00.05');
      await tester.pump(const Duration(milliseconds: 60));
      expect(find.text('Screenshot 10.00.00'), findsOneWidget, reason: 'the old one is still leaving');
      expect(find.text('Screenshot 10.00.05'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(find.text('Screenshot 10.00.00'), findsNothing);
      expect(find.text('Screenshot 10.00.05'), findsOneWidget);
    });
  });

  group('on the stack', () {
    Activity shelf() => buildShelfActivity(
      const ShelfSnapshot.holding(kind: ShelfItemKind.file, displayName: 'report.pdf'),
      onExitAnimationComplete: () {},
    );

    test('over a Shelf it shows for 5 seconds, then the Shelf is back', () {
      fakeAsync((async) {
        final stack = ActivityStack(now: async.getClock(DateTime(2026)).now)..register(shelf());
        stack.register(buildScreenshotActivity(_shot(), window: ScreenshotTiming.overShelf));
        expect(stack.top!.id, screenshotActivityId);
        async.elapse(const Duration(seconds: 4));
        expect(stack.top!.id, screenshotActivityId);
        async.elapse(const Duration(seconds: 1, milliseconds: 10));
        expect(stack.top!.id, 'shelf');
      });
    });

    test('otherwise it holds for 30 seconds, then what was under it is back', () {
      fakeAsync((async) {
        final stack = ActivityStack(now: async.getClock(DateTime(2026)).now)
          ..register(Activity(
            id: 'dashboard',
            priority: ActivityPriority.dashboard,
            collapsedBuilder: (context, state) => const SizedBox.shrink(),
            expandedBuilder: (context, state) => const SizedBox.shrink(),
          ));
        stack.register(buildScreenshotActivity(_shot(), window: ScreenshotTiming.standalone));
        async.elapse(const Duration(seconds: 29));
        expect(stack.top!.id, screenshotActivityId);
        async.elapse(const Duration(seconds: 1, milliseconds: 10));
        expect(stack.top!.id, 'dashboard');
      });
    });

    test('a drag in flight keeps it up past its time, and the time starts over afterwards', () {
      fakeAsync((async) {
        final stack = ActivityStack(now: async.getClock(DateTime(2026)).now)
          ..register(buildScreenshotActivity(_shot(), window: ScreenshotTiming.overShelf));
        async.elapse(const Duration(seconds: 4));
        stack.register(buildScreenshotActivity(_shot(dragging: true), window: ScreenshotTiming.overShelf));
        async.elapse(const Duration(seconds: 60));
        expect(stack.top?.id, screenshotActivityId, reason: 'no clock runs while it is dragged');
        stack.register(buildScreenshotActivity(_shot(), window: ScreenshotTiming.overShelf));
        async.elapse(const Duration(seconds: 4));
        expect(stack.top?.id, screenshotActivityId);
        async.elapse(const Duration(seconds: 2));
        expect(stack.top, isNull);
      });
    });
  });
}
