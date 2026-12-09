import 'package:flutter_test/flutter_test.dart';
import 'package:islandia/providers/download_provider.dart';

void main() {
  group('parseDownloadEvent', () {
    test('parses an active list with full detail', () {
      final event = parseDownloadEvent({
        'type': 'active',
        'transfers': [
          {
            'id': '1',
            'name': 'movie.mp4',
            'operation': 'downloading',
            'indeterminate': false,
            'fraction': 0.42,
            'completedUnits': 4200000,
            'totalUnits': 10000000,
            'secondsRemaining': 95.0,
            'isPausable': true,
            'isPaused': true,
            'isCancellable': true,
          },
        ],
      });

      expect(event, isA<DownloadsActive>());
      final t = (event as DownloadsActive).transfers.single;
      expect(t.name, 'movie.mp4');
      expect(t.operation, TransferOperation.downloading);
      expect(t.fraction, 0.42);
      expect(t.isIndeterminate, isFalse);
      expect(t.completedUnits, 4200000);
      expect(t.secondsRemaining, 95.0);
      expect(t.hasByteSizes, isTrue);
      expect((t.isPausable, t.isPaused, t.isCancellable), (true, true, true));
    });

    test('pause/cancel capability defaults to unsupported when not published', () {
      final event = parseDownloadEvent({
        'type': 'active',
        'transfers': [
          {'id': '1', 'name': 'x', 'fraction': 0.1},
        ],
      });
      final t = (event as DownloadsActive).transfers.single;
      expect((t.isPausable, t.isPaused, t.isCancellable), (false, false, false));
    });

    test('an empty active list is a valid "nothing transferring" signal', () {
      final event = parseDownloadEvent({'type': 'active', 'transfers': <Object>[]});
      expect((event as DownloadsActive).transfers, isEmpty);
    });

    test('an unknown operation falls back to other, and fraction is clamped', () {
      final event = parseDownloadEvent({
        'type': 'active',
        'transfers': [
          {'id': '1', 'name': 'x', 'operation': 'teleporting', 'indeterminate': false, 'fraction': 1.7},
        ],
      });
      final t = (event as DownloadsActive).transfers.single;
      expect(t.operation, TransferOperation.other);
      expect(t.fraction, 1.0);
    });

    test('rows missing an id or name are skipped, not fatal', () {
      final event = parseDownloadEvent({
        'type': 'active',
        'transfers': [
          {'name': 'no-id'},
          {'id': '2', 'name': 'ok', 'fraction': 0.1},
        ],
      });
      expect((event as DownloadsActive).transfers.map((t) => t.name), ['ok']);
    });

    test('parses finished events, defaulting completed to false', () {
      final done = parseDownloadEvent({
        'type': 'finished',
        'name': 'a.zip',
        'operation': 'copying',
        'completed': true,
        'path': '/Users/me/Downloads/a.zip',
        'sizeBytes': 651264,
        'kind': 'ZIP Archive',
      });
      expect((done as DownloadFinished).completed, isTrue);
      expect(done.operation, TransferOperation.copying);
      expect(done.path, '/Users/me/Downloads/a.zip');
      expect(done.sizeBytes, 651264);
      expect(done.kind, 'ZIP Archive');

      final cancelled = parseDownloadEvent({'type': 'finished', 'name': 'a.zip'});
      expect((cancelled as DownloadFinished).completed, isFalse);
    });

    test('garbage returns null rather than throwing', () {
      expect(parseDownloadEvent(null), isNull);
      expect(parseDownloadEvent('nope'), isNull);
      expect(parseDownloadEvent({'type': 'mystery'}), isNull);
      expect(parseDownloadEvent({'type': 'active', 'transfers': 'x'}), isNull);
      expect(parseDownloadEvent({'type': 'finished'}), isNull);
    });
  });

  group('DownloadTransfer.hasByteSizes', () {
    DownloadTransfer make({int? total = 10000, int? done = 5000, bool indeterminate = false, TransferOperation op = TransferOperation.downloading}) {
      return DownloadTransfer(
        id: '1',
        name: 'f',
        operation: op,
        fraction: 0.5,
        isIndeterminate: indeterminate,
        completedUnits: done,
        totalUnits: total,
      );
    }

    test('true for a byte-moving operation with a plausible total', () => expect(make().hasByteSizes, isTrue));
    test('false when indeterminate', () => expect(make(indeterminate: true).hasByteSizes, isFalse));
    test('false for a tiny total that looks like a 0-100 percent count', () => expect(make(total: 100, done: 50).hasByteSizes, isFalse));
    test('false for extract/compress, whose units are not bytes', () {
      expect(make(op: TransferOperation.decompressing).hasByteSizes, isFalse);
    });
  });
}
