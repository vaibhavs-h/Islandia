import 'package:flutter/services.dart';

enum TransferOperation { downloading, receiving, copying, uploading, decompressing, compressing, duplicating, other }

/// One in-flight file transfer — see DownloadProgressChannel.swift for
/// where this comes from (a subscribed, file-backed NSProgress).
class DownloadTransfer {
  const DownloadTransfer({
    required this.id,
    required this.name,
    required this.operation,
    required this.fraction,
    required this.isIndeterminate,
    this.completedUnits,
    this.totalUnits,
    this.secondsRemaining,
    this.isPausable = false,
    this.isPaused = false,
    this.isCancellable = false,
  });

  final String id;

  /// The real file's name — partial-file suffixes like `.crdownload` are
  /// already stripped natively.
  final String name;
  final TransferOperation operation;

  /// 0..1. Meaningless while [isIndeterminate].
  final double fraction;

  /// True when the sender hasn't published a total (some servers don't
  /// send a Content-Length) — show a busy bar, not a percentage.
  final bool isIndeterminate;

  /// The publisher's own units. For downloads and copies these are bytes,
  /// but that's the publisher's choice, not guaranteed — see
  /// [hasByteSizes] before showing them as a size.
  final int? completedUnits;
  final int? totalUnits;
  final double? secondsRemaining;

  /// What the publishing app lets us do to this transfer — Dart only
  /// shows a button for what's actually supported (an app that never
  /// registered a pause handler simply ignores a pause request).
  final bool isPausable;
  final bool isPaused;
  final bool isCancellable;

  /// Whether [completedUnits]/[totalUnits] are safe to show as file sizes.
  /// A publisher can count anything (items, percent), so this only trusts
  /// them for the operations that move bytes, and only for a total big
  /// enough that a 0-100 "percent" style count can't pass for a size.
  bool get hasByteSizes {
    final total = totalUnits;
    if (isIndeterminate || total == null || completedUnits == null || total < 4096) return false;
    return switch (operation) {
      TransferOperation.downloading ||
      TransferOperation.receiving ||
      TransferOperation.copying ||
      TransferOperation.uploading ||
      TransferOperation.duplicating => true,
      _ => false,
    };
  }
}

sealed class DownloadEvent {
  const DownloadEvent();
}

/// The complete current list of in-flight transfers — replaces the last
/// one wholesale. An empty list means nothing is transferring anymore.
class DownloadsActive extends DownloadEvent {
  const DownloadsActive(this.transfers);
  final List<DownloadTransfer> transfers;
}

/// A transfer ended. [completed] is false for a cancelled or failed one —
/// no "Download complete" should be announced for those.
class DownloadFinished extends DownloadEvent {
  const DownloadFinished({required this.name, required this.operation, required this.completed, this.path, this.sizeBytes, this.kind});
  final String name;

  /// Where the finished file lives — what "Show in Finder" reveals. Null
  /// only if native couldn't tell.
  final String? path;

  /// The finished file's size and Finder-style kind ("ZIP Archive") for
  /// the completed card's detail line — either may be missing.
  final int? sizeBytes;
  final String? kind;
  final TransferOperation operation;
  final bool completed;
}

/// Parses one native event map. Public so the wire format is unit-testable
/// (Dart privacy is per-file). Returns null for anything unrecognised
/// rather than throwing — same "silence, never a crash" convention as
/// every other provider.
DownloadEvent? parseDownloadEvent(Object? raw) {
  if (raw is! Map) return null;
  final map = raw.cast<Object?, Object?>();
  switch (map['type']) {
    case 'active':
      final rows = map['transfers'];
      if (rows is! List) return null;
      final transfers = <DownloadTransfer>[];
      for (final row in rows) {
        if (row is! Map) continue;
        final m = row.cast<Object?, Object?>();
        final id = m['id'];
        final name = m['name'];
        if (id is! String || name is! String) continue;
        transfers.add(
          DownloadTransfer(
            id: id,
            name: name,
            operation: TransferOperation.values.firstWhere(
              (o) => o.name == m['operation'],
              orElse: () => TransferOperation.other,
            ),
            fraction: ((m['fraction'] as num?)?.toDouble() ?? 0).clamp(0.0, 1.0),
            isIndeterminate: m['indeterminate'] as bool? ?? false,
            completedUnits: (m['completedUnits'] as num?)?.toInt(),
            totalUnits: (m['totalUnits'] as num?)?.toInt(),
            secondsRemaining: (m['secondsRemaining'] as num?)?.toDouble(),
            isPausable: m['isPausable'] as bool? ?? false,
            isPaused: m['isPaused'] as bool? ?? false,
            isCancellable: m['isCancellable'] as bool? ?? false,
          ),
        );
      }
      return DownloadsActive(transfers);
    case 'finished':
      final name = map['name'];
      if (name is! String) return null;
      return DownloadFinished(
        name: name,
        operation: TransferOperation.values.firstWhere((o) => o.name == map['operation'], orElse: () => TransferOperation.other),
        completed: map['completed'] as bool? ?? false,
        path: map['path'] as String?,
        sizeBytes: (map['sizeBytes'] as num?)?.toInt(),
        kind: map['kind'] as String?,
      );
    default:
      return null;
  }
}

/// Live download / file-transfer progress for ~/Downloads (§05, Phase 4).
/// Native already hands over the full current state on every change.
class DownloadProvider {
  DownloadProvider._();

  static const EventChannel _channel = EventChannel('islandia/downloads/updates');

  static Stream<DownloadEvent> get updates {
    return _channel
        .receiveBroadcastStream()
        .map(parseDownloadEvent)
        .where((event) => event != null)
        .cast<DownloadEvent>()
        .handleError((Object _) {});
  }
}

/// Dart-initiated commands, mirroring ShelfControl's split between the
/// state-streaming EventChannel above and this command MethodChannel.
class DownloadControl {
  DownloadControl._();

  static const MethodChannel _channel = MethodChannel('islandia/downloads/control');

  static Future<void> pause(String id) => _invoke('pause', id);
  static Future<void> resume(String id) => _invoke('resume', id);
  static Future<void> cancel(String id) => _invoke('cancel', id);

  /// Reveals the finished file in Finder (or its folder, if it has moved).
  static Future<void> reveal(String path) => _invoke('reveal', path);

  static Future<void> _invoke(String method, String id) async {
    try {
      await _channel.invokeMethod<void>(method, id);
    } catch (_) {
      // Nothing useful to do if the transfer already ended — the next
      // snapshot simply won't contain it.
    }
  }

  static Future<Uint8List?>? _finderIcon;

  /// Finder's own app icon, for the Show in Finder button (cached).
  static Future<Uint8List?> finderIcon() {
    return _finderIcon ??= () async {
      try {
        return await _channel.invokeMethod<Uint8List>('finderIcon');
      } catch (_) {
        return null;
      }
    }();
  }

  static final Map<String, Future<Uint8List?>> _iconCache = {};

  /// The Finder file-type icon for [fileName]'s extension (PNG), cached per
  /// extension — null if it can't be produced, in which case callers fall
  /// back to a plain glyph.
  static Future<Uint8List?> fileIcon(String fileName) {
    final dot = fileName.lastIndexOf('.');
    final extension = dot == -1 ? '' : fileName.substring(dot + 1).toLowerCase();
    return _iconCache.putIfAbsent(extension, () async {
      try {
        return await _channel.invokeMethod<Uint8List>('fileIcon', extension);
      } catch (_) {
        return null;
      }
    });
  }
}
