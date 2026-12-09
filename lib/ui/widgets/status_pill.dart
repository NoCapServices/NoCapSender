import 'package:material_ui/material_ui.dart';
import 'package:nocapsender/ui/theme/app_theme.dart';

enum StatusPillTone { positive, neutral, warning, error }

/// Compact status or count pill badge.
class StatusPill extends StatelessWidget {
  const StatusPill({
    super.key,
    required this.label,
    this.tone = StatusPillTone.positive,
    this.leadingIcon,
  });

  final String label;
  final StatusPillTone tone;
  final IconData? leadingIcon;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final (Color bg, Color fg) = switch (tone) {
      StatusPillTone.positive => (colors.statusPillBg, colors.statusPillText),
      StatusPillTone.neutral => (colors.secondaryContainer, colors.primaryText),
      StatusPillTone.warning => (colors.warningPillBg, colors.warningPillText),
      StatusPillTone.error => (colors.errorPillBg, colors.errorPillText),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (leadingIcon != null) ...[
            Icon(leadingIcon, size: 12, color: fg),
            const SizedBox(width: 5),
          ],
          Text(
            label,
            style: TextStyle(
              color: fg,
              fontSize: 12,
              fontWeight: FontWeight.w700,
              height: 1.1,
            ),
          ),
        ],
      ),
    );
  }
}
