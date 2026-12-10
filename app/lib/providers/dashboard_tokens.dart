import 'package:flutter/material.dart';

import 'dashboard_tasks.dart';

/// The dashboard's design tokens (colors, type, surfaces) in one place so the
/// resting grid, the task cards and the transitions all read the same values.
/// Contrast figures are against the card fill.
abstract final class DashColors {
  // Surfaces.
  static const Color shell = Color(0xFF000000);
  static const Color card = Color(0xFF121214);
  static const Color cardHover = Color(0xFF1A1A1E);
  static const Color control = Color(0xFF242428);
  static const Color controlHover = Color(0xFF323238);
  static const Color pager = Color(0xFF1A1A1E);
  static const Color chip = Color(0xFF1B1B1F);

  // Hairlines.
  static const Color borderTop = Color(0x1CFFFFFF); // white 11%
  static const Color borderBottom = Color(0x0DFFFFFF); // white 5%
  static const Color divider = Color(0x24FFFFFF); // white 14%

  // Text.
  static const Color textPrimary = Color(0xFFFFFFFF);
  static const Color textSecondary = Color(0xFFA1A1AA);
  static const Color textMuted = Color(0xFF8E8E93);

  // Accents.
  static const Color charging = Color(0xFF30D158);
  static const Color warning = Color(0xFFFF9F0A);
  static const Color critical = Color(0xFFFF5E57);
  static const Color download = Color(0xFF38BDF8);
  static const Color stopwatch = Color(0xFFFF6933);
  static const Color bluetooth = Color(0xFF0A84FF);
  static const Color bluetoothText = Color(0xFF409CFF);
  static const Color weather = Color(0xFF64D2FF);
  static const Color sun = Color(0xFFFFD60A);
}

/// San Francisco (the system font) at the sizes the design uses. Anything that
/// counts uses tabular figures so digits do not jitter.
abstract final class DashType {
  static const List<FontFeature> _tab = [FontFeature.tabularFigures()];

  static const TextStyle heroClock = TextStyle(
    color: DashColors.textPrimary,
    fontSize: 28,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.6,
    height: 30 / 28,
    fontFeatures: _tab,
  );
  static const TextStyle heroStat = TextStyle(
    color: DashColors.textPrimary,
    fontSize: 22,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.4,
    height: 24 / 22,
    fontFeatures: _tab,
  );
  static const TextStyle cardStat = TextStyle(
    color: DashColors.textPrimary,
    fontSize: 20,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.3,
    height: 22 / 20,
    fontFeatures: _tab,
  );
  static const TextStyle primaryTimer = TextStyle(
    color: DashColors.textPrimary,
    fontSize: 16,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.2,
    height: 18 / 16,
    fontFeatures: _tab,
  );
  static const TextStyle titleLg = TextStyle(
    color: DashColors.textPrimary,
    fontSize: 14,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.15,
    height: 17 / 14,
  );
  static const TextStyle collapsedHero = TextStyle(
    color: DashColors.textPrimary,
    fontSize: 13,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.1,
    height: 16 / 13,
    fontFeatures: _tab,
  );
  static const TextStyle title = TextStyle(
    color: DashColors.textPrimary,
    fontSize: 12,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.1,
    height: 15 / 12,
  );
  static const TextStyle body = TextStyle(
    color: DashColors.textPrimary,
    fontSize: 11.5,
    fontWeight: FontWeight.w500,
    height: 14 / 11.5,
  );
  static const TextStyle caption = TextStyle(
    color: DashColors.textSecondary,
    fontSize: 11,
    fontWeight: FontWeight.w400,
    height: 13 / 11,
    fontFeatures: _tab,
  );
}

/// A card surface: the card fill with a one-pixel hairline that is a little
/// brighter along the top edge than the bottom, like a lit glass inlay.
/// Corners come from [radius] (use [dashboardCorners] / [TileCorners.of] so
/// cards touching a pill corner follow its curve).
class DashSurface extends StatelessWidget {
  const DashSurface({
    super.key,
    required this.radius,
    this.fill = DashColors.card,
    this.ambient,
    this.borderColor,
    this.width,
    this.height,
    this.padding,
    this.child,
  });

  final BorderRadius radius;
  final Color fill;

  /// A faint accent wash from the top-left (charging, a promoted timer, a
  /// finished download…). Null for none.
  final Color? ambient;

  /// Replaces the neutral hairline (for example the amber rim of a timer that
  /// is about to finish).
  final Color? borderColor;
  final double? width;
  final double? height;
  final EdgeInsetsGeometry? padding;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      foregroundPainter: _HairlinePainter(radius: radius, color: borderColor),
      child: Container(
        width: width,
        height: height,
        padding: padding,
        decoration: BoxDecoration(
          color: fill,
          borderRadius: radius,
          gradient: ambient == null
              ? null
              : RadialGradient(
                  center: Alignment.topLeft,
                  radius: 1.1,
                  colors: [ambient!.withValues(alpha: 0.09), ambient!.withValues(alpha: 0)],
                ),
        ),
        child: child,
      ),
    );
  }
}

class _HairlinePainter extends CustomPainter {
  const _HairlinePainter({required this.radius, this.color});

  final BorderRadius radius;
  final Color? color;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(0.5);
    final rrect = radius.toRRect(Offset.zero & size).deflate(0.5);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    if (color != null) {
      paint.color = color!;
    } else {
      paint.shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [DashColors.borderTop, DashColors.borderBottom],
      ).createShader(rect);
    }
    canvas.drawRRect(rrect, paint);
  }

  @override
  bool shouldRepaint(_HairlinePainter old) => old.radius != radius || old.color != color;
}
