import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:islandia/engine/activity.dart';
import 'package:islandia/providers/shelf_activity.dart';
import 'package:islandia/providers/shelf_provider.dart';
import 'package:islandia/shell/motion_widgets.dart';

void main() {
  Future<void> pumpCollapsed(WidgetTester tester, Activity activity) {
    return tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: Builder(builder: (context) => activity.collapsedBuilder(context, LifecycleState.collapsed)),
        ),
      ),
    );
  }

  Future<void> pumpExpanded(WidgetTester tester, Activity activity) {
    return tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: Builder(builder: (context) => activity.expandedBuilder(context, LifecycleState.expanded)),
        ),
      ),
    );
  }

  Finder byPainter(String name) =>
      find.byWidgetPredicate((w) => w is CustomPaint && w.painter.runtimeType.toString() == name);

  /// True while some part of the held card is mid-entrance (the arrival wraps
  /// each part in an Opacity only until it has fully arrived).
  bool arriving(WidgetTester tester, {IconData icon = Icons.insert_drive_file}) =>
      find.ancestor(of: find.byIcon(icon), matching: find.byType(Opacity)).evaluate().isNotEmpty;

  test('priority follows what the Shelf is doing: resting is shelf, busy is shelfActive', () {
    Activity build(ShelfSnapshot s) => buildShelfActivity(s, onExitAnimationComplete: () {});
    const holding = ShelfSnapshot.holding(kind: ShelfItemKind.file, displayName: 'a.pdf');
    expect(build(holding).priority, ActivityPriority.shelf);
    expect(
      build(const ShelfSnapshot.holding(kind: ShelfItemKind.file, displayName: 'a.pdf', isDragging: true)).priority,
      ActivityPriority.shelfActive,
    );
    expect(
      build(const ShelfSnapshot.holding(kind: ShelfItemKind.file, displayName: 'a.pdf', pendingDelete: true)).priority,
      ActivityPriority.shelfActive,
    );
    expect(build(const ShelfSnapshot.copying('big.zip')).priority, ActivityPriority.shelfActive);
    expect(build(const ShelfSnapshot.empty()).priority, ActivityPriority.shelfActive);
  });

  testWidgets('is shelf tier, fixed id — a new drop replaces in place rather than arriving as a second entry', (
    tester,
  ) async {
    const snapshot = ShelfSnapshot.holding(kind: ShelfItemKind.file, displayName: 'report.pdf');
    final activity = buildShelfActivity(snapshot, onExitAnimationComplete: () {});

    expect(activity.priority, ActivityPriority.shelf);
    expect(activity.id, 'shelf');
    expect(activity.isTransient, isFalse);
    expect(activity.autoDismissAfter, isNull);
  });

  testWidgets('collapsed view shows the file-type icon and the display name', (tester) async {
    const snapshot = ShelfSnapshot.holding(kind: ShelfItemKind.file, displayName: 'report.pdf');
    await pumpCollapsed(tester, buildShelfActivity(snapshot, onExitAnimationComplete: () {}));

    expect(find.text('report.pdf'), findsOneWidget);
    expect(find.byIcon(Icons.insert_drive_file), findsOneWidget);
  });

  testWidgets('collapsed view uses the folder icon for a held folder', (tester) async {
    const snapshot = ShelfSnapshot.holding(kind: ShelfItemKind.folder, displayName: 'Screenshots');
    await pumpCollapsed(tester, buildShelfActivity(snapshot, onExitAnimationComplete: () {}));

    expect(find.text('Screenshots'), findsOneWidget);
    expect(find.byIcon(Icons.folder), findsOneWidget);
  });

  testWidgets('collapsed view uses the text-snippet icon for held text, with the text itself as the display name', (
    tester,
  ) async {
    const snapshot = ShelfSnapshot.holding(kind: ShelfItemKind.text, displayName: 'a copied sentence');
    await pumpCollapsed(tester, buildShelfActivity(snapshot, onExitAnimationComplete: () {}));

    expect(find.text('a copied sentence'), findsOneWidget);
    expect(find.byIcon(Icons.text_snippet), findsOneWidget);
  });

  testWidgets('collapsed view shows a Finder-icon thumbnail instead of the generic glyph when one is available', (
    tester,
  ) async {
    final thumbnail = Uint8List.fromList(_onePixelPng);
    final snapshot = ShelfSnapshot.holding(kind: ShelfItemKind.file, displayName: 'photo.png', thumbnailPng: thumbnail);
    await pumpCollapsed(tester, buildShelfActivity(snapshot, onExitAnimationComplete: () {}));

    expect(find.byType(Image), findsOneWidget);
    expect(find.byIcon(Icons.insert_drive_file), findsNothing);
  });

  testWidgets('expanded view shows type and size together, per the confirmed "type, size, etc." detail spec', (
    tester,
  ) async {
    const snapshot = ShelfSnapshot.holding(
      kind: ShelfItemKind.file,
      displayName: 'report.pdf',
      sizeBytes: 2 * 1024 * 1024,
    );
    await pumpExpanded(tester, buildShelfActivity(snapshot, onExitAnimationComplete: () {}));

    expect(find.text('report.pdf'), findsOneWidget);
    expect(find.text('File · 2.0 MB'), findsOneWidget);
  });

  testWidgets('expanded view omits the size segment entirely for held text, which has no on-disk size', (tester) async {
    const snapshot = ShelfSnapshot.holding(kind: ShelfItemKind.text, displayName: 'a copied sentence');
    await pumpExpanded(tester, buildShelfActivity(snapshot, onExitAnimationComplete: () {}));

    expect(find.text('Text Snippet'), findsOneWidget);
    expect(find.textContaining('MB'), findsNothing);
  });

  group('expanded card details', () {
    Activity held(ShelfSnapshot s) => buildShelfActivity(s, onExitAnimationComplete: () {});

    testWidgets('a file shows its type and size, a hint, and the Drag out chip', (tester) async {
      await pumpExpanded(
        tester,
        held(
          const ShelfSnapshot.holding(
            kind: ShelfItemKind.file,
            displayName: 'report.pdf',
            sizeBytes: 2516582,
            kindDescription: 'PDF Document',
          ),
        ),
      );
      expect(find.text('PDF Document · 2.4 MB'), findsOneWidget);
      expect(find.text('Drag to copy or open'), findsOneWidget);
      expect(find.text('Drag out'), findsOneWidget);
    });

    testWidgets('a folder shows its item count as the chip', (tester) async {
      await pumpExpanded(
        tester,
        held(
          const ShelfSnapshot.holding(
            kind: ShelfItemKind.folder,
            displayName: 'Assets',
            sizeBytes: 48234496,
            kindDescription: 'Folder',
            itemCount: 14,
          ),
        ),
      );
      expect(find.text('Folder · 46.0 MB'), findsOneWidget);
      expect(find.text('14 items'), findsOneWidget);
    });

    testWidgets('a folder with a single item says "1 item"', (tester) async {
      const snapshot = ShelfSnapshot.holding(kind: ShelfItemKind.folder, displayName: 'Assets', itemCount: 1);
      expect(shelfChipLabel(snapshot), '1 item');
    });

    testWidgets('a text snippet shows its word count, a paste hint and a Text chip', (tester) async {
      await pumpExpanded(
        tester,
        held(const ShelfSnapshot.holding(kind: ShelfItemKind.text, displayName: 'Meeting notes', wordCount: 248)),
      );
      expect(find.text('Text Snippet · 248 words'), findsOneWidget);
      expect(find.text('Drag to paste in any editor'), findsOneWidget);
      expect(find.text('Text'), findsOneWidget);
    });

    testWidgets('one word is "1 word"', (tester) async {
      const snapshot = ShelfSnapshot.holding(kind: ShelfItemKind.text, displayName: 'Hi', wordCount: 1);
      expect(shelfDetailLine(snapshot), 'Text Snippet · 1 word');
    });

    testWidgets('while being dragged out the hint reads "Dragging out…" and the chip is hidden', (tester) async {
      await pumpExpanded(
        tester,
        held(const ShelfSnapshot.holding(kind: ShelfItemKind.file, displayName: 'report.pdf', isDragging: true)),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Dragging out…'), findsOneWidget);
      // The chip fades out (and stops taking the pointer) rather than vanishing.
      expect(
        find.ancestor(
          of: find.text('Drag out'),
          matching: find.byWidgetPredicate((w) => w is AnimatedOpacity && w.opacity == 0.0),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('copy progress', () {
    Activity copying(ShelfSnapshot s) => buildShelfActivity(s, onExitAnimationComplete: () {});

    test('copyFraction is null until the total is known, then copied / total', () {
      expect(const ShelfSnapshot.copying('a').copyFraction, isNull);
      expect(const ShelfSnapshot.copying('a', copiedBytes: 0, totalBytes: 0).copyFraction, isNull);
      expect(const ShelfSnapshot.copying('a', copiedBytes: 50, totalBytes: 200).copyFraction, 0.25);
      expect(const ShelfSnapshot.copying('a', copiedBytes: 300, totalBytes: 200).copyFraction, 1.0);
    });

    testWidgets('expanded shows "X of Y", a bar and a determinate ring once the total is known', (tester) async {
      await pumpExpanded(
        tester,
        copying(const ShelfSnapshot.copying('big.zip', copiedBytes: 1258291, totalBytes: 2516582)),
      );
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Copying to Shelf · 1.2 MB of 2.4 MB'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      expect(
        tester.widget<CircularProgressIndicator>(find.byType(CircularProgressIndicator)).value,
        closeTo(0.5, 0.01),
      );
    });

    testWidgets('before the total is known the expanded card is indeterminate', (tester) async {
      await pumpExpanded(tester, copying(const ShelfSnapshot.copying('big.zip')));
      expect(find.text('Copying to Shelf'), findsOneWidget);
      expect(tester.widget<CircularProgressIndicator>(find.byType(CircularProgressIndicator)).value, isNull);
    });
  });

  testWidgets('expanded release-to-delete shows the explanation and a warning mark', (tester) async {
    const snapshot = ShelfSnapshot.holding(kind: ShelfItemKind.file, displayName: 'report.pdf', pendingDelete: true);
    await pumpExpanded(tester, buildShelfActivity(snapshot, onExitAnimationComplete: () {}));
    expect(find.text('Release to delete'), findsOneWidget);
    expect(find.text('Drop item here to remove from Shelf'), findsOneWidget);
    expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);
  });

  group('outlines are inset evenly on all four sides', () {
    Future<void> pumpPill(WidgetTester tester, ShelfSnapshot snapshot, {required bool expanded}) {
      final size = expanded ? const Size(360, 136) : const Size(253, 41);
      return tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: Center(
              child: SizedBox(
                width: size.width,
                height: size.height,
                child: Builder(
                  builder: (context) {
                    final activity = buildShelfActivity(snapshot, onExitAnimationComplete: () {});
                    return expanded
                        ? activity.expandedBuilder(context, LifecycleState.expanded)
                        : activity.collapsedBuilder(context, LifecycleState.collapsed);
                  },
                ),
              ),
            ),
          ),
        ),
      );
    }

    for (final expanded in [false, true]) {
      testWidgets('release-to-delete, ${expanded ? 'expanded' : 'collapsed'}: same gap left, right, top and bottom', (
        tester,
      ) async {
        const snapshot = ShelfSnapshot.holding(
          kind: ShelfItemKind.file,
          displayName: 'report.pdf',
          pendingDelete: true,
          isDragging: true,
        );
        await pumpPill(tester, snapshot, expanded: expanded);
        await tester.pump(const Duration(seconds: 1));

        final pill = tester.getRect(find.byType(SizedBox).first);
        final redOutline = find.byWidgetPredicate((w) => w.runtimeType.toString() == '_RedOutline');
        final outline = tester.getRect(find.descendant(of: redOutline, matching: find.byType(DecoratedBox)).first);
        expect(outline.left - pill.left, closeTo(3, 0.01));
        expect(outline.top - pill.top, closeTo(3, 0.01));
        expect(pill.right - outline.right, closeTo(3, 0.01));
        expect(pill.bottom - outline.bottom, closeTo(3, 0.01));
      });

      testWidgets(
        'dragging out, ${expanded ? 'expanded' : 'collapsed'}: the dashed outline is not shrunk by the mid-drag scale',
        (tester) async {
          const snapshot = ShelfSnapshot.holding(kind: ShelfItemKind.file, displayName: 'report.pdf', isDragging: true);
          await pumpPill(tester, snapshot, expanded: expanded);
          await tester.pump(const Duration(seconds: 1));

          final painter = byPainter('_DashedRRectPainter');
          expect(painter, findsOneWidget);
          expect(find.ancestor(of: painter, matching: find.byType(AnimatedScale)), findsNothing);
          final pill = tester.getRect(find.byType(SizedBox).first);
          expect(tester.getRect(painter), pill);
        },
      );
    }

    testWidgets('starting a drag does not replay the arrival animation', (tester) async {
      const held = ShelfSnapshot.holding(kind: ShelfItemKind.file, displayName: 'report.pdf');
      const dragging = ShelfSnapshot.holding(kind: ShelfItemKind.file, displayName: 'report.pdf', isDragging: true);
      await pumpPill(tester, held, expanded: false);
      await tester.pump(const Duration(seconds: 1));
      await pumpPill(tester, dragging, expanded: false);
      await tester.pump(const Duration(milliseconds: 10));
      expect(arriving(tester), isFalse, reason: 'the item is already there; only its state changed');
    });
  });

  testWidgets('a dragged-out collapsed pill draws a dashed outline', (tester) async {
    const snapshot = ShelfSnapshot.holding(kind: ShelfItemKind.file, displayName: 'report.pdf', isDragging: true);
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: SizedBox(
            width: 253,
            height: 41,
            child: Builder(
              builder: (context) => buildShelfActivity(
                snapshot,
                onExitAnimationComplete: () {},
              ).collapsedBuilder(context, LifecycleState.collapsed),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(byPainter('_DashedRRectPainter'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a copying snapshot shows the in-progress state, not the held-item preview', (tester) async {
    const snapshot = ShelfSnapshot.copying('bigfile.zip');
    await pumpCollapsed(tester, buildShelfActivity(snapshot, onExitAnimationComplete: () {}));

    expect(find.textContaining('Copying bigfile.zip'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });

  testWidgets('a pendingDelete snapshot shows the bin icon and delete text instead of the held-item preview', (
    tester,
  ) async {
    const snapshot = ShelfSnapshot.holding(kind: ShelfItemKind.file, displayName: 'report.pdf', pendingDelete: true);
    await pumpCollapsed(tester, buildShelfActivity(snapshot, onExitAnimationComplete: () {}));

    await tester.pump(const Duration(milliseconds: 400));

    expect(byPainter('_BinPainter'), findsOneWidget);
    expect(find.text('Release to delete'), findsOneWidget);
    // The held item is still laid out underneath, but faded all the way out.
    expect(
      find.ancestor(
        of: find.text('report.pdf'),
        matching: find.byWidgetPredicate((w) => w is AnimatedOpacity && w.opacity == 0.0),
      ),
      findsOneWidget,
    );
  });

  testWidgets('pendingDelete also replaces the expanded view content, not just the collapsed pill', (tester) async {
    const snapshot = ShelfSnapshot.holding(kind: ShelfItemKind.folder, displayName: 'Screenshots', pendingDelete: true);
    await pumpExpanded(tester, buildShelfActivity(snapshot, onExitAnimationComplete: () {}));

    await tester.pump(const Duration(milliseconds: 400));

    expect(byPainter('_BinPainter'), findsOneWidget);
    expect(
      find.ancestor(
        of: find.text('Screenshots'),
        matching: find.byWidgetPredicate((w) => w is AnimatedOpacity && w.opacity == 0.0),
      ),
      findsOneWidget,
    );
  });

  group('animations', () {
    testWidgets('a fresh arrival starts the scale-and-settle entrance at less than full scale', (tester) async {
      const snapshot = ShelfSnapshot.holding(kind: ShelfItemKind.file, displayName: 'report.pdf');
      await pumpCollapsed(tester, buildShelfActivity(snapshot, onExitAnimationComplete: () {}));

      // Not yet pumped forward in time — the very first frame, right as
      // the AnimationController starts from 0.
      expect(arriving(tester), isTrue);
    });

    testWidgets('the arrival entrance settles to full scale once its duration elapses', (tester) async {
      const snapshot = ShelfSnapshot.holding(kind: ShelfItemKind.file, displayName: 'report.pdf');
      await pumpCollapsed(tester, buildShelfActivity(snapshot, onExitAnimationComplete: () {}));

      await tester.pump(const Duration(milliseconds: 500));

      expect(arriving(tester), isFalse);
    });

    testWidgets('re-registering the exact same held item does not replay the arrival entrance', (tester) async {
      const snapshot = ShelfSnapshot.holding(kind: ShelfItemKind.file, displayName: 'report.pdf');
      await pumpCollapsed(tester, buildShelfActivity(snapshot, onExitAnimationComplete: () {}));
      await tester.pump(const Duration(milliseconds: 500));

      // An idempotent re-register of the identical item (e.g. a
      // pendingDelete-unrelated refresh) — same kind/name/size, so
      // _ItemIdentity treats this as the same arrival, not a new one.
      const sameSnapshot = ShelfSnapshot.holding(kind: ShelfItemKind.file, displayName: 'report.pdf');
      await pumpCollapsed(tester, buildShelfActivity(sameSnapshot, onExitAnimationComplete: () {}));

      expect(arriving(tester), isFalse, reason: 'should still read as fully settled, not restarted');
    });

    testWidgets('a genuinely different held item replacing the current one replays the arrival entrance', (
      tester,
    ) async {
      const first = ShelfSnapshot.holding(kind: ShelfItemKind.file, displayName: 'report.pdf');
      await pumpCollapsed(tester, buildShelfActivity(first, onExitAnimationComplete: () {}));
      await tester.pump(const Duration(milliseconds: 500));

      const second = ShelfSnapshot.holding(kind: ShelfItemKind.file, displayName: 'other.pdf');
      await pumpCollapsed(tester, buildShelfActivity(second, onExitAnimationComplete: () {}));

      expect(arriving(tester), isTrue, reason: 'a different item arriving should restart the entrance from 0');
    });

    testWidgets('a successful drag-out plays the exit animation and calls onExitAnimationComplete once it finishes', (
      tester,
    ) async {
      const held = ShelfSnapshot.holding(kind: ShelfItemKind.file, displayName: 'report.pdf');
      var completed = false;
      await pumpCollapsed(tester, buildShelfActivity(held, onExitAnimationComplete: () => completed = true));
      await tester.pump(const Duration(milliseconds: 500));

      const empty = ShelfSnapshot.empty(reason: ShelfEmptyReason.draggedOut);
      await pumpCollapsed(tester, buildShelfActivity(empty, onExitAnimationComplete: () => completed = true));

      expect(completed, isFalse, reason: 'should not fire on the very first frame of the exit');
      await tester.pump(const Duration(milliseconds: 600));
      expect(completed, isTrue);
    });

    testWidgets('a successful drag-out shows the confirming checkmark partway through the exit', (tester) async {
      const held = ShelfSnapshot.holding(kind: ShelfItemKind.file, displayName: 'report.pdf');
      await pumpCollapsed(tester, buildShelfActivity(held, onExitAnimationComplete: () {}));
      await tester.pump(const Duration(milliseconds: 500));

      const empty = ShelfSnapshot.empty(reason: ShelfEmptyReason.draggedOut);
      await pumpCollapsed(tester, buildShelfActivity(empty, onExitAnimationComplete: () {}));
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(CheckPop), findsOneWidget);
    });

    testWidgets('a delete shows no checkmark, unlike a successful drag-out', (tester) async {
      const held = ShelfSnapshot.holding(kind: ShelfItemKind.file, displayName: 'report.pdf');
      var completed = false;
      await pumpCollapsed(tester, buildShelfActivity(held, onExitAnimationComplete: () => completed = true));
      await tester.pump(const Duration(milliseconds: 500));

      const empty = ShelfSnapshot.empty(reason: ShelfEmptyReason.deleted);
      await pumpCollapsed(tester, buildShelfActivity(empty, onExitAnimationComplete: () => completed = true));
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byType(CheckPop), findsNothing);

      await tester.pump(const Duration(milliseconds: 300));
      expect(
        completed,
        isTrue,
        reason: 'the delete exit is shorter than the drag-out one, should already be done by 400ms total',
      );
    });

    testWidgets('the collapsed pill dims and shrinks slightly while a drag-out is in flight', (tester) async {
      const notDragging = ShelfSnapshot.holding(kind: ShelfItemKind.file, displayName: 'report.pdf');
      await pumpCollapsed(tester, buildShelfActivity(notDragging, onExitAnimationComplete: () {}));
      await tester.pump(const Duration(milliseconds: 500));

      const dragging = ShelfSnapshot.holding(kind: ShelfItemKind.file, displayName: 'report.pdf', isDragging: true);
      await pumpCollapsed(tester, buildShelfActivity(dragging, onExitAnimationComplete: () {}));
      await tester.pump(const Duration(milliseconds: 400));

      final opacityWidget = tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity));
      expect(opacityWidget.opacity, lessThan(1.0));
      final scaleWidget = tester.widget<AnimatedScale>(find.byType(AnimatedScale));
      expect(scaleWidget.scale, lessThan(1.0));
    });

    testWidgets('a drag-out ending (isDragging back to false) restores full opacity and scale', (tester) async {
      const dragging = ShelfSnapshot.holding(kind: ShelfItemKind.file, displayName: 'report.pdf', isDragging: true);
      await pumpCollapsed(tester, buildShelfActivity(dragging, onExitAnimationComplete: () {}));
      await tester.pump(const Duration(milliseconds: 500));

      const notDragging = ShelfSnapshot.holding(kind: ShelfItemKind.file, displayName: 'report.pdf');
      await pumpCollapsed(tester, buildShelfActivity(notDragging, onExitAnimationComplete: () {}));
      await tester.pump(const Duration(milliseconds: 400));

      final opacityWidget = tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity));
      expect(opacityWidget.opacity, 1.0);
      final scaleWidget = tester.widget<AnimatedScale>(find.byType(AnimatedScale));
      expect(scaleWidget.scale, 1.0);
    });
  });

  group('motion', () {
    Activity shelf(ShelfSnapshot s) => buildShelfActivity(s, onExitAnimationComplete: () {});

    double lidOpen(WidgetTester tester) {
      final painter = tester.widget<CustomPaint>(byPainter('_BinPainter')).painter!;
      // ignore: avoid_dynamic_calls
      return (painter as dynamic).lidOpen as double;
    }

    testWidgets('the bin lid lifts once the delete card is in, and closes again if the drag moves away', (
      tester,
    ) async {
      const dragging = ShelfSnapshot.holding(kind: ShelfItemKind.file, displayName: 'report.pdf', isDragging: true);
      const pending = ShelfSnapshot.holding(
        kind: ShelfItemKind.file,
        displayName: 'report.pdf',
        isDragging: true,
        pendingDelete: true,
      );
      await pumpCollapsed(tester, shelf(dragging));
      await tester.pump(const Duration(milliseconds: 500));

      await pumpCollapsed(tester, shelf(pending));
      await tester.pump(const Duration(milliseconds: 20));
      expect(lidOpen(tester), lessThan(0.2), reason: 'the lid has barely started');
      await tester.pump(const Duration(milliseconds: 400));
      expect(lidOpen(tester), closeTo(1.0, 0.001));

      await pumpCollapsed(tester, shelf(dragging));
      await tester.pump(const Duration(milliseconds: 400));
      expect(byPainter('_BinPainter'), findsNothing);
    });

    testWidgets('the dashed outline glides one dash-and-gap on entry, then sits still', (tester) async {
      const held = ShelfSnapshot.holding(kind: ShelfItemKind.file, displayName: 'report.pdf');
      const dragging = ShelfSnapshot.holding(kind: ShelfItemKind.file, displayName: 'report.pdf', isDragging: true);
      await pumpCollapsed(tester, shelf(held));
      await tester.pump(const Duration(milliseconds: 500));
      await pumpCollapsed(tester, shelf(dragging));
      await tester.pump(const Duration(milliseconds: 60));

      double phase() =>
          ((tester.widget<CustomPaint>(byPainter('_DashedRRectPainter')).painter!) as dynamic).phase as double;
      expect(phase(), greaterThan(0.0));
      expect(phase(), lessThanOrEqualTo(9.0));
      await tester.pump(const Duration(milliseconds: 400));
      expect(phase(), 0.0);
      // Nothing keeps ticking once it has settled.
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('pressing the payload nudges it to 98% and releasing restores it', (tester) async {
      const held = ShelfSnapshot.holding(kind: ShelfItemKind.file, displayName: 'report.pdf');
      await pumpCollapsed(tester, shelf(held));
      await tester.pump(const Duration(milliseconds: 500));

      final gesture = await tester.startGesture(tester.getCenter(find.text('report.pdf')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.widget<AnimatedScale>(find.byType(AnimatedScale)).scale, 0.98);

      await gesture.up();
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.widget<AnimatedScale>(find.byType(AnimatedScale)).scale, 1.0);
    });

    testWidgets('the corner chip brightens under the pointer', (tester) async {
      const held = ShelfSnapshot.holding(kind: ShelfItemKind.file, displayName: 'report.pdf');
      await pumpExpanded(tester, shelf(held));
      await tester.pump(const Duration(milliseconds: 500));

      Color? fill() {
        final box = tester.widget<AnimatedContainer>(
          find.ancestor(of: find.text('Drag out'), matching: find.byType(AnimatedContainer)),
        );
        return (box.decoration as BoxDecoration).color;
      }

      final before = fill()!.a;
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(tester.getCenter(find.text('Drag out')));
      await tester.pump(const Duration(milliseconds: 200));
      expect(fill()!.a, greaterThan(before));
      await mouse.moveTo(Offset.zero);
      await tester.pump(const Duration(milliseconds: 200));
      expect(fill()!.a, before);
    });

    testWidgets('replacing one item with another slides the old one away, then clears it', (tester) async {
      const first = ShelfSnapshot.holding(kind: ShelfItemKind.file, displayName: 'first.pdf');
      const second = ShelfSnapshot.holding(kind: ShelfItemKind.file, displayName: 'second.pdf');
      await pumpCollapsed(tester, shelf(first));
      await tester.pump(const Duration(milliseconds: 500));

      await pumpCollapsed(tester, shelf(second));
      await tester.pump(const Duration(milliseconds: 40));
      expect(find.text('first.pdf'), findsOneWidget, reason: 'the old item is still on its way out');
      expect(find.text('second.pdf'), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('first.pdf'), findsNothing);
      expect(find.text('second.pdf'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a finished copy shrinks away as the real item takes its place', (tester) async {
      const copying = ShelfSnapshot.copying('big.zip', copiedBytes: 900, totalBytes: 1000);
      const done = ShelfSnapshot.holding(kind: ShelfItemKind.file, displayName: 'big.zip', sizeBytes: 1000);
      await pumpCollapsed(tester, shelf(copying));
      await tester.pump(const Duration(milliseconds: 500));

      await pumpCollapsed(tester, shelf(done));
      await tester.pump(const Duration(milliseconds: 40));
      expect(find.textContaining('Copying big.zip'), findsOneWidget, reason: 'the ring card is still shrinking away');
      expect(find.text('big.zip'), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 400));
      expect(find.textContaining('Copying big.zip'), findsNothing);
      expect(find.text('big.zip'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a delete from the red card snaps the lid shut and finishes within the delete duration', (
      tester,
    ) async {
      const pending = ShelfSnapshot.holding(kind: ShelfItemKind.file, displayName: 'report.pdf', pendingDelete: true);
      var completed = false;
      await pumpCollapsed(tester, buildShelfActivity(pending, onExitAnimationComplete: () => completed = true));
      await tester.pump(const Duration(milliseconds: 500));
      expect(lidOpen(tester), closeTo(1.0, 0.001));

      const empty = ShelfSnapshot.empty(reason: ShelfEmptyReason.deleted);
      await pumpCollapsed(tester, buildShelfActivity(empty, onExitAnimationComplete: () => completed = true));
      await tester.pump(const Duration(milliseconds: 100));
      expect(lidOpen(tester), closeTo(0.0, 0.001), reason: 'the lid is shut within the first 90ms');
      expect(completed, isFalse);

      await tester.pump(const Duration(milliseconds: 200));
      expect(completed, isTrue);
    });
  });
}

/// The smallest possible valid PNG (1x1, transparent) — enough for
/// Image.memory to accept without throwing, which is all these tests need.
const List<int> _onePixelPng = [
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, //
  0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52, //
  0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, //
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, //
  0x89, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x44, 0x41, //
  0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00, //
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, //
  0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE, //
  0x42, 0x60, 0x82, //
];
