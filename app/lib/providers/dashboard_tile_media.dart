import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

import '../shell/motion_widgets.dart';
import 'artwork_accent.dart';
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
  // The artwork's own colour tints the row and its hover sheen, unless the
  // caller chose one.
  final row = _ArtworkAccent(
    bytes: task.snapshot.artworkBytes,
    builder: (context, accent) => _NowPlayingRow(
      snapshot: task.snapshot,
      width: width,
      actions: actions,
      accentColor: accentColor != nowPlayingDefaultAccent
          ? accentColor
          : (accent ?? nowPlayingDefaultAccent),
      tint: accent,
    ),
  );
  if (size == TileSize.secondary) return row;
  return SizedBox(
    width: width,
    height: size.height,
    child: Center(child: row),
  );
}

/// The collapsed ambient chip: artwork plus a moving three-bar glyph when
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
  final art = _TileArtwork(
    snapshot: snapshot,
    size: artSize,
    radius: artRadius,
  );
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
                          : const Icon(
                              CupertinoIcons.pause_solid,
                              size: 9,
                              color: Colors.white70,
                            ),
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
    this.borderRadius,
  });

  final NowPlayingSnapshot snapshot;
  final double size;
  final double radius;

  /// Overrides [radius] with a radius per corner (the roomy row's artwork follows the tile's own curve).
  final BorderRadius? borderRadius;

  @override
  Widget build(BuildContext context) {
    final bytes = snapshot.artworkBytes;
    return ClipRRect(
      borderRadius: borderRadius ?? BorderRadius.circular(radius),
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

/// Three bars that rise and fall on a loop while music plays (the same motion as the Now Playing pill's
/// and the lock-screen card's bars). With Reduce Motion they stand still at mixed heights.
class _BarsGlyph extends StatefulWidget {
  const _BarsGlyph();

  @override
  State<_BarsGlyph> createState() => _BarsGlyphState();
}

class _BarsGlyphState extends State<_BarsGlyph>
    with SingleTickerProviderStateMixin {
  late final AnimationController _loop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 960),
  );

  static const _amplitudes = [0.8, 1.0, 0.7];
  static const _phases = [0.0, 0.3, 0.6];
  static const _minBar = 3.6;
  static const _maxBar = 10.5;
  static const _barWidth = 2.6;

  bool _reduce = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (_reduce) {
      _loop.stop();
    } else if (!_loop.isAnimating) {
      _loop.repeat();
    }
  }

  @override
  void dispose() {
    _loop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Widget bar(double level) => Container(
      width: _barWidth,
      height: _minBar + (_maxBar - _minBar) * level,
      // Fully rounded ends: half the width, and never shorter than the width so the round is not squashed.
      decoration: BoxDecoration(
        color: Colors.white70,
        borderRadius: BorderRadius.circular(_barWidth / 2),
      ),
    );
    Widget bars(double Function(int i) level) => SizedBox(
      width: 10.5,
      height: 10.5,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [for (var i = 0; i < _amplitudes.length; i++) bar(level(i))],
      ),
    );
    if (_reduce) return bars((i) => const [0.3, 1.0, 0.6][i]);
    return AnimatedBuilder(
      animation: _loop,
      builder: (context, _) => bars((i) {
        final phase = (_loop.value - _phases[i]) % 1.0;
        return _amplitudes[i] * (0.5 - 0.5 * math.cos(phase * 2 * math.pi));
      }),
    );
  }
}

class _NowPlayingRow extends StatelessWidget {
  const _NowPlayingRow({
    required this.snapshot,
    required this.width,
    required this.actions,
    required this.accentColor,
    this.tint,
  });

  final NowPlayingSnapshot snapshot;
  final double width;
  final DashboardActions actions;
  final Color accentColor;

  /// The artwork's colour (null when it has none): a faint wash and the
  /// hover sheen.
  final Color? tint;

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
    // With room to spare (music alone, or beside the queue pager) the row uses
    // a bigger artwork that follows the row's curve, and the artist goes on a
    // second line. Beside a single other task it stays on one line.
    final stacked = TileCorners.stackedOf(context);
    // The artwork is the same in both rows: 34 pt, 3 pt in from the tile's edge and following its curve, so it sits
    // evenly in the box whatever else is on the dashboard. (Only the text differs: two lines when music is alone,
    // one beside another task.)
    const art = 34.0;
    const artLeft = 3.0;
    const artTop = 3.0;
    const artRadius = 7.0;
    // Each cover corner is the tile's own radius there less 3: concentric with the curve, with an even gap all the
    // way round. (A fixed 7 left the lower-left corner touching the pill's 18 px curve.)
    final corners = TileCorners.of(context);
    final artBorder = BorderRadius.only(
      topLeft: Radius.circular(
        math.max(corners.topLeft.x - artLeft, artRadius),
      ),
      bottomLeft: Radius.circular(
        math.max(corners.bottomLeft.x - artLeft, artRadius),
      ),
      topRight: const Radius.circular(artRadius),
      bottomRight: const Radius.circular(artRadius),
    );
    // Under another task (a download, a timer...) the text starts at 46 and the buttons end 11 from the edge, the
    // columns that task uses, so the rows read as one aligned list.
    final textLeft = stacked ? 44.0 : 46.0;
    return SizedBox(
      width: width,
      height: 40,
      child: DashSurface(
        radius: TileCorners.of(context),
        ambient: tint,
        child: _HoverSheen(
          color: tint ?? Colors.white,
          radius: TileCorners.of(context, inset: 1),
          child: Stack(
            children: [
              // Artwork at (10, 6), 24 x 24, with a 1 px inner stroke.
              Positioned(
                left: artLeft,
                top: artTop,
                child: Stack(
                  children: [
                    _TileArtwork(
                      snapshot: snapshot,
                      size: art,
                      radius: artRadius,
                      borderRadius: artBorder,
                    ),
                    Positioned.fill(
                      child: IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: artBorder,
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
                right: 11 + 3 * 28 + 4,
                height: 34,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Semantics(
                    label: artist == null || artist.isEmpty
                        ? snapshot.title
                        : '${snapshot.title}, $artist',
                    excludeSemantics: true,
                    child: stacked
                        ? Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                snapshot.title,
                                style: DashType.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              if (artist != null && artist.isNotEmpty)
                                Text(
                                  artist,
                                  style: DashType.body.copyWith(
                                    color: DashColors.textSecondary,
                                    fontSize: 11,
                                  ),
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
                                    style: DashType.body.copyWith(
                                      color: DashColors.textSecondary,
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
              ),
              Positioned(
                right: 11,
                top: 3,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _TileButton(
                      icon: CupertinoIcons.backward_fill,
                      label: 'Previous track',
                      onTap: () =>
                          _send(NowPlayingProvider.commandPreviousTrack),
                    ),
                    _TileButton(
                      icon: snapshot.isPlaying
                          ? CupertinoIcons.pause_solid
                          : CupertinoIcons.play_arrow_solid,
                      label: snapshot.isPlaying ? 'Pause' : 'Play',
                      filled: true,
                      onTap: () =>
                          _send(NowPlayingProvider.commandTogglePlayPause),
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
                  left: textLeft,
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
                            decoration: BoxDecoration(
                              color: accentColor,
                              borderRadius: BorderRadius.circular(1),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Resolves the colour of [bytes]'s artwork once (cached) and hands it to
/// [builder], easing between colours over 300 ms when the track changes. Null
/// until it is known, or for artwork with no real colour.
class _ArtworkAccent extends StatefulWidget {
  const _ArtworkAccent({required this.bytes, required this.builder});

  final Uint8List? bytes;
  final Widget Function(BuildContext context, Color? accent) builder;

  @override
  State<_ArtworkAccent> createState() => _ArtworkAccentState();
}

class _ArtworkAccentState extends State<_ArtworkAccent> {
  Color? _accent;

  @override
  void initState() {
    super.initState();
    _resolve();
  }

  @override
  void didUpdateWidget(covariant _ArtworkAccent old) {
    super.didUpdateWidget(old);
    if (!identical(old.bytes, widget.bytes)) _resolve();
  }

  Future<void> _resolve() async {
    final bytes = widget.bytes;
    if (bytes == null) {
      if (_accent != null) setState(() => _accent = null);
      return;
    }
    final color = await artworkAccent(bytes);
    if (!mounted || !identical(bytes, widget.bytes)) return;
    if (color != _accent) setState(() => _accent = color);
  }

  @override
  Widget build(BuildContext context) {
    // Fades to the new colour (from, or to, transparent when a cover has none).
    return TweenAnimationBuilder<Color?>(
      tween: ColorTween(end: _accent ?? const Color(0x00000000)),
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeInOutCubic,
      builder: (context, color, _) => widget.builder(
        context,
        color == null || color.a < 0.01 ? null : color,
      ),
    );
  }
}

/// One soft diagonal glide of [color] across [child] when the pointer enters
/// it (about 700 ms). Plays once per entry, re-arms only after the pointer has
/// left, and is off under Reduce Motion. Nothing runs while it is not playing.
class _HoverSheen extends StatefulWidget {
  const _HoverSheen({
    required this.color,
    required this.radius,
    required this.child,
  });

  final Color color;
  final BorderRadius radius;
  final Widget child;

  @override
  State<_HoverSheen> createState() => _HoverSheenState();
}

class _HoverSheenState extends State<_HoverSheen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _glide = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
  );
  bool _armed = true;

  void _enter() {
    if (!_armed || (MediaQuery.maybeDisableAnimationsOf(context) ?? false)) {
      return;
    }
    _armed = false;
    _glide.forward(from: 0);
  }

  void _exit() {
    // Short cool-down so a pointer skating along the edge cannot retrigger it.
    Future<void>.delayed(
      const Duration(milliseconds: 200),
      () => _armed = true,
    );
  }

  @override
  void dispose() {
    _glide.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => _enter(),
      onExit: (_) => _exit(),
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          widget.child,
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: _glide,
                builder: (context, _) {
                  final t = _glide.value;
                  if (t == 0.0 || t == 1.0) return const SizedBox.shrink();
                  final eased = Curves.easeOutCubic.transform(t);
                  // A 45%-wide band sliding from off the left edge to off the right.
                  final center = -0.6 + 2.2 * eased;
                  final fade = t > 0.8 ? (1 - t) / 0.2 : 1.0;
                  return ClipRRect(
                    borderRadius: widget.radius,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment(center - 0.45, -1),
                          end: Alignment(center + 0.45, 1),
                          colors: [
                            widget.color.withValues(alpha: 0),
                            widget.color.withValues(alpha: 0.20 * fade),
                            widget.color.withValues(alpha: 0),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ],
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
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: filled ? const Color(0x1FFFFFFF) : null,
            ),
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
