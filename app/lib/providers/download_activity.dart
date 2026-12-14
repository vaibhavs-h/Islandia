import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../engine/activity.dart';
import '../shell/motion_widgets.dart';
import 'byte_size_format.dart';
import 'download_provider.dart';

/// "less than a minute", "3 min left" — deliberately coarse; a second-
/// accurate countdown on a transfer whose speed keeps changing would just
/// flicker. Null in, null out: most publishers don't estimate at all.
String? formatTimeRemaining(double? seconds) {
  if (seconds == null || seconds.isNaN || seconds.isInfinite || seconds < 0) return null;
  if (seconds < 60) return 'less than a minute left';
  final minutes = (seconds / 60).round();
  if (minutes < 60) return '$minutes min left';
  final hours = minutes ~/ 60;
  final rest = minutes % 60;
  return rest == 0 ? '$hours hr left' : '$hours hr $rest min left';
}

String _verb(TransferOperation operation) {
  return switch (operation) {
    TransferOperation.downloading => 'Downloading',
    TransferOperation.receiving => 'Receiving',
    TransferOperation.copying => 'Copying',
    TransferOperation.uploading => 'Uploading',
    TransferOperation.decompressing => 'Extracting',
    TransferOperation.compressing => 'Compressing',
    TransferOperation.duplicating => 'Duplicating',
    TransferOperation.other => 'Transferring',
  };
}

IconData _icon(TransferOperation operation) {
  return switch (operation) {
    TransferOperation.downloading || TransferOperation.receiving => Icons.arrow_downward,
    TransferOperation.uploading => Icons.arrow_upward,
    TransferOperation.copying || TransferOperation.duplicating => Icons.copy_all,
    TransferOperation.decompressing || TransferOperation.compressing => Icons.folder_zip,
    TransferOperation.other => Icons.swap_vert,
  };
}

/// The overall fraction across [transfers] — a plain mean of the ones
/// that report a real total, so one stalled/indeterminate transfer can't
/// freeze the bar. Null when nothing has a determinate fraction.
double? overallFraction(List<DownloadTransfer> transfers) {
  final known = transfers.where((t) => !t.isIndeterminate).toList();
  if (known.isEmpty) return null;
  return known.fold<double>(0, (sum, t) => sum + t.fraction) / known.length;
}

/// Live file transfers (§05, Phase 4). Stays on screen for as long as
/// anything is transferring — so unlike the other `alert`-tier activities
/// it's neither transient nor auto-dismissed; island_shell.dart removes it
/// when native reports an empty list. It's the same slot for one transfer
/// or five: the island never shows two activities side by side, so more
/// than one collapses into a single combined summary (without pause/cancel
/// buttons — those need one specific transfer to act on).
///
/// [onControlPressed] lets the shell restart its auto-collapse countdown
/// when a button is pressed, same as Now Playing's controls.
Activity buildDownloadActivity(List<DownloadTransfer> transfers, {VoidCallback? onControlPressed}) {
  assert(transfers.isNotEmpty);
  return Activity(
    id: 'downloads',
    priority: ActivityPriority.alert,
    collapsedBuilder: (context, state) =>
        _DownloadContent(transfers: transfers, expanded: false, onControlPressed: onControlPressed),
    expandedBuilder: (context, state) =>
        _DownloadContent(transfers: transfers, expanded: true, onControlPressed: onControlPressed),
  );
}

int _downloadCompleteSequence = 0;

/// The completed phase (§05, Phase 4) — shown when a transfer finishes: the
/// file's icon and name, and in the expanded card a "Show in Finder"
/// button. Ages out after 5s via the engine's own timeout; the shell
/// re-registers this same object to restart that clock whenever the user
/// opens the card or presses the button (see
/// island_shell.dart's `_touchDownloadCards`). Unique id per call so
/// back-to-back completions read as distinct arrivals.
Activity buildDownloadCompleteActivity({
  required String name,
  required TransferOperation operation,
  String? path,
  int? sizeBytes,
  String? kind,
  VoidCallback? onControlPressed,
  VoidCallback? onRevealed,
}) {
  _downloadCompleteSequence++;
  return Activity(
    id: 'download-complete-$_downloadCompleteSequence',
    priority: ActivityPriority.alert,
    isTransient: true,
    autoDismissAfter: downloadCompleteDuration,
    collapsedBuilder: (context, state) => _DownloadCompleteContent(
      name: name,
      operation: operation,
      path: path,
      sizeBytes: sizeBytes,
      kind: kind,
      expanded: false,
      onControlPressed: onControlPressed,
      onRevealed: onRevealed,
    ),
    expandedBuilder: (context, state) => _DownloadCompleteContent(
      name: name,
      operation: operation,
      path: path,
      sizeBytes: sizeBytes,
      kind: kind,
      expanded: true,
      onControlPressed: onControlPressed,
      onRevealed: onRevealed,
    ),
  );
}

/// How long the completed card stays before returning to whatever's next
/// (dashboard, or Now Playing if it's active).
const Duration downloadCompleteDuration = Duration(seconds: 5);

/// Eases [value] toward each new target over roughly the time the last
/// update took to arrive, instead of jumping. Publishers update in whatever
/// steps they like — a browser reporting 5%, then 10% — and rendering those
/// raw looks like skipped numbers. Gliding between them counts through
/// every percent in between, and keeps the bar moving continuously. The
/// number shown trails the latest real value slightly; it never gets ahead
/// of it, so it can't claim more than has actually been reported.
class _SmoothValue extends StatefulWidget {
  const _SmoothValue({required this.value, required this.builder});

  final double value;
  final Widget Function(double value) builder;

  @override
  State<_SmoothValue> createState() => _SmoothValueState();
}

class _SmoothValueState extends State<_SmoothValue> {
  Duration _duration = const Duration(milliseconds: 300);
  DateTime _lastChange = DateTime.now();

  @override
  void didUpdateWidget(_SmoothValue oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value) {
      final now = DateTime.now();
      final sinceLast = now.difference(_lastChange);
      _lastChange = now;
      _duration = Duration(milliseconds: sinceLast.inMilliseconds.clamp(250, 1500));
    }
  }

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: widget.value),
      duration: _duration,
      curve: Curves.linear,
      builder: (context, value, _) => widget.builder(value),
    );
  }
}

/// Whole percent, rounded *down* — 99.6% must read 99%, never 100%, which
/// is reserved for actually finished.
int _percent(double fraction) => (fraction * 100 + 1e-9).floor().clamp(0, 100);

class _DownloadContent extends StatelessWidget {
  const _DownloadContent({required this.transfers, required this.expanded, required this.onControlPressed});

  final List<DownloadTransfer> transfers;
  final bool expanded;
  final VoidCallback? onControlPressed;

  @override
  Widget build(BuildContext context) {
    final multiple = transfers.length > 1;
    final primary = transfers.first;
    final fraction = multiple ? overallFraction(transfers) : (primary.isIndeterminate ? null : primary.fraction);
    final title = multiple ? '${transfers.length} transfers' : primary.name;
    if (fraction == null) return _body(title, null, multiple, primary);
    return _SmoothValue(value: fraction, builder: (smooth) => _body(title, smooth, multiple, primary));
  }

  Widget _body(String title, double? fraction, bool multiple, DownloadTransfer primary) {
    return expanded ? _expanded(title, fraction, multiple, primary) : _collapsed(title, fraction, multiple, primary);
  }

  Widget _collapsed(String title, double? fraction, bool multiple, DownloadTransfer primary) {
    final paused = !multiple && primary.isPaused;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Semantics(
        label:
            '$title, ${paused
                ? 'paused'
                : fraction == null
                ? 'in progress'
                : '${_percent(fraction)} percent'}.',
        excludeSemantics: true,
        liveRegion: true,
        // Laid out like Now Playing: the file's icon alone on the left, and
        // everything else (name, percent, bar) stacked in the column to its
        // right — the bar sits under the text only, never under the icon.
        // Paused is conveyed by the dimmed bar and the expanded view's
        // "Paused" label.
        child: Row(
          children: [
            _FileIcon(
              fileName: multiple ? '' : primary.name,
              fallback: multiple ? Icons.swap_vert : _icon(primary.operation),
              size: 28,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          title,
                          style: const TextStyle(color: Colors.white, fontSize: 14),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (fraction != null) ...[
                        const SizedBox(width: 8),
                        Text(
                          '${_percent(fraction)}%',
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 14,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 5),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(2),
                    child: LinearProgressIndicator(
                      key: const ValueKey('download-bar-collapsed'),
                      value: fraction,
                      minHeight: 3,
                      color: paused ? Colors.white54 : Colors.white,
                      backgroundColor: Colors.white24,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _expanded(String title, double? fraction, bool multiple, DownloadTransfer primary) {
    final paused = !multiple && primary.isPaused;
    final left = multiple ? transfers.map((t) => t.name).join(', ') : _sizeLine(primary, fraction);
    final rightParts = <String>[
      if (paused) 'Paused' else ?(multiple ? null : formatTimeRemaining(primary.secondsRemaining)),
      if (fraction != null) '${_percent(fraction)}%',
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      // No excludeSemantics here (unlike the collapsed view) — it would
      // swallow the pause/resume/cancel buttons' own labels, leaving them
      // unreachable to VoiceOver.
      child: Semantics(
        label: '${multiple ? 'Transferring' : _verb(primary.operation)} $title.',
        liveRegion: true,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                StagedIcon(
                  child: _FileIcon(
                    fileName: multiple ? '' : primary.name,
                    fallback: multiple ? Icons.swap_vert : _icon(primary.operation),
                    size: 40,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: StagedText(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          multiple ? 'Transferring' : _verb(primary.operation),
                          style: const TextStyle(color: Colors.white60, fontSize: 12),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          title,
                          style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                ),
                if (!multiple) ..._buttons(primary),
              ],
            ),
            const SizedBox(height: 12),
            StagedControls(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: LinearProgressIndicator(
                  key: const ValueKey('download-bar'),
                  value: fraction,
                  minHeight: 6,
                  color: paused ? Colors.white54 : Colors.white,
                  backgroundColor: Colors.white24,
                ),
              ),
            ),
            const SizedBox(height: 8),
            StagedControls(
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      left,
                      style: const TextStyle(color: Colors.white70, fontSize: 13),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (rightParts.isNotEmpty)
                    Text(
                      rightParts.join(' · '),
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 13,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _buttons(DownloadTransfer t) {
    return [
      if (t.isPausable) ...[
        const SizedBox(width: 8),
        StagedControls(
          child: PressFeedback(
            borderRadius: BorderRadius.circular(15),
            child: _RoundButton(
              key: const ValueKey('download-pause-resume'),
              icon: t.isPaused ? Icons.play_arrow_rounded : Icons.pause_rounded,
              label: t.isPaused ? 'Resume download' : 'Pause download',
              onTap: () {
                (t.isPaused ? DownloadControl.resume(t.id) : DownloadControl.pause(t.id));
                onControlPressed?.call();
              },
            ),
          ),
        ),
      ],
      if (t.isCancellable) ...[
        const SizedBox(width: 8),
        StagedControls(
          child: PressFeedback(
            borderRadius: BorderRadius.circular(15),
            child: _RoundButton(
              key: const ValueKey('download-cancel'),
              icon: Icons.close_rounded,
              label: 'Cancel download',
              onTap: () {
                DownloadControl.cancel(t.id);
                onControlPressed?.call();
              },
            ),
          ),
        ),
      ],
    ];
  }

  /// "4.0 MB of 9.5 MB" — computed from the *smoothed* fraction so the size
  /// ticks up in step with the percentage and bar, not ahead of or behind
  /// them. Falls back to a plain note when the publisher's units aren't
  /// trustworthy as bytes (see DownloadTransfer.hasByteSizes).
  String _sizeLine(DownloadTransfer t, double? smoothFraction) {
    if (t.hasByteSizes) {
      final total = t.totalUnits!;
      final done = ((smoothFraction ?? t.fraction) * total).round().clamp(0, total);
      return '${formatByteSize(done)} of ${formatByteSize(total)}';
    }
    return t.isIndeterminate ? 'Size unknown' : '';
  }
}

/// The Finder file-type icon for the file being transferred — the real
/// file doesn't exist at its final name yet, so this goes by extension.
/// Falls back to a plain glyph until (or unless) the icon loads.
class _FileIcon extends StatelessWidget {
  const _FileIcon({required this.fileName, required this.fallback, required this.size});

  final String fileName;
  final IconData fallback;
  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: fileName.isEmpty
          ? Icon(fallback, color: Colors.white70, size: size * 0.7)
          : FutureBuilder<Uint8List?>(
              key: ValueKey('download-file-icon-$fileName'),
              future: DownloadControl.fileIcon(fileName),
              builder: (context, snapshot) {
                final bytes = snapshot.data;
                if (bytes == null) return Icon(fallback, color: Colors.white70, size: size * 0.7);
                return Image.memory(bytes, width: size, height: size, gaplessPlayback: true);
              },
            ),
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({super.key, required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: Colors.white12,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: Icon(icon, color: Colors.white, size: 18),
          ),
        ),
      ),
    );
  }
}

/// "Download Complete", "Copy Complete"… — the completed card's headline.
String completeHeadline(TransferOperation operation) {
  return switch (operation) {
    TransferOperation.downloading || TransferOperation.receiving => 'Download Complete',
    TransferOperation.copying || TransferOperation.duplicating => 'Copy Complete',
    TransferOperation.uploading => 'Upload Complete',
    TransferOperation.decompressing => 'Extraction Complete',
    TransferOperation.compressing => 'Compression Complete',
    TransferOperation.other => 'Transfer Complete',
  };
}

/// "636 KB", "1.7 MB" — Finder's own style: whole kilobytes, one decimal from
/// megabytes up (formatByteSize's decimal KB reads fussy on a small file).
String completedSizeText(int bytes) {
  if (bytes >= 1024 && bytes < 1024 * 1024) return '${(bytes / 1024).round()} KB';
  return formatByteSize(bytes);
}

/// "636 KB · ZIP Archive" — whichever of the two native could determine.
/// (No "Just now": the card is live-only and never shown again, so it
/// would always say the same thing.)
String? completedDetailLine({int? sizeBytes, String? kind}) {
  final parts = <String>[
    if (sizeBytes != null) completedSizeText(sizeBytes),
    if (kind != null && kind.isNotEmpty) _titleCase(kind),
  ];
  return parts.isEmpty ? null : parts.join(' · ');
}

/// "ZIP archive" -> "ZIP Archive": macOS words some kinds in sentence case
/// ("JPEG image"); the card capitalizes every word for a consistent look.
/// Only each word's first letter changes, so "PDF" and "iCloud" stay intact.
String _titleCase(String text) {
  return text.split(' ').map((w) => w.isEmpty ? w : w[0].toUpperCase() + w.substring(1)).join(' ');
}

const Color _completeGreen = Color(0xFF30D158);

class _DownloadCompleteContent extends StatelessWidget {
  const _DownloadCompleteContent({
    required this.name,
    required this.operation,
    required this.path,
    required this.sizeBytes,
    required this.kind,
    required this.expanded,
    required this.onControlPressed,
    this.onRevealed,
  });

  final String name;
  final TransferOperation operation;
  final String? path;
  final int? sizeBytes;
  final String? kind;
  final bool expanded;
  final VoidCallback? onControlPressed;

  /// Called a moment after Show in Finder is pressed: the user has gone to Finder, so the card is done.
  final VoidCallback? onRevealed;

  @override
  Widget build(BuildContext context) {
    return expanded ? _expanded() : _collapsed();
  }

  Widget _headline(double fontSize) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Pops in with a touch of overshoot while the tick draws on — the
        // shared "this succeeded" moment (see CheckPop).
        CheckPop(size: fontSize + 2, circleColor: _completeGreen, checkColor: Colors.black),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            completeHeadline(operation),
            style: TextStyle(color: _completeGreen, fontSize: fontSize, fontWeight: FontWeight.w500),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }

  Widget _collapsed() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Semantics(
        label: '${completeHeadline(operation)}. $name.',
        excludeSemantics: true,
        liveRegion: true,
        child: Row(
          children: [
            _FileIcon(fileName: name, fallback: _icon(operation), size: 26),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _headline(11),
                  Text(
                    name,
                    style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _expanded() {
    final detail = completedDetailLine(sizeBytes: sizeBytes, kind: kind);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      // No excludeSemantics: it would hide the button's own label.
      child: Semantics(
        label: '${completeHeadline(operation)}. $name.',
        liveRegion: true,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Row(
              children: [
                // The file's icon with a green check badge on its corner.
                StagedIcon(
                  child: SizedBox(
                    width: 52,
                    height: 48,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Positioned(
                          left: 0,
                          top: 0,
                          child: _FileIcon(fileName: name, fallback: _icon(operation), size: 44),
                        ),
                        Positioned(
                          right: 0,
                          bottom: 0,
                          child: CheckPop(
                            key: const ValueKey('download-complete-badge'),
                            size: 20,
                            circleColor: _completeGreen,
                            checkColor: Colors.white,
                            border: Border.all(color: Colors.black, width: 2),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: StagedText(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _headline(12),
                        const SizedBox(height: 1),
                        Text(
                          name,
                          style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w600),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        if (detail != null)
                          Text(
                            detail,
                            style: const TextStyle(color: Colors.white60, fontSize: 12),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            if (path != null) ...[
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: StagedControls(
                  child: Semantics(
                    button: true,
                    label: 'Show in Finder',
                    excludeSemantics: true,
                    onTap: _reveal,
                    child: PressFeedback(
                      borderRadius: BorderRadius.circular(9),
                      child: Material(
                        color: Colors.white12,
                        borderRadius: BorderRadius.circular(9),
                        child: InkWell(
                          key: const ValueKey('download-show-in-finder'),
                          borderRadius: BorderRadius.circular(9),
                          onTap: _reveal,
                          child: const Padding(
                            padding: EdgeInsets.symmetric(vertical: 8),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                _FinderIcon(),
                                SizedBox(width: 8),
                                Text(
                                  'Show in Finder',
                                  style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w600),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  void _reveal() {
    final p = path;
    if (p != null) DownloadControl.reveal(p);
    // Counts as an interaction: the shell restarts the card's 5s clock.
    onControlPressed?.call();
    // Then the card goes, shortly after the press has registered.
    final done = onRevealed;
    if (done != null) Future<void>.delayed(const Duration(milliseconds: 600), done);
  }
}

/// Finder's own app icon, as on the Show in Finder button — a plain folder
/// glyph until (or unless) the real one loads.
class _FinderIcon extends StatelessWidget {
  const _FinderIcon();

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 20,
      height: 20,
      child: FutureBuilder<Uint8List?>(
        future: DownloadControl.finderIcon(),
        builder: (context, snapshot) {
          final bytes = snapshot.data;
          if (bytes == null) return const Icon(Icons.folder_open_rounded, color: Colors.white, size: 18);
          return Image.memory(bytes, width: 20, height: 20, gaplessPlayback: true);
        },
      ),
    );
  }
}
