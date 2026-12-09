import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:nocapsender/domain/models/device_model.dart';
import 'package:nocapsender/ui/theme/app_theme.dart';
import 'package:nocapsender/ui/widgets/squircle_icon_box.dart';
import 'package:nocapsender/ui/widgets/status_pill.dart';

/// Reusable peer device row used across Send, Receive, Text, Settings, and Discovery modals.
class DeviceRowTile extends StatelessWidget {
  const DeviceRowTile({
    super.key,
    required this.device,
    this.isSelected = false,
    this.badgeLabel,
    this.badgeTone = StatusPillTone.positive,
    this.trailing,
    this.onTap,
  });

  final PeerDevice device;
  final bool isSelected;
  final String? badgeLabel;
  final StatusPillTone badgeTone;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final platformIcon = device.platform == DevicePlatform.windows
        ? LucideIcons.laptop
        : LucideIcons.smartphone;

    return Material(
      color: isSelected
          ? colors.secondaryContainer.withValues(alpha: 0.75)
          : Colors.transparent,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: isSelected ? colors.primaryText : colors.border,
              width: isSelected ? 1.4 : 1.0,
            ),
          ),
          child: Row(
            children: [
              SquircleIconBox.secondary(icon: platformIcon, size: 40),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      device.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      device.statusSubtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (badgeLabel != null)
                StatusPill(label: badgeLabel!, tone: badgeTone),
              if (trailing != null) ...[
                if (badgeLabel != null) const SizedBox(width: 8),
                trailing!,
              ],
            ],
          ),
        ),
      ),
    );
  }
}
