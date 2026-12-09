import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:nocapsender/controllers/navigation_controller.dart';
import 'package:nocapsender/domain/models/app_route.dart';
import 'package:nocapsender/ui/theme/app_theme.dart';
import 'package:nocapsender/ui/widgets/elevated_surface_card.dart';
import 'package:nocapsender/ui/widgets/page_header_banner.dart';
import 'package:nocapsender/ui/widgets/squircle_icon_box.dart';
import 'package:provider/provider.dart';

/// Screen 1: Homepage with Hero text, main action card (Send, Receive, Android-only Text), and footer.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final nav = context.watch<NavigationController>();
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;

    final actions = <({IconData icon, String label, AppPage target})>[
      (icon: LucideIcons.upload, label: 'Send', target: AppPage.send),
      (icon: LucideIcons.download, label: 'Receive', target: AppPage.receive),
      (icon: LucideIcons.type, label: 'Text', target: AppPage.text),
    ];

    final availableHeight =
        MediaQuery.sizeOf(context).height -
        MediaQuery.paddingOf(context).vertical -
        100;
    final topOffset = ((availableHeight - 410) * 0.42).clamp(20.0, 128.0);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(height: topOffset),
        const PageHeaderBanner(
          title: 'Share anything.',
          subtitle: 'Simple. Fast. Without limits.',
          largeTitle: true,
          centered: true,
        ),
        const SizedBox(height: 28),
        ElevatedSurfaceCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              for (var i = 0; i < actions.length; i++) ...[
                if (i > 0)
                  Divider(height: 1, thickness: 1, color: colors.border),
                _HomeActionRow(
                  icon: actions[i].icon,
                  label: actions[i].label,
                  onTap: () => nav.navigateTo(actions[i].target),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 36),
        Center(
          child: Text(
            'Windows \u2022 Android',
            style: textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w500,
              letterSpacing: 0.4,
            ),
          ),
        ),
      ],
    );
  }
}

class _HomeActionRow extends StatelessWidget {
  const _HomeActionRow({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
        child: Row(
          children: [
            SquircleIconBox.primary(icon: icon, size: 48, iconSize: 22),
            const SizedBox(width: 16),
            Expanded(
              child: Text(
                label,
                style: textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Icon(
              LucideIcons.chevronRight,
              size: 20,
              color: colors.secondaryText,
            ),
          ],
        ),
      ),
    );
  }
}
