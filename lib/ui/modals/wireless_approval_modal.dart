import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocapsender/controllers/settings_controller.dart';
import 'package:nocapsender/ui/screens/privacy_security_screen.dart';
import 'package:nocapsender/ui/theme/app_theme.dart';
import 'package:nocapsender/ui/widgets/squircle_icon_box.dart';
import 'package:provider/provider.dart';

/// Modal 1: Startup Wireless Approval Modal prompting to enable Wi-Fi / Bluetooth via native OS panels.
class WirelessApprovalModal extends StatelessWidget {
  const WirelessApprovalModal({super.key});

  static Future<bool?> show(BuildContext context) {
    return showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const WirelessApprovalModal(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;

    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  SquircleIconBox.primary(icon: LucideIcons.wifi, size: 46),
                  SizedBox(width: 12),
                  SquircleIconBox.secondary(
                    icon: LucideIcons.bluetooth,
                    size: 46,
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Text('Enable wireless features', style: textTheme.titleLarge),
              const SizedBox(height: 8),
              Text(
                'NoCapSender uses local Wi-Fi Direct and Bluetooth discovery to find nearby Windows PCs and Android devices with zero internet usage.',
                style: textTheme.bodyMedium,
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: colors.canvas,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: colors.border),
                ),
                child: Row(
                  children: [
                    Icon(
                      LucideIcons.shieldCheck,
                      size: 18,
                      color: colors.primaryText,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Transfers stay strictly on your local peer-to-peer link.',
                        style: textTheme.bodyMedium,
                      ),
                    ),
                  ],
                ),
              ),
              if (!context.watch<SettingsController>().locationEnabled) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: colors.canvas,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: colors.border),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        LucideIcons.mapPin,
                        size: 18,
                        color: colors.primaryText,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'System Location is OFF (required on Android 12 & below for Wi-Fi Hotspot/BLE).',
                          style: textTheme.bodyMedium,
                        ),
                      ),
                      const SizedBox(width: 8),
                      TextButton(
                        onPressed: () => context
                            .read<SettingsController>()
                            .openLocationSettings(),
                        child: const Text('Location Settings'),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => PrivacySecurityModal.show(context),
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                  ),
                  icon: const Icon(LucideIcons.shield, size: 16),
                  label: const Text('Review Privacy & Permissions'),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () {
                        context
                            .read<SettingsController>()
                            .dismissWirelessPrompt();
                        Navigator.of(context).pop(false);
                      },
                      child: const Text('Not Now'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(
                      onPressed: () async {
                        final ok = await context
                            .read<SettingsController>()
                            .grantWirelessApproval();
                        if (context.mounted) Navigator.of(context).pop(ok);
                      },
                      child: const Text('Allow'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
