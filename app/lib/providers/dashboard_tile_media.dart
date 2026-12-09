import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

import '../shell/motion_widgets.dart';
import 'dashboard_tasks.dart';
import 'now_playing_provider.dart';

const Color _cardFill = Color(0xFF141416);
const Color _chipFill = Color(0xFF1C1C1E);
const Color _secondaryText = Color(0xFFA1A1AA);

/// Now Playing as a dashboard tile: [TileSize.secondary] (a 34 px row, 336 or
/// 268 px wide: artwork, "Title · Artist", previous / play-pause / next, and a
/// read-only 2 px progress bar along the bottom edge). Now Playing is the
/// lowest-priority task so it is never given a larger size; if one is asked
/// for anyway, the same row is centered in a box of that size.
Widget nowPlayingTile(
  NowPlayingTask task,
  TileSize size,
  double width,
  DashboardActions actions,
) {
  final row = _NowPlayingRow(
    snapshot: task.snapshot,
    width: width,
    actions: actions,
  );
  if (size == TileSize.secondary) return row;
  return SizedBox(
    width: width,
    height: size.height,
    child: Center(child: row),
  );
}

/// The collapsed ambient chip: artwork plus a static three-bar glyph when
/// [wide] (40 × 24), artwork only otherwise (26 × 24).
Widget nowPlayingChip(NowPlayingTask task, {required bool wide}) {
  final snapshot = task.snapshot;
  return Semantics(
    label: 'Now playing: ${snapshot.title}',
    excludeSemantics: true,
    child: SizedBox(
      width: wide ? 40 : 26,
      height: 24,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: _chipFill,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0x1AFFFFFF)),
        ),
        child: Center(
          child: wide
              ? Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _TileArtwork(snapshot: snapshot, size: 16, radius: 4),
                    const SizedBox(width: 3),
                    snapshot.isPlaying
                        ? const _BarsGlyph()
                        : const Icon(
                            CupertinoIcons.pause_solid,
                            size: 9,
                            color: Colors.white70,
                          ),
                  ],
                )
              : _TileArtwork(snapshot: snapshot, size: 16, radius: 4),
        ),
      ),
    ),
  );
}

class _TileArtwork extends StatelessWidget {
  const _TileArtwork({
    required this.snapshot,
    required this.size,
    required this.radius,
  });

  final NowPlayingSnapshot snapshot;
  final double size;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final bytes = snapshot.artworkBytes;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox(
        width: size,
        height: size,
        child: bytes == null
            ? ColoredBox(
                color: _chipFill,
                child: Icon(
                  Icons.music_note,
                  color: Colors.white54,
                  size: size * 0.65,
                ),
              )
            : Image.memory(
                bytes,
                fit: BoxFit.cover,
                gaplessPlayback: true,
                errorBuilder: (_, _, _) => ColoredBox(
                  color: _chipFill,
                  child: Icon(
                    Icons.music_note,
                    color: Colors.white54,
                    size: size * 0.65,
                  ),
                ),
              ),
      ),
    );
  }
}

/// Three static bars (a frozen equalizer); deliberately not animated.
class _BarsGlyph extends StatelessWidget {
  const _BarsGlyph();

  @override
  Widget build(BuildContext context) {
    Widget bar(double h) => Container(
      width: 2,
      height: h,
      decoration: BoxDecoration(
        color: Colors.white70,
        borderRadius: BorderRadius.circular(1),
      ),
    );
    return SizedBox(
      width: 9,
      height: 10,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [bar(5), bar(10), bar(7)],
      ),
    );
  }
}

class _NowPlayingRow extends StatelessWidget {
  const _NowPlayingRow({
    required this.snapshot,
    required this.width,
    required this.actions,
  });

  final NowPlayingSnapshot snapshot;
  final double width;
  final DashboardActions actions;

  void _activateSourceApp() {
    NowPlayingProvider.activateSourceApp(snapshot.bundleIdentifier)
        .catchError((Object _) {});
    actions.onInteraction();
  }

  void _send(int command) {
    NowPlayingProvider.send(command).catchError((Object _) {});
    actions.onInteraction();
  }

  double? _progress() {
    final duration = snapshot.duration;
    if (duration == null || duration.inMilliseconds <= 0) return null;
    return (snapshot.currentElapsed().inMilliseconds / duration.inMilliseconds)
        .clamp(0.0, 1.0);
  }

  @override
  Widget build(BuildContext context) {
    final artist = snapshot.artist;
    final progress = _progress();
    return SizedBox(
      width: width,
      height: 34,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _activateSourceApp,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: _cardFill,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0x14FFFFFF)),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(11),
            child: Stack(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  child: Row(
                    children: [
                      _TileArtwork(snapshot: snapshot, size: 20, radius: 5),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Semantics(
                          button: true,
                          label: 'Open ${snapshot.title} in its app',
                          onTap: _activateSourceApp,
                          excludeSemantics: true,
                          child: Text.rich(
                            TextSpan(
                              text: snapshot.title,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                              ),
                              children: [
                                if (artist != null && artist.isNotEmpty)
                                  TextSpan(
                                    text: ' · $artist',
                                    style: const TextStyle(
                                      color: _secondaryText,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w400,
                                    ),
                                  ),
                              ],
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            softWrap: false,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      _TileButton(
                        icon: CupertinoIcons.backward_fill,
                        label: 'Previous track',
                        onTap: () =>
                            _send(NowPlayingProvider.commandPreviousTrack),
                      ),
                      const SizedBox(width: 2),
                      _TileButton(
                        icon: snapshot.isPlaying
                            ? CupertinoIcons.pause_solid
                            : CupertinoIcons.play_arrow_solid,
                        label: snapshot.isPlaying ? 'Pause' : 'Play',
                        onTap: () =>
                            _send(NowPlayingProvider.commandTogglePlayPause),
                      ),
                      const SizedBox(width: 2),
                      _TileButton(
                        icon: CupertinoIcons.forward_fill,
                        label: 'Next track',
                        onTap: () => _send(NowPlayingProvider.commandNextTrack),
                      ),
                    ],
                  ),
                ),
                if (progress != null)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    height: 2,
                    child: ExcludeSemantics(
                      child: ColoredBox(
                        color: const Color(0x24FFFFFF),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: FractionallySizedBox(
                            widthFactor: progress,
                            heightFactor: 1,
                            child: const ColoredBox(color: Color(0x8CFFFFFF)),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TileButton extends StatelessWidget {
  const _TileButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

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
      child: PressFeedback(
        borderRadius: BorderRadius.circular(14),
        child: SizedBox(
          width: 28,
          height: 28,
          child: Material(
            color: Colors.transparent,
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onTap,
              child: Center(child: Icon(icon, color: Colors.white, size: 16)),
            ),
          ),
        ),
      ),
    );
  }
}
