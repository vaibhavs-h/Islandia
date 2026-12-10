import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

import '../shell/motion_widgets.dart';
import 'dashboard_tasks.dart';
import 'dashboard_tokens.dart';
import 'now_playing_provider.dart';

const Color _chipFill = Color(0xFF1C1C1E);

/// The progress line's fill until the artwork color is plugged in: white 55%.
const Color nowPlayingDefaultAccent = Color(0x8CFFFFFF);

/// Now Playing as a dashboard tile: [TileSize.secondary] (a 40 px row, 348 or
/// 278 px wide: artwork, "Title · Artist", previous / play-pause / next, and a
/// read-only 2 px progress line near the bottom edge, tinted [accentColor]). Now Playing is the
/// lowest-priority task so it is never given a larger size; if one is asked
/// for anyway, the same row is centered in a box of that size.
Widget nowPlayingTile(
  NowPlayingTask task,
  TileSize size,
  double width,
  DashboardActions actions, {
  Color accentColor = nowPlayingDefaultAccent,
}) {
  final row = _NowPlayingRow(
    snapshot: task.snapshot,
    width: width,
    actions: actions,
    accentColor: accentColor,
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
///
/// The artwork follows the chip's own curve instead of sitting in it as a
/// small rounded square: the chip is a 24 px stadium (radius 12) and the art
/// is inset 3 px from the top, bottom and (in the wide chip) left edge, so its
/// radius is 12 - 3 = 9, which makes the 18 px art a circle that is concentric
/// with the chip. In the art-only chip it is centred, so the left and right
/// gaps match each other and the top and bottom gaps match each other.
Widget nowPlayingChip(NowPlayingTask task, {required bool wide}) {
  final snapshot = task.snapshot;
  const chipRadius = 12.0;
  const border = 1.0;
  const inset = 3.0; // chip edge to artwork, top/bottom (and left when wide)
  const artSize = 18.0;
  const artRadius = chipRadius - inset;
  final art = _TileArtwork(snapshot: snapshot, size: artSize, radius: artRadius);
  return Semantics(
    label: 'Now playing: ${snapshot.title}',
    excludeSemantics: true,
    child: SizedBox(
      width: wide ? 40 : 26,
      height: 24,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: _chipFill,
          borderRadius: BorderRadius.circular(chipRadius),
          border: Border.all(color: const Color(0x1AFFFFFF), width: border),
        ),
        child: wide
            ? Row(
                children: [
                  // The border already takes 1 px of the inset.
                  const SizedBox(width: inset - border),
                  art,
                  // The glyph sits centred in whatever is left to the right;
                  // that side needs no matching gap.
                  Expanded(
                    child: Center(
                      child: snapshot.isPlaying
                          ? const _BarsGlyph()
                          : const Icon(CupertinoIcons.pause_solid, size: 9, color: Colors.white70),
                    ),
                  ),
                ],
              )
            : Center(child: art),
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
    required this.accentColor,
  });

  final NowPlayingSnapshot snapshot;
  final double width;
  final DashboardActions actions;
  final Color accentColor;

  void _send(int command) {
    NowPlayingProvider.send(command).catchError((Object _) {});
    actions.onInteraction();
  }

  double? _progress() {
    final duration = snapshot.duration;
    if (duration == null || duration.inMilliseconds <= 0) return null;
    return (snapshot.currentElapsed().inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0);
  }

  @override
  Widget build(BuildContext context) {
    final artist = snapshot.artist;
    final progress = _progress();
    // With room to spare (music alone, or beside the queue pager) the row uses
    // a bigger artwork that follows the row's curve, and the artist goes on a
    // second line. Beside a single other task it stays on one line.
    final stacked = TileCorners.stackedOf(context);
    final art = stacked ? 34.0 : 24.0;
    final artLeft = stacked ? 3.0 : 10.0;
    final artTop = stacked ? 3.0 : 6.0;
    final artRadius = stacked ? 7.0 : 6.0;
    final textLeft = stacked ? 44.0 : 42.0;
    return SizedBox(
      width: width,
      height: 40,
      child: DashSurface(
        radius: TileCorners.of(context),
        child: Stack(
          children: [
            // Artwork at (10, 6), 24 x 24, with a 1 px inner stroke.
            Positioned(
              left: artLeft,
              top: artTop,
              child: Stack(
                children: [
                  _TileArtwork(snapshot: snapshot, size: art, radius: artRadius),
                  Positioned.fill(
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(artRadius),
                          border: Border.all(color: const Color(0x1FFFFFFF)),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            // Text from x 42; the three 28 px buttons are right-aligned, so the
            // text area is whatever is left (146 px in the 278 px row).
            Positioned(
              left: textLeft,
              top: 0,
              right: 6 + 3 * 28 + 4,
              height: 34,
              child: Align(
                alignment: Alignment.centerLeft,
                child: Semantics(
                  label: artist == null || artist.isEmpty ? snapshot.title : '${snapshot.title}, $artist',
                  excludeSemantics: true,
                  child: stacked
                      ? Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(snapshot.title, style: DashType.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                            if (artist != null && artist.isNotEmpty)
                              Text(
                                artist,
                                style: DashType.body.copyWith(color: DashColors.textSecondary, fontSize: 11),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                          ],
                        )
                      : Text.rich(
                    TextSpan(
                      text: snapshot.title,
                      style: DashType.title,
                      children: [
                        if (artist != null && artist.isNotEmpty)
                          TextSpan(
                            text: ' · $artist',
                            style: DashType.body.copyWith(color: DashColors.textSecondary),
                          ),
                      ],
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    softWrap: false,
                  ),
                ),
              ),
            ),
            Positioned(
              right: 6,
              top: 3,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _TileButton(
                    icon: CupertinoIcons.backward_fill,
                    label: 'Previous track',
                    onTap: () => _send(NowPlayingProvider.commandPreviousTrack),
                  ),
                  _TileButton(
                    icon: snapshot.isPlaying ? CupertinoIcons.pause_solid : CupertinoIcons.play_arrow_solid,
                    label: snapshot.isPlaying ? 'Pause' : 'Play',
                    filled: true,
                    onTap: () => _send(NowPlayingProvider.commandTogglePlayPause),
                  ),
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
                // Under the artwork's text, not under the artwork, in the roomy row.
                left: stacked ? textLeft : 12,
                right: 12,
                bottom: 3,
                height: 2,
                child: ExcludeSemantics(
                  child: DecoratedBox(
                    key: const ValueKey('now-playing-progress'),
                    decoration: BoxDecoration(
                      color: const Color(0x24FFFFFF),
                      borderRadius: BorderRadius.circular(1),
                    ),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: FractionallySizedBox(
                        widthFactor: progress,
                        heightFactor: 1,
                        child: DecoratedBox(
                          decoration: BoxDecoration(color: accentColor, borderRadius: BorderRadius.circular(1)),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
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
    this.filled = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  /// The play/pause button sits on a white 12% circle.
  final bool filled;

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
          child: DecoratedBox(
            decoration: BoxDecoration(shape: BoxShape.circle, color: filled ? const Color(0x1FFFFFFF) : null),
            child: Material(
              color: Colors.transparent,
              shape: const CircleBorder(),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: onTap,
                child: Center(child: Icon(icon, color: Colors.white, size: 15)),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
