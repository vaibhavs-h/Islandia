import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../engine/activity.dart';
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

String _pastTense(TransferOperation operation) {
  return switch (operation) {
    TransferOperation.downloading => 'downloaded',
    TransferOperation.receiving => 'received',
    TransferOperation.copying => 'copied',
    TransferOperation.uploading => 'uploaded',
    TransferOperation.decompressing => 'extracted',
    TransferOperation.compressing => 'compressed',
    TransferOperation.duplicating => 'duplicated',
    TransferOperation.other => 'finished',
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
    collapsedBuilder: (context, state) => _DownloadContent(transfers: transfers, expanded: false, onControlPressed: onControlPressed),
    expandedBuilder: (context, state) => _DownloadContent(transfers: transfers, expanded: true, onControlPressed: onControlPressed),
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
  VoidCallback? onControlPressed,
}) {
  _downloadCompleteSequence++;
  return Activity(
    id: 'download-complete-$_downloadCompleteSequence',
    priority: ActivityPriority.alert,
    isTransient: true,
    autoDismissAfter: downloadCompleteDuration,
    collapsedBuilder: (context, state) => _DownloadCompleteContent(name: name, operation: operation, path: path, expanded: false, onControlPressed: onControlPressed),
    expandedBuilder: (context, state) => _DownloadCompleteContent(name: name, operation: operation, path: path, expanded: true, onControlPressed: onControlPressed),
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
      padding: const EdgeInsets.symmetric(horizontal: 18),
      child: Semantics(
        label: '$title, ${paused ? 'paused' : fraction == null ? 'in progress' : '${_percent(fraction)} percent'}.',
        excludeSemantics: true,
        liveRegion: true,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Row(
              children: [
                // The file's own type icon, like Now Playing's artwork —
                // the paused state is conveyed by the dimmed bar and the
                // expanded view's "Paused" label instead.
                _FileIcon(
                  fileName: multiple ? '' : primary.name,
                  fallback: multiple ? Icons.swap_vert : _icon(primary.operation),
                  size: 22,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(title, style: const TextStyle(color: Colors.white, fontSize: 14), maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
                if (fraction != null) ...[
                  const SizedBox(width: 8),
                  Text(
                    '${_percent(fraction)}%',
                    style: const TextStyle(color: Colors.white70, fontSize: 14, fontFeatures: [FontFeature.tabularFigures()]),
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
                _FileIcon(
                  fileName: multiple ? '' : primary.name,
                  fallback: multiple ? Icons.swap_vert : _icon(primary.operation),
                  size: 40,
                ),
                const SizedBox(width: 12),
                Expanded(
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
                if (!multiple) ..._buttons(primary),
              ],
            ),
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(
                key: const ValueKey('download-bar'),
                value: fraction,
                minHeight: 6,
                color: paused ? Colors.white54 : Colors.white,
                backgroundColor: Colors.white24,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(left, style: const TextStyle(color: Colors.white70, fontSize: 13), maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
                if (rightParts.isNotEmpty)
                  Text(
                    rightParts.join(' · '),
                    style: const TextStyle(color: Colors.white70, fontSize: 13, fontFeatures: [FontFeature.tabularFigures()]),
                  ),
              ],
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
        _RoundButton(
          key: const ValueKey('download-pause-resume'),
          icon: t.isPaused ? Icons.play_arrow_rounded : Icons.pause_rounded,
          label: t.isPaused ? 'Resume download' : 'Pause download',
          onTap: () {
            (t.isPaused ? DownloadControl.resume(t.id) : DownloadControl.pause(t.id));
            onControlPressed?.call();
          },
        ),
      ],
      if (t.isCancellable) ...[
        const SizedBox(width: 8),
        _RoundButton(
          key: const ValueKey('download-cancel'),
          icon: Icons.close_rounded,
          label: 'Cancel download',
          onTap: () {
            DownloadControl.cancel(t.id);
            onControlPressed?.call();
          },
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
          child: Padding(padding: const EdgeInsets.all(6), child: Icon(icon, color: Colors.white, size: 18)),
        ),
      ),
    );
  }
}

class _DownloadCompleteContent extends StatelessWidget {
  const _DownloadCompleteContent({
    required this.name,
    required this.operation,
    required this.path,
    required this.expanded,
    required this.onControlPressed,
  });

  final String name;
  final TransferOperation operation;
  final String? path;
  final bool expanded;
  final VoidCallback? onControlPressed;

  String get _headline {
    final past = _pastTense(operation);
    return past[0].toUpperCase() + past.substring(1);
  }

  @override
  Widget build(BuildContext context) {
    return expanded ? _expanded() : _collapsed();
  }

  Widget _collapsed() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Semantics(
        label: '$name ${_pastTense(operation)}.',
        excludeSemantics: true,
        liveRegion: true,
        child: Row(
          children: [
            _FileIcon(fileName: name, fallback: _icon(operation), size: 24),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_headline, style: const TextStyle(color: Colors.white60, fontSize: 11), maxLines: 1),
                  Text(name, style: const TextStyle(color: Colors.white, fontSize: 14), maxLines: 1, overflow: TextOverflow.ellipsis),
                ],
              ),
            ),
            const SizedBox(width: 8),
            const Icon(Icons.check_circle, color: Colors.greenAccent, size: 20),
          ],
        ),
      ),
    );
  }

  Widget _expanded() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      // No excludeSemantics: it would hide the button's own label.
      child: Semantics(
        label: '$name ${_pastTense(operation)}.',
        liveRegion: true,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Row(
              children: [
                _FileIcon(fileName: name, fallback: _icon(operation), size: 40),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.check_circle, color: Colors.greenAccent, size: 14),
                          const SizedBox(width: 5),
                          Text(_headline, style: const TextStyle(color: Colors.greenAccent, fontSize: 12)),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        name,
                        style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (path != null) ...[
              const SizedBox(height: 14),
              Semantics(
                button: true,
                label: 'Show in Finder',
                excludeSemantics: true,
                onTap: _reveal,
                child: Material(
                  color: Colors.white12,
                  shape: const StadiumBorder(),
                  child: InkWell(
                    key: const ValueKey('download-show-in-finder'),
                    customBorder: const StadiumBorder(),
                    onTap: _reveal,
                    child: const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.folder_open_rounded, color: Colors.white, size: 16),
                          SizedBox(width: 8),
                          Text('Show in Finder', style: TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w600)),
                        ],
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
  }
}
