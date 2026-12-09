import 'package:file_picker/file_picker.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocapsender/controllers/navigation_controller.dart';
import 'package:nocapsender/controllers/settings_controller.dart';
import 'package:nocapsender/controllers/theme_controller.dart';
import 'package:nocapsender/domain/models/app_route.dart';
import 'package:nocapsender/domain/models/settings_model.dart';
import 'package:nocapsender/ui/modals/file_handling_modal.dart';
import 'package:nocapsender/ui/theme/app_theme.dart';
import 'package:nocapsender/ui/widgets/device_row_tile.dart';
import 'package:nocapsender/ui/widgets/elevated_surface_card.dart';
import 'package:nocapsender/ui/widgets/page_header_banner.dart';
import 'package:nocapsender/ui/widgets/squircle_icon_box.dart';
import 'package:nocapsender/ui/widgets/status_pill.dart';
import 'package:provider/provider.dart';

/// Screen 5: Settings Page persisted locally via SharedPreferences and HardwareGuard.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsController>();
    final themeCtrl = context.watch<ThemeController>();
    final textTheme = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const PageHeaderBanner(
          title: 'Make it yours.',
          subtitle: 'Personalize your NoCapSender experience.',
        ),
        const SizedBox(height: 24),
        const _SectionLabel('HOTSPOT & CONNECTION'),
        const SizedBox(height: 10),
        ElevatedSurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Hotspot frequency', style: textTheme.titleMedium),
              const SizedBox(height: 4),
              Text(
                settings.supports5Ghz
                    ? 'Choose 5 GHz for maximum speed or 2.4 GHz for broader device compatibility.'
                    : '5 GHz AP is unsupported by this Wi-Fi adapter; using 2.4 GHz / Auto.',
                style: textTheme.bodyMedium,
              ),
              const SizedBox(height: 14),
              _HotspotSegmentedControl(
                selected: settings.hotspotBand,
                supports5Ghz: settings.supports5Ghz,
                onChanged: settings.setHotspotBand,
              ),
            ],
          ),
        ),
        const SizedBox(height: 22),
        const _SectionLabel('APPEARANCE'),
        const SizedBox(height: 10),
        ElevatedSurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Choose your theme', style: textTheme.titleMedium),
              const SizedBox(height: 14),
              Row(
                children: [
                  for (
                    var i = 0;
                    i < AppThemePreference.values.length;
                    i++
                  ) ...[
                    if (i > 0) const SizedBox(width: 12),
                    Expanded(
                      child: _ThemePreviewCard(
                        preference: AppThemePreference.values[i],
                        isSelected:
                            themeCtrl.preference ==
                            AppThemePreference.values[i],
                        onTap: () => themeCtrl.setPreference(
                          AppThemePreference.values[i],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 22),
        const _SectionLabel('FILE MANAGEMENT'),
        const SizedBox(height: 10),
        ElevatedSurfaceCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              _SettingsRowTile(
                icon: LucideIcons.folderOpen,
                title: 'Save location',
                subtitle: settings.saveLocation,
                trailing: const Icon(LucideIcons.chevronRight, size: 18),
                onTap: () => _pickSaveLocation(context, settings),
              ),
              Divider(height: 1, color: context.colors.border),
              _SettingsRowTile(
                icon: LucideIcons.slidersHorizontal,
                title: 'File handling',
                subtitle: 'Manage received files',
                trailing: const Icon(LucideIcons.chevronRight, size: 18),
                onTap: () => FileHandlingModal.show(context),
              ),
              if (context.watch<NavigationController>().isWindows) ...[
                Divider(height: 1, color: context.colors.border),
                _SettingsRowTile(
                  icon: LucideIcons.share2,
                  title: "Add to Windows 'Send to' menu",
                  subtitle: settings.isWindowsSendToEnabled
                      ? 'Right-click in Explorer \u2192 Send to \u2192 NoCapSender'
                      : 'Add shortcut to Windows Explorer SendTo menu',
                  trailing: Switch.adaptive(
                    value: settings.isWindowsSendToEnabled,
                    onChanged: (enabled) =>
                        settings.setWindowsSendToEnabled(enabled),
                  ),
                  onTap: () => settings.setWindowsSendToEnabled(
                    !settings.isWindowsSendToEnabled,
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 22),
        const _SectionLabel('PERMISSIONS & PRIVACY'),
        const SizedBox(height: 10),
        ElevatedSurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Saved devices', style: textTheme.titleMedium),
              const SizedBox(height: 10),
              if (settings.savedDevices.isEmpty)
                Text(
                  'No saved devices. Pair via QR or trust a device on incoming transfer.',
                  style: textTheme.bodyMedium,
                )
              else
                for (var i = 0; i < settings.savedDevices.length; i++) ...[
                  if (i > 0) const SizedBox(height: 10),
                  DeviceRowTile(
                    device: settings.savedDevices[i],
                    badgeLabel: 'Trusted',
                    badgeTone: StatusPillTone.positive,
                    trailing: TextButton(
                      onPressed: () =>
                          settings.revokeDevice(settings.savedDevices[i].id),
                      child: const Text('Revoke'),
                    ),
                  ),
                ],
              const SizedBox(height: 18),
              Divider(height: 1, color: context.colors.border),
              const SizedBox(height: 16),
              Text('Sending permissions', style: textTheme.titleMedium),
              const SizedBox(height: 10),
              _PolicyDropdownRow<SendPermissionPolicy>(
                label: 'Trusted devices',
                value: settings.trustedSendPolicy,
                values: SendPermissionPolicy.values,
                labelOf: (v) => v.label,
                onChanged: settings.setTrustedSendPolicy,
              ),
              const SizedBox(height: 10),
              _PolicyDropdownRow<SendPermissionPolicy>(
                label: 'Unknown devices',
                value: settings.unknownSendPolicy,
                values: SendPermissionPolicy.values,
                labelOf: (v) => v.label,
                onChanged: settings.setUnknownSendPolicy,
              ),
              const SizedBox(height: 18),
              Divider(height: 1, color: context.colors.border),
              const SizedBox(height: 16),
              Text('Receiving permissions', style: textTheme.titleMedium),
              const SizedBox(height: 10),
              _PolicyDropdownRow<ReceivePermissionPolicy>(
                label: 'Trusted devices',
                value: settings.trustedReceivePolicy,
                values: ReceivePermissionPolicy.values,
                labelOf: (v) => v.label,
                onChanged: settings.setTrustedReceivePolicy,
              ),
              const SizedBox(height: 10),
              _PolicyDropdownRow<ReceivePermissionPolicy>(
                label: 'Unknown devices',
                value: settings.unknownReceivePolicy,
                values: ReceivePermissionPolicy.values,
                labelOf: (v) => v.label,
                onChanged: settings.setUnknownReceivePolicy,
              ),
              const SizedBox(height: 18),
              Divider(height: 1, color: context.colors.border),
              const SizedBox(height: 6),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  'Remember paired devices',
                  style: textTheme.titleMedium,
                ),
                value: settings.rememberPairedDevices,
                onChanged: settings.setRememberPairedDevices,
              ),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  'Require confirmation for new devices',
                  style: textTheme.titleMedium,
                ),
                value: settings.requireConfirmationForNewDevices,
                onChanged: settings.setRequireConfirmationForNewDevices,
              ),
            ],
          ),
        ),
        const SizedBox(height: 22),
        const _SectionLabel('MORE'),
        const SizedBox(height: 10),
        ElevatedSurfaceCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              _SettingsRowTile(
                icon: LucideIcons.info,
                title: 'About NoCapSender',
                subtitle: 'Version 1.0.0 \u2022 Built by NoCap Services',
                trailing: const Icon(LucideIcons.chevronRight, size: 18),
                onTap: () => context.read<NavigationController>().navigateTo(
                  AppPage.about,
                ),
              ),
              Divider(height: 1, color: context.colors.border),
              _SettingsRowTile(
                icon: LucideIcons.shield,
                title: 'Privacy policy',
                subtitle: 'Honest permissions, zero telemetry & security',
                trailing: const Icon(LucideIcons.chevronRight, size: 18),
                onTap: () => context.read<NavigationController>().navigateTo(
                  AppPage.privacy,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _pickSaveLocation(
    BuildContext context,
    SettingsController settings,
  ) async {
    try {
      final pickedDir = await FilePicker.getDirectoryPath(
        dialogTitle: 'Choose NoCapSender save folder',
      );
      if (pickedDir != null && pickedDir.isNotEmpty) {
        await settings.setSaveLocation(pickedDir);
        return;
      }
    } catch (_) {}

    if (!context.mounted) return;
    final controller = TextEditingController(text: settings.saveLocation);
    final updated = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Save location'),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(hintText: 'Enter folder path'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(controller.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (updated != null) {
      await settings.setSaveLocation(updated);
    }
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(text, style: Theme.of(context).textTheme.labelMedium);
  }
}

class _HotspotSegmentedControl extends StatelessWidget {
  const _HotspotSegmentedControl({
    required this.selected,
    required this.supports5Ghz,
    required this.onChanged,
  });

  final HotspotBand selected;
  final bool supports5Ghz;
  final ValueChanged<HotspotBand> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: colors.canvas,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.border),
      ),
      child: Row(
        children: [
          for (final band in HotspotBand.values)
            Expanded(
              child: GestureDetector(
                onTap: (band == HotspotBand.ghz5 && !supports5Ghz)
                    ? null
                    : () => onChanged(band),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  decoration: BoxDecoration(
                    color: selected == band
                        ? colors.primaryContainer
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    band == HotspotBand.ghz5 && selected == HotspotBand.ghz5
                        ? '${band.label} \u2713'
                        : band.label,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: (band == HotspotBand.ghz5 && !supports5Ghz)
                          ? colors.secondaryText.withValues(alpha: 0.4)
                          : selected == band
                          ? colors.onPrimaryContainer
                          : colors.secondaryText,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ThemePreviewCard extends StatelessWidget {
  const _ThemePreviewCard({
    required this.preference,
    required this.isSelected,
    required this.onTap,
  });

  final AppThemePreference preference;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;

    return Material(
      color: colors.canvas,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: isSelected ? colors.primaryText : colors.border,
              width: isSelected ? 1.8 : 1.0,
            ),
          ),
          child: Column(
            children: [
              Stack(
                children: [
                  _MiniThemeThumbnail(preference: preference),
                  if (isSelected)
                    Positioned(
                      top: 6,
                      right: 6,
                      child: Container(
                        width: 18,
                        height: 18,
                        decoration: BoxDecoration(
                          color: colors.primaryContainer,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          LucideIcons.check,
                          size: 11,
                          color: colors.onPrimaryContainer,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                preference.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: textTheme.titleMedium?.copyWith(fontSize: 13),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MiniThemeThumbnail extends StatelessWidget {
  const _MiniThemeThumbnail({required this.preference});

  final AppThemePreference preference;

  @override
  Widget build(BuildContext context) {
    final lightBg = AppColors.light.canvas;
    final lightCard = AppColors.light.surface;
    final darkBg = AppColors.dark.canvas;
    final darkCard = AppColors.dark.surface;

    return Container(
      height: 54,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: context.colors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: switch (preference) {
        AppThemePreference.light => _swatchHalf(lightBg, lightCard),
        AppThemePreference.dark => _swatchHalf(darkBg, darkCard),
        AppThemePreference.system => Row(
          children: [
            Expanded(child: _swatchHalf(lightBg, lightCard)),
            Expanded(child: _swatchHalf(darkBg, darkCard)),
          ],
        ),
      },
    );
  }

  Widget _swatchHalf(Color bg, Color card) {
    return Container(
      color: bg,
      padding: const EdgeInsets.all(8),
      child: Container(
        decoration: BoxDecoration(
          color: card,
          borderRadius: BorderRadius.circular(6),
        ),
      ),
    );
  }
}

class _SettingsRowTile extends StatelessWidget {
  const _SettingsRowTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.trailing,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Widget trailing;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        child: Row(
          children: [
            SquircleIconBox.secondary(icon: icon, size: 38, iconSize: 18),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: textTheme.titleMedium),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.bodyMedium,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            trailing,
          ],
        ),
      ),
    );
  }
}

class _PolicyDropdownRow<T> extends StatelessWidget {
  const _PolicyDropdownRow({
    required this.label,
    required this.value,
    required this.values,
    required this.labelOf,
    required this.onChanged,
  });

  final String label;
  final T value;
  final List<T> values;
  final String Function(T) labelOf;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;

    return Row(
      children: [
        Expanded(
          flex: 5,
          child: Text(
            label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: textTheme.bodyLarge,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          flex: 6,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: colors.canvas,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: colors.border),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<T>(
                value: value,
                isDense: true,
                isExpanded: true,
                borderRadius: BorderRadius.circular(12),
                dropdownColor: colors.surface,
                style: textTheme.bodyLarge?.copyWith(fontSize: 13.5),
                items: [
                  for (final item in values)
                    DropdownMenuItem<T>(
                      value: item,
                      child: Text(
                        labelOf(item),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (next) {
                  if (next != null) onChanged(next);
                },
              ),
            ),
          ),
        ),
      ],
    );
  }
}
