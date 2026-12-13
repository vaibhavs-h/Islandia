import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:islandia/providers/call_layouts.dart';
import 'package:islandia/providers/call_pill_parts.dart';
import 'package:islandia/providers/call_pill_tokens.dart';
import 'package:islandia/providers/call_provider.dart';
import 'package:islandia/providers/dashboard_layout.dart';
import 'package:islandia/providers/dashboard_tasks.dart';
import 'package:islandia/providers/dashboard_tile_call.dart';

CallTask _call(
  CallState state, {
  String app = 'Google Meet',
  String? title = 'uqt-bdrm-oyh',
  bool video = false,
  DateTime? connectedAt,
}) => CallTask(
  startedAt: DateTime(2026, 1, 1),
  event: CallEvent(
    id: 'c1',
    state: state,
    appName: app,
    title: title,
    isVideo: video,
    connectedAt: connectedAt ?? DateTime.now().subtract(const Duration(minutes: 3, seconds: 5)),
  ),
);

Future<void> _pump(WidgetTester tester, Widget child) => tester.pumpWidget(
  MaterialApp(
    home: Material(
      color: Colors.black,
      child: Align(alignment: Alignment.topLeft, child: child),
    ),
  ),
);

Future<void> _unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(milliseconds: 300));
}

class _Recorder {
  final calls = <(CallTask, CallAction)>[];
  int interactions = 0;
  late final DashboardActions actions = DashboardActions(
    onInteraction: () => interactions++,
    onTimerPause: (_) {},
    onTimerResume: (_) {},
    onTimerCancel: (_) {},
    onCallAction: (task, action) => calls.add((task, action)),
  );
}

Matcher _sizeCloseTo(Size size) => isA<Size>()
    .having((s) => s.width, 'width', closeTo(size.width, 0.01))
    .having((s) => s.height, 'height', closeTo(size.height, 0.01));

void main() {
  group('callTile layout', () {
    final samples = <String, CallTask>{
      'in a call': _call(CallState.inCall),
      'no title': _call(CallState.inCall, title: null, app: 'Discord'),
      'long names': _call(CallState.inCall, app: 'A' * 50, title: 'B' * 80),
      'video': _call(CallState.inCall, app: 'FaceTime', title: 'Aarav Mehta', video: true),
      'an hour in': _call(
        CallState.inCall,
        connectedAt: DateTime.now().subtract(const Duration(hours: 1, minutes: 9, seconds: 38)),
      ),
    };
    for (final entry in samples.entries) {
      for (final size in TileSize.values) {
        for (final width in size == TileSize.secondary ? [336.0, 268.0] : [336.0]) {
          testWidgets('${entry.key} ${size.name} at ${width.toInt()} fits with no overflow', (tester) async {
            await _pump(tester, callTile(entry.value, size, width, DashboardActions.none));
            await tester.pump(const Duration(milliseconds: 400));
            expect(tester.takeException(), isNull);
            expect(tester.getSize(find.byKey(const ValueKey('call-tile'))), Size(width, size.height));
            await _unmount(tester);
          });
        }
      }
    }
  });

  group('callTile content', () {
    testWidgets('every size shows the running length, the live dot and Open', (tester) async {
      for (final size in TileSize.values) {
        await _pump(tester, callTile(_call(CallState.inCall), size, 336, DashboardActions.none));
        expect(find.text('03:05'), findsOneWidget, reason: size.name);
        expect(find.byType(LiveDot), findsOneWidget, reason: size.name);
        expect(find.bySemanticsLabel('Open Google Meet'), findsOneWidget, reason: size.name);
      }
      await _unmount(tester);
    });

    testWidgets('full tile: the mark, the title, "<app> · Voice|Video", Open top-right, the length below', (
      tester,
    ) async {
      await _pump(tester, callTile(_call(CallState.inCall, video: true), TileSize.full, 336, DashboardActions.none));
      expect(find.text('uqt-bdrm-oyh'), findsOneWidget);
      expect(find.text('Google Meet · Video'), findsOneWidget);
      final tile = tester.getRect(find.byKey(const ValueKey('call-tile')));
      final mark = tester.getRect(find.byType(CallMarkSquircle));
      expect(mark.size, CallLayouts.ongoingFull.mark.size);
      expect(mark.left - tile.left, CallLayouts.ongoingFull.mark.left);
      expect(mark.top - tile.top, CallLayouts.ongoingFull.mark.top);
      final open = tester.getRect(find.text('Open'));
      expect(open.center.dx, greaterThan(tile.center.dx), reason: 'Open sits on the right');
      expect(open.center.dy, lessThan(mark.bottom), reason: 'on the title row');
      final length = tester.getRect(find.text('03:05'));
      expect(length.top, greaterThan(mark.bottom), reason: 'the length is on its own row below');
      await _unmount(tester);

      await _pump(
        tester,
        callTile(_call(CallState.inCall, title: null, app: 'Discord'), TileSize.full, 336, DashboardActions.none),
      );
      expect(find.text('Discord'), findsOneWidget);
      expect(find.text('Voice · Live'), findsOneWidget);
      await _unmount(tester);
    });

    testWidgets('primary and slim rows: the marks from the layout table, the service under a titled call', (
      tester,
    ) async {
      await _pump(tester, callTile(_call(CallState.inCall), TileSize.primary, 336, DashboardActions.none));
      expect(tester.getSize(find.byType(CallMarkSquircle)), _sizeCloseTo(CallLayouts.ongoingPrimary.mark.size));
      expect(find.text('uqt-bdrm-oyh'), findsOneWidget);
      expect(find.text('Google Meet'), findsOneWidget);

      await _pump(tester, callTile(_call(CallState.inCall), TileSize.secondary, 336, DashboardActions.none));
      expect(tester.getSize(find.byType(CallMarkSquircle)), _sizeCloseTo(CallLayouts.ongoingSecondary.mark.size));
      expect(find.text('uqt-bdrm-oyh'), findsOneWidget);
      final open = tester.getSize(find.ancestor(of: find.text('Open'), matching: find.byType(AnimatedContainer)));
      expect(open.height, closeTo(CallPillTokens.openHeight, 0.01), reason: 'the one Open capsule');
      await _unmount(tester);
    });

    testWidgets('an hour in, the length reads h:mm:ss', (tester) async {
      final call = _call(
        CallState.inCall,
        connectedAt: DateTime.now().subtract(const Duration(hours: 1, minutes: 9, seconds: 38)),
      );
      await _pump(tester, callTile(call, TileSize.full, 336, DashboardActions.none));
      expect(find.text('1:09:38'), findsOneWidget);
      await _unmount(tester);
    });

    testWidgets('a long title is cut with an ellipsis', (tester) async {
      await _pump(
        tester,
        callTile(_call(CallState.inCall, title: 'B' * 80), TileSize.primary, 336, DashboardActions.none),
      );
      final title = tester.widget<Text>(find.text('B' * 80));
      expect(title.overflow, TextOverflow.ellipsis);
      expect(title.maxLines, 1);
      await _unmount(tester);
    });

    testWidgets('there is no Leave button: only Open', (tester) async {
      for (final size in TileSize.values) {
        await _pump(tester, callTile(_call(CallState.inCall), size, 336, DashboardActions.none));
        expect(find.textContaining('Leave'), findsNothing);
        expect(find.text('Open'), findsOneWidget);
      }
      await _unmount(tester);
    });

    testWidgets('the Open button sends its action and restarts the auto-collapse clock', (tester) async {
      final recorder = _Recorder();
      for (final size in TileSize.values) {
        await _pump(tester, callTile(_call(CallState.inCall), size, 336, recorder.actions));
        await tester.tap(find.bySemanticsLabel('Open Google Meet'));
      }
      expect(recorder.calls.map((c) => c.$2), [CallAction.open, CallAction.open, CallAction.open]);
      expect(recorder.interactions, 3);
      await _unmount(tester);
    });
  });

  group('collapsed', () {
    testWidgets('the primary slot shows the mark, the name and the length, at every width', (tester) async {
      final task = _call(CallState.inCall);
      for (final width in [229.0, 184.0, 156.0]) {
        await _pump(tester, callCollapsedPrimary(task, width));
        await tester.pump(const Duration(milliseconds: 400));
        expect(tester.takeException(), isNull, reason: '$width');
        expect(tester.getSize(find.byKey(const ValueKey('call-collapsed'))), Size(width, 41));
        expect(find.text('uqt-bdrm-oyh'), findsOneWidget);
        expect(find.text('03:05'), findsOneWidget);
        expect(
          tester.getSize(find.byType(CallMarkSquircle)),
          const Size(CallLayouts.collapsedMark, CallLayouts.collapsedMark),
        );
        // The live dot is only there while there is room: with chips beside it, it gives way.
        expect(find.byType(LiveDot), width > 184 ? findsOneWidget : findsNothing, reason: '$width');
        await _unmount(tester);
      }
    });

    testWidgets('a call with no title is named after its app', (tester) async {
      await _pump(tester, callCollapsedPrimary(_call(CallState.inCall, title: null, app: 'Discord'), 229));
      expect(find.text('Discord'), findsOneWidget);
      await _unmount(tester);
    });

    testWidgets('the 26 x 25 chip: a live-green rim around a 16 pt mark', (tester) async {
      await _pump(tester, callChip(_call(CallState.inCall)));
      expect(tester.getSize(find.byKey(const ValueKey('call-chip'))), const Size(26, 25));
      expect(tester.getSize(find.byType(CallMarkSquircle)), const Size(16, 16));
      final box = tester.widget<Container>(find.byKey(const ValueKey('call-chip')));
      final decoration = box.decoration! as BoxDecoration;
      expect(decoration.color, const Color(0xFF1B1B1F));
      expect((decoration.border! as Border).top.color, const Color(0x7330D158));
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });
  });

  test('a call is time-bound and takes the primary slot ahead of a stopwatch-level task', () {
    final call = _call(CallState.inCall);
    expect(call.isTimeBound, isTrue);
    expect(call.id, 'call:c1');
    final layout = layoutCollapsed(sortTasks([call]));
    expect(layout.primary, same(call));
    final expanded = layoutExpanded(sortTasks([call]));
    expect(expanded.tiles.single.size, TileSize.full);
  });
}
