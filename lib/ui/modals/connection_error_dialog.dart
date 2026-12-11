import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocapsender/controllers/send_controller.dart';
import 'package:nocapsender/controllers/settings_controller.dart';
import 'package:nocapsender/domain/models/settings_model.dart';
import 'package:nocapsender/ui/modals/qr_pairing_modal.dart';
import 'package:nocapsender/ui/theme/app_theme.dart';
import 'package:provider/provider.dart';

/// Modal 5: Connection Error & Fallback Dialog wired to ConnectionFailure events.
class ConnectionErrorDialog extends StatelessWidget {
  const ConnectionErrorDialog({
    super.key,
    required this.reason,
    this.canRetry = true,
    this.canFallbackToQr = true,
    this.canFallbackTo24Ghz = true,
    this.requiresLocation = false,
  });

  final String reason;
  final bool canRetry;
  final bool canFallbackToQr;
  final bool canFallbackTo24Ghz;
  final bool requiresLocation;

  static Future<String?> show(
    BuildContext context, {
    required String reason,
    bool canRetry = true,
    bool canFallbackToQr = true,
    bool canFallbackTo24Ghz = true,
    bool requiresLocation = false,
  }) {
    return showDialog<String>(
      context: context,
      builder: (_) => ConnectionErrorDialog(
        reason: reason,
        canRetry: canRetry,
        canFallbackToQr: canFallbackToQr,
        canFallbackTo24Ghz: canFallbackTo24Ghz,
        requiresLocation: requiresLocation,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;

    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      color: colors.errorPillBg,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      LucideIcons.alertTriangle,
                      size: 22,
                      color: colors.errorPillText,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Connection failed', style: textTheme.titleLarge),
                        const SizedBox(height: 2),
                        Text(
                          'Unable to establish verified peer link',
                          style: textTheme.bodyMedium,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: colors.canvas,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: colors.border),
                ),
                child: Text(reason, style: textTheme.bodyMedium),
              ),
              const SizedBox(height: 20),
              if (canRetry)
                FilledButton.icon(
                  onPressed: () {
                    final sendCtrl = context.read<SendController>();
                    final devId = sendCtrl.selectedDeviceId;
                    Navigator.of(context).pop('retry');
                    if (devId != null) {
                      sendCtrl.selectAndConnectPeer(devId);
                    }
                  },
                  icon: const Icon(LucideIcons.refreshCw, size: 16),
                  label: const Text('Retry'),
                ),
              if (requiresLocation) ...[
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: () {
                    context.read<SettingsController>().openLocationSettings();
                  },
                  icon: const Icon(LucideIcons.mapPin, size: 16),
                  label: const Text('Open Location Settings'),
                ),
              ],
              if (canFallbackToQr) ...[
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: () async {
                    Navigator.of(context).pop('qr');
                    await QrPairingModal.show(context);
                  },
                  icon: const Icon(LucideIcons.qrCode, size: 16),
                  label: const Text('Connect via QR'),
                ),
              ],
              if (canFallbackTo24Ghz) ...[
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: () {
                    context
                        .read<SettingsController>()
                        .openMobileHotspotSettings();
                  },
                  icon: const Icon(LucideIcons.wifi, size: 16),
                  label: const Text('Open Hotspot Settings'),
                ),
              ],
              if (canFallbackTo24Ghz) ...[
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: () async {
                    await context.read<SettingsController>().setHotspotBand(
                      HotspotBand.ghz24,
                    );
                    if (!context.mounted) return;
                    Navigator.of(context).pop('2.4ghz');
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Hotspot band switched to 2.4 GHz'),
                      ),
                    );
                  },
                  icon: const Icon(LucideIcons.wifi, size: 16),
                  label: const Text('Switch to 2.4 GHz'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
