import 'package:flutter/material.dart';

import '../shell/motion_widgets.dart';

/// Fill of the pill while a ringing timer/alarm owns it — near-black with a
/// red cast, so it still reads as part of the black notch rather than the
/// solid dark red it used to be. The shell paints this and [ringingBorder].
const Color ringingBackground = Color(0xFF150A0A);

/// The thin red edge that marks the pill as "ringing".
const Color ringingBorder = Color(0xFFFF453A);

const Color _ringingSecondary = Color(0xFF9A9494);
const Color _quietButton = Color(0xFF2B2424);
const Color _repeatButton = Color(0xFFE0903A);
const Color _stopButton = Color(0xFFC4453F);

/// The two button colours the ringing cards use for their primary action.
enum RingingActionTone { warm, danger }

/// Collapsed ringing pill: `[icon] title • status  time`, centred.
class RingingCollapsed extends StatelessWidget {
  const RingingCollapsed({
    super.key,
    required this.icon,
    required this.title,
    required this.status,
    required this.time,
    required this.semanticsLabel,
  });

  final IconData icon;
  final String title;
  final String status;
  final String time;
  final String semanticsLabel;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: semanticsLabel,
      excludeSemantics: true,
      liveRegion: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Center(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: Colors.white, size: 18),
              const SizedBox(width: 9),
              Flexible(
                child: Text(
                  '$title • $status',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w600),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                time,
                maxLines: 1,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Expanded ringing card: small header, big time, a status line, and a
/// quiet button next to a coloured one.
class RingingExpanded extends StatelessWidget {
  const RingingExpanded({
    super.key,
    required this.headerIcon,
    required this.header,
    required this.time,
    required this.statusIcon,
    required this.status,
    required this.quietLabel,
    required this.onQuiet,
    required this.primaryLabel,
    required this.primaryTone,
    required this.onPrimary,
    required this.semanticsLabel,
  });

  final IconData headerIcon;
  final String header;
  final String time;
  final IconData statusIcon;
  final String status;
  final String quietLabel;
  final VoidCallback onQuiet;
  final String primaryLabel;
  final RingingActionTone primaryTone;
  final VoidCallback onPrimary;
  final String semanticsLabel;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
      child: Column(
        children: [
          Semantics(
            label: semanticsLabel,
            excludeSemantics: true,
            liveRegion: true,
            child: StagedText(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(headerIcon, color: _ringingSecondary, size: 14),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          header,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: _ringingSecondary, fontSize: 14),
                        ),
                      ),
                    ],
                  ),
                  Text(
                    time,
                    maxLines: 1,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 30,
                      fontWeight: FontWeight.w600,
                      height: 1.15,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(statusIcon, color: _ringingSecondary, size: 13),
                      const SizedBox(width: 5),
                      Text(status, style: const TextStyle(color: _ringingSecondary, fontSize: 13)),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const Spacer(),
          StagedControls(
            child: Row(
              children: [
                Expanded(
                  child: PressFeedback(
                    borderRadius: BorderRadius.circular(11),
                    child: _RingingButton(label: quietLabel, color: _quietButton, onTap: onQuiet),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: PressFeedback(
                    borderRadius: BorderRadius.circular(11),
                    child: _RingingButton(
                      label: primaryLabel,
                      color: primaryTone == RingingActionTone.warm ? _repeatButton : _stopButton,
                      onTap: onPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RingingButton extends StatelessWidget {
  const _RingingButton({required this.label, required this.color, required this.onTap});

  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: SizedBox(
        height: 30,
        child: DecoratedBox(
          decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(11)),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: BorderRadius.circular(11),
              onTap: onTap,
              child: Center(
                child: Text(
                  label,
                  style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w600),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
