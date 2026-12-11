import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocapsender/controllers/receive_controller.dart';
import 'package:nocapsender/domain/models/file_item_model.dart';
import 'package:nocapsender/domain/models/transfer_model.dart';
import 'package:nocapsender/ui/modals/qr_pairing_modal.dart';
import 'package:nocapsender/ui/theme/app_theme.dart';
import 'package:nocapsender/ui/widgets/device_row_tile.dart';
import 'package:nocapsender/ui/widgets/elevated_surface_card.dart';
import 'package:nocapsender/ui/widgets/page_header_banner.dart';
import 'package:nocapsender/ui/widgets/responsive_two_column.dart';
import 'package:nocapsender/ui/widgets/squircle_icon_box.dart';
import 'package:nocapsender/ui/widgets/status_pill.dart';
import 'package:provider/provider.dart';

/// Screen 3: Receive Page wired to ReceiveController, QrPairingService, and TransferEngine.
class ReceiveScreen extends StatelessWidget {
  const ReceiveScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final receiveCtrl = context.watch<ReceiveController>();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const PageHeaderBanner(
          title: 'Ready to receive files?',
          subtitle: 'Wait for nearby devices to send files.',
        ),
        const SizedBox(height: 22),
        ResponsiveTwoColumn(
          left: [
            _DeviceVisibilityCard(
              isVisible: receiveCtrl.isVisible,
              localIps: receiveCtrl.localIps,
              onToggleVisibility: receiveCtrl.toggleVisibility,
            ),
            _QrPairingCard(
              onShowQr: () => QrPairingModal.show(context, initialTab: 0),
              onScanQr: () => QrPairingModal.show(context, initialTab: 1),
            ),
          ],
          right: [
            _NearbySendersCard(receiveCtrl: receiveCtrl),
            _IncomingFilesCard(receiveCtrl: receiveCtrl),
          ],
        ),
      ],
    );
  }
}

class _DeviceVisibilityCard extends StatelessWidget {
  const _DeviceVisibilityCard({
    required this.isVisible,
    required this.localIps,
    required this.onToggleVisibility,
  });

  final bool isVisible;
  final List<String> localIps;
  final VoidCallback onToggleVisibility;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return ElevatedSurfaceCard(
      onTap: onToggleVisibility,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const SquircleIconBox.primary(icon: LucideIcons.radio),
              const SizedBox(width: 14),
              Expanded(
                child: Text('Device visibility', style: textTheme.titleLarge),
              ),
              StatusPill(
                label: isVisible ? 'Active' : 'Paused',
                tone: isVisible
                    ? StatusPillTone.positive
                    : StatusPillTone.neutral,
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            'Your device is visible to nearby devices. Keep NoCapSender open to receive files.',
            style: textTheme.bodyMedium,
          ),
          if (localIps.isNotEmpty) ...[
            const SizedBox(height: 10),
            StatusPill(
              label: 'Local IP: ${localIps.join(' / ')}',
              tone: StatusPillTone.neutral,
              leadingIcon: LucideIcons.wifi,
            ),
          ],
        ],
      ),
    );
  }
}

class _QrPairingCard extends StatelessWidget {
  const _QrPairingCard({required this.onShowQr, required this.onScanQr});

  final VoidCallback onShowQr;
  final VoidCallback onScanQr;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return ElevatedSurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Instant QR pairing', style: textTheme.titleLarge),
          const SizedBox(height: 6),
          Text(
            'Pair directly when local broadcast discovery is unavailable.',
            style: textTheme.bodyMedium,
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: onShowQr,
                  icon: const Icon(LucideIcons.qrCode, size: 17),
                  label: const Text('Show QR'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: onScanQr,
                  icon: const Icon(LucideIcons.scanLine, size: 17),
                  label: const Text('Scan QR'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _NearbySendersCard extends StatelessWidget {
  const _NearbySendersCard({required this.receiveCtrl});

  final ReceiveController receiveCtrl;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final devices = receiveCtrl.nearbyDevices;

    return ElevatedSurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text('Nearby devices', style: textTheme.titleLarge),
              ),
              if (receiveCtrl.isScanning)
                const StatusPill(
                  label: 'Scanning',
                  tone: StatusPillTone.positive,
                ),
            ],
          ),
          const SizedBox(height: 12),
          if (devices.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                'Listening for nearby senders on local Wi-Fi and BLE...',
                style: textTheme.bodyMedium,
              ),
            )
          else
            for (var i = 0; i < devices.length; i++) ...[
              if (i > 0) const SizedBox(height: 10),
              DeviceRowTile(
                device: devices[i],
                badgeLabel: devices[i].isBleOnly
                    ? 'Bluetooth Nearby (Tap to Pair via QR)'
                    : devices[i].availability.label,
                badgeTone: devices[i].isBleOnly
                    ? StatusPillTone.warning
                    : StatusPillTone.positive,
                onTap: devices[i].isBleOnly
                    ? () => QrPairingModal.show(context, initialTab: 0)
                    : null,
              ),
            ],
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: receiveCtrl.refreshNearbyDevices,
              icon: const Icon(LucideIcons.refreshCw, size: 15),
              label: const Text('Refresh'),
            ),
          ),
        ],
      ),
    );
  }
}

class _IncomingFilesCard extends StatelessWidget {
  const _IncomingFilesCard({required this.receiveCtrl});

  final ReceiveController receiveCtrl;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final incoming = receiveCtrl.incomingTransfer;

    return ElevatedSurfaceCard(
      child: incoming == null
          ? Row(
              children: [
                const SquircleIconBox.secondary(icon: LucideIcons.inbox),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Waiting for transfer',
                        style: textTheme.titleMedium,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'No incoming files yet',
                        style: textTheme.bodyMedium,
                      ),
                    ],
                  ),
                ),
              ],
            )
          : _ActiveIncomingContent(
              receiveCtrl: receiveCtrl,
              incoming: incoming,
              colors: colors,
              textTheme: textTheme,
            ),
    );
  }
}

class _ActiveIncomingContent extends StatelessWidget {
  const _ActiveIncomingContent({
    required this.receiveCtrl,
    required this.incoming,
    required this.colors,
    required this.textTheme,
  });

  final ReceiveController receiveCtrl;
  final ActiveTransfer incoming;
  final AppColors colors;
  final TextTheme textTheme;

  @override
  Widget build(BuildContext context) {
    final isAwaiting = incoming.status == TransferStatus.awaitingApproval;
    final isCompleted = incoming.status == TransferStatus.completed;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            SquircleIconBox.primary(
              icon: isCompleted ? LucideIcons.check : LucideIcons.download,
              size: 40,
              iconSize: 18,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(incoming.peerName, style: textTheme.titleMedium),
                  const SizedBox(height: 2),
                  Text(
                    '${incoming.fileCount} files \u2022 ${formatByteSize(incoming.totalBytes)}',
                    style: textTheme.bodyMedium,
                  ),
                ],
              ),
            ),
            StatusPill(
              label: isCompleted
                  ? 'Completed'
                  : isAwaiting
                  ? 'Pending'
                  : '${incoming.speedMBps.toStringAsFixed(1)} MB/s',
              tone: isAwaiting
                  ? StatusPillTone.warning
                  : StatusPillTone.positive,
            ),
          ],
        ),
        const SizedBox(height: 14),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: LinearProgressIndicator(
            value: isAwaiting ? 0.0 : incoming.progress,
            minHeight: 8,
            backgroundColor: colors.secondaryContainer,
            color: colors.primaryContainer,
          ),
        ),
        const SizedBox(height: 12),
        if (!isAwaiting)
          Text(
            '${(incoming.progress * 100).round()}% \u2022 ${incoming.etaFormatted}',
            style: textTheme.bodyMedium,
          ),
        const SizedBox(height: 12),
        if (isAwaiting)
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => receiveCtrl.respondToIncomingRequest(
                    accept: false,
                    trustDevice: false,
                  ),
                  child: const Text('Cancel'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton(
                  onPressed: () => receiveCtrl.respondToIncomingRequest(
                    accept: true,
                    trustDevice: false,
                  ),
                  child: const Text('Accept'),
                ),
              ),
            ],
          )
        else if (isCompleted)
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            children: [
              if (receiveCtrl.lastSavedFiles.isNotEmpty)
                OutlinedButton.icon(
                  onPressed: () => receiveCtrl.openReceivedFile(
                    receiveCtrl.lastSavedFiles.first,
                  ),
                  icon: const Icon(LucideIcons.externalLink, size: 15),
                  label: const Text('Open file'),
                ),
              OutlinedButton.icon(
                onPressed: receiveCtrl.openSaveFolder,
                icon: const Icon(LucideIcons.folderOpen, size: 15),
                label: const Text('Open folder'),
              ),
              TextButton(
                onPressed: receiveCtrl.dismissCompletedTransfer,
                child: const Text('Done'),
              ),
            ],
          )
        else
          Align(
            alignment: Alignment.centerRight,
            child: OutlinedButton(
              onPressed: receiveCtrl.cancelActiveTransfer,
              child: const Text('Cancel'),
            ),
          ),
      ],
    );
  }
}
