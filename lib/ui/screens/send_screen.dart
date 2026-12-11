import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocapsender/controllers/navigation_controller.dart';
import 'package:nocapsender/controllers/send_controller.dart';
import 'package:nocapsender/controllers/settings_controller.dart';
import 'package:nocapsender/domain/models/device_model.dart';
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

/// Screen 2: Send Page wired to OS file pickers, Windows DropTarget/Ctrl+V paste,
/// DiscoveryEngine, ConnectionManager, QrPairingService, and TransferEngine.
class SendScreen extends StatelessWidget {
  const SendScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final nav = context.watch<NavigationController>();
    final sendCtrl = context.watch<SendController>();
    final settings = context.watch<SettingsController>();

    final allDevices = <PeerDevice>[
      ...settings.savedDevices,
      ...sendCtrl.nearbyDevices,
    ];
    final selectedDevice = allDevices
        .where((d) => d.id == sendCtrl.selectedDeviceId)
        .firstOrNull;

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        if (nav.isWindows)
          const SingleActivator(LogicalKeyboardKey.keyV, control: true): () {
            sendCtrl.pasteFromClipboard();
          },
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const PageHeaderBanner(
            title: 'What would you like to send?',
            subtitle: 'Choose files from your device.',
          ),
          const SizedBox(height: 22),
          ResponsiveTwoColumn(
            left: [
              _FileCategorySection(
                isWindows: nav.isWindows,
                isDropzoneActive: sendCtrl.isDropzoneActive,
                onPastePressed: sendCtrl.pasteFromClipboard,
                onSelectCategory: sendCtrl.pickFilesForCategory,
              ),
              _SelectedFilesCard(sendCtrl: sendCtrl),
            ],
            right: [
              _DeviceSelectionCard(
                savedDevices: settings.savedDevices,
                nearbyDevices: sendCtrl.nearbyDevices,
                selectedDeviceId: sendCtrl.selectedDeviceId,
                isSessionVerified: sendCtrl.isSessionVerified,
                isConnecting: sendCtrl.isConnecting,
                showNearbyAndQr:
                    sendCtrl.showNearbyAndQr || selectedDevice == null,
                isScanning: sendCtrl.isScanning,
                onToggleNearby: () => sendCtrl.toggleNearbyAndQr(),
                onSelectDevice: (id) async {
                  final dev = allDevices.where((d) => d.id == id).firstOrNull;
                  if (dev != null && dev.isBleOnly) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                          'Bluetooth-only peer: Show or Scan QR (or share hotspot) to connect.',
                        ),
                      ),
                    );
                    await QrPairingModal.show(context, initialTab: 0);
                    return;
                  }
                  final ok = await sendCtrl.selectAndConnectPeer(id);
                  if (!ok &&
                      context.mounted &&
                      sendCtrl.lastConnectionError != null) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(sendCtrl.lastConnectionError!)),
                    );
                  }
                },
                onRefreshNearby: sendCtrl.refreshNearbyDevices,
                onOpenQr: (tab) =>
                    QrPairingModal.show(context, initialTab: tab),
                onConnectByIp: (ip) => sendCtrl.connectByIp(ip),
              ),
              _SendActionOrProgressCard(
                sendCtrl: sendCtrl,
                selectedDevice: selectedDevice,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _FileCategorySection extends StatelessWidget {
  const _FileCategorySection({
    required this.isWindows,
    required this.isDropzoneActive,
    required this.onPastePressed,
    required this.onSelectCategory,
  });

  final bool isWindows;
  final bool isDropzoneActive;
  final VoidCallback onPastePressed;
  final ValueChanged<FileCategory> onSelectCategory;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;

    return ElevatedSurfaceCard(
      borderColor: isWindows && isDropzoneActive ? colors.primaryText : null,
      borderWidth: isWindows && isDropzoneActive ? 1.6 : 1.0,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (isWindows) ...[
            GestureDetector(
              onTap: () => onSelectCategory(FileCategory.other),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: isDropzoneActive
                      ? colors.secondaryContainer
                      : colors.canvas,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: isDropzoneActive
                        ? colors.primaryText
                        : colors.border,
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      LucideIcons.uploadCloud,
                      size: 20,
                      color: colors.primaryText,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        isDropzoneActive ? 'Release to add dropped files' : 'Drag & drop files anywhere, Ctrl+V paste, or pick below',
                        style: textTheme.bodyMedium?.copyWith(
                          color: isDropzoneActive
                              ? colors.primaryText
                              : colors.secondaryText,
                          fontWeight: isDropzoneActive
                              ? FontWeight.w600
                              : FontWeight.w400,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: onPastePressed,
                      tooltip: 'Paste files (Ctrl+V)',
                      icon: Icon(
                        LucideIcons.clipboardPaste,
                        size: 16,
                        color: colors.primaryText,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
          ],
          GridView.builder(
            itemCount: FileCategory.values.length,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              mainAxisExtent: 122,
            ),
            itemBuilder: (context, index) {
              final category = FileCategory.values[index];
              return _CategoryTile(
                category: category,
                onTap: () => onSelectCategory(category),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _CategoryTile extends StatelessWidget {
  const _CategoryTile({required this.category, required this.onTap});

  final FileCategory category;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final icon = switch (category) {
      FileCategory.photos => LucideIcons.image,
      FileCategory.videos => LucideIcons.video,
      FileCategory.documents => LucideIcons.fileText,
      FileCategory.other => LucideIcons.folder,
    };

    return Material(
      color: colors.canvas,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: colors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              SquircleIconBox.secondary(icon: icon, size: 36, iconSize: 18),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    category.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.titleMedium,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    category.subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.bodyMedium?.copyWith(fontSize: 12),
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

class _SelectedFilesCard extends StatelessWidget {
  const _SelectedFilesCard({required this.sendCtrl});

  final SendController sendCtrl;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final files = sendCtrl.selectedFiles;
    final countLabel =
        '${files.length} ${files.length == 1 ? 'file' : 'files'}';

    return ElevatedSurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text('Selected files', style: textTheme.titleLarge),
              ),
              StatusPill(label: countLabel, tone: StatusPillTone.neutral),
            ],
          ),
          const SizedBox(height: 14),
          if (files.isEmpty)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 14),
              decoration: BoxDecoration(
                color: colors.canvas,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: colors.border),
              ),
              child: Text(
                'No files selected yet. Tap a category above to choose files.',
                textAlign: TextAlign.center,
                style: textTheme.bodyMedium,
              ),
            )
          else ...[
            for (var i = 0; i < files.length; i++) ...[
              if (i > 0) Divider(height: 1, color: colors.border),
              _SelectedFileRow(
                item: files[i],
                onRemove: () => sendCtrl.removeSelectedFile(files[i].id),
              ),
            ],
            const SizedBox(height: 12),
            Divider(height: 1, color: colors.border),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('Total size', style: textTheme.bodyMedium),
                Text(
                  sendCtrl.formattedTotalSelectedSize,
                  style: textTheme.titleMedium,
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _SelectedFileRow extends StatelessWidget {
  const _SelectedFileRow({required this.item, required this.onRemove});

  final SelectedFileItem item;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final icon = switch (item.category) {
      FileCategory.photos => LucideIcons.image,
      FileCategory.videos => LucideIcons.video,
      FileCategory.documents => LucideIcons.fileText,
      FileCategory.other => LucideIcons.file,
    };

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          SquircleIconBox.secondary(icon: icon, size: 36, iconSize: 18),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.titleMedium,
                ),
                const SizedBox(height: 2),
                Text(item.formattedSize, style: textTheme.bodyMedium),
              ],
            ),
          ),
          IconButton(
            onPressed: onRemove,
            icon: Icon(LucideIcons.x, size: 17, color: colors.secondaryText),
            tooltip: 'Remove file',
          ),
        ],
      ),
    );
  }
}

class _DeviceSelectionCard extends StatelessWidget {
  const _DeviceSelectionCard({
    required this.savedDevices,
    required this.nearbyDevices,
    required this.selectedDeviceId,
    required this.isSessionVerified,
    required this.isConnecting,
    required this.showNearbyAndQr,
    required this.isScanning,
    required this.onToggleNearby,
    required this.onSelectDevice,
    required this.onRefreshNearby,
    required this.onOpenQr,
    required this.onConnectByIp,
  });

  final List<PeerDevice> savedDevices;
  final List<PeerDevice> nearbyDevices;
  final String? selectedDeviceId;
  final bool isSessionVerified;
  final bool isConnecting;
  final bool showNearbyAndQr;
  final bool isScanning;
  final VoidCallback onToggleNearby;
  final ValueChanged<String> onSelectDevice;
  final VoidCallback onRefreshNearby;
  final ValueChanged<int> onOpenQr;
  final Future<bool> Function(String ip) onConnectByIp;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;

    return ElevatedSurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text('Choose recipient', style: textTheme.titleLarge),
              ),
              TextButton(
                onPressed: onToggleNearby,
                child: Text(
                  showNearbyAndQr ? 'Hide nearby' : 'Other devices / QR',
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text('SAVED DEVICES', style: textTheme.labelMedium),
          const SizedBox(height: 10),
          if (savedDevices.isEmpty)
            Text('No paired devices saved yet.', style: textTheme.bodyMedium)
          else
            for (var i = 0; i < savedDevices.length; i++) ...[
              if (i > 0) const SizedBox(height: 8),
              DeviceRowTile(
                device: savedDevices[i],
                isSelected: selectedDeviceId == savedDevices[i].id,
                badgeLabel: 'Trusted',
                badgeTone: StatusPillTone.positive,
                trailing:
                    selectedDeviceId == savedDevices[i].id && isSessionVerified
                    ? Icon(
                        LucideIcons.shieldCheck,
                        size: 20,
                        color: colors.statusPillText,
                      )
                    : null,
                onTap: () => onSelectDevice(savedDevices[i].id),
              ),
            ],
          if (showNearbyAndQr) ...[
            const SizedBox(height: 18),
            Row(
              children: [
                Expanded(
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text('NEARBY DISCOVERED', style: textTheme.labelMedium),
                      StatusPill(
                        label: isScanning ? 'Scanning' : 'Idle',
                        tone: isScanning
                            ? StatusPillTone.positive
                            : StatusPillTone.neutral,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                TextButton.icon(
                  onPressed: onRefreshNearby,
                  icon: const Icon(LucideIcons.refreshCw, size: 14),
                  label: const Text('Refresh'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (nearbyDevices.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  isScanning
                      ? 'Searching local Wi-Fi and BLE peers...'
                      : 'No nearby devices found yet.',
                  style: textTheme.bodyMedium,
                ),
              )
            else
              for (var i = 0; i < nearbyDevices.length; i++) ...[
                if (i > 0) const SizedBox(height: 8),
                DeviceRowTile(
                  device: nearbyDevices[i],
                  isSelected: selectedDeviceId == nearbyDevices[i].id,
                  badgeLabel: nearbyDevices[i].isBleOnly
                      ? 'Bluetooth Nearby (Tap to Pair via QR)'
                      : nearbyDevices[i].availability.label,
                  badgeTone: nearbyDevices[i].isBleOnly
                      ? StatusPillTone.warning
                      : StatusPillTone.positive,
                  onTap: () => onSelectDevice(nearbyDevices[i].id),
                ),
              ],
            const SizedBox(height: 14),
            OutlinedButton.icon(
              onPressed: isConnecting ? null : () => onOpenQr(0),
              icon: const Icon(LucideIcons.qrCode, size: 18),
              label: const Text('Connect via QR (Scan QR / Show QR)'),
            ),
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: isConnecting
                  ? null
                  : () => _promptConnectByIp(context),
              icon: const Icon(LucideIcons.globe, size: 15),
              label: const Text('Connect directly by IP address'),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _promptConnectByIp(BuildContext context) async {
    final ipCtrl = TextEditingController();
    final submitted = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Connect by IP'),
        content: TextField(
          controller: ipCtrl,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(
            hintText: 'e.g. 192.168.43.1',
            labelText: 'Receiver local IP',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ipCtrl.text.trim()),
            child: const Text('Connect'),
          ),
        ],
      ),
    );
    ipCtrl.dispose();
    if (submitted != null && submitted.isNotEmpty) {
      final ok = await onConnectByIp(submitted);
      if (!ok && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not reach $submitted:48290')),
        );
      }
    }
  }
}

class _SendActionOrProgressCard extends StatelessWidget {
  const _SendActionOrProgressCard({
    required this.sendCtrl,
    required this.selectedDevice,
  });

  final SendController sendCtrl;
  final PeerDevice? selectedDevice;

  @override
  Widget build(BuildContext context) {
    final active = sendCtrl.outgoingTransfer;
    if (active == null) {
      final canSend =
          sendCtrl.selectedFiles.isNotEmpty &&
          sendCtrl.isSessionVerified &&
          !sendCtrl.isConnecting;
      final peerName = selectedDevice?.name ?? 'Verified Peer';
      return SizedBox(
        width: double.infinity,
        child: FilledButton.icon(
          onPressed: canSend ? () => sendCtrl.sendFiles(peerName) : null,
          icon: sendCtrl.isConnecting
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(LucideIcons.send, size: 18),
          label: Text(
            sendCtrl.isConnecting
                ? 'Verifying encrypted link...'
                : !sendCtrl.isSessionVerified
                ? 'Select or pair a device'
                : 'Send files',
          ),
        ),
      );
    }

    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final isDone = active.status == TransferStatus.completed;

    return ElevatedSurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              SquircleIconBox.primary(
                icon: isDone ? LucideIcons.check : LucideIcons.upload,
                size: 40,
                iconSize: 18,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isDone
                          ? 'Transfer completed'
                          : 'Sending to ${active.peerName}',
                      style: textTheme.titleMedium,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${active.fileCount} files \u2022 ${formatByteSize(active.transferredBytes)} / ${formatByteSize(active.totalBytes)}',
                      style: textTheme.bodyMedium,
                    ),
                  ],
                ),
              ),
              StatusPill(
                label: isDone
                    ? 'Completed'
                    : '${active.speedMBps.toStringAsFixed(1)} MB/s',
                tone: StatusPillTone.positive,
              ),
            ],
          ),
          const SizedBox(height: 14),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: active.progress,
              minHeight: 8,
              backgroundColor: colors.secondaryContainer,
              color: colors.primaryContainer,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '${(active.progress * 100).round()}% \u2022 ${active.etaFormatted}',
                style: textTheme.bodyMedium,
              ),
              if (isDone)
                TextButton(
                  onPressed: sendCtrl.dismissCompletedTransfer,
                  child: const Text('Send another'),
                )
              else
                OutlinedButton(
                  onPressed: sendCtrl.cancelActiveTransfer,
                  child: const Text('Cancel'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
