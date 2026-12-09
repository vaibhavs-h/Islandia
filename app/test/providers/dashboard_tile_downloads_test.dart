import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:islandia/providers/dashboard_tasks.dart';
import 'package:islandia/providers/dashboard_tile_downloads.dart';
import 'package:islandia/providers/download_provider.dart';

DownloadTransfer transfer({
  String id = 'abc',
  String name = 'movie.mp4',
  TransferOperation op = TransferOperation.downloading,
  double fraction = 0.64,
  bool indeterminate = false,
  int? done = 142 * 1024 * 1024,
  int? total = 220 * 1024 * 1024,
  bool pausable = true,
  bool paused = false,
  bool cancellable = true,
}) {
  return DownloadTransfer(
    id: id,
    name: name,
    operation: op,
    fraction: fraction,
    isIndeterminate: indeterminate,
    completedUnits: done,
    totalUnits: total,
    isPausable: pausable,
    isPaused: paused,
    isCancellable: cancellable,
  );
}

final _now = DateTime(2026, 1, 1);

DashboardTask progress(DownloadTransfer t) => DownloadTask(startedAt: _now, transfer: t);

DashboardTask done({String name = 'movie.mp4', String? path = '/Users/x/movie.mp4', int? size = 220 * 1024 * 1024}) =>
    DownloadDoneTask(
      startedAt: _now,
      key: 'k',
      name: name,
      operation: TransferOperation.downloading,
      path: path,
      sizeBytes: size,
    );

void main() {
  final calls = <MethodCall>[];

  setUp(() {
    calls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('islandia/downloads/control'),
      (call) async {
        calls.add(call);
        return null;
      },
    );
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('islandia/downloads/control'),
      null,
    );
  });

  Future<void> pump(WidgetTester tester, Widget child) {
    return tester.pumpWidget(
      MaterialApp(
        home: Material(
          color: Colors.black,
          child: Align(alignment: Alignment.topLeft, child: child),
        ),
      ),
    );
  }

  final samples = <String, DashboardTask>{
    'determinate': progress(transfer()),
    'indeterminate': progress(transfer(indeterminate: true, done: null, total: null)),
    'paused': progress(transfer(paused: true)),
    'no buttons': progress(transfer(pausable: false, cancellable: false)),
    'finished': done(),
    'finished no path': done(path: null),
    'finished no size': done(size: null),
    'long determinate': progress(transfer(name: '${'a' * 96}.mp4')),
    'long finished': done(name: '${'b' * 96}.mp4'),
  };

  const configs = <(TileSize, double)>[
    (TileSize.full, 336),
    (TileSize.primary, 336),
    (TileSize.secondary, 336),
    (TileSize.secondary, 268),
  ];

  group('downloadTile layout', () {
    for (final entry in samples.entries) {
      for (final (size, width) in configs) {
        testWidgets('${entry.key} at ${size.name}/${width.toInt()} has the right size and never overflows', (
          tester,
        ) async {
          await pump(tester, downloadTile(entry.value, size, width, DashboardActions.none));
          await tester.pump(const Duration(milliseconds: 400));
          expect(tester.takeException(), isNull);
          final tile = find.byType(Container).first;
          expect(tester.getSize(tile), Size(width, size.height));
        });
      }
    }

    testWidgets('a 100-character name is ellipsized without exceptions at every size', (tester) async {
      for (final (size, width) in configs) {
        for (final task in [progress(transfer(name: 'x' * 100)), done(name: 'y' * 100)]) {
          await pump(tester, downloadTile(task, size, width, DashboardActions.none));
          await tester.pump(const Duration(milliseconds: 400));
          expect(tester.takeException(), isNull);
        }
      }
    });
  });

  group('in progress', () {
    testWidgets('full shows name, percent and byte sizes', (tester) async {
      await pump(tester, downloadTile(progress(transfer()), TileSize.full, 336, DashboardActions.none));
      expect(find.text('movie.mp4'), findsOneWidget);
      expect(find.textContaining('64%', findRichText: true), findsOneWidget);
      expect(find.textContaining('142.0 MB of 220.0 MB', findRichText: true), findsOneWidget);
      expect(find.byKey(const ValueKey('dashboard-tile-bar')), findsOneWidget);
    });

    testWidgets('byte sizes are omitted when the units are not trustworthy', (tester) async {
      await pump(
        tester,
        downloadTile(progress(transfer(done: 64, total: 100)), TileSize.full, 336, DashboardActions.none),
      );
      expect(find.textContaining(' of ', findRichText: true), findsNothing);
      expect(find.textContaining('64%', findRichText: true), findsOneWidget);
    });

    testWidgets('indeterminate shows no percent', (tester) async {
      await pump(
        tester,
        downloadTile(
          progress(transfer(indeterminate: true, done: null, total: null)),
          TileSize.full,
          336,
          DashboardActions.none,
        ),
      );
      expect(find.textContaining('%', findRichText: true), findsNothing);
      expect(find.text('Downloading'), findsOneWidget);
    });

    testWidgets('paused shows Paused and a resume button', (tester) async {
      await pump(tester, downloadTile(progress(transfer(paused: true)), TileSize.full, 336, DashboardActions.none));
      expect(find.textContaining('Paused', findRichText: true), findsOneWidget);
      expect(find.bySemanticsLabel('Resume download'), findsOneWidget);
      expect(find.bySemanticsLabel('Pause download'), findsNothing);
    });

    testWidgets('secondary shows name and percent on one line', (tester) async {
      await pump(tester, downloadTile(progress(transfer()), TileSize.secondary, 268, DashboardActions.none));
      expect(find.text(' · 64%'), findsOneWidget);
    });

    testWidgets('buttons are hidden when the transfer cannot be paused or cancelled', (tester) async {
      await pump(
        tester,
        downloadTile(
          progress(transfer(pausable: false, cancellable: false)),
          TileSize.primary,
          336,
          DashboardActions.none,
        ),
      );
      expect(find.byKey(const ValueKey('dashboard-tile-pause-resume')), findsNothing);
      expect(find.byKey(const ValueKey('dashboard-tile-cancel')), findsNothing);
    });

    for (final (size, width) in configs) {
      testWidgets('pause and cancel call DownloadControl and onInteraction at ${size.name}/${width.toInt()}', (
        tester,
      ) async {
        var interactions = 0;
        final actions = DashboardActions(
          onInteraction: () => interactions++,
          onTimerPause: (_) {},
          onTimerResume: (_) {},
          onTimerCancel: (_) {},
        );
        await pump(tester, downloadTile(progress(transfer()), size, width, actions));
        expect(find.bySemanticsLabel('Pause download'), findsOneWidget);
        expect(find.bySemanticsLabel('Cancel download'), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('dashboard-tile-pause-resume')));
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('dashboard-tile-cancel')));
        await tester.pump();

        expect(calls.where((c) => c.method != 'fileIcon').map((c) => (c.method, c.arguments)), [
          ('pause', 'abc'),
          ('cancel', 'abc'),
        ]);
        expect(interactions, 2);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('the resume button resumes', (tester) async {
      var interactions = 0;
      final actions = DashboardActions(
        onInteraction: () => interactions++,
        onTimerPause: (_) {},
        onTimerResume: (_) {},
        onTimerCancel: (_) {},
      );
      await pump(tester, downloadTile(progress(transfer(paused: true)), TileSize.full, 336, actions));
      await tester.tap(find.byKey(const ValueKey('dashboard-tile-pause-resume')));
      await tester.pump();
      expect(calls.where((c) => c.method == 'resume').map((c) => c.arguments), ['abc']);
      expect(interactions, 1);
    });
  });

  group('finished', () {
    testWidgets('full shows name, "Downloaded · size" and the Finder button', (tester) async {
      final handle = tester.ensureSemantics();
      await pump(tester, downloadTile(done(), TileSize.full, 336, DashboardActions.none));
      expect(find.text('movie.mp4'), findsOneWidget);
      expect(find.text('Downloaded · 220.0 MB'), findsOneWidget);
      expect(find.bySemanticsLabel('Show in Finder'), findsOneWidget);
      expect(find.byKey(const ValueKey('dashboard-tile-show-in-finder')), findsOneWidget);
      handle.dispose();
    });

    testWidgets('without a size the detail is just "Downloaded"', (tester) async {
      await pump(tester, downloadTile(done(size: null), TileSize.primary, 336, DashboardActions.none));
      expect(find.text('Downloaded'), findsOneWidget);
    });

    testWidgets('secondary row says "Downloaded" only', (tester) async {
      await pump(tester, downloadTile(done(), TileSize.secondary, 268, DashboardActions.none));
      expect(find.text(' · Downloaded'), findsOneWidget);
      expect(find.textContaining('MB'), findsNothing);
    });

    testWidgets('the Finder button is hidden without a path', (tester) async {
      await pump(tester, downloadTile(done(path: null), TileSize.full, 336, DashboardActions.none));
      expect(find.byKey(const ValueKey('dashboard-tile-show-in-finder')), findsNothing);
      expect(find.bySemanticsLabel('Show in Finder'), findsNothing);
    });

    for (final (size, width) in configs) {
      testWidgets('Show in Finder reveals the path and calls onInteraction at ${size.name}/${width.toInt()}', (
        tester,
      ) async {
        var interactions = 0;
        final actions = DashboardActions(
          onInteraction: () => interactions++,
          onTimerPause: (_) {},
          onTimerResume: (_) {},
          onTimerCancel: (_) {},
        );
        await pump(tester, downloadTile(done(), size, width, actions));
        await tester.tap(find.byKey(const ValueKey('dashboard-tile-show-in-finder')));
        await tester.pump();
        expect(calls.where((c) => c.method == 'reveal').map((c) => c.arguments), ['/Users/x/movie.mp4']);
        expect(interactions, 1);
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('collapsed', () {
    testWidgets('chip is 26x24 for progress and finished', (tester) async {
      for (final task in [progress(transfer()), progress(transfer(indeterminate: true)), done()]) {
        await pump(tester, downloadChip(task));
        await tester.pump(const Duration(milliseconds: 400));
        expect(tester.getSize(find.byType(Container).first), const Size(26, 24));
        expect(tester.takeException(), isNull);
      }
    });

    for (final width in [225.0, 174.0, 146.0]) {
      testWidgets('collapsed primary is ${width.toInt()} wide, 41 tall and never overflows', (tester) async {
        for (final task in [
          progress(transfer()),
          progress(transfer(name: 'z' * 100)),
          progress(transfer(indeterminate: true)),
          done(),
          done(name: 'q' * 100),
        ]) {
          await pump(tester, downloadCollapsedPrimary(task, width));
          await tester.pump(const Duration(milliseconds: 400));
          expect(tester.getSize(find.byType(SizedBox).first), Size(width, 41));
          expect(tester.takeException(), isNull);
        }
      });
    }

    testWidgets('collapsed primary shows the percent only when determinate', (tester) async {
      await pump(tester, downloadCollapsedPrimary(progress(transfer()), 225));
      expect(find.text('64%'), findsOneWidget);
      expect(find.text('movie.mp4'), findsOneWidget);
      await pump(tester, downloadCollapsedPrimary(progress(transfer(indeterminate: true)), 225));
      expect(find.textContaining('%'), findsNothing);
    });
  });
}
