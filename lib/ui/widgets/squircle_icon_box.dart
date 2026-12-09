import 'package:material_ui/material_ui.dart';
import 'package:nocapsender/ui/theme/app_theme.dart';

enum _SquircleVariant { primary, secondary }

/// Monochrome squircle or rounded-square icon container matching NoCapSender tokens.
class SquircleIconBox extends StatelessWidget {
  const SquircleIconBox.primary({
    super.key,
    required this.icon,
    this.size = 46,
    this.iconSize = 22,
  }) : _variant = _SquircleVariant.primary;

  const SquircleIconBox.secondary({
    super.key,
    required this.icon,
    this.size = 40,
    this.iconSize = 20,
  }) : _variant = _SquircleVariant.secondary;

  final IconData icon;
  final double size;
  final double iconSize;
  final _SquircleVariant _variant;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final isPrimary = _variant == _SquircleVariant.primary;
    final bg = isPrimary ? colors.primaryContainer : colors.secondaryContainer;
    final fg = isPrimary
        ? colors.onPrimaryContainer
        : colors.onSecondaryContainer;
    final radius = isPrimary
        ? AppTheme.primarySquircleRadius
        : AppTheme.secondarySquareRadius;

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(radius),
      ),
      alignment: Alignment.center,
      child: Icon(icon, size: iconSize, color: fg),
    );
  }
}
