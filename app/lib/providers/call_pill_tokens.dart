import 'package:flutter/material.dart';

import 'dashboard_tokens.dart';

/// Every colour, size, radius and text style of the call pills (joined, ongoing, ended), in one
/// place. Where a value is the dashboard's own it points at [DashColors], so the call pills and
/// the dashboard cannot drift apart. Text styles carry no font family: the system font, like
/// the rest of the app.
abstract final class CallPillTokens {
  // === Shell and surfaces ===
  static const Color shellBg = Color(0xFF000000);
  static const Color cardBg = DashColors.card; // #121214
  static const Color cardBgHover = DashColors.cardHover; // #1A1A1E
  static const Color controlBg = DashColors.control; // #242428, the Open capsule
  static const Color controlBgHover = DashColors.controlHover; // #323238
  static const Color controlBgPress = Color(0xFF1E1E22);
  static const Color chipBg = DashColors.chip; // #1B1B1F, the collapsed chip
  static const Color markNeutralBg = Color(0xFF1E1E22); // behind an app's own icon
  static const Color markUnknownBg = Color(0xFF2C2C2E); // an app nobody knows

  // === Hairlines and rims (lit-glass inlay) ===
  static const Color hairlineTop = DashColors.borderTop; // white 11%
  static const Color hairlineBottom = DashColors.borderBottom; // white 5%
  static const Color controlRimTop = Color(0x24FFFFFF); // white 14%
  static const Color controlRimBottom = Color(0x0AFFFFFF); // white 4%
  static const Color markInnerRim = Color(0x1FFFFFFF); // white 12%
  static const Color cardDivider = Color(0x14FFFFFF); // white 8%

  // === Text ===
  static const Color textPrimary = DashColors.textPrimary;
  static const Color textSecondary = DashColors.textSecondary; // #A1A1AA
  static const Color textMuted = DashColors.textMuted; // #8E8E93

  // === Ended (the sheet's dimmed card) ===
  /// The ended look dims the app's mark to this.
  static const double endedMarkOpacity = 0.72;
  static const Color endedTitle = Color(0xFFAFAFB3);
  static const Color endedSubtitle = Color(0xFF909096);
  static const Color endedDuration = Color(0xFFA6A6AA);
  static const Color endedHandset = Color(0xFF6E6E73);
  static const Color endedLabel = Color(0xFF98989D);

  // === Live ===
  static const Color liveGreen = DashColors.charging; // #30D158
  static const Color liveChipBorder = Color(0x7330D158); // 45%

  // === Brand tiles (only ever inside the squircle mark) ===
  static const Color brandLightTile = Color(0xFFF7F7F8); // Slack, Google Meet, Teams

  // === Dimensions (a 2 px grid) ===
  static const Size collapsedPill = Size(253, 41);
  static const Size expandedPill = Size(360, 136);
  static const double pillMargin = 6;
  static const Size chipSize = Size(26, 25);

  // === Radii ===
  static const double rCard = 18; // 24 − 6 where the card meets the pill's corner
  static const double rChip = 8.5;
  static const double markRadiusFactor = 0.28; // squircle radius = size × this

  // === App mark sizes ===
  static const double markHero = 36; // joined / ended card, full tile
  static const double markPrimary = 28; // 348 × 52 tile
  static const double markSecondary = 24; // 348 × 40 tile
  static const double markCollapsed = 22; // collapsed pill and row
  static const double markChip = 16;

  // === Open capsule ===
  static const double openWidth = 64.4;
  static const double openHeight = 24.3;

  // === Text styles ===
  static const List<FontFeature> tabular = [FontFeature.tabularFigures()];

  static const TextStyle title = TextStyle(
    color: textPrimary,
    fontSize: 14,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.15,
    height: 17 / 14,
  );
  static const TextStyle smallTitle = TextStyle(
    color: textPrimary,
    fontSize: 12,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.1,
    height: 15 / 12,
  );
  static const TextStyle caption = TextStyle(
    color: textSecondary,
    fontSize: 11,
    fontWeight: FontWeight.w400,
    height: 13 / 11,
  );
  static const TextStyle heroLength = TextStyle(
    color: textPrimary,
    fontSize: 20,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.3,
    height: 24 / 20,
    fontFeatures: tabular,
  );
  static const TextStyle tileLength = TextStyle(
    color: textPrimary,
    fontSize: 14,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.2,
    height: 17 / 14,
    fontFeatures: tabular,
  );
  static const TextStyle smallLength = TextStyle(
    color: textPrimary,
    fontSize: 12,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.1,
    height: 15 / 12,
    fontFeatures: tabular,
  );
  static const TextStyle openLabel = TextStyle(
    color: textPrimary,
    fontSize: 12.5,
    fontWeight: FontWeight.w500,
    letterSpacing: -0.1,
    height: 1,
  );
}
