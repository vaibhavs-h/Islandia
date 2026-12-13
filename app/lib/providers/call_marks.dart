import 'package:flutter/material.dart';

/// The service logos the call pills draw themselves, for the places where the app's own icon is
/// not the right mark: a web call (Google Meet in a browser) would otherwise show the browser's
/// icon. They are drawn to match the approved design sheet.

/// Google Meet's camera logo on a light tile. Drawn in the logo's own coordinate space (450 × 370)
/// and scaled to 73% of the tile's width, as the sheet has it.
class GoogleMeetLogo extends StatelessWidget {
  const GoogleMeetLogo({super.key, required this.size});

  /// The tile's side.
  final double size;

  @override
  Widget build(BuildContext context) => CustomPaint(size: Size.square(size), painter: const _MeetPainter());
}

class _MeetPainter extends CustomPainter {
  const _MeetPainter();

  static const _yellow = Color(0xFFFBBC04);
  static const _red = Color(0xFFEA4335);
  static const _blue = Color(0xFF4285F4);
  static const _blueDark = Color(0xFF1967D2);
  static const _green = Color(0xFF34A853);
  static const _greenDark = Color(0xFF188038);

  // The logo's box inside the tile: 450 × 370 of a 615 tile.
  static const double _w = 450;
  static const double _h = 370;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.width * (450 / 615) / _w;
    canvas
      ..save()
      ..translate((size.width - _w * scale) / 2, (size.height - _h * scale) / 2)
      ..scale(scale);

    Paint p(Color c) => Paint()..color = c..isAntiAlias = true;

    // Coordinates below are in the logo's space: x 0..450, y 0..370 (origin at its top-left).
    // Blue column, with the darker lower part and a rounded bottom-left corner.
    canvas.drawRRect(
      RRect.fromRectAndCorners(const Rect.fromLTRB(0, 110, 110, 270), bottomLeft: Radius.zero),
      p(_blue),
    );
    canvas.drawRRect(
      RRect.fromRectAndCorners(const Rect.fromLTRB(0, 270, 110, 370), bottomLeft: const Radius.circular(24)),
      p(_blueDark),
    );
    // Red corner triangle.
    canvas.drawPath(Path()..moveTo(0, 110)..lineTo(110, 0)..lineTo(110, 110)..close(), p(_red));
    // Yellow top bar and its right strip down to the lens's diagonal.
    canvas.drawPath(
      Path()
        ..moveTo(110, 0)
        ..lineTo(335, 0)
        ..arcToPoint(const Offset(360, 25), radius: const Radius.circular(25))
        ..lineTo(360, 115)
        ..lineTo(260, 185)
        ..lineTo(255, 185)
        ..lineTo(255, 110)
        ..lineTo(110, 110)
        ..close(),
      p(_yellow),
    );
    // Green bottom block (and the part under the lens's diagonal).
    canvas.drawPath(
      Path()
        ..moveTo(110, 265)
        ..lineTo(255, 265)
        ..lineTo(255, 185)
        ..lineTo(260, 185)
        ..lineTo(360, 270)
        ..lineTo(360, 345)
        ..arcToPoint(const Offset(335, 370), radius: const Radius.circular(25))
        ..lineTo(110, 370)
        ..close(),
      p(_green),
    );
    // The lens: a dark triangle against the body, and the lighter lens beyond it.
    canvas.drawPath(Path()..moveTo(260, 185)..lineTo(360, 115)..lineTo(360, 270)..close(), p(_greenDark));
    canvas.drawPath(
      Path()
        ..moveTo(360, 115)
        ..lineTo(420, 52)
        ..arcToPoint(const Offset(450, 66), radius: const Radius.circular(18))
        ..lineTo(450, 322)
        ..arcToPoint(const Offset(420, 336), radius: const Radius.circular(18))
        ..lineTo(360, 270)
        ..close(),
      p(_green),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_MeetPainter old) => false;
}

/// Microsoft Teams: the purple "T" tile with the two people, on a light tile.
class TeamsLogo extends StatelessWidget {
  const TeamsLogo({super.key, required this.size});

  final double size;

  @override
  Widget build(BuildContext context) => CustomPaint(size: Size.square(size), painter: const _TeamsPainter());
}

class _TeamsPainter extends CustomPainter {
  const _TeamsPainter();

  static const _deep = Color(0xFF4B53BC);
  static const _mid = Color(0xFF5059C9);
  static const _light = Color(0xFF7B83EB);

  @override
  void paint(Canvas canvas, Size s) {
    final u = s.width;
    Rect r(double l, double t, double w, double h) => Rect.fromLTWH(l * u, t * u, w * u, h * u);
    Paint p(Color c) => Paint()..color = c..isAntiAlias = true;

    // The big head and the lighter body behind the T tile.
    canvas.drawCircle(Offset(0.514 * u, 0.284 * u), 0.088 * u, p(_light));
    canvas.drawRRect(
      RRect.fromRectAndCorners(
        r(0.431, 0.431, 0.265, 0.39),
        bottomLeft: Radius.circular(0.13 * u),
        bottomRight: Radius.circular(0.13 * u),
        topRight: Radius.circular(0.03 * u),
      ),
      p(_light),
    );
    // The second person: a smaller head and a darker body at the right.
    canvas.drawCircle(Offset(0.731 * u, 0.318 * u), 0.069 * u, p(_mid));
    canvas.drawRRect(
      RRect.fromRectAndCorners(
        r(0.686, 0.435, 0.147, 0.29),
        bottomRight: Radius.circular(0.06 * u),
        topRight: Radius.circular(0.03 * u),
      ),
      p(_mid),
    );
    // The T tile.
    final tile = RRect.fromRectAndRadius(r(0.141, 0.333, 0.344, 0.363), Radius.circular(0.035 * u));
    canvas.drawRRect(
      tile,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [_mid, _deep],
        ).createShader(tile.outerRect),
    );
    // The white T.
    final white = Paint()..color = Colors.white;
    canvas.drawRect(r(0.235, 0.422, 0.171, 0.045), white);
    canvas.drawRect(r(0.296, 0.467, 0.047, 0.141), white);
  }

  @override
  bool shouldRepaint(_TeamsPainter old) => false;
}

/// Zoom: the white lowercase wordmark on the blue tile.
class ZoomWordmark extends StatelessWidget {
  const ZoomWordmark({super.key, required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: Center(
        child: SizedBox(
          width: size * 0.7,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              'zoom',
              maxLines: 1,
              style: TextStyle(
                color: Colors.white,
                fontSize: size * 0.34,
                fontWeight: FontWeight.w700,
                letterSpacing: -size * 0.012,
                height: 1,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
