import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocapsender/controllers/send_controller.dart';
import 'package:nocapsender/domain/models/device_model.dart';
import 'package:nocapsender/ui/widgets/device_row_tile.dart';
import 'package:nocapsender/ui/widgets/squircle_icon_box.dart';
import 'package:nocapsender/ui/widgets/status_pill.dart';
import 'package:provider/provider.dart';

/// Modal 2: Same-Network Discovery Popup ("Nearby devices available") wired to DiscoveryEngine.
class SameNetworkDiscoveryModal extends StatelessWidget {
  const SameNetworkDiscoveryModal({super.key});

  static Future<PeerDevice?> show(BuildContext context) {
    return showDialog<PeerDevice>(
      context: context,
      builder: (_) => const SameNetworkDiscoveryModal(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final sendCtrl = context.watch<SendController>();
    final textTheme = Theme.of(context).textTheme;
    final devices = sendCtrl.nearbyDevices;

    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const SquircleIconBox.primary(icon: LucideIcons.radio),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Nearby devices available',
                          style: textTheme.titleLarge,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Peers detected on the same Wi-Fi network',
                          style: textTheme.bodyMedium,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    children: [
                      if (devices.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          child: Text(
                            'Searching local Wi-Fi and BLE peers...',
                            style: textTheme.bodyMedium,
                          ),
                        )
                      else
                        for (var i = 0; i < devices.length; i++) ...[
                          if (i > 0) const SizedBox(height: 10),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              DeviceRowTile(
                                device: devices[i],
                                badgeLabel: devices[i].availability.label,
                                badgeTone: StatusPillTone.positive,
                                onTap: () async {
                                  await sendCtrl.selectAndConnectPeer(
                                    devices[i].id,
                                  );
                                  if (context.mounted) {
                                    Navigator.of(context).pop(devices[i]);
                                  }
                                },
                              ),
                              const SizedBox(height: 6),
                              Align(
                                alignment: Alignment.centerRight,
                                child: FilledButton(
                                  onPressed: () async {
                                    await sendCtrl.selectAndConnectPeer(
                                      devices[i].id,
                                    );
                                    if (context.mounted) {
                                      Navigator.of(context).pop(devices[i]);
                                    }
                                  },
                                  style: FilledButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 8,
                                    ),
                                    minimumSize: Size.zero,
                                  ),
                                  child: const Text('Select device'),
                                ),
                              ),
                            ],
                          ),
                        ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Continue searching for other devices'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
