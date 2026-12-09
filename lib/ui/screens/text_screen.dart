import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocapsender/controllers/text_controller.dart';
import 'package:nocapsender/domain/models/device_model.dart';
import 'package:nocapsender/ui/modals/qr_pairing_modal.dart';
import 'package:nocapsender/ui/theme/app_theme.dart';
import 'package:nocapsender/ui/widgets/device_row_tile.dart';
import 'package:nocapsender/ui/widgets/elevated_surface_card.dart';
import 'package:nocapsender/ui/widgets/page_header_banner.dart';
import 'package:nocapsender/ui/widgets/squircle_icon_box.dart';
import 'package:nocapsender/ui/widgets/status_pill.dart';
import 'package:provider/provider.dart';

/// Screen 4: Device-agnostic Text relay page wired to TextController & TextBridgeEngine.
class TextScreen extends StatefulWidget {
  const TextScreen({super.key});

  @override
  State<TextScreen> createState() => _TextScreenState();
}

class _TextScreenState extends State<TextScreen> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(
      text: context.read<TextController>().text,
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _openPeerSelector(TextController textCtrl) async {
    final peers = textCtrl.discoveredPeers;
    if (peers.isEmpty) {
      await QrPairingModal.show(context, initialTab: 1);
      return;
    }

    await showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Select target device',
                  style: Theme.of(ctx).textTheme.titleLarge,
                ),
                const SizedBox(height: 12),
                for (var i = 0; i < peers.length; i++) ...[
                  if (i > 0) const SizedBox(height: 8),
                  DeviceRowTile(
                    device: peers[i],
                    badgeLabel: peers[i].availability.label,
                    onTap: () async {
                      Navigator.of(ctx).pop();
                      await textCtrl.connectToPeer(peers[i].id);
                    },
                  ),
                ],
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () {
                    Navigator.of(ctx).pop();
                    QrPairingModal.show(context, initialTab: 1);
                  },
                  icon: const Icon(LucideIcons.qrCode, size: 16),
                  label: const Text('Connect via QR'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final textCtrl = context.watch<TextController>();
    if (_controller.text != textCtrl.text) {
      _controller.value = TextEditingValue(
        text: textCtrl.text,
        selection: TextSelection.collapsed(offset: textCtrl.text.length),
      );
    }
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final peer = textCtrl.connectedPeer;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const PageHeaderBanner(
          title: 'Send & type text',
          subtitle: 'Type live or send text to any nearby device.',
        ),
        const SizedBox(height: 22),
        ElevatedSurfaceCard(
          onTap: () => _openPeerSelector(textCtrl),
          child: Row(
            children: [
              SquircleIconBox.secondary(
                icon: peer?.platform == DevicePlatform.android
                    ? LucideIcons.smartphone
                    : LucideIcons.laptop,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Connected device', style: textTheme.bodyMedium),
                    const SizedBox(height: 2),
                    Text(
                      peer?.name ?? 'Tap to select or scan device QR',
                      style: textTheme.titleMedium,
                    ),
                  ],
                ),
              ),
              StatusPill(
                label: textCtrl.isConnecting
                    ? 'Connecting...'
                    : textCtrl.isConnected
                    ? 'Connected'
                    : 'Disconnected',
                tone: textCtrl.isConnected
                    ? StatusPillTone.positive
                    : StatusPillTone.warning,
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        ElevatedSurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Type your text', style: textTheme.titleLarge),
              const SizedBox(height: 12),
              Stack(
                children: [
                  TextField(
                    controller: _controller,
                    keyboardType: TextInputType.multiline,
                    textInputAction: TextInputAction.newline,
                    maxLines: 6,
                    minLines: 5,
                    onChanged: textCtrl.onTextChanged,
                    decoration: const InputDecoration(
                      hintText: 'Tap here and start typing...',
                      contentPadding: EdgeInsets.fromLTRB(14, 14, 14, 34),
                    ),
                  ),
                  Positioned(
                    right: 12,
                    bottom: 10,
                    child: IgnorePointer(
                      child: Text(
                        '${textCtrl.characterCount} ${textCtrl.characterCount == 1 ? 'character' : 'characters'}',
                        style: textTheme.bodyMedium?.copyWith(fontSize: 12),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                'Type to stream live or tap Send text to send a block.',
                style: textTheme.bodyMedium,
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: textCtrl.characterCount > 0
                          ? () {
                              _controller.clear();
                              textCtrl.clearText();
                            }
                          : null,
                      icon: const Icon(LucideIcons.trash2, size: 17),
                      label: const Text('Clear'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed:
                          textCtrl.text.trim().isNotEmpty &&
                              textCtrl.isConnected
                          ? () async {
                              final sent = await textCtrl.sendTextBlock();
                              if (sent && context.mounted) {
                                _controller.clear();
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text('Sent text to ${peer!.name}'),
                                  ),
                                );
                              }
                            }
                          : null,
                      icon: const Icon(LucideIcons.send, size: 17),
                      label: const Text('Send text'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        if (textCtrl.incomingText.isNotEmpty) ...[
          const SizedBox(height: 16),
          ElevatedSurfaceCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Text('Incoming text', style: textTheme.titleLarge),
                    const Spacer(),
                    TextButton.icon(
                      onPressed: () {
                        Clipboard.setData(
                          ClipboardData(text: textCtrl.incomingText),
                        );
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Copied incoming text')),
                        );
                      },
                      icon: const Icon(LucideIcons.copy, size: 15),
                      label: const Text('Copy'),
                    ),
                    TextButton(
                      onPressed: textCtrl.clearIncomingText,
                      child: const Text('Clear'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                SelectableText(
                  textCtrl.incomingText,
                  style: textTheme.bodyLarge,
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 24),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(LucideIcons.shield, size: 15, color: colors.secondaryText),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                'Any Device \u2022 Encrypted',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
