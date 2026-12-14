import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Why a screenshot left the pill before its time was up (native tells Dart; a pill that simply ran
/// out of time has no reason, the stack removed it).
enum ScreenshotGoneReason {
  /// It was dragged out and dropped into another app.
  draggedOut,

  /// It was dropped back on the island: the pill's copy is deleted.
  deleted,
}

/// How a screenshot is leaving the pill, for the short closing beat the pill plays first.
enum ScreenshotExit { none, draggedOut, deleted }

/// One reading of the screenshot the pill is holding, from ScreenshotChannel.swift: complete each
/// time, nothing to diff.
@immutable
class ScreenshotSnapshot {
  const ScreenshotSnapshot.none({this.reason})
    : isNone = true,
      name = '',
      width = 0,
      height = 0,
      thumbnailPng = null,
      isDragging = false,
      pendingDelete = false,
      exit = ScreenshotExit.none;

  const ScreenshotSnapshot.shown({
    required this.name,
    required this.width,
    required this.height,
    this.thumbnailPng,
    this.isDragging = false,
    this.pendingDelete = false,
    this.exit = ScreenshotExit.none,
  }) : isNone = false,
       reason = null;

  /// This screenshot as it leaves: a check for a successful drag-out, the bin closing for a delete.
  ScreenshotSnapshot leaving(ScreenshotExit how) => ScreenshotSnapshot.shown(
    name: name,
    width: width,
    height: height,
    thumbnailPng: thumbnailPng,
    pendingDelete: how == ScreenshotExit.deleted,
    exit: how,
  );

  final bool isNone;

  /// The file's name without its extension ("Screenshot 2026-12-14 at 10.25.42").
  final String name;
  final int width;
  final int height;

  /// A small PNG of the screenshot.
  final Uint8List? thumbnailPng;

  /// A drag-out is in flight (the pill keeps its place until it ends).
  final bool isDragging;

  /// The drag is back over the island: letting go deletes the pill's copy.
  final bool pendingDelete;

  /// The closing beat this reading is (see [leaving]); none for a live screenshot.
  final ScreenshotExit exit;

  /// Only on a [none] that followed a drag-out or a delete.
  final ScreenshotGoneReason? reason;

  /// "Screenshot 2026-12-14 at 10.25.42" is long for a pill; the date is not what anyone wants to read.
  String get shortName {
    final match = RegExp(r'^Screenshot .* at (\d{1,2}\.\d{2}\.\d{2})').firstMatch(name);
    return match == null ? name : 'Screenshot ${match.group(1)}';
  }

  String get dimensions => '$width × $height';
}

class ScreenshotProvider {
  ScreenshotProvider._();

  static const EventChannel _channel = EventChannel('islandia/screenshot/updates');

  static Stream<ScreenshotSnapshot> get updates {
    return _channel.receiveBroadcastStream().map((event) {
      final map = (event as Map).cast<String, Object?>();
      if (map['state'] != 'shown') {
        final reason = ScreenshotGoneReason.values.where((r) => r.name == map['reason']).firstOrNull;
        return ScreenshotSnapshot.none(reason: reason);
      }
      final thumbnail = map['thumbnailPng'];
      return ScreenshotSnapshot.shown(
        name: map['name'] as String? ?? 'Screenshot',
        width: (map['width'] as num?)?.toInt() ?? 0,
        height: (map['height'] as num?)?.toInt() ?? 0,
        thumbnailPng: thumbnail is Uint8List ? thumbnail : null,
        isDragging: map['isDragging'] as bool? ?? false,
        pendingDelete: map['pendingDelete'] as bool? ?? false,
      );
    }).handleError((Object _) {});
  }
}

/// Commands to the native side.
class ScreenshotControl {
  ScreenshotControl._();

  static const MethodChannel _channel = MethodChannel('islandia/screenshot/control');

  /// Turns a press-and-drag on the pill into a real file drag of the screenshot.
  static Future<void> startDragOut() => _channel.invokeMethod('startDragOut');

  /// Finder's own icon as a PNG, for the Show in Finder button (null if it cannot be had).
  static Future<Uint8List?> finderIcon() async {
    try {
      final data = await _channel.invokeMethod<Uint8List>('finderIcon');
      return data;
    } catch (_) {
      return null;
    }
  }

  /// Selects the screenshot, where macOS saved it, in Finder.
  static Future<void> reveal() => _channel.invokeMethod('reveal');

  /// The pill is done with the screenshot (its time ran out): delete the copy.
  static Future<void> clear() => _channel.invokeMethod('clear');

  /// A screen capture just began: look in the screenshot folder for the picture it leaves.
  static Future<void> lookForNew() => _channel.invokeMethod('lookForNew');

  /// Debug builds only: act as if the image at [path] was just screenshotted.
  static Future<void> ingest(String path) => _channel.invokeMethod('ingest', path);
}
