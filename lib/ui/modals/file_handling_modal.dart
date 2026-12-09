import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocapsender/controllers/settings_controller.dart';
import 'package:nocapsender/ui/widgets/squircle_icon_box.dart';
import 'package:provider/provider.dart';

/// Settings -> File handling ("Manage received files") modal.
class FileHandlingModal extends StatelessWidget {
  const FileHandlingModal({super.key});

  static Future<void> show(BuildContext context) {
    return showDialog<void>(
      context: context,
      builder: (_) => const FileHandlingModal(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsController>();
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
                  const SquircleIconBox.secondary(icon: LucideIcons.folder),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Manage received files',
                      style: textTheme.titleLarge,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  'Group by sender folder',
                  style: textTheme.titleMedium,
                ),
                subtitle: Text(
                  'Save incoming transfers into a subfolder per device',
                  style: textTheme.bodyMedium,
                ),
                value: settings.createSenderSubfolders,
                onChanged: settings.setCreateSenderSubfolders,
              ),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  'Overwrite duplicate filenames',
                  style: textTheme.titleMedium,
                ),
                subtitle: Text(
                  'Off appends (1), (2) automatically',
                  style: textTheme.bodyMedium,
                ),
                value: settings.overwriteDuplicates,
                onChanged: settings.setOverwriteDuplicates,
              ),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  'Auto-open single received file',
                  style: textTheme.titleMedium,
                ),
                subtitle: Text(
                  'Open images or PDFs right after transfer completes',
                  style: textTheme.bodyMedium,
                ),
                value: settings.autoOpenReceived,
                onChanged: settings.setAutoOpenReceived,
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Done'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
