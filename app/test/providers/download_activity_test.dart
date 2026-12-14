import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:islandia/engine/activity.dart';
import 'package:islandia/providers/download_activity.dart';
import 'package:islandia/shell/motion_widgets.dart';
import 'package:islandia/providers/download_provider.dart';

DownloadTransfer transfer({
  String id = '1',
  String name = 'movie.mp4',
  TransferOperation op = TransferOperation.downloading,
  double fraction = 0.42,
  bool indeterminate = false,
  int? done = 4200000,
  int? total = 10000000,
  double? seconds,
  bool pausable = false,
  bool paused = false,
  bool cancellable = false,
}) {
  return DownloadTransfer(
    id: id,
    name: name,
    operation: op,
    fraction: fraction,
    isIndeterminate: indeterminate,
    completedUnits: done,
    totalUnits: total,
    secondsRemaining: seconds,
    isPausable: pausable,
    isPaused: paused,
    isCancellable: cancellable,
  );
}

void main() {
  Future<void> pump(
    WidgetTester tester,
    Widget Function(BuildContext) build, {
    double width = 400,
    double height = 200,
  }) {
    return tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: Center(
            child: SizedBox(
              width: width,
              height: height,
              child: Builder(builder: build),
            ),
          ),
        ),
      ),
    );
  }

  group('formatTimeRemaining', () {
    test('null and nonsense yield null', () {
      expect(formatTimeRemaining(null), isNull);
      expect(formatTimeRemaining(double.nan), isNull);
      expect(formatTimeRemaining(double.infinity), isNull);
      expect(formatTimeRemaining(-5), isNull);
    });
    test('coarse buckets', () {
      expect(formatTimeRemaining(20), 'less than a minute left');
      expect(formatTimeRemaining(180), '3 min left');
      expect(formatTimeRemaining(3600), '1 hr left');
      expect(formatTimeRemaining(5400), '1 hr 30 min left');
    });
  });

  test('overallFraction averages determinate transfers and ignores indeterminate ones', () {
    expect(overallFraction([transfer(fraction: 0.2), transfer(id: '2', fraction: 0.6)]), closeTo(0.4, 1e-9));
    expect(overallFraction([transfer(fraction: 0.2), transfer(id: '2', indeterminate: true)]), closeTo(0.2, 1e-9));
    expect(overallFraction([transfer(indeterminate: true)]), isNull);
  });

  testWidgets('progress activity is persistent alert tier with a fixed id (updates replace in place)', (tester) async {
    final activity = buildDownloadActivity([transfer()]);
    expect(activity.id, 'downloads');
    expect(activity.priority, ActivityPriority.alert);
    expect(activity.isTransient, isFalse);
    expect(activity.autoDismissAfter, isNull);
  });

  testWidgets('collapsed view shows the file name, a whole percent (rounded down) and a progress bar', (tester) async {
    final activity = buildDownloadActivity([transfer(fraction: 0.429)]);
    await pump(tester, (c) => activity.collapsedBuilder(c, LifecycleState.collapsed), width: 253, height: 41);

    expect(find.text('movie.mp4'), findsOneWidget);
    expect(find.text('42%'), findsOneWidget);
    final bar = tester.widget<LinearProgressIndicator>(find.byKey(const ValueKey('download-bar-collapsed')));
    expect(bar.value, closeTo(0.429, 1e-9));
    expect(tester.takeException(), isNull);
  });

  testWidgets('collapsed layout: the icon sits alone on the left and the bar starts to its right, never under it', (
    tester,
  ) async {
    final activity = buildDownloadActivity([transfer(name: 'movie.mp4')]);
    await pump(tester, (c) => activity.collapsedBuilder(c, LifecycleState.collapsed), width: 253, height: 41);

    final icon = tester.getRect(find.byKey(const ValueKey('download-file-icon-movie.mp4')));
    final bar = tester.getRect(find.byKey(const ValueKey('download-bar-collapsed')));
    final name = tester.getRect(find.text('movie.mp4'));

    expect(bar.left, greaterThanOrEqualTo(icon.right), reason: 'the bar must not extend under the icon');
    expect(name.left, greaterThanOrEqualTo(icon.right));
    expect(bar.left, closeTo(name.left, 1), reason: 'bar and name share the same left edge');
    // The icon is vertically centered against the whole pill.
    final boxCenterY = tester.getCenter(find.byType(Center).first).dy;
    expect(icon.center.dy, closeTo(boxCenterY, 1.5));
    expect(tester.takeException(), isNull);
  });

  testWidgets('99.9% never reads as 100%', (tester) async {
    final activity = buildDownloadActivity([transfer(fraction: 0.999)]);
    await pump(tester, (c) => activity.collapsedBuilder(c, LifecycleState.collapsed), width: 253, height: 41);
    expect(find.text('99%'), findsOneWidget);
  });

  testWidgets('the file-type icon slot is present in both views (plain glyph until the native icon loads)', (
    tester,
  ) async {
    final activity = buildDownloadActivity([transfer(name: 'movie.mp4')]);
    await pump(tester, (c) => activity.collapsedBuilder(c, LifecycleState.collapsed), width: 253, height: 41);
    expect(find.byKey(const ValueKey('download-file-icon-movie.mp4')), findsOneWidget);
    await pump(tester, (c) => activity.expandedBuilder(c, LifecycleState.expanded), width: 360, height: 136);
    expect(find.byKey(const ValueKey('download-file-icon-movie.mp4')), findsOneWidget);
    expect(find.text('movie.mp4'), findsOneWidget);
  });

  testWidgets('percent counts through every value between two coarse updates instead of jumping', (tester) async {
    final shown = ValueNotifier<double>(0.05);
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: Center(
            child: SizedBox(
              width: 253,
              height: 41,
              child: ValueListenableBuilder<double>(
                valueListenable: shown,
                builder: (context, value, _) {
                  final activity = buildDownloadActivity([transfer(fraction: value)]);
                  return activity.collapsedBuilder(context, LifecycleState.collapsed);
                },
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.text('5%'), findsOneWidget);

    shown.value = 0.10;
    await tester.pump(); // start the glide
    await tester.pump(const Duration(milliseconds: 120));
    final midText = tester.widgetList<Text>(find.textContaining('%')).single.data!;
    final mid = int.parse(midText.replaceAll('%', ''));
    expect(mid, greaterThanOrEqualTo(5));
    expect(mid, lessThan(10), reason: 'mid-glide must be strictly between the old and new values, got $midText');

    await tester.pumpAndSettle();
    expect(find.text('10%'), findsOneWidget);
  });

  testWidgets('an indeterminate transfer shows a busy bar and no percentage', (tester) async {
    final activity = buildDownloadActivity([transfer(indeterminate: true, done: null, total: null)]);
    await pump(tester, (c) => activity.collapsedBuilder(c, LifecycleState.collapsed), width: 253, height: 41);

    final ring = tester.widget<LinearProgressIndicator>(find.byKey(const ValueKey('download-bar-collapsed')));
    expect(ring.value, isNull);
    expect(find.textContaining('%'), findsNothing);
  });

  testWidgets('expanded view shows verb, size, remaining time and percent', (tester) async {
    final activity = buildDownloadActivity([transfer(fraction: 0.42, seconds: 95)]);
    await pump(tester, (c) => activity.expandedBuilder(c, LifecycleState.expanded), width: 360, height: 136);

    expect(find.text('Downloading'), findsOneWidget);
    expect(find.text('movie.mp4'), findsOneWidget);
    expect(find.text('4.0 MB of 9.5 MB'), findsOneWidget);
    expect(find.text('2 min left · 42%'), findsOneWidget);
    // Nothing pausable/cancellable was published, so no buttons are offered.
    expect(find.byKey(const ValueKey('download-pause-resume')), findsNothing);
    expect(find.byKey(const ValueKey('download-cancel')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  group('pause / resume / cancel', () {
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

    testWidgets('both buttons appear when the publisher supports them, and send the transfer id', (tester) async {
      var pressed = 0;
      final activity = buildDownloadActivity([
        transfer(id: 'abc', pausable: true, cancellable: true),
      ], onControlPressed: () => pressed++);
      await pump(tester, (c) => activity.expandedBuilder(c, LifecycleState.expanded), width: 360, height: 136);

      await tester.tap(find.byKey(const ValueKey('download-pause-resume')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('download-cancel')));
      await tester.pump();

      expect(calls.where((c) => c.method != 'fileIcon').map((c) => (c.method, c.arguments)), [
        ('pause', 'abc'),
        ('cancel', 'abc'),
      ]);
      expect(pressed, 2, reason: 'each press restarts the shell auto-collapse countdown');
      expect(tester.takeException(), isNull);
    });

    testWidgets('a paused transfer offers Resume and says Paused', (tester) async {
      final semantics = tester.ensureSemantics();
      final activity = buildDownloadActivity([transfer(id: 'abc', pausable: true, paused: true)]);
      await pump(tester, (c) => activity.expandedBuilder(c, LifecycleState.expanded), width: 360, height: 136);

      expect(find.bySemanticsLabel(RegExp('Resume download')), findsOneWidget);
      expect(find.textContaining('Paused'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('download-pause-resume')));
      await tester.pump();
      expect(calls.where((c) => c.method != 'fileIcon').single.method, 'resume');
      semantics.dispose();
    });

    testWidgets('only the supported buttons show', (tester) async {
      final activity = buildDownloadActivity([transfer(cancellable: true)]);
      await pump(tester, (c) => activity.expandedBuilder(c, LifecycleState.expanded), width: 360, height: 136);
      expect(find.byKey(const ValueKey('download-pause-resume')), findsNothing);
      expect(find.byKey(const ValueKey('download-cancel')), findsOneWidget);
    });

    testWidgets('no buttons for several combined transfers, and nothing overflows with both buttons present', (
      tester,
    ) async {
      final multi = buildDownloadActivity([
        transfer(pausable: true, cancellable: true),
        transfer(id: '2', name: 'b.zip', pausable: true, cancellable: true),
      ]);
      await pump(tester, (c) => multi.expandedBuilder(c, LifecycleState.expanded), width: 360, height: 136);
      expect(find.byKey(const ValueKey('download-pause-resume')), findsNothing);

      final single = buildDownloadActivity([
        transfer(
          name: 'An extremely long file name that should be truncated before it reaches the buttons.mkv',
          pausable: true,
          cancellable: true,
          seconds: 7200,
        ),
      ]);
      await pump(tester, (c) => single.expandedBuilder(c, LifecycleState.expanded), width: 360, height: 136);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('several transfers collapse into one combined summary', (tester) async {
    final activity = buildDownloadActivity([
      transfer(fraction: 0.2),
      transfer(id: '2', name: 'photo.zip', fraction: 0.6),
    ]);
    await pump(tester, (c) => activity.collapsedBuilder(c, LifecycleState.collapsed), width: 253, height: 41);

    expect(find.text('2 transfers'), findsOneWidget);
    expect(find.text('40%'), findsOneWidget);
  });

  testWidgets('long names and the tightest sizes do not overflow', (tester) async {
    const longName = 'Some extremely long downloaded file name that will never fit in the island.tar.gz';
    final activity = buildDownloadActivity([transfer(name: longName, seconds: 7200)]);

    await pump(tester, (c) => activity.collapsedBuilder(c, LifecycleState.collapsed), width: 253, height: 41);
    expect(tester.takeException(), isNull);

    await pump(tester, (c) => activity.expandedBuilder(c, LifecycleState.expanded), width: 360, height: 136);
    expect(tester.takeException(), isNull);

    final multi = buildDownloadActivity([transfer(name: longName), transfer(id: '2', name: longName)]);
    await pump(tester, (c) => multi.expandedBuilder(c, LifecycleState.expanded), width: 360, height: 136);
    expect(tester.takeException(), isNull);
  });

  group('completed card', () {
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

    testWidgets('is a transient 5s alert with a unique id per call', (tester) async {
      final a = buildDownloadCompleteActivity(name: 'a.zip', operation: TransferOperation.downloading);
      final b = buildDownloadCompleteActivity(name: 'b.zip', operation: TransferOperation.copying);

      expect(a.priority, ActivityPriority.alert);
      expect(a.isTransient, isTrue);
      expect(a.autoDismissAfter, const Duration(seconds: 5));
      expect(a.autoDismissAfter, downloadCompleteDuration);
      expect(a.id, isNot(b.id));
    });

    testWidgets('collapsed shows the file icon slot, the name and a green "Download Complete" headline', (
      tester,
    ) async {
      final a = buildDownloadCompleteActivity(name: 'a.zip', operation: TransferOperation.downloading);
      await pump(tester, (c) => a.collapsedBuilder(c, LifecycleState.collapsed), width: 253, height: 41);
      expect(find.text('a.zip'), findsOneWidget);
      expect(find.text('Download Complete'), findsOneWidget);
      expect(find.byType(CheckPop), findsOneWidget);
      expect(find.byKey(const ValueKey('download-file-icon-a.zip')), findsOneWidget);
      expect(
        tester.widget<Text>(find.text('a.zip')).style!.fontSize,
        lessThanOrEqualTo(12),
        reason: 'the collapsed name stays small next to the headline',
      );

      final b = buildDownloadCompleteActivity(name: 'b.zip', operation: TransferOperation.copying);
      await pump(tester, (c) => b.collapsedBuilder(c, LifecycleState.collapsed), width: 253, height: 41);
      expect(find.text('Copy Complete'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'expanded matches the design: badge on the icon, headline, name, "size · kind" (never "Just now"), full-width button',
      (tester) async {
        final a = buildDownloadCompleteActivity(
          name: 'Holiday-Photos.zip',
          operation: TransferOperation.downloading,
          path: '/Users/me/Downloads/Holiday-Photos.zip',
          sizeBytes: 636 * 1024,
          kind: 'ZIP Archive',
        );
        await pump(tester, (c) => a.expandedBuilder(c, LifecycleState.expanded), width: 360, height: 136);

        expect(find.text('Download Complete'), findsOneWidget);
        expect(find.text('Holiday-Photos.zip'), findsOneWidget);
        expect(find.text('636 KB · ZIP Archive'), findsOneWidget);
        expect(find.textContaining('Just now'), findsNothing);
        expect(find.byKey(const ValueKey('download-complete-badge')), findsOneWidget);
        expect(find.text('Show in Finder'), findsOneWidget);

        // The button spans the card's width (inside its 16px padding).
        final buttonRect = tester.getRect(find.byKey(const ValueKey('download-show-in-finder')));
        expect(buttonRect.width, closeTo(360 - 32, 1));
        expect(tester.takeException(), isNull);
      },
    );

    test('completedDetailLine and completedSizeText follow Finder style', () {
      expect(completedSizeText(636 * 1024), '636 KB');
      expect(completedSizeText(1887437), '1.8 MB');
      expect(completedSizeText(512), '512 B');
      expect(completedDetailLine(sizeBytes: 636 * 1024, kind: 'ZIP Archive'), '636 KB · ZIP Archive');
      expect(completedDetailLine(sizeBytes: 636 * 1024), '636 KB');
      expect(completedDetailLine(kind: 'PDF Document'), 'PDF Document');
      expect(completedDetailLine(), isNull);
      expect(completedDetailLine(kind: ''), isNull);
      expect(completedDetailLine(sizeBytes: 636 * 1024, kind: 'ZIP archive'), '636 KB · ZIP Archive');
      expect(completedDetailLine(kind: 'JPEG image'), 'JPEG Image');
    });

    testWidgets('expanded shows icon, name and a Show in Finder button that reveals the path and restarts the clock', (
      tester,
    ) async {
      var pressed = 0;
      final a = buildDownloadCompleteActivity(
        name: 'report.pdf',
        operation: TransferOperation.downloading,
        path: '/Users/me/Downloads/report.pdf',
        onControlPressed: () => pressed++,
      );
      await pump(tester, (c) => a.expandedBuilder(c, LifecycleState.expanded), width: 360, height: 136);

      expect(find.text('report.pdf'), findsOneWidget);
      expect(find.byKey(const ValueKey('download-file-icon-report.pdf')), findsOneWidget);
      expect(find.text('Show in Finder'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('download-show-in-finder')));
      await tester.pump();

      expect(calls.where((c) => c.method == 'reveal').map((c) => c.arguments), ['/Users/me/Downloads/report.pdf']);
      expect(pressed, 1);
      expect(tester.takeException(), isNull);
    });

    testWidgets('pressing Show in Finder ends the card a moment later, not at once', (tester) async {
      var revealed = 0;
      final a = buildDownloadCompleteActivity(
        name: 'report.pdf',
        operation: TransferOperation.downloading,
        path: '/Users/me/Downloads/report.pdf',
        onRevealed: () => revealed++,
      );
      await pump(tester, (c) => a.expandedBuilder(c, LifecycleState.expanded), width: 360, height: 136);

      await tester.tap(find.byKey(const ValueKey('download-show-in-finder')));
      await tester.pump(const Duration(milliseconds: 300));
      expect(revealed, 0, reason: 'the press has time to register first');
      await tester.pump(const Duration(milliseconds: 400));
      expect(revealed, 1, reason: 'then the user has gone to Finder, so the card is done');
    });

    testWidgets('no button when native could not say where the file went', (tester) async {
      final a = buildDownloadCompleteActivity(name: 'x.bin', operation: TransferOperation.downloading);
      await pump(tester, (c) => a.expandedBuilder(c, LifecycleState.expanded), width: 360, height: 136);
      expect(find.text('Show in Finder'), findsNothing);
    });

    testWidgets('long names do not overflow in either view', (tester) async {
      const longName = 'An extremely long file name that will never fit anywhere in the island at all, ever.tar.gz';
      final a = buildDownloadCompleteActivity(
        name: longName,
        operation: TransferOperation.downloading,
        path: '/x/$longName',
      );
      await pump(tester, (c) => a.collapsedBuilder(c, LifecycleState.collapsed), width: 253, height: 41);
      expect(tester.takeException(), isNull);
      await pump(tester, (c) => a.expandedBuilder(c, LifecycleState.expanded), width: 360, height: 136);
      expect(tester.takeException(), isNull);
    });
  });
}
