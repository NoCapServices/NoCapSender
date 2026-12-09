import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocapsender/controllers/history_controller.dart';
import 'package:nocapsender/domain/models/file_item_model.dart';
import 'package:nocapsender/domain/models/transfer_model.dart';
import 'package:nocapsender/ui/widgets/elevated_surface_card.dart';
import 'package:nocapsender/ui/widgets/page_header_banner.dart';
import 'package:nocapsender/ui/widgets/squircle_icon_box.dart';
import 'package:nocapsender/ui/widgets/status_pill.dart';
import 'package:provider/provider.dart';

/// Screen 6: Transfer History Page wired to persisted HistoryController.
class HistoryScreen extends StatelessWidget {
  const HistoryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final history = context.watch<HistoryController>();
    final entries = history.entries;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeaderBanner(
          title: 'Transfer history',
          subtitle: 'Recent files sent and received on this device.',
          trailing: entries.isNotEmpty
              ? OutlinedButton.icon(
                  onPressed: history.clearHistory,
                  icon: const Icon(LucideIcons.trash2, size: 16),
                  label: const Text('Clear History'),
                )
              : null,
        ),
        const SizedBox(height: 22),
        if (entries.isEmpty)
          ElevatedSurfaceCard(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 28),
              child: Column(
                children: [
                  const SquircleIconBox.secondary(
                    icon: LucideIcons.clock,
                    size: 48,
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'No transfer history yet',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Completed, failed, or cancelled transfers will appear here.',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ],
              ),
            ),
          )
        else
          for (var i = 0; i < entries.length; i++) ...[
            if (i > 0) const SizedBox(height: 12),
            _HistoryCard(entry: entries[i]),
          ],
      ],
    );
  }
}

class _HistoryCard extends StatelessWidget {
  const _HistoryCard({required this.entry});

  final TransferHistoryEntry entry;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final isOutgoing = entry.direction == TransferDirection.outgoing;
    final icon = isOutgoing ? LucideIcons.arrowUp : LucideIcons.arrowDown;

    final (String statusLabel, StatusPillTone tone) = switch (entry.status) {
      TransferStatus.completed => ('Completed', StatusPillTone.positive),
      TransferStatus.failed => ('Failed', StatusPillTone.error),
      TransferStatus.cancelled => ('Cancelled', StatusPillTone.neutral),
      _ => ('Pending', StatusPillTone.warning),
    };

    return ElevatedSurfaceCard(
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          SquircleIconBox.secondary(icon: icon, size: 42, iconSize: 19),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  entry.summary,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.titleMedium,
                ),
                const SizedBox(height: 3),
                Text(
                  '${formatByteSize(entry.totalBytes)} \u2022 ${entry.peerName} \u2022 ${entry.timestampLabel}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.bodyMedium,
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          StatusPill(label: statusLabel, tone: tone),
        ],
      ),
    );
  }
}
