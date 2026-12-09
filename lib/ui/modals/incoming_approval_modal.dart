import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocapsender/controllers/receive_controller.dart';
import 'package:nocapsender/domain/models/file_item_model.dart';
import 'package:nocapsender/engine/transfer/transfer_engine.dart';
import 'package:nocapsender/ui/theme/app_theme.dart';
import 'package:nocapsender/ui/widgets/squircle_icon_box.dart';
import 'package:nocapsender/ui/widgets/status_pill.dart';
import 'package:provider/provider.dart';

/// Modal 4: Incoming Transfer / Unknown Device Approval Modal wired to real SAS & Trust gate.
class IncomingApprovalModal extends StatefulWidget {
  const IncomingApprovalModal({super.key, required this.request});

  final IncomingTransferRequest request;

  static Future<bool?> show(
    BuildContext context, {
    required IncomingTransferRequest request,
  }) {
    return showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => IncomingApprovalModal(request: request),
    );
  }

  @override
  State<IncomingApprovalModal> createState() => _IncomingApprovalModalState();
}

class _IncomingApprovalModalState extends State<IncomingApprovalModal> {
  late bool _trustDevice;

  @override
  void initState() {
    super.initState();
    _trustDevice = !widget.request.isTrustedPeer;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final req = widget.request;
    final fileSummary = req.files
        .take(4)
        .map((f) => '\u2022 ${f.name} (${formatByteSize(f.sizeBytes)})')
        .join('\n');

    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const SquircleIconBox.primary(icon: LucideIcons.smartphone),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Incoming transfer', style: textTheme.titleLarge),
                        const SizedBox(height: 2),
                        Text(
                          '${req.peerName} wants to send files',
                          style: textTheme.bodyMedium,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: colors.canvas,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: colors.border),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Verification code (SAS)',
                        style: textTheme.bodyMedium,
                      ),
                    ),
                    const SizedBox(width: 8),
                    StatusPill(
                      label: req.sasCode,
                      tone: StatusPillTone.neutral,
                      leadingIcon: LucideIcons.shieldCheck,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: colors.canvas,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: colors.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${req.files.length} ${req.files.length == 1 ? 'file' : 'files'} \u2022 ${formatByteSize(req.totalBytes)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: textTheme.titleMedium,
                          ),
                        ),
                        const SizedBox(width: 8),
                        const StatusPill(
                          label: 'E2EE Verified',
                          tone: StatusPillTone.positive,
                        ),
                      ],
                    ),
                    if (fileSummary.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(fileSummary, style: textTheme.bodyMedium),
                    ],
                  ],
                ),
              ),
              if (!req.isTrustedPeer) ...[
                const SizedBox(height: 10),
                InkWell(
                  onTap: () => setState(() => _trustDevice = !_trustDevice),
                  borderRadius: BorderRadius.circular(10),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        Checkbox(
                          value: _trustDevice,
                          onChanged: (v) =>
                              setState(() => _trustDevice = v ?? false),
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            'Trust this device (pin Ed25519 key)',
                            style: textTheme.bodyLarge,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () async {
                        await context
                            .read<ReceiveController>()
                            .respondToIncomingRequest(
                              accept: false,
                              trustDevice: false,
                            );
                        if (context.mounted) Navigator.of(context).pop(false);
                      },
                      child: const Text('Reject'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(
                      onPressed: () async {
                        await context
                            .read<ReceiveController>()
                            .respondToIncomingRequest(
                              accept: true,
                              trustDevice: _trustDevice,
                            );
                        if (context.mounted) Navigator.of(context).pop(true);
                      },
                      child: const Text('Accept'),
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
